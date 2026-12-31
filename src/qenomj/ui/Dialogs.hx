package qenomj.ui;

import qenesis.drawing.QenesisLogo;
import qenesis.uielements.containers.Container;
import qenesis.uielements.containers.GridBox;
import qenesis.uielements.containers.HBox;
import qenesis.uielements.containers.ScrollBox;
import qenesis.uielements.containers.VBox;
import qenesis.uielements.core.ClipboardReader;
import qenesis.uielements.core.FontUtil;
import qenesis.uielements.core.TextHelper;
import qenesis.uielements.core.UIContext;
import qenesis.uielements.core.UIElement;
import qenesis.uielements.types.Alignment;
import qenesis.uielements.widgets.Button;
import qenesis.uielements.widgets.Label;
import qenesis.uielements.widgets.Pane;
import qenesis.uielements.widgets.QenesisLogoView;
import qenesis.uielements.widgets.Selector;
import qenesis.uielements.widgets.Slider;
import qenesis.uielements.widgets.Spacer;
import qenomj.Clipboard;
import qenomj.LinkShare;
import qenomj.LinkShare.LinkShareResult;
import qenomj.StatsFormat;
import qenomj.StatsHistory.MatchRecord;
import qenomj.core.LayoutCatalog.CatalogLayout;
import qenomj.editor.ChallengeCode;
import qenomj.editor.LayoutQr;
import qenomj.ui.MatchInfo.HistoryMode;

/**
	The game's modal screens: loading, victory, fail, settings, save on exit and the
	new-version notice (`showUpdate`).

	Each screen is a `DialogModal` (a `FullscreenModal`), which blocks clicks to the 3D world
	while it is shown. The HUD is not touched here: as in Godot (`menu.visible = false` in
	playscreen.gd `victory_window` / `fail_window` / `_on_SettingsButton_pressed`) the
	application hides the HUD bar while a dialog is open and shows it again from the dialog
	callbacks.

	Ports `manager.tscn` GUI/CenterContainer (loading), `ui/victory.tscn`, `ui/fail.tscn`,
	`ui/settings.tscn` + `scripts/settings.gd`.

	Element ids: `dlgLoading`, `dlgVictory`, `dlgFail`, `dlgSettings` (panels),
	`dlgPlayAgain`, `dlgUndo`, `dlgRetry`, `dlgNewSeed`; settings: `setDifficulty_0` …
	`setDifficulty_3` (Relaxing, Easy, Classic, Hard), `setTheme`, `setScene`, `setLang` (opens `setLang_en`, `setLang_ru`, …),
	`setCamera_off`, `setCamera_weak`, `setCamera_slight`, `setCamera_strong`,
	`setGraphics`, `setMode`, `setSounds`, `setMusic`,
	`setApply`, `setAbout` (opens the About popup); About: `dlgAbout` (panel), `aboutScroll`,
	`aboutText`, `aboutLicenses`, `aboutClose`; update notice: `dlgUpdate` (panel), `dlgUpdateText`,
	`dlgUpdateNotes`, `dlgUpdateUrl`, `dlgUpdateDownload`, `dlgUpdateLater`.

	Close hooks (all optional; the application decides what to do in them):

	- `showSettings(..., ?onClosed)`: "Apply settings" calls `onApply` on the click (Godot
	  settings.gd `apply` runs on `pressed`), then the window swings out
	  (`close_settings.anim`, 0.5 s). `onClosed` runs when the swing has finished and the
	  modal is gone, so `isOpen` is already false inside it. (Godot hid the window at 0.5 s
	  but freed its invisible full-screen root only at 1.0 s.)
	- `showVictory(info, onStats, onClose, onPlayAgain, ?onClosed)`, `showFail(info, onStats, onClose, onUndo, onRetry, onNewSeed, ?onClosed)`:
	  Godot's `close.anim` hides the dialog at 0 s and frees it at 0.5 s, and the button's
	  game action (`Manager.restart` / `retry` / `_on_UndoButton_pressed`) is connected to the
	  same `pressed` signal. So here a button click hides the dialog at once and calls its
	  callback right away (on the click); the invisible modal keeps blocking clicks for
	  `DIALOG_FREE_DELAY` (0.5 s), then is removed and `onClosed` runs.
	- `hideLoading(?onHidden, ?delay)`: the loading screen stays up at least
	  `LOADING_MIN_TIME` seconds after `showLoading`, and at least `delay` seconds after this
	  call (Godot hid it after field.gd `start_delay`, the largest tile drop delay; pass
	  `BoardView.startDelay` for that timing). `onHidden` runs right after it is hidden
	  (synchronously when no wait is needed). `showLoading` while a hide is pending cancels
	  the hide and drops its `onHidden`.
	- `closeAll()` removes every dialog at once and calls none of these hooks (nor the
	  button callbacks); it is a cancellation.
**/
class Dialogs {
	/** Difficulty names (translation keys) in settings order, `Manager.Difficulties`. **/
	public static var DIFFICULTY_KEYS(default, never):Array<String> = ["Relaxing", "Easy", "Classic", "Hard"];

	/**
		Minimum time (seconds) the loading screen stays up after `showLoading`, enforced by
		`hideLoading`. Godot showed it while the deal was generated plus field.gd `start_delay`
		(the largest tile drop delay, `(l + r + c) / 60` s: about 0.5 to 0.8 s for the shipped
		layouts), so it was always readable; the port deals within two frames, which left it
		invisible. 0.5 s is the low end of Godot's range.
	**/
	public static inline var LOADING_MIN_TIME:Float = 0.5;

	/** Victory/fail: time from a button click until the hidden modal is removed (close.anim `queue_free` at 0.5 s). **/
	public static inline var DIALOG_FREE_DELAY:Float = 0.5;

	/** Loading screen: gap between the two logos, and from their row to the bottom of the screen. **/
	static inline var LOGO_GAP:Float = 64;

	static inline var LOGO_MARGIN:Float = 80;

	/** Space below the baseline of "Open Game Studio" in `logo_inv.png`. **/
	static inline var STUDIO_BELOW_BASELINE:Float = 16;

	/** Letter height of the Qenesis logo: a little over the 35 px capitals of "Open Game Studio". **/
	static inline var ENGINE_LETTER_HEIGHT:Float = 42;

	/** The finished Qenesis word in `QenesisLogo` design units: half its width and half its letter height. **/
	static inline var ENGINE_WORD_HALF_WIDTH:Float = 265.5;

	static inline var ENGINE_WORD_HALF_HEIGHT:Float = 55.5;

	final ctx:UIContext;

	var loading:Null<DialogModal> = null;

	/** `haxe.Timer.stamp()` time of the last `showLoading`. **/
	var loadingShownAt:Float = 0;

	/** `onHidden` callbacks of the pending `hideLoading` calls. **/
	var loadingHidden:Array<Void->Void> = [];
	var victory:Null<DialogModal> = null;
	var fail:Null<DialogModal> = null;
	var settings:Null<DialogModal> = null;
	var saveOnExit:Null<DialogModal> = null;
	var update:Null<DialogModal> = null;

	/** The match statistics popup, shown over the victory / fail dialog. **/
	var matchStats:Null<DialogModal> = null;

	/** The About popup, shown over the settings window. **/
	var about:Null<DialogModal> = null;
	var choices:Null<DialogModal> = null;

	/** The statistics window (history of finished matches). **/
	var history:Null<DialogModal> = null;

	/** The "Start from code" dialog (`showGameCode`). **/
	var codeEntry:Null<DialogModal> = null;

	/** The Layout creator's save dialog or notice (`showSaveLayout`, `showMessage`). **/
	var creator:Null<DialogModal> = null;
	var layoutLibrary:Null<DialogModal> = null;

	/** True while any of the dialogs (loading included) is shown. **/
	public var isOpen(get, never):Bool;
	/** Whether the exit confirmation dialog is open. */
	public var isExitOpen(get, never):Bool;

	/** @param ctx the UI context the modals are shown in. **/
	public function new(ctx:UIContext) {
		this.ctx = ctx;
	}

	function get_isOpen():Bool {
		return loading != null || victory != null || fail != null || settings != null || update != null || creator != null || matchStats != null
			|| history != null || choices != null || about != null || codeEntry != null || layoutLibrary != null || isExitOpen;
	}

	function get_isExitOpen():Bool {
		return saveOnExit != null;
	}


	/**
		Shows the loading screen (manager.tscn GUI/CenterContainer/Loadscreen): black backdrop,
		"Oh Mah Jong" title with its brown 11 px outline, and at the bottom the OpenGameStudio and
		Qenesis logos on one baseline (Godot had only the first, under the title). Godot also shows the
		small "Loading" panel, but it is an earlier sibling of the full-screen black Loadscreen
		and is therefore never visible; here it is built hidden (ids `dlgLoadingPanel`,
		`dlgLoadingText`). The deal should be generated a frame later so that this screen gets
		drawn first. Godot shows and hides it instantly (manager.gd `show_loading` /
		`hide_loading` only toggle `visible`), so there is no fade here either; it stays up
		at least `LOADING_MIN_TIME` (see `hideLoading`).
		If the screen is already shown, a pending `hideLoading` is cancelled (its `onHidden`
		dropped) and the minimum time starts again.
	**/
	public function showLoading():Void {
		loadingShownAt = haxe.Timer.stamp();
		loadingHidden = [];
		if (loading != null) {
			loading.cancelTimedClose();
			return;
		}
		var m = new DialogModal(0xFF000000);
		var col = new VBox(0, 0, 0, 0, 16, Alignment.Center);
		col.id = "dlgLoading";

		var title = new Label("Oh Mah Jong", 0, 0, UiStyle.label(UiStyle.TITLE_TEXT_SIZE));
		title.localize = false;
		UiStyle.outline(title, 11, UiStyle.LOGO_OUTLINE);
		title.expectedWidth = 1400;
		col.add(title);
		var logos = new HBox(0, 0, 0, 0, LOGO_GAP, Alignment.End);
		logos.id = "dlgLoadingLogos";
		logos.add(new Pane("qenomj/ui/logo_inv.png"));
		logos.add(engineLogo());
		col.add(fixedSpacer(0, 40));

		var panel = new HBox(0, 0, 150, 36, 0, Alignment.Center);
		panel.id = "dlgLoadingPanel";
		panel.visible = false;
		panel.styleOverrides = UiStyle.box(UiStyle.PANEL, 4, [0, 0, 16, 16]);
		panel.padding = {top: 2, right: 12, bottom: 4, left: 12};
		panel.add(new Spacer(), {grow: 1});
		var text = new Label("Loading", 0, 0, UiStyle.label(UiStyle.TEXT_SIZE));
		text.id = "dlgLoadingText";
		panel.add(text);
		panel.add(new Spacer(), {grow: 1});
		col.add(panel);

		m.add(col);
		m.addFooter(logos, LOGO_MARGIN);
		m.onClosed = function() {
			if (loading == m)
				loading = null;
			var callbacks = loadingHidden;
			loadingHidden = [];
			if (m.finishedNormally)
				for (cb in callbacks)
					cb();
		};
		loading = m;
		m.show(ctx);
	}

