package qenomj;

import haxe.Int64;
import haxe.io.Bytes;
import qenesis.uielements.core.UIApp;
import qenomj.Progress.SavedProgress;
import qenomj.audio.Audio;
import qenomj.core.DealGenerator;
import qenomj.core.Game;
import qenomj.core.GameCode;
import qenomj.core.Seed;
import qenomj.core.ShisenDealer;
import qenomj.core.DealGenerator.DealResult;
import qenomj.core.GameMode;
import qenomj.core.GameState;
import qenomj.core.LayoutCatalog;
import qenomj.core.LayoutCatalog.CatalogLayout;
import qenomj.core.LayoutCodec;
import qenomj.core.LayoutInfo;
import qenomj.core.Place;
import qenomj.core.RuleSet;
import qenomj.core.SelectOutcome;
import qenomj.editor.ChallengeCode;
import qenomj.editor.LayoutCode;
import qenomj.editor.LayoutCreator;
import qenomj.editor.LayoutFiles;
import qenomj.editor.LayoutFormat;
import qenomj.editor.LayoutImport;
import qenomj.editor.LayoutLibrary;
import qenomj.editor.LayoutModel;
import qenomj.editor.LayoutShareUrl;
import qenomj.editor.LayoutStore;
import qenomj.editor.MobileLayoutShare;

using qenomj.core.GameMode.GameModes;
import qenomj.render.BoardView;
import qenomj.render.CameraRig;
import qenomj.render.PathLine;
import qenomj.net.UpdateCheck;
import qenomj.net.UpdateInfo;
import qenomj.render.RoomView;
import qenomj.ui.Dialogs;
import qenomj.ui.Hud;
import qenomj.ui.HudListener;
import qenomj.ui.Lang;
import qenomj.ui.LayoutName;
import qenomj.ui.MatchInfo;
import qenomj.ui.SettingsData;
import qenomj.ui.UiStyle;
#if (debug && sys)
import qenesis.tools.debug.remote.DebugRuntimeHost;
import qenomj.playtest.PlaytestRunner;
import qenomj.playtest.UiAudit;
#end

/** Phases of the application flow (proto-logic.md §5). **/
enum AppPhase {
	/**
		Loading screen shown: the deal is generated a couple of frames later and the screen
		stays up at least `Dialogs.LOADING_MIN_TIME` after it was shown.
	**/
	Loading;

	/**
		The loading screen is gone and the board accepts moves (tiles become clickable once
		they have dropped in).
	**/
	Playing;

	/** Victory or fail dialog shown (game.state is Won or Failed). **/
	Ended;

	/**
		The Layout creator is shown: no game, the board shows the layout being made and clicks
		edit it (`LayoutCreator`).
	**/
	Creating;
}

/**
	Oh Mah Jong: the application. Owns the game logic (`Game`), the 3D view (`RoomView`,
	`BoardView`, `CameraRig`), the 2D UI (`Hud`, `Dialogs`), audio and settings, and wires
	them together.

	Ports the flow of the Godot prototype (proto-logic.md §5):
	- scripts/manager.gd: startup (settings, random layout and music), `restart`, `retry`,
	  loading screen, settings persistence;
	- scripts/preloader.gd + field.gd `_ready` / `_process`: deal, board build, drop-in and
	  camera intro, then playing;
	- scripts/field.gd `select` / `post_turn` / `undo`: through `Game` and the views;
	- scripts/playscreen.gd: HUD buttons, hint, victory / fail windows and their sounds;
	- scripts/settings.gd: live settings changes and "Apply settings".

	The music playlist continues across layout changes and new deals during play.
	Other differences (contract decisions):
	undo updates the counters (bug #3); Godot's `start_delay` truncation (bug #7) is kept in
	effect: the HUD, start sound, drop-in and camera intro start as soon as the loading
	screen goes, not after the largest tile delay, which is what the Godot build showed.

	Loading screen timing: Godot kept it up while GDScript generated the deal (field.gd
	`_ready` runs inside manager.gd `restart`), then hid it on the next frame (`start_delay`
	truncated to 0). The port deals within two frames, so the screen is held for
	`Dialogs.LOADING_MIN_TIME` (0.5 s) to stay readable; the board is built behind it and
	everything the player sees start (HUD, start sound, music, drop-in, camera intro) starts
	when it is hidden (`startPlaying`).

	Rule for the HUD around dialogs: the HUD bar is shown again only once nothing blocks
	input any more, i.e. when the dialog's modal is gone (`isOpen` false). So the HUD is
	never visible-but-dead and a visible HUD always comes with working world clicks and
	shortcuts. This applies to the settings swing-out (`onClosed` of `showSettings`, 0.5 s
	after "Apply settings"), the fail dialog's Undo (`onClosed` of `showFail`, after the
	invisible modal's `DIALOG_FREE_DELAY`), the new-version notice (`onClosed` of
	`showPendingUpdate`) and the loading screen (`startPlaying`). Godot
	showed the bar at the click but its dialogs' full-screen roots kept eating clicks (1.0 s
	for settings, 0.5 s for victory / fail), so a click on the shown bar could be lost there.

	Further deliberate differences (not bugs of the port):
	- "Undo" on the fail dialog restarts the selected track after a successful undo if
	  music is enabled. The fail dialog's Undo button is disabled when nothing can be undone
	  (Godot's looked active and did nothing).
	- Tiles are selected on release inside the dead zone, not on press (WorldInput).
	- Keyboard shortcuts Ctrl+Z (also Cmd+Z on Apple devices, `CommandKey`) / H (Godot had none).
	- MSAA 8x on hl as Godot full (scripts/preloader.gd:39-40), 4x in lite: on html5, where
	  Godot's web build has none (preloader.gd:41 skips its desktop-lite 2x for `html_build`;
	  WebGL only exposes `antialias`), and in hl LITE, which stands in for html5. On hl the
	  engine steps down (4x, 2x, then none) when no multisampled window / GL context can be
	  created (see `main`).
	The unused `click` sound is not played: Godot's buttons were silent.

	Game modes (an addition, not in Godot): the HUD's Mode menu switches between Mahjong (the
	catalog layouts) and Shisen-Sho (three grid sizes, `LayoutInfo.shisenSizes`). The mode is
	part of the layout (`LayoutInfo.mode`), so Play again / Retry / the debug API keep it; the
	Layout menu shows the current mode's layouts. The game starts in Mahjong mode.

	Update check (an addition): `init` starts one background request to the update server
	(`UpdateCheck`, base URL from `-D updateCheckUrl`; on hl `QENOMJ_UPDATE_URL` /
	`QENOMJ_UPDATE_CHECK=0` override it), `update` polls it without blocking, and a newer
	release is announced once per session by `showPendingUpdate`. A missing or slow server
	costs nothing visible: no waiting at startup, per frame or at exit.
**/
class App extends UIApp implements HudListener {
	/** Application release version. */
	public static inline var VERSION = "1.0";

	/**
		Low-detail mode (TileMed, Room_lite and its light, closer camera, no drop-in), used on
		html5 as in Godot's web build. Godot picked it at runtime (scripts/manager.gd:48-49), so
		this is a variable: html5 defaults to true, hl to false, and on hl the environment
		variable `QENOMJ_LITE=1` / `=0` overrides it (read in `main`, before `init` builds
		`RoomView`, `TileTextures`, `BoardView` and `CameraRig`, the only consumers). A development aid to fit
		the web look on hl against the Godot lite reference (docs/research/visual_gap.md 0c).
	**/
	static var LITE:Bool = #if js true #else false #end;

	/** Desktop build: may show the exit button (playscreen.gd shows it on desktop only). **/
	static inline var DESKTOP:Bool = #if (hl && !(android || ios)) true #else false #end;

	/**
		Whether the settings show the camera row and the Mode selector. Godot hid them only
		for its Android build (settings.gd `_ready`), so the web build shows them too.
	**/
	static inline var SETTINGS_DESKTOP_ROWS:Bool = #if (android || ios) false #else true #end;

	/**
		Multisampling of the full 3D view (hl): 8x like Godot full (scripts/preloader.gd:39-40
		`MSAA_8X`; docs/research/visual_gap.md D6).
		On android and ios 4x, the maximum of mobile GL ES drivers: asking for more makes the
		engine create the window again with fewer samples, and on iOS the SDL view controller of
		the discarded window stays registered for keyboard notifications and crashes the app
		(EXC_BAD_ACCESS in `-[SDL_uikitviewcontroller updateKeyboard]`) when one arrives.
	**/
	static inline var MSAA_SAMPLES = #if (android || ios) 4 #else 8 #end;

	/**
		Multisampling in lite: 4x, the html5 build (WebGL only takes the context's `antialias`
		flag, GlDriver.hx:161; Godot's web build has no MSAA, preloader.gd:41-42) and hl LITE,
		which stands in for it (0c).
	**/
	static inline var MSAA_SAMPLES_LITE = 4;

	/** How many times a deal without any move is re-dealt with the next seed (runner.gd `prepare`: seed + 1, wrapping at `Seed.MAX`). **/
	static inline var MAX_REDEALS = 64;

	/** Frames between showing the loading screen and dealing, so the screen is drawn first. **/
	static inline var LOADING_FRAMES = 2;

	/**
		The game modes of the Mode menu, in menu order: id (debug API and HUD element ids),
		display name (translation key) and mode.
	**/
	static var MODES(default, never):Array<{id:String, name:String, mode:GameMode}> = [
		{id: "mahjong", name: "Mahjong", mode: Mahjong},
		{id: "shisen", name: "Shisen-Sho", mode: ShisenSho},
		{id: "gravity", name: "Shisen-Sho with gravity", mode: ShisenGravity}
	];

	/** Shisen-Sho grid shown when that mode is first picked (index into `shisenLayouts`). **/
	static inline var SHISEN_DEFAULT_SIZE = 1;

	/** Mode menu entry of the Layout creator (not a game mode: it shows no game). **/
	static inline var CREATOR_MODE_ID = "creator";

	static inline var CREATOR_MODE_NAME = "Layout creator";

	/** Mode menu entry that opens the "Start from code" dialog (not a game mode either). **/
	static inline var CODE_MODE_ID = "code";

	static inline var CODE_MODE_NAME = "Start from code...";
	static inline var COPY_CODE_MODE_ID = "copy_code";

	/** Layout menu entry of the creator that starts an empty layout. **/
	static inline var CREATOR_NEW_ID = "__new__";

	static inline var MY_LAYOUTS_ID = "__my_layouts__";
	static inline var CREATOR_SAVE_AS_ID = "__save_as__";
	static inline var CREATOR_EXPORT_ID = "__export__";
	static inline var CREATOR_SHARE_ID = "__share__";

	/**
		Id of the layout a creator test game is played on ("Play"). Its places are put into
		`placesCache` by `creatorPlay`, so it has no map file.
	**/
	static inline var CREATOR_PLAY_ID = Progress.CREATOR_PLAY_ID;
	static inline var RECEIVED_PLAY_ID = Progress.RECEIVED_PLAY_ID;

	/** The map layouts in ID order. **/
	var catalog:Array<LayoutInfo>;

	var menuLayouts:Array<LayoutInfo>;

	var savedLayouts:Map<String, CatalogLayout> = new Map();

	/** Geometry of the active custom deal, also kept if its library entry is removed. **/
	var activeCustomLayout:Null<CatalogLayout> = null;
	var receivedFromEditor = false;
	var layoutImportRequest = 0;
	var pendingLayoutCode:Null<String> = null;
	#if js
	var stopWatchingFragments:Null<Void->Void> = null;
	#end

	/** The Layout creator (its layout lives on while games are played). **/
	var creator:LayoutCreator;

	/** The layout of the last creator test game, so "Play again" / "Retry" / Back reach it. **/
	var creatorPlayLayout:Null<LayoutInfo> = null;

	/** Last pointer position over the window (scene pixels) and whether it is inside; the creator's cursor follows it. **/
	var pointerX:Float = 0;

	var pointerY:Float = 0;
	var pointerInside:Bool = false;

	/** The Shisen-Sho grids (`LayoutInfo.shisenSizes`), the layout menu of that mode. **/
	var shisenLayouts:Array<LayoutInfo>;

	/** The Shisen-Sho with gravity grids (`LayoutInfo.gravitySizes`), the layout menu of that mode. **/
	var gravityLayouts:Array<LayoutInfo>;

	/** Mode whose layouts the HUD's layout menu shows now (null before the HUD is filled). **/
	var hudMode:Null<GameMode> = null;

	/** Last layout played per mode, so switching modes back returns to it. **/
	var lastLayoutByMode:Map<String, LayoutInfo> = new Map();

	var pathLine:PathLine;
	var rules:Map<String, RuleSet>;
	var placesCache:Map<String, Array<Place>> = new Map();
	var gridsCache:Map<String, Array<Place>> = new Map();
	var generatorCache:Map<String, DealGenerator> = new Map();

	var settings:SettingsData;
	var audio:Audio;
	var roomView:RoomView;
	#if js
	var sceneCache:qenomj.render.SoftwareSceneCache;
	#end
	var boardView:BoardView;
	var cameraRig:CameraRig;
	var hud:Hud;
	var dialogs:Dialogs;
	var world:WorldInput;

	/** Two-finger zoom and pan on touch screens (fed from the raw window events). **/
	var pinch:PinchTracker;

	/** Zoom factor per mouse wheel notch. **/
	static inline var WHEEL_ZOOM_STEP:Float = 1.15;

	/**
		Camera drag dead zone on touch screens, in pixels at 1920x1080 (scaled to the screen
		like the mouse one, `CameraRig.deadZoneX/Y`, 5). A finger moves a few pixels during a
		tap, which the mouse dead zone took for a drag: the view turned and the tile was not
		picked. 16 is about 6 dp on a phone and 12 pt on an iPad (Android's touch slop is 8 dp).
	**/
	static inline var TOUCH_DEAD_ZONE:Float = 16;

	/**
		Saves the game after every move, undo and hint, and when the window loses the focus
		(the app goes to the background): web pages and mobile apps are closed without asking,
		so they cannot offer the desktop's "save before exit" prompt.
	**/
	static inline var AUTOSAVE:Bool = #if (js || android || ios) true #else false #end;

	/** The running game (null before the first deal). **/
	var game:Null<Game> = null;

	var phase:AppPhase = Loading;
	var saveWarningPending = false;
	var saveWarningShown = false;

	/** Layout of the running / next game (Godot `Manager.current_layout`). **/
	var currentLayout:LayoutInfo;

	/** Next deal: frames to wait, its layout and seed (null = new random seed). **/
	var pendingFrames:Int = -1;
	/** The active loading step belongs only to this deal. Replacing it cancels all remaining work. **/
	var pendingDeal:Null<Void->Void>;
	var redeals = 0;
	static inline var DEAL_BUDGET_SECONDS = 0.004;

	var pendingSeed:Null<Int64> = null;
	var pendingProgress:Null<SavedProgress> = null;
	/** Incoming challenges and their retries always use the encoded seed. **/
	var dealExactSeed = false;

	/** Difficulty override for the next deal only (debug `game.newDeal`), -1 = settings. **/
	var pendingDifficulty:Int = -1;

	/**
		The difficulty override the running deal was made with (-1 = none). "Retry" reuses it so
		that a debug deal is reproduced; normal deals retry with the settings' difficulty, as
		manager.gd `retry` does with `Manager.difficulty`.
	**/
	var dealDifficultyOverride:Int = -1;

	/** haxe.Timer.stamp() when the running deal started playing (drop-in and intro start). **/
	var playStartStamp:Float = 0;

	/**
		The Full Screen value the open settings window shows (its copy of the data). A change
		of `fullScreen` in the window's callback data against this value means the player
		clicked the Mode selector; any other option click passes the shown value
		unchanged. On html5 the real state can change under the window (Esc leaves the
		browser's full screen), so comparing against `settings.fullScreen`, which follows the
		real state there, would re-request full screen on an unrelated click.
	**/
	var settingsShownFullScreen:Bool = false;

	/**
		True while the current world press started when a dialog was open: it neither turns
		the camera nor selects a tile on release, even if the dialog has gone by then.
	**/
	var pressBlocked:Bool = false;

	/** The startup update check (see `UpdateCheck`; disabled unless `-D updateCheckUrl` or, on hl, `QENOMJ_UPDATE_URL` is set). **/
	var updateCheck:UpdateCheck;

	/** A newer release reported by `updateCheck` and not shown yet (see `showPendingUpdate`). **/
	var pendingUpdate:Null<UpdateInfo> = null;

	/** Whether the update notice was shown this session (it is shown at most once). **/
	var updateShown:Bool = false;

	/**
		Id of the running match in the statistics history (`StatsHistory`): new for every deal,
		kept by a resumed saved game and by Undo on the fail dialog, so a match that ends again
		replaces its record.
	**/
	var matchId:String = "";

	/**
		True after "Close" on the victory / fail dialog: the game has ended (`phase` is `Ended`)
		and the HUD is back over the finished board. Reset when a game ends or a new one starts.
	**/
	var resultClosed:Bool = false;

