package qenomj.render;

import qenesis.scene3d.look.LookColorSpace;
import qenesis.scene3d.look.LookMaterialShader;
import qenesis.tweens.Ease;
import qenesis.tweens.Tween;
import qenesis.tweens.TweenCall;
import qenesis.tweens.TweenDelay;
import qenesis.tweens.TweenManager;
import qenesis.tweens.TweenProperty;
import qenesis.tweens.TweenSequence;
import qenomj.core.Place;

/**
	The tiles on the table: instanced meshes grouped by face texture, with individual
	transforms, highlights, animations and picking.

	Ports the visual side of scripts/tile.gd, entities/tile_orig.tscn / tile_lite.tscn,
	entities/animations/*.tres and field.gd `_create_playfield`:

	- placement (tile.gd `init`): Godot `x = (c - w/2 + 1) * 2`, `z = (r - h/2 + 1) * 2.9`,
	  `y = l * 2 + 1`, mapped to Heaps with GodotSpace `(-x, -z, y)`;
	- model: TileHigh.obj (full) or TileMed.obj (lite), shared by all tiles, rotated like the
	  Godot "visual" node (picture face up);
	- material: tile texture + `TileShader` (odd-layer tint) + the linear pipeline of full mode
	  (the SDK forward material fields: linear albedo on hl, ambient factor 0.9 for AO, and the
	  `Selected` highlight as emission whose strength is set per tile; the look's forward
	  lights and encode); lite: `CompatLight` instead of the forward lights, with
	  the highlight as its ambient-pass emission (visual_gap.md W1/W3); casts shadows, does
	  not receive them (`shadows_disabled`);
	- animations with `qenesis.tweens` (all linear, exact Godot key times):
	  `start` (drop from +9, bounce to +1, 0.7 s, per-tile delay `(l + r + c) / 60`),
	  `flash` (3 blinks, 0.2 s steps, then restore), `remove` (glow + scale 1 -> 0.25 -> 0
	  in 0.2 s, then hide).

	Tween targets are the internal tile objects with the property ids "drop", "scale" and
	"flash"; `clear` stops them all. `TweenManager.update` is driven by `UIApp`.
**/
class BoardView {
	/** Parent of the tile transforms and render batches. */
	public var root(default, null):h3d.scene.Object;

	/**
		Godot field.gd `start_delay`: the largest per-tile drop-in delay of the last
		`playDropIn` (0 when lite). Godot shows the HUD, plays the start sound and the camera
		intro once this much time has passed.
	**/
	public var startDelay(default, null):Float = 0.;

	/** Time from `playDropIn` until the last tile has landed (`startDelay` + 0.7 s; 0 when lite). */
	public var dropInDuration(default, null):Float = 0.;

	/** Number of tile slots in the current board. */
	public var count(get, never):Int;

	var textures:TileTextures;
	var lite:Bool;
	var tiles:Array<TileView> = [];
	var batches:Map<String, TileBatch> = new Map();
	var individualMaterials:Map<String, Array<TileMaterial>> = new Map();
	var shadowBatch:TileBatch;
	var batchRootTransform = new h3d.Matrix();

	static var primitives:Map<String, h3d.prim.Polygon> = new Map();

	/** Godot field.gd `tile_size`: half-tile pitch along x, layer height, half-tile pitch along z. */
	public static inline var TILE_SIZE_X = 2.;
	/** Vertical distance between tile layers. */
	public static inline var TILE_SIZE_Y = 2.;
	/** Depth pitch in half-tile steps. */
	public static inline var TILE_SIZE_Z = 2.9;

	/** Length of the remove animation (s): gravity slides start after it. */
	public static inline var REMOVE_DELAY = TileView.REMOVE_TIME;

	/**
		Half extents (Heaps x, y, z) of the Godot pick shape (tile_orig.tscn BoxShape3D size
		(3.828, 1.77, 5.66): Godot x, y = height, z = depth).
	**/
	public static inline var PICK_HALF_X = 1.914;
	/** Picking box half extent along Heaps Y. */
	public static inline var PICK_HALF_Y = 2.83;
	/** Picking box half extent along Heaps Z. */
	public static inline var PICK_HALF_Z = 0.885;

	/** Half extents (Heaps x, y, z) of the visible tile: the larger of TileHigh.obj and TileMed.obj. **/
	public static inline var TILE_HALF_X = 1.964;

	/** Visible tile half extent along Heaps Y. */
	public static inline var TILE_HALF_Y = 2.903;
	/** Visible tile half extent along Heaps Z. */
	public static inline var TILE_HALF_Z = 0.95;

