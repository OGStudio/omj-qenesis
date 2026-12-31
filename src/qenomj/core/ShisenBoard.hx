package qenomj.core;

/**
	Shisen-Sho rules on a grid of `cols` x `rows` cells, `layers` tiles high.

	A tile in cell (row, col) of layer `l` is the place with `r = 2 * row`, `c = 2 * col`, `l`
	(places count half-tiles, like the mahjong layouts, so `BoardView` lays them out unchanged).
	A present tile can be selected unless a present tile lies on it (a higher layer of its
	cell). Two such tiles are removed when they match (`isEqual`, aliases included) and a path
	of at most three straight segments (two turns) joins them. The path may leave the grid by
	one cell on any side, i.e. run around the board.

	Layers: the line leaves the higher tile at its height and may drop down, never climb. It
	therefore runs at the height `max(a.l, b.l)` and drops onto the lower tile at its end; a
	cell is passable when it holds no present tile at that height or above. Two tiles of the
	same layer thus need a path through cells no higher than themselves (layer 0: empty
	cells), while a higher tile can reach over lower stacks. On a flat grid this is the usual
	rule. The drop counts as a turn: tiles of different layers are joined by at most one turn
	in the grid plane plus the drop (dropping earlier, at a corner or on the way, never joins
	tiles that dropping at the end cannot).

	With `gravity` (Shisen-Sho with gravity), tiles also move after each removal (see the
	field).

	`countFree` returns the number of removable pairs, which is also the "possible moves"
	counter in this mode.
**/
class ShisenBoard extends Board {
	/** Grid width in cells. */
	public var cols(default, null):Int;

	/** Grid height in cells. */
	public var rows(default, null):Int;

	/** Layers (highest `Place.l` + 1). */
	public var layers(default, null):Int;

	/** The removable pairs found by the last `countFree` (shuffled). */
	public var pairs(default, null):Array<Array<Place>> = [];

	/** Smart look-ahead is valid only for the current arrangement and shuffled pair order. */
	var smartPair:Null<Array<Place>>;

	/** Padded grid width (`cols + 2`): column 0 and `cols + 1` are the free border. */
	var gw:Int;

	/** Padded grid height (`rows + 2`). */
	var gh:Int;

	/**
		Shisen-Sho with gravity: after a pair is removed, the tiles above each removed tile in
		its column (lower rows) move down one row (`Place.r` changes; layers stay), so a column
		that had no gap gets none. On stacks, a removed tile of layer L moves the part of each
		stack beyond it from layer L up, as a block, into the row in front, row after row; the
		first stack that does not reach layer L (and everything beyond it) stays, so no tile
		ever floats. Undo moves them back.
	**/
	public var gravity(default, null):Bool;

	/**
		Gravity moves per removed pair, parallel to the undo stack: `[place index, rows moved]`
		flattened, for `undoPair`.
	**/
	var gravityMoves:Array<Array<Int>> = [];

	/**
		Place index per padded cell and layer (`cell * layers + l`), -1 for the border and holes.
		When a removed and a present tile share a cell (gravity), the present one is kept.
	**/
	var stack:Array<Int>;

	/** Builds a Shisen-Sho grid with optional gravity. */
	public function new(places:Array<Place>, aliases:Map<String, String>, cols:Int, rows:Int, gravity:Bool = false) {
		super(places, aliases);
		this.cols = cols;
		this.rows = rows;
		this.gravity = gravity;
		gw = cols + 2;
		gh = rows + 2;
		layers = 1;
		for (p in places)
			if (p.l + 1 > layers)
				layers = p.l + 1;
		refreshStack();
	}

