package qenomj.net;

#if (target.threaded && sys && !(qenesis_android || qenesis_ios || android || ios))
import sys.thread.Deque;
import sys.thread.Thread;
#end

/** Where the update check stands (`UpdateCheck.state`). **/
enum UpdateCheckState {
	/** Unsupported target, no configured URL, switched off (`QENOMJ_UPDATE_CHECK=0`) or invalid URL. **/
	Disabled;

	/** Configured, `start` not called yet. **/
	Idle;

	/** The request is on its way. **/
	Pending;

	/** The server answered and there is nothing newer (or the answer was not usable). **/
	UpToDate;

	/** A newer release is known (`info`). **/
	Available;

	/** The request failed (DNS, connection, TLS, HTTP status, timeout inside the worker). **/
	Failed;

	/** No answer within `DEADLINE`; a later answer is ignored. **/
	TimedOut;
}

/**
	The startup update check: one GET to the update server per session, fully in the
	background, then at most one `UpdateInfo` handed to the application.

	Configuration: the base URL is the compile define `updateCheckUrl`
	(`-D updateCheckUrl=https://updates.example.com`, buildingtool.json); without the define
	the startup check stays `Disabled` and sends nothing. On hl desktop the environment
	overrides it for testing: `QENOMJ_UPDATE_URL=<base>` sets the URL, also without the define, and
	`QENOMJ_UPDATE_CHECK=0` switches the check off. See `UpdateProtocol` for the request and
	response.

	Performance rule: a slow, blackholed or missing server or network must never cost the
	game a frame, delay its start or its exit.
	- hl desktop: the request runs on its own short-lived `sys.thread.Thread` with a blocking socket
	  (`sys.ssl.Socket` for https, certificates checked against the system store). DNS
	  resolution and `connect` may block for as long as the OS allows (about 21 s for a
	  blackholed address on Windows); every read waits at most `NET_TIMEOUT`, and the worker
	  stops reading at `DEADLINE`. The worker parses the answer and pushes one outcome to a
	  `Deque`; `poll`, called once per frame by the application, only does a non-blocking
	  `pop`. The main thread never joins or waits on the worker. The application exits
	  through `Sys.exit` (hxd.System's loop end, `UIApp.exit`), which ends the process
	  whatever the worker is doing.
	- html5: an asynchronous `XMLHttpRequest` with a `NET_TIMEOUT * 2` timeout (no custom
	  headers, so no CORS preflight; the server allows any origin).
	- Android and iOS: the check is disabled because the native SDK omits HashLink SSL.
	- Everywhere: after `DEADLINE` seconds without an answer `poll` gives up (`TimedOut`)
	  and drops anything that arrives later. There are no retries.

	The HTTP client on hl is a minimal one (`httpGet`) rather than `haxe.Http`: haxe.Http's
	header reader loops without end when the server closes the connection before the
	headers are complete (it catches `Eof` inside its read loop), which would leave a worker
	spinning a CPU core for the rest of the session, and it has no size limit.
**/
class UpdateCheck {
	/** Application id sent to the server and expected back. **/
	public static inline var APP_ID:String = "qenomj";

	/**
		Seconds a single socket read may wait on hl (SO_RCVTIMEO, also covering the TLS
		handshake); the XHR timeout on html5 is twice this.
	**/
	public static inline var NET_TIMEOUT:Float = 5.0;

	/** Seconds after `start` after which the answer is no longer waited for. **/
	public static inline var DEADLINE:Float = 20.0;

	/** Current state. **/
	public var state(default, null):UpdateCheckState;

	/** The request URL, or null when disabled. **/
	public var requestUrl(default, null):Null<String>;

	/** The newer release once `state` is `Available`. **/
	public var info(default, null):Null<UpdateInfo> = null;

	/** Short reason of the last state change (error text, "deadline", ...), for the debug API. **/
	public var detail(default, null):String = "";

	/** Seconds from `start` to the answer (or to giving up); -1 while unknown. **/
	public var seconds(default, null):Float = -1;

	var startedAt:Float = 0;

	/** Whether `poll` already returned `info` (it does so once). **/
	var delivered:Bool = false;