	/** Matches dealt this session (part of `matchId`). **/
	var matchCounter:Int = 0;

	#if ((debug && sys) || js)
	static inline var PERF_MAX_SAMPLES = 300;
	#if (debug && omjGpuProfile && hlsdl && !ios && !android)
	var timerQuery:h3d.impl.Driver.Query;
	var gpuPending = false;
	var gpuDiscard = false;
	var gpuElapsed = 0.;
	var gpuSamples = 0;
	#end
	var perfEnabled = #if js false #else true #end;
	var perfTotal = 0;
	var perfPeak = 0.;
	var saveCount = 0;
	var saveTotalMs = 0.;
	var saveMaxMs = 0.;
	var perfGenerationMs = 0.;
	var perfBuildMs = 0.;
	var perfRenderMs:Null<Float> = null;
	var perfFirstRender = false;
	var appStartStamp:Float = 0;
	var startupMs:Int = -1;
	var perfLastStamp:Float = 0;
	var perfFrameMs:Array<Float> = [];
	var perfDrawCalls:Array<Int> = [];
	var perfTriangles:Array<Float> = [];
	#end


	/**
		Startup (manager.gd `_ready` + preloader.gd): settings, language, catalog and rules,
		3D scene, HUD, input, random first layout and music, then the first deal behind the
		loading screen.
	**/
	override function init():Void {
		#if (debug && hlsdl && !(android || ios))
		if (Sys.getEnv("QENOMJ_VSYNC") == "0") {
			hxd.Window.getInstance().vsync = false;
			unsynced = true;
		}
		#end
		followDisplayScale = false;
		super.init();
		#if js
		WebViewport.configureRendering();
		#end
		setTitle('Oh Mah Jong ${VERSION}');

		settings = Settings.load();
		#if (js || android || ios)
		LITE = settings.lowGraphics;
		#end
		#if js
		settings.fullScreen = isFullScreen();
		#else
		applyFullScreen(settings.fullScreen);
		#end
		hudContext = createHudContext();
		Lang.set(hudContext, settings.lang);
		Lang.set(uiContext, settings.lang);

		scanLayouts();
		loadSavedLayouts();
		shisenLayouts = LayoutInfo.shisenSizes();
		gravityLayouts = LayoutInfo.gravitySizes();
		rules = RuleSet.parseAll(hxd.Res.load("qenomj/rules/rules.json").toText());

		audio = new Audio();
		audio.setVolumes(settings.sounds, settings.music);
		roomView = new RoomView(s3d, LITE, settings.scene);
		#if js
		var forward = Std.downcast(s3d.renderer, h3d.scene.fwd.Renderer);
		if (WebViewport.software && engine.hasFeature(ShaderModel3) && forward != null)
			sceneCache = new qenomj.render.SoftwareSceneCache(forward);
		#end
		boardView = new BoardView(s3d, TileTheme.OPTIONS[settings.theme].folder, LITE);
		pathLine = new PathLine(s3d);
		cameraRig = new CameraRig(s3d.camera, LITE);
		if (hxd.System.getValue(IsTouch)) {
			cameraRig.deadZoneX = TOUCH_DEAD_ZONE;
			cameraRig.deadZoneY = TOUCH_DEAD_ZONE;
		}
		cameraRig.mode = settings.camera;
		creator = new LayoutCreator(boardView);

		currentLayout = defaultLayoutFor(Mahjong);

		var modeEntries:Array<{id:String, name:String, ?gameOnly:Bool}> = [for (m in MODES) {id: m.id, name: m.name}];
		modeEntries.push({id: CODE_MODE_ID, name: CODE_MODE_NAME});
		modeEntries.push({id: CREATOR_MODE_ID, name: CREATOR_MODE_NAME});
		modeEntries.push({id: COPY_CODE_MODE_ID, name: "Copy game code", gameOnly: true});
		hud = new Hud(this, modeEntries, layoutMenuFor(currentLayout.mode), DESKTOP, layoutHud);
		hudMode = currentLayout.mode;
		hud.setModeName(modeName(currentLayout.mode));
		hudContext.setRoot(hud.root);
		var dialogRoot = new qenesis.uielements.containers.VBox(0, 0, 0, 0, 0, qenesis.uielements.types.Alignment.Stretch);
		dialogRoot.id = "dialogRoot";
		setRoot(dialogRoot);
		layoutHud();
		hud.setMenuVisible(false);
		dialogs = new Dialogs(uiContext);

		world = new WorldInput();
		world.onPress = onWorldPress;
		world.onDrag = onWorldDrag;
		world.onRelease = onWorldRelease;
		world.onKey = onWorldKey;
		world.onSecondaryPress = onWorldSecondaryPress;
		world.onSecondaryDrag = onWorldSecondaryDrag;
		world.onSecondaryEnd = onWorldSecondaryEnd;
		world.onHover = onWorldHover;
		world.onWheel = onWorldWheel;
		pinch = new PinchTracker();
		pinch.onStart = onPinchStart;
		pinch.onPinch = onPinchMove;
		pinch.onEnd = onPinchEnd;
		qenesis.drawing.AtlasManager.onAtlasInvalidated.add(onAtlasReplaced);
		inputRouter.addLayer(world);
		inputRouter.unhandledEventCallback = world.onUnhandled;
		hxd.Window.getInstance().addEventTarget(onCameraPointer);

		updateMusicHud();

		#if (debug && sys)
		registerDebugCommands();
		#end
		#if ((debug && sys) || js)
		appStartStamp = haxe.Timer.stamp();
		perfLastStamp = appStartStamp;
		#end
		#if js
		installWebDebugBridge();
		stopWatchingFragments = LinkShare.watch(fragment -> queueIncomingLayoutCode(
			StringTools.startsWith(fragment, LayoutCode.FRAGMENT_PREFIX) || StringTools.startsWith(fragment, ChallengeCode.FRAGMENT_PREFIX)
				? fragment : null));
		#end

		#if hl
		hxd.Window.getInstance().onClose = () -> !confirmExit(() -> exit());
		#end
		hxd.Window.getInstance().addEventTarget(function(e:hxd.Event) {
			if (e.kind != EFocusLost)
				return;
			CommandKey.release(inputRouter.inputState);
			if (AUTOSAVE)
				autosave();
		});

		onResize();
		#if (hl && (qenesis_android || qenesis_ios))
		queueIncomingLayoutCode(MobileLayoutShare.takeIncomingLink());
		#end
		if (pendingLayoutCode != null && try receiveChallengeCode(pendingLayoutCode) catch (_:haxe.Exception) false)
			pendingLayoutCode = null;
		else
			startSavedGame(Progress.load());

		updateCheck = new UpdateCheck(UpdateCheck.configuredBase(), VERSION);
		updateCheck.start();
	}

	/** Uniform UI scale that fits the 1920x1080 design into the window (Godot stretched non-uniformly). **/
	override function onResize():Void {
		super.onResize();
		if (uiContext != null && s2d != null)
			uiContext.uiScale = UiStyle.designScale(s2d.width, s2d.height);
		if (hudContext != null)
			hudContext.onResize();
		hudSafeArea = null;
		layoutHud();
		if (cameraRig != null && s2d != null)
			cameraRig.setWindow(s2d.width, s2d.height, hudBarShare(s2d.width, s2d.height));
	}


	/**
		The HUD's own UI context. It draws and takes input just below `uiContext`, which holds
		the dialogs, so a dialog stays above the HUD. A context of its own lets the HUD be scaled
		up on phones and tablets without the dialogs, which need the whole 1080-unit design
		height (see `layoutHud`).
	**/
	var hudContext:qenesis.uielements.core.UIContext;

	/** The safe area `layoutHud` uses on android and ios; null asks for a new look. **/
	var hudSafeArea:Null<{left:Float, top:Float, right:Float, bottom:Float}> = null;

	/** Seconds until `update` checks the safe area again (it moves when the system bars do). **/
	var safeAreaTimer:Float = 0;

	static inline var SAFE_AREA_INTERVAL:Float = 0.5;

	/** Room kept right of the bar on android and ios, in HUD units. **/
	static inline var MOBILE_HUD_SLACK:Float = 16;

	/** Largest HUD scale on android and ios, as a multiple of the height scale (`h / 1080`). **/
	static inline var MOBILE_HUD_MAX_FACTOR:Float = 1.6;

	/** About the width of the bar with short names and hidden captions (1614), in HUD units (`hudBarShare`). **/
	static inline var MOBILE_HUD_LEAST_WIDTH:Float = 1600;

	/**
		Least side margin on android and ios, as a share of the window width, for rounded corners
		that the safe area does not report (Android reports the camera cutout, not the corners).
	**/
	static inline var MOBILE_HUD_MIN_SIDE:Float = 0.02;

	function createHudContext():qenesis.uielements.core.UIContext {
		var host = new h2d.Object();
		s2d.addChildAt(host, s2d.getChildIndex(uiContext.layer));
		var ctx = new qenesis.uielements.core.UIContext(s2d, host, "hud");
		ctx.inputState = inputRouter.inputState;
		ctx.blocksLowerInput = false;
		@:privateAccess {
			var layers = inputRouter.layers;
			layers.insert(layers.indexOf(uiContext), ctx);
		}
		#if (debug && sys)
		DebugRuntimeHost.ensureSharedStarted().registry.registerUIContext("hud", ctx);
		#end
		return ctx;
	}

	/**
		Fits the HUD bar (`Hud.fitBar`), scales the HUD and keeps it inside the window's safe
		area. Desktop and html5: the design scale, as the dialogs, and no insets. Android and ios:
		the bar drops only what does not fit at the design scale; then it fills the safe width (at
		most `MOBILE_HUD_MAX_FACTOR` times the height scale). An open menu hangs below the bar, so
		it changes neither the scale nor what the bar shows. Both sides are inset by the larger of
		the two side insets, so the bar stays centred when the device turns over and the cutout
		changes sides. The top inset is not applied: the app runs in landscape, where cutouts sit
		on the left or right edge, and Android reports the hidden status bar's height there. The
		HUD calls this before each of its layouts; applies only what changed.
	**/
	function layoutHud():Void {
		if (hudContext == null || hud == null || s2d == null || s2d.width <= 0 || s2d.height <= 0)
			return;
		var w:Float = s2d.width;
		var h:Float = s2d.height;
		var base = UiStyle.designScale(w, h);
		var scale = base;
		var side = 0.0;
		var top = 0.0;
		var bottom = 0.0;
		#if (android || ios)
		if (hudSafeArea == null)
			hudSafeArea = safeInsets();
		var safe = hudSafeArea;
		side = Math.max(Math.max(safe.left, safe.right), w * MOBILE_HUD_MIN_SIDE);
		bottom = safe.bottom;
		hud.fitBar((w - 2 * side) / base);
		var fit = (w - 2 * side) / (hud.barWidth() + MOBILE_HUD_SLACK);
		scale = Math.min(fit, h / UiStyle.DESIGN_HEIGHT * MOBILE_HUD_MAX_FACTOR);
		#else
		hud.fitBar(w / base);
		#end
		if (hudContext.uiScale != scale)
			hudContext.uiScale = scale;
		hud.setInsets(side / scale, top / scale, side / scale, bottom / scale);
	}

	/**
		The largest share of the window's height that the HUD bar covers in a `w` x `h` window.
		It does not follow the bar's real scale: on android and ios that changes with the shown
		names, and the board must not move with it.
	**/
	static function hudBarShare(w:Float, h:Float):Float {
		if (h <= 0)
			return 0;
		var scale = UiStyle.designScale(w, h);
		#if (android || ios)
		scale = Math.max(scale, Math.min(w * (1 - 2 * MOBILE_HUD_MIN_SIDE) / MOBILE_HUD_LEAST_WIDTH, h / UiStyle.DESIGN_HEIGHT * MOBILE_HUD_MAX_FACTOR));
		#end
		return Hud.BAR_HEIGHT * scale / h;
	}

	/**
		The window's safe-area insets in scene pixels (`sdl.Window.getSafeArea`, converted from
		window coordinates); zeros when the SDL runtime cannot tell.
	**/
	function safeInsets():{left:Float, top:Float, right:Float, bottom:Float} {
		var r = {left: 0.0, top: 0.0, right: 0.0, bottom: 0.0};
		#if hlsdl
		var win:sdl.Window = @:privateAccess hxd.Window.getInstance().window;
		if (win == null)
			return r;
		var area = win.getSafeArea();
		var ww = win.width;
		var wh = win.height;
		if (area == null || ww <= 0 || wh <= 0)
			return r;
		var kx = s2d.width / ww;
		var ky = s2d.height / wh;
		r.left = Math.max(0, area.x * kx);
		r.top = Math.max(0, area.y * ky);
		r.right = Math.max(0, (ww - area.x - area.width) * kx);
		r.bottom = Math.max(0, (wh - area.y - area.height) * ky);
		#end
		return r;
	}


	/** Resumes the game of `progress`, or starts a new one when there is none or its layout is gone. **/
	function startSavedGame(progress:Null<SavedProgress>):Void {
		var savedLayout = progress != null ? layoutByHash(progress.layout, progress.layoutSignature != null) : null;
		if (savedLayout != null && !Progress.matchesLayout(progress, savedLayout, placesFor(savedLayout),
			RuleSet.forLayout(rules, savedLayout, progress.difficulty)))
			savedLayout = null;
		if (savedLayout != null)
			startNewGame(savedLayout, Seed.parse(progress.seed), progress);
		else
			startNewGame(currentLayout, null);
	}

	/**
		Starts a new game on `layout` (manager.gd `restart`): closes dialogs, shows the loading
		screen, clears the board and deals `LOADING_FRAMES` frames later. `seed` null means a
		new random seed (`Seed`: 0 … 4294967295); `retry` passes the current seed.
		Called from the victory / fail buttons too: there `closeAll` removes the already
		hidden dialog at once (its `onClosed` does not run), which is fine because the loading
		screen blocks input from now on, as manager.gd `restart` showed it on the click.
		`closeAll` and `showLoading` also drop a pending `startPlaying` of the previous deal.
	**/
	function startNewGame(layout:LayoutInfo, seed:Null<Int64>, ?progress:SavedProgress, exactSeed = false):Void {
		leaveCreator();
		phase = Loading;
		saveWarningPending = saveWarningShown = false;
		resultClosed = false;
		world.cancel();
		dialogs.closeAll();
		dialogs.showLoading();
		hud.closeMenus();
		hud.setMenuVisible(false);
		boardView.clear();
		pathLine.clear();
		cameraRig.resetView();
		if (activeCustomLayout == null || activeCustomLayout.info != layout)
			activeCustomLayout = savedLayouts.get(layout.id);
		currentLayout = layout;
		if (layout.id != CREATOR_PLAY_ID && layout.id != RECEIVED_PLAY_ID)
			lastLayoutByMode.set(Std.string(layout.mode), layout);
		showModeInHud(layout.mode);
		pendingSeed = seed;
		pendingProgress = progress;
		dealExactSeed = exactSeed;
		pendingDeal = null;
		redeals = 0;
		#if ((debug && sys) || js)
		perfGenerationMs = perfBuildMs = 0.;
		perfRenderMs = null;
		perfFirstRender = false;
		#end
		pendingFrames = LOADING_FRAMES;
	}

	/**
		Deals the pending game (field.gd `_ready` + `_create_playfield`): generates the deal,
		builds the board behind the loading screen and asks for the screen to be hidden;
		`startPlaying` (the field.gd `_process` start branch) runs when it is gone, at least
		`Dialogs.LOADING_MIN_TIME` after `startNewGame` showed it. No extra delay is passed:
		Godot's `start_delay` truncated to 0 (bug #7 kept, see the class doc).
	**/
	function dealNow():Void {
		pendingFrames = -1;
		var layout = currentLayout;
		var seed = pendingSeed != null ? pendingSeed : Seed.random();
		pendingSeed = null;
		var progress = pendingProgress;
		pendingProgress = null;
		dealDifficultyOverride = progress != null ? progress.difficulty : pendingDifficulty;
		var difficulty = dealDifficultyOverride >= 0 ? dealDifficultyOverride : settings.difficulty;
		pendingDifficulty = -1;

		var places = placesFor(layout);
		var gen:Null<DealGenerator> = null;
		if (layout.mode == Mahjong) {
			if (activeCustomLayout != null) {
				gen = new DealGenerator(places);
			} else {
				gen = generatorCache.get(layout.id);
				if (gen == null) {
					gen = new DealGenerator(places);
					generatorCache.set(layout.id, gen);
				}
			}
		}
		var ruleSet = RuleSet.forLayout(rules, layout, difficulty);
		if (layout.mode.isShisen()) {
			game = null;
			layout.resetGrid(places);
			var advance = new ShisenDealer(places, layout.cols(), layout.rows(), layout.mode == ShisenGravity)
				.begin(ruleSet, seed, difficulty);
			pendingDeal = function() {
				var start = haxe.Timer.stamp();
				var prepared = advance(start + DEAL_BUDGET_SECONDS);
				#if ((debug && sys) || js)
				if (perfEnabled)
					perfGenerationMs += (haxe.Timer.stamp() - start) * 1000;
				#end
				if (prepared != null)
					pendingDeal = () -> finishDeal(places, ruleSet, difficulty, seed, progress, null, prepared);
			};
		} else
			finishDeal(places, ruleSet, difficulty, seed, progress, gen);
	}

