package qenomj.ui;

import qenesis.uielements.containers.Container;
import qenesis.uielements.containers.FreeLayout;
import qenesis.uielements.containers.HBox;
import qenesis.uielements.containers.ScrollBox;
import qenesis.uielements.containers.VBox;
import qenesis.uielements.core.FontUtil;
import qenesis.uielements.core.TextHelper;
import qenesis.uielements.core.UIElement;
import qenesis.uielements.themes.StyleDef;
import qenesis.uielements.themes.keys.WidgetKind as K;
import qenesis.uielements.types.Alignment;
import qenesis.uielements.widgets.Button;
import qenesis.uielements.widgets.ClickableBlock;
import qenesis.uielements.widgets.Label;
import qenesis.uielements.widgets.Spacer;

/**
	The in-game HUD: a row of tab-like panels hanging from the top edge, plus the exit
	button (top right) and the FPS counter (bottom right).

	Ports `ui/playscreen.tscn` and the UI half of `scripts/playscreen.gd`. Left to right:
	10 px, Layout panel (dropdown), flexible gap (at least 40), Undo, 10, Hint, 40,
	"Possible moves:" counter, 10, "Tiles to remove:" counter, 40, Music player, 10, Statistics
	(an addition: the statistics window), 10, Settings.
	(Godot had the music player as a dropdown next to the Layout panel; it is no longer a
	dropdown, so it sits with Settings, apart from the game controls.)

	Input: the root and every plain container/label are non-interactive (no `h2d.Interactive`
	outside debug builds, a pass-through one inside), so clicks on empty HUD areas fall
	through `UIContext` to the world input layer (gap.md b4). Only the buttons and the
	panel headers block clicks.

	The Mode panel (an addition: Godot had one mode) sits left of the Layout panel; the Layout
	menu is refilled with the selected mode's layouts (`setLayouts`).

	Element ids (for the debug API): `hudModes`, `hudLayouts` (panel headers),
	`hudMode_<modeId>` and `hudLayout_<layoutId>` (submenu entries), `hudModeName`,
	`hudMusic`, `hudMusicPrevious`, `hudMusicToggle`, `hudMusicNext` (music player),
	`hudUndo`, `hudHint`, `hudStats`, `hudSettings`, `hudExit`, `hudMovesLabel`, `hudTilesLabel`,
	`hudLayoutName`, `hudMusicName`, `hudFps`, `hudBar` (the top row).
**/
class Hud {
	/** Fixed spacing values of playscreen.tscn. **/
	static inline var GAP:Float = 10;

	static inline var BIG_GAP:Float = 40;

	/** Height of the HUD buttons / panels (Godot 45/46). **/
	public static inline var BAR_HEIGHT:Float = 45;

	/** Godot panels have no top border: the bar is shifted up by the border width. **/
	static inline var HIDDEN_TOP_BORDER:Float = 4;

	/**
		Width kept free at the right of the bar for the exit button (48), its right margin (11)
		and a gap, also while the button is hidden, so the bar does not change size when
		full screen is toggled.
	**/
	static inline var EXIT_RESERVE:Float = 48 + 11 + 2 * GAP;

	/**
		Full-screen, input-transparent root of the HUD; the application passes it to
		`setRoot`. (Typed `Container`, a `UIElement`, so that `setRoot(hud.root)` compiles.)
	**/
	public var root(default, null):Container;

	final listener:HudListener;
	final showExit:Bool;
	var menuVisible:Bool = true;
	var exitAllowed:Bool = true;

	var top:HBox;
	var bar:HBox;
	var exitButton:IconButton;
	var fpsLabel:Label;
	var movesLabel:Label;
	var tilesLabel:Label;
	var modeMenu:DropPanel;
	var gameOnlyModeItems:Array<Button> = [];
	var layoutMenu:DropPanel;
	var musicName:TrackDisplay;

	/** The music player's panel. **/
	var musicPlayer:HBox;
	var musicPrevious:Button;
	var musicToggle:Button;
	var musicNext:Button;
	var musicPlaying:Bool = false;
	var gameGroup:HBox;
	var gameSpacer:Spacer;
	var creatorGroup:HBox;

	/** The Statistics button and its gap (hidden in the Layout creator). **/
	var statsGroup:HBox;
	var toolButton:Button;
	var creatorTilesLabel:Label;