	/**
		The Qenesis logo as the finished word, to stand at the end (bottom) of a row with
		`logo_inv.png`. The widget keeps room for every stage of its animation; negative padding
		takes that room out, so the element's box is as wide as the word, starts at the top of the
		letters and ends as far below their baseline as the studio's logo does. The leg of the
		`q` reaches a few pixels below the box.
	**/
	static function engineLogo():QenesisLogoView {
		var scale = ENGINE_LETTER_HEIGHT / (ENGINE_WORD_HALF_HEIGHT * 2);
		var logo = new QenesisLogoView(ENGINE_WORD_HALF_WIDTH * 2 * scale, ENGINE_LETTER_HEIGHT + STUDIO_BELOW_BASELINE);
		logo.id = "dlgLoadingEngineLogo";
		logo.stage = QenesisLogo.STAGE_WORD;
		logo.color = UiStyle.TEXT;
		var side = (ENGINE_WORD_HALF_WIDTH - QenesisLogo.DESIGN_WIDTH * 0.5) * scale;
		var above = (ENGINE_WORD_HALF_HEIGHT - QenesisLogo.DESIGN_HEIGHT * 0.5) * scale;
		logo.padding = {top: above, right: side, bottom: above + STUDIO_BELOW_BASELINE, left: side};
		return logo;
	}

	/**
		Hides the loading screen (manager.gd `hide_loading`), instantly, once it has been up
		for `LOADING_MIN_TIME` seconds since `showLoading` and `delay` seconds have passed
		since this call; until then it stays (and keeps blocking input). A later call replaces
		the pending time.
		@param onHidden called right after the screen is hidden; synchronously when it can be
		hidden at once or no loading screen is shown. Not called when `closeAll` or
		`showLoading` cancels the pending hide.
		@param delay extra wait in seconds from now, e.g. `BoardView.startDelay` to hide after
		the last tile has started to drop, as field.gd did (default 0).
	**/
	public function hideLoading(?onHidden:Void->Void, ?delay:Float):Void {
		if (loading == null || loading.closed) {
			if (onHidden != null)
				onHidden();
			return;
		}
		if (onHidden != null)
			loadingHidden.push(onHidden);
		var minLeft = LOADING_MIN_TIME - (haxe.Timer.stamp() - loadingShownAt);
		var wait = Math.max(minLeft, delay != null ? delay : 0.0);
		if (wait <= 0)
			loading.finish();
		else
			loading.closeAfter(wait);
	}

	/** True while the loading screen is shown (including a pending timed hide). **/
	public var isLoadingShown(get, never):Bool;

	function get_isLoadingShown():Bool {
		return loading != null;
	}


	/**
		Shows the victory dialog (ui/victory.tscn, enlarged; docs/ui/match-statistics.md):
		green `RESULT_WIDTH` × `RESULT_HEIGHT` panel, "VICTORY", the match summary and the
		Statistics / Close / Play again row. It swings in from the top-left corner (`open.anim`).
		Close and Play again play Godot's `close.anim`: the dialog is hidden on the click, the
		button's callback is called on the click too, and the invisible modal is removed
		`DIALOG_FREE_DELAY` seconds later, then `onClosed` runs (not after `closeAll`).
		Statistics does not close the dialog: `onStats` opens the match statistics over it.
		@param info the finished match (summary line).
		@param onStats Statistics button.
		@param onClose Close button: back to the finished board (the caller shows the HUD from `onClosed`).
		@param onPlayAgain `Manager.restart`.
		@param onClosed optional, after the modal is removed.
		@param onBack optional: a second button, "Back to editor" (a Layout creator test game).
	**/
	public function showVictory(info:MatchInfo, onStats:Void->Void, onClose:Void->Void, onPlayAgain:Void->Void, ?onClosed:Void->Void, ?onBack:Void->Void):Void {
		closeModal(victory);
		var m = new DialogModal(0x00000000);
		var panel = dialogPanel("dlgVictory", UiStyle.VICTORY_GREEN, [0, 32, 0, 32]);
		panel.add(new Spacer(), {grow: 1});
		panel.add(titleLabel("VICTORY"), {align: Alignment.Stretch});
		panel.add(summaryLabel(info), {align: Alignment.Stretch});
		panel.add(new Spacer(), {grow: 1});
		var row = new HBox(0, 0, 0, 0, RESULT_ROW_GAP, Alignment.Stretch);
		row.add(statsButton(m, onStats), {grow: 1});
		row.add(closeButton(m, onClose), {grow: 1});
		var again = dialogButton("dlgPlayAgain", "Play again", 0);
		again.onClick.add(function(_) finish(m, onPlayAgain));
		row.add(again, {grow: 1});
		panel.add(row, {align: Alignment.Stretch});
		addBackButton(panel, m, onBack);
		m.add(panel);
		m.onClosed = function() {
			if (victory == m)
				victory = null;
			if (m.finishedNormally && onClosed != null)
				onClosed();
		};
		victory = m;
		m.show(ctx);
		m.playOpen(false);
	}


	/**
		Shows the fail dialog (ui/fail.tscn, enlarged; docs/ui/match-statistics.md): dark red
		`RESULT_WIDTH` × `RESULT_HEIGHT` panel, "FAILURE", the "It can be solved. We checked."
		message, the match summary, the Undo / Retry / Try another seed row in equal thirds and
		the Statistics / Close row in equal halves (Statistics, as on the victory dialog, keeps
		the dialog open). Unlike Godot's icon-only 47 px Undo, Undo carries a label and keeps its
		third of the row.
		Swings in from the top-left corner. Every button plays Godot's `close.anim` as in
		`showVictory`: hidden and called back on the click, removed `DIALOG_FREE_DELAY` seconds
		later, then `onClosed`.
		@param info the finished match (summary line).
		@param onStats Statistics button.
		@param onClose Close button: back to the finished board (the caller shows the HUD from `onClosed`).
		@param onUndo undo the last pair (`_on_UndoButton_pressed`); null disables the Undo
		button (nothing to undo).
		@param onRetry same deal again (`Manager.retry`).
		@param onNewSeed new random deal (`Manager.restart`).
		@param onClosed optional, after the modal is removed (not after `closeAll`).
		@param onBack optional: a "Back to editor" button under the row (a Layout creator test game).
	**/
	public function showFail(info:MatchInfo, onStats:Void->Void, onClose:Void->Void, onUndo:Void->Void, onRetry:Void->Void, onNewSeed:Void->Void, ?onClosed:Void->Void,
			?onBack:Void->Void):Void {
		closeModal(fail);
		var m = new DialogModal(0x00000000);
		var panel = dialogPanel("dlgFail", UiStyle.FAIL_RED, [32, 0, 32, 0]);
		panel.add(new Spacer(), {grow: 1});
		panel.add(titleLabel("FAILURE"), {align: Alignment.Stretch});
		var msg = new Label("It can be solved. We checked.", 0, 0, UiStyle.label(UiStyle.TEXT_SIZE));
		msg.id = "dlgFailText";
		panel.add(msg);
		panel.add(summaryLabel(info), {align: Alignment.Stretch});
		panel.add(new Spacer(), {grow: 1});

		var cell = (RESULT_WIDTH - RESULT_PAD_X * 2 - RESULT_ROW_GAP * 2) / 3;
		var row = new HBox(0, 0, 0, 0, RESULT_ROW_GAP, Alignment.Stretch);
		var undo = dialogButton("dlgUndo", "Undo", cell);
		undo.icon = "qenomj/ui/undo.png";
		undo.iconSpacing = UNDO_ICON_SPACING;
		undo.enabled = onUndo != null;
		undo.onClick.add(function(_) if (onUndo != null) finish(m, onUndo));
		row.add(undo);
		var retry = dialogButton("dlgRetry", "Retry", cell);
		retry.onClick.add(function(_) finish(m, onRetry));
		row.add(retry);
		var another = dialogButton("dlgNewSeed", "Try another seed", cell);
		another.onClick.add(function(_) finish(m, onNewSeed));
		row.add(another);
		panel.add(row, {align: Alignment.Stretch});
		var second = new HBox(0, 0, 0, 0, RESULT_ROW_GAP, Alignment.Stretch);
		second.add(statsButton(m, onStats), {grow: 1});
		second.add(closeButton(m, onClose), {grow: 1});
		panel.add(second, {align: Alignment.Stretch});
		addBackButton(panel, m, onBack);

		m.add(panel);
		m.onClosed = function() {
			if (fail == m)
				fail = null;
			if (m.finishedNormally && onClosed != null)
				onClosed();
		};
		fail = m;
		m.show(ctx);
		m.playOpen(false);
	}