	function finishDeal(places:Array<Place>, ruleSet:RuleSet, difficulty:Int, seed:Int64, progress:Null<SavedProgress>,
			gen:Null<DealGenerator>, ?prepared:DealResult):Void {
		pendingDeal = null;
		var layout = currentLayout;
		#if ((debug && sys) || js)
		var start = perfEnabled ? haxe.Timer.stamp() : 0.;
		#end
		game = new Game(layout, places, ruleSet, difficulty, seed, gen, prepared);
		#if ((debug && sys) || js)
		if (perfEnabled)
			perfGenerationMs += (haxe.Timer.stamp() - start) * 1000;
		#end
		cameraRig.setBoard(places, layout.w, layout.h);
		if (progress != null && !game.replayMoves(progress.moves)) {
			startNewGame(layout, null);
			return;
		}
		if (progress != null)
			Progress.restoreStats(game, progress);
		if (!dealExactSeed && progress == null && game.state == Failed && places.length > 1 && redeals < MAX_REDEALS) {
			redeals++;
			pendingSeed = Seed.next(seed);
			pendingDifficulty = dealDifficultyOverride;
			pendingFrames = 0;
			return;
		}
		matchId = progress != null && progress.matchId != null ? progress.matchId : newMatchId(seed);

		#if ((debug && sys) || js)
		if (perfEnabled)
			start = haxe.Timer.stamp();
		#end
		boardView.build(game.places, layout.w, layout.h);
		#if ((debug && sys) || js)
		if (perfEnabled) {
			perfBuildMs = (haxe.Timer.stamp() - start) * 1000;
			perfFirstRender = true;
		}
		#end
		hud.setLayoutName(layout.name, activeCustomLayout == null);
		updateCounters();

		dialogs.hideLoading(startPlaying);
	}

	/**
		The loading screen is gone (field.gd `_process` start branch: `gui.menu.visible = true`,
		`Manager.hide_loading()`, start sound, `animation_player.play("Start")`): shows the HUD,
		starts play, drops the tiles in, plays the start sound, starts the music if needed
		and plays the camera intro. The drop-in starts here, not in `dealNow`, so that it is not spent
		behind the loading screen (Godot's tiles started animating only once the busy deal
		frame was over, i.e. when the screen went).
	**/
	function startPlaying():Void {
		if (game == null || phase != Loading)
			return;
		boardView.playDropIn();
		playStartStamp = haxe.Timer.stamp();
		hud.setMenuVisible(true);
		phase = Playing;
		audio.sfx("start");
		audio.startMusic();
		updateMusicHud();
		cameraRig.reset();
		cameraRig.playIntro(null, ScenePreset.OPTIONS[settings.scene].backdrop == NewYearsEve);

		if (game.state == Failed)
			endGame();
	}

	/**
		Places of a layout: decoded Mahjong geometry, or a grid built on demand for Shisen-Sho.
	**/
	function placesFor(layout:LayoutInfo):Array<Place> {
		if (activeCustomLayout != null && activeCustomLayout.info == layout)
			return activeCustomLayout.places;
		if (!layout.mode.isShisen()) {
			var saved = savedLayouts.get(layout.id);
			if (saved != null)
				return saved.places;
			var places = placesCache.get(layout.id);
			if (places == null)
				throw 'Missing geometry for Mahjong layout ${layout.id}';
			return places;
		}
		var places = gridsCache.get(layout.id);
		if (places == null) {
			places = layout.gridPlaces();
			gridsCache.set(layout.id, places);
		}
		return places;
	}

	/** A fresh statistics id for a match on `seed`: the time, the seed and a session counter. **/
	function newMatchId(seed:Int64):String {
		matchCounter++;
		return Int64.toStr(Int64.fromFloat(Date.now().getTime())) + "-" + Int64.toStr(seed) + "-" + matchCounter;
	}


	/**
		A tile was clicked (tile.gd `_input_event` → field.gd `select`): applies the outcome
		to the views, sounds and counters, and opens the victory / fail dialog when the game
		ended. Used by real clicks and by the debug commands, so both refuse while a dialog
		(settings included) is open.
		@return the outcome (Ignored when no game is being played or a dialog is open).
	**/
	function selectTile(index:Int):SelectOutcome {
		if (game == null || phase != Playing || dialogs.isOpen)
			return Ignored;
		var outcome = game.select(index);
		switch (outcome) {
			case Ignored:
			case Selected(i):
				boardView.setSelected(i, true);
				audio.sfx("select");
			case Reselected(prev, i):
				boardView.setSelected(prev, false);
				boardView.setSelected(i, true);
				audio.sfx("select");
			case Removed(a, b):
				boardView.setSelected(a, false);
				boardView.playRemove(a, b);
				var path = game.lastRemovalPath;
				if (path != null)
					pathLine.show(path, currentLayout.w, currentLayout.h, game.lastRemovalLayers[0], game.lastRemovalLayers[1]);
				if (game.mode == ShisenGravity)
					boardView.syncPositions(game.places, currentLayout.w, currentLayout.h, BoardView.REMOVE_DELAY);
				audio.sfx("tiles_removed");
				updateCounters();
				if (game.state != Won)
					autosave();
				if (game.state != Playing)
					endGame();
		}
		return outcome;
	}

	/**
		Victory or failure (playscreen.gd `victory_window` / `fail_window`): hides the HUD,
		stops the music, plays the sound and shows the dialog.
	**/
	function endGame():Void {
		phase = Ended;
		resultClosed = false;
		world.cancel();
		hud.setMenuVisible(false);
		audio.stopMusic();
		updateMusicHud();
		var info = matchInfo();
		recordMatch(info);
		if (game.state == Won) {
			Progress.clearSolved(game);
			audio.sfx("you_win");
		} else {
			audio.sfx("you_lose");
		}
		showResult(info);
	}

	/**
		The victory / fail dialog of the ended match, as `endGame` opens it and as a click on
		the board brings it back after Close (`reopenResult`).
	**/
	function showResult(info:MatchInfo):Void {
		var fromEditor = currentLayout.id == CREATOR_PLAY_ID || (currentLayout.id == RECEIVED_PLAY_ID && receivedFromEditor);
		var onBack = fromEditor ? () -> enterCreator() : null;
		var onStats = function() showMatchStats(info);
		if (game.state == Won) {
			dialogs.showVictory(info, onStats, closeResult, function() {
				startNewGame(currentLayout, null);
			}, resultDialogGone, onBack);
		} else {
			var onUndo = game.board.removedPairCount > 0 ? undoFromFail : null;
			dialogs.showFail(info, onStats, closeResult, onUndo, function() {
				pendingDifficulty = dealDifficultyOverride;
				startNewGame(currentLayout, game.seed, null, dealExactSeed);
			}, function() {
				startNewGame(currentLayout, null);
			}, resultDialogGone, onBack);
		}
	}

	/**
		Victory / fail "Close" (on the click): the finished board stays, and the HUD comes back
		from `resultDialogGone` once the hidden modal is removed, so the player can pick another
		mode or layout, open Settings or the statistics window. Nothing the dialog offered is
		lost: a click on the board brings the dialog back (`reopenResult`), and after a failure
		Undo continues the match (`undoClosedFail`). Hint stays refused (`phase` is still
		`Ended`).
	**/
	function closeResult():Void {
		resultClosed = true;
		world.cancel();
	}

	/**
		The hidden victory / fail modal is gone (DIALOG_FREE_DELAY after a click). Reached after
		Close and after the fail dialog's Undo (Play again / Retry / Try another seed remove it
		through closeAll). The HUD comes back now that nothing blocks input (see the class doc).
	**/
	function resultDialogGone():Void {
		if (hudPhase() && !dialogs.isOpen)
			hud.setMenuVisible(true);
	}

	/**
		A click on the finished board after Close: the victory / fail dialog comes back with all
		its buttons, so closing it to look at the board or the statistics never costs the
		player Undo, Retry or Try another seed. The match is not recorded again.
	**/
	function reopenResult():Void {
		if (game == null || phase != Ended || !resultClosed || dialogs.isOpen)
			return;
		resultClosed = false;
		world.cancel();
		hud.closeMenus();
		hud.setMenuVisible(false);
		showResult(matchInfo());
	}

	/**
		Undo (HUD button, Ctrl+Z) over a failed board whose dialog was closed: continues the match
		as the fail dialog's Undo does (`undoFromFail`). The HUD is already shown.
		@return false (nothing done) unless the game failed, its dialog was closed and a pair can
		be undone.
	**/
	function undoClosedFail():Bool {
		if (game == null || phase != Ended || !resultClosed || dialogs.isOpen || game.state != Failed || game.board.removedPairCount == 0)
			return false;
		resultClosed = false;
		undoFromFail();
		return true;
	}

	/** The finished (or running) match as the result and statistics popups show it. **/
	function matchInfo():MatchInfo {
		return {
			won: game.state == Won,
			modeName: modeName(game.mode),
			layoutName: currentLayout.name,
			difficulty: game.difficulty,
			tilesRemoved: game.tilesRemoved,
			total: game.total,
			moves: game.stats.moves,
			hints: game.stats.hints,
			undos: game.stats.undos,
			playSeconds: game.stats.playSeconds,
			seed: Int64.toStr(game.seed),
			code: gameCode()
		};
	}

	/** The game code of this deal. A layout made by a player has to be on the device that reads it. **/
	function gameCode():Null<String> {
		if (game == null || currentLayout == null)
			return null;
		return GameCode.encode({
			mode: currentLayout.mode,
			difficulty: game.difficulty,
			layout: GameCode.layoutKey(currentLayout),
			seed: game.seed
		});
	}

	/**
		Mode menu "Start from code...": the code dialog over the board (or the creator), the HUD
		hidden while it is up. A valid code starts its game (`startFromCode`).
	**/
	function openCodeEntry(fromLibrary = false):Void {
		if (!hudPhase() || (!fromLibrary && dialogs.isOpen))
			return;
		prepareLayoutDialog();
		dialogs.showGameCode(function(text) {
			try {
				if (receiveChallengeCode(text) || receiveLayoutCode(text))
					return null;
			} catch (error:haxe.Exception) {
				return format("Could not open the link or code. (0)", [Lang.reason(error.message, UNREADABLE_LAYOUT)]);
			}
			return startFromCode(text);
		}, resultDialogGone);
	}

	/**
		Starts the game of a typed code: its layout, mode and seed, at its difficulty for this
		deal and its Retry (the settings are not changed). Returns null when the game starts,
		or the translated reason it cannot.
	**/
	function startFromCode(text:String):Null<String> {
		var data = GameCode.decode(text);
		if (data == null)
			return Lang.tr("This is not a game code. Check it and try again.");
		var layout = layoutForCode(data.mode, data.layout);
		if (layout == null)
			return Lang.tr("This layout is not on this device. Save it from its layout code first.");
		pendingDifficulty = data.difficulty;
		startNewGame(layout, data.seed);
		return null;
	}

	/** Starts the embedded deal without installing a layout or changing difficulty settings. **/
	function receiveChallengeCode(text:String):Bool {
		var challenge = ChallengeCode.decode(text, rules);
		if (challenge == null)
			return false;
		var layout = challenge.layout;
		layout.info.id = RECEIVED_PLAY_ID;
		receivedFromEditor = phase == Creating;
		activeCustomLayout = layout;
		pendingDifficulty = challenge.difficulty;
		startNewGame(layout.info, challenge.seed, null, true);
		return true;
	}

	/** Copies the short code of this deal and reports the translated outcome. **/
	function copyGameCode(done:String->Void):Void {
		var code = gameCode();
		if (code == null) {
			done(Lang.tr("The code could not be copied."));
			return;
		}
		Clipboard.copy(code, ok -> done(ok ? format("The code (0) was copied.", [code]) : Lang.tr("The code could not be copied.")));
	}

	/** Copies the board of this game, a layout made by a player, as a self-contained layout code. **/
	function copyLayoutCode(done:String->Void):Void {
		var text = try {
			var info = currentLayout.clone();
			info.id = "";
			LayoutCode.encode(LayoutCodec.encode(info, placesFor(currentLayout)));
		} catch (error:haxe.Exception) {
			done(format("The layout could not be shared. (0)", [Lang.reason(error.message)]));
			return;
		};
		Clipboard.copy(text, ok -> done(Lang.tr(ok ? "Layout code copied." : "The code could not be copied.")));
	}

	/** Whether the current layout was made by a player: from My Layouts, received or a creator test game. **/
	function isPlayerLayout():Bool {
		return activeCustomLayout != null || currentLayout.id == CREATOR_PLAY_ID;
	}

	/**
		The layout a code names (`GameCode.layoutKey`): the first layout of the mode (a grid, or a
		Mahjong map in catalog order) whose content id has the key. After the bundled maps come
		My Layouts, then the received board or creator draft played last.
	**/
	function layoutForCode(mode:GameMode, key:Int):Null<LayoutInfo> {
		var list = switch (mode) {
			case Mahjong: catalog;
			case ShisenSho: shisenLayouts;
			case ShisenGravity: gravityLayouts;
		};
		for (l in list)
			if (GameCode.layoutKey(l) == key)
				return l;
		if (mode != Mahjong)
			return null;
		for (l in savedLayouts)
			if (GameCode.layoutKey(l.info) == key && l.places.length > 0 && l.places.length % 2 == 0)
				return l.info;
		if (activeCustomLayout != null && GameCode.layoutKey(activeCustomLayout.info) == key)
			return activeCustomLayout.info;
		if (creatorPlayLayout != null && GameCode.layoutKey(creatorPlayLayout) == key)
			return creatorPlayLayout;
		return null;
	}

	/**
		Adds the ended match to the statistics history, replacing its record when it ended
		before (Undo on the fail dialog continues the same match). Layout creator test games
		are not recorded.
	**/
	function recordMatch(info:MatchInfo):Void {
		if (currentLayout.id == CREATOR_PLAY_ID || currentLayout.id == RECEIVED_PLAY_ID)
			return;
		StatsHistory.record({
			id: matchId,
			ended: Date.now().getTime(),
			mode: Std.string(game.mode),
			layout: currentLayout.hash,
			layoutName: info.layoutName,
			difficulty: info.difficulty,
			won: info.won,
			tilesRemoved: info.tilesRemoved,
			total: info.total,
			moves: info.moves,
			hints: info.hints,
			undos: info.undos,
			playSeconds: info.playSeconds,
			seed: info.seed
		});
	}

	/** Victory / fail "Statistics": the match statistics popup over the result dialog. **/
	function showMatchStats(info:MatchInfo):Void {
		if (phase != Ended || dialogs.isMatchStatsOpen)
			return;
		dialogs.showMatchStats(info, panel -> screenshot(panel, "match"), copyGameCode, isPlayerLayout() ? copyLayoutCode : null);
	}

	/**
		HudListener: the Statistics button. Opens the statistics window on the current mode
		(while playing, or over a finished board whose result was closed, with no dialog open);
		the HUD comes back when it is closed.
	**/
	public function onStats():Void {
		if (!(phase == Playing || (phase == Ended && resultClosed)) || dialogs.isOpen)
			return;
		world.cancel();
		hud.closeMenus();
		hud.setMenuVisible(false);
		var modes = [
			for (m in MODES)
				{
					id: m.id,
					name: m.name,
					mode: Std.string(m.mode),
					layoutOrder: [for (l in layoutsOf(m.mode)) l.hash]
				}
		];
		dialogs.showHistory(StatsHistory.load(), modes, Std.string(currentLayout.mode), panel -> screenshot(panel, "stats"), function() {
			if (hudPhase() && !dialogs.isOpen)
				hud.setMenuVisible(true);
		});
	}