	/**
		Godot `SelectionLight` in linear light: sRGB 0.5 (full, Shaders/tile_shader.gdshader)
		and 0.4 (lite, tile_shader_lite.gdshader); neither tile_orig.tscn nor tile_lite.tscn
		overrides it. Godot 4 converts `source_color` uniforms to linear, and the result is
		added 1:1 to the lit linear colour: default_env.tres (full build, the project default
		environment; game.tscn's camera has none) and lite_env.tres (game_lite.tscn camera)
		set only the sky and a 0.3 grey ambient, so tonemapping stays at the defaults (Linear,
		exposure 1, white 1) and glow is off. The displayed highlight is therefore
		sRGB(lit + 0.214) with `lit` the linear lit colour, which is what the material emission adds
		before the look's encode (full, the tile material's `LookMaterialShader.emissionStrength`; lite adds it in `CompatLight`'s ambient pass). The values are kept, not boosted.
	**/
	static var SELECTION_FULL = LookColorSpace.srgbToLinear(0.5);

	static var SELECTION_LITE = LookColorSpace.srgbToLinear(0.4);

	/**
		Creates an empty board under `parent`. `lite` selects TileMed.obj, the lite selection
		light and no drop-in animation (tile_lite.tscn).
	**/
	public function new(parent:h3d.scene.Object, theme:String, lite:Bool) {
		textures = new TileTextures(theme, lite);
		this.lite = lite;
		root = new h3d.scene.Object(parent);
		root.name = "qenomj.BoardView";
	}

	inline function get_count():Int
		return tiles.length;

	/**
		Creates one tile per place (indexed by place.index), positioned from w/h of the
		layout, odd layers tinted as tile_shader.gdshader does. Replaces any previous board.
		Present tiles are visible and at rest; call `playDropIn` for the start animation.
	**/
	public function build(places:Array<Place>, w:Int, h:Int):Void {
		clear();
		var prim = tilePrimitive(lite);
		var selection = lite ? SELECTION_LITE : SELECTION_FULL;
		var engine = h3d.Engine.getCurrent();
		var useBatches = engine.hasFeature(InstancedRendering) #if js && engine.hasFeature(ShaderModel3) #end;
		#if qenesis_android
		var renderer = engine.driver.getDriverName(false);
		useBatches = useBatches && (renderer == null || renderer.toLowerCase().indexOf("swiftshader") < 0);
		#end
		if (useBatches && places.length > 0) {
			var caster = h3d.mat.Material.create();
			caster.receiveShadows = false;
			TileMaterial.enableShadows(caster);
			caster.removePass(caster.mainPass);
			shadowBatch = new TileBatch(prim, caster, root);
			shadowBatch.name = "tiles:shadow";
		}
		for (i in 0...places.length) {
			var p = places[i];
			var index = p.index >= 0 ? p.index : i;
			var gx = (p.c - w / 2 + 1) * TILE_SIZE_X;
			var gz = (p.r - h / 2 + 1) * TILE_SIZE_Z;
			var gy = p.l * TILE_SIZE_Y + TILE_SIZE_Y / 2;
			var batch = batches.get(p.tile);
			if (useBatches && batch == null) {
				var material = new TileMaterial(textures.get(p.tile), textures.srgb, lite, false);
				batch = new TileBatch(prim, material.mat, root, material);
				batch.name = 'tiles:${p.tile}';
				batches.set(p.tile, batch);
			}
			var material = null;
			if (!useBatches) {
				material = new TileMaterial(textures.get(p.tile), textures.srgb, lite, true);
				var group = individualMaterials.get(p.tile);
				if (group == null) {
					group = [];
					individualMaterials.set(p.tile, group);
				}
				group.push(material);
			}
			var t = new TileView(index, prim, material, p.l % 2 == 1, selection, root, batch, shadowBatch);
			t.setBase(GodotSpace.hx(gx, gy, gz), GodotSpace.hy(gx, gy, gz), GodotSpace.hz(gx, gy, gz));
			t.delay = (p.l + p.r + p.c) / 60;
			if (p.removed) {
				t.removed = true;
				t.hideRemoved();
			}
			tiles[index] = t;
		}
		startDelay = 0;
		dropInDuration = 0;
	}

	/**
		Bounds of the tiles on the board at rest (their pick boxes; removed tiles left out), for
		framing a camera on the board. Null when no tile is on the board.
	**/
	public function restBounds():Null<h3d.col.Bounds> {
		var bounds = new h3d.col.Bounds();
		bounds.empty();
		var any = false;
		for (t in tiles) {
			if (t == null || t.removed)
				continue;
			bounds.addPos(t.baseX - PICK_HALF_X, t.baseY - PICK_HALF_Y, t.baseZ - PICK_HALF_Z);
			bounds.addPos(t.baseX + PICK_HALF_X, t.baseY + PICK_HALF_Y, t.baseZ + PICK_HALF_Z);
			any = true;
		}
		return any ? bounds : null;
	}