	/** Text of the creator's tool button at start (translation key; see `setCreatorTool`). **/
	static inline var TOOL_PLACE:String = "Tool: Place";

	/**
		Builds the HUD.
		@param listener receives the button actions.
		@param modes the game modes for the Mode menu; `name` is a translation key.
		@param layouts the layout menu of the starting mode (sorted by `menuIndex`); `name` is a translation key. `setLayouts` replaces it.
		@param showExit whether this build may show the exit button (desktop builds).
		@param beforeLayout called once a frame, after the input and before the HUD's layout: the
		place to call `fitBar`, so that no frame shows a bar that does not fit.
	**/
	public function new(listener:HudListener, modes:Array<{id:String, name:String, ?gameOnly:Bool}>, layouts:Array<{id:String, name:String}>,
			showExit:Bool, beforeLayout:Void->Void) {
		this.listener = listener;
		this.showExit = showExit;

		var rootBox = new HudRoot(beforeLayout);
		rootBox.id = "hudRoot";
		root = rootBox;

		top = new HBox(0, 0, 0, 0, 0, Alignment.Start);
		top.id = "hudTop";
		rootBox.add(top);

		bar = new HBox(0, 0, 0, 0, 0, Alignment.Start);
		bar.id = "hudBar";
		bar.padding = {top: -HIDDEN_TOP_BORDER, right: 0, bottom: 0, left: 0};
		top.add(bar, {grow: 1, fitContainer: true});

		bar.add(fixedSpacer(GAP));

		modeMenu = new DropPanel("hudModes", "Mode:", "hudModeName", function() toggleMenu(modeMenu));
		for (m in modes) {
			var modeId = m.id;
			var item = modeMenu.addItem("hudMode_" + modeId, m.name, true, function() {
				closeMenus();
				listener.onModeChosen(modeId);
			});
			if (m.gameOnly == true)
				gameOnlyModeItems.push(item);
		}
		bar.add(modeMenu.slot);

		bar.add(fixedSpacer(GAP));

		layoutMenu = new DropPanel("hudLayouts", "Layout:", "hudLayoutName", function() toggleMenu(layoutMenu));
		setLayouts(layouts);
		bar.add(layoutMenu.slot);

		musicPlayer = new HBox(0, 0, 0, BAR_HEIGHT + HIDDEN_TOP_BORDER, 3, Alignment.Center);
		musicPlayer.id = "hudMusic";
		musicPlayer.styleOverrides = UiStyle.hudPanel(UiStyle.PANEL);
		musicPlayer.padding = {top: HIDDEN_TOP_BORDER, right: 8, bottom: 0, left: 8};
		musicName = new TrackDisplay();
		musicName.id = "hudMusicName";
		musicPlayer.add(musicName);
		musicPlayer.add(fixedSpacer(3));
		musicPrevious = musicButton("hudMusicPrevious", "music_previous", function() listener.onMusicStep(-1));
		musicToggle = musicButton("hudMusicToggle", "music_play", listener.onMusicToggle);
		musicNext = musicButton("hudMusicNext", "music_next", function() listener.onMusicStep(1));
		musicPlayer.add(musicPrevious);
		musicPlayer.add(musicToggle);
		musicPlayer.add(musicNext);
		refreshMusicHints();

		gameGroup = new HBox(0, 0, 0, 0, 0, Alignment.Start);
		gameGroup.id = "hudGameGroup";
		gameGroup.add(fixedSpacer(BIG_GAP));
		gameGroup.add(new IconButton("hudUndo", "qenomj/ui/undo_white.png", "qenomj/ui/undo_dark.png", 48, BAR_HEIGHT + HIDDEN_TOP_BORDER,
			function() listener.onUndo(), UiStyle.hudButton(UiStyle.PANEL)));
		gameGroup.add(fixedSpacer(GAP));
		gameGroup.add(new IconButton("hudHint", "qenomj/ui/hint_white.png", "qenomj/ui/hint_dark.png", 48, BAR_HEIGHT + HIDDEN_TOP_BORDER,
			function() listener.onHint(), UiStyle.hudButton(UiStyle.PANEL)));
		gameGroup.add(fixedSpacer(BIG_GAP));

		movesLabel = valueLabel("hudMovesLabel", "0");
		movesLabel.expectedWidth = 40;
		gameGroup.add(infoPanel("hudMovesPanel", "Possible moves:", movesLabel));
		gameGroup.add(fixedSpacer(GAP));
		tilesLabel = valueLabel("hudTilesLabel", "0/0");
		tilesLabel.expectedWidth = 124;
		gameGroup.add(infoPanel("hudTilesPanel", "Tiles to remove:", tilesLabel));
		gameGroup.add(fixedSpacer(BIG_GAP));
		gameSpacer = new Spacer();
		bar.add(gameSpacer);
		bar.add(gameGroup);

		creatorGroup = new HBox(0, 0, 0, 0, 0, Alignment.Start);
		creatorGroup.id = "hudCreatorGroup";
		creatorGroup.visible = false;
		creatorGroup.add(fixedSpacer(BIG_GAP));
		creatorGroup.add(new IconButton("hudCreatorUndo", "qenomj/ui/undo_white.png", "qenomj/ui/undo_dark.png", 48,
			BAR_HEIGHT + HIDDEN_TOP_BORDER, function() listener.onUndo(), UiStyle.hudButton(UiStyle.PANEL)));
		creatorGroup.add(fixedSpacer(GAP));
		toolButton = creatorButton("hudCreatorTool", TOOL_PLACE, UiStyle.PANEL, listener.onCreatorTool);
		creatorGroup.add(toolButton);
		creatorGroup.add(fixedSpacer(GAP));
		creatorGroup.add(creatorButton("hudCreatorClear", "Clear", UiStyle.PANEL, listener.onCreatorClear));
		creatorGroup.add(fixedSpacer(BIG_GAP));
		creatorTilesLabel = valueLabel("hudCreatorTilesLabel", "0");
		creatorGroup.add(infoPanel("hudCreatorTilesPanel", "Tiles:", creatorTilesLabel));
		creatorGroup.add(fixedSpacer(BIG_GAP));
		creatorGroup.add(creatorButton("hudCreatorPlay", "Play", UiStyle.CREATOR_PLAY, listener.onCreatorPlay));
		creatorGroup.add(fixedSpacer(GAP));
		creatorGroup.add(creatorButton("hudCreatorSave", "Save", UiStyle.PANEL, listener.onCreatorSave));
		creatorGroup.add(fixedSpacer(BIG_GAP));
		bar.add(creatorGroup);

		bar.add(musicPlayer);
		bar.add(fixedSpacer(GAP));

		statsGroup = new HBox(0, 0, 0, 0, 0, Alignment.Start);
		statsGroup.id = "hudStatsGroup";
		statsGroup.add(new IconButton("hudStats", "qenomj/ui/stats_white.png", "qenomj/ui/stats_dark.png", 48, BAR_HEIGHT + HIDDEN_TOP_BORDER,
			function() {
				closeMenus();
				listener.onStats();
			}, UiStyle.hudButton(UiStyle.PANEL)));
		statsGroup.add(fixedSpacer(GAP));
		bar.add(statsGroup);

		bar.add(new IconButton("hudSettings", "qenomj/ui/settings_white.png", "qenomj/ui/settings_dark.png", 48,
			BAR_HEIGHT + HIDDEN_TOP_BORDER, function() {
				closeMenus();
				listener.onSettings();
			}, UiStyle.hudButton(UiStyle.PANEL)));

		var exitHolder = new FreeLayout(0, 0, EXIT_RESERVE);
		exitHolder.visible = showExit;
		exitButton = new IconButton("hudExit", "qenomj/ui/exit_white.png", "qenomj/ui/exit_dark.png", 48, BAR_HEIGHT + HIDDEN_TOP_BORDER,
			function() listener.onExit(), UiStyle.hudButton(UiStyle.EXIT_RED));
		exitButton.x = 2 * GAP;
		exitButton.y = -HIDDEN_TOP_BORDER;
		exitHolder.add(exitButton);
		top.add(exitHolder);

		rootBox.add(new Spacer(), {grow: 1});

		var bottom = new HBox(0, 0, 0, 0, 0, Alignment.End);
		bottom.id = "hudBottom";
		bottom.add(new Spacer(), {grow: 1});
		fpsLabel = new Label("", 0, 0, UiStyle.label(UiStyle.TEXT_SIZE));
		fpsLabel.id = "hudFps";
		fpsLabel.localize = false;
		fpsLabel.visible = false;
		fpsLabel.expectedWidth = 140;
		bottom.add(fpsLabel);
		bottom.add(fixedSpacer(GAP));
		rootBox.add(bottom);
		var bottomMargin = new Spacer(0, 8);
		bottomMargin.layoutParams = {grow: 0};
		rootBox.add(bottomMargin);

		updateExitVisibility();
	}

