package qenomj.core;

/**
	One tile position of a layout. `r` and `c` count half-tiles (a tile covers
	rows r..r+1 and columns c..c+1), `l` is the layer. Ported from place.gd.
**/
class Place {
	/** Row in half-tile units. */
	public var r:Int;
	/** Column in half-tile units. */
	public var c:Int;
	/** Vertical layer, starting at zero. */
	public var l:Int;

	/** Tile kind name, e.g. "bamboo3", "flowers2". Empty until a deal is made. */
	public var tile:String;

	/** Whether the tile has been removed from play. */
	public var removed:Bool = false;

	/** Index of this place in its layout's places array (stable for one layout). */
	public var index:Int = -1;

	/** How many tiles this one blocks; used by smart hints. Starts at `l` as in place.gd. */
	public var solverWeight:Int;

	/** Creates a tile position with an optional initial face. */
	public function new(r:Int, c:Int, l:Int, tile:String = "") {
		this.r = r;
		this.c = c;
		this.l = l;
		this.tile = tile;
		solverWeight = l;
	}

	/** Same text as place.gd `_to_string`: "%02d%02d%02d" of r, c, l. */
	public function toString():String {
		return StringTools.lpad(Std.string(r), "0", 2) + StringTools.lpad(Std.string(c), "0", 2) + StringTools.lpad(Std.string(l), "0", 2);
	}
}