	/** Swaps the tile faces in place so the current board retains its visual state. */
	public function setTheme(theme:String):Void {
		if (textures.theme == theme)
			return;
		var next = new TileTextures(theme, lite);
		try {
			for (kind in batches.keys())
				next.get(kind);
			for (kind in individualMaterials.keys())
				next.get(kind);
		} catch (e:Dynamic) {
			next.dispose();
			throw e;
		}
		for (kind => batch in batches)
			batch.setTexture(next.get(kind));
		for (kind => group in individualMaterials)
			for (material in group)
				material.setTexture(next.get(kind));
		if (ghostMaterial != null)
			ghostMaterial.setTexture(next.get(ghostKind));
		textures.dispose();
		textures = next;
	}

	/** Uploads changed groups. Returns true only if all tiles are batched and unchanged. */
	public function syncBatches():Bool {
		var transform = root.getAbsPos();
		var moved = !batchRootTransform.equal(transform);
		if (moved)
			batchRootTransform.load(transform);
		var changed = false;
		for (batch in batches)
			if (batch.syncInstances(moved))
				changed = true;
		if (shadowBatch == null)
			return false;
		return !shadowBatch.syncInstances(moved) && !changed;
	}

	/**
		tile_start animation (skipped when lite): every tile stays hidden for its delay
		`(l + r + c) / 60` s, then drops from 9 units above its place: +9 @0 -> 0 @0.3 ->
		+1 @0.5 -> 0 @0.7 (linear). In lite mode all tiles are just shown at rest
		(tile_start_lite). Sets `startDelay` / `dropInDuration`.
	**/
	public function playDropIn():Void {
		startDelay = 0;
		for (t in tiles) {
			if (t == null || t.removed)
				continue;
			if (lite) {
				t.stopTweens();
				t.rest();
				continue;
			}
			startDrop(t, t.delay);
			if (t.delay > startDelay)
				startDelay = t.delay;
		}
		dropInDuration = lite ? 0 : startDelay + TileView.DROP_TIME;
	}

	/** Shader highlight on/off (tile.gd `set_selected` / `set_deselected`). */
	public function setSelected(index:Int, on:Bool):Void {
		var t = tile(index);
		if (t == null)
			return;
		t.selected = on;
		t.setGlow(on);
	}

	/**
		tile_flash on tiles `a` and `b` (hint): highlight on 0-0.2, 0.4-0.6, 0.8-1.0 s, off in
		between and at 1.0 s; then the highlight of each tile is restored (tile.gd
		`update_selected`): `restoreSelected` (or -1) is the selected tile at the start; a later
		`setSelected` during the flash wins, like Godot's `_selected_status`.
	**/
	public function flash(a:Int, b:Int, restoreSelected:Int):Void {
		for (index in [a, b]) {
			var t = tile(index);
			if (t == null || t.removed)
				continue;
			t.selected = t.index == restoreSelected;
			t.flashTime = 0;
			t.applyFlash();
			var tt = t;
			var seq:Array<Tween> = [
				TweenProperty.get(() -> tt.flashTime, v -> {
					tt.flashTime = v;
					tt.applyFlash();
				}, TileView.FLASH_TIME, TileView.FLASH_TIME, Ease.linear),
				new TweenCall(() -> tt.setGlow(tt.selected && !tt.removed))
			];
			TweenManager.run(tt, new TweenSequence(seq), "flash");
		}
	}

	/**
		tile_remove on `a` and `b`: highlight on (tile.gd `remove`), scale 1 @0 -> 0.25 @0.1 ->
		0 @0.2, then the tile is hidden and deselected (`do_remove`). `onDone` runs once,
		after both tiles are hidden (it does not run if `clear` or `restore` interrupts the
		animation). The tiles are not pickable from the start.
	**/
	public function playRemove(a:Int, b:Int, ?onDone:Void->Void):Void {
		var pending = 0;
		var list = a == b ? [tile(a)] : [tile(a), tile(b)];
		for (t in list)
			if (t != null && !t.removed)
				pending++;
		if (pending == 0) {
			if (onDone != null)
				onDone();
			return;
		}
		for (t in list) {
			if (t == null || t.removed)
				continue;
			t.stopTweens();
			t.rest();
			t.removed = true;
			t.setGlow(true);
			t.scaleTime = 0;
			var tt = t;
			var seq:Array<Tween> = [
				TweenProperty.get(() -> tt.scaleTime, v -> {
					tt.scaleTime = v;
					tt.applyRemoveScale();
				}, TileView.REMOVE_TIME, TileView.REMOVE_TIME, Ease.linear),
				new TweenCall(() -> {
					tt.hideRemoved();
					pending--;
					if (pending == 0 && onDone != null)
						onDone();
				})
			];
			TweenManager.run(tt, new TweenSequence(seq), "scale");
		}
	}