	#if (target.threaded && sys && !(qenesis_android || qenesis_ios || android || ios))
	final outcomes:Deque<Outcome> = new Deque();
	#elseif js
	var xhr:Null<js.html.XMLHttpRequest> = null;
	var outcome:Null<Outcome> = null;
	#end

	/**
		@param base the server's base URL, normally `configuredBase()`; null disables the check.
		@param currentVersion the running version (`App.VERSION`).
	**/
	public function new(base:Null<String>, currentVersion:String) {
		this.currentVersion = currentVersion;
		#if (qenesis_android || qenesis_ios || android || ios)
		requestUrl = null;
		state = Disabled;
		#else
		requestUrl = UpdateProtocol.buildUrl(base, APP_ID, platform(), currentVersion);
		state = requestUrl != null ? Idle : Disabled;
		if (base != null && requestUrl == null)
			detail = 'invalid base URL "$base"';
		#end
	}

	final currentVersion:String;

	/**
		The configured base URL: the `updateCheckUrl` define, or on hl desktop the
		`QENOMJ_UPDATE_URL` environment variable instead. Returns null on mobile, with
		neither of them set, or when `QENOMJ_UPDATE_CHECK=0` on desktop.
	**/
	public static function configuredBase():Null<String> {
		#if !(qenesis_android || qenesis_ios || android || ios)
		var base:Null<String> = haxe.macro.Compiler.getDefine("updateCheckUrl");
		#if sys
		if (Sys.getEnv("QENOMJ_UPDATE_CHECK") == "0")
			return null;
		var env = Sys.getEnv("QENOMJ_UPDATE_URL");
		if (env != null && StringTools.trim(env).length > 0)
			base = StringTools.trim(env);
		#end
		return base;
		#else
		return null;
		#end
	}

	/** Platform sent to the server: "windows", "linux", "mac", "web", "android", "ios". **/
	public static function platform():String {
		#if js
		return "web";
		#elseif (qenesis_android || android)
		return "android";
		#elseif (qenesis_ios || ios)
		return "ios";
		#elseif sys
		return switch (Sys.systemName()) {
			case "Windows": "windows";
			case "Linux": "linux";
			case "Mac": "mac";
			case "Android": "android";
			case "iOS": "ios";
			case other: other.toLowerCase();
		}
		#else
		return "unknown";
		#end
	}

	/**
		Sends the request in the background; returns at once. Only the first call does
		anything (one request per session).
	**/
	public function start():Void {
		if (state != Idle)
			return;
		state = Pending;
		startedAt = haxe.Timer.stamp();
		var url = requestUrl;
		var version = currentVersion;
		#if (target.threaded && sys && !(qenesis_android || qenesis_ios || android || ios))
		var queue = outcomes;
		var deadline = startedAt + DEADLINE;
		var extraRoots = StringTools.startsWith(url.toLowerCase(), "https:") ? extraRootsPem() : null;
		try {
			Thread.create(function() queue.add(run(url, version, deadline, extraRoots)));
		} catch (e:Dynamic) {
			finish(Failed, 'thread: $e');
		}
		#elseif js
		try {
			var r = new js.html.XMLHttpRequest();
			xhr = r;
			r.open("GET", url, true);
			r.timeout = Std.int(NET_TIMEOUT * 2000);
			r.onload = function(_) {
				var o = evaluate(r.status, r.responseText, version);
				outcome = o;
			};
			r.onerror = function(_) outcome = {info: null, failed: true, detail: "network error"};
			r.ontimeout = function(_) outcome = {info: null, failed: true, detail: "timeout"};
			r.send();
		} catch (e:Dynamic) {
			finish(Failed, 'xhr: $e');
		}
		#else
		finish(Failed, "no transport on this target");
		#end
	}

	/**
		Per-frame check from the main thread; never blocks. Returns the newer release once,
		on the frame its answer is taken, and null otherwise.
	**/
	public function poll():Null<UpdateInfo> {
		if (state == Pending) {
			#if (target.threaded && sys && !(qenesis_android || qenesis_ios || android || ios))
			var o = outcomes.pop(false);
			#elseif js
			var o = outcome;
			outcome = null;
			#else
			var o:Null<Outcome> = null;
			#end
			if (o != null) {
				info = o.info;
				finish(o.info != null ? Available : (o.failed ? Failed : UpToDate), o.detail);
			} else if (haxe.Timer.stamp() - startedAt > DEADLINE) {
				#if js
				try {
					if (xhr != null)
						xhr.abort();
				} catch (e:Dynamic) {}
				#end
				finish(TimedOut, "deadline");
			}
		}
		if (state == Available && !delivered) {
			delivered = true;
			return info;
		}
		return null;
	}

