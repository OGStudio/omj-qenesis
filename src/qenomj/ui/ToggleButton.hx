package qenomj.ui;

import h2d.Font;
import h2d.Tile;
import qenesis.uielements.themes.StyleDef;
import qenesis.uielements.themes.keys.WidgetState;

/**
	A settings option button with a check mark: Godot's toggle-mode `CheckBox` styled with
	`settings_button*.stylebox` and the `check.png` / `empty.png` icons (`ui/settings.tscn`).
	Toggled on, it draws the pressed look through `WidgetState.Selected` (see
	`UiStyle.settingsToggle`).

	Layout, as Godot's CheckBox draws it: the text is right-aligned (`alignment = 2` on every
	settings CheckBox) and the check icon sits at the left content edge (Godot `CheckBox`
	draws its icon at the style's left margin, whatever the text alignment). So every toggle
	has its text against the right edge, and a checked one shows the mark at the far left.

	Size: Godot's `custom_minimum_size` is (141, 36), but the content is taller than 36: the
	32 px Acme line is 41 px and `settings_button.stylebox` has 4 px borders and no content
	margins (so the margins default to the borders), 41 + 2 × 4 = 49. The editor-saved
	layout in settings.tscn shows those 49 px rows (e.g. HBoxContainer offset_top 70 →
	offset_bottom 119, every CheckBox offset_bottom 49). The toggles are therefore 49 tall
	in both languages here (`HEIGHT`), at least 141 wide.

	Unchecked, Godot showed `empty.png` (1×1 transparent) at its native size, i.e. nothing.
	Here the unchecked state has no icon at all (a 1×1 image scaled up to the icon size drew a
	dark square, sampled from the atlas around it); instead the left padding grows by the
	icon's width, so the button measures the same in both states.

	The button does not change `checked` by itself: the owner (radio group or toggle)
	decides in its click handler, so a radio button pressed twice stays on.
**/
class ToggleButton extends TextButton {
	/** Icon shown when on. **/
	public static inline var CHECK_ICON:String = "qenomj/ui/check.png";

	/** Godot's icon when off (1×1 transparent). Not drawn here; kept for reference. **/
	public static inline var EMPTY_ICON:String = "qenomj/ui/empty.png";

	/** Godot `custom_minimum_size.x` of the settings CheckBoxes. **/
	public static inline var MIN_WIDTH:Float = 141;

	/** Height of the settings CheckBoxes as Godot laid them out (41 px line + 2 × 4 px border margins). **/
	public static inline var HEIGHT:Float = 49;

	/**
		Drawn size of the check icon (largest dimension). check.png is 28×25 and Godot drew it
		at that size; 24 here keeps the Russian difficulty row (longer words) inside the 760 px
		content width, which Godot only managed by letting the boxes overhang through the
		stylebox's 5 px expand margins.
	**/
	static inline var ICON_SIZE:Float = 24;

	/** Gap between the icon and the text (Godot CheckBox `h_separation` 4). **/
	static inline var ICON_SPACING:Float = 4;

	/** Left padding while checked; unchecked adds `ICON_SIZE + ICON_SPACING`. **/
	static inline var PAD_LEFT:Float = 6;

	/** Right padding (text to the right edge). **/
	static inline var PAD_RIGHT:Float = 8;

	/** Whether the option is on. Changing it redraws and swaps the icon. **/
	public var checked(default, set):Bool = false;

	/**
		@param id stable element id.
		@param text localization key (or a literal when `localize` is turned off).
		@param onClick click handler.
		@param styleOverrides look (`UiStyle.settingsToggle`).
	**/
	public function new(id:String, text:String, onClick:Void->Void, styleOverrides:Array<StyleDef>) {
		super(text, MIN_WIDTH, HEIGHT, onClick, styleOverrides);
		this.id = id;
		this.iconSize = ICON_SIZE;
		this.iconSpacing = ICON_SPACING;
		this.contentAlignment = End;
		applyIcon();
	}

	function set_checked(v:Bool):Bool {
		if (checked != v) {
			checked = v;
			applyIcon();
			invalidate();
		}
		return v;
	}

	/** Check icon when on; no icon and a wider left padding (same measured width) when off. **/
	function applyIcon():Void {
		var left = checked ? PAD_LEFT : PAD_LEFT + ICON_SIZE + ICON_SPACING;
		icon = checked ? CHECK_ICON : null;
		if (padding == null || padding.left != left)
			padding = {top: 2, right: PAD_RIGHT, bottom: 2, left: left};
	}

	/** Text right-aligned (base layout), the check icon moved to the left content edge. **/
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
		if (layout.iconTile != null)
			layout.iconX = offsetX + PAD_LEFT;
		return layout;
	}

	/** Adds `Selected` while checked so the theme draws the toggled-on look. **/
	override public function getState():Int {
		var s = super.getState();
		if (checked)
			s = s | WidgetState.Selected;
		return s;
	}
}
