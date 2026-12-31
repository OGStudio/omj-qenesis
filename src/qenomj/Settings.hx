package qenomj;

import qenomj.ui.Lang;
import qenomj.ui.SettingsData;

/**
	Persistent player settings.

	Ports `manager.gd` `load_settings` / `save_settings` (Godot `ConfigFile` at
	`user://omj.cfg`, i.e. `%APPDATA%\OhMahJong\omj.cfg` on Windows) with `hxd.Save`
	(gap.md b6):
	- hl: file `omj.sav` in the per-user directory of `OhMahJong`. The `qenomj` entry's
	  `-D userDataApp=OhMahJong` define makes `UIApp.loadAssets`, which runs before `init`
	  loads the settings, route `hxd.Save` there (SDK `qenesis.core.UserDataSaves`):
	  `%APPDATA%\OhMahJong` on Windows, `~/Library/Application Support/OhMahJong` on macOS,
	  `$XDG_DATA_HOME/OhMahJong` or `~/.local/share/OhMahJong` on Linux, as Godot's
	  `user://`; the working directory when it does not resolve. The directory is created
	  on the first save;
	- js: `localStorage` key `omj` (hxd.Save's default on js).

	The stored value extends `SettingsData` with a stable language code. Missing fields are filled from
	`defaults()` by `hxd.Save.load`, and every field is range-checked after loading, so a
	damaged or older file never yields invalid settings.
**/
class Settings {
	/** hxd.Save name (file `omj.sav` / localStorage key `omj`), as Godot's `omj.cfg`. **/
	public static inline var SAVE_NAME = "omj";

	/** Keep the platform graphics default and original audio mix for older saves. **/
	public static function defaults():SettingsData {
		return {
			lang: 0,
			theme: 0,
			scene: 0,
			lowGraphics: #if js true #else false #end,
			fullScreen: false,
			difficulty: 2,
			camera: CameraMode.Off,
			sounds: 100,
			music: 100
		};
	}

	/** Loads the saved settings, or the defaults when there are none (or they are unreadable). **/
	public static function load():SettingsData {
		var d = defaults();
		var raw:Dynamic = null;
		try {
			raw = hxd.Save.load(defaults(), SAVE_NAME);
		} catch (e:Dynamic) {
			raw = null;
		}
		if (raw == null)
			return d;
		return {
			lang: savedLanguage(raw),
			theme: intField(raw, "theme", 0, TileTheme.OPTIONS.length - 1, d.theme),
			scene: ScenePreset.indexForSaveId(intField(raw, "scene", 0, 0x7fffffff, 0)),
			lowGraphics: boolField(raw, "lowGraphics", d.lowGraphics),
			fullScreen: boolField(raw, "fullScreen", d.fullScreen),
			difficulty: intField(raw, "difficulty", 0, 3, d.difficulty),
			camera: intField(raw, "camera", CameraMode.Off, CameraMode.Strong, d.camera),
			sounds: intField(raw, "sounds", 0, 100, d.sounds),
			music: intField(raw, "music", 0, 100, d.music)
		};
	}

	/** Saves `d` ("Apply settings", settings.gd `apply` → manager.gd `save_settings`). **/
	public static function save(d:SettingsData):Void {
		var value:{> SettingsData, langCode:String} = {
			langCode: d.lang == 0 ? "auto" : Lang.SUPPORTED[d.lang - 1],
			lang: d.lang,
			theme: d.theme,
			scene: ScenePreset.OPTIONS[d.scene].saveId,
			lowGraphics: d.lowGraphics,
			fullScreen: d.fullScreen,
			difficulty: d.difficulty,
			camera: d.camera,
			sounds: d.sounds,
			music: d.music
		};
		try {
			hxd.Save.save(value, SAVE_NAME);
		} catch (e:Dynamic) {
			trace('Settings: cannot save: $e');
		}
	}

	static function savedLanguage(raw:Dynamic):Int {
		var code:Dynamic = Reflect.field(raw, "langCode");
		if (Std.isOfType(code, String))
			return Lang.SUPPORTED.indexOf(code) + 1;
		return intField(raw, "lang", 0, Lang.SUPPORTED.length, 0);
	}

	static function intField(o:Dynamic, name:String, lo:Int, hi:Int, def:Int):Int {
		var v:Dynamic = Reflect.field(o, name);
		if (!Std.isOfType(v, Int))
			return def;
		var i:Int = v;
		return (i < lo || i > hi) ? def : i;
	}

	static function boolField(o:Dynamic, name:String, def:Bool):Bool {
		var v:Dynamic = Reflect.field(o, name);
		return Std.isOfType(v, Bool) ? (v : Bool) : def;
	}
}
