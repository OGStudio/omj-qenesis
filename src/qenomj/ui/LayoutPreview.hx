package qenomj.ui;

import qenesis.uielements.core.UIElement;
import qenesis.uielements.drawing.BatchRenderer;
import qenesis.uielements.drawing.StyleRenderer;
import qenesis.uielements.themes.Style;
import qenomj.core.Place;

/** A fitted, top-down view of a layout, with taller piles rising over the table. **/
class LayoutPreview extends UIElement {
	static inline final MARGIN = 22;
	static inline final TILE_RATIO = 1.35;
	static inline final RISE = 0.22;
	static final felt = new Style({bgColor: 0xFF263A32, borderWidth: 0, radius: 12});
	static final edge = new Style({bgColor: 0xFF8A765B, borderWidth: 0, radius: 0});
	static final faces = [
		for (color in [0xFFC7B898, 0xFFD4C5A7, 0xFFE3D3B5, 0xFFEFE1C8, 0xFFFFF3DB])
			new Style({bgColor: color, borderWidth: 0, radius: 0})
	];

	var places:Array<Place> = [];
	var left:Int = 0;
	var top:Int = 0;
	var cols:Int = 0;
	var rows:Float = 0;
	var topLevel:Int = 0;

	/** Creates a preview with the given width and height. */
	public function new(width:Float, height:Float) {
		super(0, 0, width, height);
	}

	/** Replaces the tile positions and redraws the preview. */
	public function setPlaces(next:Array<Place>):Void {
		places = next.copy();
		if (places.length > 0) {
			places.sort((a, b) -> a.l != b.l ? a.l - b.l : a.r - b.r);
			left = places[0].c;
			top = places[0].r;
			topLevel = places[places.length - 1].l;
			var right = left;
			var bottom = top;
			for (p in places) {
				if (p.c < left) left = p.c;
				if (p.r < top) top = p.r;
				if (p.c > right) right = p.c;
				if (p.r > bottom) bottom = p.r;
			}
			cols = right - left + 2;
			rows = (bottom - top + 2) * TILE_RATIO + (topLevel + 1) * RISE;
		}
		invalidate();
	}

	override private function _populateBatchInternal(renderer:BatchRenderer, absX:Float, absY:Float, absAlpha:Float):Void {
		if (!visible || renderer == null || absAlpha <= 0)
			return;
		var px = absX + x, py = absY + y;
		var w = elementWidth, h = elementHeight;
		StyleRenderer.addBatchBox(renderer, px, py, w, h, felt, absAlpha, context);
		if (places.length == 0)
			return;
		var scale = Math.min(30, Math.min((w - 2 * MARGIN) / cols, (h - 2 * MARGIN) / rows));
		if (scale <= 0)
			return;
		var originX = px + (w - cols * scale) / 2;
		var originY = py + (h - rows * scale) / 2 + topLevel * RISE * scale;
		var gap = scale * 0.10;
		var tileWidth = 2 * scale - gap;
		var tileHeight = 2 * TILE_RATIO * scale - gap;
		var rise = RISE * scale;
		for (p in places) {
			var tileX = originX + (p.c - left) * scale;
			var tileY = originY + (p.r - top) * TILE_RATIO * scale - p.l * rise;
			var shade = topLevel == 0 ? 1 : Math.round(p.l * (faces.length - 1) / topLevel);
			StyleRenderer.addBatchBox(renderer, tileX, tileY, tileWidth, tileHeight + rise, edge, absAlpha, context);
			StyleRenderer.addBatchBox(renderer, tileX, tileY, tileWidth, tileHeight, faces[shade], absAlpha, context);
		}
	}
}
