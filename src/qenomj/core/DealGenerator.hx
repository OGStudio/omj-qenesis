package qenomj.core;

import haxe.Int64;
import haxe.io.Bytes;

/** Result of `DealGenerator.generate` (the Dictionary returned by deal_generator.gd `generate`). */
typedef DealResult = {
	/** Tile name per place index. */
	tiles:Array<String>,
	/** Place indices, pairs in forward play order (a valid solution of the deal). */
	solution:Array<Int>,
	/** Share of random playouts that cleared the board. */
	ease:Float,
	/** Whether `ease` landed inside the difficulty's band. */
	inBand:Bool,
	/** How many candidate deals were tried. */
	candidates:Int
}

/** Difficulty profile (deal_generator.gd PROFILES). */
private typedef Profile = {cluster:Float, min:Float, max:Float};

/**
	Builds deals that are solvable by construction. Bit-exact port of
	`scripts/deal_generator.gd` (class DealGenerator).

	The layout is first played with blank tiles (random free pairs are removed until it is
	empty); then faces are put on the removed pairs. That removal order is a solution.
	Difficulty controls how pairs of one kind are spread over the solution and is checked by
	random playouts. All randomness comes from `MjRng`, consumed in exactly the same order as
	in GDScript, so (layout, tiles, seed, difficulty) gives the same deal as Godot.
**/
class DealGenerator {
	/** Per difficulty (Relaxing, Easy, Classic, Hard): cluster chance and accepted ease band. */
	static var PROFILES(default, never):Array<Profile> = [
		{cluster: 0.95, min: 0.50, max: 1.01},
		{cluster: 0.80, min: 0.30, max: 1.01},
		{cluster: 0.40, min: 0.10, max: 0.55},
		{cluster: 0.00, min: 0.00, max: 0.15},
	];

	/** Random playouts per candidate used to measure ease. */
	public var playouts:Int = 32;

	/** Candidate deals tried before the closest one is accepted. */
	public var maxCandidates:Int = 8;

	/** Skeleton (blank play-through) attempts per candidate. */
	public var maxSkeletonAttempts:Int = 200;

	var n:Int;
	/** Per place: places lying on top of it. */
	var top:Array<Array<Int>>;
	/** Per place: side neighbours with a greater column. */
	var sideA:Array<Array<Int>>;
	/** Per place: side neighbours with a smaller or equal column. */
	var sideB:Array<Array<Int>>;
	/** Per place: places whose freedom depends on it. */
	var deps:Array<Array<Int>>;
	var initialFree:Bytes;

	/**
		Port of `_init(places)`: precomputes the blocking graph. Only r, c, l are used, so one
		generator serves every deal of the same layout. Mirrors Layout.check_place exactly.
	**/
	public function new(places:Array<Place>) {
		n = places.length;
		top = [for (_ in 0...n) []];
		sideA = [for (_ in 0...n) []];
		sideB = [for (_ in 0...n) []];
		deps = [for (_ in 0...n) []];
		for (i in 0...n) {
			var p = places[i];
			for (j in 0...n) {
				if (i == j)
					continue;
				var t = places[j];
				if (t.r == p.r && t.c == p.c && t.l == p.l)
					continue;
				if (t.l < p.l)
					continue;
				if (iabs(p.r - t.r) <= 1) {
					if (iabs(p.c - t.c) <= 1 && t.l > p.l) {
						top[i].push(j);
						deps[j].push(i);
					} else if (iabs(p.c - t.c) <= 2) {
						if (p.c < t.c)
							sideA[i].push(j);
						else
							sideB[i].push(j);
						deps[j].push(i);
					}
				}
			}
		}
		var present = full();
		initialFree = Bytes.alloc(n);
		for (i in 0...n)
			initialFree.set(i, isFree(i, present) ? 1 : 0);
	}

