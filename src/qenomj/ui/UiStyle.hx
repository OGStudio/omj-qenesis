package qenomj.ui;

import qenesis.uielements.core.UIContext;
import qenesis.uielements.themes.StyleDef;
import qenesis.uielements.themes.Theme;
import qenesis.uielements.themes.keys.WidgetKind as K;
import qenesis.uielements.themes.keys.WidgetState as ST;
import qenesis.uielements.themes.presets.DefaultTheme;
import qenesis.uielements.types.FontChoice;
import qenesis.uielements.types.FontKind;

/**
	Palette, fonts and the shared style-override lists of the game UI.

	Ports the Godot styleboxes in `ui/styles/*.stylebox` and the fonts in `ui/fonts/*.tres`
	(decoded in `docs/research/proto-visuals.md` §4). All sizes are in Godot design units
	(the Godot GUI was authored for 1920×1080, `DESIGN_WIDTH` × `DESIGN_HEIGHT`); the
	application chooses the UI scale.

	Fonts: Godot used Acme Regular with a Cuprum Bold fallback for Cyrillic. Heaps fonts
	have no fallback chain and Acme has no Cyrillic, so the theme's default font is switched
	per language: `AcmeSDF` for English, `CuprumSDF` for all other languages (`apply`). Style overrides
	in this module therefore never set `font` (except for the fixed "Русский" label), only
	`fontSize`, so that a theme change re-fonts every element.

	Colours are ARGB (`0xAARRGGBB`).
**/
class UiStyle {
	/** Width of the Godot GUI design resolution (manager.gd `_process_window`). **/
	public static inline var DESIGN_WIDTH:Float = 1920;

	/** Height of the Godot GUI design resolution. **/
	public static inline var DESIGN_HEIGHT:Float = 1080;

	/** Body text size (Godot `ui_font`, 32). **/
	public static inline var TEXT_SIZE:Int = 32;

	/** Button / header text size (Godot `ui_font_bigger_buttons` / `ui_font_header`, 40). **/
	public static inline var BIG_TEXT_SIZE:Int = 40;

	/** Title text size ("VICTORY", "FAILURE", "Oh Mah Jong"; Godot `ui_font_victory`, 200). **/
	public static inline var TITLE_TEXT_SIZE:Int = 200;


	/** HUD panels and buttons: (0.4235, 0.3765, 0.3216, α 0.706), `panel.stylebox`. **/
	public static inline var PANEL:Int = 0xB46C6052;

	/** Hover/pressed colour of HUD panels and buttons, `panel_hover.stylebox`. **/
	public static inline var HOVER:Int = 0xFFCCCCCC;

	/** Dark border colour (0.1804, 0.1569, 0.1569). **/
	public static inline var BORDER:Int = 0xFF2E2828;

	/** Moves/Tiles counters: (0.24, 0.2131, 0.1824, α 0.706), `panel_info.stylebox`. **/
	public static inline var INFO:Int = 0xB43D362F;

	/** Settings header bars and the about text block (0.2902, 0.2588, 0.2196), `text_block.stylebox`. **/
	public static inline var TEXT_BLOCK:Int = 0xFF4A4238;

	/** Settings button hover (0.667 grey), `settings_button_hover.stylebox`. **/
	public static inline var SETTINGS_HOVER:Int = 0xFFAAAAAA;

	/** Settings button pressed / toggled on (0.8 grey), `settings_button_pressed.stylebox`. **/
	public static inline var SETTINGS_PRESSED:Int = 0xFFCCCCCC;

	/** Dark text on hovered/pressed buttons (0.2, 0.176, 0.176). **/
	public static inline var DARK_TEXT:Int = 0xFF332D2D;

	/** Exit button background (0.588, 0.114, 0.114, α 0.706). **/
	public static inline var EXIT_RED:Int = 0xB4961D1D;

	/** Victory panel background (0.2745, 0.4118, 0.2353). **/
	public static inline var VICTORY_GREEN:Int = 0xFF46693C;

	/** Fail panel background (0.3569, 0.0745, 0.0745). **/
	public static inline var FAIL_RED:Int = 0xFF5B1313;

	/** Alternate rows of the statistics table, between TEXT_BLOCK and SETTINGS_BG. **/
	public static inline var TABLE_ROW_ALT:Int = 0xFF5A5045;