	/**
		Shows the counters: "removed/total" tiles and the number of possible moves
		(playscreen.gd `set_tiles_counter` / `set_moves_counter`). Assigns only on change.
	**/
	public function setCounters(removed:Int, total:Int, possibleMoves:Int):Void {
		var t = '$removed/$total';
		if (tilesLabel.text != t)
			tilesLabel.text = t;
		var m = Std.string(possibleMoves);
		if (movesLabel.text != m)
			movesLabel.text = m;
	}

	/**
		Replaces the entries of the Layout menu (the layouts of the selected mode). Entry ids are
		`hudLayout_<layoutId>`; a pick calls `onLayoutChosen(layoutId)`.
	**/
	public function setLayouts(layouts:Array<{id:String, name:String}>):Void {
		layoutMenu.clearItems();
		for (l in layouts) {
			var layoutId = l.id;
			layoutMenu.addItem("hudLayout_" + layoutId, l.name, true, function() {
				closeMenus();
				listener.onLayoutChosen(layoutId);
			});
		}
	}

	/**
		Switches the bar between the game controls (Undo, Hint, counters) and the Layout
		creator's (Undo, tool, Clear, tile count, Play, Save).
	**/
	public function setCreatorMode(on:Bool):Void {
		closeMenus();
		for (item in gameOnlyModeItems)
			item.visible = !on;
		modeMenu.invalidateSize();
		gameSpacer.visible = !on;
		if (creatorGroup.visible != on)
			creatorGroup.visible = on;
		if (gameGroup.visible == on)
			gameGroup.visible = !on;
		if (statsGroup.visible == on)
			statsGroup.visible = !on;
	}

