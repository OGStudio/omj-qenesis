package qenomj.editor;

import qenomj.core.Place;

/** One tile of a layout being edited: its anchor (top-left half-cell) and its level. */
typedef EditTile = {
	/** Column in half-tile units. */
	var c:Int;
	/** Row in half-tile units. */
	var r:Int;
	/** Vertical layer, starting at zero. */
	var l:Int;
}

/**
	The layout edited by the Layout creator: a board of `cols` x `rows` half-cells (two per
	tile side, the units of `Place.c` / `Place.r` and of `LayoutInfo.w` / `h`) and `depth`
	levels. A tile covers 2x2 half-cells from its anchor.

	Ported from the PyQt / Qenesis layout editor (`mjedit.model.MahjongLayout`): a new tile goes
	on top of the highest pile it overlaps, so tiles can bridge two piles as in KMahjongg
	layouts. Unlike that editor, which removed the top tile anchored at the clicked cell, the 3D
	creator removes the exact tile under the pointer (`removeTile`).
**/
class LayoutModel {
	/** Board width of a new layout, in half-cells (the size of most OMJ layouts). */
	public static inline final DEFAULT_COLS:Int = 30;

	/** Board height of a new layout, in half-cells. */
	public static inline final DEFAULT_ROWS:Int = 16;

	/** Levels of a new layout. */
	public static inline final DEFAULT_DEPTH:Int = 5;

	static inline final STRIDE:Int = 1024;

	/** Board width in half-cells (even). */
	public var cols(default, null):Int;

	/** Board height in half-cells (even). */
	public var rows(default, null):Int;

	/** Number of levels a pile may reach. */
	public var depth(default, null):Int;

	/** Number of placed tiles. */
	public var tileCount(get, never):Int;

	var placed:Array<EditTile> = [];
	var occupied:Map<Int, Bool> = new Map();

	/** Creates an empty layout grid with the given dimensions. */
	public function new(cols:Int = DEFAULT_COLS, rows:Int = DEFAULT_ROWS, depth:Int = DEFAULT_DEPTH) {
		this.cols = cols;
		this.rows = rows;
		this.depth = depth;
	}

	inline function get_tileCount():Int
		return placed.length;

	/** The placed tiles, lower levels first, then rows, then columns. The array is a copy. */
	public function tiles():Array<EditTile> {
		var result = placed.copy();
		haxe.ds.ArraySort.sort(result, (a, b) -> a.l != b.l ? a.l - b.l : (a.r != b.r ? a.r - b.r : a.c - b.c));
		return result;
	}

	/** Whether a tile is anchored at (`c`, `r`) on level `l`. */
	public inline function hasTile(c:Int, r:Int, l:Int):Bool
		return occupied.exists(tileKey(c, r, l));

	/** Whether a tile anchored at (`c`, `r`) lies wholly on the board. */
	public function isValidAnchor(c:Int, r:Int):Bool
		return c >= 0 && r >= 0 && c <= cols - 2 && r <= rows - 2;

	/** The nearest column at which a tile lies wholly on the board. */
	public function clampCol(c:Int):Int
		return c < 0 ? 0 : (c > cols - 2 ? cols - 2 : c);

	/** The nearest row at which a tile lies wholly on the board. */
	public function clampRow(r:Int):Int
		return r < 0 ? 0 : (r > rows - 2 ? rows - 2 : r);

	/**
		The level a tile anchored at (`c`, `r`) would be placed on: one above the highest tile
		it overlaps (any tile anchored within one half-cell of it), 0 on the bare table.
	**/
	public function pileHeight(c:Int, r:Int):Int {
		var result = 0;
		for (t in placed)
			if (t.l + 1 > result && t.c > c - 2 && t.c < c + 2 && t.r > r - 2 && t.r < r + 2)
				result = t.l + 1;
		return result;
	}

	/**
		Whether a tile anchored at (`c`, `r`) can go exactly on level `l`: on the board, within the
		depth, and resting there, i.e. the highest tile it overlaps is on level `l - 1` (the bare
		table for level 0), so it neither overlaps a tile of its own level nor floats.
	**/
	public function canPlaceAt(c:Int, r:Int, l:Int):Bool
		return isValidAnchor(c, r) && l >= 0 && l < depth && pileHeight(c, r) == l;

	/** Places a tile anchored at (`c`, `r`) on top of what it overlaps. Returns its level, or -1 when the pile is full or the anchor is off the board. */
	public function placeTile(c:Int, r:Int):Int {
		if (!isValidAnchor(c, r))
			return -1;
		var l = pileHeight(c, r);
		if (l >= depth)
			return -1;
		addTile(c, r, l);
		return l;
	}

