package qenomj.ui;

import h2d.Font;
import h2d.Tile;
import qenesis.uielements.core.FontUtil.resolveFont;
import qenesis.uielements.themes.StyleDef;
import qenesis.uielements.widgets.Button;

/**
	A `Button` whose single-line text is centred vertically on the font's whole line
	(ascent + descent), like Godot's buttons, with an optional thin text outline.

	The engine `Button` centres a single line on half the font's base line, which puts the
	glyphs of the game's SDF fonts a few pixels low (Acme: base 46 of line height 61 at
	size 48), so in the settings buttons the text sat on the bottom border. This class moves
	the text up by `(baseLine - lineHeight) / 2`; icons, multi-line text and the horizontal
	layout are unchanged.

	Text outline (`textOutlineColor`): Godot's victory/fail buttons set `outline_size = 1`
	and `font_outline_color = Color(0, 0, 0, 1)` (ui/victory.tscn:87-88, ui/fail.tscn:100-101,
	115-116, 130-131). The engine button draws its text into the shared UI batch, where a
	filter cannot reach the text alone, so the outline is drawn as eight copies of the text
	offset by `textOutlineSize` design pixels around a circle, in the outline colour, under
	the text. The offsets are in design units, so the outline scales with the UI as Godot's
	did with its stretch.

	Used for the settings toggles (`ToggleButton`) and the victory/fail dialog buttons
	(ui/settings.tscn, ui/victory.tscn, ui/fail.tscn).
**/
class TextButton extends Button {
	/** Outline colour (RGB, or ARGB with an alpha) of the text; null draws no outline. **/
	public var textOutlineColor:Null<Int> = null;

	/** Outline width in design pixels (Godot `outline_size`; 1 on the dialog buttons). **/
	public var textOutlineSize:Float = 1;

	/** Unit offsets of the outline copies (8 directions). **/
	static final OUTLINE_DIRS:Array<Float> = {
		var d = Math.sqrt(0.5);
		[1, 0, -1, 0, 0, 1, 0, -1, d, d, -d, d, d, -d, -d, -d];
	};

	/**
		@param text localization key (or a literal when `localize` is turned off).
		@param width fixed width (0 = fit the content).
		@param height fixed height (0 = fit the content).
		@param onClick click handler.
		@param styleOverrides look.
	**/
	public function new(text:String, width:Float, height:Float, ?onClick:Void->Void, ?styleOverrides:Array<StyleDef>) {
		super(text, 0, 0, width, height, onClick, styleOverrides);
	}

	/** Base layout, then the single-line text shifted to the centre of the font's line. **/
	override private function layoutContent(offsetX:Float, offsetY:Float, font:Font):{
		textX:Float,
		textY:Float,
		iconX:Float,
		iconY:Float,
		iconW:Float,
		iconH:Float,
		iconTile:Tile
	} {
		var layout = super.layoutContent(offsetX, offsetY, font);
		var multiLine = localizedText.indexOf("\n") >= 0;
		if (font != null && !multiLine && iconPosition != "Top" && iconPosition != "Bottom")
			layout.textY += (font.baseLine - font.lineHeight) / 2;
		return layout;
	}

	/**
		Base drawing (box, icon, text), then, with an outline colour, the outline copies and the
		text once more on top. Text of one font goes to one tile group in the order added, so
		the copies cover the first text and the last one stays above them.
	**/
	override private function _populateBatchInternal(renderer:qenesis.uielements.drawing.BatchRenderer, absX:Float, absY:Float, absAlpha:Float):Void {
		super._populateBatchInternal(renderer, absX, absY, absAlpha);
		if (textOutlineColor == null || !visible || theme == null || absAlpha <= 0 || _text == "")
			return;
		var style = getStyle(styleKind, getState());
		if (style.textColor == null)
			return;
		var font = resolveFont(null, style.fontSize, style.font, themeManager);
		if (font == null)
			return;
		var layout = layoutContent(absX + x, absY + y, font);
		fitShownText(localizedText, font, layout.iconTile);
		if (shownText == "")
			return;
		var oc:Int = textOutlineColor;
		if ((oc >>> 24) == 0)
			oc = oc | 0xFF000000;
		var r = textOutlineSize;
		var i = 0;
		while (i < OUTLINE_DIRS.length) {
			renderer.addText(layout.textX + OUTLINE_DIRS[i] * r, layout.textY + OUTLINE_DIRS[i + 1] * r, shownText, font, oc, absAlpha, shownTextScale);
			i += 2;
		}
		renderer.addText(layout.textX, layout.textY, shownText, font, style.textColor, absAlpha, shownTextScale);
	}
}