	/** Whether the bar shows the Layout creator's controls. **/
	public function isCreatorMode():Bool {
		return creatorGroup.visible;
	}

	/** Shows the creator's tool. @param key translation key: "Tool: Place", "Tool: Remove" or "Tool: Camera". **/
	public function setCreatorTool(key:String):Void {
		if (toolButton.text != key)
			toolButton.text = key;
	}

	/** Shows the number of tiles of the layout being created. **/
	public function setCreatorTiles(count:Int):Void {
		var t = Std.string(count);
		if (creatorTilesLabel.text != t)
			creatorTilesLabel.text = t;
	}

	/** Shows the current game mode. @param name translation key, e.g. "Mahjong". **/
	public function setModeName(name:String):Void {
		modeMenu.setValue(name);
	}

	/** Shows the current layout name. Bundled names can be translated. **/
	public function setLayoutName(name:String, localize:Bool = true):Void {
		layoutMenu.setValue(LayoutName.shown(name), localize);
	}

	/** Shows the selected track and the action of the play/stop button. **/
	public function setMusic(name:Null<String>, playing:Bool):Void {
		var text = name ?? "No Music";
		musicName.setTrack(text, name == null, name != null);
		musicPrevious.enabled = name != null;
		musicToggle.enabled = name != null;
		musicNext.enabled = name != null;
		musicPlaying = playing;
		musicToggle.icon = playing ? "qenomj/ui/music_stop.png" : "qenomj/ui/music_play.png";
		refreshMusicHints();
	}

	/**
		Shows or hides the HUD bar (Godot `menu.visible`; hidden while a dialog is open or
		during loading). Hiding also closes the submenus. The FPS label is not affected.
	**/
	public function setMenuVisible(v:Bool):Void {
		if (!v)
			closeMenus();
		menuVisible = v;
		if (bar.visible != v)
			bar.visible = v;
		updateExitVisibility();
	}