	/** Adds a tile at an exact position, as a loaded map states it, whatever lies around it. */
	public function addTile(c:Int, r:Int, l:Int):Void {
		var key = tileKey(c, r, l);
		if (occupied.exists(key))
			return;
		occupied.set(key, true);
		placed.push({c: c, r: r, l: l});
		if (l + 1 > depth)
			depth = l + 1;
	}

	/** Removes the tile anchored at (`c`, `r`) on level `l`. Returns whether there was one. */
	public function removeTile(c:Int, r:Int, l:Int):Bool {
		if (!occupied.remove(tileKey(c, r, l)))
			return false;
		for (i in 0...placed.length)
			if (placed[i].c == c && placed[i].r == r && placed[i].l == l) {
				placed.splice(i, 1);
				break;
			}
		return true;
	}

	/** Removes every tile. */
	public function clear():Void {
		placed = [];
		occupied.clear();
	}

	/**
		Fits the board to the tiles: their bounding box plus one tile (2 half-cells) on every
		side, at most `maxCols` x `maxRows` (a layout already wider than that keeps its own
		width, margin-less). The tiles move so the margin is even on both sides (when the
		maximum cuts it, the leftover is split). An empty layout gets the default size.
		Placing a tile in the margin ring therefore grows the board by a tile, and removing
		tiles shrinks it again.
		@return how far the tiles moved, in half-cells.
	**/
	public function fit(maxCols:Int, maxRows:Int):{dc:Int, dr:Int} {
		if (placed.length == 0) {
			cols = DEFAULT_COLS;
			rows = DEFAULT_ROWS;
			return {dc: 0, dr: 0};
		}
		var minC = placed[0].c, maxC = placed[0].c, minR = placed[0].r, maxR = placed[0].r;
		for (t in placed) {
			if (t.c < minC) minC = t.c;
			if (t.c > maxC) maxC = t.c;
			if (t.r < minR) minR = t.r;
			if (t.r > maxR) maxR = t.r;
		}
		inline function size(extent:Int, max:Int):Int {
			var withMargin = extent + 2 * MARGIN;
			return withMargin <= max ? withMargin : (extent > max ? extent : max);
		}
		var w = maxC + 2 - minC, h = maxR + 2 - minR;
		var newCols = size(w, maxCols), newRows = size(h, maxRows);
		var dc = Std.int((newCols - w) / 2) - minC;
		var dr = Std.int((newRows - h) / 2) - minR;
		cols = newCols;
		rows = newRows;
		if (dc != 0 || dr != 0) {
			var old = placed;
			placed = [];
			occupied.clear();
			for (t in old)
				addTile(t.c + dc, t.r + dr, t.l);
		}
		return {dc: dc, dr: dr};
	}

	/** Free border `fit` keeps around the tiles, in half-cells (one tile). */
	public static inline final MARGIN:Int = 2;

	/** A copy of this layout (for undo). */
	public function copy():LayoutModel {
		var m = new LayoutModel(cols, rows, depth);
		for (t in placed)
			m.addTile(t.c, t.r, t.l);
		return m;
	}

	/**
		The tiles as game places, in `tiles()` order (lower levels first) with `index` set
		0..n-1 and no faces (`tile` empty): the order KMahjongg maps import in.
	**/
	public function toPlaces():Array<Place> {
		var result:Array<Place> = [];
		for (t in tiles()) {
			var p = new Place(t.r, t.c, t.l);
			p.index = result.length;
			result.push(p);
		}
		return result;
	}

	/**
		A layout holding `places` (parsed from a map of `cols` x `rows` half-cells), at least
		`minDepth` levels deep. Places off the board widen it, so nothing is lost.
	**/
	public static function fromPlaces(places:Array<Place>, cols:Int, rows:Int, minDepth:Int = DEFAULT_DEPTH):LayoutModel {
		var depth = minDepth;
		for (p in places) {
			if (p.c + 2 > cols)
				cols = p.c + 2;
			if (p.r + 2 > rows)
				rows = p.r + 2;
			if (p.l + 1 > depth)
				depth = p.l + 1;
		}
		var m = new LayoutModel(cols + (cols & 1), rows + (rows & 1), depth);
		for (p in places)
			if (p.c >= 0 && p.r >= 0 && p.l >= 0)
				m.addTile(p.c, p.r, p.l);
		return m;
	}

	static inline function tileKey(c:Int, r:Int, l:Int):Int
		return l * STRIDE * STRIDE + (r + 1) * STRIDE + (c + 1);
}
