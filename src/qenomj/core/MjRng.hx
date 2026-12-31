package qenomj.core;

import haxe.Int32;
import haxe.Int64;

/**
	Self-contained PRNG: xoshiro128** seeded through a splitmix32-style mixer.
	Bit-exact port of `scripts/mj_rng.gd` (class MjRng).

	The four state words are kept as 32-bit Haxe `Int`s. Every addition and
	multiplication goes through `haxe.Int32` (wraps on every target, `Math.imul` on
	JS) and every right shift is the unsigned `>>>`, so the sequence is identical on
	hl and js. Unsigned values that leave the class are returned as `Float`, which
	holds all of 0 … 4294967295 exactly.
**/
class MjRng {
	/** 2^32 as a Float (GDScript `TWO_POW_32`). */
	static inline var TWO_POW_32:Float = 4294967296.0;

	var s0:Int = 0;
	var s1:Int = 0;
	var s2:Int = 0;
	var s3:Int = 0;

	/**
		Seeds the generator like `MjRng._init(seed)` / `set_seed(seed)`: the low and high
		32-bit halves of the 64-bit two's-complement seed are folded together, so a
		negative seed (high half 0xFFFFFFFF) differs from its unsigned 32-bit twin.
	**/
	public function new(seed:Int64) {
		setSeed(seed);
	}

	/** Convenience constructor for an `Int` seed; sign-extends like a GDScript int. */
	public static function ofInt(seed:Int):MjRng {
		return new MjRng(Int64.ofInt(seed));
	}

	/** Port of `set_seed`. */
	public function setSeed(seed:Int64):Void {
		var lo:Int = seed.low;
		var hi:Int = seed.high;
		var sm:Int = lo ^ mul32(hi, 0x27D4EB2D);
		var s = [0, 0, 0, 0];
		for (i in 0...4) {
			sm = add32(sm, 0x9E3779B9);
			var z = sm;
			z = mul32(z ^ (z >>> 16), 0x85EBCA6B);
			z = mul32(z ^ (z >>> 13), 0xC2B2AE35);
			s[i] = z ^ (z >>> 16);
		}
		if (s[0] == 0 && s[1] == 0 && s[2] == 0 && s[3] == 0)
			s[0] = 1;
		s0 = s[0];
		s1 = s[1];
		s2 = s[2];
		s3 = s[3];
	}

	/** Port of `next_u32`: next raw value in [0, 2^32), returned exactly as a Float. */
	public inline function nextU32():Float {
		return toUnsigned(nextBits());
	}

	inline function nextBits():Int {
		var result = mul32(rotl(mul32(s1, 5), 7), 9);
		var t = s1 << 9;
		s2 ^= s0;
		s3 ^= s1;
		s1 ^= s2;
		s0 ^= s3;
		s2 ^= t;
		s3 = rotl(s3, 11);
		return result;
	}

	/**
		Port of `next_int`: unbiased integer in [0, n) for 0 < n. Draws are rejected while
		they are not below `2^32 - (2^32 % n)`, exactly as Godot does.
	**/
	public function nextInt(n:Int):Int {
		while (true) {
			var bits = nextBits();
			// Only the final n-1 unsigned values can be rejected. Ordinary shuffles
			// can use integer remainder, folding the low bit back in without overflow.
			if (bits >= 0)
				return bits % n;
			if (n <= 0x40000000 && bits <= -n) {
				var r = ((bits >>> 1) % n) * 2 + (bits & 1);
				return r >= n ? r - n : r;
			}
			var v = toUnsigned(bits);
			if (v < TWO_POW_32 - (TWO_POW_32 % n))
				return Std.int(v % n);
		}
		return 0;
	}

	/** Port of `next_float`: `next_u32() / 4294967296.0`, in [0, 1). */
	public function nextFloat():Float {
		return nextU32() / TWO_POW_32;
	}

	/** Port of `shuffle`: in-place Fisher-Yates, i from size-1 down to 1, j = nextInt(i + 1). */
	public function shuffle<T>(a:Array<T>):Void {
		var i = a.length - 1;
		while (i > 0) {
			var j = nextInt(i + 1);
			var tmp = a[i];
			a[i] = a[j];
			a[j] = tmp;
			i--;
		}
	}

	/** (a * b) mod 2^32 as a signed 32-bit Int, on every target. */
	static inline function mul32(a:Int, b:Int):Int {
		var x:Int32 = a;
		var y:Int32 = b;
		return (x * y : Int32);
	}

	/** (a + b) mod 2^32 as a signed 32-bit Int, on every target. */
	static inline function add32(a:Int, b:Int):Int {
		var x:Int32 = a;
		var y:Int32 = b;
		return (x + y : Int32);
	}

	/** 32-bit rotate left (`_rotl`). The `|` folds the result back to a signed Int32. */
	static inline function rotl(x:Int, k:Int):Int {
		return (x << k) | (x >>> (32 - k));
	}

	/** Reinterprets a signed 32-bit Int as its unsigned value. */
	static inline function toUnsigned(v:Int):Float {
		return v < 0 ? v + TWO_POW_32 : v;
	}
}