	/**
		Moves every tile whose place moved (Shisen-Sho with gravity, and its undo) to its new
		cell: a present tile slides there after `delay` seconds (`TileView.SLIDE_TIME`, eased
		like a fall), a removed tile just gets its new rest position. Tiles in place are left
		alone. `w` / `h` are the layout size as for `build`.
	**/
	public function syncPositions(places:Array<Place>, w:Int, h:Int, delay:Float = 0):Void {
		for (i in 0...places.length) {
			var p = places[i];
			var t = tile(p.index >= 0 ? p.index : i);
			if (t == null)
				continue;
			var gx = (p.c - w / 2 + 1) * TILE_SIZE_X;
			var gz = (p.r - h / 2 + 1) * TILE_SIZE_Z;
			var gy = p.l * TILE_SIZE_Y + TILE_SIZE_Y / 2;
			var x = GodotSpace.hx(gx, gy, gz), y = GodotSpace.hy(gx, gy, gz), z = GodotSpace.hz(gx, gy, gz);
			if (Math.abs(x - t.baseX) < 1e-6 && Math.abs(y - t.baseY) < 1e-6 && Math.abs(z - t.baseZ) < 1e-6)
				continue;
			if (t.removed) {
				t.setBase(x, y, z);
				continue;
			}
			var fromX = t.node.x, fromY = t.node.y;
			t.baseX = x;
			t.baseY = y;
			t.baseZ = z;
			var tt = t;
			var k = 0.;
			var apply = function() {
				tt.node.x = fromX + (tt.baseX - fromX) * k;
				tt.node.y = fromY + (tt.baseY - fromY) * k;
				tt.invalidate();
			};
			apply();
			var seq:Array<Tween> = [];
			if (delay > 0)
				seq.push(new TweenDelay(delay));
			seq.push(TweenProperty.get(() -> k, v -> {
				k = v;
				apply();
			}, 1., TileView.SLIDE_TIME, Ease.quadIn));
			TweenManager.run(tt, new TweenSequence(seq), "slide");
		}
	}

	/**
		Undo: shows `a` and `b` again at full scale, without highlight. As in Godot (field.gd
		`undo` re-inits the tiles, which replays "start" without delay) the full-detail tiles
		drop in again; lite tiles appear at rest.
	**/
	public function restore(a:Int, b:Int):Void {
		for (index in [a, b]) {
			var t = tile(index);
			if (t == null)
				continue;
			t.stopTweens();
			t.removed = false;
			t.selected = false;
			t.setGlow(false);
			t.rest();
			if (!lite)
				startDrop(t, 0);
		}
	}

	/**
		Index of the nearest visible tile under the screen point (scene pixels), or -1.
		Casts `camera.rayFromScreen` against each live tile's box (the Godot collision box,
		at the tile's rest position, as Godot's collision shape did not follow the
		animated "visual" node). Hidden tiles (still waiting for their drop-in, or removed)
		are skipped.
	**/
	public function pick(camera:h3d.Camera, screenX:Float, screenY:Float):Int {
		if (tiles.length == 0)
			return -1;
		var engine = h3d.Engine.getCurrent();
		if (engine != null && engine.height > 0)
			camera.screenRatio = engine.width / engine.height;
		camera.update();
		var ray = camera.rayFromScreen(screenX, screenY);
		ray.transform(root.getInvPos());
		var px = ray.px, py = ray.py, pz = ray.pz;
		var lx = ray.lx, ly = ray.ly, lz = ray.lz;
		var best = -1;
		var bestT = Math.POSITIVE_INFINITY;
		for (t in tiles) {
			if (t == null || t.removed || !t.node.visible)
				continue;
			var d = rayBox(px, py, pz, lx, ly, lz, t.baseX - PICK_HALF_X, t.baseY - PICK_HALF_Y, t.baseZ - PICK_HALF_Z,
				t.baseX + PICK_HALF_X, t.baseY + PICK_HALF_Y, t.baseZ + PICK_HALF_Z);
			if (d >= 0 && d < bestT) {
				bestT = d;
				best = t.index;
			}
		}
		return best;
	}

	/**
		Projected tile centre (rest position) in scene pixels, or {x: -1, y: -1} for an unknown
		index. Uses the engine size, like `pick`.
	**/
	public function screenPos(camera:h3d.Camera, index:Int):{x:Float, y:Float} {
		var t = tile(index);
		if (t == null)
			return {x: -1., y: -1.};
		var engine = h3d.Engine.getCurrent();
		var w:Float = engine != null ? engine.width : 1;
		var h:Float = engine != null ? engine.height : 1;
		if (h > 0)
			camera.screenRatio = w / h;
		camera.update();
		var p = new h3d.col.Point(t.baseX, t.baseY, t.baseZ);
		p.transform(root.getAbsPos());
		var s = camera.project(p.x, p.y, p.z, w, h, false);
		return {x: s.x, y: s.y};
	}

