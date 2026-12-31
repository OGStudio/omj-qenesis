package qenomj.playtest;

#if (debug && sys)
import haxe.Json;
import qenesis.core.UserDataSaves;
import qenesis.tools.debug.panel.GameDebugTone;
import qenesis.tools.debug.remote.DebugRequest;
import qenesis.tools.debug.remote.DebugRuntimeHost;
import qenesis.tools.debug.remote.DebugScriptRun;
import qenesis.tools.debug.remote.DebugScriptRunState;
import qenesis.tools.debug.remote.DebugScriptService;
import qenomj.editor.LayoutStore;
import sys.FileSystem;
import sys.io.File;

using StringTools;

/** Options of `PlaytestRunner.start`. **/
typedef PlaytestOptions = {
	/** Script ids to run, in this order; null runs every ordinary script. **/
	var ?ids:Array<String>;

	/** Script texts by id (the prelude too), used instead of the compiled-in ones. **/
	var ?sources:haxe.DynamicAccess<String>;

	/** Output folder; null makes a new one under `PlaytestRunner.OUTPUT`. **/
	var ?dir:String;

	/** Leaves saves, settings and the running game as they are (the caller isolated them). **/
	var ?keepSaves:Bool;

	/** Whether the debug panel opens again when the runs are over. **/
	var ?fromPanel:Bool;
}

/**
	Plays playtest scripts one after another as script runs of the debug host and writes what
	they leave behind (playtests/README.md):

	- `<dir>/report.json`: per script the verdict, failed checks, log and screenshots; rewritten
	  as they come, so it says how far a script got that ended the application;
	- `<dir>/<script>/<nn>-<label>.png`: the screenshots (`playtest.shot`). They go to files
	  because the debug host keeps at most 16 MB of captures per run.

	Every script starts from the same state in a save sandbox: the player's settings, saved game
	and statistics are not read or written, and layouts the creator saves go to the output
	folder instead of the project. The runs are started from the debug panel or by
	`tools/playtest.py` (`playtest.run`); `update` advances them once per frame.
**/
class PlaytestRunner {
	/**
		Folder of the outputs, in the working directory (the app's Documents folder on iOS) or,
		on Android, in the app's private files folder.
	**/
	public static inline var OUTPUT = "tmp-build/playtest";

	static inline var SANDBOX = "playtest";

	/** Longest a script may play, and longest it may go without progress, in milliseconds. **/
	static inline var TIMEOUT_MS = 1200000;

	static inline var STALL_MS = 60000;

	/** Whether scripts are being played. **/
	public var running(default, null):Bool = false;

	/** One line on the current or last runs, for the debug panel. **/
	public var statusText(default, null):String = "Not run yet";

	/** Display tone for the latest playtest status. */
	public var statusTone(default, null):GameDebugTone = GameDebugTone.Normal;

	final hooks:PlaytestHooks;
	final embedded:Array<{id:String, source:String}>;
	var options:PlaytestOptions = {};
	var prelude:String = "";
	var queue:Array<PlaytestScript> = [];
	var index:Int = 0;
	var dir:String = "";
	var results:Array<Dynamic> = [];
	var startedAt:Float = 0;

	/** The script being played, its run id and its screenshots so far. **/
	var script:Null<PlaytestScript> = null;

	var runId:Null<String> = null;
	var shots:Array<Dynamic> = [];
	var stopping:Bool = false;

	/** Screenshots and failed checks of the current script that `report.json` has. **/
	var saved:Int = 0;

	/** Where saves went before the sandbox. **/
	var savedDirectory:Null<String> = null;

	/** Creates a runner with the application's playtest hooks. */
	public function new(hooks:PlaytestHooks) {
		this.hooks = hooks;
		embedded = PlaytestCatalog.embedded();
	}

	/** The compiled-in scripts, without the prelude. **/
	public function scripts():Array<PlaytestScript> {
		return [for (e in embedded) if (e.id != PlaytestCatalog.PRELUDE_ID) new PlaytestScript(e.id, e.source)];
	}

	/** Starts playing. @return why not, or null; the first script starts with the next `update`. **/
	public function start(options:PlaytestOptions):Null<String> {
		if (running)
			return "Playtests are already running.";
		var texts = new Map<String, String>();
		for (e in embedded)
			texts.set(e.id, e.source);
		if (options.sources != null)
			for (id => source in options.sources)
				texts.set(id, source);
		var list:Array<PlaytestScript> = [];
		if (options.ids != null) {
			for (id in options.ids) {
				var source = texts.get(id);
				if (source == null)
					return 'Unknown playtest "$id".';
				list.push(new PlaytestScript(id, source));
			}
		} else
			list = scripts().filter(s -> s.session == null);
		if (list.length == 0)
			return "There are no playtests to run.";
		var target = options.dir ?? '${outputRoot()}$OUTPUT/${DateTools.format(Date.now(), "%Y%m%d-%H%M%S")}';
		try {
			createDirectory(target);
		} catch (e:haxe.Exception) {
			return 'Cannot create $target: ${e.message}';
		}
		this.options = options;
		prelude = texts.get(PlaytestCatalog.PRELUDE_ID) ?? "";
		queue = list;
		index = 0;
		dir = target;
		results = [];
		script = null;
		stopping = false;
		startedAt = Date.now().getTime();
		running = true;
		setStatus('Starting ${list.length} playtest(s)', GameDebugTone.Normal);
		LayoutStore.redirect = '$dir/layouts';
		if (options.keepSaves != true) {
			hooks.suspend();
			savedDirectory = UserDataSaves.directory;
		}
		return null;
	}