	/** Settings panel background (0.4235, 0.3765, 0.3216), opaque. **/
	public static inline var SETTINGS_BG:Int = 0xFF6C6052;

	/** Layout/music submenu item hover (Godot default 0.6 grey), `layout_hover_button.stylebox`. **/
	public static inline var ITEM_HOVER:Int = 0xFF999999;

	/** Layout/music submenu item pressed text colour (0.32 grey), `layout_button.tscn`. **/
	public static inline var ITEM_PRESSED_TEXT:Int = 0xFF525252;

	/** Text colour (Godot labels default to white). **/
	public static inline var TEXT:Int = 0xFFFFFFFF;

	/** Fully transparent (zero RGB too, so StyleRenderer does not promote it to opaque). **/
	public static inline var CLEAR:Int = 0x00000000;

	/** Font id (res `fonts/<id>.fnt`) used for English. Acme has no Cyrillic glyphs. **/
	public static inline var FONT_EN:String = "AcmeSDF";

	/** Font id used for all other languages (Cuprum Bold, contains Latin and Cyrillic). **/
	public static inline var FONT_RU:String = "CuprumSDF";

	/** The font choice of the current theme (set by `apply`). **/
	public static var currentFont(default, null):FontChoice = {kind: FontKind.Sdf, id: FONT_EN};

	/**
		Builds the game theme for `lang` and makes it current in `ctx`: the engine's
		`DefaultTheme` (used for Godot's default-themed buttons on the victory/fail dialogs)
		plus the game's base styles, with the language's font (`AcmeSDF` for "en",
		`CuprumSDF` for "ru" or anything that is not English) as the default font at
		`TEXT_SIZE`. Every element restyles through the theme-change listeners.
		Called by `Lang.set`; may be called again at any time.
		@param ctx the UI context whose theme manager receives the theme.
		@param lang language code.
	**/
	public static function apply(ctx:UIContext, lang:String):Void {
		currentFont = fontFor(lang);
		var defs = DefaultTheme.STYLES.concat(baseStyles());
		ctx.themeManager.setTheme(new Theme(defs, currentFont, TEXT_SIZE));
	}

	/**
		The SDF font choice for a language, falling back to the Russian font, which has
		Latin glyphs too, when the language's own font file is not in the resources.
		The engine's fonts are left out of the build (`engineResources` in `buildingtool.json`).
		Qenesis asks for two of them by name before the game sets its theme, so
		`fonts/DejaVuSansSDF.fnt` and `fonts/DejaVuSansMonoSDF.fnt` are copies of `CuprumSDF.fnt`.
		@param lang language code.
	**/
	public static function fontFor(lang:String):FontChoice {
		var id = fontId(lang);
		if (!fontExists(id))
			id = FONT_RU;
		return {kind: FontKind.Sdf, id: id};
	}

	/** Preferred bundled font before checking resource availability. **/
	public static inline function fontId(lang:String):String {
		return lang == "en" ? FONT_EN : FONT_RU;
	}

	/** Whether `fonts/<id>.fnt` exists in the resources (FontUtil loads that path). **/
	static function fontExists(id:String):Bool {
		try {
			return hxd.Res.loader.exists('fonts/$id.fnt');
		} catch (e:Dynamic) {
			return false;
		}
	}

	/**
		The uniform UI scale that fits the 1920×1080 Godot design into a scene of the given
		size (`min(w / 1920, h / 1080)`), replacing Godot's non-uniform stretch. A helper for
		the application, which owns `uiContext.uiScale`.
		@param sceneWidth scene width in pixels.
		@param sceneHeight scene height in pixels.
	**/
	public static function designScale(sceneWidth:Float, sceneHeight:Float):Float {
		if (sceneWidth <= 0 || sceneHeight <= 0)
			return 1.0;
		return Math.min(sceneWidth / DESIGN_WIDTH, sceneHeight / DESIGN_HEIGHT);
	}

	/** Theme-wide game styles layered over `DefaultTheme`. **/
	static function baseStyles():Array<StyleDef> {
		return [
			new StyleDef(K.Scene, {bgColor: 0xFF000000}),
			new StyleDef(K.Label, {textColor: TEXT}),
		];
	}