	/**
		A scene point where a click takes tile `index`: its projected centre, or another point of
		its top or sides when a neighbour covers the centre. Null when no tried point below `minY`
		(the HUD bar) picks the tile, i.e. a player would have to turn the view first.
	**/
	public function clickPos(camera:h3d.Camera, index:Int, minY:Float):Null<{x:Float, y:Float}> {
		var t = tile(index);
		var engine = h3d.Engine.getCurrent();
		if (t == null || engine == null)
			return null;
		camera.screenRatio = engine.width / engine.height;
		camera.update();
		var at = [0., -0.5, 0.5, -0.8, 0.8];
		var points = [for (v in at) for (u in at) [u, v, 1.]].concat([for (side in [[0, -1], [1, 0], [-1, 0], [0, 1]])
				for (z in [0.7, 0, -0.7])
					for (u in at)
						side[0] == 0 ? [u, side[1], z] : [side[0], u, z]]);
		for (o in points) {
			var p = new h3d.col.Point(t.baseX + o[0] * PICK_HALF_X, t.baseY + o[1] * PICK_HALF_Y, t.baseZ + o[2] * PICK_HALF_Z);
			p.transform(root.getAbsPos());
			var s = camera.project(p.x, p.y, p.z, engine.width, engine.height, false);
			if (s.x >= 0 && s.y >= minY && s.x < engine.width && s.y < engine.height && pick(camera, s.x, s.y) == index)
				return {x: s.x, y: s.y};
		}
		return null;
	}


	/** Height of the creator grid above the table plane, clear of z-fighting. */
	static inline var GRID_Z = 0.13;

	/** Opacity of the creator's ghost tile. */
	static inline var GHOST_ALPHA = 0.55;

	var grid:Null<h3d.scene.Graphics> = null;
	var ghost:Null<h3d.scene.Mesh> = null;
	var ghostMaterial:Null<TileMaterial> = null;
	var ghostKind:String = "";

	/** Drops tile `index` in from above, as the start animation does, without delay (a tile the creator just placed). */
	public function dropTile(index:Int):Void {
		var t = tile(index);
		if (t == null || t.removed)
			return;
		if (lite) {
			t.rest();
			return;
		}
		startDrop(t, 0);
	}

	/**
		Point where the screen ray through (`screenX`, `screenY`) meets the plane a tile of
		`level` rests on, as continuous half-cell coordinates of a `w` x `h` layout: a tile
		anchored at (c, r) has its centre at (c + 1, r + 1). Null when the ray runs away from
		the plane.
	**/
	public function boardPointAt(camera:h3d.Camera, screenX:Float, screenY:Float, level:Int, w:Int, h:Int):Null<{c:Float, r:Float}> {
		var engine = h3d.Engine.getCurrent();
		if (engine != null && engine.height > 0)
			camera.screenRatio = engine.width / engine.height;
		camera.update();
		var ray = camera.rayFromScreen(screenX, screenY);
		ray.transform(root.getInvPos());
		var planeZ = level * TILE_SIZE_Y + TILE_SIZE_Y / 2 - PICK_HALF_Z;
		if (Math.abs(ray.lz) < 1e-9)
			return null;
		var t = (planeZ - ray.pz) / ray.lz;
		if (t < 0)
			return null;
		var hx = ray.px + ray.lx * t;
		var hy = ray.py + ray.ly * t;
		return {c: -hx / TILE_SIZE_X + w / 2, r: -hy / TILE_SIZE_Z + h / 2};
	}

	/**
		Shows the creator's ghost tile, a see-through tile of face `kind` that glows like a
		selected one, anchored at (`c`, `r`) on `level` of a `w` x `h` layout.
	**/
	public function showGhost(c:Int, r:Int, level:Int, w:Int, h:Int, kind:String):Void {
		if (ghost == null) {
			ghostMaterial = new TileMaterial(textures.get(kind), textures.srgb, lite, false);
			ghostKind = kind;
			var mat = ghostMaterial.mat;
			mat.blendMode = Alpha;
			mat.mainPass.depthWrite = false;
			var alpha = new GhostShader();
			alpha.alpha = GHOST_ALPHA;
			alpha.setPriority(-10);
			mat.mainPass.addShader(alpha);
			ghostMaterial.setEmission(lite ? SELECTION_LITE : SELECTION_FULL);
			ghost = new h3d.scene.Mesh(tilePrimitive(lite), mat, root);
			ghost.name = "creatorGhost";
		}
		if (kind != ghostKind) {
			ghostMaterial.setTexture(textures.get(kind));
			ghostKind = kind;
		}
		ghostMaterial.shader.tint = level % 2 == 1 ? 1. : 0.;
		var gx = (c - w / 2 + 1) * TILE_SIZE_X;
		var gz = (r - h / 2 + 1) * TILE_SIZE_Z;
		var gy = level * TILE_SIZE_Y + TILE_SIZE_Y / 2;
		ghost.setPosition(GodotSpace.hx(gx, gy, gz), GodotSpace.hy(gx, gy, gz), GodotSpace.hz(gx, gy, gz));
		ghost.visible = true;
	}

	/** Hides the ghost tile. */
	public function hideGhost():Void {
		if (ghost != null)
			ghost.visible = false;
	}

