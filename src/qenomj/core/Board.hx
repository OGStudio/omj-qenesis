package qenomj.core;

/**
	The rule functions of `scripts/layout.gd` (check_place, is_equal, count_free,
	check_victory) together with the game state kept by `scripts/helper.gd`
	(free/removable tile lists, the undo stack, hints and solver weights).
	Pure logic, no rendering.
**/
class Board {
	/** All places of the layout, indexed by `Place.index`. */
	public var places(default, null):Array<Place>;

	/** Tile name → match group (Layout.kind_aliases). */
	public var aliases(default, null):Map<String, String>;

	/** Every free tile whose match group has at least two free members (helper.removable_tiles), shuffled. */
	public var removable(default, null):Array<Place> = [];

	/** The first free tile of each match group (helper.free_tiles). */
	public var freeTiles(default, null):Array<Place> = [];

	/** Layout.force_fail: when set, countFree() reports 0 moves (surrender). */
	public var forceFail:Bool = false;

	/** helper.hint_idx: cycles find_hint through the removable tiles; reset by countFree(). */
	public var hintIndex:Int = 0;

	/**
		Random source for the `removable_tiles.shuffle()` of count_free (Godot uses the global,
		non-deterministic RNG there). Returns an int in [0, n). Tests may replace it.
	**/
	public var random:Int->Int = Std.random;

	/** helper.removed_pairs: the undo stack. */
	var removedPairs:Array<Array<Place>> = [];

	/** Number of pairs on the undo stack. */
	public var removedPairCount(get, never):Int;

	/** Builds a Mahjong board from tile positions and face aliases. */
	public function new(places:Array<Place>, aliases:Map<String, String>) {
		this.places = places;
		this.aliases = aliases != null ? aliases : new Map<String, String>();
	}

	function get_removedPairCount():Int {
		return removedPairs.length;
	}

	/** Removed pairs in turn order, with each pair in selection order. */
	public function moveHistory():Array<Int> {
		var moves = [];
		for (pair in removedPairs) {
			moves.push(pair[1].index);
			moves.push(pair[0].index);
		}
		return moves;
	}

	/**
		Verbatim port of `Layout.check_place`: true when `p` is free. A tile on top (|dr|<=1,
		|dc|<=1, higher layer) blocks it; side neighbours (|dr|<=1, |dc|<=2, same or higher layer)
		on both sides block it. Quirks kept on purpose (the deal generator mirrors them).
	**/
	public function checkPlace(p:Place):Bool {
		var left = true;
		var right = true;
		for (t in places) {
			if (t.removed)
				continue;
			if (t.r == p.r && t.c == p.c && t.l == p.l)
				continue;
			if (t.l < p.l)
				continue;
			if (iabs(p.r - t.r) <= 1) {
				if (iabs(p.c - t.c) <= 1 && t.l > p.l)
					return false;
				else if (iabs(p.c - t.c) <= 2) {
					if (p.c < t.c)
						left = false;
					else
						right = false;
				}
			}
		}
		return left || right;
	}

	/** Verbatim port of `Layout.is_equal`: aliased tiles match by alias group, others by name. */
	public function isEqual(a:Place, b:Place):Bool {
		if (aliases.exists(a.tile)) {
			if (aliases.exists(b.tile))
				return aliases.get(a.tile) == aliases.get(b.tile);
			return false;
		}
		return a.tile == b.tile;
	}

	/**
		Whether the selected tile `a` and the clicked tile `b` (both already checked free) can be
		removed together. Mahjong: they match (`isEqual`). `ShisenBoard` also needs a path.
	**/
	public function canMatch(a:Place, b:Place):Bool {
		return isEqual(a, b);
	}

	/**
		Number of distinct matching pairs among the present free tiles (for debugging; unlike
		`countFree`, this is a real pair count).
	**/
	public function freePairCount():Int {
		var counts = new Map<String, Int>();
		for (p in places) {
			if (p.removed || !checkPlace(p))
				continue;
			var key = aliases.exists(p.tile) ? "@" + aliases.get(p.tile) : "=" + p.tile;
			counts.set(key, (counts.exists(key) ? counts.get(key) : 0) + 1);
		}
		var pairs = 0;
		for (c in counts)
			pairs += Std.int(c * (c - 1) / 2);
		return pairs;
	}