	/** Rebuilds `stack` from the place positions: removed tiles first, present tiles over them. */
	function refreshStack():Void {
		stack = [for (_ in 0...gw * gh * layers) -1];
		for (pass in 0...2)
			for (i in 0...places.length) {
				var p = places[i];
				if (p.removed != (pass == 0))
					continue;
				var gr = (p.r >> 1) + 1;
				var gc = (p.c >> 1) + 1;
				if (gr >= 1 && gr <= rows && gc >= 1 && gc <= cols && p.l >= 0)
					stack[(gr * gw + gc) * layers + p.l] = i;
			}
	}

	/** Removes the pair; with `gravity`, then drops the tiles above each of them (see `gravity`). */
	override public function removePair(a:Place, b:Place):Void {
		smartPair = null;
		super.removePair(a, b);
		if (!gravity)
			return;
		var moves:Array<Int> = [];
		var moved = new Map<Int, Int>();
		var order = a.r <= b.r ? [a, b] : [b, a];
		for (gone in order) {
			var r = gone.r - 2;
			while (r >= 0) {
				var segment = [for (i in 0...places.length) if (!places[i].removed && places[i].c == gone.c && places[i].r == r && places[i].l >= gone.l) i];
				if (segment.length == 0)
					break;
				for (i in segment) {
					places[i].r += 2;
					moved.set(i, (moved.exists(i) ? moved.get(i) : 0) + 1);
				}
				r -= 2;
			}
		}
		for (i => n in moved) {
			moves.push(i);
			moves.push(n);
		}
		gravityMoves.push(moves);
		refreshStack();
	}

	/** Undoes the last pair; with `gravity`, first moves the dropped tiles back up. */
	override public function undoPair():Null<Array<Place>> {
		smartPair = null;
		if (gravity && removedPairCount > 0) {
			var moves = gravityMoves.pop();
			if (moves != null) {
				var k = 0;
				while (k + 1 < moves.length) {
					places[moves[k]].r -= moves[k + 1] * 2;
					k += 2;
				}
			}
		}
		var pair = super.undoPair();
		if (gravity)
			refreshStack();
		return pair;
	}

	/** Clears the undo stack (and the gravity moves kept with it). */
	override public function clearUndo():Void {
		super.clearUndo();
		gravityMoves = [];
	}

	/** A present tile with no present tile on it can be selected. */
	override public function checkPlace(p:Place):Bool {
		return !p.removed && !isCovered(p);
	}

	/** Whether a present tile lies on `p` (in a higher layer of its cell). */
	public function isCovered(p:Place):Bool {
		var base = (((p.r >> 1) + 1) * gw + (p.c >> 1) + 1) * layers;
		for (l in p.l + 1...layers) {
			var i = stack[base + l];
			if (i >= 0 && !places[i].removed)
				return true;
		}
		return false;
	}

	/** Two different selectable tiles match and a path with at most two turns joins them. */
	override public function canMatch(a:Place, b:Place):Bool {
		return a != b && checkPlace(a) && checkPlace(b) && isEqual(a, b) && path(a, b) != null;
	}

	/**
		The joining path of `a` and `b` as its corner cells, start and end included, in padded
		grid coordinates `[row0, col0, row1, col1, ...]` (row/col 0 and rows+1/cols+1 are
		outside the board). The line runs at the height of the higher tile, with one turn less
		when the layers differ (see the class notes). Null when there is none. Does not check
		that the tiles match or are free.
	**/
	public function path(a:Place, b:Place, existenceOnly:Bool = false):Null<Array<Int>> {
		var height = a.l > b.l ? a.l : b.l;
		return findPath(gw, gh, function(r, c) return topLayer(r * gw + c) < height, (a.r >> 1) + 1, (a.c >> 1) + 1, (b.r >> 1) + 1,
			(b.c >> 1) + 1, maxTurns(a.l, b.l), existenceOnly);
	}

	/** Turns allowed in the grid plane between tiles of layers `la` and `lb`: the drop takes one. */
	public static inline function maxTurns(la:Int, lb:Int):Int {
		return la == lb ? 2 : 1;
	}