	/**
		Draws the creator's board on the table: the outline of a `cols` x `rows` field whose
		top-left half-cell is (`c0`, `r0`) of a `w` x `h` layout (the coordinates tiles are
		built with), faint lines every half-cell and stronger ones every tile from its corner.
	**/
	public function showGrid(c0:Int, r0:Int, cols:Int, rows:Int, w:Int, h:Int):Void {
		if (grid == null) {
			grid = new h3d.scene.Graphics(root);
			grid.name = "creatorGrid";
			grid.material.mainPass.depthWrite = false;
			grid.material.blendMode = Alpha;
		}
		grid.clear();
		grid.visible = true;
		inline function hx(c:Float):Float
			return GodotSpace.hx((c - w / 2) * TILE_SIZE_X, 0, 0);
		inline function hy(r:Float):Float
			return GodotSpace.hy(0, 0, (r - h / 2) * TILE_SIZE_Z);
		for (pass in 0...2) {
			for (c in 0...cols + 1) {
				var major = c % 2 == 0;
				if (major != (pass == 1))
					continue;
				lineStyleFor(c == 0 || c == cols ? 2 : (major ? 1 : 0));
				grid.moveTo(hx(c0 + c), hy(r0), GRID_Z);
				grid.lineTo(hx(c0 + c), hy(r0 + rows), GRID_Z);
			}
			for (r in 0...rows + 1) {
				var major = r % 2 == 0;
				if (major != (pass == 1))
					continue;
				lineStyleFor(r == 0 || r == rows ? 2 : (major ? 1 : 0));
				grid.moveTo(hx(c0), hy(r0 + r), GRID_Z);
				grid.lineTo(hx(c0 + cols), hy(r0 + r), GRID_Z);
			}
		}
	}

	/** Grid line looks: 0 half-cell, 1 tile, 2 border. */
	function lineStyleFor(kind:Int):Void {
		switch (kind) {
			case 0: grid.lineStyle(1, 0xFFFFFF, 0.12);
			case 1: grid.lineStyle(1, 0xFFFFFF, 0.35);
			default: grid.lineStyle(2, 0xFFE9A0, 0.9);
		}
	}

	/** Hides the creator grid. */
	public function hideGrid():Void {
		if (grid != null)
			grid.visible = false;
	}

	/** Removes all tiles and batches and stops their tweens. */
	public function clear():Void {
		for (t in tiles)
			if (t != null) {
				t.stopTweens();
				t.node.remove();
			}
		for (batch in batches)
			batch.remove();
		batches.clear();
		individualMaterials.clear();
		if (shadowBatch != null) {
			shadowBatch.remove();
			shadowBatch = null;
		}
		tiles = [];
		startDelay = 0;
		dropInDuration = 0;
	}

	inline function tile(index:Int):Null<TileView> {
		return (index >= 0 && index < tiles.length) ? tiles[index] : null;
	}

	/** Starts the "start" drop on one tile after `delay` seconds (hidden until then). */
	function startDrop(t:TileView, delay:Float):Void {
		t.stopTweens();
		t.rest();
		t.node.visible = false;
		t.dropTime = 0;
		var tt = t;
		var seq:Array<Tween> = [];
		if (delay > 0)
			seq.push(new TweenDelay(delay));
		seq.push(new TweenCall(() -> {
			tt.node.visible = !tt.removed;
			tt.applyDrop();
		}));
		seq.push(TweenProperty.get(() -> tt.dropTime, v -> {
			tt.dropTime = v;
			tt.applyDrop();
		}, TileView.DROP_TIME, TileView.DROP_TIME, Ease.linear));
		TweenManager.run(tt, new TweenSequence(seq), "drop");
	}

	/**
		Shared tile primitive: TileHigh.obj (full) or TileMed.obj (lite), converted like the
		Godot "visual" node: the OBJ is Y-up model space, the node rotates it -90 degrees
		about Godot X: model (x, y, z) -> Godot (x, -z, y), so model -Z (the picture) faces up.
		Through GodotSpace that is Heaps (-x, -y, -z). ObjLoader yields (-x, -z, y); the extra
		+90 degree X turn (a, b, c) -> (a, -c, b) gives (-x, -y, -z): picture up (+Z).
	**/
	static function tilePrimitive(lite:Bool):h3d.prim.Polygon {
		var name = lite ? "TileMed" : "TileHigh";
		var p = primitives.get(name);
		if (p == null) {
			p = ObjLoader.load(hxd.Res.load('qenomj/models/$name.obj').toText());
			ObjLoader.rotateXPlus90(p);
			p.idx = new hxd.IndexBuffer(p.points.length);
			for (i in 0...p.points.length)
				p.idx[i] = i;
			primitives.set(name, p);
		}
		return p;
	}

