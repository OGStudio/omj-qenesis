package qenomj.ui;

/** Settings edited by the settings window. */
typedef SettingsData = {
	/** Language selection, with zero for the system language. */
	lang:Int,
	/** Selected tile theme index. */
	theme:Int,
	/** Index into ScenePreset.OPTIONS. */
	scene:Int,
	/** Whether to use low graphics mode on the next launch. */
	lowGraphics:Bool,
	/** Whether the game uses fullscreen display. */
	fullScreen:Bool,
	/** Difficulty from 0 (Relaxing) to 3 (Hard) for new deals. */
	difficulty:Int,
	/** Pointer-driven camera strength. */
	camera:CameraMode,
	/** Sound effects volume as a percentage of the original mix. */
	sounds:Int,
	/** Music volume as a percentage of the original mix. */
	music:Int
}