	/** A Label of the given text size (white). @param size font size in design pixels. **/
	public static function label(size:Int, ?fixedFont:FontChoice):Array<StyleDef> {
		var style:Dynamic = {fontSize: size, textColor: TEXT};
		if (fixedFont != null)
			style.font = fixedFont;
		return [new StyleDef(K.Label, style)];
	}

	/**
		A plain container drawn as a box: background, optional border and corner radii
		`[TL, TR, BR, BL]`. Containers resolve as `WidgetKind.Any`.
	**/
	public static function box(bg:Int, borderWidth:Int, radius:Array<Int>):Array<StyleDef> {
		return [
			new StyleDef(K.Any, {
				bgColor: bg,
				borderColor: BORDER,
				borderWidth: borderWidth,
				radius: radius
			})
		];
	}

	/**
		HUD panel (`panel.stylebox` / `panel_info.stylebox`): bg, 4 px dark border, bottom
		corners rounded 16. Godot draws no top border; the HUD hides it above the screen edge.
		@param bg PANEL or INFO.
	**/
	public static function hudPanel(bg:Int):Array<StyleDef> {
		return box(bg, 4, [0, 0, 16, 16]);
	}

	/** A HUD dropdown's tab while its submenu hangs below it: `hudPanel` with square corners. **/
	public static function hudMenuTab():Array<StyleDef> {
		return box(PANEL, 4, [0, 0, 0, 0]);
	}

	/**
		Transparent clickable header of a HUD dropdown panel. It stays clear in every state:
		the hover highlight colours the whole panel instead (`hudPanel(HOVER)`, set by the
		HUD from the header's hover signal), as playscreen.gd `_on_panel_hover` does.
		@param hover unused (kept for callers); the header never draws a highlight itself.
	**/
	public static function panelHeader(hover:Bool):Array<StyleDef> {
		return [
			new StyleDef(K.Button, {
				bgColor: CLEAR,
				borderWidth: 0,
				radius: [0, 0, 12, 12],
				fontSize: TEXT_SIZE,
				textColor: TEXT
			}),
			new StyleDef(K.Button, {bgColor: CLEAR}, ST.Hover),
			new StyleDef(K.Button, {bgColor: CLEAR}, ST.Active),
		];
	}

	/**
		HUD icon button (`button.stylebox` + hover/pressed): bg, 4 px border, bottom corners 16;
		hover and pressed #CCCCCC. @param bg PANEL, or EXIT_RED for the exit button.
	**/
	public static function hudButton(bg:Int):Array<StyleDef> {
		return [
			new StyleDef(K.Button, {
				bgColor: bg,
				borderColor: BORDER,
				borderWidth: 4,
				radius: [0, 0, 16, 16]
			}),
			new StyleDef(K.Button, {bgColor: HOVER}, ST.Hover),
			new StyleDef(K.Button, {bgColor: HOVER}, ST.Active),
		];
	}

	/** Transport button inside the music player tab. **/
	public static function musicButton():Array<StyleDef> {
		return [
			new StyleDef(K.Button, {bgColor: CLEAR, borderWidth: 0, radius: 5}),
			new StyleDef(K.Button, {bgColor: TEXT_BLOCK}, ST.Hover),
			new StyleDef(K.Button, {bgColor: BORDER}, ST.Active),
		];
	}

	/**
		Layout/music submenu entry (`layout_button.tscn`): transparent, left-aligned, font 32;
		hover 0.6 grey, pressed white with grey text; corners 32.
	**/
	public static function submenuItem():Array<StyleDef> {
		return [
			new StyleDef(K.Button, {
				bgColor: CLEAR,
				borderWidth: 0,
				radius: 16,
				fontSize: TEXT_SIZE,
				textColor: TEXT
			}),
			new StyleDef(K.Button, {bgColor: ITEM_HOVER}, ST.Hover),
			new StyleDef(K.Button, {bgColor: 0xFFFFFFFF, textColor: ITEM_PRESSED_TEXT}, ST.Active),
		];
	}

	/** Returns styles for selectors in the settings dialog. */
	public static function settingsSelector():Array<StyleDef> {
		return [
			new StyleDef(K.Selector, {bgColor: PANEL, borderColor: BORDER, borderWidth: 4, radius: 0, fontSize: TEXT_SIZE, textColor: TEXT}),
			new StyleDef(K.SelectorButton, {bgColor: BORDER, radius: 0, borderWidth: 0}),
			new StyleDef(K.SelectorArrow, {fgColor: TEXT}),
			new StyleDef(K.Selector, {bgColor: SETTINGS_HOVER, textColor: DARK_TEXT}, ST.Hover)
		];
	}