	/**
		Shows the settings window (ui/settings.tscn, scripts/settings.gd): difficulty,
		tile theme, scene, language, graphics, mode, camera, audio, the About button and
		"Apply settings". Every option click applies live through `onChange` with an updated
		copy of the data (settings.gd `update_settings`); "Apply settings" calls `onApply`
		(settings.gd `apply`: save, show the HUD) and swings the window out.
		A language change re-styles and re-translates this window too once the application
		calls `Lang.set` from `onChange`.
		@param data current settings (not modified; copies are passed to the callbacks).
		@param showDesktopRows false hides the camera row and the Mode selector, as Godot
		did for its Android build.
		@param onChange called after every option change.
		@param onApply called by "Apply settings", on the click (before the swing).
		@param onClosed optional, called once the swing-out has finished and the modal is gone
		(`isOpen` is false by then). Not called after `closeAll`.
	**/
	public function showSettings(data:SettingsData, showDesktopRows:Bool, onChange:SettingsData->Void, onApply:SettingsData->Void,
			?onClosed:Void->Void):Void {
		closeModal(choices);
		closeModal(settings);
		var d = copy(data);
		var m = new DialogModal(0x00000000);

		var panel = new VBox(0, 0, 800, 0, 0, Alignment.Stretch);
		panel.id = "dlgSettings";
		panel.styleOverrides = UiStyle.box(UiStyle.SETTINGS_BG, 8, [0, 32, 0, 32]);
		panel.padding = {top: 20, right: 20, bottom: 20, left: 20};

		inline function changed():Void {
			if (!m.closing && !m.closed)
				onChange(copy(d));
		}

		panel.add(headerBar("SETTINGS", [0, 32, 0, 0]));
		panel.add(fixedSpacer(0, 10));

		var diffButtons:Array<ToggleButton> = [];
		var diffRow = optionRow("Difficulty:");
		var diffBox = new HBox(0, 0, 0, 0, 4, Alignment.Center);
		diffBox.spread = true;
		diffRow.add(diffBox, {grow: 1});
		for (i in 0...DIFFICULTY_KEYS.length) {
			var index = i;
			var b = new ToggleButton("setDifficulty_" + i, DIFFICULTY_KEYS[i], null, UiStyle.settingsToggle());
			b.onClick.add(function(_) {
				if (m.closing)
					return;
				d.difficulty = index;
				for (j in 0...diffButtons.length)
					diffButtons[j].checked = j == index;
				changed();
			});
			diffButtons.push(b);
			diffBox.add(b);
		}
		for (j in 0...diffButtons.length)
			diffButtons[j].checked = j == d.difficulty;
		panel.add(diffRow);
		panel.add(new Label("(difficulty for a new game)", 0, 0, UiStyle.label(UiStyle.TEXT_SIZE)), {align: Alignment.Center});
		panel.add(fixedSpacer(0, 10));

		function cycle(id:String, caption:String, labels:Array<String>, keys:Array<String>, initial:Int, update:Int->Void) {
			var row = optionRow(caption, 180);
			var selector = new Selector(labels, 0, 0, 0, ToggleButton.HEIGHT, UiStyle.settingsSelector());
			selector.id = id;
			selector.selectedIndex = initial;
			selector.onChange.add(function(_) {
				if (m.closing || m.closed)
					return;
				update(selector.selectedIndex);
				changed();
			});
			var cycleClick = selector.interactive.onClick;
			selector.interactive.onClick = function(e) {
				if (m.closing || m.closed || !selector.enabled)
					return;
				if (e.relX >= selector.elementWidth / 3 && e.relX < selector.elementWidth * 2 / 3)
					showChoices(id, caption, labels, keys, selector.selectedIndex, i -> selector.selectedIndex = i);
				else
					cycleClick(e);
			};
			row.add(selector, {grow: 1});
			panel.add(row);
			panel.add(fixedSpacer(0, 10));
		}
		cycle("setTheme", "Tile theme:", [for (t in TileTheme.OPTIONS) t.label], [for (t in TileTheme.OPTIONS) t.folder], d.theme, i -> d.theme = i);
		cycle("setScene", "Scene:", [for (s in ScenePreset.OPTIONS) s.label], [for (s in ScenePreset.OPTIONS) s.id], d.scene, i -> d.scene = i);

		var langRow = optionRow("Language:", 180);
		var codes = ["auto"].concat(Lang.SUPPORTED);
		var names = ["Auto"].concat([for (code in Lang.SUPPORTED) Lang.LANGUAGE_NAMES[code]]);
		var language = new TextButton("", 0, ToggleButton.HEIGHT, null, UiStyle.settingsToggle());
		language.id = "setLang";
		language.localize = false;
		function refreshLanguage() {
			language.text = d.lang == 0 ? Lang.tr("Auto") + " (" + Lang.LANGUAGE_NAMES[Lang.detect()] + ")" : names[d.lang];
		}
		refreshLanguage();
		language.onClick.add(function(_) {
			if (!m.closing && !m.closed)
				showChoices("setLang", "Language:", names, codes, d.lang, function(i) {
					d.lang = i;
					changed();
					refreshLanguage();
				}, true);
		});
		langRow.add(language, {grow: 1});
		panel.add(langRow);
		panel.add(fixedSpacer(0, 10));
		cycle("setGraphics", "Graphics:", ["Low", "High"], ["low", "high"], d.lowGraphics ? 0 : 1, i -> d.lowGraphics = i == 0);
		panel.add(new Label("(graphics changes after restart)", 0, 0, UiStyle.label(UiStyle.TEXT_SIZE)), {align: Alignment.Center});
		if (showDesktopRows) {
			panel.add(fixedSpacer(0, 10));
			cycle("setMode", "Mode:", ["Windowed", "Fullscreen"], ["windowed", "fullscreen"], d.fullScreen ? 1 : 0, i -> d.fullScreen = i == 1);
		}

		if (showDesktopRows) {
			panel.add(fixedSpacer(0, 10));
			panel.add(new Label("Auto camera:", 0, 0, UiStyle.label(UiStyle.TEXT_SIZE)));
			var autoRow = new HBox(0, 0, 0, 0, 4, Alignment.Center);
			var cameraButtons = new Map<CameraMode, ToggleButton>();
			var options = [
				{mode: CameraMode.Off, id: "off", label: "Off"},
				{mode: CameraMode.Weak, id: "weak", label: "Weak"},
				{mode: CameraMode.Slight, id: "slight", label: "Slight"},
				{mode: CameraMode.Strong, id: "strong", label: "Strong"}
			];
			for (option in options) {
				var button = new ToggleButton("setCamera_" + option.id, option.label, null, UiStyle.settingsToggle());
				button.checked = d.camera == option.mode;
				button.onClick.add(function(_) {
					if (m.closing || m.closed || d.camera == option.mode)
						return;
					cameraButtons[d.camera].checked = false;
					d.camera = option.mode;
					button.checked = true;
					changed();
				});
				cameraButtons[option.mode] = button;
				autoRow.add(button);
			}
			panel.add(autoRow);
		}

		function volume(id:String, caption:String, initial:Int, update:Int->Void) {
			panel.add(fixedSpacer(0, 10));
			var row = optionRow(caption, 180);
			var slider = new Slider(0, 0, 0, 40, 0, 100, initial);
			slider.id = id;
			slider.step = 1;
			slider.onChange.add(value -> {
				update(Math.round(value));
				changed();
			});
			row.add(slider, {grow: 1});
			panel.add(row);
		}
		volume("setSounds", "Sounds:", d.sounds, v -> d.sounds = v);
		volume("setMusic", "Music:", d.music, v -> d.music = v);

		panel.add(fixedSpacer(0, 20));
		var aboutButton = new TextButton("About", 0, 40, null, UiStyle.settingsAction());
		aboutButton.id = "setAbout";
		aboutButton.onClick.add(function(_) {
			if (!m.closing && !m.closed)
				showAbout();
		});
		panel.add(aboutButton, {align: Alignment.Stretch});
		panel.add(fixedSpacer(0, 4));

		var apply = new TextButton("Apply settings", 0, 40, null, UiStyle.saveButton());
		apply.id = "setApply";
		apply.onClick.add(function(_) {
			if (m.closing || m.closed)
				return;
			onApply(copy(d));
			m.playCloseThenClose();
		});
		panel.add(apply, {align: Alignment.Stretch});

		m.add(panel);
		m.onClosed = function() {
			if (settings == m)
				settings = null;
			if (m.finishedNormally && onClosed != null)
				onClosed();
		};
		settings = m;
		m.show(ctx);
		m.playOpen(true);
	}

	/** A bounded list over Settings. Only language names use their own font and bypass translation. **/
	function showChoices(id:String, caption:String, labels:Array<String>, keys:Array<String>, selected:Int, select:Int->Void, nativeNames:Bool = false):Void {
		closeModal(choices);
		var m = new DialogModal(0x99000000);
		var panel = statsPanel("dlgChoices", 640, 164 + Math.min(8, labels.length) * (ToggleButton.HEIGHT + 6));
		panel.add(headerBar(caption, [0, 32, 0, 0]));
		var scroll = new ScrollBox(0, 0, 640 - 2 * STATS_PAD, 0);
		scroll.showHorizontal = false;
		var list = new VBox(0, 0, 0, 0, 6, Alignment.Stretch);
		for (i in 0...labels.length) {
			var nativeName = nativeNames && i > 0;
			var button = new ToggleButton(id + "_" + keys[i], labels[i], function() {
				if (!m.closed) {
					m.close();
					select(i);
				}
			}, UiStyle.settingsToggle(nativeName ? UiStyle.fontFor(keys[i]) : null));
			button.contentAlignment = Start;
			button.localize = !nativeName;
			button.checked = selected == i;
			list.add(button);
		}
		scroll.add(list, {align: Alignment.Stretch});
		panel.add(scroll, {grow: 1});
		var close = dialogButton("choicesClose", "Close", 0);
		close.onClick.add(_ -> m.close());
		panel.add(close);
		m.add(panel);
		m.onClosed = function() {
			if (choices == m)
				choices = null;
		};
		choices = m;
		m.show(ctx);
	}

	/**
		Shows the About popup over the settings window: the credits (`about_text`) and, below
		them in the same scrolled text, the full credits and license texts of the third-party
		content and libraries (`LICENSES_PATH`, English only). Close removes only this popup.
	**/
	public function showAbout():Void {
		closeModal(about);
		var m = new DialogModal(0x99000000);
		var panel = statsPanel("dlgAbout", ABOUT_WIDTH, ABOUT_HEIGHT);
		panel.add(headerBar("ABOUT OH MAH JONG", [0, 32, 0, 0]));

		var scroll = new ScrollBox(0, 0, ABOUT_WIDTH - 2 * STATS_PAD, 200, UiStyle.textBlock());
		scroll.id = "aboutScroll";
		scroll.showHorizontal = false;
		var content = new VBox(0, 0, 0, 0, 0, Alignment.Stretch);
		var text = aboutLabel("aboutText", "about_text", UiStyle.TEXT_SIZE);
		content.add(text);
		content.add(fixedSpacer(0, 20));
		content.add(headerBar("LICENSES", [0, 0, 0, 0]));
		var licenses = aboutLabel("aboutLicenses", licensesText(), UiStyle.TEXT_SIZE - 6);
		licenses.localize = false;
		content.add(licenses);
		scroll.add(content, {align: Alignment.Stretch});
		panel.add(scroll, {grow: 1});
		panel.add(fixedSpacer(0, 10));

		var close = dialogButton("aboutClose", "Close", 0);
		close.onClick.add(function(_) {
			if (!m.closed)
				m.close();
		});
		panel.add(close, {align: Alignment.Stretch});

		m.add(panel);
		m.onClosed = function() {
			if (about == m)
				about = null;
		};
		about = m;
		m.show(ctx);
	}

	/** True while the About popup is shown. **/
	public var isAboutOpen(get, never):Bool;

	function get_isAboutOpen():Bool {
		return about != null;
	}

	/** Resource with the third-party credits and license texts, one line per paragraph. **/
	static inline var LICENSES_PATH:String = "qenomj/licenses.txt";

	/** Size of the About popup. **/
	static inline var ABOUT_WIDTH:Float = 1100;

	static inline var ABOUT_HEIGHT:Float = 920;

	/** The text of `LICENSES_PATH`, empty (with a trace) when it cannot be read. **/
	static function licensesText():String {
		try {
			return StringTools.replace(hxd.Res.load(LICENSES_PATH).toText(), "\r", "");
		} catch (e:Dynamic) {
			trace('Dialogs: cannot load $LICENSES_PATH: $e');
			return "";
		}
	}

	/** A wrapping text of the About popup. **/
	static function aboutLabel(id:String, text:String, size:Int):Label {
		var l = new Label(text, 0, 0, UiStyle.label(size));
		l.id = id;
		l.wordWrap = true;
		l.maxWidth = ABOUT_WIDTH - 2 * STATS_PAD - 30;
		l.padding = {top: 6, right: 10, bottom: 6, left: 10};
		return l;
	}

