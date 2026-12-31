package qenomj.core;

import haxe.Int64;

using qenomj.core.GameMode.GameModes;

/** What a game code holds (`GameCode`). **/
typedef GameCodeData = {
	/** Rule mode used to replay the deal. */
	var mode:GameMode;

	/** 0 Relaxing … 3 Hard. **/
	var difficulty:Int;

	/** `GameCode.layoutKey` of the layout. **/
	var layout:Int;

	/** The deal's seed, 0 … 4294967295. **/
	var seed:Int64;
}

/**
	Game codes (docs/ui/match-statistics.md, "Game code"): a deal written as 12 characters
	that can be typed back to play the same layout in the same mode, at the same difficulty,
	with the same seed.

	The code is 60 bits in Crockford base32 (digits and capital letters without I, L, O and
	U), shown in three groups of four: `XXXX-XXXX-XXXX`. From the high bits down:
	- 6 bits check (`checksum` of the other 54), so a mistyped code is refused instead of
	  starting another game;
	- 2 bits mode: 0 Mahjong, 1 Shisen-Sho, 2 Shisen-Sho with gravity;
	- 2 bits difficulty;
	- 18 bits layout (`layoutKey`): the top bits of the layout's content id
	  (`LayoutInfo.hash`), so a code of a player's own layout works wherever a copy of the
	  same board exists, whatever its file name;
	- 32 bits seed.

	Reading (`decode`) ignores case, spaces and dashes, and reads O as 0 and I or L as 1.
**/
class GameCode {
	/** Crockford base32 digits. **/
	static inline var ALPHABET = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";

	/** Characters of a code, without the dashes. **/
	public static inline var LENGTH:Int = 12;

	static inline var GROUP:Int = 4;
	static inline var LAYOUT_BITS:Int = 18;
	static inline var LAYOUT_MASK:Int = (1 << LAYOUT_BITS) - 1;
	static inline var CHECK_BITS:Int = 6;

	static var MODES(default, never):Array<GameMode> = [Mahjong, ShisenSho, ShisenGravity];

	/** Whether a game with this difficulty and seed can be written as a code. **/
	public static function canEncode(difficulty:Int, seed:Int64):Bool {
		return difficulty >= 0 && difficulty <= 3 && Seed.isValid(seed);
	}

	/** The code of `data`, as `XXXX-XXXX-XXXX`; null when `canEncode` refuses it. **/
	public static function encode(data:GameCodeData):Null<String> {
		if (!canEncode(data.difficulty, data.seed))
			return null;
		var top = (MODES.indexOf(data.mode) << 20) | (data.difficulty << LAYOUT_BITS) | (data.layout & LAYOUT_MASK);
		top |= checksum(top, data.seed.low) << 22;
		var value = Int64.or(Int64.shl(Int64.ofInt(top), 32), Int64.make(0, data.seed.low));
		var chars = new StringBuf();
		for (i in 0...LENGTH) {
			if (i > 0 && i % GROUP == 0)
				chars.add("-");
			var shift = (LENGTH - 1 - i) * 5;
			chars.add(ALPHABET.charAt(Int64.ushr(value, shift).low & 31));
		}
		return chars.toString();
	}

	/**
		The deal of a typed code, or null when `text` is not a valid code (wrong characters or
		length, failed check, unknown mode). The layout still has to be found (`layoutKey`).
	**/
	public static function decode(text:String):Null<GameCodeData> {
		var clean = normalize(text);
		if (clean == null || clean.length != LENGTH)
			return null;
		var value = Int64.ofInt(0);
		for (i in 0...LENGTH)
			value = Int64.or(Int64.shl(value, 5), Int64.ofInt(ALPHABET.indexOf(clean.charAt(i))));
		var top = value.high;
		var seedLow = value.low;
		var payload = top & ((1 << 22) - 1);
		if ((top >>> 22) != checksum(payload, seedLow))
			return null;
		var modeIndex = payload >>> 20;
		if (modeIndex >= MODES.length)
			return null;
		return {
			mode: MODES[modeIndex],
			difficulty: (payload >>> LAYOUT_BITS) & 3,
			layout: payload & LAYOUT_MASK,
			seed: Int64.make(0, seedLow)
		};
	}

	/**
		`text` in upper case without spaces, dashes and underscores, O read as 0 and I / L as 1;
		null when another character is left.
	**/
	public static function normalize(text:String):Null<String> {
		var out = new StringBuf();
		for (i in 0...text.length) {
			var c = text.charAt(i).toUpperCase();
			switch (c) {
				case " " | "-" | "_" | "\t":
					continue;
				case "O":
					c = "0";
				case "I" | "L":
					c = "1";
				default:
			}
			if (ALPHABET.indexOf(c) < 0)
				return null;
			out.add(c);
		}
		return out.toString();
	}

	/** The layout field of a code: `hashKey` of the layout's content id (`LayoutInfo.hash`). **/
	public static function layoutKey(layout:LayoutInfo):Int {
		return hashKey(layout.hash);
	}

	/**
		The top `LAYOUT_BITS` bits of a content id (`LayoutInfo.hash`, base32): its first four
		characters are 20 bits, of which the top 18 are kept. Two layouts can share a key (one
		in 262144); `App.layoutForCode` then takes the first of the mode in catalog order.
	**/
	public static function hashKey(hash:String):Int {
		var v = 0;
		for (i in 0...4) {
			var d = i < hash.length ? LayoutInfo.HASH_ALPHABET.indexOf(hash.charAt(i)) : 0;
			v = (v << 5) | (d < 0 ? 0 : d);
		}
		return v >>> (20 - LAYOUT_BITS);
	}

	/** `CHECK_BITS`-bit check of the 22 bits above the seed and the seed. **/
	static function checksum(payload:Int, seedLow:Int):Int {
		var h = mul32(payload ^ 0x5BD1E995, 0x9E3779B1) ^ mul32(seedLow, 0x85EBCA6B);
		h = mul32(h ^ (h >>> 15), 0xC2B2AE35);
		h ^= h >>> 13;
		return h & ((1 << CHECK_BITS) - 1);
	}

	/** 32-bit wrapping multiplication, the same on every target. **/
	static inline function mul32(a:Int, b:Int):Int {
		return (a : haxe.Int32) * (b : haxe.Int32);
	}
}