	/**
		Port of `generate`. `tiles`: one tile name per place (any order); `aliases`: kind aliases;
		`difficulty`: 0 Relaxing … 3 Hard (clamped). Returns null when the tiles cannot be paired
		(odd group, odd/zero place count, size mismatch) or no skeleton could be built.
	**/
	public function generate(tiles:Array<String>, aliases:Map<String, String>, seed:Int64, difficulty:Int):Null<DealResult> {
		if (tiles.length != n || n % 2 != 0 || n == 0)
			return null;
		if (aliases == null)
			aliases = new Map<String, String>();

		var groupOfKey = new Map<String, Int>();
		var groups:Array<Array<String>> = [];
		for (name in tiles) {
			var key = aliases.exists(name) ? "@" + aliases.get(name) : "=" + name;
			if (!groupOfKey.exists(key)) {
				groupOfKey.set(key, groups.length);
				groups.push([]);
			}
			groups[groupOfKey.get(key)].push(name);
		}
		for (g in groups)
			if (g.length % 2 != 0)
				return null;

		var keyIds = new Map<String, Int>();
		for (name in tiles) {
			if (!keyIds.exists(name)) {
				var key = aliases.exists(name) ? "@" + aliases.get(name) : "=" + name;
				keyIds.set(name, groupOfKey.get(key));
			}
		}

		var rng = new MjRng(seed);
		var profile = PROFILES[difficulty < 0 ? 0 : (difficulty > PROFILES.length - 1 ? PROFILES.length - 1 : difficulty)];
		var bestTiles:Array<String> = null;
		var bestSolution:Array<Int> = null;
		var bestEase = 0.0;
		var bestDist = Math.POSITIVE_INFINITY;
		var tried = 0;

		for (cand in 0...maxCandidates) {
			tried += 1;
			var order:Array<Int> = [];
			var tries = 0;
			while (order.length == 0 && tries < maxSkeletonAttempts) {
				order = buildSkeleton(rng);
				tries += 1;
			}
			if (order.length == 0)
				break;

			var assigned = assign(order, groups, profile.cluster, rng);
			var keys = new haxe.ds.Vector<Int>(n);
			for (i in 0...n)
				keys[i] = keyIds.get(assigned[i]);

			var e = easeOf(keys, groups.length, rng);
			var dist = 0.0;
			if (e < profile.min)
				dist = profile.min - e;
			else if (e > profile.max)
				dist = e - profile.max;

			if (dist < bestDist) {
				bestDist = dist;
				bestTiles = assigned;
				bestSolution = order;
				bestEase = e;
			}
			if (dist == 0.0)
				break;
		}

		if (bestTiles == null)
			return null;
		return {
			tiles: bestTiles,
			solution: bestSolution,
			ease: bestEase,
			inBand: bestDist == 0.0,
			candidates: tried
		};
	}

	/**
		Port of `ease_of`: random-playout success rate for given per-place match keys with a
		fresh RNG (tools only). `count` > 0 overrides the playout count.
	**/
	public function easeFor(keys:Array<Int>, keyCount:Int, seed:Int64, count:Int = -1):Float {
		var rng = new MjRng(seed);
		var saved = playouts;
		if (count > 0)
			playouts = count;
		var v = new haxe.ds.Vector<Int>(keys.length);
		for (i in 0...keys.length)
			v[i] = keys[i];
		var e = easeOf(v, keyCount, rng);
		playouts = saved;
		return e;
	}

	/** Port of `_full`: every place present. */
	function full():Bytes {
		var present = Bytes.alloc(n);
		present.fill(0, n, 1);
		return present;
	}

	/** Port of `_is_free`: nothing on top, and one side (A checked first, then B) clear. */
	function isFree(i:Int, present:Bytes):Bool {
		for (j in top[i])
			if (present.get(j) != 0)
				return false;
		var clear = true;
		for (j in sideA[i]) {
			if (present.get(j) != 0) {
				clear = false;
				break;
			}
		}
		if (clear)
			return true;
		for (j in sideB[i])
			if (present.get(j) != 0)
				return false;
		return true;
	}

	/** Port of `_remove`: removes i and re-evaluates dependants that were not free yet. */
	function remove(i:Int, present:Bytes, free:Bytes):Void {
		present.set(i, 0);
		free.set(i, 0);
		for (d in deps[i])
			if (present.get(d) != 0 && free.get(d) == 0)
				free.set(d, isFree(d, present) ? 1 : 0);
	}

	/**
		Port of `_build_skeleton`: plays the layout with blank tiles. Returns place indices,
		pairs in removal (= forward play) order, or [] when it got stuck.
	**/
	function buildSkeleton(rng:MjRng):Array<Int> {
		var present = full();
		var free = initialFree.sub(0, n);
		var order:Array<Int> = [];
		var remaining = n;
		var fl:Array<Int> = [];

		while (remaining > 0) {
			fl.resize(0);
			for (i in 0...n)
				if (free.get(i) != 0)
					fl.push(i);
			if (fl.length < 2)
				return [];

			var a = -1;
			var b = -1;
			for (attempt in 0...8) {
				var ia = rng.nextInt(fl.length);
				var ib = rng.nextInt(fl.length - 1);
				if (ib >= ia)
					ib += 1;
				if (a < 0) {
					a = fl[ia];
					b = fl[ib];
				}
				if (remaining == 2 || freeAfter(fl[ia], fl[ib], fl.length, present, free) >= 2) {
					a = fl[ia];
					b = fl[ib];
					break;
				}
			}

			order.push(a);
			order.push(b);
			remove(a, present, free);
			remove(b, present, free);
			remaining -= 2;
		}
		return order;
	}