	/** Offers to save the current deal before exiting. A failed write leaves the dialog open. */
	public function showSaveOnExit(onSave:Void->Bool, onExit:Void->Void, onCancel:Void->Void):Void {
		var m = new DialogModal(0x99000000);
		var panel = new VBox(0, 0, 1100, 0, 24, Alignment.Center);
		panel.id = "dlgSaveOnExit";
		panel.styleOverrides = UiStyle.box(UiStyle.SETTINGS_BG, 8, [20, 20, 20, 20]);
		panel.padding = {top: 28, right: 28, bottom: 28, left: 28};
		var message = new Label("Save your progress before exiting?", 0, 0, UiStyle.label(UiStyle.TEXT_SIZE));
		panel.add(message);

		var row = new HBox(0, 0, 0, 0, 12, Alignment.Stretch);
		var save = dialogButton("dlgSaveAndExit", "Save and exit", 0);
		var discard = dialogButton("dlgExitWithoutSaving", "Exit without saving", 0);
		var cancel = dialogButton("dlgCancelExit", "Cancel", 0);
		save.onClick.add(function(_) {
			if (onSave()) {
				m.close();
				onExit();
			} else {
				message.text = "Could not save your progress.";
			}
		});
		discard.onClick.add(function(_) {
			m.close();
			onExit();
		});
		cancel.onClick.add(function(_) {
			m.close();
			onCancel();
		});
		row.add(save, {grow: 4});
		row.add(discard, {grow: 5});
		row.add(cancel, {grow: 3});
		panel.add(row, {align: Alignment.Stretch});
		m.add(panel);
		m.onClosed = () -> saveOnExit = null;
		saveOnExit = m;
		m.show(ctx);
	}


	/**
		Tells the player that a newer version exists (an addition, not in Godot): the
		"NEW VERSION AVAILABLE" header bar of the settings window, "Version X is available.
		You have version Y.", the server's short notes if any, the download URL as plain
		text (so the player sees where the button leads), and "Download" / "Later". Same
		panel look as the save-on-exit dialog (dimmed backdrop, settings brown, no swing).
		Both buttons close the dialog at once; "Download" calls `onDownload` first.
		@param version the newer version.
		@param current the running version.
		@param url the download page, shown shortened if long (not opened here).
		@param notes optional release notes (shown untranslated).
		@param onDownload "Download": open the URL.
		@param onClosed after either button, once the modal is gone (`isOpen` false unless
		another dialog is open). Not called after `closeAll`.
	**/
	public function showUpdate(version:String, current:String, url:String, notes:Null<String>, onDownload:Void->Void, onClosed:Void->Void):Void {
		closeModal(update);
		var m = new DialogModal(0x99000000);
		var panel = new VBox(0, 0, 850, 0, 18, Alignment.Stretch);
		panel.id = "dlgUpdate";
		panel.styleOverrides = UiStyle.box(UiStyle.SETTINGS_BG, 8, [20, 20, 20, 20]);
		panel.padding = {top: 20, right: 28, bottom: 28, left: 28};
		panel.add(headerBar("NEW VERSION AVAILABLE", [12, 12, 0, 0]));

		var message = new Label("Version (0) is available. You have version (1).", 0, 0, UiStyle.label(UiStyle.TEXT_SIZE));
		message.id = "dlgUpdateText";
		message.textValues = [version, current];
		message.textAlign = h2d.Text.Align.Center;
		panel.add(message, {align: Alignment.Stretch});
		if (notes != null) {
			var n = new Label(notes, 0, 0, UiStyle.label(UiStyle.TEXT_SIZE));
			n.id = "dlgUpdateNotes";
			n.localize = false;
			n.wordWrap = true;
			n.maxWidth = UPDATE_TEXT_WIDTH;
			n.textAlign = h2d.Text.Align.Center;
			panel.add(n, {align: Alignment.Stretch});
		}
		var link = new Label(shortUrl(url), 0, 0, UiStyle.label(UiStyle.TEXT_SIZE));
		link.id = "dlgUpdateUrl";
		link.localize = false;
		link.textAlign = h2d.Text.Align.Center;
		panel.add(link, {align: Alignment.Stretch});

		var row = new HBox(0, 0, 0, 0, 12, Alignment.Stretch);
		var download = dialogButton("dlgUpdateDownload", "Download", 0);
		var later = dialogButton("dlgUpdateLater", "Later", 0);
		download.onClick.add(function(_) {
			if (m.closed)
				return;
			onDownload();
			m.close();
			onClosed();
		});
		later.onClick.add(function(_) {
			if (m.closed)
				return;
			m.close();
			onClosed();
		});
		row.add(download, {grow: 1});
		row.add(later, {grow: 1});
		panel.add(row, {align: Alignment.Stretch});
		m.add(panel);
		m.onClosed = function() {
			if (update == m)
				update = null;
		};
		update = m;
		m.show(ctx);
	}

	/** True while the update dialog is shown. **/
	public var isUpdateOpen(get, never):Bool;

	function get_isUpdateOpen():Bool {
		return update != null;
	}

	/** Width the update dialog's texts wrap at (the 850 panel minus its padding). **/
	static inline var UPDATE_TEXT_WIDTH:Float = 790;

	/** Longest URL shown in full in the update dialog; longer ones are cut in the middle. **/
	static inline var UPDATE_URL_CHARS:Int = 46;

	/** `url` for display: unchanged up to `UPDATE_URL_CHARS`, else its start and end around "...". **/
	static function shortUrl(url:String):String {
		if (url.length <= UPDATE_URL_CHARS)
			return url;
		var head = Std.int(UPDATE_URL_CHARS * 2 / 3);
		var tail = UPDATE_URL_CHARS - head - 1;
		return url.substr(0, head) + "..." + url.substr(url.length - tail);
	}


	/**
		Layout creator "Save": the name of the layout in a text field, a note on where it goes
		(`hint`, already translated), and "Save" / "Cancel". "Save" calls `onSave(name)`, which
		returns null when the layout was stored (the dialog closes) or a translated message to
		show in the dialog (it stays open, e.g. to confirm replacing a layout).
		@param onClosed after either way out, once the modal is gone. Not called after `closeAll`.
	**/
	public function showSaveLayout(name:String, hint:String, onSave:String->Null<String>, onClosed:Void->Void,
		titleKey:String = "SAVE LAYOUT", actionKey:String = "Save"):Void {
		closeModal(creator);
		var m = new DialogModal(0x99000000);
		var panel = new VBox(0, 0, 850, 0, 18, Alignment.Stretch);
		panel.id = "dlgSaveLayout";
		panel.styleOverrides = UiStyle.box(UiStyle.SETTINGS_BG, 8, [20, 20, 20, 20]);
		panel.padding = {top: 20, right: 28, bottom: 28, left: 28};
		panel.add(headerBar(titleKey, [12, 12, 0, 0]));

		var row = new HBox(0, 0, 0, 0, 12, Alignment.Center);
		row.add(new Label("Name:", 0, 0, UiStyle.label(UiStyle.TEXT_SIZE)));
		var field = new TextField(0, 56);
		field.id = "dlgSaveLayoutName";
		field.maxLength = 40;
		field.text = name;
		row.add(field, {grow: 1});
		panel.add(row, {align: Alignment.Stretch});

		if (hint != "") {
			var note = new Label(hint, 0, 0, UiStyle.label(UiStyle.TEXT_SIZE - 6));
			note.id = "dlgSaveLayoutHint";
			note.localize = false;
			note.wordWrap = true;
			note.maxWidth = UPDATE_TEXT_WIDTH;
			note.textAlign = h2d.Text.Align.Center;
			panel.add(note, {align: Alignment.Stretch});
		}

		var message = new Label("", 0, 0, UiStyle.label(UiStyle.TEXT_SIZE));
		message.id = "dlgSaveLayoutMessage";
		message.localize = false;
		message.wordWrap = true;
		message.maxWidth = UPDATE_TEXT_WIDTH;
		message.textAlign = h2d.Text.Align.Center;
		message.visible = false;
		panel.add(message, {align: Alignment.Stretch});

		var buttons = new HBox(0, 0, 0, 0, 12, Alignment.Stretch);
		var save = dialogButton("dlgSaveLayoutSave", actionKey, 0);
		var cancel = dialogButton("dlgSaveLayoutCancel", "Cancel", 0);
		save.onClick.add(function(_) {
			if (m.closed)
				return;
			var problem = onSave(StringTools.trim(field.text));
			if (problem == null) {
				m.close();
				onClosed();
			} else {
				message.text = problem;
				message.visible = true;
			}
		});
		cancel.onClick.add(function(_) {
			if (m.closed)
				return;
			m.close();
			onClosed();
		});
		buttons.add(save, {grow: 1});
		buttons.add(cancel, {grow: 1});
		panel.add(buttons, {align: Alignment.Stretch});
		m.add(panel);
		m.onClosed = function() {
			if (creator == m)
				creator = null;
		};
		creator = m;
		m.show(ctx);
		field.requestFocus();
		field.selectAllText();
	}

