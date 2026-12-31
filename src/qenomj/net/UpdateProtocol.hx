package qenomj.net;

/**
	The pure part of the startup update check (no I/O, no threads): request URL, response
	parsing and version comparison. `UpdateCheck` does the transport; tests cover this class
	directly (tests/qenomj/UpdateProtocolTest.hx).

	Protocol, shared with the update server (updateserver/):
	- request: `GET {base}/v1/latest?app=<app>&platform=<platform>&version=<client version>`;
	- 200 with a JSON object `{"app": "...", "version": "...", "url": "...", "notes": "..."}`
	  (`notes` optional, unknown fields ignored); 404 when no release is configured, 400 / 405
	  for bad requests;
	- the server only reports the latest release; the client decides whether it is newer.

	Everything the server sends is treated as untrusted: any parse error, a status other
	than 200, a missing or mistyped field, an `app` other than ours, an unparsable version or
	a URL that is not plain http/https gives "no update" (null), never an exception.
**/
class UpdateProtocol {
	/** Largest response body that is parsed (bytes); a bigger one means "no update". **/
	public static inline var MAX_BODY:Int = 16384;

	/** Longest accepted version string. **/
	static inline var MAX_VERSION_LENGTH:Int = 64;

	/** Longest accepted download URL. **/
	static inline var MAX_URL_LENGTH:Int = 2048;

	/** Notes longer than this are cut (with "..."). **/
	public static inline var MAX_NOTES_LENGTH:Int = 300;

	/** Path of the endpoint, appended to the configured base URL. **/
	static inline var PATH:String = "/v1/latest";

	/**
		The request URL: `base` (trailing slashes dropped) + `/v1/latest` + the URL-encoded
		query. Null when `base` is not a plain http/https URL (see `isSafeUrl`) or carries a
		query or fragment of its own.
		@param base e.g. "https://updates.example.com" (a path prefix is allowed).
		@param app application id, "qenomj".
		@param platform "windows", "linux", "mac", "web", "android" or "ios".
		@param version the running version (`App.VERSION`).
	**/
	public static function buildUrl(base:Null<String>, app:String, platform:String, version:String):Null<String> {
		if (base == null)
			return null;
		var b = StringTools.trim(base);
		while (StringTools.endsWith(b, "/"))
			b = b.substr(0, b.length - 1);
		if (!isSafeUrl(b) || b.indexOf("?") >= 0 || b.indexOf("#") >= 0)
			return null;
		return b + PATH + "?app=" + StringTools.urlEncode(app) + "&platform=" + StringTools.urlEncode(platform) + "&version="
			+ StringTools.urlEncode(version);
	}

	/**
		Parses the server's answer and reports the release if it is newer than `current`.
		@param status HTTP status of the response.
		@param body response body (UTF-8 text); may be null.
		@param app our application id; a response for another app is refused.
		@param current the running version.
		@return the release when it is newer, otherwise null (also for every malformed answer).
	**/
	public static function parseResponse(status:Int, body:Null<String>, app:String, current:String):Null<UpdateInfo> {
		if (status != 200 || body == null || body.length == 0 || body.length > MAX_BODY)
			return null;
		try {
			var data:Dynamic = haxe.Json.parse(body);
			if (data == null || Type.typeof(data) != TObject)
				return null;
			var respApp:Dynamic = Reflect.field(data, "app");
			if (respApp != null && (!Std.isOfType(respApp, String) || (respApp : String) != app))
				return null;
			var version:Dynamic = Reflect.field(data, "version");
			var url:Dynamic = Reflect.field(data, "url");
			if (!Std.isOfType(version, String) || !Std.isOfType(url, String))
				return null;
			var v = StringTools.trim(version);
			var u = StringTools.trim(url);
			if (v.length == 0 || v.length > MAX_VERSION_LENGTH || !isSafeUrl(u))
				return null;
			if (!isNewer(v, current))
				return null;
			var notes:Dynamic = Reflect.field(data, "notes");
			return {version: v, url: u, notes: Std.isOfType(notes, String) ? cleanNotes(notes) : null};
		} catch (e:Dynamic) {
			return null;
		}
	}