	function finish(s:UpdateCheckState, why:String):Void {
		state = s;
		detail = why;
		seconds = startedAt > 0 ? haxe.Timer.stamp() - startedAt : -1;
		#if js
		xhr = null;
		#end
	}

	/** State for the debug API. **/
	public function debugState():Dynamic {
		return {
			state: Std.string(state),
			url: requestUrl,
			platform: platform(),
			current: currentVersion,
			info: info,
			detail: detail,
			seconds: seconds
		};
	}

	/** Turns a response into an outcome (pure; runs on the worker thread on hl). **/
	static function evaluate(status:Int, body:Null<String>, version:String):Outcome {
		var found = UpdateProtocol.parseResponse(status, body, APP_ID, version);
		var why = found != null ? 'newer ${found.version}' : (status == 200 ? "no newer version" : 'HTTP $status');
		return {info: found, failed: false, detail: why};
	}

	#if (target.threaded && sys && !(qenesis_android || qenesis_ios || android || ios))
	/** Worker thread body: never throws (an uncaught exception would end the process). **/
	static function run(url:String, version:String, deadline:Float, extraRoots:Null<String>):Outcome {
		try {
			var r = httpGet(url, NET_TIMEOUT, deadline, UpdateProtocol.MAX_BODY, extraRoots);
			return evaluate(r.status, r.body, version);
		} catch (e:Dynamic) {
			var text = try Std.string(e) catch (_:Dynamic) "error";
			return {info: null, failed: true, detail: text};
		}
	}