	/** A paged list lets touch users browse and preview boards with the same controls as desktop. **/
	public function showLayoutLibrary(layouts:Array<CatalogLayout>, selectedId:Null<String>, onPlay:String->Void, onEdit:String->Void,
		onRename:String->Void, onDelete:String->Void, onImport:(Void->Bool)->Void, onExport:(String, Void->Bool)->Void, onPaste:Void->Void,
		onShare:String->Void, onClosed:Void->Void):Void {
		closeLayoutLibrary();
		var m = new DialogModal(0x99000000);
		var panel = new VBox(0, 0, 1280, 0, 18, Alignment.Stretch);
		panel.id = "dlgLayoutLibrary";
		panel.styleOverrides = UiStyle.box(UiStyle.SETTINGS_BG, 8, [20, 20, 20, 20]);
		panel.padding = {top: 20, right: 28, bottom: 28, left: 28};
		panel.add(headerBar("My Layouts", [12, 12, 0, 0]));

		var targetHeight = layoutButtonHeight();
		function button(id:String, label:String, action:Void->Void):TextButton {
			return layoutButton(id, label, targetHeight, action);
		}
		function pickerActive():Bool {
			return !m.closed && creator == null && codeEntry == null && !isExitOpen;
		}
		var close = button("dlgLibraryClose", "Close", function() {
			m.close();
			onClosed();
		});
		var files = new HBox(0, 0, 0, 0, 12, Alignment.Stretch);
		// Equal widths shrink "Importer une disposition" to less than half the normal text size.
		files.add(button("dlgLibraryImport", "Import layout", () -> onImport(pickerActive)), {grow: 5});
		files.add(button("dlgLibraryPaste", "Paste code...", onPaste), {grow: 4});
		if (layouts.length == 0) {
			var empty = new Label("No saved layouts yet.", 0, 0, UiStyle.label(UiStyle.TEXT_SIZE));
			empty.id = "dlgLibraryEmpty";
			empty.textAlign = h2d.Text.Align.Center;
			panel.add(empty);
		} else {
			var selected = 0;
			for (i in 0...layouts.length)
				if (layouts[i].info.id == selectedId) {
					selected = i;
					break;
				}
			var perPage = 4;
			var pageHeight = targetHeight * perPage + 8 * (perPage - 1);
			var body = new HBox(0, 0, 0, 0, 18, Alignment.Start);
			var browser = new VBox(0, 0, 392, 0, 10, Alignment.Stretch);
			var rows = new VBox(0, 0, 0, pageHeight, 8, Alignment.Stretch);
			rows.id = "dlgLibraryRows";
			browser.add(rows);
			var pager = new HBox(0, 0, 0, 0, 8, Alignment.Center);
			var pageLabel = new Label("", 0, 0, UiStyle.label(UiStyle.TEXT_SIZE - 4));
			pageLabel.id = "dlgLibraryPage";
			pageLabel.localize = false;
			pageLabel.textAlign = h2d.Text.Align.Center;
			browser.add(pager);
			body.add(browser);

			var board = new VBox(0, 0, 0, 0, 8, Alignment.Stretch);
			var preview = new LayoutPreview(0, pageHeight);
			preview.id = "dlgLibraryPreview";
			board.add(preview);
			var details = new Label("", 0, 0, UiStyle.label(UiStyle.TEXT_SIZE - 4));
			details.id = "dlgLibraryDetails";
			details.wordWrap = true;
			board.add(details);
			body.add(board, {grow: 1});
			panel.add(body);

			function act(action:String->Void):Void {
				if (!m.closed) {
					m.close();
					action(layouts[selected].info.id);
				}
			}
			var play = button("dlgLibraryPlay", "Play", () -> act(onPlay));
			var actions = new HBox(0, 0, 0, 0, 12, Alignment.Stretch);
			actions.add(play, {grow: 1});
			actions.add(button("dlgLibraryEdit", "Edit", () -> act(onEdit)), {grow: 1});
			actions.add(button("dlgLibraryRename", "Rename", () -> act(onRename)), {grow: 1});
			actions.add(button("dlgLibraryDelete", "Delete", () -> act(onDelete)), {grow: 1});
			files.add(button("dlgLibraryExport", "Export", () -> onExport(layouts[selected].info.id, pickerActive)), {grow: 3});
			files.add(button("dlgLibraryShare", "Share", () -> onShare(layouts[selected].info.id)), {grow: 3});

			var pages = Std.int(Math.ceil(layouts.length / perPage));
			var page = Std.int(selected / perPage);
			function select(i:Int):Void {
				selected = i;
				var layout = layouts[i];
				var count = layout.places.length;
				preview.setPlaces(layout.places);
				play.enabled = count > 0 && count % 2 == 0;
				setLayoutTileCount(details, count);
				for (j in 0...rows.uiElements.length) {
					var row:ToggleButton = cast rows.uiElements[j];
					row.checked = page * perPage + j == i;
				}
			}
			function showPage():Void {
				disposeChildren(rows);
				var start = page * perPage;
				var end = Std.int(Math.min(layouts.length, start + perPage));
				for (i in start...end) {
					var layout = layouts[i];
					var row = new ToggleButton("dlgLibraryLayout_" + layout.info.id, LayoutName.shown(layout.info.name), () -> select(i), UiStyle.settingsToggle());
					row.expectedWidth = 392;
					row.expectedHeight = targetHeight;
					row.localize = false;
					row.maxWidth = 392;
					rows.add(row);
				}
				pageLabel.text = '${page + 1} / $pages';
				select(selected);
			}
			var previous = button("dlgLibraryPrevious", "Previous", function() {
				page--;
				selected = page * perPage;
				showPage();
			});
			var next = button("dlgLibraryNext", "Next", function() {
				page++;
				selected = page * perPage;
				showPage();
			});
			function updatePager():Void {
				previous.enabled = page > 0;
				next.enabled = page < pages - 1;
			}
			previous.onClick.add(_ -> updatePager());
			next.onClick.add(_ -> updatePager());
			pager.add(previous, {grow: 1});
			pager.add(pageLabel, {grow: 1});
			pager.add(next, {grow: 1});
			pager.visible = pages > 1;
			showPage();
			updatePager();
			panel.add(actions);
		}
		files.add(close, {grow: 3});
		panel.add(files);
		m.add(panel);
		m.onClosed = function() {
			if (layoutLibrary == m)
				layoutLibrary = null;
		};
		layoutLibrary = m;
		m.show(ctx);
	}

	/** Dismisses the local layout library dialog. */
	public function closeLayoutLibrary():Void {
		closeModal(layoutLibrary);
	}

	/** Shows the portable layout code and any available share link. */
	public function showLayoutShare(code:String, onClosed:Void->Void, ?link:String, ?sendLink:(String, LinkShareResult->Void)->Void):Void {
		closeModal(creator);
		var m = new DialogModal(0x99000000);
		var panel = new VBox(0, 0, 850, 0, 18, Alignment.Stretch);
		panel.id = "dlgLayoutShare";
		panel.styleOverrides = UiStyle.box(UiStyle.SETTINGS_BG, 8, [20, 20, 20, 20]);
		panel.padding = {top: 20, right: 28, bottom: 28, left: 28};
		panel.add(headerBar("Share layout", [12, 12, 0, 0]));

		var qr = link == null ? null : LayoutQr.encode(link);
		if (link != null) {
			var hint = new Label(qr == null ? "This layout link is too long for a QR code." : "Scan with another device.",
				0, 0, UiStyle.label(UiStyle.TEXT_SIZE - 6));
			hint.textAlign = h2d.Text.Align.Center;
			hint.wordWrap = true;
			hint.maxWidth = UPDATE_TEXT_WIDTH;
			panel.add(hint);
			if (qr != null)
				panel.add(new LayoutQrView(qr));
		}

		var status = statusLabel("dlgLayoutShareStatus", UPDATE_TEXT_WIDTH);
		panel.add(status);
		var height = layoutButtonHeight();
		var actions = new HBox(0, 0, 0, 0, 12, Alignment.Stretch);
		function copyButton(id:String, label:String, value:String, feedback:String):TextButton {
			return layoutButton(id, label, height, () -> Clipboard.copy(value, ok -> {
				if (!m.closed)
					setStatus(status, Lang.tr(ok ? feedback : "The text could not be copied."));
			}));
		}
		if (sendLink != null) {
			var share:TextButton = null;
			share = layoutButton("dlgLayoutShareSend", link == null ? "Share code" : "Share link", height, function() {
				share.enabled = false;
				setStatus(status, "");
				sendLink(link ?? code, result -> {
					if (m.closed)
						return;
					share.enabled = true;
					switch (result) {
						case Copied: setStatus(status, Lang.tr(link == null ? "Layout code copied." : "Layout link copied."));
						case Failed: setStatus(status, Lang.tr("The text could not be copied."));
						case Shared, Cancelled:
					}
				});
			});
			actions.add(share, {grow: 1});
		}
		if (link != null && (sendLink == null || qr == null)) {
			actions.add(copyButton("dlgLayoutShareCopyLink", "Copy link", link, "Layout link copied."), {grow: 1});
		}
		actions.add(copyButton("dlgLayoutShareCopyCode", "Copy code", code, "Layout code copied."), {grow: 1});
		actions.add(layoutButton("dlgLayoutShareClose", "Close", height, function() {
			m.close();
			onClosed();
		}), {grow: 1});
		panel.add(actions);
		m.add(panel);
		m.onClosed = function() {
			if (creator == m)
				creator = null;
		};
		creator = m;
		m.show(ctx);
	}

	/** Preview a validated board without adding it to the library or changing the draft. **/
	public function showReceivedLayout(layout:CatalogLayout, onPlay:Void->Void, onSave:Void->Void, onEdit:Void->Void, onCancel:Void->Void):Void {
		closeModal(creator);
		var m = new DialogModal(0x99000000);
		var panel = new VBox(0, 0, 1100, 0, 18, Alignment.Stretch);
		panel.id = "dlgLayoutPreview";
		panel.styleOverrides = UiStyle.box(UiStyle.SETTINGS_BG, 8, [20, 20, 20, 20]);
		panel.padding = {top: 20, right: 28, bottom: 28, left: 28};
		panel.add(headerBar("Layout preview", [12, 12, 0, 0]));
		var name = new Label(LayoutName.shown(layout.info.name), 0, 0, UiStyle.label(UiStyle.TEXT_SIZE));
		name.id = "dlgPreviewName";
		name.localize = false;
		name.textAlign = h2d.Text.Align.Center;
		name.wordWrap = true;
		name.maxWidth = 900;
		panel.add(name);
		var preview = new LayoutPreview(0, 390);
		preview.id = "dlgPreviewBoard";
		preview.setPlaces(layout.places);
		panel.add(preview);
		var count = layout.places.length;
		var canPlay = count > 0 && count % 2 == 0;
		var details = new Label("", 0, 0, UiStyle.label(UiStyle.TEXT_SIZE - 4));
		details.id = "dlgPreviewDetails";
		setLayoutTileCount(details, count);
		details.textAlign = h2d.Text.Align.Center;
		details.wordWrap = true;
		panel.add(details);
		var row = new HBox(0, 0, 0, 0, 12, Alignment.Stretch);
		var height = layoutButtonHeight();
		function addAction(id:String, key:String, action:Void->Void, grow:Int = 1):TextButton {
			var button = layoutButton(id, key, height, function() {
				if (!m.closed) {
					m.close();
					action();
				}
			});
			row.add(button, {grow: grow});
			return button;
		}
		addAction("dlgPreviewPlay", "Play", onPlay).enabled = canPlay;
		addAction("dlgPreviewSave", "Save a copy", onSave, 2);
		addAction("dlgPreviewEdit", "Edit", onEdit);
		addAction("dlgPreviewCancel", "Cancel", onCancel);
		panel.add(row);
		m.add(panel);
		m.onClosed = function() {
			if (creator == m)
				creator = null;
		};
		creator = m;
		m.show(ctx);
	}

	function layoutButtonHeight():Int {
		return Math.ceil(Math.max(70, Math.min(120, 44 / ctx.uiScale)));
	}

	static function layoutButton(id:String, label:String, height:Int, action:Void->Void):TextButton {
		var button = new TextButton(label, 0, height, action, UiStyle.dialogButton());
		button.id = id;
		button.bestFit = true;
		button.padding = {top: 0, right: 10, bottom: 0, left: 10};
		return button;
	}

	static function setLayoutTileCount(label:Label, count:Int):Void {
		label.textValues = [count];
		label.text = switch (count) {
			case 0: "This layout has no tiles.";
			case _ if (count % 2 == 0): "(0) tiles";
			default: "(0) tiles. An even number is required to play.";
		};
	}

	/**
		A short notice of the Layout creator (saved, cannot play, ...): `text` (already
		translated) and "OK". @param onClosed after "OK", once the modal is gone.
	**/
	public function showMessage(text:String, onClosed:Void->Void):Void {
		showConfirm(text, "OK", null, onClosed, null);
	}

