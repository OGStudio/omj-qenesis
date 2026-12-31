package qenomj.editor;

import qenomj.core.Place;
import qenomj.render.BoardView;

/** What a left press and drag does in the Layout creator. */
enum CreatorTool {
	/** Paints tiles along the drag, on the level the stroke started on. */
	Place;

	/** Erases tiles along the drag, on the level of the first tile it hit. */
	Remove;

	/** Turns the camera, as in a game. */
	Camera;
}

/**
	The Layout creator's state and its work in the 3D scene: the edited `LayoutModel`, its
	name, the tool, undo, and the board, grid and cursor in `BoardView`.

	The workflow is the old layout editor's (`mjedit`): tiles go on top of the piles under the
	pointer, can be taken off again, and the layout is saved as a QMJL map. Here it happens
	on the game table itself, seen through the game camera: the cursor is a see-through ghost
	tile where the next tile would land, and tiles show their level by their face (one dot per
	level, `kindFor`) besides the game's odd-level tint.

	Editing is done in strokes (`beginStroke`, `strokeTo`, `endStroke`): a press with the
	Place tool puts a tile on top of the pile under the pointer, and that tile's level becomes
	the stroke's level; dragging then paints tiles along the pointer's path wherever a tile can
	rest on exactly that level (`LayoutModel.canPlaceAt`: on the board, not overlapping a tile of
	that level, supported from below), so a drag across the table lays a row, and a drag over a
	row lays the next level on it. Removing works the same way: the first tile the stroke hits
	sets the level and only tiles of that level are erased. A stroke is one undo step. The
	Camera tool leaves the drag to the camera (the owner routes it).

	The board fits itself to the layout after every change (`LayoutModel.fit`): the tiles'
	bounding box plus one tile on every side, up to `MAX_COLS` x `MAX_ROWS`. A tile placed in
	that border grows the board by a tile on that side, also in the middle of a stroke, and
	removing tiles shrinks it again; the view offset (`viewC`, `viewR`) keeps the tiles still
	meanwhile.

	Placing at a press finds the pile under the pointer from the top down: for each level, from
	the top, the pointer's ray meets the plane a tile of that level rests on; the first level
	whose anchor there holds a pile exactly that high is where the tile goes. So pointing at the
	top of a stack stacks on it, and pointing at the table between stacks puts the tile there.
	Removing takes the exact tile under the pointer (the game's tile picking).
**/
class LayoutCreator {
	/** Undo steps kept. */
	static inline final MAX_UNDO:Int = 200;

	/** Largest screen step (pixels) between the points a drag is applied at, so a fast drag leaves no gaps. */
	static inline final STROKE_STEP:Float = 6;

	/** Largest board the creator grows a layout to, in half-cells (`LayoutModel.fit`); it fits on the table. */
	public static inline final MAX_COLS:Int = 40;

	/** Maximum row count in the creator grid. */
	public static inline final MAX_ROWS:Int = 20;

	/** Name of an untitled layout (translation key). */
	public static inline final UNTITLED:String = "Untitled layout";

	/** The edited layout. */
	public var model(default, null):LayoutModel;

	/** Name of the layout, "" while untitled. */
	public var name:String = "";

	/** Id of the bundled map or library entry this draft came from, or null. */
	public var fileId:Null<String> = null;

	/** What a left press and drag does. */
	public var tool:CreatorTool = Place;

	/** Whether the layout changed since it was opened, created or saved. */
	public var dirty(default, null):Bool = false;

	/** Whether the board, grid and cursor are shown (`show` / `hide`). */
	public var shown(default, null):Bool = false;

	/** Number of tiles of the layout. */
	public var tileCount(get, never):Int;

	/** The name to show: `name`, or `UNTITLED`. */
	public var displayName(get, never):String;

	/** Whether a stroke is in progress. */
	public var stroking(get, never):Bool;

	final board:BoardView;
	var undoStack:Array<LayoutModel> = [];

	/** Places of the built board, by tile index (`model.toPlaces()` at the last rebuild). */
	var places:Array<Place> = [];