	/**
		Fits the bar into `width`, less the exit button's corner (`EXIT_RESERVE`). Long translations
		can make the bar wider than the 1920-unit design. A bar that does not fit drops, one after
		another until it does: the captions of both dropdowns ("Mode:" and "Layout:"; the values
		and arrows still tell them apart), then the track's name, then the whole music player.

		What is dropped follows from the shown texts and `width` alone, never from what was dropped
		before. An open submenu does not count: it hangs below the bar and takes no room in it.

		Call it from `beforeLayout`; it does nothing while neither the bar nor `width` changes.
		A hidden bar is fitted too, so it fits when it appears. (Scaling the bar down is not an
		option: the batched UI draws children at their layout positions and ignores an `h2d` scale
		on a container.)
		@param width room for the bar and the exit button's corner, in HUD units.
	**/
	public function fitBar(width:Float):Void {
		if (!bar._measureDirty && !bar._descendantMeasureDirty && width == fittedInto && bar.measuredWidth == fittedWidth)
			return;
		var avail = width - (showExit ? EXIT_RESERVE : 0);
		for (level in 0...COMPACT_NO_MUSIC + 1) {
			setCompact(level);
			modeMenu.syncSize();
			layoutMenu.syncSize();
			bar.measure(null, null);
			if (bar.measuredWidth <= avail)
				break;
		}
		fittedInto = width;
		fittedWidth = bar.measuredWidth;
		top.invalidateLayout();
	}

	/** The arguments and the result of the last `fitBar`. **/
	var fittedInto:Float = -1;

	var fittedWidth:Float = -1;

	/**
		Keeps the HUD clear of the screen's unsafe edges (rounded corners, camera cutouts,
		system gesture areas): pads the root by these amounts, in HUD units. The bar still
		hangs from the top of the padded area. Assigns only on change.
	**/
	public function setInsets(left:Float, top:Float, right:Float, bottom:Float):Void {
		var p = root.padding;
		if (p != null && p.left == left && p.top == top && p.right == right && p.bottom == bottom)
			return;
		root.padding = {top: top, right: right, bottom: bottom, left: left};
	}

	/** The width of the bar as `fitBar` left it, in HUD units (0 before the first call). **/
	public function barWidth():Float {
		return bar.measuredWidth;
	}

	/** What the bar has dropped to fit (`fitBar`): 0 nothing, then the steps below, each with those before it. **/
	var compact:Int = 0;

	static inline var COMPACT_CAPTIONS:Int = 1;
	static inline var COMPACT_NO_TRACK:Int = 2;
	static inline var COMPACT_NO_MUSIC:Int = 3;

	function setCompact(level:Int):Void {
		if (compact == level)
			return;
		compact = level;
		for (m in [modeMenu, layoutMenu])
			m.setCaptionVisible(level < COMPACT_CAPTIONS);
		musicName.visible = level < COMPACT_NO_TRACK;
		musicPlayer.visible = level < COMPACT_NO_MUSIC;
	}

	/** Whether the HUD bar is visible. **/
	public function isMenuVisible():Bool {
		return menuVisible;
	}

	/**
		Extra condition for the exit button (Godot shows it only in full screen on desktop,
		playscreen.gd `_process`). The button is visible when `showExit` was given, the menu is
		visible and this flag is true (default true).
	**/
	public function setExitVisible(v:Bool):Void {
		exitAllowed = v;
		updateExitVisibility();
	}

	/** Shows an FPS text at the bottom right (e.g. "fps: 60"); null hides it. **/
	public function setFps(text:Null<String>):Void {
		if (text == null) {
			if (fpsLabel.visible)
				fpsLabel.visible = false;
			return;
		}
		if (!fpsLabel.visible)
			fpsLabel.visible = true;
		if (fpsLabel.text != text)
			fpsLabel.text = text;
	}

	/**
		Re-applies the translated texts after a language change. Labels and buttons localize
		their keys automatically when the localization manager changes (UIContext redraws and
		re-lays-out everything), so this only forces a fresh layout of the HUD tree.
	**/
	public function refreshTexts():Void {
		refreshMusicHints();
		invalidateTree(root);
	}

	/** Whether a submenu is open. **/
	public function isMenuOpen():Bool {
		return modeMenu.isOpen || layoutMenu.isOpen;
	}

	/** Closes every submenu (also called when an entry is chosen). **/
	public function closeMenus():Void {
		modeMenu.setOpen(false);
		layoutMenu.setOpen(false);
	}