	/**
		A question of the Layout creator: `text` (already translated), an `okKey` button and,
		when `cancelKey` is set, a second one. Either button closes the dialog at once and calls
		its callback (`onCancel` may be null).
	**/
	public function showConfirm(text:String, okKey:String, cancelKey:Null<String>, onOk:Void->Void, onCancel:Null<Void->Void>):Void {
		closeModal(creator);
		var m = new DialogModal(0x99000000);
		var panel = new VBox(0, 0, 850, 0, 24, Alignment.Stretch);
		panel.id = "dlgMessage";
		panel.styleOverrides = UiStyle.box(UiStyle.SETTINGS_BG, 8, [20, 20, 20, 20]);
		panel.padding = {top: 28, right: 28, bottom: 28, left: 28};
		var label = new Label(text, 0, 0, UiStyle.label(UiStyle.TEXT_SIZE));
		label.id = "dlgMessageText";
		label.localize = false;
		label.wordWrap = true;
		label.maxWidth = UPDATE_TEXT_WIDTH;
		label.textAlign = h2d.Text.Align.Center;
		panel.add(label, {align: Alignment.Stretch});
		var row = new HBox(0, 0, 0, 0, 12, Alignment.Stretch);
		var ok = dialogButton("dlgMessageOk", okKey, 0);
		ok.onClick.add(function(_) {
			if (m.closed)
				return;
			m.close();
			onOk();
		});
		row.add(ok, {grow: 1});
		if (cancelKey != null) {
			var cancel = dialogButton("dlgMessageCancel", cancelKey, 0);
			cancel.onClick.add(function(_) {
				if (m.closed)
					return;
				m.close();
				if (onCancel != null)
					onCancel();
			});
			row.add(cancel, {grow: 1});
		}
		panel.add(row, {align: Alignment.Stretch});
		m.add(panel);
		m.onClosed = function() {
			if (creator == m)
				creator = null;
		};
		creator = m;
		m.show(ctx);
	}


	/**
		The "Start from code" dialog (docs/ui/match-statistics.md, "Start from code"): a note,
		a text field for the code, a message line and Start / Paste / Cancel. Start calls
		`onStart(text)`, which returns null when a game or layout opens (the dialog closes) or a
		translated message to show (it stays open). Paste puts the clipboard's text in the field.
		@param onClosed after Start succeeded or Cancel, once the modal is gone. Not called after `closeAll`.
	**/
	public function showGameCode(onStart:String->Null<String>, onClosed:Void->Void):Void {
		closeModal(codeEntry);
		var m = new DialogModal(0x99000000);
		var panel = new VBox(0, 0, 850, 0, 18, Alignment.Stretch);
		panel.id = "dlgGameCode";
		panel.styleOverrides = UiStyle.box(UiStyle.SETTINGS_BG, 8, [20, 20, 20, 20]);
		panel.padding = {top: 20, right: 28, bottom: 28, left: 28};
		panel.add(headerBar("START FROM CODE", [12, 12, 0, 0]));

		var note = new Label("Enter a game code or a layout code. Links also work.", 0, 0,
			UiStyle.label(UiStyle.TEXT_SIZE - 6));
		note.id = "dlgGameCodeNote";
		note.wordWrap = true;
		note.maxWidth = UPDATE_TEXT_WIDTH;
		note.textAlign = h2d.Text.Align.Center;
		panel.add(note, {align: Alignment.Stretch});

		var field = new TextField(0, 56);
		field.id = "dlgGameCodeField";
		field.maxLength = ChallengeCode.MAX_TEXT_CHARS;
		panel.add(field, {align: Alignment.Stretch});

		var message = new Label("", 0, 0, UiStyle.label(UiStyle.TEXT_SIZE));
		message.id = "dlgGameCodeMessage";
		message.localize = false;
		message.wordWrap = true;
		message.maxWidth = 780;
		message.textAlign = h2d.Text.Align.Center;
		message.visible = false;
		panel.add(message, {align: Alignment.Stretch});

		var buttons = new HBox(0, 0, 0, 0, 12, Alignment.Stretch);
		var height = layoutButtonHeight();
		var start = layoutButton("dlgGameCodeStart", "Start", height, null);
		var paste = layoutButton("dlgGameCodePaste", "Paste", height, null);
		var cancel = layoutButton("dlgGameCodeCancel", "Cancel", height, null);
		function showProblem(text:String):Void {
			message.text = text;
			message.visible = true;
		}
		start.onClick.add(function(_) {
			if (m.closed)
				return;
			var problem = field.text.length > ChallengeCode.MAX_TEXT_CHARS ? Lang.tr("The link or code is too large.") : onStart(field.text);
			if (problem == null) {
				if (!m.closed)
					m.close();
				onClosed();
			} else {
				showProblem(problem);
			}
		});
		paste.onClick.add(function(_) {
			if (m.closed)
				return;
			ClipboardReader.read(function(text) {
				if (m.closed)
					return;
				if (text == null || text == "") {
					showProblem(Lang.tr("There is no text to paste."));
					return;
				}
				if (text.length > ChallengeCode.MAX_TEXT_CHARS) {
					field.text = "";
					showProblem(Lang.tr("The link or code is too large."));
					return;
				}
				field.text = text;
				message.visible = false;
			});
		});
		cancel.onClick.add(function(_) {
			if (m.closed)
				return;
			m.close();
			onClosed();
		});
		buttons.add(start, {grow: 1});
		buttons.add(paste, {grow: 1});
		buttons.add(cancel, {grow: 1});
		panel.add(buttons, {align: Alignment.Stretch});
		m.add(panel);
		m.onClosed = function() {
			if (codeEntry == m)
				codeEntry = null;
		};
		codeEntry = m;
		m.show(ctx);
		field.requestFocus();
	}


	/**
		Shows the match statistics popup (docs/ui/match-statistics.md, "Match statistics") over
		the victory / fail dialog: the values of `info` with the game code, a status line for
		screenshots and copying. Copy code is disabled when the match has no short code.
		Close removes this popup and exposes the result dialog again.
		@param info the finished match.
		@param onScreenshot captures the given element (the title and the values, drawn with
		square corners meanwhile) and returns the status text to show (already translated).
		@param onCopyCode copies the game code and reports its translated status.
		@param onCopyLayout the same for the layout code, on a layout made by a player; null (no
		such button) on a bundled layout or grid.
	**/
	public function showMatchStats(info:MatchInfo, onScreenshot:UIElement->String, onCopyCode:(String->Void)->Void,
			?onCopyLayout:(String->Void)->Void):Void {
		closeModal(matchStats);
		var m = new DialogModal(0x99000000);
		var panel = statsPanel("dlgMatchStats", MATCH_STATS_WIDTH, MATCH_STATS_HEIGHT);
		var shotArea = new VBox(0, 0, 0, 0, 0, Alignment.Stretch);
		shotArea.id = "statShotArea";
		var header = headerBar("MATCH STATISTICS", [0, 32, 0, 0]);
		shotArea.add(header);

		var grid = new GridBox(0, 0, 2);
		grid.id = "statValues";
		grid.spacingX = 24;
		grid.spacingY = 6;
		grid.alignmentY = Alignment.Center;
		grid.padding = {top: 12, right: 40, bottom: 0, left: 40};
		inline function row(caption:String, id:String, value:String, translate:Bool):Void {
			grid.add(new Label(caption, 0, 0, UiStyle.label(UiStyle.TEXT_SIZE)));
			var v = new Label(value, 0, 0, UiStyle.label(UiStyle.TEXT_SIZE));
			v.id = id;
			v.localize = translate;
			grid.add(v);
		}
		row("Result:", "statResult", info.won ? "Victory" : "Failure", true);
		row("Mode:", "statMode", info.modeName, true);
		var nameFont = FontUtil.resolveFont(null, UiStyle.TEXT_SIZE, null, ctx.themeManager);
		row("Layout:", "statLayout", TextHelper.fitText(LayoutName.shown(Lang.tr(info.layoutName)), nameFont, MATCH_NAME_WIDTH), false);
		row("Difficulty:", "statDifficulty", difficultyKey(info.difficulty), true);
		row("Tiles removed:", "statTiles", StatsFormat.tiles(info.tilesRemoved, info.total), false);
		row("Moves made:", "statMoves", Std.string(info.moves), false);
		row("Hints used:", "statHints", Std.string(info.hints), false);
		row("Undos used:", "statUndos", Std.string(info.undos), false);
		row("Time:", "statTime", StatsFormat.time(info.playSeconds), false);
		row("Seed:", "statSeed", info.seed, false);
		row("Game code:", "statCode", info.code != null ? info.code : "-", false);
		shotArea.add(grid, {align: Alignment.Center});
		panel.add(shotArea, {align: Alignment.Stretch});
		panel.add(new Spacer(), {grow: 1});

		var status = statusLabel("statShotStatus", MATCH_STATS_WIDTH - 2 * STATS_PAD);
		panel.add(status, {align: Alignment.Stretch});
		panel.add(fixedSpacer(0, 8));

		var buttons = new HBox(0, 0, 0, 0, 12, Alignment.Stretch);
		var shooting = false;
		var shot = dialogButton("statScreenshot", qenomj.Screenshot.SHARES ? "Share" : "Screenshot", 0);
		shot.onClick.add(function(_) {
			if (m.closed || shooting)
				return;
			shooting = true;
			var panelStyle = panel.styleOverrides, headerStyle = header.styleOverrides;
			panel.styleOverrides = UiStyle.box(UiStyle.SETTINGS_BG, 8, [0, 0, 0, 0]);
			header.styleOverrides = UiStyle.box(UiStyle.TEXT_BLOCK, 0, [0, 0, 0, 0]);
			m.afterFrames(2, function() {
				var text = try onScreenshot(shotArea) catch (e:Dynamic) Std.string(e);
				panel.styleOverrides = panelStyle;
				header.styleOverrides = headerStyle;
				shooting = false;
				setStatus(status, text);
			});
		});
		var report = function(text:String) {
			if (!m.closed)
				setStatus(status, text);
		};
		var copy = dialogButton("statCopyCode", onCopyLayout != null ? "Game code" : "Copy code", 0);
		copy.enabled = info.code != null;
		copy.onClick.add(function(_) {
			if (!m.closed)
				onCopyCode(report);
		});
		var close = dialogButton("statClose", "Close", 0);
		close.onClick.add(function(_) {
			if (!m.closed)
				m.close();
		});
		buttons.add(shot, {grow: 1});
		buttons.add(copy, {grow: 1});
		if (onCopyLayout != null) {
			var layoutCode = dialogButton("statCopyLayout", "Layout code", 0);
			layoutCode.onClick.add(function(_) {
				if (!m.closed)
					onCopyLayout(report);
			});
			buttons.add(layoutCode, {grow: 1});
		}
		buttons.add(close, {grow: 1});
		panel.add(buttons, {align: Alignment.Stretch});

		m.add(panel);
		m.onClosed = function() {
			if (matchStats == m)
				matchStats = null;
		};
		matchStats = m;
		m.show(ctx);
	}

