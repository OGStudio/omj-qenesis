package qenomj.core;

import haxe.Int64;

/**
	Deal seeds: unsigned 32-bit numbers, 0 … 4294967295 (`MAX`), held in an `Int64`. Every seed
	the game makes or reads stays in that range, so every deal has a game code (`GameCode`).
**/
class Seed {
	/** The largest seed, 2^32 - 1. **/
	public static var MAX(default, never):Int64 = Int64.make(0, 0xFFFFFFFF);

	/** Whether `seed` is in 0 … `MAX`. **/
	public static inline function isValid(seed:Int64):Bool {
		return seed.high == 0;
	}

	/** A new random seed. **/
	public static function random():Int64 {
		return Int64.make(0, (Std.random(0x10000) << 16) | Std.random(0x10000));
	}

	/** The seed after `seed` (a re-deal), `MAX` wrapping to 0. **/
	public static function next(seed:Int64):Int64 {
		return Int64.make(0, (seed.low + 1) | 0);
	}

	/** A decimal seed, or null when `text` is not a number in 0 … `MAX`. **/
	public static function parse(text:String):Null<Int64> {
		var t = StringTools.trim(text);
		if (!~/^[0-9]{1,10}$/.match(t))
			return null;
		var v = try Int64.parseString(t) catch (e:Dynamic) null;
		return v != null && isValid(v) ? v : null;
	}
}
