package qenomj.playtest;

/** One playtest script: its file name without the extension, its text and what its header asks for. **/
class PlaytestScript {
	/** File name without `.hscript`, e.g. "20_mahjong_win"; names the run and its output folder. **/
	public final id:String;

	/** Full script text, including its metadata header. */
	public final source:String;

	/** `// @title`: one line for the report and the debug panel (the id when missing). **/
	public final title:String;

	/** `// @mode`: "playerOnly" (default; the script can only do what a player can) or "full". **/
	public final mode:String;

	/** `// @targets`: "all" (default), "desktop" or "mobile". **/
	public final targets:String;

	/**
		`// @session`: the script needs the application started specially (kept saves, a stub
		update server), which only `tools/playtest.py` can do. Null for ordinary scripts.
	**/
	public final session:Null<String>;

	/** Stores the script and reads its leading metadata. */
	public function new(id:String, source:String) {
		this.id = id;
		this.source = source;
		var header = readHeader(source);
		title = header.get("title") ?? id;
		mode = header.get("mode") ?? "playerOnly";
		targets = header.get("targets") ?? "all";
		session = header.get("session");
	}

	/** Whether the script is meant for this kind of device. **/
	public function runsOn(mobile:Bool):Bool {
		return targets == "all" || targets == (mobile ? "mobile" : "desktop");
	}

	/** The `// @key value` lines the source starts with; the first other line ends the header. **/
	public static function readHeader(source:String):Map<String, String> {
		var result = new Map<String, String>();
		var line = ~/^\/\/ *@([a-z-]+) *(.*)$/;
		for (raw in source.split("\n")) {
			var text = StringTools.trim(raw);
			if (!StringTools.startsWith(text, "//"))
				break;
			if (line.match(text))
				result.set(line.matched(1), StringTools.trim(line.matched(2)));
		}
		return result;
	}
}
