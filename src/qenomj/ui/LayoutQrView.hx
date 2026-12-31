package qenomj.ui;

import qenesis.uielements.core.UIElement;
import qenesis.uielements.drawing.BatchRenderer;
import qenesis.uielements.drawing.DrawingUtil;
#if qenesis_android
import h2d.Tile;
#end

/** Renders solid modules with a four-module quiet zone and pixel-aligned edges. */
class LayoutQrView extends UIElement {
	static inline final QUIET_ZONE = 4;
	final modules:Array<Array<Bool>>;
	#if qenesis_android
	final useSdfBatch:Bool;
	#end

	/** Creates a QR code view from a row-major matrix of dark modules. */
	public function new(modules:Array<Array<Bool>>) {
		super(0, 0, 0, 500);
		this.modules = modules;
		#if qenesis_android
		var driver = h3d.Engine.getCurrent().driver.getDriverName(false);
		useSdfBatch = driver != null && driver.toLowerCase().indexOf("swiftshader") >= 0;
		#end
	}

	override private function _populateBatchInternal(renderer:BatchRenderer, absX:Float, absY:Float, absAlpha:Float):Void {
		if (!visible || renderer == null || absAlpha <= 0)
			return;
		var scale = context.uiScale;
		var width = modules.length + 2 * QUIET_ZONE;
		var step = Math.floor(Math.min(elementWidth, elementHeight) * scale / width) / scale;
		if (step <= 0)
			return;
		var size = step * width;
		var left = Math.round((absX + x + (elementWidth - size) / 2) * scale) / scale;
		var top = Math.round((absY + y + (elementHeight - size) / 2) * scale) / scale;
		var group = renderer.geomGroup;
		var tile = null;
		#if qenesis_android
		if (useSdfBatch) {
			tile = sdfFill(renderer);
			if (tile != null)
				group = renderer.textGroup;
		}
		#end
		if (tile == null)
			tile = DrawingUtil.getBaseRectFill();
		group.setDefaultColor(0xFFFFFF, absAlpha);
		group.addTransform(left, top, size / tile.width, size / tile.height, 0, tile);

		group.setDefaultColor(0x000000, absAlpha);
		for (row in 0...modules.length) {
			var y = top + (row + QUIET_ZONE) * step;
			var start = 0;
			var dark = false;
			for (col in 0...modules.length + 1) {
				var next = col < modules.length && modules[row][col];
				if (dark && !next)
					group.addTransform(left + (start + QUIET_ZONE) * step, y, (col - start) * step / tile.width, step / tile.height, 0, tile);
				if (!dark && next)
					start = col;
				dark = next;
			}
		}
		group.setDefaultColor(0xFFFFFF, 1);
	}

	#if qenesis_android
	static function sdfFill(renderer:BatchRenderer):Null<Tile> {
		var font = renderer.defaultFont;
		if (font == null || renderer.textGroup == null || !font.type.match(SignedDistanceField(_, _, _)))
			return null;
		var period = font.getChar(".".code);
		if (period == null || period.t.getTexture() != renderer.textGroup.tile.getTexture())
			return null;
		var glyph = period.t;
		var texture = glyph.getTexture();
		var x = @:privateAccess Math.floor((glyph.u + glyph.u2) * texture.width / 2) - glyph.x;
		var y = @:privateAccess Math.floor((glyph.v + glyph.v2) * texture.height / 2) - glyph.y;
		return glyph.sub(x, y, 1, 1);
	}
	#end
}