	/** Port of `_free_after`: free-place count if a and b were removed (no RNG, state restored). */
	function freeAfter(a:Int, b:Int, freeCount:Int, present:Bytes, free:Bytes):Int {
		present.set(a, 0);
		present.set(b, 0);
		var count = freeCount - 2;
		var seen = new Map<Int, Bool>();
		for (src in [a, b]) {
			for (d in deps[src]) {
				if (present.get(d) != 0 && free.get(d) == 0 && !seen.exists(d)) {
					seen.set(d, true);
					if (isFree(d, present))
						count += 1;
				}
			}
		}
		present.set(a, 1);
		present.set(b, 1);
		return count;
	}

	/**
		Port of `_assign`: puts tile pairs on the skeleton's position pairs. With a high cluster
		value pairs of one kind land on neighbouring solution steps. RNG call order is Godot's:
		one shuffle per group, one shuffle of the group list, then per step an optional
		nextFloat (only when some group is open and some untouched) and nextInt.
	**/
	function assign(order:Array<Int>, groups:Array<Array<String>>, cluster:Float, rng:MjRng):Array<String> {
		var pending:Array<Array<Array<String>>> = [];
		for (g in groups) {
			var names = g.copy();
			rng.shuffle(names);
			var pairs:Array<Array<String>> = [];
			var k = 0;
			while (k < names.length) {
				pairs.push([names[k], names[k + 1]]);
				k += 2;
			}
			pending.push(pairs);
		}

		var untouched = [for (gi in 0...groups.length) gi];
		rng.shuffle(untouched);
		var open:Array<Int> = [];

		var result:Array<String> = [for (_ in 0...n) null];
		for (step in 0...Std.int(order.length / 2)) {
			var gi:Int;
			if (open.length > 0 && (untouched.length == 0 || rng.nextFloat() < cluster))
				gi = open[rng.nextInt(open.length)];
			else
				gi = untouched.pop();
			var pair = pending[gi].pop();
			result[order[2 * step]] = pair[0];
			result[order[2 * step + 1]] = pair[1];
			if (pending[gi].length == 0)
				open.remove(gi);
			else if (open.indexOf(gi) < 0)
				open.push(gi);
		}
		return result;
	}

	/** Port of `_ease`: share of `playouts` random games that clear the board (1.0 if playouts <= 0). */
	function easeOf(keys:haxe.ds.Vector<Int>, keyCount:Int, rng:MjRng):Float {
		if (playouts <= 0)
			return 1.0;
		var wins = 0;
		var counts = new haxe.ds.Vector<Int>(keyCount);
		for (k in 0...playouts)
			if (playout(keys, counts, rng))
				wins += 1;
		return wins / playouts;
	}

	/** Port of `_playout`: one game of uniformly random legal moves; true if it cleared the board. */
	function playout(keys:haxe.ds.Vector<Int>, counts:haxe.ds.Vector<Int>, rng:MjRng):Bool {
		var present = full();
		var free = initialFree.sub(0, n);
		var remaining = n;
		var idx:Array<Int> = [];

		while (remaining > 0) {
			for (k in 0...counts.length)
				counts[k] = 0;
			for (i in 0...n)
				if (free.get(i) != 0)
					counts[keys[i]] += 1;
			var total = 0;
			for (k in 0...counts.length) {
				var c = counts[k];
				total += (c * (c - 1)) >> 1;
			}
			if (total == 0)
				return false;

			var r = rng.nextInt(total);
			var key = 0;
			while (true) {
				var c = counts[key];
				var p = (c * (c - 1)) >> 1;
				if (r < p)
					break;
				r -= p;
				key += 1;
			}

			idx.resize(0);
			for (i in 0...n)
				if (free.get(i) != 0 && keys[i] == key)
					idx.push(i);
			var a = 0;
			while (r >= idx.length - 1 - a) {
				r -= idx.length - 1 - a;
				a += 1;
			}
			var b = a + 1 + r;

			remove(idx[a], present, free);
			remove(idx[b], present, free);
			remaining -= 2;
		}
		return true;
	}

	static inline function iabs(v:Int):Int {
		return v < 0 ? -v : v;
	}
}
