package qenomj.editor;

import haxe.crypto.Base64;
import haxe.io.Bytes;
import qenomj.core.LayoutCodec;

/** Self-contained QMJL bytes in an unpadded Base64URL code or HTTP(S) URL fragment. */
class LayoutCode {
	/** Prefix for a standalone layout code. */
	public static inline final CODE_PREFIX = "qmjl:";
	/** URL fragment prefix for a shared layout. */
	public static inline final FRAGMENT_PREFIX = "#l=";
	static final MAX_PAYLOAD_CHARS = Std.int((LayoutCodec.MAX_BYTES * 4 + 2) / 3);
	static inline final MAX_URL_CHARS = 2048;
	/** Maximum accepted layout code or URL length. */
	public static final MAX_TEXT_CHARS = MAX_PAYLOAD_CHARS + MAX_URL_CHARS + FRAGMENT_PREFIX.length;

	/** Encodes QMJL bytes as a standalone layout code. */
	public static function encode(bytes:Bytes):String {
		return CODE_PREFIX + encodePayload(bytes);
	}

	/** Returns null if no HTTP(S) app URL is available. */
	public static function link(bytes:Bytes, baseUrl:Null<String>):Null<String> {
		var base = cleanBaseUrl(baseUrl);
		return base == null ? null : base + FRAGMENT_PREFIX + encodePayload(bytes);
	}

	/** Returns null for unrelated text. Throws for malformed or oversized layout codes and links. */
	public static function decode(text:String):Null<Bytes> {
		return decodePayload(text, CODE_PREFIX, FRAGMENT_PREFIX, LayoutCodec.MAX_BYTES, "Invalid layout code or link.",
			"The layout code is too large.");
	}

	/** Reads bounded canonical Base64URL from a text code, fragment, or HTTP(S) link. */
	@:allow(qenomj.editor.ChallengeCode)
	static function decodePayload(text:String, codePrefix:Null<String>, fragmentPrefix:String, maxBytes:Int, invalid:String, tooLarge:String):Null<Bytes> {
		var trimmed = StringTools.trim(text);
		var offset:Int;
		if (codePrefix != null && StringTools.startsWith(trimmed, codePrefix)) {
			offset = codePrefix.length;
		} else {
			var hash = trimmed.indexOf("#");
			if (hash < 0 || trimmed.substr(hash, fragmentPrefix.length) != fragmentPrefix)
				return null;
			if (hash > 0 && (hash > MAX_URL_CHARS || cleanBaseUrl(trimmed.substr(0, hash)) == null))
				throw invalid;
			offset = hash + fragmentPrefix.length;
		}
		var length = trimmed.length - offset;
		if (length > Std.int((maxBytes * 4 + 2) / 3))
			throw tooLarge;
		var payload = trimmed.substr(offset);
		var remainder = length % 4;
		if (length == 0 || remainder == 1 || ~/[^A-Za-z0-9_-]/.match(payload))
			throw invalid;
		var last = Base64.URL_CHARS.indexOf(payload.charAt(length - 1));
		if ((remainder == 2 && (last & 15) != 0) || (remainder == 3 && (last & 3) != 0))
			throw invalid;
		return Base64.urlDecode(payload);
	}

	/** Keeps the app's origin and path while removing query and fragment. */
	public static function cleanBaseUrl(url:Null<String>):Null<String> {
		if (url == null)
			return null;
		var trimmed = StringTools.trim(url);
		var suffix = ~/[?#]/;
		var base = suffix.match(trimmed) ? trimmed.substr(0, suffix.matchedPos().pos) : trimmed;
		if (base.length > MAX_URL_CHARS
			|| !~/^https?:\/\/[^\s\/?#@\\]+(?:\/[^\s?#\\]*)?$/i.match(base))
			return null;
		return base;
	}

	static function encodePayload(bytes:Bytes):String {
		if (bytes.length > LayoutCodec.MAX_BYTES)
			throw "The layout code is too large.";
		return Base64.urlEncode(bytes);
	}
}