	/**
		Slab ray/box test. Returns the ray parameter of the entry point (0 if the origin is
		inside), or -1 on a miss. Handles axis-parallel rays.
	**/
	static function rayBox(px:Float, py:Float, pz:Float, lx:Float, ly:Float, lz:Float, x0:Float, y0:Float, z0:Float, x1:Float,
			y1:Float, z1:Float):Float {
		var tmin = Math.NEGATIVE_INFINITY;
		var tmax = Math.POSITIVE_INFINITY;
		inline function slab(p:Float, l:Float, a:Float, b:Float):Bool {
			if (Math.abs(l) < 1e-12) {
				return p >= a && p <= b;
			}
			var t0 = (a - p) / l;
			var t1 = (b - p) / l;
			if (t0 > t1) {
				var s = t0;
				t0 = t1;
				t1 = s;
			}
			if (t0 > tmin)
				tmin = t0;
			if (t1 < tmax)
				tmax = t1;
			return tmin <= tmax;
		}
		if (!slab(px, lx, x0, x1) || !slab(py, ly, y0, y1) || !slab(pz, lz, z0, z1))
			return -1;
		if (tmax < 0)
			return -1;
		return tmin < 0 ? 0 : tmin;
	}
}

/** Sets the output opacity of the creator's ghost tile (its material blends with `Alpha`). */
private class GhostShader extends hxsl.Shader {
	static var SRC = {
		var pixelColor:Vec4;
		/** Opacity applied to the tile fragment. */
		@param var alpha:Float;
		function fragment() {
			pixelColor.a = alpha;
		}
	};
}

private class TileBatch extends h3d.scene.MeshBatch {
	/** Tiles registered with this mesh batch. */
	public var members:Array<TileView> = [];
	/** Whether the instance data needs rebuilding. */
	public var dirty:Bool = true;
	var tileMaterial:TileMaterial;

	/** Creates a mesh batch for tiles or their shadows. */
	public function new(prim:h3d.prim.Polygon, material:h3d.mat.Material, parent:h3d.scene.Object, ?tileMaterial:TileMaterial) {
		super(prim, material, parent);
		this.tileMaterial = tileMaterial;
	}

	/** Caps instances to fit the minimum 16 KiB WebGL 2 uniform block. */
	override function getMaxElements():Int
		return 1024;

	/** Changes the batch texture and invalidates its instance data. */
	public function setTexture(texture:h3d.mat.Texture):Void {
		tileMaterial.setTexture(texture);
		dirty = true;
	}

	/** Rebuilds visible instances in reverse order when the batch or board changes. */
	public function syncInstances(boardMoved:Bool):Bool {
		if ((!dirty && !boardMoved && !shadersChanged) || getScene() == null)
			return false;
		begin(members.length);
		var i = members.length;
		while (i > 0) {
			var t = members[--i];
			if (!t.node.visible)
				continue;
			if (tileMaterial != null) {
				tileMaterial.shader.tint = t.tint;
				tileMaterial.setEmission(t.emission);
			}
			worldPosition = t.node.getAbsPos();
			emitInstance();
		}
		worldPosition = null;
		dirty = false;
		return true;
	}
}

private class TileMaterial {
	/** Material used to render the tile mesh. */
	public var mat(default, null):h3d.mat.Material;
	/** Shader controlling the tile's tint and selection. */
	public var shader(default, null):TileShader;
	var glow:LookMaterialShader;

	/** Builds a tile material for the selected graphics mode. */
	public function new(tex:h3d.mat.Texture, srgbTex:Bool, lite:Bool, castShadows:Bool) {
		mat = h3d.mat.Material.create(tex);
		mat.castShadows = false;
		mat.receiveShadows = false;
		if (castShadows)
			enableShadows(mat);
		shader = new TileShader(lite ? null : tex, srgbTex);
		mat.mainPass.addShader(shader);
		if (lite) {
			new CompatLight(false, true).applyTo(mat);
		} else {
			RoomView.applyForward(mat, {
				emissionColor: 0xFFFFFF,
				emissionStrength: 0,
				emissionLinear: true,
				ambientFactor: RoomView.TILE_AO,
				albedoLinear: srgbTex ? true : null
			});
			glow = LookMaterialShader.of(mat);
		}
	}

	/** Enables two-sided shadow casting for closed tile meshes. */
	public static function enableShadows(mat:h3d.mat.Material):Void {
		mat.castShadows = true;
		mat.getPass("shadow").culling = None;
	}

	/** Updates the surface texture and the subsurface sample texture. */
	public function setTexture(texture:h3d.mat.Texture):Void {
		mat.texture = texture;
		if (shader.sss)
			shader.faceTex = texture;
	}

	/** Updates selection emission in both shading paths. */
	public inline function setEmission(value:Float):Void {
		shader.selectionEmission = value;
		if (glow != null)
			glow.emissionStrength = value;
	}
}

/** One tile's transform, highlight and animation state. **/
private class TileView {
	/** tile_start length (s). */
	public static inline var DROP_TIME = 0.7;

	/** tile_flash length (s). */
	public static inline var FLASH_TIME = 1.0;