	/**
		Where the board's top-left half-cell sits in the view: the creator builds the tiles,
		grid and ghost in a fixed `MAX_COLS` x `MAX_ROWS` frame centred on the table, and a
		layout half-cell (c, r) is drawn at (c + viewC, r + viewR). When the board grows or
		shrinks, the offset takes up the tiles' move, so nothing shifts under the pointer; it
		changes on its own only to keep the board inside the frame, and is centred again when
		a layout is opened, undone or cleared.
	**/
	var viewC:Int = 0;

	var viewR:Int = 0;

	/** Tile highlighted as the one the remove tool would take, or -1. */
	var hoverIndex:Int = -1;

	/**
		The stroke in progress: whether it removes, its level (-1 until its first tile set
		it), the last screen point applied, and whether its undo step was taken.
	**/
	var stroke:Null<{remove:Bool, level:Int, x:Float, y:Float, saved:Bool}> = null;

	/** Creates an editor backed by the given board view. */
	public function new(board:BoardView) {
		this.board = board;
		model = new LayoutModel();
		centerView();
	}

	inline function get_tileCount():Int
		return model.tileCount;

	function get_displayName():String
		return name != "" ? name : UNTITLED;

	inline function get_stroking():Bool
		return stroke != null;

	/** Tile face of `level`: one dot per level ("dots1" on the table ... "dots9"). */
	public static function kindFor(level:Int):String
		return "dots" + (level < 0 ? 1 : (level > 8 ? 9 : level + 1));

	/** Shows the edited layout on the table with the grid. */
	public function show():Void {
		shown = true;
		rebuild();
	}

	/** Hides the grid and the cursor (the board itself is the owner's to clear); ends a stroke. */
	public function hide():Void {
		stroke = null;
		shown = false;
		hoverIndex = -1;
		board.hideGhost();
		board.hideGrid();
	}

	/** Starts editing `next` with fresh undo history. A received copy starts unsaved. */
	public function load(next:LayoutModel, name:String, fileId:Null<String>, unsaved:Bool = false):Void {
		stroke = null;
		model = next;
		model.fit(MAX_COLS, MAX_ROWS);
		centerView();
		this.name = name;
		this.fileId = fileId;
		undoStack = [];
		dirty = unsaved;
		if (shown)
			show();
	}

	/** The draft was saved in My Layouts under `name`. */
	public function markSaved(name:String, id:String):Void {
		this.name = name;
		fileId = id;
		dirty = false;
	}

	/** The library entry was deleted. Keep the editor's copy as an unsaved draft. */
	public function unlink():Void {
		fileId = null;
		dirty = true;
	}

	/**
		Moves the cursor to the screen point (scene pixels): the ghost tile where a press (or,
		during a stroke, the drag) would place one, or the highlight on the tile the remove
		tool would take. `snap` keeps the ghost on whole-tile positions. The Camera tool shows
		no cursor; neither does a point where nothing would happen.
	**/
	public function hover(camera:h3d.Camera, x:Float, y:Float, snap:Bool):Void {
		if (!shown)
			return;
		var removing = stroke != null ? stroke.remove : tool == Remove;
		if (removing) {
			board.hideGhost();
			var index = board.pick(camera, x, y);
			if (index >= 0 && stroke != null && stroke.level >= 0 && places[index].l != stroke.level)
				index = -1;
			setHover(index);
			return;
		}
		setHover(-1);
		if (stroke == null && tool == Camera) {
			board.hideGhost();
			return;
		}
		var target = stroke != null && stroke.level >= 0 ? levelTarget(camera, x, y, stroke.level, snap) : placeTarget(camera, x, y, snap);
		if (target == null)
			board.hideGhost();
		else
			board.showGhost(target.c + viewC, target.r + viewR, target.l, MAX_COLS, MAX_ROWS, kindFor(target.l));
	}

	/** Hides the cursor (the pointer left the table or a dialog opened). */
	public function hideCursor():Void {
		board.hideGhost();
		setHover(-1);
	}

	/**
		Starts a stroke at the screen point: paints (`remove` false) or erases there, and goes on
		along `strokeTo`. Returns whether the layout changed.
	**/
	public function beginStroke(camera:h3d.Camera, x:Float, y:Float, remove:Bool, snap:Bool):Bool {
		if (!shown)
			return false;
		stroke = {remove: remove, level: -1, x: x, y: y, saved: false};
		var changed = applyAt(camera, x, y, snap, []);
		hover(camera, x, y, snap);
		return changed;
	}