	/** Highest layer of a present tile in a padded cell, -1 when it has none. */
	function topLayer(cell:Int):Int {
		var base = cell * layers;
		var l = layers - 1;
		while (l >= 0) {
			var i = stack[base + l];
			if (i >= 0 && !places[i].removed)
				return l;
			l--;
		}
		return -1;
	}

	/**
		Finds removable pairs: every two selectable (present, uncovered) matching tiles joined
		by a path. Fills `pairs` (shuffled with `random`), `removable` (the tiles of those
		pairs) and `freeTiles` (the same list), resets the hint index and returns the number of pairs. 0 when `forceFail`.
	**/
	override public function countFree():Int {
		smartPair = null;
		if (forceFail)
			return 0;
		hintIndex = 0;
		var found:Array<Array<Place>> = [];
		scanPairs(found);
		shuffleList(found);
		pairs = found;
		var tiles:Array<Place> = [];
		for (pair in found)
			for (p in pair)
				if (tiles.indexOf(p) < 0)
					tiles.push(p);
		removable = tiles;
		freeTiles = tiles;
		return found.length;
	}

	/** Number of removable pairs on the board now. */
	override public function freePairCount():Int {
		return scanPairs();
	}

	/**
		Hint: with `target` in a removable pair, that pair (target first); otherwise the
		removable pairs in turn (the hint index advances by one per call and is reset by
		`countFree`). [] when nothing can be removed.
	**/
	override public function findHint(?target:Place):Array<Place> {
		if (pairs.length == 0)
			return [];
		if (target != null) {
			for (pair in pairs) {
				if (pair[0] == target)
					return [target, pair[1]];
				if (pair[1] == target)
					return [target, pair[0]];
			}
		}
		var pair = pairs[hintIndex % pairs.length];
		hintIndex++;
		return [pair[0], pair[1]];
	}

	/**
		Smart hint: the removable pair that leaves the most removable pairs after it is taken
		(a one-move look-ahead). Ties go to a pair whose tiles are the last two of their kind,
		then to the earlier pair. [] when nothing can be removed.
	**/
	override public function findHintSmart():Array<Place> {
		if (pairs.length == 0)
			return [];
		if (smartPair != null)
			return smartPair.copy();
		var best:Array<Place> = null;
		var bestScore = -1;
		for (pair in pairs) {
			removePair(pair[0], pair[1]);
			var score = scanPairs() * 2;
			undoPair();
			if (presentOfKind(pair[0]) == 2)
				score += 1;
			if (score > bestScore) {
				bestScore = score;
				best = pair;
			}
		}
		smartPair = best;
		return best.copy();
	}

	/** Smart hints here look ahead by pairs, not by weights: every weight is 0. */
	override public function calculateWeights():Void {
		for (p in places)
			p.solverWeight = 0;
	}

	/** Count legal pairs without allocating a pair list for each simulated move. */
	function scanPairs(?out:Array<Array<Place>>):Int {
		var groups = new Map<String, Array<Place>>();
		var keys:Array<String> = [];
		for (p in places) {
			if (!checkPlace(p))
				continue;
			var k = matchKey(p);
			var g = groups.get(k);
			if (g == null) {
				g = [];
				groups.set(k, g);
				keys.push(k);
			}
			g.push(p);
		}
		var count = 0;
		for (k in keys) {
			var g = groups.get(k);
			for (i in 0...g.length)
				for (j in i + 1...g.length)
					if (path(g[i], g[j], true) != null) {
						count++;
						if (out != null)
							out.push([g[i], g[j]]);
					}
		}
		return count;
	}

	/** Present tiles that match `p` (itself included). */
	function presentOfKind(p:Place):Int {
		var n = 0;
		for (t in places)
			if (!t.removed && isEqual(t, p))
				n++;
		return n;
	}

	/** Match group of a tile: its alias group, or its own name. */
	function matchKey(p:Place):String {
		return aliases.exists(p.tile) ? "@" + aliases.get(p.tile) : "=" + p.tile;
	}