	/** Ends the current script and skips the rest. **/
	public function stop():Void {
		if (!running || stopping)
			return;
		stopping = true;
		if (runId != null)
			DebugRuntimeHost.getShared().cancelLocalScript(runId);
	}

	/** Once per frame: starts the next script, follows the current one, finishes. **/
	public function update():Void {
		if (!running)
			return;
		if (script == null) {
			if (stopping || index >= queue.length)
				finish();
			else
				startScript(queue[index]);
			return;
		}
		var record = DebugRuntimeHost.getShared().scriptService.findRecord(runId);
		if (record == null)
			endScript(result("failed", "The debug host dropped the run."));
		else if (record.state != Running)
			endScript(collect(record));
		else {
			setStatus('${index + 1}/${queue.length} ${script.id}' + (record.stage != null ? ' - ${record.stage}' : ""), GameDebugTone.Normal);
			var seen = shots.length + record.failedChecks.length;
			if (seen != saved) {
				saved = seen;
				var entry = result("running", null);
				entry.stage = record.stage;
				entry.failedChecks = record.failedChecks.copy();
				save("running", entry);
			}
		}
	}

	/**
		`playtest.shot`: saves the frame on screen as the script's next picture and audits the UI.
		`scale` 0.5 halves the picture (for scripts that take very many).
	**/
	public function shot(label:String, half:Bool, asBefore:Bool = false):Dynamic {
		if (script == null)
			return {ok: false, error: "No playtest is running.", problems: []};
		var pixels = hooks.capture();
		pixels.convert(RGBA);
		var problems = hooks.audit();
		if (asBefore && lastPicture != null) {
			var share = difference(lastPicture, pixels);
			if (share > SAME_PICTURE)
				problems.push('the picture "$label" differs from the one before it (${Math.round(share * 1000) / 10} % of the pixels)');
		}
		if (lastPicture != null)
			lastPicture.dispose();
		lastPicture = pixels.clone();
		if (half) {
			var full = pixels;
			pixels = Screenshot.halve(full);
			full.dispose();
		} else
			for (i in 0...pixels.width * pixels.height)
				pixels.bytes.set(pixels.offset + i * 4 + 3, 255);
		var number = Std.string(shots.length + 1).lpad("0", 2);
		var file = '${script.id}/$number-${~/[^A-Za-z0-9_.-]+/g.replace(label, "-")}.png';
		File.saveBytes('$dir/$file', pixels.toPNG());
		var record = DebugRuntimeHost.getShared().scriptService.findRecord(runId);
		shots.push({
			file: file,
			label: label,
			stage: record != null ? record.stage : null,
			width: pixels.width,
			height: pixels.height,
			problems: problems
		});
		pixels.dispose();
		return {ok: true, file: file, problems: problems};
	}

	/** The last picture at full size, for `asBefore`. **/
	var lastPicture:Null<hxd.Pixels> = null;

	/** Share of the pixels that may differ in pictures that should be the same (the scrolling track name). **/
	static inline var SAME_PICTURE:Float = 0.005;

	/** Share of the pixels (every 9th is looked at) that differ clearly between two RGBA pictures; 1 for different sizes. **/
	static function difference(a:hxd.Pixels, b:hxd.Pixels):Float {
		if (a.width != b.width || a.height != b.height)
			return 1;
		var differ = 0;
		var seen = 0;
		var y = 0;
		while (y < a.height) {
			var x = 0;
			while (x < a.width) {
				var i = (y * a.width + x) * 4;
				for (c in 0...3)
					if (Math.abs(a.bytes.get(a.offset + i + c) - b.bytes.get(b.offset + i + c)) > 24) {
						differ++;
						break;
					}
				seen++;
				x += 3;
			}
			y += 3;
		}
		return seen == 0 ? 0 : differ / seen;
	}

	/** `playtest.status`, polled by `tools/playtest.py`. **/
	public function status():Dynamic {
		return {
			ok: true,
			running: running,
			status: statusText,
			dir: dir,
			script: script != null ? script.id : null,
			index: index,
			count: queue.length,
			shots: shots.length,
			results: [for (r in results) {id: r.id, state: r.state, message: r.message, failedChecks: (r.failedChecks : Array<String>).length}]
		};
	}