	/** True while the match statistics popup is shown. **/
	public var isMatchStatsOpen(get, never):Bool;

	function get_isMatchStatsOpen():Bool {
		return matchStats != null;
	}

	/** True while the "Start from code" dialog is shown. **/
	public var isCodeEntryOpen(get, never):Bool;

	function get_isCodeEntryOpen():Bool {
		return codeEntry != null;
	}

	/** True while the statistics window is shown. **/
	public var isHistoryOpen(get, never):Bool;

	function get_isHistoryOpen():Bool {
		return history != null;
	}

	/**
		Shows the statistics window (docs/ui/match-statistics.md, "Statistics window"): a tab
		per mode, a layout switcher ("All layouts" and each layout with records in the mode),
		a summary line and the table of the matching records, newest first, plus Screenshot /
		Close. Tabs and the switcher rebuild the table in place.
		@param records the history, oldest first (not modified).
		@param modes the mode tabs, in order.
		@param initialMode `HistoryMode.mode` of the tab to open on (the first tab if unknown).
		@param onScreenshot captures the given panel and returns the status text to show.
		@param onClosed after Close, once the modal is gone. Not called after `closeAll`.
	**/
	public function showHistory(records:Array<MatchRecord>, modes:Array<HistoryMode>, initialMode:String, onScreenshot:UIElement->String,
			onClosed:Void->Void):Void {
		closeModal(history);
		var m = new DialogModal(0x99000000);
		var panel = statsPanel("dlgHistory", HISTORY_WIDTH, HISTORY_HEIGHT);
		panel.add(headerBar("STATISTICS", [0, 32, 0, 0]));
		panel.add(fixedSpacer(0, 4));

		var modeIndex = 0;
		for (i in 0...modes.length)
			if (modes[i].mode == initialMode)
				modeIndex = i;
		var layoutIndex = 0;

		var top = new HBox(0, 0, 0, 0, 4, Alignment.Center);
		var tabs:Array<ToggleButton> = [];
		var layoutLabel = new Label("All layouts", 0, 0, UiStyle.label(UiStyle.TEXT_SIZE));
		layoutLabel.id = "histLayout";
		layoutLabel.textAlign = h2d.Text.Align.Center;
		var layoutBox = new HBox(0, 0, HISTORY_LAYOUT_WIDTH, 0, 0, Alignment.Center);
		layoutBox.add(layoutLabel, {grow: 1});
		var prev = dialogButton("histLayoutPrev", "<", ARROW_WIDTH);
		prev.localize = false;
		var next = dialogButton("histLayoutNext", ">", ARROW_WIDTH);
		next.localize = false;

		var summary = new Label("", 0, 0, UiStyle.label(UiStyle.TEXT_SIZE));
		summary.id = "histSummary";
		summary.localize = false;

		var header = tableRow(HISTORY_HEADERS, true, false);
		header.id = "histTableHeader";
		var scroll = new ScrollBox(0, 0, HISTORY_WIDTH - 2 * STATS_PAD, 200, UiStyle.textBlock());
		scroll.id = "histTable";
		scroll.showHorizontal = false;
		var rows = new VBox(0, 0, 0, 0, 0, Alignment.Stretch);
		scroll.add(rows, {align: Alignment.Stretch});
		var empty = new Label("No finished matches here yet.", 0, 0, UiStyle.label(UiStyle.TEXT_SIZE));
		empty.id = "histEmpty";
		empty.textAlign = h2d.Text.Align.Center;
		var emptyBox = new VBox(0, 0, 0, 0, 0, Alignment.Stretch);
		emptyBox.add(new Spacer(), {grow: 1});
		emptyBox.add(empty, {align: Alignment.Stretch});
		emptyBox.add(new Spacer(), {grow: 1});

		inline function modeRecords():Array<MatchRecord> {
			var mode = modes.length > 0 ? modes[modeIndex].mode : "";
			return [for (r in records) if (r.mode == mode) r];
		}
		function layoutChoices():Array<Null<{id:String, name:String}>> {
			var found = new Map<String, String>();
			for (r in modeRecords())
				found.set(r.layout, r.layoutName);
			var order = modes.length > 0 ? modes[modeIndex].layoutOrder : [];
			var result:Array<Null<{id:String, name:String}>> = [null];
			for (id in order)
				if (found.exists(id)) {
					result.push({id: id, name: found.get(id)});
					found.remove(id);
				}
			var rest = [for (id => name in found) {id: id, name: name}];
			rest.sort((a, b) -> Reflect.compare(Lang.tr(a.name), Lang.tr(b.name)));
			return result.concat(rest);
		}

		function refresh():Void {
			for (i in 0...tabs.length)
				tabs[i].checked = i == modeIndex;
			var choices = layoutChoices();
			if (layoutIndex >= choices.length)
				layoutIndex = 0;
			var choice = choices[layoutIndex];
			layoutLabel.localize = true;
			layoutLabel.text = choice == null ? "All layouts" : LayoutName.shown(choice.name);
			prev.enabled = choices.length > 1;
			next.enabled = choices.length > 1;

			var shown = [for (r in modeRecords()) if (choice == null || r.layout == choice.id) r];
			shown.reverse();
			var wins = 0;
			var best = -1.0;
			for (r in shown)
				if (r.won) {
					wins++;
					if (best < 0 || r.playSeconds < best)
						best = r.playSeconds;
				}
			summary.text = Lang.tr("Matches:") + " " + shown.length + SUMMARY_SEPARATOR + Lang.tr("Victories:") + " " + wins + SUMMARY_SEPARATOR
				+ Lang.tr("Best time:") + " " + (best < 0 ? "—" : StatsFormat.time(best));

			disposeChildren(rows);
			for (i in 0...shown.length) {
				var r = shown[i];
				rows.add(tableRow([
					StatsFormat.date(r.ended),
					shorten(LayoutName.shown(Lang.tr(r.layoutName))),
					Lang.tr(difficultyKey(r.difficulty)),
					Lang.tr(r.won ? "Victory" : "Failure"),
					StatsFormat.tiles(r.tilesRemoved, r.total),
					StatsFormat.time(r.playSeconds),
					Std.string(r.hints),
					Std.string(r.undos)
				], false, i % 2 == 1));
			}
			scroll.scrollTo(0, 0);
			var has = shown.length > 0;
			header.visible = has;
			scroll.visible = has;
			emptyBox.visible = !has;
		}

		for (i in 0...modes.length) {
			var index = i;
			var tab = new ToggleButton("histTab_" + modes[i].id, modes[i].name, null, UiStyle.settingsToggle());
			tab.onClick.add(function(_) {
				if (m.closed || modeIndex == index)
					return;
				modeIndex = index;
				layoutIndex = 0;
				refresh();
			});
			tabs.push(tab);
			top.add(tab);
		}
		top.add(new Spacer(), {grow: 1});
		top.add(new Label("Layout:", 0, 0, UiStyle.label(UiStyle.TEXT_SIZE)));
		top.add(fixedSpacer(6, 0));
		top.add(prev);
		top.add(layoutBox);
		top.add(next);
		prev.onClick.add(function(_) {
			var n = layoutChoices().length;
			if (m.closed || n < 2)
				return;
			layoutIndex = (layoutIndex + n - 1) % n;
			refresh();
		});
		next.onClick.add(function(_) {
			var n = layoutChoices().length;
			if (m.closed || n < 2)
				return;
			layoutIndex = (layoutIndex + 1) % n;
			refresh();
		});
		panel.add(top, {align: Alignment.Stretch});
		panel.add(fixedSpacer(0, 6));
		panel.add(summary);
		panel.add(fixedSpacer(0, 6));
		panel.add(header, {align: Alignment.Stretch});
		panel.add(scroll, {grow: 1});
		panel.add(emptyBox, {grow: 1, align: Alignment.Stretch});

		var status = statusLabel("histShotStatus", HISTORY_WIDTH - 2 * STATS_PAD);
		panel.add(fixedSpacer(0, 6));
		panel.add(status, {align: Alignment.Stretch});
		panel.add(fixedSpacer(0, 8));
		var buttons = new HBox(0, 0, 0, 0, 12, Alignment.Stretch);
		var shot = dialogButton("histScreenshot", qenomj.Screenshot.SHARES ? "Share" : "Screenshot", 0);
		shot.onClick.add(function(_) {
			if (m.closed)
				return;
			setStatus(status, onScreenshot(panel));
		});
		var close = dialogButton("histClose", "Close", 0);
		close.onClick.add(function(_) {
			if (m.closed)
				return;
			m.close();
			onClosed();
		});
		buttons.add(shot, {grow: 1});
		buttons.add(close, {grow: 1});
		panel.add(buttons, {align: Alignment.Stretch});

		refresh();
		m.add(panel);
		m.onClosed = function() {
			if (history == m)
				history = null;
		};
		history = m;
		m.show(ctx);
	}

	/** Size of the match statistics popup. **/
	static inline var MATCH_STATS_WIDTH:Float = 1200;

	static inline var MATCH_STATS_HEIGHT:Float = 840;

	/** Longest layout name in the match statistics: what the panel leaves beside the widest Russian caption. **/
	static inline var MATCH_NAME_WIDTH:Float = 800;

	/** Size of the statistics window. **/
	static inline var HISTORY_WIDTH:Float = 1600;

	static inline var HISTORY_HEIGHT:Float = 920;

	/** Padding of the statistics panels. **/
	static inline var STATS_PAD:Float = 20;

	/** Width of the layout name between the switcher arrows. **/
	static inline var HISTORY_LAYOUT_WIDTH:Float = 340;

	/** Width of the switcher's arrow buttons. **/
	static inline var ARROW_WIDTH:Float = 56;

	/** Text size of the history table. **/
	static inline var TABLE_TEXT_SIZE:Int = 28;

	/** Height of a history table row. **/
	static inline var TABLE_ROW_HEIGHT:Float = 40;

	/** Longest layout name shown in full in the table; longer ones end in "..." (the fonts draw no ellipsis). **/
	static inline var TABLE_NAME_CHARS:Int = 22;

	/** Column headers (translation keys) and widths of the history table; the widths fit the scroll box minus its scrollbar. **/
	static var HISTORY_HEADERS(default, never):Array<String> = ["Date", "Layout", "Difficulty", "Result", "Tiles removed", "Time", "Hints", "Undos"];

	// The last two headings need room for "Nagoveštaji" and "Rücknahmen".
	static var HISTORY_COLUMNS(default, never):Array<Float> = [240, 300, 160, 160, 180, 130, 150, 150];

	/** Separator of the values on one summary line (the fonts have no middle dot). **/
	static inline var SUMMARY_SEPARATOR:String = "   |   ";