	/**
		Splits a raw HTTP/1.x response (as read to the end of a `Connection: close` stream)
		into its status and body: honours `Transfer-Encoding: chunked` and `Content-Length`;
		decodes the body as UTF-8.
		@return null when the status line or headers are malformed, the chunked framing is
		broken, the body is shorter than its `Content-Length` or longer than `MAX_BODY`.
	**/
	public static function decodeHttpResponse(raw:Null<haxe.io.Bytes>):Null<{status:Int, body:String}> {
		if (raw == null)
			return null;
		try {
			var headerEnd = -1;
			for (i in 0...raw.length - 3)
				if (raw.get(i) == 13 && raw.get(i + 1) == 10 && raw.get(i + 2) == 13 && raw.get(i + 3) == 10) {
					headerEnd = i;
					break;
				}
			if (headerEnd < 0)
				return null;
			var lines = raw.getString(0, headerEnd).split("\r\n");
			var statusLine = ~/^HTTP\/1\.[01] ([0-9]{3})( .*)?$/;
			if (!statusLine.match(lines[0]))
				return null;
			var status = Std.parseInt(statusLine.matched(1));
			var chunked = false;
			var length = -1;
			for (i in 1...lines.length) {
				var colon = lines[i].indexOf(":");
				if (colon <= 0)
					return null;
				var name = StringTools.trim(lines[i].substr(0, colon)).toLowerCase();
				var value = StringTools.trim(lines[i].substr(colon + 1));
				if (name == "transfer-encoding" && value.toLowerCase().indexOf("chunked") >= 0)
					chunked = true;
				else if (name == "content-length") {
					var n = parseNumber(value);
					if (n == null)
						return null;
					length = n;
				}
			}
			var pos = headerEnd + 4;
			var body:haxe.io.Bytes;
			if (chunked) {
				var out = new haxe.io.BytesBuffer();
				while (true) {
					var lineEnd = -1;
					for (i in pos...raw.length - 1)
						if (raw.get(i) == 13 && raw.get(i + 1) == 10) {
							lineEnd = i;
							break;
						}
					if (lineEnd < 0)
						return null;
					var sizeText = raw.getString(pos, lineEnd - pos);
					var semi = sizeText.indexOf(";");
					if (semi >= 0)
						sizeText = sizeText.substr(0, semi);
					sizeText = StringTools.trim(sizeText);
					if (sizeText.length == 0 || sizeText.length > 6 || !~/^[0-9A-Fa-f]+$/.match(sizeText))
						return null;
					var size = Std.parseInt("0x" + sizeText);
					pos = lineEnd + 2;
					if (size == 0)
						break;
					if (pos + size > raw.length || out.length + size > MAX_BODY)
						return null;
					out.addBytes(raw, pos, size);
					pos += size + 2;
				}
				body = out.getBytes();
			} else if (length >= 0) {
				if (length > MAX_BODY || pos + length > raw.length)
					return null;
				body = raw.sub(pos, length);
			} else {
				if (raw.length - pos > MAX_BODY)
					return null;
				body = raw.sub(pos, raw.length - pos);
			}
			return {status: status, body: body.toString()};
		} catch (e:Dynamic) {
			return null;
		}
	}

	/**
		Whether `latest` is a newer version than `current`. False when either is unparsable
		(see `compareVersions`).
	**/
	public static function isNewer(latest:String, current:String):Bool {
		var c = compareVersions(latest, current);
		return c != null && c > 0;
	}

	/**
		Compares two versions: dot-separated numbers ("0.10.0" > "0.9.1"), missing parts count
		as 0 ("1.2" == "1.2.0"), and an optional "-suffix" marks a pre-release, which sorts
		before the same numbers without a suffix ("1.0.0-beta" < "1.0.0"). Two suffixes are
		compared by their dot-separated identifiers, numeric ones numerically and before
		alphanumeric ones ("rc.2" < "rc.10" < "rc.a").
		@return negative, 0 or positive as `a` is older, equal or newer than `b`; null when
		either does not parse (empty, a non-numeric or overlong part, stray characters).
	**/
	public static function compareVersions(a:String, b:String):Null<Int> {
		var pa = parseVersion(a);
		var pb = parseVersion(b);
		if (pa == null || pb == null)
			return null;
		var n = pa.nums.length > pb.nums.length ? pa.nums.length : pb.nums.length;
		for (i in 0...n) {
			var x = i < pa.nums.length ? pa.nums[i] : 0;
			var y = i < pb.nums.length ? pb.nums[i] : 0;
			if (x != y)
				return x < y ? -1 : 1;
		}
		if (pa.pre == null && pb.pre == null)
			return 0;
		if (pa.pre == null)
			return 1;
		if (pb.pre == null)
			return -1;
		return comparePre(pa.pre, pb.pre);
	}