	/** tile_remove length (s). */
	public static inline var REMOVE_TIME = 0.2;

	/** Gravity slide to a new cell (s); an addition, Godot had no moving tiles. */
	public static inline var SLIDE_TIME = 0.18;

	/** Index into the board's tile positions. */
	public var index:Int;
	/** Scene node carrying the tile transform. */
	public var node:h3d.scene.Object;
	/** Layer tint amount, either zero or one. */
	public var tint:Float;
	/** Current linear selection emission. */
	public var emission(default, null):Float = 0.;
	var material:TileMaterial;
	var batch:TileBatch;
	var shadowBatch:TileBatch;

	/** Linear selection emission (`SELECTION_FULL` / `SELECTION_LITE`). */
	var selection:Float;

	/** Rest position (Heaps, board-local). */
	public var baseX:Float = 0;

	/** Rest position along board-local Heaps Y. */
	public var baseY:Float = 0;
	/** Rest position along board-local Heaps Z. */
	public var baseZ:Float = 0;

	/** Drop-in delay of tile.gd (`(l + r + c) / 60`). */
	public var delay:Float = 0;

	/** Logical selection (tile.gd `_selected_status`). */
	public var selected:Bool = false;

	/** Removed from the board (being removed or hidden): not pickable, not animated in. */
	public var removed:Bool = false;

	/** Animation clocks driven by the tweens (seconds into the Godot animation). */
	public var dropTime:Float = 0;

	/** Elapsed time in the selection flash animation, in seconds. */
	public var flashTime:Float = 0;
	/** Elapsed time in the removal scale animation, in seconds. */
	public var scaleTime:Float = 0;

	/** Creates the tile node and registers it with the mesh batches when present. */
	public function new(index:Int, prim:h3d.prim.Polygon, material:TileMaterial, tinted:Bool, selection:Float,
			parent:h3d.scene.Object, batch:TileBatch, shadowBatch:TileBatch) {
		this.index = index;
		this.selection = selection;
		this.material = material;
		this.batch = batch;
		this.shadowBatch = shadowBatch;
		tint = tinted ? 1. : 0.;
		if (batch != null) {
			node = new h3d.scene.Object(parent);
			batch.members.push(this);
			shadowBatch.members.push(this);
		} else {
			node = new h3d.scene.Mesh(prim, material.mat, parent);
			material.shader.tint = tint;
		}
		node.name = "tile" + index;
	}

	/** Marks the tile and shadow batches for rebuilding. */
	public inline function invalidate():Void {
		if (batch != null) {
			batch.dirty = true;
			shadowBatch.dirty = true;
		}
	}

	/** Sets the rest position and moves the tile there. */
	public function setBase(x:Float, y:Float, z:Float):Void {
		baseX = x;
		baseY = y;
		baseZ = z;
		node.setPosition(x, y, z);
		invalidate();
	}

	/** Highlight (Godot shader parameter `Selected`). */
	public inline function setGlow(on:Bool):Void {
		var value = on ? selection : 0.;
		if (emission == value)
			return;
		emission = value;
		if (material != null)
			material.setEmission(value);
		else
			batch.dirty = true;
	}

	/** At rest: visible unless removed, full scale, rest position. */
	public function rest():Void {
		node.setPosition(baseX, baseY, baseZ);
		node.setScale(1);
		node.visible = !removed;
		invalidate();
	}

	/** tile_start "visual:position" y keys: 9 @0, 0 @0.3, 1 @0.5, 0 @0.7 (linear). */
	public function applyDrop():Void {
		var t = dropTime;
		var dz = if (t <= 0) 9. else if (t < 0.3) 9. * (1 - t / 0.3) else if (t < 0.5) (t - 0.3) / 0.2 else if (t < 0.7)
			1 - (t - 0.5) / 0.2 else 0.;
		node.z = baseZ + dz;
		invalidate();
	}

	/** tile_flash "Selected" keys: true @0, false @0.2, true @0.4, false @0.6, true @0.8, false @1.0. */
	public function applyFlash():Void {
		var step = Std.int(flashTime / 0.2 + 1e-6);
		setGlow(flashTime < FLASH_TIME && step % 2 == 0);
	}

	/** Animates removal scale with a positive floor to keep normals defined. */
	public function applyRemoveScale():Void {
		var t = scaleTime;
		var s = if (t <= 0) 1. else if (t < 0.1) 1 - 0.75 * t / 0.1 else if (t < 0.2) 0.25 * (1 - (t - 0.1) / 0.1) else 0.;
		node.setScale(s < 0.001 ? 0.001 : s);
		invalidate();
	}

	/** tile.gd `do_remove`: hidden and deselected. */
	public function hideRemoved():Void {
		node.visible = false;
		node.setScale(1);
		invalidate();
		selected = false;
		setGlow(false);
	}

	/** Stops all active animations for this tile. */
	public function stopTweens():Void {
		TweenManager.stopAll(this);
	}
}