	function shuffleList<T>(a:Array<T>):Void {
		var i = a.length - 1;
		while (i > 0) {
			var j = random(i + 1);
			var tmp = a[i];
			a[i] = a[j];
			a[j] = tmp;
			i--;
		}
	}

	// Internal sentinel for existence checks. The normal path API still returns fresh corners.
	static final CONNECTED:Array<Int> = [];

	/**
		The Shisen-Sho path search on a padded `w` x `h` grid, where `empty(r, c)` tells whether a
		cell inside it is free (the border cells must report free). Cells outside the padded
		grid are never used. Returns the corners of a path with at most `maxTurns` turns (0..2)
		from (ra, ca) to (rb, cb), ends included, as `[r, c, r, c, ...]`, or null. The two end
		cells themselves are not tested.
	**/
	public static function findPath(w:Int, h:Int, empty:(Int, Int) -> Bool, ra:Int, ca:Int, rb:Int, cb:Int, maxTurns:Int = 2,
			existenceOnly:Bool = false):Null<Array<Int>> {
		if (ra == rb && ca == cb)
			return null;
		inline function rowClear(r:Int, c1:Int, c2:Int):Bool {
			var lo = c1 < c2 ? c1 : c2;
			var hi = c1 < c2 ? c2 : c1;
			var ok = true;
			var c = lo + 1;
			while (ok && c < hi) {
				if (!empty(r, c))
					ok = false;
				c++;
			}
			return ok;
		}
		inline function colClear(c:Int, r1:Int, r2:Int):Bool {
			var lo = r1 < r2 ? r1 : r2;
			var hi = r1 < r2 ? r2 : r1;
			var ok = true;
			var r = lo + 1;
			while (ok && r < hi) {
				if (!empty(r, c))
					ok = false;
				r++;
			}
			return ok;
		}
		if (ra == rb && rowClear(ra, ca, cb))
			return existenceOnly ? CONNECTED : [ra, ca, rb, cb];
		if (ca == cb && colClear(ca, ra, rb))
			return existenceOnly ? CONNECTED : [ra, ca, rb, cb];
		if (maxTurns < 1)
			return null;
		if (ra != rb && ca != cb) {
			if (empty(ra, cb) && rowClear(ra, ca, cb) && colClear(cb, ra, rb))
				return existenceOnly ? CONNECTED : [ra, ca, ra, cb, rb, cb];
			if (empty(rb, ca) && colClear(ca, ra, rb) && rowClear(rb, ca, cb))
				return existenceOnly ? CONNECTED : [ra, ca, rb, ca, rb, cb];
		}
		if (maxTurns < 2)
			return null;
		var best:Array<Int> = null;
		var bestLen = 0x7FFFFFFF;
		for (r in 0...h) {
			if (r == ra || r == rb)
				continue;
			if (empty(r, ca) && empty(r, cb) && colClear(ca, ra, r) && rowClear(r, ca, cb) && colClear(cb, r, rb)) {
				if (existenceOnly)
					return CONNECTED;
				var len = iabs(r - ra) + iabs(cb - ca) + iabs(rb - r);
				if (len < bestLen) {
					bestLen = len;
					best = [ra, ca, r, ca, r, cb, rb, cb];
				}
			}
		}
		for (c in 0...w) {
			if (c == ca || c == cb)
				continue;
			if (empty(ra, c) && empty(rb, c) && rowClear(ra, ca, c) && colClear(c, ra, rb) && rowClear(rb, c, cb)) {
				if (existenceOnly)
					return CONNECTED;
				var len = iabs(c - ca) + iabs(rb - ra) + iabs(cb - c);
				if (len < bestLen) {
					bestLen = len;
					best = [ra, ca, ra, c, rb, c, rb, cb];
				}
			}
		}
		return best;
	}

	static inline function iabs(v:Int):Int {
		return v < 0 ? -v : v;
	}
}