	/**
		Verbatim port of `Layout.count_free`. Returns (#free tiles) − (#distinct match groups
		among them), fills `removable` (shuffled) and `freeTiles`, and resets the hint index.
		Returns 0 without touching anything else when `forceFail` is set.
	**/
	public function countFree():Int {
		if (forceFail)
			return 0;
		var cnt = 0;
		var freeKinds:Array<String> = [];
		var free:Array<Place> = [];
		var removableTiles:Array<Place> = [];
		hintIndex = 0;

		for (t in places) {
			if (t.removed)
				continue;
			if (checkPlace(t)) {
				var kind = t.tile;
				if (aliases.exists(kind))
					kind = aliases.get(t.tile);
				if (freeKinds.indexOf(kind) >= 0) {
					cnt += 1;
					if (removableTiles.indexOf(t) < 0)
						removableTiles.push(t);
					for (t2 in free) {
						if (isEqual(t2, t) && removableTiles.indexOf(t2) < 0) {
							removableTiles.push(t2);
							break;
						}
					}
				} else {
					if (aliases.exists(kind))
						freeKinds.push(aliases.get(t.tile));
					else
						freeKinds.push(kind);
					free.push(t);
				}
			}
		}

		shuffle(removableTiles);
		removable = removableTiles;
		freeTiles = free;
		return cnt;
	}

	/** Port of `Layout.check_victory`: true when every place is removed. */
	public function isVictory():Bool {
		for (t in places)
			if (!t.removed)
				return false;
		return true;
	}

	/** Port of `helper.remove`: marks both removed and pushes `[a, b]` on the undo stack. */
	public function removePair(a:Place, b:Place):Void {
		a.removed = true;
		b.removed = true;
		removedPairs.push([a, b]);
	}

	/**
		Port of `helper.find_undo` plus the un-removal done by `tile.init` in field.gd `undo`:
		pops the last pair and marks it present again. Null when nothing was removed.
		Does not call countFree(); the caller does (as field.gd undo does).
	**/
	public function undoPair():Null<Array<Place>> {
		if (removedPairs.length == 0)
			return null;
		var pair = removedPairs.pop();
		for (p in pair)
			p.removed = false;
		return pair;
	}

	/** Clears the undo stack (helper.restart). */
	public function clearUndo():Void {
		removedPairs = [];
	}

	/**
		Port of `helper.find_hint`: `[target, match]` from the removable tiles, or [] if none.
		When `target` is null or not removable, the target cycles through the removable tiles
		by `hintIndex` (advanced by 2 per hint, reset by countFree()).
	**/
	public function findHint(?target:Place):Array<Place> {
		if (removable == null)
			countFree();
		if (removable.length == 0)
			return [];
		if (target == null || removable.indexOf(target) < 0)
			target = removable[hintIndex % removable.length];
		for (t in removable) {
			if (t != target && isEqual(t, target)) {
				hintIndex += 2;
				return [target, t];
			}
		}
		return [];
	}

	/**
		Port of `helper.find_hint_smart` with bug #2 fixed: the running weight is
		`t1.solverWeight + t2.solverWeight` (Godot added t1 twice). Keeps Godot's `<=`
		comparison, so the last best-weighted ordered pair wins. [] if no pair.
	**/
	public function findHintSmart():Array<Place> {
		if (removable == null)
			countFree();
		if (removable.length == 0)
			return [];
		var w = -5;
		var pair:Array<Place> = [];
		for (t1 in removable) {
			for (t2 in removable) {
				if (t1 != t2 && isEqual(t1, t2)) {
					var sum = t1.solverWeight + t2.solverWeight;
					if (w <= sum) {
						w = sum;
						pair = [t1, t2];
					}
				}
			}
		}
		return pair;
	}

	/**
		Port of `helper.calculate_weights` (blockers are cleared before recomputing, decision #2):
		the blockers of p are the present tiles that would block p under check_place geometry
		(on top, or a side neighbour on the same or a higher layer); `solverWeight` of p is the
		number of places that list p among their blockers, i.e. how many tiles p blocks.
	**/
	public function calculateWeights():Void {
		var weight = [for (_ in 0...places.length) 0];
		for (p in places) {
			for (ti in 0...places.length) {
				var t = places[ti];
				if (t.removed)
					continue;
				if (t.r == p.r && t.c == p.c && t.l == p.l)
					continue;
				if (t.l < p.l)
					continue;
				if (iabs(p.r - t.r) <= 1) {
					if ((iabs(p.c - t.c) <= 1 && t.l > p.l) || iabs(p.c - t.c) <= 2)
						weight[ti]++;
				}
			}
		}
		for (i in 0...places.length)
			places[i].solverWeight = weight[i];
	}

	/** Fisher-Yates with `random`, standing in for Godot's Array.shuffle(). */
	function shuffle(a:Array<Place>):Void {
		var i = a.length - 1;
		while (i > 0) {
			var j = random(i + 1);
			var tmp = a[i];
			a[i] = a[j];
			a[j] = tmp;
			i--;
		}
	}

	static inline function iabs(v:Int):Int {
		return v < 0 ? -v : v;
	}
}
