package qenomj.core;

import haxe.Int64;
import qenomj.core.DealGenerator.DealResult;

/**
	Deals Shisen-Sho games on a `cols` x `rows` grid, flat or stacked (places from
	`LayoutInfo.gridPlaces`: every cell holds a full stack, so a cell's tiles are always the
	layers 0 .. height-1 and only its top tile can be taken). Playouts follow the rules of
	`ShisenBoard`.

	A candidate deal is a random shuffle of the tiles. It is then played out several times with
	random removable pairs; the share of playouts that clear the board is its `ease`, and a
	clearing playout is its `solution`. Unsolved candidates are rejected. The first candidate
	whose ease lies in the difficulty's band is taken; when none of `maxCandidates` does, the
	solved candidate closest to the band is taken (or, if none was solved at all, the last
	candidate, with an empty solution and ease 0).

	Building a deal backwards from an empty grid (placing joinable pairs) does not work for
	Shisen-Sho: the last empty cells are almost never joinable, so random deals checked by
	playouts are used instead. About nine in ten random deals are solvable.

	All randomness comes from one `MjRng` seeded with the deal seed, so (grid, rules, seed,
	difficulty) always gives the same deal, on every target.
**/
class ShisenDealer {
	/** Accepted ease per difficulty (Relaxing, Easy, Classic, Hard). */
	static var BANDS(default, never):Array<{min:Float, max:Float}> = [
		{min: 0.60, max: 1.01},
		{min: 0.35, max: 1.01},
		{min: 0.00, max: 1.01},
		{min: 0.00, max: 0.25},
	];

	/** Random playouts per candidate. */
	public var playouts:Int = 24;

	/** Candidate deals tried before the closest one is taken. */
	public var maxCandidates:Int = 40;

	var places:Array<Place>;
	var cols:Int;
	var rows:Int;

	/** Padded grid size (one free cell around the board). */
	var gw:Int;

	var gh:Int;

	/** Padded cell index of each place. */
	var cellOf:Array<Int>;

	/** Layer of each place. */
	var layerOf:Array<Int>;

	/** Shisen-Sho with gravity: playouts drop the tiles like `ShisenBoard.gravity`. */
	var gravity:Bool;

	/** Configures the dealer for a grid and its gravity rule. */
	public function new(places:Array<Place>, cols:Int, rows:Int, gravity:Bool = false) {
		this.places = places;
		this.gravity = gravity;
		this.cols = cols;
		this.rows = rows;
		gw = cols + 2;
		gh = rows + 2;
		cellOf = [for (p in places) ((p.r >> 1) + 1) * gw + (p.c >> 1) + 1];
		layerOf = [for (p in places) p.l];
	}

	/**
		Deals the tiles of `rules` (see `tilesFor`) on the grid. `tiles` is indexed like the
		places, `solution` holds place indices in pairs, in play order.
	**/
	public function generate(rules:RuleSet, seed:Int64, difficulty:Int):DealResult {
		return begin(rules, seed, difficulty)(Math.POSITIVE_INFINITY);
	}

	/**
		Returns a resumable search. Each call finishes at least one playout and then
		yields at the deadline. Retaining the RNG and candidate across frames keeps the
		sequence identical to a single uninterrupted search, including fallback deals.
	**/
	public function begin(rules:RuleSet, seed:Int64, difficulty:Int):Float->Null<DealResult> {
		var rng = new MjRng(seed);
		var band = BANDS[difficulty < 0 ? 0 : (difficulty >= BANDS.length ? BANDS.length - 1 : difficulty)];
		var base = tilesFor(rules, places.length, rng);
		var keys = matchKeys(base, rules.aliases);
		var best:DealResult = null;
		var bestDistance = Math.POSITIVE_INFINITY;
		var tiles = base;
		var tileKeys:Array<Int> = null;
		var solution:Array<Int> = null;
		var candidate = 0;
		var cleared = 0;
		var played = 0;
		return function(deadline:Float):Null<DealResult> {
			while (candidate < maxCandidates) {
				if (played == 0) {
					var order = [for (i in 0...base.length) i];
					rng.shuffle(order);
					tiles = [for (i in order) base[i]];
					tileKeys = [for (i in order) keys[i]];
					cleared = 0;
					solution = null;
				}
				var moves = playout(tileKeys, rng);
				if (moves != null) {
					cleared++;
					if (solution == null)
						solution = moves;
				}
				if (++played >= playouts) {
					played = 0;
					candidate++;
					if (solution != null) {
						var ease = cleared / playouts;
						var inBand = ease >= band.min && ease <= band.max;
						var result:DealResult = {
							tiles: tiles, solution: solution, ease: ease, inBand: inBand, candidates: candidate
						};
						if (inBand)
							return result;
						var distance = ease < band.min ? band.min - ease : ease - band.max;
						if (distance < bestDistance) {
							bestDistance = distance;
							best = result;
						}
					}
				}
				if (candidate < maxCandidates && haxe.Timer.stamp() >= deadline)
					return null;
			}
			if (best != null) {
				best.candidates = candidate;
				return best;
			}
			return {tiles: tiles, solution: [], ease: 0., inBand: false, candidates: candidate};
		};
	}