	/**
		A minimal blocking HTTP/1.1 GET (worker thread only): `Connection: close`, reads to the
		end of the stream, at most `maxBody` bytes of body (plus headers), each read waiting at
		most `timeout` seconds, no reads after `deadline` (`haxe.Timer.stamp()` time). https
		uses `sys.ssl.Socket` with certificate and host name verification on (SNI); the trust
		anchors are the system's (`Certificate.loadDefaults`) plus `extraRoots` (PEM), see
		`EXTRA_ROOTS`. Throws on any failure.
	**/
	static function httpGet(url:String, timeout:Float, deadline:Float, maxBody:Int, extraRoots:Null<String>):{status:Int, body:String} {
		var re = ~/^(https?):\/\/([A-Za-z0-9.\-]+)(:([0-9]{1,5}))?(\/[^#]*)?$/i;
		if (!re.match(url))
			throw "unsupported URL";
		var secure = re.matched(1).toLowerCase() == "https";
		var host = re.matched(2);
		var portText = re.matched(4);
		var port = portText != null ? Std.parseInt(portText) : (secure ? 443 : 80);
		var path = re.matched(5);
		if (path == null || path.length == 0)
			path = "/";
		var sock:sys.net.Socket;
		if (secure) {
			var tls = new sys.ssl.Socket();
			tls.verifyCert = true;
			var ca = trustAnchors(extraRoots);
			if (ca != null)
				tls.setCA(ca);
			sock = tls;
		} else {
			sock = new sys.net.Socket();
		}
		try {
			sock.setTimeout(timeout);
			sock.connect(new sys.net.Host(host), port);
			var hostHeader = (portText == null) ? host : host + ":" + port;
			sock.output.writeString("GET " + path + " HTTP/1.1\r\nHost: " + hostHeader + "\r\nUser-Agent: OhMahJong-UpdateCheck\r\n"
				+ "Accept: application/json\r\nConnection: close\r\n\r\n");
			sock.output.flush();
			var buf = haxe.io.Bytes.alloc(4096);
			var acc = new haxe.io.BytesBuffer();
			var limit = maxBody + 16384;
			while (true) {
				if (haxe.Timer.stamp() > deadline)
					throw "deadline";
				var n = try sock.input.readBytes(buf, 0, buf.length) catch (e:haxe.io.Eof) -1;
				if (n < 0)
					break;
				if (n == 0)
					throw "read timeout";
				acc.addBytes(buf, 0, n);
				if (acc.length > limit)
					throw "response too large";
			}
			try
				sock.close()
			catch (e:Dynamic) {}
			var raw = acc.getBytes();
			var r = UpdateProtocol.decodeHttpResponse(raw);
			if (r == null) {
				var first = raw.getString(0, raw.length < 64 ? raw.length : 64).split("\r\n")[0];
				throw 'unusable HTTP response (${raw.length} bytes: "$first")';
			}
			return r;
		} catch (e:Dynamic) {
			try
				sock.close()
			catch (_:Dynamic) {}
			throw e;
		}
	}

	/**
		The system's root certificates plus `extraRoots`; null when neither loads (then
		sys.ssl uses its own default, and verification still applies).
	**/
	static function trustAnchors(extraRoots:Null<String>):Null<sys.ssl.Certificate> {
		var ca:Null<sys.ssl.Certificate> = null;
		try {
			ca = sys.ssl.Certificate.loadDefaults();
		} catch (e:Dynamic) {}
		if (extraRoots != null) {
			try {
				if (ca == null)
					ca = sys.ssl.Certificate.fromString(extraRoots);
				else
					ca.add(extraRoots);
			} catch (e:Dynamic) {}
		}
		return ca;
	}

	/**
		Extra trust anchors for https on hl, PEM: the Let's Encrypt roots ISRG Root X1 and X2
		(res/qenomj/certs/isrg_roots.pem, valid until 2035 / 2040), the CA of the update
		server's certificate. Windows keeps only part of its trusted roots locally and fetches
		the others on demand through CryptoAPI, which mbedtls (sys.ssl) does not do, so on a
		fresh system a valid Let's Encrypt chain could fail to verify. These certificates are
		added to the system's, never used instead of them; verification stays on.
	**/
	static inline var EXTRA_ROOTS:String = "qenomj/certs/isrg_roots.pem";

	/** `EXTRA_ROOTS` as text, or null when it cannot be read. **/
	static function extraRootsPem():Null<String> {
		try {
			return hxd.Res.loader.exists(EXTRA_ROOTS) ? hxd.Res.load(EXTRA_ROOTS).toText() : null;
		} catch (e:Dynamic) {
			return null;
		}
	}
	#end

	/**
		Opens `url` in the system browser if it is still a plain http/https URL
		(`UpdateProtocol.isSafeUrl`). hl desktop: starts the system's opener without a shell
		(`explorer.exe` on Windows, `open` on macOS, `xdg-open` elsewhere) on a short-lived
		thread, so a slow process start never stalls a frame. (`hxd.System.openURL` runs
		`start <url>` through cmd.exe unquoted, which cuts the URL at the first `&`.) html5: a
		new tab with `noopener`.
		@return false when the URL was refused or the opener could not be started.
	**/
	public static function openUrl(url:String):Bool {
		if (!UpdateProtocol.isSafeUrl(url))
			return false;
		#if js
		try {
			js.Browser.window.open(url, "_blank", "noopener,noreferrer");
			return true;
		} catch (e:Dynamic) {
			return false;
		}
		#elseif (sys && !(qenesis_android || qenesis_ios || android || ios))
		var cmd = switch (Sys.systemName()) {
			case "Windows": "explorer.exe";
			case "Mac": "open";
			default: "xdg-open";
		};
		#if target.threaded
		try {
			Thread.create(function() startOpener(cmd, url));
			return true;
		} catch (e:Dynamic) {
			return startOpener(cmd, url);
		}
		#else
		return startOpener(cmd, url);
		#end
		#else
		return false;
		#end
	}

	#if (sys && !(qenesis_android || qenesis_ios || android || ios))
	/** Starts `cmd url` detached, without a shell. **/
	static function startOpener(cmd:String, url:String):Bool {
		try {
			var p = new sys.io.Process(cmd, [url], true);
			p.close();
			return true;
		} catch (e:Dynamic) {
			return false;
		}
	}
	#end
}

/** One answer of the check, handed from the worker (or XHR callback) to `poll`. **/
private typedef Outcome = {
	var info:Null<UpdateInfo>;
	var failed:Bool;
	var detail:String;
}