	/** Toggles one submenu and closes the other. **/
	function toggleMenu(mine:DropPanel):Void {
		mine.setOpen(!mine.isOpen);
		for (other in [modeMenu, layoutMenu])
			if (other != mine)
				other.setOpen(false);
		mine.clearHover();
	}

	function musicButton(id:String, icon:String, action:Void->Void):Button {
		var button = new Button("", 0, 0, 30, 32, function() {
			closeMenus();
			action();
		}, UiStyle.musicButton());
		button.id = id;
		button.icon = 'qenomj/ui/$icon.png';
		button.padding = {top: 0, right: 0, bottom: 0, left: 0};
		return button;
	}

	/** A Layout creator tab button with a text (translation key). **/
	function creatorButton(id:String, key:String, bg:Int, action:Void->Void):Button {
		var b = new TextButton(key, 0, BAR_HEIGHT + HIDDEN_TOP_BORDER, function() {
			closeMenus();
			action();
		}, UiStyle.hudTextButton(bg));
		b.id = id;
		b.padding = {top: HIDDEN_TOP_BORDER, right: 16, bottom: 0, left: 16};
		return b;
	}

	function refreshMusicHints():Void {
		musicPrevious.hint = Lang.tr("Previous track");
		musicToggle.hint = Lang.tr(musicPlaying ? "Stop music" : "Play music");
		musicNext.hint = Lang.tr("Next track");
	}

	function updateExitVisibility():Void {
		var v = showExit && menuVisible && exitAllowed;
		if (exitButton.visible != v)
			exitButton.visible = v;
	}

	static function invalidateTree(obj:h2d.Object):Void {
		var el = Std.downcast(obj, UIElement);
		if (el != null) {
			el.invalidate();
			el.invalidateLayout();
		}
		for (child in obj)
			invalidateTree(child);
	}

	/** A fixed-width gap (Godot `Control` spacer); `Spacer` grows by default, so grow is reset to 0. **/
	static function fixedSpacer(w:Float):Spacer {
		var s = new Spacer(w, 0);
		s.layoutParams = {grow: 0};
		return s;
	}

	/** A counter value label (data, not translated). **/
	static function valueLabel(id:String, text:String):Label {
		var l = new Label(text, 0, 0, UiStyle.label(UiStyle.TEXT_SIZE));
		l.id = id;
		l.localize = false;
		return l;
	}

	/** `PanelMoves` / `PanelTiles`: an info-coloured tab with a caption key and a value label. **/
	static function infoPanel(id:String, captionKey:String, value:Label):HBox {
		var p = new HBox(0, 0, 0, BAR_HEIGHT + HIDDEN_TOP_BORDER, 6, Alignment.Center);
		p.id = id;
		p.styleOverrides = UiStyle.hudPanel(UiStyle.INFO);
		p.padding = {top: HIDDEN_TOP_BORDER, right: 12, bottom: 4, left: 12};
		p.add(new Label(captionKey, 0, 0, UiStyle.label(UiStyle.TEXT_SIZE)));
		p.add(value);
		return p;
	}
}

/**
	The current mode or layout in a dropdown header. A name that is not localized, a player's own
	layout, can be long: it is cut with "..." at `MAX_WIDTH`, at the normal text size.
**/
private class NameLabel extends Label {
	/** Room for a name in design units; the longest at which the Russian bar keeps the track's name in a 16:9 window. **/
	static inline var MAX_WIDTH:Float = 250;

	var cutSource:Null<String> = null;
	var cutFont:Null<h2d.Font> = null;
	var cutText:String = "";

	/** Creates a label that fits its text to the available width. */
	public function new(text:String, styleOverrides:Array<StyleDef>) {
		super(text, 0, 0, styleOverrides);
	}

	/** The engine measures and draws this text. The cut is kept until the name or the font (the language) changes. **/
	override private function get_localizedText():String {
		if (localize)
			return super.get_localizedText();
		var style = theme != null ? getStyle(styleKind) : null;
		var font = FontUtil.resolveFont(null, style != null ? style.fontSize : null, style != null ? style.font : null, themeManager);
		if (text != cutSource || font != cutFont) {
			cutSource = text;
			cutFont = font;
			cutText = TextHelper.fitText(text, font, MAX_WIDTH);
		}
		return cutText;
	}
}