	/**
		Saves a PNG of `panel` as the player sees it (docs/ui/match-statistics.md): renders one
		frame into the window's back buffer, reads it (`h3d.Engine.captureMainBuffer`, as
		`game.captureFrame` does; that frame is never presented), crops it to the panel and
		stores it through `Screenshot.save` (on iOS and Android: opens the share sheet for it).
		@param kind file name part ("match" or "stats").
		@return the translated outcome for the panel's status line.
	**/
	function screenshot(panel:qenesis.uielements.core.UIElement, kind:String):String {
		if (!Screenshot.available)
			return Lang.tr("Screenshots need the desktop or the web version of the game.");
		try {
			var pixels = captureFrame();
			var m = kind == "match" ? MATCH_SHOT_MARGIN : 0.;
			var a = panel.localToGlobal(new h2d.col.Point(-m, -m));
			var b = panel.localToGlobal(new h2d.col.Point(panel.elementWidth + m, panel.elementHeight + m * 2));
			var kx = s2d.width > 0 ? pixels.width / s2d.width : 1.0;
			var ky = s2d.height > 0 ? pixels.height / s2d.height : 1.0;
			var x0 = Math.floor(Math.min(a.x, b.x) * kx);
			var y0 = Math.floor(Math.min(a.y, b.y) * ky);
			var x1 = Math.ceil(Math.max(a.x, b.x) * kx);
			var y1 = Math.ceil(Math.max(a.y, b.y) * ky);
			var cropped = Screenshot.crop(pixels, x0, y0, x1 - x0, y1 - y0);
			pixels.dispose();
			if (cropped == null)
				return format("The screenshot was not saved: (0)", ["empty area"]);
			if (kind == "match") {
				var board = renderStartBoard(Math.round(cropped.height * BOARD_SHOT_ASPECT), cropped.height);
				if (board != null) {
					var both = Screenshot.sideBySide(board, cropped, BOARD_SHOT_BACKGROUND);
					board.dispose();
					cropped.dispose();
					cropped = both;
				}
			}
			var result = Screenshot.save(cropped.toPNG(), Screenshot.fileName(kind));
			cropped.dispose();
			if (!result.ok)
				return format(Screenshot.SHARES ? "The screenshot was not shared: (0)" : "The screenshot was not saved: (0)", [result.error ?? ""]);
			if (Screenshot.SHARES)
				return Lang.tr("Choose where to share the screenshot.");
			return format(#if js "Downloaded (0)." #else "Saved to (0)." #end, [Screenshot.displayPath(result.path)]);
		} catch (e:Dynamic) {
			return format("The screenshot was not saved: (0)", [Std.string(e)]);
		}
	}

	/**
		Whether the player can be playing: the game window has the focus (hl), or the page is
		visible and focused (html5). On html5 `hxd.Window.isFocused` follows the canvas's own
		DOM focus, which a tap never gives (the touch handlers cancel it) and a page shows
		before the first click, so the page's focus is used instead.
	**/
	function windowActive():Bool {
		#if js
		var doc = js.Browser.document;
		return !doc.hidden && doc.hasFocus();
		#else
		return hxd.Window.getInstance().isFocused;
		#end
	}

	/** Renders a full frame (3D and UI) into the back buffer and reads it, top row first. **/
	function captureFrame():hxd.Pixels {
		#if ios
		return captureOffscreen();
		#else
		if (!engine.begin())
			throw "unable to begin rendering";
		var pixels:hxd.Pixels = null;
		try {
			render(engine);
			pixels = engine.captureMainBuffer();
		} catch (e:Dynamic) {
			trace('Back-buffer capture failed, rendering offscreen: $e');
		}
		engine.end();
		return pixels != null ? pixels : captureOffscreen();
		#end
	}

	/**
		Panel background kept around the title and values of the match statistics in a
		screenshot, in UI pixels (the panel's padding is 20, its border 8); twice as much below
		the values, where the panel goes on.
	**/
	static inline var MATCH_SHOT_MARGIN:Float = 12;

	/** Width / height of the starting board beside the match statistics in a screenshot. **/
	static inline var BOARD_SHOT_ASPECT:Float = 1.4;

	/** Background of the match screenshot behind the parts the board and panel leave (0xRRGGBB). **/
	static inline var BOARD_SHOT_BACKGROUND:Int = 0x3B342C;

	/** Camera tilt from straight down for the starting board, degrees (towards the player's side). **/
	static inline var BOARD_SHOT_TILT:Float = 28;

	/** Vertical field of view for the starting board, degrees: narrow, so the board looks flat. **/
	static inline var BOARD_SHOT_FOV:Float = 35;

	/** Free space around the board in the starting board image (1 = the board touches the edges). **/
	static inline var BOARD_SHOT_MARGIN:Float = 1.06;

	/**
		The places of the current deal as it was dealt: a copy, so that the live game keeps its own.
		Copying clears removal flags. Gravity also needs the original grid rows restored.
	**/
	function startPlaces(current:Game):Array<Place> {
		function copy(places:Array<Place>):Array<Place> {
			return [
				for (p in places) {
					var q = new Place(p.r, p.c, p.l, p.tile);
					q.index = p.index;
					q;
				}
			];
		}
		// Gravity only changes the rows. Tile faces and place indices survive every move.
		var initial = copy(current.places);
		if (current.mode == ShisenGravity)
			current.layout.resetGrid(initial);
		return initial;
	}

	/**
		The current deal's starting board, `w` x `h`, framed from above, for the match screenshot.
		The live board view is built from the starting places for one offscreen 3D frame (at twice
		the size, then halved for smooth edges) and built back from the game's places afterwards;
		the camera pose is restored. Null when there is no deal or nothing to show.
	**/
	function renderStartBoard(w:Int, h:Int):Null<hxd.Pixels> {
		var current = game;
		if (current == null || w <= 0 || h <= 0)
			return null;
		var layout = current.layout;
		var cam = s3d.camera;
		var savedPos = cam.pos.clone(), savedTarget = cam.target.clone(), savedUp = cam.up.clone();
		var savedFov = cam.fovY;
		var tex:h3d.mat.Texture = null;
		var depth:h3d.mat.Texture = null;
		var pixels:hxd.Pixels = null;
		var began = false;
		try {
			boardView.build(startPlaces(current), layout.w, layout.h);
			boardView.syncBatches();
			var bounds = boardView.restBounds();
			if (bounds != null) {
				frameBoard(cam, bounds, w / h);
				tex = new h3d.mat.Texture(w * 2, h * 2, [Target]);
				depth = new h3d.mat.Texture(w * 2, h * 2, [Target], Depth24Stencil8);
				tex.depthBuffer = depth;
				began = engine.begin();
				if (began) {
					engine.pushTarget(tex);
					engine.clear(BOARD_SHOT_BACKGROUND | 0xFF000000, 1, 0);
					s3d.render(engine);
					engine.popTarget();
					engine.end();
					began = false;
					var big = tex.capturePixels();
					pixels = Screenshot.halve(big);
					big.dispose();
				}
			}
		} catch (e:Dynamic) {
			if (began)
				engine.end();
			trace('Starting board render failed: $e');
			pixels = null;
		}
		if (tex != null)
			tex.dispose();
		if (depth != null)
			depth.dispose();
		cam.pos.load(savedPos);
		cam.target.load(savedTarget);
		cam.up.load(savedUp);
		cam.fovY = savedFov;
		cam.update();
		boardView.build(current.places, layout.w, layout.h);
		if (current.selected != null)
			boardView.setSelected(current.selected.index, true);
		return pixels;
	}

	/**
		Points `cam` at `bounds` from above, tilted by `BOARD_SHOT_TILT` towards the player's side
		(negative y), and moves it back until every corner of the bounds is in view for `aspect`.
	**/
	static function frameBoard(cam:h3d.Camera, bounds:h3d.col.Bounds, aspect:Float):Void {
		var tilt = BOARD_SHOT_TILT * Math.PI / 180;
		var bx = 0., by = -Math.sin(tilt), bz = Math.cos(tilt);
		var rx = 1., ry = 0., rz = 0.;
		var ux = by * rz - bz * ry, uy = bz * rx - bx * rz, uz = bx * ry - by * rx;
		var cx = (bounds.xMin + bounds.xMax) / 2, cy = (bounds.yMin + bounds.yMax) / 2, cz = (bounds.zMin + bounds.zMax) / 2;
		var tanY = Math.tan(BOARD_SHOT_FOV * Math.PI / 360);
		var tanX = tanY * aspect;
		var dist = 0.;
		for (i in 0...8) {
			var px = ((i & 1) == 0 ? bounds.xMin : bounds.xMax) - cx;
			var py = ((i & 2) == 0 ? bounds.yMin : bounds.yMax) - cy;
			var pz = ((i & 4) == 0 ? bounds.zMin : bounds.zMax) - cz;
			var along = px * bx + py * by + pz * bz;
			var side = Math.abs(px * rx + py * ry + pz * rz);
			var high = Math.abs(px * ux + py * uy + pz * uz);
			dist = Math.max(dist, along + side * BOARD_SHOT_MARGIN / tanX);
			dist = Math.max(dist, along + high * BOARD_SHOT_MARGIN / tanY);
		}
		cam.fovY = BOARD_SHOT_FOV;
		cam.target.set(cx, cy, cz);
		cam.pos.set(cx + bx * dist, cy + by * dist, cz + bz * dist);
		cam.up.set(ux, uy, uz);
	}

	/**
		Renders a full frame into a single-sampled texture of the window's size and reads it, for
		when the back buffer cannot be read. Without multisampling, edges are not smoothed.
	**/
	function captureOffscreen():hxd.Pixels {
		var tex = new h3d.mat.Texture(engine.width, engine.height, [Target]);
		tex.depthBuffer = h3d.mat.Texture.getDefaultDepth();
		if (!engine.begin()) {
			tex.dispose();
			throw "unable to begin rendering";
		}
		var bg = engine.backgroundColor | 0xFF000000;
		engine.pushTarget(tex);
		engine.clear(bg, 1, 0);
		try {
			render(engine);
		} catch (e:Dynamic) {
			engine.popTarget();
			engine.end();
			tex.dispose();
			throw e;
		}
		engine.popTarget();
		engine.end();
		try {
			var pixels = tex.capturePixels();
			tex.dispose();
			return pixels;
		} catch (e:Dynamic) {
			tex.dispose();
			throw e;
		}
	}

	/**
		Fail dialog "Undo" (playscreen.gd `_on_UndoButton_pressed`): back to the game with the
		last pair restored and the music restarted if enabled (see the class
		doc), on the click. The HUD is shown by the fail dialog's `onClosed` once its invisible
		modal stops blocking input (Godot showed it at once behind its still-blocking root).
		If nothing could be undone the fail dialog is shown again, so the game never stays
		failed without a dialog.
	**/
	function undoFromFail():Void {
		phase = Playing;
		if (undo()) {
			audio.startMusic();
			updateMusicHud();
		} else {
			endGame();
		}
	}

	/**
		Undo (field.gd `undo` with bug #3 fixed): restores the last pair on the board, clears
		the selection highlight, plays the undo sound and updates the counters.
		@return false when there was nothing to undo.
	**/
	function undo():Bool {
		if (game == null || phase != Playing)
			return false;
		var previous = game.selected;
		var pair = game.undo();
		if (pair == null)
			return false;
		if (previous != null)
			boardView.setSelected(previous.index, false);
		pathLine.clear();
		if (game.mode == ShisenGravity)
			boardView.syncPositions(game.places, currentLayout.w, currentLayout.h);
		boardView.restore(pair[0], pair[1]);
		audio.sfx("undo");
		updateCounters();
		autosave();
		return true;
	}

	/**
		Hint (playscreen.gd `_on_HintButton_pressed`): flashes a matching free pair.
		@return the pair, or [] when none exists.
	**/
	function hint():Array<Int> {
		if (game == null || phase != Playing)
			return [];
		var pair = game.hint();
		if (pair.length == 2)
			boardView.flash(pair[0], pair[1], game.selected != null ? game.selected.index : -1);
		autosave();
		return pair;
	}

	function updateCounters():Void {
		if (game != null)
			hud.setCounters(game.tilesRemoved, game.total, game.possibleMoves);
	}


	/** HudListener: Hint button. **/
	public function onHint():Void {
		hint();
	}

	/** HudListener: Undo button (the game's, or the creator's while it is shown). **/
	public function onUndo():Void {
		if (phase == Creating)
			creatorUndo();
		else if (!undoClosedFail())
			undo();
	}

	/** Whether the HUD bar belongs on screen once no dialog is open: during play and in the creator. **/
	inline function hudPhase():Bool {
		return phase == Playing || phase == Creating || (phase == Ended && resultClosed);
	}

	#if (hl && (qenesis_android || qenesis_ios))
	/** Prepares persistent layout storage before loading assets. */
	override function loadAssets(onLoaded:Void->Void):Void {
		if (userDataDirectory == null)
			userDataDirectory = LayoutLibrary.prepareStorage();
		super.loadAssets(onLoaded);
	}
	#end


	/**
		Loads the catalog and its geometry from the resource folder.
	**/
	function scanLayouts():Void {
		catalog = [];
		for (layout in LayoutStore.readAll()) {
			catalog.push(layout.info);
			placesCache.set(layout.info.id, layout.places);
		}
		menuLayouts = LayoutInfo.menu(catalog);
		Lang.setLayoutNames(catalog);
	}

	/** Reads the boards of My Layouts from the saves. **/
	function loadSavedLayouts():Void {
		savedLayouts = new Map();
		for (layout in LayoutLibrary.readAll())
			savedLayouts.set(layout.info.id, layout);
	}

	/**
		Shows the Layout creator (Mode menu "Layout creator", or "Back to editor" after a test
		game): ends the game without a dialog, shows the layout being made with its grid and the
		creator's HUD bar, and holds the camera still under the pointer (camera mode Off; a
		left drag still turns it). The music keeps playing.
	**/
	function enterCreator():Void {
		world.cancel();
		dialogs.closeAll();
		hud.closeMenus();
		pendingFrames = -1;
		pendingDeal = null;
		pendingProgress = null;
		game = null;
		phase = Creating;
		resultClosed = false;
		boardView.clear();
		pathLine.clear();
		cameraRig.clearBoard();
		cameraRig.reset();
		cameraRig.mode = Off;
		hudMode = null;
		hud.setModeName(CREATOR_MODE_NAME);
		hud.setLayouts(creatorMenu());
		hud.setCreatorMode(true);
		hud.setMenuVisible(true);
		creator.show();
		updateCreatorHud();
	}

	/** Leaves the creator view if it is shown (a game starts): grid, cursor and its HUD bar go. **/
	function leaveCreator():Void {
		if (!creator.shown)
			return;
		creator.hide();
		hud.setCreatorMode(false);
		cameraRig.mode = settings.camera;
	}

	/** The creator's Layout menu and the bundled maps it can use as templates. **/
	function creatorMenu():Array<{id:String, name:String}> {
		var result = [
			{id: CREATOR_NEW_ID, name: "New layout"},
			{id: MY_LAYOUTS_ID, name: "My Layouts"},
			{id: CREATOR_SAVE_AS_ID, name: "Save As..."},
			{id: CREATOR_EXPORT_ID, name: "Export layout..."},
			{id: CREATOR_SHARE_ID, name: "Share layout..."}
		];
		for (l in catalog)
			if (l.mode == Mahjong)
				result.push({id: l.id, name: l.name});
		return result;
	}

	function updateCreatorHud():Void {
		var id = creator.fileId;
		hud.setLayoutName(creator.displayName, creator.name == "" || (id != null && !savedLayouts.exists(id)));
		hud.setCreatorTiles(creator.tileCount);
		hud.setCreatorTool(switch (creator.tool) {
			case Place: "Tool: Place";
			case Remove: "Tool: Remove";
			case Camera: "Tool: Camera";
		});
	}

	function prepareLayoutDialog():Void {
		world.cancel();
		hud.closeMenus();
		hud.setMenuVisible(false);
		creator.hideCursor();
	}

	/** Shows a layout notice. @param values the numbers of the text (`Lang.tr`). **/
	function creatorMessage(key:String, ?values:Array<Dynamic>):Void {
		prepareLayoutDialog();
		dialogs.showMessage(Lang.tr(key, values), resultDialogGone);
	}

	/** `Lang.tr(key)` with "(0)", "(1)", ... replaced by `values`. **/
	static function format(key:String, ?values:Array<String>):String {
		var text = Lang.tr(key);
		if (values != null)
			for (i in 0...values.length)
				text = StringTools.replace(text, '($i)', values[i]);
		return text;
	}

	/** Why a layout from outside could not be opened, when the error has no text of its own (`Lang.reason`). **/
	static inline var UNREADABLE_LAYOUT:String = "The layout is damaged or is not supported.";

	/** Replacing the draft is the one library operation that requires discarding editor changes. **/
	function confirmDiscardLayout(open:Void->Void, onCancel:Void->Void):Void {
		if (!creator.dirty) {
			open();
			return;
		}
		prepareLayoutDialog();
		dialogs.showConfirm(Lang.tr("Discard unsaved changes to the current layout?"), "Discard", "Cancel", open, onCancel);
	}

	static function needsGeometryCopy(info:Null<LayoutInfo>):Bool {
		return info != null && (info.keepsMapTiles() || info.forceRules != null);
	}

	function confirmLayoutEdit(geometryCopy:Bool, open:Void->Void, onCancel:Void->Void):Void {
		if (!geometryCopy) {
			confirmDiscardLayout(open, onCancel);
			return;
		}
		prepareLayoutDialog();
		var notice = Lang.tr("This opens a new draft with the same tile positions. The game will deal tiles using the current difficulty rules.");
		if (creator.dirty)
			notice += "\n" + Lang.tr("Discard unsaved changes to the current layout?");
		dialogs.showConfirm(notice, "Edit geometry", "Cancel", open, onCancel);
	}

	function creatorOpen(id:String, ?onCancel:Void->Void):Void {
		var saved = savedLayouts.get(id);
		var info = saved != null ? saved.info : id == CREATOR_NEW_ID ? null : layoutById(id, Mahjong);
		if (info == null && id != CREATOR_NEW_ID) {
			resultDialogGone();
			return;
		}
		var geometryCopy = needsGeometryCopy(info);
		confirmLayoutEdit(geometryCopy, function() {
			if (!creator.shown)
				enterCreator();
			if (info == null)
				creator.load(new LayoutModel(), "", null);
			else
				creator.load(LayoutModel.fromPlaces(placesFor(info), info.w, info.h, info.d), info.name, geometryCopy ? null : id, geometryCopy);
			updateCreatorHud();
			resultDialogGone();
		}, onCancel ?? resultDialogGone);
	}

	function creatorUndo():Void {
		if (creator.undo())
			audio.sfx("undo");
		updateCreatorHud();
	}

	/** HudListener: creator tool button (place / remove). **/
	public function onCreatorTool():Void {
		if (phase != Creating)
			return;
		creator.tool = switch (creator.tool) {
			case Place: Remove;
			case Remove: Camera;
			case Camera: Place;
		};
		world.cancel();
		creator.hideCursor();
		updateCreatorHud();
	}

	/** HudListener: creator Clear (undoable). **/
	public function onCreatorClear():Void {
		if (phase != Creating)
			return;
		if (creator.clear())
			audio.sfx("tiles_removed");
		updateCreatorHud();
	}

	/**
		HudListener: creator Play. Plays the layout being made as a Mahjong game (layout
		`CREATOR_PLAY_ID`, dealt like any map), once it has an even, non-zero number of tiles.
		The creator keeps the layout; "Back to editor" on the victory / fail dialog or the Mode
		menu returns to it.
	**/
	public function onCreatorPlay():Void {
		if (phase != Creating || dialogs.isOpen)
			return;
		var count = creator.tileCount;
		if (count == 0) {
			creatorMessage("Place some tiles first.");
			return;
		}
		if (count % 2 != 0) {
			creatorMessage("The layout has (0) tiles. Tiles are removed in pairs, so add or remove one to play it.", [count]);
			return;
		}
		var m = creator.model;
		var info = new LayoutInfo(CREATOR_PLAY_ID, creator.displayName, m.cols, m.rows, m.depth, 1, 1, -1);
		var places = m.toPlaces();
		info.computeHash(places);
		placesCache.set(CREATOR_PLAY_ID, places);
		generatorCache.remove(CREATOR_PLAY_ID);
		creatorPlayLayout = info;
		startNewGame(info, null);
	}

	/** Save updates the linked library entry. A new draft or bundled template needs a name. **/
	public function onCreatorSave():Void {
		if (phase != Creating || dialogs.isOpen)
			return;
		var id = creator.fileId;
		if (id == null || !savedLayouts.exists(id)) {
			creatorSaveAs();
			return;
		}
		if (!creator.dirty)
			return;
		var problem = saveToLibrary(creator.name, id);
		prepareLayoutDialog();
		dialogs.showMessage(problem ?? Lang.tr("Layout saved."), resultDialogGone);
	}

	function creatorSaveAs():Void {
		if (creator.tileCount == 0) {
			creatorMessage("Place some tiles first.");
			return;
		}
		prepareLayoutDialog();
		dialogs.showSaveLayout(creator.name, Lang.tr("Save a new board in My Layouts."), name -> saveToLibrary(name), resultDialogGone,
			"SAVE LAYOUT AS");
	}

	function saveToLibrary(name:String, ?id:String):Null<String> {
		if (name == "")
			return Lang.tr("Enter a name for the layout.");
		if (creator.tileCount == 0)
			return Lang.tr("Place some tiles first.");
		var bytes = try LayoutFormat.write(creator.model, "", name) catch (error:haxe.Exception) {
			return format("The layout was not saved: (0)", [Lang.reason(error.message)]);
		};
		var result = id == null ? LayoutLibrary.add(bytes) : LayoutLibrary.replace(id, bytes);
		if (!result.ok || result.id == null)
			return format("The layout was not saved: (0)", [Lang.reason(result.error)]);
		refreshSavedLayout(result.id);
		creator.markSaved(name, result.id);
		updateCreatorHud();
		return null;
	}

	function creatorExport():Void {
		if (creator.tileCount == 0) {
			creatorMessage("Place some tiles first.");
			return;
		}
		world.cancel();
		hud.closeMenus();
		creator.hideCursor();
		exportLayoutFile(LayoutFormat.snapshot(creator.model, "", creator.displayName), () -> phase == Creating && !dialogs.isOpen);
	}

	function creatorShare():Void {
		if (creator.tileCount == 0) {
			creatorMessage("Place some tiles first.");
			return;
		}
		shareLayout(() -> LayoutFormat.write(creator.model, "", creator.displayName));
	}

	function shareSavedLayout(id:String):Void {
		var layout = savedLayouts.get(id);
		if (layout == null)
			return;
		shareLayout(function() {
			var stored = LayoutLibrary.getBytes(id);
			if (stored != null && LayoutCodec.decode("", stored).info.name == layout.info.name)
				return stored;
			var info = layout.info.clone();
			info.id = "";
			return LayoutCodec.encode(info, layout.places);
		});
	}

	function shareLayout(write:Void->Bytes):Void {
		prepareLayoutDialog();
		var share = try {
			var bytes = write();
			{code: LayoutCode.encode(bytes), link: LayoutCode.link(bytes, LayoutShareUrl.base())};
		} catch (error:haxe.Exception) {
			dialogs.showMessage(format("The layout could not be shared. (0)", [Lang.reason(error.message)]), resultDialogGone);
			return;
		};
		#if js
		var send = share.link != null && LinkShare.browserAvailable() ? LinkShare.send : null;
		#elseif (hl && (qenesis_android || qenesis_ios))
		var send = LinkShare.sendNative;
		#else
		var send = null;
		#end
		dialogs.showLayoutShare(share.code, resultDialogGone, share.link, send);
	}

	function exportLayoutFile(layout:CatalogLayout, active:Void->Bool):Void {
		LayoutFiles.requestExport(layout, _ -> {}, error -> {
			if (active()) {
				prepareLayoutDialog();
				dialogs.showMessage(format("The layout was not exported: (0)", [Lang.reason(error)]), resultDialogGone);
			}
		});
	}

	function refreshSavedLayout(id:String):Void {
		var layout = LayoutLibrary.get(id);
		if (layout != null)
			savedLayouts.set(id, layout);
		else
			savedLayouts.remove(id);
	}

	/** Shows saved boards from the editor or the Mahjong menu. **/
	function openLayoutLibrary(?selectedId:String):Void {
		if (!hudPhase() || dialogs.isOpen)
			return;
		prepareLayoutDialog();
		var layouts = [for (layout in savedLayouts) layout];
		layouts.sort((a, b) -> {
			var order = Reflect.compare(a.info.name.toLowerCase(), b.info.name.toLowerCase());
			return order != 0 ? order : Reflect.compare(a.info.id, b.info.id);
		});
		var selected = selectedId ?? (phase == Creating ? creator.fileId : currentLayout.id);
		dialogs.showLayoutLibrary(layouts, selected, function(id) {
			var layout = savedLayouts.get(id);
			if (layout != null)
				startNewGame(layout.info, null);
		}, id -> creatorOpen(id, () -> openLayoutLibrary(id)), renameSavedLayout, deleteSavedLayout, importLayoutFile, function(id, active) {
			var layout = savedLayouts.get(id);
			if (layout != null)
				exportLayoutFile(layout, active);
		}, () -> openCodeEntry(true), shareSavedLayout, resultDialogGone);
	}

	function importLayoutFile(libraryActive:Void->Bool):Void {
		var request = ++layoutImportRequest;
		function active():Bool {
			return request == layoutImportRequest && libraryActive();
		}
		function failed(error:String):Void {
			if (active())
				dialogs.showMessage(format("Could not open the layout. (0)", [Lang.reason(error, UNREADABLE_LAYOUT)]), resultDialogGone);
		}
		LayoutFiles.requestOpen(file -> {
			if (file == null || !active())
				return;
			var layout = try LayoutImport.read(file.name, file.bytes, rules) catch (error:haxe.Exception) {
				failed(error.message);
				return;
			};
			showReceivedLayout(layout);
		}, failed);
	}

	/** The latest navigation replaces any link still waiting for a safe moment. **/
	function queueIncomingLayoutCode(code:Null<String>):Void {
		pendingLayoutCode = code;
	}

	inline function canReceiveIncomingLayoutCode():Bool {
		return hudPhase() && !dialogs.isOpen;
	}

	function showPendingLayoutCode():Void {
		if (pendingLayoutCode == null || !canReceiveIncomingLayoutCode())
			return;
		var code = pendingLayoutCode;
		pendingLayoutCode = null;
		try {
			if (!receiveChallengeCode(code))
				receiveLayoutCode(code);
		} catch (error:haxe.Exception) {
			prepareLayoutDialog();
			dialogs.showMessage(format("Could not open the link or code. (0)", [Lang.reason(error.message, UNREADABLE_LAYOUT)]), resultDialogGone);
		}
	}

	/** Opens a layout code or link. Returns false for other text, and throws if layout data is invalid. **/
	public function receiveLayoutCode(text:String, ?onCancel:Void->Void):Bool {
		var bytes = LayoutCode.decode(text);
		if (bytes == null)
			return false;
		showReceivedLayout(LayoutImport.readBinary("shared_layout", bytes, rules), onCancel, bytes);
		return true;
	}

	/** A single entry point for a validated layout received from a file or a link. **/
	public function showReceivedLayout(layout:CatalogLayout, ?onCancel:Void->Void, ?bytes:Bytes):Void {
		prepareLayoutDialog();
		var cancel = onCancel ?? resultDialogGone;
		function showAgain():Void {
			showReceivedLayout(layout, cancel, bytes);
		}
		dialogs.showReceivedLayout(layout, () -> playReceivedLayout(layout), () -> saveReceivedLayout(layout, showAgain, bytes), function() {
			confirmLayoutEdit(needsGeometryCopy(layout.info), function() {
				dialogs.closeLayoutLibrary();
				if (!creator.shown)
					enterCreator();
				var info = layout.info;
				creator.load(LayoutModel.fromPlaces(layout.places, info.w, info.h, info.d), info.name, null, true);
				updateCreatorHud();
				resultDialogGone();
			}, showAgain);
		}, cancel);
	}

	function playReceivedLayout(layout:CatalogLayout):Void {
		var info = layout.info.clone();
		info.id = RECEIVED_PLAY_ID;
		var places = [for (original in layout.places) {
			var p = new Place(original.r, original.c, original.l, original.tile);
			p.index = original.index;
			p;
		}];
		receivedFromEditor = phase == Creating;
		activeCustomLayout = {info: info, places: places};
		startNewGame(info, null);
	}

	function saveReceivedLayout(layout:CatalogLayout, retry:Void->Void, ?original:Bytes):Void {
		var bytes = try original ?? LayoutCodec.encode(layout.info, layout.places) catch (error:haxe.Exception) {
			dialogs.showMessage(format("The layout was not saved: (0)", [Lang.reason(error.message)]), retry);
			return;
		};
		var saved = LayoutLibrary.add(bytes, layout.info.id);
		if (!saved.ok || saved.id == null) {
			dialogs.showMessage(format("The layout was not saved: (0)", [Lang.reason(saved.error)]), retry);
			return;
		}
		refreshSavedLayout(saved.id);
		dialogs.closeLayoutLibrary();
		openLayoutLibrary(saved.id);
	}

	function renameSavedLayout(id:String):Void {
		var layout = savedLayouts.get(id);
		dialogs.showSaveLayout(layout.info.name, "", function(name) {
			if (name == "")
				return Lang.tr("Enter a name for the layout.");
			var result = LayoutLibrary.rename(id, name);
			if (!result.ok)
				return format("The layout was not renamed: (0)", [Lang.reason(result.error)]);
			refreshSavedLayout(id);
			if (creator.fileId == id) {
				creator.name = name;
				if (phase == Creating)
					updateCreatorHud();
			}
			return null;
		}, () -> openLayoutLibrary(id), "RENAME LAYOUT", "Rename");
	}

	function deleteSavedLayout(id:String):Void {
		var layout = savedLayouts.get(id);
		dialogs.showConfirm(format('Delete "(0)" from My Layouts?', [LayoutName.shown(layout.info.name)]), "Delete", "Cancel", function() {
			var result = LayoutLibrary.remove(id);
			if (!result.ok) {
				dialogs.showMessage(format("The layout was not deleted: (0)", [Lang.reason(result.error)]), () -> openLayoutLibrary(id));
				return;
			}
			refreshSavedLayout(id);
			if (creator.fileId == id) {
				creator.unlink();
				if (phase == Creating)
					updateCreatorHud();
			}
			openLayoutLibrary();
		}, () -> openLayoutLibrary(id));
	}

	/** HudListener: Settings button (playscreen.gd `_on_SettingsButton_pressed`). **/
	public function onSettings():Void {
		world.cancel();
		hud.setMenuVisible(false);
		syncFullScreenSetting();
		settingsShownFullScreen = settings.fullScreen;
		dialogs.showSettings(settings, SETTINGS_DESKTOP_ROWS, function(d) applySettings(d), function(d) {
			applySettings(d);
			Settings.save(settings);
		}, function() {
			if (hudPhase() && !dialogs.isOpen)
				hud.setMenuVisible(true);
		});
	}

	/** HudListener: Exit button (desktop full screen only). **/
	public function onExit():Void {
		requestQuit();
	}

	/** Offers to save the current match before quitting. */
	override public function requestQuit(?code:Int = 0):Void {
		if (!confirmExit(() -> exit(code)))
			super.requestQuit(code);
	}

	/**
		Web and mobile (`AUTOSAVE`): saves the game in progress, as the desktop's exit prompt
		does when the player picks Save: a deal with a move played and not won.
	**/
	function autosave():Void {
		if (AUTOSAVE)
			saveProgress();
	}

	function canSaveProgress():Bool {
		return game != null && phase != Loading && game.state != Won && game.hasPlayedMove && !Progress.temporary(game);
	}

	function saveProgress():Bool {
		if (!canSaveProgress())
			return true;
		#if ((debug && sys) || js)
		var start = perfEnabled ? haxe.Timer.stamp() : 0.;
		#end
		var saved = Progress.save(game, matchId);
		#if ((debug && sys) || js)
		if (perfEnabled) {
			var elapsed = (haxe.Timer.stamp() - start) * 1000;
			saveCount++;
			saveTotalMs += elapsed;
			saveMaxMs = Math.max(saveMaxMs, elapsed);
		}
		#end
		if (saved) {
			saveWarningPending = saveWarningShown = false;
			return true;
		}
		// Retry on the next move or background event. Only interrupt play once per outage.
		saveWarningPending = !saveWarningShown;
		return false;
	}

	/** Returns true when the exit request is waiting for the player's decision. */
	function confirmExit(onExit:Void->Void):Bool {
		if (dialogs == null)
			return false;
		if (dialogs.isExitOpen)
			return true;
		var previewFromEditor = currentLayout != null && currentLayout.id == RECEIVED_PLAY_ID && receivedFromEditor;
		if ((phase == Creating || previewFromEditor) && creator.dirty) {
			world.cancel();
			hud.closeMenus();
			hud.setMenuVisible(false);
			creator.hideCursor();
			dialogs.showConfirm(Lang.tr("The layout has unsaved changes. Exit anyway?"), "Exit", "Cancel", onExit, resultDialogGone);
			return true;
		}
		var current = game;
		if (!canSaveProgress())
			return false;

		world.cancel();
		hud.closeMenus();
		hud.setMenuVisible(false);
		dialogs.showSaveOnExit(() -> Progress.save(current, matchId), onExit, function() {
			if (hudPhase() && !dialogs.isOpen)
				hud.setMenuVisible(true);
		});
		return true;
	}

	/**
		HudListener: a game mode was picked. Another mode starts a new game on the layout last
		played in it; the first time, a random menu layout (Mahjong) or the medium grid
		(Shisen-Sho). Picking the mode being played does nothing.
	**/
	public function onModeChosen(id:String):Void {
		if (id == CREATOR_MODE_ID) {
			if (phase != Creating)
				enterCreator();
			return;
		}
		if (id == CODE_MODE_ID) {
			openCodeEntry();
			return;
		}
		if (id == COPY_CODE_MODE_ID) {
			var source = game;
			if (source != null && hudPhase() && !dialogs.isOpen)
				copyGameCode(status -> {
					if (source == game && hudPhase() && !dialogs.isOpen) {
						prepareLayoutDialog();
						dialogs.showMessage(status, resultDialogGone);
					}
				});
			return;
		}
		var mode:Null<GameMode> = null;
		for (m in MODES)
			if (m.id == id)
				mode = m.mode;
		if (mode == null || (phase != Creating && phase != Ended && currentLayout != null && currentLayout.mode == mode))
			return;
		startNewGame(defaultLayoutFor(mode), null);
	}

	/** The layout a switch to `mode` starts on (see `onModeChosen`). **/
	function defaultLayoutFor(mode:GameMode):LayoutInfo {
		var last = lastLayoutByMode.get(Std.string(mode));
		if (last != null) {
			var layout = layoutById(last.id, mode);
			if (layout != null)
				return layout;
		}
		return switch (mode) {
			case Mahjong: menuLayouts.length > 0 ? menuLayouts[Std.random(menuLayouts.length)] : catalog[0];
			case ShisenSho: shisenLayouts[SHISEN_DEFAULT_SIZE];
			case ShisenGravity: gravityLayouts[SHISEN_DEFAULT_SIZE];
		}
	}

	/** The layouts of a mode's layout menu, in menu order. **/
	function layoutsOf(mode:GameMode):Array<LayoutInfo> {
		return switch (mode) {
			case Mahjong: menuLayouts;
			case ShisenSho: shisenLayouts;
			case ShisenGravity: gravityLayouts;
		};
	}

	/** Layout menu entries of a mode. **/
	function layoutMenuFor(mode:GameMode):Array<{id:String, name:String}> {
		var entries = [for (l in layoutsOf(mode)) {id: l.id, name: l.name}];
		if (mode == Mahjong)
			entries.unshift({id: MY_LAYOUTS_ID, name: "My Layouts"});
		return entries;
	}

	/** Display name (translation key) of a mode. **/
	static function modeName(mode:GameMode):String {
		for (m in MODES)
			if (m.mode == mode)
				return m.name;
		return "";
	}

	/** Makes the HUD show `mode`: its name in the Mode panel and its layouts in the Layout menu. **/
	function showModeInHud(mode:GameMode):Void {
		if (hudMode == mode)
			return;
		hudMode = mode;
		hud.setModeName(modeName(mode));
		hud.setLayouts(layoutMenuFor(mode));
	}

	/** HudListener: a layout was picked (manager.gd `restart(layout)`). **/
	public function onLayoutChosen(id:String):Void {
		if (id == MY_LAYOUTS_ID) {
			openLayoutLibrary();
			return;
		}
		if (phase == Creating) {
			switch (id) {
				case CREATOR_SAVE_AS_ID: creatorSaveAs();
				case CREATOR_EXPORT_ID: creatorExport();
				case CREATOR_SHARE_ID: creatorShare();
				default: creatorOpen(id);
			}
			return;
		}
		var layout = layoutById(id, hudMode);
		if (layout != null)
			startNewGame(layout, null);
	}

	/** Changes tracks and refreshes the HUD. */
	public function onMusicStep(direction:Int):Void {
		audio.stepMusic(direction);
		updateMusicHud();
	}

	/** Toggles playback and refreshes the HUD. */
	public function onMusicToggle():Void {
		audio.toggleMusic();
		updateMusicHud();
	}

	function updateMusicHud():Void {
		hud.setMusic(audio.currentTrackName(), audio.isMusicPlaying());
	}

	/**
		Applies settings live (settings.gd `update_settings`): language (re-translates and
		re-fonts the UI), tile theme, scene, audio, display and camera mode. Difficulty applies
		on the next deal and graphics on the next launch.
	**/
	function applySettings(d:SettingsData):Void {
		var old = settings;
		if (old.theme != d.theme)
			boardView.setTheme(TileTheme.OPTIONS[d.theme].folder);
		if (old.scene != d.scene) {
			#if js
			if (sceneCache != null)
				sceneCache.dispose();
			#end
			roomView.setScene(d.scene);
		}
		settings = Dialogs.copy(d);
		if (old.lang != settings.lang) {
			Lang.set(hudContext, settings.lang);
			Lang.set(uiContext, settings.lang);
			hud.refreshTexts();
		}
		audio.setVolumes(settings.sounds, settings.music);
		if (settings.fullScreen != settingsShownFullScreen) {
			settingsShownFullScreen = settings.fullScreen;
			applyFullScreen(settings.fullScreen);
		}
		syncFullScreenSetting();
		cameraRig.mode = phase == Creating ? Off : settings.camera;
	}

	/**
		Full screen on / off (Godot used exclusive full screen; here borderless on desktop, and
		the browser's full screen on html5, which only works from the settings click itself).
	**/
	function applyFullScreen(on:Bool):Void {
		#if (js || (hl && !(android || ios)))
		var w = hxd.Window.getInstance();
		var mode = on ? hxd.Window.DisplayMode.Borderless : hxd.Window.DisplayMode.Windowed;
		if (w.displayMode != mode)
			w.displayMode = mode;
		#end
	}

	/**
		html5: makes `settings.fullScreen` follow the browser's real state. The browser leaves
		full screen on its own (Esc, F11, tab switch) without telling the game, and
		hxd.Window.js `displayMode` reads `document.fullscreenElement`, so this is polled every
		frame and before the settings window opens. A request made from a click is
		asynchronous, so right after `applyFullScreen(true)` the real state may still read
		windowed for a frame or two; the next polls pick the change up. Desktop: no-op (the
		window mode only changes through `applyFullScreen`, and `settings.fullScreen` is the
		saved preference).
	**/
	function syncFullScreenSetting():Void {
		#if js
		if (settings != null)
			settings.fullScreen = isFullScreen();
		#end
	}

	/** Whether the window (html5: the page) is in a full-screen mode. **/
	function isFullScreen():Bool {
		#if (js || (hl && !(android || ios)))
		return hxd.Window.getInstance().displayMode != hxd.Window.DisplayMode.Windowed;
		#else
		return false;
		#end
	}

	function layoutById(id:String, ?mode:GameMode):Null<LayoutInfo> {
		if (mode == null || mode == Mahjong) {
			var saved = savedLayouts.get(id);
			if (saved != null)
				return saved.places.length > 0 && saved.places.length % 2 == 0 ? saved.info : null;
		}
		var layouts = switch (mode) {
			case Mahjong: catalog;
			case ShisenSho: shisenLayouts;
			case ShisenGravity: gravityLayouts;
			case null: catalog.concat(shisenLayouts).concat(gravityLayouts);
		};
		for (l in layouts)
			if (l.id == id)
				return l;
		if ((mode == null || mode == Mahjong) && creatorPlayLayout != null && creatorPlayLayout.id == id)
			return creatorPlayLayout;
		return null;
	}

	/**
		The layout with content id `hash` (`LayoutInfo.hash`): a catalog map first, then a grid,
		then a playable board of My Layouts, then the last creator test layout; null when none has it.
		@param preferSaved looks in My Layouts first (a copy of a bundled board has the same id).
	**/
	function layoutByHash(hash:String, preferSaved:Bool = false):Null<LayoutInfo> {
		var saved:Null<LayoutInfo> = null;
		for (l in savedLayouts)
			if (l.info.hash == hash && l.places.length > 0 && l.places.length % 2 == 0) {
				saved = l.info;
				break;
			}
		if (preferSaved && saved != null)
			return saved;
		for (l in catalog.concat(shisenLayouts).concat(gravityLayouts))
			if (l.hash == hash)
				return l;
		if (saved != null)
			return saved;
		if (creatorPlayLayout != null && creatorPlayLayout.hash == hash)
			return creatorPlayLayout;
		return null;
	}


	function onCameraPointer(event:hxd.Event):Void {
		if (hxd.System.getValue(IsTouch))
			pinch.handle(event);
		cameraRig.handlePointer(event, engine.width, engine.height);
		switch (event.kind) {
			case EOut | EFocusLost:
				pointerInside = false;
			default:
		}
	}

	/**
		Left press on the table: start a camera gesture (camera_rotator.gd button down). Not
		while a dialog is open: during a dialog's swing its rotated backdrop does not cover the
		whole screen, and such presses must not turn the camera behind it.
	**/
	function onWorldPress(x:Float, y:Float):Void {
		hud.closeMenus();
		pressBlocked = dialogs.isOpen;
		if (pressBlocked)
			return;
		if (phase == Creating && creator.tool != Camera) {
			if (creator.beginStroke(s3d.camera, x, y, creator.tool == Remove, snapHeld()))
				creatorEdited(creator.tool == Remove);
			return;
		}
		cameraRig.press(x, y);
	}

	/** Mouse wheel over the table: zoom about the point under the cursor (down zooms out). */
	function onWorldWheel(x:Float, y:Float, delta:Float):Void {
		if (dialogs.isOpen)
			return;
		cameraRig.zoomAt(x, y, Math.pow(WHEEL_ZOOM_STEP, -delta), engine.width, engine.height);
	}

	/**
		A second finger touched: end the one-finger gesture without a click (so the view does not
		turn and no tile is picked) and start no other until the last finger lifts.
	**/
	function onPinchStart():Void {
		world.cancel();
		world.suspended = true;
		hud.closeMenus();
	}

	/** The pinch moved: zoom about the fingers' midpoint by their spread, then follow its move. */
	function onPinchMove(mx0:Float, my0:Float, mx1:Float, my1:Float, ratio:Float):Void {
		if (dialogs.isOpen)
			return;
		cameraRig.zoomAt(mx1, my1, ratio, engine.width, engine.height);
		cameraRig.panScreen(mx0, my0, mx1, my1, engine.width, engine.height);
	}

	function onPinchEnd():Void {
		world.suspended = false;
	}

	/** Pointer moved while pressed: rotate the resting view once outside the dead zone. */
	function onWorldDrag(x:Float, y:Float):Bool {
		onWorldHover(x, y);
		if (pressBlocked)
			return false;
		if (creator.stroking) {
			if (creator.strokeTo(s3d.camera, x, y, snapHeld()))
				creatorEdited(creator.tool == Remove);
			return true;
		}
		return cameraRig.move(x, y, engine.width, engine.height);
	}

	/** Release: a release that never left the dead zone is a click on a tile. **/
	function onWorldRelease(x:Float, y:Float, wasDrag:Bool):Void {
		cameraRig.release();
		var blocked = pressBlocked;
		pressBlocked = false;
		if (phase == Creating) {
			creator.endStroke();
			return;
		}
		if (blocked || wasDrag || game == null || dialogs.isOpen)
			return;
		if (phase == Ended && resultClosed) {
			reopenResult();
			return;
		}
		if (phase != Playing)
			return;
		var index = boardView.pick(s3d.camera, x, y);
		if (index >= 0)
			selectTile(index);
	}

	/**
		The pointer moved over the table (no UI under it): the creator's cursor follows it. Moves
		over HUD widgets do not arrive here, so the cursor stays at the table's edge meanwhile.
	**/
	function onWorldHover(x:Float, y:Float):Void {
		pointerX = x;
		pointerY = y;
		pointerInside = x >= 0 && y >= 0 && x < engine.width && y < engine.height;
	}

	/** Right press on the table: the creator starts erasing there, whatever the tool (right drag goes on erasing). **/
	function onWorldSecondaryPress(x:Float, y:Float):Void {
		hud.closeMenus();
		onWorldHover(x, y);
		if (phase == Creating && !dialogs.isOpen && creator.beginStroke(s3d.camera, x, y, true, snapHeld()))
			creatorEdited(true);
	}

	/** Right drag: the creator erases along it, on the level of the first tile erased. **/
	function onWorldSecondaryDrag(x:Float, y:Float):Void {
		onWorldHover(x, y);
		if (phase == Creating && creator.stroking && creator.strokeTo(s3d.camera, x, y, snapHeld()))
			creatorEdited(true);
	}

	function onWorldSecondaryEnd():Void {
		creator.endStroke();
	}

	/** A click changed the creator's layout: sound and counters. **/
	function creatorEdited(removed:Bool):Void {
		audio.sfx(removed ? "undo" : "select");
		updateCreatorHud();
	}

	/** Whether Shift is held: the creator's cursor keeps to whole-tile positions. **/
	function snapHeld():Bool {
		var input = inputRouter.inputState;
		return input.isKeyDown(hxd.Key.SHIFT) || input.isKeyDown(hxd.Key.LSHIFT) || input.isKeyDown(hxd.Key.RSHIFT);
	}

	/** Creator shortcuts: Ctrl+Z or Cmd+Z undo, Tab switches the tool, Enter plays. **/
	function creatorKey(e:hxd.Event):Void {
		var command = CommandKey.isHeld(inputRouter.inputState);
		if (e.keyCode == hxd.Key.Z && command)
			creatorUndo();
		else if (e.keyCode == hxd.Key.TAB && !command)
			onCreatorTool();
		else if (e.keyCode == hxd.Key.ENTER && !command)
			onCreatorPlay();
	}

	/** Keyboard shortcuts (additions; Godot had none): Ctrl+Z or Cmd+Z undo, H hint. **/
	function onWorldKey(e:hxd.Event):Void {
		if (phase == Creating) {
			if (!dialogs.isOpen)
				creatorKey(e);
			return;
		}
		if (dialogs.isOpen || !(phase == Playing || phase == Ended))
			return;
		var command = CommandKey.isHeld(inputRouter.inputState);
		if (e.keyCode == hxd.Key.Z && command)
			onUndo();
		else if (e.keyCode == hxd.Key.H && !command)
			hint();
	}


	/** Synchronizes tile batches before rendering the scene. */
	override function renderScene3d(renderEngine:h3d.Engine):Void {
		#if js
		// The loading modal is opaque. Defer the first-render timer until the board is visible.
		if (sceneCache != null && dialogs != null && dialogs.isLoadingShown)
			return;
		#end
		#if ((debug && sys) || js)
		var start = perfFirstRender ? haxe.Timer.stamp() : 0.;
		#end
		#if (debug && omjGpuProfile && hlsdl && !ios && !android)
		// Opt-in native profiling. Never block the render thread waiting for the GPU.
		var driver = renderEngine.driver;
		if (timerQuery == null)
			timerQuery = driver.allocQuery(TimeElapsed);
		if (gpuPending && driver.queryResultAvailable(timerQuery)) {
			var elapsed = driver.queryResult(timerQuery) / 1e6;
			if (!gpuDiscard && elapsed > 0 && elapsed < 1000) {
				gpuElapsed += elapsed;
				gpuSamples++;
			}
			gpuPending = gpuDiscard = false;
		}
		if (!gpuPending)
			driver.beginQuery(timerQuery);
		#end
		var unchanged = boardView.syncBatches();
		#if js
		if (sceneCache != null) {
			// The creator cursor, fading path and seasonal lights animate independently of tiles.
			sceneCache.render(renderEngine, s3d, unchanged && phase == Playing && !pathLine.isVisible()
				&& ScenePreset.OPTIONS[settings.scene].backdrop != NewYearsEve);
		} else
		#end
			super.renderScene3d(renderEngine);
		#if (debug && omjGpuProfile && hlsdl && !ios && !android)
		if (!gpuPending) {
			driver.endQuery(timerQuery);
			gpuPending = true;
		}
		#end
		#if ((debug && sys) || js)
		if (perfFirstRender) {
			perfRenderMs = (haxe.Timer.stamp() - start) * 1000;
			perfFirstRender = false;
		}
		#end
	}

	/** Advances game flow, input, and presentation for the frame. */
	override function update(dt:Float):Void {
		#if ((debug && sys) || js)
		if (perfEnabled)
			recordPerfFrame();
		#end
		redrawAfterAtlas();
		super.update(dt);
		#if (debug && sys)
		playtests.update();
		if (unsynced)
			Sys.sleep(0.01);
		#end
		if (pendingDeal != null) {
			pendingDeal();
		} else if (pendingFrames > 0) {
			pendingFrames--;
		} else if (pendingFrames == 0) {
			dealNow();
		}
		#if (android || ios)
		safeAreaTimer -= dt;
		if (safeAreaTimer <= 0) {
			safeAreaTimer = SAFE_AREA_INTERVAL;
			hudSafeArea = null;
		}
		#end

		cameraRig.update(dt);
		if (game != null && phase == Playing && game.state == Playing && !dialogs.isOpen && windowActive())
			game.stats.addTime(dt);
		if (phase == Creating) {
			if (pointerInside && !dialogs.isOpen)
				creator.hover(s3d.camera, pointerX, pointerY, snapHeld());
			else
				creator.hideCursor();
		}
		if (audio.updateMusic())
			updateMusicHud();

		hud.setExitVisible(isFullScreen());
		releaseHudFocus();
		syncFullScreenSetting();

		var update = updateCheck.poll();
		if (update != null && !updateShown)
			pendingUpdate = update;
		#if (hl && (qenesis_android || qenesis_ios))
		if (pendingLayoutCode == null && canReceiveIncomingLayoutCode()) {
			var link = MobileLayoutShare.takeIncomingLink();
			if (link != null)
				queueIncomingLayoutCode(link);
		}
		#end
		if (saveWarningPending && phase == Playing && !dialogs.isOpen && windowActive()) {
			saveWarningPending = false;
			saveWarningShown = true;
			world.cancel();
			hud.closeMenus();
			hud.setMenuVisible(false);
			dialogs.showMessage(Lang.tr("Could not save your progress."), resultDialogGone);
		}
		showPendingLayoutCode();
		showPendingUpdate();
	}

	/**
		A click on a HUD button gives it the focus, and a focused element takes every key, so
		the game's own keys (H, Ctrl+Z, the creator's) would stop working. Drops a focus that
		came from the pointer. Focus moved by Tab stays, and so does that of an open menu.
	**/
	function releaseHudFocus():Void {
		var focus = hudContext.focusManager;
		if (!focus.focusLookVisible && !hud.isMenuOpen() && focus.getFocused() != null)
			focus.setFocus(null);
	}

	/**
		The engine keeps the UI's pictures (backgrounds, borders, icons) in one texture. When that
		fills up it moves them to a new one and deletes the old one 200 ms later, but does not tell
		the UI contexts. What was drawn before then showed the deleted texture, in purple.
		The signal can come in the middle of a layout or a drawing, so `update` does the work at
		the start of the next frame, before anything is drawn from the deleted texture.
	**/
	function onAtlasReplaced(_:Dynamic):Void {
		atlasReplaced = true;
	}

	var atlasReplaced:Bool = false;

	function redrawAfterAtlas():Void {
		if (!atlasReplaced)
			return;
		atlasReplaced = false;
		uiContext.onAtlasChanged();
		hudContext.onAtlasChanged();
	}


	/**
		Shows the new-version notice once a newer release is known, at most once per session
		and only at a safe moment: playing (not behind the loading screen, not over the
		victory / fail dialog), no other dialog open, and the drop-in and camera intro over,
		so it never covers the start of a deal. An answer that arrives later waits for the
		next such moment. The HUD follows the rule of the class doc: hidden while the notice
		is up, shown again from its `onClosed` once nothing blocks input.
	**/
	function showPendingUpdate():Void {
		if (pendingUpdate == null || updateShown || game == null || phase != Playing || dialogs.isOpen || !isSettled())
			return;
		var info = pendingUpdate;
		pendingUpdate = null;
		updateShown = true;
		world.cancel();
		hud.closeMenus();
		hud.setMenuVisible(false);
		dialogs.showUpdate(info.version, VERSION, info.url, info.notes, function() {
			UpdateCheck.openUrl(info.url);
		}, function() {
			if (phase == Playing && !dialogs.isOpen)
				hud.setMenuVisible(true);
		});
	}

	/** Playing, the tiles have landed and the camera intro is over: the view is at rest. **/
	function isSettled():Bool {
		return phase == Playing && !cameraRig.introPlaying && haxe.Timer.stamp() - playStartStamp >= boardView.dropInDuration;
	}

	/** Releases application resources and unregisters callbacks. */
	override function dispose():Void {
		qenesis.drawing.AtlasManager.onAtlasInvalidated.remove(onAtlasReplaced);
		hxd.Window.getInstance().removeEventTarget(onCameraPointer);
		#if js
		if (sceneCache != null)
			sceneCache.dispose();
		if (stopWatchingFragments != null)
			stopWatchingFragments();
		#end
		#if (debug && sys)
		for (id in DEBUG_COMMANDS)
			DebugRuntimeHost.unregisterAppCommand(id);
		#end
		if (audio != null)
			audio.dispose();
		#if (debug && omjGpuProfile && hlsdl && !ios && !android)
		if (timerQuery != null)
			engine.driver.deleteQuery(timerQuery);
		#end
		super.dispose();
	}


	#if ((debug && sys) || js)
	static var DEBUG_COMMANDS(default, never):Array<String> = [
		"app.info",
		"game.state",
		"game.newDeal",
		"game.pick",
		"game.hint",
		"game.undo",
		"game.solve",
		"game.tileScreenPos",
		"game.layouts",
		"game.captureFrame",
		"game.updateCheck",
		"game.creator",
		"game.startCode",
		"game.autosave",
		"settings.set",
		"storage.reset",
		"perf.sample",
		"perf.memory",
		"camera.zoom",
		"game.nextMove",
		"game.codeFor",
		"playtest.run",
		"playtest.session",
		"playtest.progress",
		"playtest.status",
		"playtest.list",
		"playtest.shot",
		"playtest.repack"
	];

	function recordPerfFrame():Void {
		var now = haxe.Timer.stamp();
		if (startupMs < 0 && phase == Playing)
			startupMs = Math.round((now - appStartStamp) * 1000.0);
		if (perfLastStamp > 0) {
			var i = perfTotal++ % PERF_MAX_SAMPLES;
			perfFrameMs[i] = (now - perfLastStamp) * 1000.;
			perfDrawCalls[i] = engine.drawCalls;
			perfTriangles[i] = engine.drawTriangles;
			perfPeak = Math.max(perfPeak, perfFrameMs[i]);
		}
		perfLastStamp = now;
	}

	#if js
	function installWebDebugBridge():Void {
		try {
			var search = js.Browser.window.location.search;
			if (search != null && search.indexOf("autotest=1") >= 0) {
				perfEnabled = true;
				untyped js.Browser.window.__omjDebug = {
					call: function(cmd:String, ?paramsJson:Dynamic):Dynamic {
						var p:Dynamic = {};
						if (paramsJson != null)
							p = Std.isOfType(paramsJson, String) ? haxe.Json.parse(Std.string(paramsJson)) : paramsJson;
						return dispatchDebugCommand(cmd, p);
					}
				};
			}
		} catch (_:Dynamic) {}
	}
	#end

	function dispatchDebugCommand(cmd:String, p:Dynamic):Dynamic {
		if (p == null)
			p = {};
		return switch (cmd) {
			case "app.info":
				{
					ok: true,
					engine: "qenesis",
					version: VERSION,
					platform: #if hl Sys.systemName() #elseif js "Web" #else "Unknown" #end,
					renderer: "heaps",
					gpu: #if js WebViewport.renderer() #else engine.driver.getDriverName(false) #end,
					msaa: engine.sampleCount,
					#if (debug && hlsdl && !(android || ios))
					vsync: !unsynced,
					#end
					lite: LITE,
					mobile: #if (android || ios) true #else false #end,
					window: {w: engine.width, h: engine.height},
					locale: Lang.current,
					startupMs: startupMs
				};
			case "game.state":
				appState();
			case "game.newDeal":
				var layout = currentLayout;
				if (p.layout != null) {
					layout = layoutById(Std.string(p.layout));
					if (layout == null)
						return {ok: false, error: 'unknown layout ${p.layout}', layouts: [for (l in catalog) l.id]};
				}
				var seed:Null<Int64> = null;
				if (p.seed != null) {
					seed = parseSeed(p.seed);
					if (seed == null)
						return {ok: false, error: 'bad seed ${p.seed}'};
				}
				if (p.difficulty != null) {
					var d = Std.int(p.difficulty);
					if (d < 0 || d > 3)
						return {ok: false, error: 'bad difficulty $d'};
					pendingDifficulty = d;
				}
				startNewGame(layout, seed);
				dealNow();
				appState();
			case "game.startCode":
				if (p.code == null)
					return {ok: false, error: "missing code"};
				var problem = startFromCode(Std.string(p.code));
				problem != null ? {ok: false, error: problem} : {ok: true, state: appState()};
			case "game.pick":
				if (p.index == null)
					return {ok: false, error: "missing index"};
				var outcome = selectTile(Std.int(p.index));
				{ok: true, outcome: Std.string(outcome), state: appState()};
			case "game.hint":
				{ok: true, pair: hint(), state: appState()};
			case "game.undo":
				{ok: true, undone: undoClosedFail() || undo(), state: appState()};
			case "game.solve":
				if (dialogs.isOpen)
					return {ok: false, error: "a dialog is open", state: appState()};
				var maxMoves = p.maxMoves != null ? Std.int(p.maxMoves) : 1000000;
				var moves = 0;
				while (moves < maxMoves && game != null && phase == Playing) {
					var m = game.nextSolutionMove();
					if (m.length < 2)
						break;
					selectTile(m[0]);
					selectTile(m[1]);
					moves++;
				}
				{ok: true, moves: moves, state: appState()};
			case "game.tileScreenPos":
				if (p.index == null)
					return {ok: false, error: "missing index"};
				var s = boardView.screenPos(s3d.camera, Std.int(p.index));
				var k = uiContext.uiScale;
				{ok: true, x: s.x, y: s.y, uiX: s.x / k, uiY: s.y / k};
			case "game.nextMove":
				nextMove(p.strategy == "greedy");
			case "game.codeFor":
				var layout = layoutById(Std.string(p.layout));
				var seed = parseSeed(p.seed);
				if (layout == null || seed == null)
					return {ok: false, error: 'unknown layout ${p.layout} or bad seed ${p.seed}'};
				{
					ok: true,
					code: GameCode.encode({
						mode: layout.mode,
						difficulty: p.difficulty != null ? Std.int(p.difficulty) : 2,
						layout: GameCode.layoutKey(layout),
						seed: seed
					})
				};
			case "game.layouts":
				{
					ok: true,
					current: currentLayout.id,
					mode: Std.string(currentLayout.mode),
					layouts: [
						for (l in catalog.concat(shisenLayouts).concat(gravityLayouts))
							{
								id: l.id,
								name: l.name,
								names: l.names,
								hash: l.hash,
								mode: Std.string(l.mode),
								menuIndex: l.menuIndex
							}
					],
					myLayouts: [for (saved in savedLayouts) {id: saved.info.id, name: saved.info.name, tiles: saved.places.length}]
				};
			case "game.creator":
				var m = creator.model;
				{
					ok: true,
					phase: Std.string(phase),
					shown: creator.shown,
					name: creator.displayName,
					fileId: creator.fileId,
					tool: Std.string(creator.tool),
					tiles: creator.tileCount,
					dirty: creator.dirty,
					size: [m.cols, m.rows, m.depth],
					saveMode: LayoutStore.saveMode,
					fileExtension: LayoutCatalog.NATIVE_EXTENSION,
					places: [for (p in m.toPlaces()) [p.r, p.c, p.l]]
				};
			case "game.updateCheck":
				var s:Dynamic = updateCheck != null ? updateCheck.debugState() : {state: "none"};
				s.ok = true;
				s.noticeShown = updateShown;
				s.noticePending = pendingUpdate != null;
				s.dialogOpen = dialogs.isUpdateOpen;
				s;
			case "game.captureFrame":
				if (p.path == null)
					return {ok: false, error: "missing path"};
				var layers = p.layers != null ? Std.string(p.layers) : "scene3d";
				if (layers != "scene3d" && layers != "all")
					return {ok: false, error: 'bad layers $layers (scene3d or all)'};
				#if hlsdl
				try {
					var size = captureBackBuffer(Std.string(p.path), layers == "all");
					{ok: true, path: Std.string(p.path), layers: layers, width: size[0], height: size[1], msaa: engine.sampleCount};
				} catch (e:Dynamic) {
					{ok: false, error: Std.string(e)};
				}
				#else
				{ok: false, error: "game.captureFrame needs the hl (SDL/OpenGL) build"};
				#end
			case "game.autosave":
				{ok: saveProgress()};
			case "settings.set":
				cmdSettingsSet(p);
			case "storage.reset":
				cmdStorageReset();
			case "perf.sample":
				cmdPerfSample(p);
			case "perf.memory":
				cmdPerfMemory(p.collect == true);
			case "camera.zoom":
				var w = engine.width, h = engine.height;
				var x:Float = p.x != null ? p.x : w / 2;
				var y:Float = p.y != null ? p.y : h / 2;
				if (p.reset == true)
					cameraRig.resetZoom();
				if (p.factor != null)
					cameraRig.zoomAt(x, y, p.factor, w, h);
				if (p.toX != null && p.toY != null)
					cameraRig.panScreen(x, y, p.toX, p.toY, w, h);
				{ok: true, viewScale: cameraRig.viewScale};
			default:
				{ok: false, error: 'unknown command: $cmd'};
		}
	}

	/**
		`game.nextMove`: a pair that can be removed now and the scene points to click for it (null
		for a tile no click reaches in the current view). The pair is the next one of the deal's
		solution or, when `greedy`, the first matching pair in tile order, which often runs into
		a dead end. An empty pair when there is none.
	**/
	function nextMove(greedy:Bool):Dynamic {
		var pair:Array<Int> = [];
		if (game != null && game.state == Playing) {
			if (!greedy)
				pair = game.nextSolutionMove();
			else {
				var free = [for (place in game.places) if (!place.removed && game.board.checkPlace(place)) place];
				for (i in 0...free.length)
					for (j in i + 1...free.length)
						if (pair.length == 0 && game.board.canMatch(free[i], free[j]))
							pair = [free[i].index, free[j].index];
			}
		}
		var minY = 60 * hudContext.uiScale;
		return {
			ok: true,
			phase: Std.string(phase),
			state: game != null ? Std.string(game.state) : null,
			removed: game != null ? game.tilesRemoved : 0,
			total: game != null ? game.total : 0,
			pair: pair,
			points: [for (index in pair) boardView.clickPos(s3d.camera, index, minY)]
		};
	}

	function cmdSettingsSet(p:Dynamic):Dynamic {
		var next = Dialogs.copy(settings);
		if (p.theme != null) {
			var t = Std.int(p.theme);
			if (t >= 0 && t < TileTheme.OPTIONS.length)
				next.theme = t;
		}
		if (p.scene != null) {
			var s = Std.int(p.scene);
			if (s >= 0 && s < ScenePreset.OPTIONS.length)
				next.scene = s;
		}
		if (p.camera != null) {
			var c = Std.int(p.camera);
			var lo:Int = CameraMode.Off;
			var hi:Int = CameraMode.Strong;
			if (c >= lo && c <= hi)
				next.camera = c;
		}
		if (p.locale != null) {
			var loc = Std.string(p.locale);
			next.lang = Lang.SUPPORTED.indexOf(loc) + 1;
		}
		applySettings(next);
		Settings.save(settings);
		if (p.musicEnabled != null) {
			audio.setMusicEnabled(p.musicEnabled == true);
			updateMusicHud();
		}
		return {ok: true, state: appState()};
	}

	function cmdStorageReset():Dynamic {
		pendingProgress = null;
		for (name in ["omj-progress", "omj-stats"]) {
			try {
				hxd.Save.delete(name);
			} catch (_:Dynamic) {}
		}
		return {ok: true};
	}

	function cmdPerfSample(p:Dynamic):Dynamic {
		if (p.reset == true) {
			#if (debug && omjGpuProfile && hlsdl && !ios && !android)
			gpuElapsed = gpuSamples = 0;
			gpuDiscard = gpuPending;
			#end
			perfTotal = 0;
			perfPeak = 0.;
			saveCount = 0;
			saveTotalMs = saveMaxMs = 0.;
			return {ok: true, reset: true, capacity: PERF_MAX_SAMPLES};
		}
		var reqFrames = p.frames != null ? Std.int(p.frames) : 90;
		var n = Std.int(Math.min(perfTotal, PERF_MAX_SAMPLES));
		if (p.countOnly == true)
			return {ok: true, frames: n, total: perfTotal};
		var count = reqFrames < n ? reqFrames : n;
		if (count <= 0)
			return {ok: false, error: "no frames sampled yet"};
		var start = perfTotal - count;
		var slice = [for (i in 0...count) perfFrameMs[(start + i) % PERF_MAX_SAMPLES]];
		var sorted = slice.copy();
		sorted.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));
		var sum = 0.0;
		var h33 = 0;
		var h50 = 0;
		var drawSum = 0;
		var triSum = 0.0;
		for (i in 0...count) {
			var ms = slice[i];
			sum += ms;
			if (ms > 33.33) h33++;
			if (ms > 50.0) h50++;
			drawSum += perfDrawCalls[(start + i) % PERF_MAX_SAMPLES];
			triSum += perfTriangles[(start + i) % PERF_MAX_SAMPLES];
		}
		var avg = sum / count;
		return {
			ok: true,
			frames: count,
			total: perfTotal,
			peakSinceReset: perfPeak,
			saves: {count: saveCount, totalMs: saveTotalMs, maxMs: saveMaxMs},
			deal: {generationMs: perfGenerationMs, buildMs: perfBuildMs, firstRenderMs: perfRenderMs},
			fps: avg > 0 ? 1000.0 / avg : 0.0,
			frameMs: {
				avg: avg,
				p50: sorted[Std.int(count * 0.50)],
				p95: sorted[Std.int(Math.min(count - 1, Math.floor(count * 0.95)))],
				p99: sorted[Std.int(Math.min(count - 1, Math.floor(count * 0.99)))],
				max: sorted[count - 1],
				hitches33: h33,
				hitches50: h50
			},
			cpuMs: null,
			#if (debug && omjGpuProfile && hlsdl && !ios && !android)
			gpuMs: gpuSamples > 0 ? gpuElapsed / gpuSamples : null,
			gpuSamples: gpuSamples,
			#else
			gpuMs: null,
			#end
			drawCalls: Math.round(drawSum / count),
			visibleDrawCalls: null,
			shadowDrawCalls: null,
			objects: null,
			primitives: Math.round(triSum / count),
			tileShadowsSyncs: null
		};
	}

	function cmdPerfMemory(collect:Bool):Dynamic {
		#if hl
		if (collect)
			hl.Gc.major();
		var st = hl.Gc.stats();
		#end
		function count2d(node:h2d.Object):Int {
			var count = 1;
			for (i in 0...node.numChildren)
				count += count2d(node.getChildAt(i));
			return count;
		}
		function count3d(node:h3d.scene.Object):Int {
			var count = 1;
			for (i in 0...node.numChildren)
				count += count3d(node.getChildAt(i));
			return count;
		}
		return {
			ok: true,
			staticBytes: #if hl st.currentMemory #else null #end,
			totalAllocatedBytes: #if hl st.totalAllocated #else null #end,
			allocationCount: #if hl st.allocationCount #else null #end,
			collected: #if hl collect #else false #end,
			staticMaxBytes: null,
			vramBytes: null,
			objectCount: null,
			nodeCount: count2d(s2d) + count3d(s3d),
			orphanNodeCount: null,
			tilePoolSize: null
		};
	}

	#if (debug && sys)
	/** Registers the `game.*` debug app commands (eng-debug.md §7). **/
	function registerDebugCommands():Void {
		DebugRuntimeHost.registerAppCommand("app.info", "Engine, platform, renderer, window size, startupMs.",
			p -> dispatchDebugCommand("app.info", p), true);
		DebugRuntimeHost.registerAppCommand("game.state",
			"Game state: layout, seed, state, counters, selection, free pairs, app phase, open dialogs.",
			p -> dispatchDebugCommand("game.state", p), true);
		DebugRuntimeHost.registerAppCommand("game.newDeal",
			"Deals a new game at once behind the loading screen. Params: seed, layout, difficulty.",
			p -> dispatchDebugCommand("game.newDeal", p));
		DebugRuntimeHost.registerAppCommand("game.startCode",
			"Starts the game of a game code. Params: code.",
			p -> dispatchDebugCommand("game.startCode", p));
		DebugRuntimeHost.registerAppCommand("game.pick",
			"Clicks tile `index`. Params: index.",
			p -> dispatchDebugCommand("game.pick", p));
		DebugRuntimeHost.registerAppCommand("game.hint", "Presses Hint; returns the flashed pair.",
			p -> dispatchDebugCommand("game.hint", p));
		DebugRuntimeHost.registerAppCommand("game.undo", "Presses Undo.",
			p -> dispatchDebugCommand("game.undo", p));
		DebugRuntimeHost.registerAppCommand("game.solve",
			"Plays the stored solution through the click path. Params: maxMoves.",
			p -> dispatchDebugCommand("game.solve", p));
		DebugRuntimeHost.registerAppCommand("game.tileScreenPos",
			"Projected centre of tile `index`. Params: index.",
			p -> dispatchDebugCommand("game.tileScreenPos", p), true);
		DebugRuntimeHost.registerAppCommand("game.layouts", "All layouts of the catalog.",
			p -> dispatchDebugCommand("game.layouts", p), true);
		DebugRuntimeHost.registerAppCommand("game.creator",
			"Layout creator state.",
			p -> dispatchDebugCommand("game.creator", p), true);
		DebugRuntimeHost.registerAppCommand("game.updateCheck",
			"Startup update check (read-only).",
			p -> dispatchDebugCommand("game.updateCheck", p), true);
		DebugRuntimeHost.registerAppCommand("game.captureFrame",
			"Renders a frame and saves PNG at `path`. Params: path, layers.",
			p -> dispatchDebugCommand("game.captureFrame", p));
		DebugRuntimeHost.registerAppCommand("settings.set",
			"Live settings override. Params: theme, camera, locale, musicEnabled.",
			p -> dispatchDebugCommand("settings.set", p));
		DebugRuntimeHost.registerAppCommand("storage.reset",
			"Clears saved progress and match stats history.",
			p -> dispatchDebugCommand("storage.reset", p));
		DebugRuntimeHost.registerAppCommand("perf.sample",
			"Rolling frame timing and draw-call stats. Params: frames, reset.",
			p -> dispatchDebugCommand("perf.sample", p));
		DebugRuntimeHost.registerAppCommand("perf.memory",
			"GC / memory statistics. Optional collect forces a native major collection.",
			p -> dispatchDebugCommand("perf.memory", p));
		DebugRuntimeHost.registerAppCommand("camera.zoom",
			"Zooms as the wheel or a pinch does. Params: x, y (scene pixels, default centre), factor (above 1 zooms in), toX, toY (then pans the point at x, y there), reset.",
			p -> dispatchDebugCommand("camera.zoom", p));
		DebugRuntimeHost.registerAppCommand("game.nextMove",
			"A removable pair and where to click it. Params: strategy (solution, greedy).",
			p -> dispatchDebugCommand("game.nextMove", p), true);
		DebugRuntimeHost.registerAppCommand("game.codeFor",
			"The game code of a deal. Params: layout, seed, difficulty.",
			p -> dispatchDebugCommand("game.codeFor", p), true);
		DebugRuntimeHost.registerFailureDump("game", appState);

		playtests = new PlaytestRunner({
			capture: captureFrame,
			audit: () -> UiAudit.run(hudContext.layer, s2d.width, s2d.height, true)
				.concat(UiAudit.run(uiContext.layer, s2d.width, s2d.height, false)),
			info: () -> dispatchDebugCommand("app.info", {}),
			mobile: #if (android || ios) true #else false #end,
			suspend: playtestSuspend,
			reset: playtestReset,
			resume: playtestResume,
			showPanel: show -> gameDebug.setOpen(show)
		});
		DebugRuntimeHost.registerAppCommand("playtest.run",
			"Plays playtest scripts. Params: ids, sources (texts by id), dir, keepSaves.",
			p -> {
				var problem = playtests.start({ids: p.ids, sources: p.sources, dir: p.dir, keepSaves: p.keepSaves});
				return problem != null ? {ok: false, error: problem} : playtests.status();
			});
		// Check isolation on the game thread for every device command, including storage.reset.
		DebugRuntimeHost.registerAppCommand("playtest.session", "Drive a sandboxed autotest session.", function(p):Dynamic {
			if (!playtests.running || qenesis.core.UserDataSaves.sandbox == null || playtests.status().script != p.session)
				return {ok: false, error: "Autotest sandbox is not active"};
			if (p.command == "stop") {
				playtests.stop();
				return {ok: true};
			}
			return dispatchDebugCommand(p.command, p.params);
		});
		DebugRuntimeHost.registerAppCommand("playtest.progress",
			"Within a save sandbox only, reload progress or simulate a rejected write.", function(p):Dynamic {
				if (qenesis.core.UserDataSaves.sandbox == null || !playtests.running)
					return {ok: false, error: "Requires a sandboxed playtest"};
				if (p.reject == true) {
					if (!canSaveProgress())
						return {ok: false, error: "No resumable game"};
					var write = hxd.Save.writeSaveData;
					hxd.Save.writeSaveData = (_, _) -> throw "Simulated storage failure";
					var rejected = !saveProgress();
					hxd.Save.writeSaveData = write;
					return {ok: rejected};
				}
				var saved = Progress.load();
				if (saved == null)
					return {ok: false, error: "No saved progress"};
				startSavedGame(saved);
				return {ok: true};
			});
		DebugRuntimeHost.registerAppCommand("playtest.status", "Progress and verdicts of the playtests.",
			_ -> playtests.status(), true);
		DebugRuntimeHost.registerAppCommand("playtest.list", "The compiled-in playtest scripts.",
			_ -> {ok: true, scripts: [for (t in playtests.scripts()) {id: t.id, title: t.title, targets: t.targets, session: t.session}]}, true);
		DebugRuntimeHost.registerAppCommand("playtest.shot",
			"Saves a screenshot of the running playtest and audits the UI. Params: label, half, asBefore (must look like the last one).",
			p -> playtests.shot(Std.string(p.label), p.half == true, p.asBefore == true), true);
		DebugRuntimeHost.registerAppCommand("playtest.repack", "Moves the UI's pictures to a new texture, as the engine does after a while. Params: reset (draw them anew, as when the texture is full).", p -> {
			if (p.reset == true)
				qenesis.drawing.AtlasManager.resetAtlas();
			else
				qenesis.drawing.AtlasManager.defragment();
			return {ok: true};
		}, true);
		registerDebugPanel();
	}

	/** Plays the playtest scripts (`playtests/`), from the debug panel or `tools/playtest.py`. **/
	var playtests:PlaytestRunner;

	/** `QENOMJ_VSYNC=0`: frames do not wait for the display, so `update` paces them. **/
	var unsynced:Bool = false;

	/** The player's game while playtests run, and the settings to give back. **/
	var playtestProgress:Null<SavedProgress> = null;

	/**
		The debug panel: F12, or on a touch screen the engine's gesture (tap the top left corner,
		tap the top right one, hold the top left one) and then the panel's row in Debug Tools.
	**/
	function registerDebugPanel():Void {
		gameDebug.setContentLazy(() -> {
			var idle = () -> !playtests.running;
			var items:Array<qenesis.tools.debug.panel.GameDebugItem> = [
				Action({id: "playtest-all", label: "Run all", enabled: idle, run: () -> playtestFromPanel(null)}),
				Action({id: "playtest-stop", label: "Stop", enabled: () -> playtests.running, run: () -> playtests.stop()}),
				Readout({
					id: "playtest-status",
					text: () -> playtests.statusText,
					tone: () -> playtests.statusTone,
					wrap: true
				}),
				Header("Single playtests")
			];
			for (t in playtests.scripts())
				if (t.session == null && t.runsOn(#if (android || ios) true #else false #end))
					items.push(Action({id: "playtest-" + t.id, label: t.title, enabled: idle, run: () -> playtestFromPanel([t.id])}));
			return ({title: "OMJ Debug", minWidth: 480, tabs: [{id: "playtests", title: "Playtests", items: items}]} : qenesis.tools.debug.panel.GameDebugDef);
		});
	}

	function playtestFromPanel(ids:Null<Array<String>>):Void {
		var problem = playtests.start({ids: ids, fromPanel: true});
		if (problem != null)
			trace('[playtest] $problem');
	}

	/** Before the first playtest: keeps the game in progress (in memory; the saves are not touched). **/
	function playtestSuspend():Void {
		playtestProgress = null;
		if (!canSaveProgress())
			return;
		playtestProgress = Progress.capture(game, matchId);
	}

	/**
		The state every playtest starts from: no dialog, default settings in English, an empty
		creator, the shipped layouts, music on, and The Turtle with a fixed deal.
	**/
	function playtestReset():Void {
		var defaults = Settings.defaults();
		defaults.lang = 1;
		playtestApply(defaults);
		audio.setMusicEnabled(true);
		pendingDifficulty = -1;
		startNewGame(layoutById("the_turtle"), Int64.ofInt(1));
	}

	/** After the last playtest: the player's settings and game again. **/
	function playtestResume():Void {
		playtestApply(Settings.load());
		startSavedGame(playtestProgress != null ? playtestProgress : Progress.load());
		playtestProgress = null;
	}

	function playtestApply(next:SettingsData):Void {
		dialogs.closeAll();
		leaveCreator();
		creator.load(new LayoutModel(), "", null);
		creator.tool = Place;
		creatorPlayLayout = null;
		activeCustomLayout = null;
		scanLayouts();
		loadSavedLayouts();
		lastLayoutByMode = new Map();
		hudMode = null;
		currentLayout = defaultLayoutFor(Mahjong);
		settingsShownFullScreen = settings.fullScreen;
		applySettings(next);
		cameraRig.resetStart();
	}
	#end

	#if hlsdl
	/**
		`game.captureFrame`: renders the frame (3D only, or 3D + HUD when `withHud`) into the
		default framebuffer, reads it back with glReadPixels before any present and saves it
		as PNG at `path`. Runs from the debug dispatch in `update`, outside `engine.render`,
		like DebugScreenshotService; the next regular frame clears and redraws the back buffer,
		and this one is never presented.

		The read is `h3d.Engine.captureMainBuffer` (SDK fix 608581a8): it applies the target
		the renderer popped lazily, then reads framebuffer 0 / GL_BACK as RGBA, top row first.
		Reading the window's framebuffer resolves its multisampling, so the PNG has the same
		edge antialiasing as the window. Alpha is forced to 255.
		@return [width, height] of the capture (the window's drawable size).
	**/
	function captureBackBuffer(path:String, withHud:Bool):Array<Int> {
		if (!engine.begin())
			throw "unable to begin rendering";
		var pixels:hxd.Pixels;
		try {
			if (withHud)
				render(engine);
			else
				renderDebugScene3d(engine);
			pixels = engine.captureMainBuffer();
		} catch (e:Dynamic) {
			engine.end();
			throw e;
		}
		engine.end();
		var bytes = pixels.bytes;
		for (i in 0...pixels.width * pixels.height)
			bytes.set(i * 4 + 3, 255);
		sys.io.File.saveBytes(path, pixels.toPNG());
		return [pixels.width, pixels.height];
	}
	#end

	/** JSON summary for the debug commands. **/
	function appState():Dynamic {
		return {
			ok: true,
			phase: Std.string(phase),
			game: game != null ? game.debugState() : null,
			dialogOpen: dialogs.isOpen,
			menuVisible: hud.isMenuVisible(),
			music: audio.currentTrack,
			musicPlaying: audio.isMusicPlaying(),
			#if (debug && sys)
			sandbox: qenesis.core.UserDataSaves.sandbox,
			musicPosition: audio.musicPosition(),
			#end
			theme: settings.theme,
			settings: settings,
			uiScale: uiContext.uiScale,
			screen: {w: engine.width, h: engine.height},
			rotated: WebViewport.rotated,
			lite: LITE,
			settled: isSettled(),
			updateDialogOpen: dialogs.isUpdateOpen,
			matchId: matchId,
			gameCode: gameCode(),
			codeEntryOpen: dialogs.isCodeEntryOpen,
			resultClosed: resultClosed,
			matchStatsOpen: dialogs.isMatchStatsOpen,
			historyOpen: dialogs.isHistoryOpen,
			aboutOpen: dialogs.isAboutOpen,
			historyCount: StatsHistory.load().length
		};
	}

	/** Seed from a JSON value: a number or a decimal string; null when invalid. **/
	static function parseSeed(v:Dynamic):Null<Int64> {
		try {
			if (Std.isOfType(v, String))
				return Seed.parse(v);
			if (Std.isOfType(v, Int) || Std.isOfType(v, Float)) {
				var f:Float = v;
				if (Math.isNaN(f) || f != Math.ffloor(f) || f < 0 || f > 4294967295.0)
					return null;
				return Int64.fromFloat(f);
			}
		} catch (e:Dynamic) {}
		return null;
	}
	#end

	/**
		Entry point. Requests multisampling through `h3d.Engine.ANTIALIASING` before hxd.App
		creates the window and the engine:
		- html5: it becomes the WebGL context's `antialias` flag;
		- hl (SDL/OpenGL): hxd.Window applies it to the window's GL framebuffer and, when the
		  driver refuses the window or GL context, retries with fewer samples (8x, 4x, 2x, then
		  none) with one traced warning (SDK fix ba953cfa). `Engine.sampleCount` reports the
		  count obtained (`game.captureFrame` replies with it).

		The environment variable `QENOMJ_MSAA` (sys targets) overrides the sample count, e.g.
		`QENOMJ_MSAA=0` to run without MSAA, or a large value to exercise the fallback. In debug
		desktop builds `QENOMJ_VSYNC=0` keeps the game running while the display sleeps.
		On hl, `QENOMJ_LITE=1` / `=0` selects the lite / full scene (see `LITE`) and the window
		opens at `-D windowSize` 1920x1080 as Godot (project.godot:42-43), fitted to the display's
		usable area keeping the aspect by the SDK's `-D windowFitDisplay=aspect` (buildingtool.json);
		the SDK's `QENESIS_WINDOW_SIZE=WxH` forces an exact size (captures).
	**/
	static function main():Void {
		#if (hlsdl && (android || ios))
		sdl.Sdl.setHint("SDL_ORIENTATIONS", "LandscapeLeft LandscapeRight");
		#end
		#if (hl && !android && !ios)
		if (qenesis.core.LaunchArgs.get("sandbox") == null) {
			var directory = qenesis.core.UserDataSaves.installForApp(haxe.macro.Compiler.getDefine("userDataApp"));
			LITE = Settings.load().lowGraphics;
			qenesis.core.UserDataSaves.release(directory);
		}
		var lite = Sys.getEnv("QENOMJ_LITE");
		if (lite == "1")
			LITE = true;
		else if (lite == "0")
			LITE = false;
		#end
		var samples = LITE ? MSAA_SAMPLES_LITE : MSAA_SAMPLES;
		#if sys
		// The Apple GL driver negotiates four samples. Requesting eight forced SDL
		// to discard the window and create a second one at every full-mode launch.
		if (Sys.systemName() == "Mac")
			samples = 4;
		var env = Sys.getEnv("QENOMJ_MSAA");
		if (env != null && Std.parseInt(env) != null)
			samples = Std.parseInt(env);
		#end
		h3d.Engine.ANTIALIASING = samples > 1 ? samples : 0;
		#if js
		WebViewport.install();
		#end
		new App();
	}
}