	/**
		Settings toggle (`settings_button*.stylebox`): bg PANEL, 4 px border, corners TR/BL 16;
		hover 0.667 grey, pressed or toggled on (`WidgetState.Selected`) 0.8 grey, dark text.
		@param fixedFont when set, the font for a native language name.
	**/
	public static function settingsToggle(?fixedFont:FontChoice):Array<StyleDef> {
		var normal:Dynamic = {
			bgColor: PANEL,
			borderColor: BORDER,
			borderWidth: 4,
			radius: [0, 16, 0, 16],
			fontSize: TEXT_SIZE,
			textColor: TEXT
		};
		if (fixedFont != null)
			normal.font = fixedFont;
		return [
			new StyleDef(K.Button, normal),
			new StyleDef(K.Button, {bgColor: SETTINGS_HOVER, textColor: DARK_TEXT}, ST.Hover),
			new StyleDef(K.Button, {bgColor: SETTINGS_PRESSED, textColor: DARK_TEXT}, ST.Selected),
			new StyleDef(K.Button, {bgColor: SETTINGS_PRESSED, textColor: DARK_TEXT}, ST.Active),
		];
	}

	/**
		"Apply settings" (`save_settings_button*.stylebox`): #4A4238, corner BL 32; hover/pressed
		grey with dark text. The text colour is settings.tscn:548-549 SaveButton
		font_hover_color / font_pressed_color (0.1804, 0.1569, 0.1569) = #2E2828 (`BORDER`),
		not the toggles' #332D2D.
	**/
	public static function saveButton():Array<StyleDef> {
		return [
			new StyleDef(K.Button, {
				bgColor: TEXT_BLOCK,
				borderWidth: 0,
				radius: [0, 0, 0, 32],
				fontSize: TEXT_SIZE,
				textColor: TEXT
			}),
			new StyleDef(K.Button, {bgColor: SETTINGS_HOVER, textColor: BORDER}, ST.Hover),
			new StyleDef(K.Button, {bgColor: SETTINGS_PRESSED, textColor: BORDER}, ST.Active),
		];
	}

	/** A settings action above "Apply settings" (the About button): its look with square corners. **/
	public static function settingsAction():Array<StyleDef> {
		return [
			new StyleDef(K.Button, {
				bgColor: TEXT_BLOCK,
				borderWidth: 0,
				radius: 0,
				fontSize: TEXT_SIZE,
				textColor: TEXT
			}),
			new StyleDef(K.Button, {bgColor: SETTINGS_HOVER, textColor: BORDER}, ST.Hover),
			new StyleDef(K.Button, {bgColor: SETTINGS_PRESSED, textColor: BORDER}, ST.Active),
		];
	}

	/** Text field of the Layout creator's save dialog: white 32 px text on the dark text block colour. **/
	public static function inputField():Array<StyleDef> {
		return [
			new StyleDef(K.InputField, {
				bgColor: TEXT_BLOCK,
				borderColor: BORDER,
				borderWidth: 3,
				radius: 8,
				fontSize: TEXT_SIZE,
				textColor: TEXT
			}),
			new StyleDef(K.InputFieldCaret, {bgColor: TEXT}),
		];
	}

	/** Layout creator "Play" tab: the victory green at the HUD panels' opacity. **/
	public static inline var CREATOR_PLAY:Int = 0xB446693C;

	/**
		HUD text button of the Layout creator: the tab look of `hudButton` with the HUD's 32 px
		white text, dark text on the grey hover. @param bg PANEL, or CREATOR_PLAY.
	**/
	public static function hudTextButton(bg:Int):Array<StyleDef> {
		return [
			new StyleDef(K.Button, {
				bgColor: bg,
				borderColor: BORDER,
				borderWidth: 4,
				radius: [0, 0, 16, 16],
				fontSize: TEXT_SIZE,
				textColor: TEXT
			}),
			new StyleDef(K.Button, {bgColor: HOVER, textColor: DARK_TEXT}, ST.Hover),
			new StyleDef(K.Button, {bgColor: HOVER, textColor: DARK_TEXT}, ST.Active),
		];
	}