	/**
		Drags the stroke to the screen point: every point of the way, at most `STROKE_STEP`
		pixels apart, paints or erases on the stroke's level. Returns whether the layout changed.
	**/
	public function strokeTo(camera:h3d.Camera, x:Float, y:Float, snap:Bool):Bool {
		if (stroke == null || !shown)
			return false;
		var dx = x - stroke.x, dy = y - stroke.y;
		var steps = Std.int(Math.ceil(Math.sqrt(dx * dx + dy * dy) / STROKE_STEP));
		if (steps < 1)
			steps = 1;
		var dropped:Array<{c:Int, r:Int, l:Int}> = [];
		var changed = false;
		var x0 = stroke.x, y0 = stroke.y;
		for (i in 1...steps + 1) {
			var k = i / steps;
			if (applyStep(camera, x0 + dx * k, y0 + dy * k, snap, dropped))
				changed = true;
		}
		stroke.x = x;
		stroke.y = y;
		if (changed)
			finishChange(dropped);
		hover(camera, x, y, snap);
		return changed;
	}

	/** Ends the stroke in progress, if any. */
	public function endStroke():Void {
		stroke = null;
	}

	/** Takes back the last change (a whole stroke). Returns false when there is nothing to undo. */
	public function undo():Bool {
		stroke = null;
		var previous = undoStack.pop();
		if (previous == null)
			return false;
		model = previous;
		model.fit(MAX_COLS, MAX_ROWS);
		centerView();
		finishChange([]);
		return true;
	}

	/** Removes every tile (undoable). Returns false when the board was empty. */
	public function clear():Bool {
		stroke = null;
		if (model.tileCount == 0)
			return false;
		pushUndo();
		model.clear();
		model.fit(MAX_COLS, MAX_ROWS);
		centerView();
		finishChange([]);
		return true;
	}


	/** One point of a stroke, then the board rebuilt if it changed. */
	function applyAt(camera:h3d.Camera, x:Float, y:Float, snap:Bool, dropped:Array<{c:Int, r:Int, l:Int}>):Bool {
		if (!applyStep(camera, x, y, snap, dropped))
			return false;
		finishChange(dropped);
		return true;
	}

	/**
		Paints or erases at one point of the stroke without rebuilding the board. The first
		tile placed or hit sets the stroke's level. Placed tiles are added to `dropped`.
	**/
	function applyStep(camera:h3d.Camera, x:Float, y:Float, snap:Bool, dropped:Array<{c:Int, r:Int, l:Int}>):Bool {
		if (stroke.remove) {
			var index = board.pick(camera, x, y);
			if (index < 0 || index >= places.length)
				return false;
			var p = places[index];
			if (stroke.level >= 0 && p.l != stroke.level)
				return false;
			if (!model.hasTile(p.c, p.r, p.l))
				return false;
			stroke.level = p.l;
			saveUndo();
			model.removeTile(p.c, p.r, p.l);
			refit(dropped);
			return true;
		}
		var target = stroke.level >= 0 ? levelTarget(camera, x, y, stroke.level, snap) : placeTarget(camera, x, y, snap);
		if (target == null)
			return false;
		stroke.level = target.l;
		saveUndo();
		model.addTile(target.c, target.r, target.l);
		dropped.push(target);
		refit(dropped);
		return true;
	}

	/**
		After a tile came or went: fits the board (`LayoutModel.fit`) and moves the view
		offset by the opposite of the tiles' move, so they stay where they are on the table;
		the board places and `dropped` follow the move.
	**/
	function refit(dropped:Array<{c:Int, r:Int, l:Int}>):Void {
		var move = model.fit(MAX_COLS, MAX_ROWS);
		if (move.dc != 0 || move.dr != 0) {
			viewC -= move.dc;
			viewR -= move.dr;
			for (p in places) {
				p.c += move.dc;
				p.r += move.dr;
			}
			for (d in dropped) {
				d.c += move.dc;
				d.r += move.dr;
			}
		}
		clampView();
	}