	function startScript(next:PlaytestScript):Void {
		script = next;
		runId = null;
		shots = [];
		saved = 0;
		if (!next.runsOn(hooks.mobile)) {
			endScript(result("skipped", 'Only for ${next.targets}.'));
			return;
		}
		if (next.session != null && options.keepSaves != true) {
			endScript(result("skipped", "Needs its own start of the application: run tools/playtest.py."));
			return;
		}
		hooks.showPanel(false);
		if (options.keepSaves != true) {
			if (UserDataSaves.sandbox == null)
				savedDirectory = UserDataSaves.directory;
			UserDataSaves.installSandbox(SANDBOX, savedDirectory);
			hooks.reset();
		}
		createDirectory('$dir/${next.id}');
		var request = new DebugRequest("POST", DebugScriptService.PATH, DebugScriptService.PATH, new Map(), new Map());
		var response = DebugRuntimeHost.getShared().scriptService.start(request, {
			script: prelude + "\n" + next.source,
			name: next.id,
			mode: next.mode,
			limits: {timeoutMs: TIMEOUT_MS, stallMs: STALL_MS, frameExpressions: 200000}
		});
		var body:Dynamic = try Json.parse(response.bodyBytes.toString()) catch (_:Dynamic) null;
		if (response.statusCode != 202) {
			var message:String = body != null && body.error != null ? body.error.message : 'HTTP ${response.statusCode}';
			endScript(result("failed", 'The script did not start: ${relocate(message)}'));
			return;
		}
		runId = body.id;
	}

	/** The report entry of the current script. **/
	function result(state:String, message:Null<String>):Dynamic {
		var checks:Array<String> = [];
		var log:Array<Dynamic> = [];
		return {
			id: script.id,
			title: script.title,
			mode: script.mode,
			state: state,
			message: message,
			errorCode: null,
			errorLine: 0,
			stage: null,
			elapsedMs: 0.0,
			failedChecks: checks,
			shots: shots,
			log: log
		};
	}

	function collect(record:DebugScriptRun):Dynamic {
		var r = result((record.state : String), record.message != null ? relocate(record.message) : null);
		r.errorCode = record.errorCode;
		r.errorLine = record.errorLine > 0 ? record.errorLine - preludeLines() : 0;
		r.stage = record.stage;
		r.elapsedMs = record.run.elapsedMs;
		r.failedChecks = record.failedChecks.copy();
		r.log = [for (line in record.log) {timeMs: line.timeMs, text: line.text}];
		for (item in record.evidence) {
			var file = '${script.id}/${item.label}.${item.contentType == "image/png" ? "png" : "json"}';
			File.saveBytes('$dir/$file', item.bytes);
			if (item.contentType == "image/png")
				shots.push({file: file, label: item.label, stage: record.stage, width: 0, height: 0, problems: []});
		}
		return r;
	}

	/** Lines the prelude puts in front of a script. **/
	function preludeLines():Int {
		return prelude.split("\n").length;
	}

	/** `message` with "name:line:" counted in the script's own file. **/
	function relocate(message:String):String {
		return ~/:([0-9]+):/.map(message, r -> {
			var line = Std.parseInt(r.matched(1)) - preludeLines();
			line > 0 ? ':$line:' : ' (${PlaytestCatalog.PRELUDE_ID}:${r.matched(1)}):';
		});
	}

	function endScript(entry:Dynamic):Void {
		trace('[playtest] ${entry.id}: ${entry.state}' + (entry.message != null ? ' - ${entry.message}' : ""));
		results.push(entry);
		script = null;
		runId = null;
		index++;
		save("running");
	}

	function finish():Void {
		var failed = results.filter(r -> r.state == "failed").length;
		var state = stopping ? "stopped" : failed > 0 ? "failed" : "passed";
		save(state);
		LayoutStore.redirect = null;
		if (options.keepSaves != true) {
			UserDataSaves.uninstall();
			if (savedDirectory != null)
				UserDataSaves.install(savedDirectory);
			hooks.resume();
		}
		running = false;
		var passed = results.filter(r -> r.state == "passed").length;
		setStatus('${state.toUpperCase()}: $passed passed, $failed failed\n$dir', state == "passed" ? GameDebugTone.Good : GameDebugTone.Bad);
		trace('[playtest] $state: $dir');
		if (options.fromPanel == true)
			hooks.showPanel(true);
	}

	function save(state:String, ?current:Dynamic):Void {
		File.saveContent('$dir/report.json', Json.stringify({
			version: 1,
			state: state,
			startedAt: startedAt,
			finishedAt: Date.now().getTime(),
			app: hooks.info(),
			scripts: current != null ? results.concat([current]) : results
		}, null, "\t"));
	}

	function setStatus(text:String, tone:GameDebugTone):Void {
		if (statusText != text)
			statusText = text;
		statusTone = tone;
	}

	/** What to put before `OUTPUT`: an Android app's working directory is "/", which it cannot write. **/
	static function outputRoot():String {
		#if android
		var files = qenomj.AndroidFiles.directory();
		return files == null ? "" : files + "/";
		#else
		return "";
		#end
	}

	static function createDirectory(path:String):Void {
		var current = path.startsWith("/") ? "/" : "";
		for (part in path.split("/")) {
			if (part == "")
				continue;
			current += current == "" || current.endsWith("/") ? part : "/" + part;
			if (!FileSystem.exists(current))
				FileSystem.createDirectory(current);
		}
	}
}
#end