	/** Godot 4 default button `normal` StyleBoxFlat: (0.1, 0.1, 0.1, α 0.6). **/
	public static inline var GODOT_BUTTON:Int = 0x991A1A1A;

	/** Godot 4 default button `hover`: (0.225, 0.225, 0.225, α 0.6). **/
	public static inline var GODOT_BUTTON_HOVER:Int = 0x99393939;

	/** Godot 4 default button `pressed`: (0, 0, 0, α 0.6). **/
	public static inline var GODOT_BUTTON_PRESSED:Int = 0x99000000;

	/** Godot 4 default button font colour (0.875 grey); hover 0.95, pressed white. **/
	public static inline var GODOT_BUTTON_TEXT:Int = 0xFFDFDFDF;

	/** Text color for a hovered button. */
	public static inline var GODOT_BUTTON_TEXT_HOVER:Int = 0xFFF2F2F2;

	/** Outline colour of the dialog titles and settings headers (0.2, 0.176, 0.176). **/
	public static inline var TITLE_OUTLINE:Int = 0x332D2D;

	/** Outline colour of the "Oh Mah Jong" loading title (0.502, 0.349, 0.204). **/
	public static inline var LOGO_OUTLINE:Int = 0x805934;

	/** Text outline colour of the victory/fail buttons (victory.tscn / fail.tscn `font_outline_color = Color(0, 0, 0, 1)`). **/
	public static inline var DIALOG_BUTTON_OUTLINE:Int = 0xFF000000;

	/** Text outline width of the victory/fail buttons (`outline_size = 1`). **/
	public static inline var DIALOG_BUTTON_OUTLINE_SIZE:Float = 1;

	/**
		Victory/fail dialog button at font 40 with Godot 4's default button theme (victory.tscn
		and fail.tscn have no style override): a dark translucent flat box with corner radius 3
		and lighter / darker hover and pressed boxes.
	**/
	public static function dialogButton():Array<StyleDef> {
		return [
			new StyleDef(K.Button, {
				bgColor: GODOT_BUTTON,
				borderWidth: 0,
				radius: 3,
				fontSize: BIG_TEXT_SIZE,
				textColor: GODOT_BUTTON_TEXT
			}),
			new StyleDef(K.Button, {bgColor: GODOT_BUTTON_HOVER, textColor: GODOT_BUTTON_TEXT_HOVER}, ST.Hover),
			new StyleDef(K.Button, {bgColor: GODOT_BUTTON_PRESSED, textColor: TEXT}, ST.Active),
			new StyleDef(K.Button, {bgColor: GODOT_BUTTON, textColor: GODOT_BUTTON_DISABLED_TEXT}, ST.Disabled),
		];
	}

	/** Godot 4 default disabled button font colour (0.875 grey at α 0.5). **/
	public static inline var GODOT_BUTTON_DISABLED_TEXT:Int = 0xFF6F6F6F;

	/**
		Gives a label Godot's text outline (`outline_size` / `font_outline_color` theme
		overrides): the label draws through its own `h2d.Text` (centred alignment, which the
		engine Label renders outside the batch) and gets a `ScaledOutline` filter (an
		`h2d.filter.Outline` rendered at the label's on-screen scale, so titles stay sharp
		when the UI scale is above 1, i.e. windows larger than 1920×1080).
		The label then wraps at its own width, and the engine measures the text a little
		narrower than `h2d.Text` lays it out, so a label exactly as wide as its text can wrap
		its last word: give it more room (stretch it, let it grow, or set `expectedWidth`);
		the text stays centred.
		@param label the label (a title or header).
		@param size outline width in design pixels (Godot outline_size; 3 for titles, 11 for the logo).
		@param color RGB outline colour.
	**/
	public static function outline(label:qenesis.uielements.widgets.Label, size:Float, color:Int):Void {
		label.textAlign = h2d.Text.Align.Center;
		label.filter = new ScaledOutline(size, color, 0.5);
	}

	/** The read-only "about" text block (`text_block.stylebox`) as a scroll box. **/
	public static function textBlock():Array<StyleDef> {
		return [new StyleDef(K.ScrollBox, {bgColor: TEXT_BLOCK, borderWidth: 0, radius: 0})];
	}
}