	/**
		The `n` tiles of a Shisen-Sho deal from `rules`: the expanded kinds are grouped by match
		group (aliases), the groups are taken in a random order, each one whole, until `n`
		tiles are reached; the last group may be cut to an even count. When the rules have
		fewer than `n` tiles, the groups are taken again in the same order. Every match group
		ends up with an even count, so the board can be cleared.
	**/
	public static function tilesFor(rules:RuleSet, n:Int, rng:MjRng):Array<String> {
		var groups:Array<Array<String>> = [];
		var byKey = new Map<String, Array<String>>();
		for (k in rules.kinds()) {
			var key = rules.aliases.exists(k) ? "@" + rules.aliases.get(k) : "=" + k;
			var g = byKey.get(key);
			if (g == null) {
				g = [];
				byKey.set(key, g);
				groups.push(g);
			}
			g.push(k);
		}
		for (g in groups)
			if (g.length % 2 == 1)
				g.pop();
		groups = [for (g in groups) if (g.length > 0) g];
		var result:Array<String> = [];
		if (groups.length == 0)
			return [for (_ in 0...n) ""];
		rng.shuffle(groups);
		var gi = 0;
		while (result.length + 1 < n) {
			var g = groups[gi % groups.length];
			var take = g.length;
			if (result.length + take > n)
				take = (n - result.length) & ~1;
			for (i in 0...take)
				result.push(g[i]);
			gi++;
		}
		while (result.length < n)
			result.push(groups[0][0]);
		return result;
	}

	/** Match group id per tile (aliased tiles share their alias group). */
	static function matchKeys(tiles:Array<String>, aliases:Map<String, String>):Array<Int> {
		var ids = new Map<String, Int>();
		var result:Array<Int> = [];
		for (t in tiles) {
			var key = aliases.exists(t) ? "@" + aliases.get(t) : "=" + t;
			var id = ids.get(key);
			if (id == null) {
				id = Lambda.count(ids);
				ids.set(key, id);
			}
			result.push(id);
		}
		return result;
	}

	/**
		One random playout: removes random joinable pairs until the board is empty (returns the
		removed place indices in pairs) or stuck (returns null). `keys` is the match group per
		place index. Only top tiles are candidates, and a path runs at the height of the higher
		tile of the pair (cells with a stack no higher than that are passable). On a flat grid
		this draws the same random numbers as before layers existed, so flat deals are
		unchanged. With `gravity` the tiles above each removed tile then drop one
		row, as on `ShisenBoard`.
	**/
	function playout(keys:Array<Int>, rng:MjRng):Null<Array<Int>> {
		var cellOf = gravity ? this.cellOf.copy() : this.cellOf;
		var occ:Array<Int> = null;
		var ly = 1;
		for (l in layerOf)
			if (l + 1 > ly)
				ly = l + 1;
		if (gravity) {
			occ = [for (_ in 0...gw * gh * ly) -1];
			for (i in 0...places.length)
				occ[cellOf[i] * ly + layerOf[i]] = i;
		}
		var height = [for (_ in 0...gw * gh) 0];
		for (i in 0...places.length)
			if (layerOf[i] + 1 > height[cellOf[i]])
				height[cellOf[i]] = layerOf[i] + 1;
		var pathHeight = 0;
		var empty = function(r:Int, c:Int):Bool return height[r * gw + c] <= pathHeight;
		var free:Array<Int> = [];
		var groups:Array<Array<Int>> = [];
		for (i in 0...keys.length) {
			while (groups.length <= keys[i])
				groups.push([]);
			groups[keys[i]].push(i);
		}
		var left = places.length;
		var moves:Array<Int> = [];
		var candidates:Array<Int> = [];
		while (left > 0) {
			candidates.resize(0);
			for (g in groups) {
				free.resize(0);
				for (i in g)
					if (layerOf[i] == height[cellOf[i]] - 1)
						free.push(i);
				for (i in 0...free.length)
					for (j in i + 1...free.length) {
						candidates.push(free[i]);
						candidates.push(free[j]);
					}
			}
			var pairCount = candidates.length >> 1;
			var k = pairCount - 1;
			while (k > 0) {
				var j = rng.nextInt(k + 1);
				var a = candidates[k * 2], b = candidates[k * 2 + 1];
				candidates[k * 2] = candidates[j * 2];
				candidates[k * 2 + 1] = candidates[j * 2 + 1];
				candidates[j * 2] = a;
				candidates[j * 2 + 1] = b;
				k--;
			}
			var found = -1;
			for (p in 0...pairCount) {
				var a = candidates[p * 2], b = candidates[p * 2 + 1];
				var ca = cellOf[a], cb = cellOf[b];
				pathHeight = layerOf[a] > layerOf[b] ? layerOf[a] : layerOf[b];
				if (ShisenBoard.findPath(gw, gh, empty, Std.int(ca / gw), ca % gw, Std.int(cb / gw), cb % gw,
					ShisenBoard.maxTurns(layerOf[a], layerOf[b]), true) != null) {
					found = p;
					break;
				}
			}
			if (found < 0)
				return null;
			var a = candidates[found * 2], b = candidates[found * 2 + 1];
			height[cellOf[a]] = layerOf[a];
			height[cellOf[b]] = layerOf[b];
			if (gravity) {
				occ[cellOf[a] * ly + layerOf[a]] = -1;
				occ[cellOf[b] * ly + layerOf[b]] = -1;
				var aFirst = cellOf[a] <= cellOf[b];
				for (gone in (aFirst ? [a, b] : [b, a])) {
					var cell = cellOf[gone];
					var layer = layerOf[gone];
					var col = cell % gw;
					var r = Std.int(cell / gw) - 1;
					while (r >= 1) {
						var from = r * gw + col;
						if (height[from] <= layer)
							break;
						for (l in layer...height[from]) {
							var i = occ[from * ly + l];
							occ[from * ly + l] = -1;
							occ[(from + gw) * ly + l] = i;
							cellOf[i] = from + gw;
						}
						height[from + gw] = height[from];
						height[from] = layer;
						r--;
					}
				}
			}
			groups[keys[a]].remove(a);
			groups[keys[b]].remove(b);
			moves.push(a);
			moves.push(b);
			left -= 2;
		}
		return moves;
	}
}