	/** Centres the board in the view frame. */
	function centerView():Void {
		viewC = Std.int((MAX_COLS - model.cols) / 2);
		viewR = Std.int((MAX_ROWS - model.rows) / 2);
	}

	/** Keeps the board inside the view frame (centred when it is larger, a wide opened layout). */
	function clampView():Void {
		inline function clamp(v:Int, size:Int, max:Int):Int
			return size >= max ? Std.int((max - size) / 2) : (v < 0 ? 0 : (v > max - size ? max - size : v));
		viewC = clamp(viewC, model.cols, MAX_COLS);
		viewR = clamp(viewR, model.rows, MAX_ROWS);
	}

	/** The undo step of the stroke, taken before its first change. */
	function saveUndo():Void {
		if (stroke != null && stroke.saved)
			return;
		pushUndo();
		if (stroke != null)
			stroke.saved = true;
	}

	function pushUndo():Void {
		undoStack.push(model.copy());
		if (undoStack.length > MAX_UNDO)
			undoStack.shift();
	}

	/** After an edit: dirty, board rebuilt; the tiles in `dropped` drop in. */
	function finishChange(dropped:Array<{c:Int, r:Int, l:Int}>):Void {
		dirty = true;
		rebuild(dropped);
	}

	/** Rebuilds the board from the model; the tiles in `dropped` drop in. */
	function rebuild(?dropped:Array<{c:Int, r:Int, l:Int}>):Void {
		hoverIndex = -1;
		places = model.toPlaces();
		var shownPlaces:Array<Place> = [];
		for (p in places) {
			p.tile = kindFor(p.l);
			var v = new Place(p.r + viewR, p.c + viewC, p.l, p.tile);
			v.index = p.index;
			shownPlaces.push(v);
		}
		board.build(shownPlaces, MAX_COLS, MAX_ROWS);
		board.showGrid(viewC, viewR, model.cols, model.rows, MAX_COLS, MAX_ROWS);
		if (dropped != null && dropped.length > 0)
			for (p in places)
				for (d in dropped)
					if (p.c == d.c && p.r == d.r && p.l == d.l) {
						board.dropTile(p.index);
						break;
					}
	}

	function setHover(index:Int):Void {
		if (index == hoverIndex)
			return;
		if (hoverIndex >= 0)
			board.setSelected(hoverIndex, false);
		hoverIndex = index;
		if (index >= 0)
			board.setSelected(index, true);
	}

	/**
		Where a tile placed at the screen point would go (see the class doc), or null when it
		would go nowhere: off the board, or onto a full pile.
	**/
	function placeTarget(camera:h3d.Camera, x:Float, y:Float, snap:Bool):Null<{c:Int, r:Int, l:Int}> {
		var level = model.depth;
		while (level >= 0) {
			var point = board.boardPointAt(camera, x, y, level, MAX_COLS, MAX_ROWS);
			if (point != null) {
				var c = anchorOf(point.c - viewC, snap);
				var r = anchorOf(point.r - viewR, snap);
				if (model.isValidAnchor(c, r)) {
					var height = model.pileHeight(c, r);
					if (height == level || level == 0)
						return height < model.depth ? {c: c, r: r, l: height} : null;
				}
			}
			level--;
		}
		return null;
	}

	/** Where a stroke on `level` would paint at the screen point: the anchor under it on that level's plane, if a tile can rest there. */
	function levelTarget(camera:h3d.Camera, x:Float, y:Float, level:Int, snap:Bool):Null<{c:Int, r:Int, l:Int}> {
		var point = board.boardPointAt(camera, x, y, level, MAX_COLS, MAX_ROWS);
		if (point == null)
			return null;
		var c = anchorOf(point.c - viewC, snap);
		var r = anchorOf(point.r - viewR, snap);
		return model.canPlaceAt(c, r, level) ? {c: c, r: r, l: level} : null;
	}

	/** Anchor (top-left half-cell) of the tile centred nearest `centre`; on even cells with `snap`. */
	static function anchorOf(centre:Float, snap:Bool):Int {
		return snap ? Math.round((centre - 1) / 2) * 2 : Math.round(centre) - 1;
	}
}