	/** A statistics panel: settings brown, 8 px border, padded, children stretched. **/
	static function statsPanel(id:String, w:Float, h:Float):VBox {
		var panel = new VBox(0, 0, w, h, 0, Alignment.Stretch);
		panel.id = id;
		panel.styleOverrides = UiStyle.box(UiStyle.SETTINGS_BG, 8, [0, 32, 0, 32]);
		panel.padding = {top: STATS_PAD, right: STATS_PAD, bottom: STATS_PAD, left: STATS_PAD};
		return panel;
	}

	/** The screenshot status line: smaller, centred, wrapping, empty until a screenshot. **/
	static function statusLabel(id:String, width:Float):Label {
		var l = new Label("", 0, 0, UiStyle.label(UiStyle.TEXT_SIZE - 6));
		l.id = id;
		l.localize = false;
		l.wordWrap = true;
		l.maxWidth = width;
		l.textAlign = h2d.Text.Align.Center;
		return l;
	}

	static function setStatus(label:Label, text:String):Void {
		if (label.text != text)
			label.text = text;
	}

	/**
		One history table row: a fixed-width cell per column (`HISTORY_COLUMNS`). The header
		row's texts are translation keys; data cells are shown as given. Alternate rows get a
		lighter background.
	**/
	static function tableRow(cells:Array<String>, isHeader:Bool, alternate:Bool):HBox {
		var row = new HBox(0, 0, 0, TABLE_ROW_HEIGHT, 8, Alignment.Center);
		row.padding = {top: 0, right: 10, bottom: 0, left: 10};
		if (isHeader)
			row.styleOverrides = UiStyle.box(UiStyle.BORDER, 0, [0, 0, 0, 0]);
		else if (alternate)
			row.styleOverrides = UiStyle.box(UiStyle.TABLE_ROW_ALT, 0, [0, 0, 0, 0]);
		for (i in 0...HISTORY_COLUMNS.length) {
			var cell = new HBox(0, 0, HISTORY_COLUMNS[i], TABLE_ROW_HEIGHT, 0, Alignment.Center);
			var label = new Label(i < cells.length ? cells[i] : "", 0, 0, UiStyle.label(TABLE_TEXT_SIZE));
			label.localize = isHeader;
			cell.add(label);
			row.add(cell);
		}
		return row;
	}

	/** `name` cut to `TABLE_NAME_CHARS` characters with "...". **/
	static function shorten(name:String):String {
		return name.length <= TABLE_NAME_CHARS ? name : name.substr(0, TABLE_NAME_CHARS - 3) + "...";
	}

	/** The translation key of a difficulty value ("" when out of range). **/
	static function difficultyKey(d:Int):String {
		return d >= 0 && d < DIFFICULTY_KEYS.length ? DIFFICULTY_KEYS[d] : "";
	}

	/** Removes and disposes every child of `c` (see `DialogModal.disposeTree`). **/
	static function disposeChildren(c:Container):Void {
		for (child in c.uiElements.copy()) {
			c.removeElement(child);
			DialogModal.disposeTree(child);
		}
	}

	/** Closes every dialog immediately, without animations and without calling the button callbacks. **/
	public function closeAll():Void {
		closeModal(matchStats);
		closeModal(about);
		closeModal(history);
		closeModal(codeEntry);
		closeModal(creator);
		closeLayoutLibrary();
		closeModal(loading);
		closeModal(victory);
		closeModal(fail);
		closeModal(choices);
		closeModal(settings);
		closeModal(saveOnExit);
		closeModal(update);
	}


	/** The victory / fail dialogs' "Back to editor" button (none when `onBack` is null). **/
	static function addBackButton(panel:VBox, m:DialogModal, onBack:Null<Void->Void>):Void {
		if (onBack == null)
			return;
		var back = dialogButton("dlgBackToEditor", "Back to editor", 0);
		back.onClick.add(function(_) finish(m, onBack));
		panel.add(back, {align: Alignment.Stretch});
	}

	/**
		The victory / fail "Statistics" button: calls `onStats` and leaves the dialog as it is
		(ignored while it is closing).
	**/
	static function statsButton(m:DialogModal, onStats:Void->Void):TextButton {
		var b = dialogButton("dlgStats", "Statistics", 0);
		b.onClick.add(function(_) {
			if (!m.closing && !m.closed)
				onStats();
		});
		return b;
	}

	/**
		The victory / fail "Close" button: hides the dialog like the other result buttons
		(`finish`) and calls `onClose`, leaving the finished board behind.
	**/
	static function closeButton(m:DialogModal, onClose:Void->Void):TextButton {
		var b = dialogButton("dlgClose", "Close", 0);
		b.onClick.add(function(_) finish(m, onClose));
		return b;
	}

	/** The victory / fail summary line: tiles removed and playing time (result-summary). **/
	static function summaryLabel(info:MatchInfo):Label {
		var text = Lang.tr("Tiles removed:") + " " + StatsFormat.tiles(info.tilesRemoved, info.total) + SUMMARY_SEPARATOR + Lang.tr("Time:") + " "
			+ StatsFormat.time(info.playSeconds);
		var l = new Label(text, 0, 0, UiStyle.label(UiStyle.TEXT_SIZE));
		l.id = "dlgResultSummary";
		l.localize = false;
		l.textAlign = h2d.Text.Align.Center;
		return l;
	}

	/** Closes `m` instantly if it is shown. **/
	static function closeModal(m:Null<DialogModal>):Void {
		if (m != null && !m.closed)
			m.close();
	}

	/**
		Victory/fail button (Godot `close.anim`): hide the dialog now (`visible = false` at
		0 s), remove the modal after `DIALOG_FREE_DELAY` (`queue_free` at 0.5 s), and call the
		button's action once, on the click (it is connected to the same `pressed` signal in
		playscreen.gd). The callback may call `closeAll`, which removes the modal at once.
	**/
	static function finish(m:DialogModal, cb:Void->Void):Void {
		if (m.closed || m.closing)
			return;
		m.hideThenClose(DIALOG_FREE_DELAY);
		if (cb != null)
			cb();
	}

	/**
		A victory/fail button: Godot 4's default button look at font 40 (`UiStyle.dialogButton`)
		with the 1 px black text outline of victory.tscn / fail.tscn (`outline_size = 1`,
		`font_outline_color = Color(0, 0, 0, 1)`).
		@param width fixed width, 0 to fit (and grow in the row).
	**/
	static function dialogButton(id:String, text:String, width:Float):TextButton {
		var b = new TextButton(text, width, DIALOG_BUTTON_HEIGHT, null, UiStyle.dialogButton());
		b.id = id;
		b.textOutlineColor = UiStyle.DIALOG_BUTTON_OUTLINE;
		b.textOutlineSize = UiStyle.DIALOG_BUTTON_OUTLINE_SIZE;
		return b;
	}

	/**
		Height of the victory/fail buttons. Godot laid them out 58 tall (offset_bottom 58);
		56 keeps the fail dialog's three rows inside the fixed 400 px panel with this port's
		taller 200 px title line.
	**/
	static inline var DIALOG_BUTTON_HEIGHT:Float = 56;

	/** Gap between the fail dialog's Undo icon and its label. **/
	static inline var UNDO_ICON_SPACING:Float = 10;

	/** Left and right padding of the victory / fail panels. **/
	static inline var RESULT_PAD_X:Float = 28;

	/**
		A victory/fail panel (`RESULT_WIDTH` × `RESULT_HEIGHT`, larger than Godot's 800×400 so
		the summary and the Statistics button fit) with an 8 px dark border and the given radii
		`[TL, TR, BR, BL]`.
	**/
	static function dialogPanel(id:String, bg:Int, radius:Array<Int>):VBox {
		var p = new VBox(0, 0, RESULT_WIDTH, RESULT_HEIGHT, RESULT_ROW_GAP, Alignment.Center);
		p.id = id;
		p.styleOverrides = UiStyle.box(bg, 8, radius);
		p.padding = {top: 8, right: RESULT_PAD_X, bottom: 24, left: RESULT_PAD_X};
		return p;
	}

	/** Size of the victory / fail panels (docs/ui/match-statistics.md, result-size). **/
	public static inline var RESULT_WIDTH:Float = 1000;

	/** Result dialog height in design units. */
	public static inline var RESULT_HEIGHT:Float = 560;

	/** Gap between the rows of the victory / fail panels and between the victory buttons. **/
	static inline var RESULT_ROW_GAP:Float = 8;

	/** A settings section header: centred 40 px text on a #4A4238 bar. **/
	static function headerBar(key:String, radius:Array<Int>):HBox {
		var bar = new HBox(0, 0, 0, 0, 0, Alignment.Center);
		bar.styleOverrides = UiStyle.box(UiStyle.TEXT_BLOCK, 0, radius);
		bar.padding = {top: 4, right: 10, bottom: 4, left: 10};
		var text = new Label(key, 0, 0, UiStyle.label(UiStyle.BIG_TEXT_SIZE));
		UiStyle.outline(text, 3, UiStyle.TITLE_OUTLINE);
		bar.add(text, {grow: 1});
		return bar;
	}

	/**
		A settings option row: the caption (at least 130 px wide, Godot's label minimum width,
		but growing with longer translations such as "Сложность:"), a gap, then the option
		buttons with Godot's 4 px gaps.
	**/
	static function optionRow(captionKey:String, minWidth:Float = CAPTION_MIN_WIDTH):HBox {
		var row = new HBox(0, 0, 0, 0, 4, Alignment.Center);
		var caption = new Label(captionKey, 0, 0, UiStyle.label(UiStyle.TEXT_SIZE));
		caption.expectedWidth = minWidth;
		row.add(caption);
		row.add(fixedSpacer(CAPTION_GAP, 0));
		return row;
	}

	/** Minimum caption width of a settings option row (Godot custom_minimum_size.x 130). **/
	static inline var CAPTION_MIN_WIDTH:Float = 130;

	/** Gap after a caption that is wider than the minimum. **/
	static inline var CAPTION_GAP:Float = 6;

	/**
		A dialog title ("VICTORY", "FAILURE"): font 200, white, Godot's 3 px dark outline. Add
		it stretched across the panel; it centres its text.
	**/
	static function titleLabel(key:String):Label {
		var l = new Label(key, 0, 0, UiStyle.label(UiStyle.TITLE_TEXT_SIZE));
		UiStyle.outline(l, 3, UiStyle.TITLE_OUTLINE);
		return l;
	}

	/** A fixed gap (`Spacer` grows by default, so grow is reset to 0). **/
	static function fixedSpacer(w:Float, h:Float):Spacer {
		var s = new Spacer(w, h);
		s.layoutParams = {grow: 0};
		return s;
	}

	/** A field-by-field copy of the settings record. **/
	public static function copy(d:SettingsData):SettingsData {
		return {
			lang: d.lang,
			theme: d.theme,
			scene: d.scene,
			lowGraphics: d.lowGraphics,
			fullScreen: d.fullScreen,
			difficulty: d.difficulty,
			camera: d.camera,
			sounds: d.sounds,
			music: d.music
		};
	}
}
