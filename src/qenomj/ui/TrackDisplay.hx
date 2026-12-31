package qenomj.ui;

import h2d.Font;
import h2d.Mask;
import h2d.Text;
import qenesis.uielements.core.FontUtil.resolveFont;
import qenesis.uielements.core.UIElement;
import qenesis.uielements.drawing.StyleRenderer;
import qenesis.uielements.themes.Style;

/**
	The track window of the HUD music player: a small recessed "dial window" set into the
	wooden player panel, with the track name in warm cream text that scrolls through the
	window when it is longer than the window (a marquee, with a `SEPARATOR` between laps).

	The window is what lets the player's text be smaller than the 32 px HUD captions without
	looking squeezed: it reads as a display behind glass, not as a shrunken label.

	Drawing: the frame (bottom lip highlight, dark window with the HUD border, shadow under
	the top edge) goes into the UI batch; the text is an `h2d.Text` inside an `h2d.Mask`, a
	native child like the engine Label's aligned text, so it is clipped to the window at
	any UI scale and scrolls by moving the text, without rebuilding the batch.
**/
class TrackDisplay extends UIElement {
	/** Window size in design units. **/
	public static inline var WIDTH:Float = 172;

	/** Track display height in HUD design units. */
	public static inline var HEIGHT:Float = 31;

	/** Text size in design units (the window gives it its own frame, so it may be smaller than the HUD's 32). **/
	static inline var FONT_SIZE:Int = 22;

	/** Horizontal inner margin of the text. **/
	static inline var TEXT_MARGIN:Float = 9;

	/**
		Glass of the window: the counters' translucent dark brown (`UiStyle.INFO`, α 0.706 like
		every HUD panel). It lies over the player panel, so the scene shows through both.
	**/
	static inline var WINDOW:Int = UiStyle.INFO;

	/** Light lip under the window: the panel's edge catching light below the recess. **/
	static inline var LIP:Int = 0x33FFEAD0;

	/** Shadow cast by the panel's edge onto the top of the window. **/
	static inline var TOP_SHADOW:Int = 0x66000000;

	/** Track text: warm cream, like an old radio dial. **/
	static inline var TEXT_ON:Int = 0xFFF0D9A8;

	/** Text when there is no music (dimmed dial). **/
	static inline var TEXT_OFF:Int = 0xFF8C7B66;

	/** Marquee speed in design units per second. **/
	static inline var SCROLL_SPEED:Float = 30;

	/** Pause at the start of every lap, in seconds. **/
	static inline var LAP_PAUSE:Float = 2.0;

	/** Shown between the end of the title and its next lap. **/
	static inline var SEPARATOR:String = "   ***   ";

	/** Translation key or literal shown in the window (see `localizeText`). **/
	public var text(default, null):String = "";

	/** Whether `text` is a translation key. **/
	public var localizeText(default, null):Bool = false;

	/** Whether a track is available (cream text) or not (dimmed). **/
	public var lit(default, null):Bool = false;

	var mask:Null<Mask>;
	var textObj:Null<Text>;
	var shownText:String = "";
	var lapWidth:Float = 0;
	var scrolling:Bool = false;
	var offset:Float = 0;
	var pause:Float = LAP_PAUSE;

	final lipStyle = new Style({bgColor: LIP, borderWidth: 0, radius: 7});
	final windowStyle = new Style({
		bgColor: WINDOW,
		borderColor: UiStyle.BORDER,
		borderWidth: 2,
		radius: 7
	});
	final shadowStyle = new Style({bgColor: TOP_SHADOW, borderWidth: 0, radius: [5, 5, 0, 0]});

	/** Creates the container for the scrolling track label. */
	public function new() {
		super(0, 0, WIDTH, HEIGHT);
	}

	/**
		Sets the shown text. Restarts the marquee when the text changes.
		@param text track name, or a translation key when `localize` is set.
		@param localize whether `text` is a translation key ("No Music").
		@param lit whether a track is available.
	**/
	public function setTrack(text:String, localize:Bool, lit:Bool):Void {
		if (this.text == text && localizeText == localize && this.lit == lit)
			return;
		this.text = text;
		localizeText = localize;
		this.lit = lit;
		invalidate();
	}

	/** The text in the current language. **/
	function displayText():String {
		return localizeText ? Lang.tr(text) : text;
	}

	override private function _populateBatchInternal(renderer:qenesis.uielements.drawing.BatchRenderer, absX:Float, absY:Float, absAlpha:Float):Void {
		if (!visible || theme == null || absAlpha <= 0)
			return;
		var px = absX + x;
		var py = absY + y;
		var w = elementWidth;
		var h = elementHeight;
		StyleRenderer.addBatchBox(renderer, px, py + 1, w, h - 1, lipStyle, absAlpha, context);
		StyleRenderer.addBatchBox(renderer, px, py, w, h - 1, windowStyle, absAlpha, context);
		StyleRenderer.addBatchBox(renderer, px + 2, py + 2, w - 4, 5, shadowStyle, absAlpha, context);

		var font = resolveFont(null, FONT_SIZE, null, themeManager);
		if (font == null)
			return;
		ensureText(font);

		var animated = renderer.nativeObjectParent != null;
		var nativeParent:h2d.Object = animated ? cast renderer.nativeObjectParent : this;
		if (mask.parent != nativeParent)
			nativeParent.addChild(mask);
		var innerW = w - 2 * TEXT_MARGIN;
		mask.width = Std.int(Math.max(0, innerW));
		var bw = windowStyle.borderWidth;
		var innerH = h - 1 - 2 * bw;
		mask.height = Std.int(Math.max(0, innerH));
		mask.x = (animated ? px : 0) + TEXT_MARGIN;
		mask.y = (animated ? py : 0) + bw;
		mask.visible = true;

		var col = lit ? TEXT_ON : TEXT_OFF;
		textObj.textColor = col & 0xFFFFFF;
		textObj.alpha = animated ? absAlpha : 1.0;

		var title = displayText();
		var titleW = textObj.calcTextWidth(title);
		var wantScroll = titleW > innerW;
		var content = wantScroll ? title + SEPARATOR + title : title;
		if (content != shownText || wantScroll != scrolling) {
			shownText = content;
			textObj.text = content;
			scrolling = wantScroll;
			lapWidth = wantScroll ? textObj.calcTextWidth(title + SEPARATOR) : 0;
			offset = 0;
			pause = LAP_PAUSE;
		}
		textObj.y = Math.round((innerH - font.lineHeight) / 2);
		placeText(innerW, titleW);
	}

	function ensureText(font:Font):Void {
		if (mask == null)
			mask = new Mask(1, 1, this);
		if (textObj == null) {
			textObj = new Text(font, mask);
			textObj.smooth = true;
		}
		if (textObj.font != font) {
			textObj.font = font;
			shownText = "";
		}
	}

	/** Places the text: centred when it fits, at the marquee offset when it scrolls. **/
	function placeText(innerW:Float, titleW:Float):Void {
		if (textObj == null)
			return;
		textObj.x = scrolling ? -Math.round(offset) : Math.round((innerW - titleW) / 2);
	}

	/** Advances the marquee. **/
	override public function update(dt:Float):Void {
		super.update(dt);
		if (!scrolling || textObj == null || lapWidth <= 0)
			return;
		if (pause > 0) {
			pause -= dt;
			return;
		}
		offset += SCROLL_SPEED * dt;
		if (offset >= lapWidth) {
			offset = 0;
			pause = LAP_PAUSE;
		}
		textObj.x = -Math.round(offset);
	}
}
