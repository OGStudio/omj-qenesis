package qenomj.render;

import qenesis.tweens.Ease;
import qenesis.tweens.Tween;
import qenesis.tweens.TweenCall;
import qenesis.tweens.TweenManager;
import qenesis.tweens.TweenProperty;
import qenesis.tweens.TweenSequence;

/**
	Shisen-Sho: the line that joined a removed pair, drawn just above the tiles for a moment
	and faded out (an addition; the Godot game had no Shisen-Sho mode).

	The line is an unlit `h3d.scene.Graphics` polyline (screen-space width), so it ignores
	the scene lighting and the linear pipeline. Corners come in grid cells, placed like the
	tiles of `BoardView` (Godot `x = (c - w/2 + 1) * 2`, `z = (r - h/2 + 1) * 2.9` with
	`c = 2 * col`, `r = 2 * row`); cells -1 and cols/rows are the free ring around the board.
**/
class PathLine {
	/** Seconds the line stays fully visible. */
	public static inline var HOLD_TIME = 0.25;

	/** Seconds of the fade-out after the hold. */
	public static inline var FADE_TIME = 0.2;

	/** Line width in pixels at 1080 pixels of window height. */
	static inline var WIDTH = 6.;

	/** Line colour (warm white, like the selection glow). */
	static inline var COLOR = 0xFFF2C8;

	/** Height above the table (Godot y): tiles are about 2 units high. */
	static inline var HEIGHT = 2.4;

	var graphics:h3d.scene.Graphics;

	public inline function isVisible():Bool
		return graphics.visible;

	/** Fade clock driven by the tween (1 = opaque, 0 = gone). */
	var alpha:Float = 0;

	var points:Array<Float> = [];

	/** Creates an initially hidden path beneath the given scene node. */
	public function new(parent:h3d.scene.Object) {
		graphics = new h3d.scene.Graphics(parent);
		graphics.name = "qenomj.PathLine";
		graphics.material.blendMode = Alpha;
		graphics.material.mainPass.depthTest = Always;
		graphics.material.mainPass.depthWrite = false;
		graphics.visible = false;
	}

	/**
		Shows the path `corners` (`[row, col, row, col, ...]` in cells) of a board of `w` x `h`
		half-tiles (the layout's `w` / `h`) and fades it out. `startLayer` / `endLayer` are the
		layers of the two tiles: the line runs above the higher one and drops onto the lower one
		at its end (`ShisenBoard` rules).
	**/
	public function show(corners:Array<Int>, w:Int, h:Int, startLayer:Int = 0, endLayer:Int = 0):Void {
		TweenManager.stopAll(this);
		points = [];
		var top = startLayer > endLayer ? startLayer : endLayer;
		var n = corners.length >> 1;
		for (k in 0...n) {
			var r = corners[k * 2] * 2;
			var c = corners[k * 2 + 1] * 2;
			if (k == 0 && startLayer < top)
				pushPoint(r, c, startLayer, w, h);
			pushPoint(r, c, top, w, h);
			if (k == n - 1 && endLayer < top)
				pushPoint(r, c, endLayer, w, h);
		}
		alpha = 1;
		redraw();
		var seq:Array<Tween> = [
			TweenProperty.get(() -> alpha, v -> {
				alpha = v;
				redraw();
			}, 0., HOLD_TIME + FADE_TIME, Ease.linear),
			new TweenCall(() -> graphics.visible = false)
		];
		TweenManager.run(this, new TweenSequence(seq), "alpha");
	}

	/** Adds the point above half-tile (r, c) at the height of layer `l`. */
	function pushPoint(r:Int, c:Int, l:Int, w:Int, h:Int):Void {
		var gx = (c - w / 2 + 1) * BoardView.TILE_SIZE_X;
		var gy = HEIGHT + l * BoardView.TILE_SIZE_Y;
		var gz = (r - h / 2 + 1) * BoardView.TILE_SIZE_Z;
		points.push(GodotSpace.hx(gx, gy, gz));
		points.push(GodotSpace.hy(gx, gy, gz));
		points.push(GodotSpace.hz(gx, gy, gz));
	}

	/** Hides the line at once (new deal, undo). */
	public function clear():Void {
		TweenManager.stopAll(this);
		graphics.clear();
		graphics.visible = false;
	}

	function redraw():Void {
		graphics.clear();
		var total = HOLD_TIME + FADE_TIME;
		var a = Math.min(1, alpha * total / FADE_TIME);
		if (a <= 0 || points.length < 6) {
			graphics.visible = false;
			return;
		}
		graphics.visible = true;
		var engine = h3d.Engine.getCurrent();
		var scale = engine != null && engine.height > 0 ? engine.height / 1080 : 1;
		graphics.lineStyle(WIDTH * scale, COLOR, a);
		graphics.moveTo(points[0], points[1], points[2]);
		var i = 3;
		while (i + 2 < points.length) {
			graphics.lineTo(points[i], points[i + 1], points[i + 2]);
			i += 3;
		}
	}
}
