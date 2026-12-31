package qenomj.ui;

/**
	Receives the player's HUD actions. Implemented by the application (`qenomj.App`), which
	owns the game; the HUD itself never touches game state.

	Ports the signal connections of `ui/playscreen.tscn` / `scripts/playscreen.gd`
	(`_on_HintButton_pressed`, `_on_UndoButton_pressed`, `_on_SettingsButton_pressed`,
	`_on_ExitButton_pressed` and the layout buttons bound to `Manager.restart`).
**/
interface HudListener {
	/** The Hint button was pressed (`_on_HintButton_pressed`). **/
	function onHint():Void;

	/** The Undo button was pressed (`_on_UndoButton_pressed`). **/
	function onUndo():Void;

	/** The Settings button was pressed (`_on_SettingsButton_pressed`). **/
	function onSettings():Void;

	/** The Statistics button was pressed (opens the statistics window; an addition). **/
	function onStats():Void;

	/** The Exit button was pressed (`_on_ExitButton_pressed`, desktop only). **/
	function onExit():Void;

	/** A game mode was picked in the Mode submenu. @param id the mode id ("mahjong" / "shisen"). **/
	function onModeChosen(id:String):Void;

	/** A layout was picked in the Layout submenu (`Manager.restart(layout)`). @param id the layout id from the catalog. **/
	function onLayoutChosen(id:String):Void;

	/** The Previous (-1) or Next (1) track button was pressed. **/
	function onMusicStep(direction:Int):Void;

	/** The Play/Stop button was pressed. **/
	function onMusicToggle():Void;

	/** Layout creator: the tool button was pressed (next tool: Place, Remove, Camera). **/
	function onCreatorTool():Void;

	/** Layout creator: Clear was pressed. **/
	function onCreatorClear():Void;

	/** Layout creator: Play was pressed (play the layout being created). **/
	function onCreatorPlay():Void;

	/** Layout creator: Save was pressed. **/
	function onCreatorSave():Void;
}