	/**
		Whether `url` may be shown and opened: an absolute `http://` or `https://` URL
		(scheme in any case) with a non-empty host, no user info (`user@host` is a phishing
		trick), at most 2048 characters, and only the printable ASCII characters RFC 3986
		allows (no spaces, quotes, angle brackets, backslashes or control characters), so it
		is also safe to hand to the system's URL opener.
	**/
	public static function isSafeUrl(url:Null<String>):Bool {
		if (url == null || url.length == 0 || url.length > MAX_URL_LENGTH)
			return false;
		var lower = url.toLowerCase();
		var rest:String;
		if (StringTools.startsWith(lower, "https://"))
			rest = url.substr(8);
		else if (StringTools.startsWith(lower, "http://"))
			rest = url.substr(7);
		else
			return false;
		for (i in 0...url.length)
			if (!isUrlChar(url.charCodeAt(i)))
				return false;
		var end = rest.length;
		for (c in ["/", "?", "#"]) {
			var p = rest.indexOf(c);
			if (p >= 0 && p < end)
				end = p;
		}
		var authority = rest.substr(0, end);
		if (authority.length == 0 || authority.indexOf("@") >= 0)
			return false;
		var host = authority;
		if (StringTools.startsWith(host, "[")) {
			var close = host.indexOf("]");
			if (close < 2)
				return false;
			var after = host.substr(close + 1);
			return after.length == 0 || isPort(after);
		}
		var colon = host.indexOf(":");
		if (colon >= 0) {
			if (!isPort(host.substr(colon)))
				return false;
			host = host.substr(0, colon);
		}
		return host.length > 0;
	}

	/** ":" followed by 1-5 digits. **/
	static function isPort(s:String):Bool {
		if (s.length < 2 || s.length > 6 || s.charCodeAt(0) != ":".code)
			return false;
		for (i in 1...s.length) {
			var c = s.charCodeAt(i);
			if (c < "0".code || c > "9".code)
				return false;
		}
		return true;
	}

	/** RFC 3986 unreserved, reserved and '%' characters. **/
	static function isUrlChar(c:Int):Bool {
		if ((c >= "a".code && c <= "z".code) || (c >= "A".code && c <= "Z".code) || (c >= "0".code && c <= "9".code))
			return true;
		return "-._~:/?#[]@!$&'()*+,;=%".indexOf(String.fromCharCode(c)) >= 0;
	}

	/** Notes as shown: control characters become spaces, trimmed, capped at `MAX_NOTES_LENGTH`; null when empty. **/
	static function cleanNotes(s:String):Null<String> {
		var b = new StringBuf();
		for (i in 0...s.length) {
			var c = s.charCodeAt(i);
			b.addChar(c < 32 || c == 127 ? " ".code : c);
		}
		var t = StringTools.trim(b.toString());
		if (t.length == 0)
			return null;
		if (t.length > MAX_NOTES_LENGTH)
			t = StringTools.trim(t.substr(0, MAX_NOTES_LENGTH - 3)) + "...";
		return t;
	}

	/** Numbers and pre-release suffix of a version, or null when it does not parse. **/
	static function parseVersion(s:Null<String>):Null<{nums:Array<Int>, pre:Null<Array<String>>}> {
		if (s == null)
			return null;
		var v = StringTools.trim(s);
		if (v.length == 0 || v.length > MAX_VERSION_LENGTH)
			return null;
		var pre:Null<Array<String>> = null;
		var dash = v.indexOf("-");
		if (dash >= 0) {
			var suffix = v.substr(dash + 1);
			v = v.substr(0, dash);
			if (suffix.length == 0)
				return null;
			pre = suffix.split(".");
			for (id in pre) {
				if (id.length == 0)
					return null;
				for (i in 0...id.length) {
					var c = id.charCodeAt(i);
					var ok = (c >= "a".code && c <= "z".code) || (c >= "A".code && c <= "Z".code) || (c >= "0".code && c <= "9".code) || c == "-".code;
					if (!ok)
						return null;
				}
			}
		}
		var nums:Array<Int> = [];
		for (part in v.split(".")) {
			var n = parseNumber(part);
			if (n == null)
				return null;
			nums.push(n);
		}
		return {nums: nums, pre: pre};
	}

	/** A part of 1-9 decimal digits (no sign, no spaces), or null. **/
	static function parseNumber(part:String):Null<Int> {
		if (part.length == 0 || part.length > 9)
			return null;
		var n = 0;
		for (i in 0...part.length) {
			var c = part.charCodeAt(i);
			if (c < "0".code || c > "9".code)
				return null;
			n = n * 10 + (c - "0".code);
		}
		return n;
	}

	/** Pre-release identifiers compared one by one; a shorter list that is a prefix sorts first. **/
	static function comparePre(a:Array<String>, b:Array<String>):Int {
		var n = a.length < b.length ? a.length : b.length;
		for (i in 0...n) {
			var x = a[i], y = b[i];
			var nx = parseNumber(x), ny = parseNumber(y);
			var c = if (nx != null && ny != null) (nx < ny ? -1 : (nx > ny ? 1 : 0)) else if (nx != null) -1 else if (ny != null) 1 else
				(x < y ? -1 : (x > y ? 1 : 0));
			if (c != 0)
				return c;
		}
		return a.length < b.length ? -1 : (a.length > b.length ? 1 : 0);
	}
}