/** The HUD's root: calls `beforeLayout` each frame before it measures and places its children. **/
private class HudRoot extends VBox {
	/** Mutable because the UI build macro assigns function fields. */
	var beforeLayout:Void->Void;

	/** Creates the HUD container with a pre-layout callback. */
	public function new(beforeLayout:Void->Void) {
		super(0, 0, 0, 0, 0, Alignment.Stretch);
		this.beforeLayout = beforeLayout;
	}

	/** Runs the pre-layout callback before updating the HUD. */
	override public function update(dt:Float):Void {
		beforeLayout();
		super.update(dt);
	}
}

/** A dropdown's place in the bar: as wide as its first child, the tab. The submenu below may be wider and then hangs past it. **/
private class DropSlot extends VBox {
	/** Uses the dropdown tab width when measuring the slot. */
	override public function getPreferredSize(?availableWidth:Null<Float>, ?availableHeight:Null<Float>):Void {
		super.getPreferredSize(availableWidth, availableHeight);
		measuredWidth = uiElements[0].measuredWidth;
	}
}

/**
	One HUD dropdown panel: a panel-coloured
	tab whose header row reads "<caption> <value> ▾" and toggles a submenu of entries below it.
	The submenu is a box of its own, so opening it moves nothing in the bar.
	The header is a `ClickableBlock` (its labels are display-only); the boxes themselves are
	plain containers and do not block input.
**/
private class DropPanel {
	/** The tab and the submenu's box, added to the HUD bar. **/
	public var slot(default, null):DropSlot;

	/** Whether the submenu is shown. **/
	public var isOpen(default, null):Bool = false;

	final panel:VBox;
	final menuBox:VBox;
	final header:ClickableBlock;
	final valueLabel:Label;
	final caption:Label;
	final arrow:ArrowIcon;
	final submenuScroll:ScrollBox;
	final submenu:VBox;

	/**
		@param headerId id of the clickable header ("hudModes" / "hudLayouts").
		@param captionKey "Mode:" or "Layout:".
		@param valueId id of the label showing the current value.
		@param onToggle header click handler.
	**/
	public function new(headerId:String, captionKey:String, valueId:String, onToggle:Void->Void) {
		panel = new VBox(0, 0, 0, 0, 0, Alignment.Stretch);
		panel.id = headerId + "Panel";
		panel.styleOverrides = UiStyle.hudPanel(UiStyle.PANEL);
		panel.padding = {top: 4, right: 4, bottom: 4, left: 4};

		header = new ClickableBlock(0, 0, 192, 41, onToggle, UiStyle.panelHeader(true));
		header.id = headerId;
		header.padding = {top: 0, right: 6, bottom: 0, left: 6};
		header.onHover.add(function(over) {
			hovered = over;
			updatePanelStyle();
		});

		var row = new HBox(0, 0, 0, 0, 6, Alignment.Center);
		caption = new Label(captionKey, 0, 0, UiStyle.label(UiStyle.TEXT_SIZE));
		caption.id = headerId + "Caption";
		row.add(caption);
		valueLabel = new NameLabel("Default", UiStyle.label(UiStyle.TEXT_SIZE));
		valueLabel.id = valueId;
		row.add(valueLabel);
		row.add(new Spacer(), {grow: 1});
		arrow = new ArrowIcon();
		row.add(arrow);
		header.add(row, {fitContainer: true});
		panel.add(header);

		menuBox = new VBox(0, 0, 0, 0, 0, Alignment.Stretch);
		menuBox.id = headerId + "Menu";
		menuBox.styleOverrides = UiStyle.hudPanel(UiStyle.PANEL);
		menuBox.padding = {top: 4, right: 4, bottom: 4, left: 4};
		menuBox.visible = false;

		submenuScroll = new ScrollBox(0, 0, 192, 0, [
			new StyleDef(K.ScrollBox, {bgColor: UiStyle.CLEAR, borderWidth: 0, radius: 0})
		]);
		submenuScroll.id = headerId + "Scroll";
		submenuScroll.showHorizontal = false;
		submenuScroll.showVertical = false;
		submenuScroll.padding = {top: 0, right: 0, bottom: 0, left: 0};

		submenu = new VBox(0, 0, 0, 0, 0, Alignment.Stretch);
		submenu.id = headerId + "Submenu";
		submenu.padding = {top: 0, right: 0, bottom: SUBMENU_BOTTOM_PAD, left: 0};
		submenuScroll.add(submenu, {align: Alignment.Stretch});
		menuBox.add(submenuScroll);

		slot = new DropSlot(0, 0, 0, 0, -4, Alignment.Start);
		slot.id = headerId + "Slot";
		slot.add(panel);
		slot.add(menuBox);
	}

