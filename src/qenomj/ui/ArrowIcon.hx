package qenomj.ui;

import qenesis.uielements.core.UIElement;

/**
	The small ▾ marker of the HUD Layout/Music panels (`textures/ui/arr.png`, 16×8,
	`TextureRect "triangle"` in `ui/playscreen.tscn`). `flipped` mirrors it vertically
	while the submenu is open, as playscreen.gd toggles `flip_v`. Display only.
**/
class ArrowIcon extends UIElement {
	/** Resource path of the arrow image. **/
	public static inline var PATH:String = "qenomj/ui/arr.png";

	/** True while the submenu is open (arrow points up). **/
	public var flipped(default, set):Bool = false;

	var tile:Null<h2d.Tile>;

	/** Creates the 16×8 arrow. **/
	public function new() {
		super(0, 0, 16, 8);
		try {
			tile = hxd.Res.load(PATH).toTile();
		} catch (e:Dynamic) {
			tile = null;
		}
	}

	function set_flipped(v:Bool):Bool {
		if (flipped != v) {
			flipped = v;
			invalidate();
		}
		return v;
	}

	/** Draws the tile, rotated by 180° about its centre when flipped (symmetric image, so it reads as a vertical flip). **/
	override private function _populateBatchInternal(renderer:qenesis.uielements.drawing.BatchRenderer, absX:Float, absY:Float, absAlpha:Float):Void {
		if (!visible || tile == null || renderer == null)
			return;
		var px = absX + x;
		var py = absY + y;
		if (flipped) {
			renderer.addImageTransform(px + elementWidth, py + elementHeight, Math.PI, tile, 0xFFFFFF, absAlpha);
		} else {
			renderer.addImage(px, py, elementWidth, elementHeight, tile, absAlpha, true);
		}
	}
}