	/** Extra space under the last submenu entry. **/
	static inline var SUBMENU_BOTTOM_PAD:Float = 12;

	/** Height of a submenu entry (design pixels). **/
	static inline var SUBMENU_ITEM_HEIGHT:Float = 42;

	/** Maximum submenu viewport height before scrolling (design pixels). **/
	static inline var MAX_SUBMENU_HEIGHT:Float = 600;

	/** Whether the pointer is over the header. **/
	var hovered:Bool = false;

	/** Panel look: hover grey while hovered with the submenu closed, square corners while it is open. **/
	function updatePanelStyle():Void {
		var hot = hovered && !isOpen;
		if (hot != panelHot || isOpen != panelOpen) {
			panelHot = hot;
			panelOpen = isOpen;
			panel.styleOverrides = isOpen ? UiStyle.hudMenuTab() : UiStyle.hudPanel(hot ? UiStyle.HOVER : UiStyle.PANEL);
		}
	}

	var panelHot:Bool = false;
	var panelOpen:Bool = false;

	/**
		Adds a submenu entry (`layout_button.tscn`).
		@param id element id.
		@param text translation key, or a literal when `localize` is false.
		@param localize whether `text` is a translation key.
		@param onClick handler.
	**/
	public function addItem(id:String, text:String, localize:Bool, onClick:Void->Void):Button {
		var b = new Button(text, 0, 0, 0, SUBMENU_ITEM_HEIGHT, onClick, UiStyle.submenuItem());
		b.id = id;
		b.localize = localize;
		b.contentAlignment = Alignment.Start;
		b.padding = {top: 0, right: 10, bottom: 0, left: 10};
		submenu.add(b);
		invalidateSize();
		return b;
	}

	/** Removes every submenu entry. **/
	public function clearItems():Void {
		submenu.clear();
		invalidateSize();
	}

	/**
		Asks for a new `syncSize`: the submenu's scroll box keeps changes inside it from the bar,
		which would not be fitted again.
	**/
	public function invalidateSize():Void {
		panel.invalidateLayout();
	}

	/** Measures the header and the submenu and gives the submenu its size. Call it before the panel is measured. **/
	public function syncSize():Void {
		header.measure(null, null);
		submenu.measure(null, null);
		var w = Math.max(192, Math.max(header.measuredWidth, submenu.measuredWidth));
		var h = submenu.measuredHeight;
		var needsScroll = h > MAX_SUBMENU_HEIGHT;
		submenuScroll.showVertical = needsScroll;
		submenuScroll.expectedWidth = needsScroll ? w + submenuScroll.scrollbarWidth : w;
		submenuScroll.expectedHeight = needsScroll ? MAX_SUBMENU_HEIGHT : h;
		submenuScroll.invalidateLayout();
		panel.invalidateLayout();
	}

	/** Sets the key or literal shown in the header. **/
	public function setValue(text:String, localize:Bool = true):Void {
		if (valueLabel.text == text && valueLabel.localize == localize)
			return;
		valueLabel.localize = localize;
		valueLabel.text = text;
		valueLabel.invalidateLayout();
	}

	/** Shows or hides the caption ("Layout:" ...) in front of the value (HUD compact mode). **/
	public function setCaptionVisible(v:Bool):Void {
		if (caption.visible != v)
			caption.visible = v;
	}

	/**
		Drops the hover highlight until the next pointer enter on the header. Godot's hover is
		event driven: `_on_panel_hover(.., false)` after a toggle sticks until `mouse_entered`.
	**/
	public function clearHover():Void {
		hovered = false;
		updatePanelStyle();
	}

	/** Opens or closes the submenu, flipping the arrow; the hover highlight is off while open. **/
	public function setOpen(v:Bool):Void {
		if (isOpen == v)
			return;
		isOpen = v;
		if (v)
			submenuScroll.scrollTo(0, 0);
		menuBox.visible = v;
		arrow.flipped = v;
		updatePanelStyle();
	}
}
