package qenomj.ui;

import qenomj.App;
import qenomj.core.LayoutInfo;
import qenesis.uielements.core.LocalizationManager;
import qenesis.uielements.core.LocalizationManager.LanguageData;
import qenesis.uielements.core.LocalizationManager.TranslationItem;
import qenesis.uielements.core.UIContext;

/**
	Language selection and translation lookup.

	Ports `Manager.update_language` / the locale part of `scripts/manager.gd` and
	`scripts/settings.gd` `_ready`. Keys are the English source strings (column `id` of
	`locales/translations.csv`), as in Godot; the converted tables live in
	`res/qenomj/lang/qenomj_<code>.json` (`LanguageData`).

	Fix of Godot bug #6 (proto-logic.md §7): auto-detection matches the language prefix
	("ru_RU", "ru-RU" → "ru") instead of the exact locale string.
**/
class Lang {
	/** Codes of the languages that have a table. Index + 1 = settings value (1 en, 2 ru). **/
	public static var SUPPORTED(default, never):Array<String> = ["en", "ru", "de", "fr", "it", "es", "pt", "sr"];

	/** Native names in Settings. Serbian uses the Latin alphabet for every sr locale. **/
	public static var LANGUAGE_NAMES(default, never):Map<String, String> = [
		"en" => "English", "ru" => "Русский", "de" => "Deutsch", "fr" => "Français",
		"it" => "Italiano", "es" => "Español", "pt" => "Português", "sr" => "Srpski (latinica)"
	];

	/** Code of the active language. **/
	public static var current(default, null):String = "en";

	/** The localization manager of the context passed to the last `set`, used by `tr`. **/
	static var manager:Null<LocalizationManager> = null;

	/** Every localization manager `set` has filled, so `setLayoutNames` reaches them all. **/
	static var managers:Array<LocalizationManager> = [];

	/** The active language's table as loaded (`load`), without the layout names. **/
	static var table:Null<LanguageData> = null;

	/** Layout names in other languages (`setLayoutNames`): name => (language code => name). **/
	static var layoutNames:Map<String, Map<String, String>> = new Map();

	/**
		Activates a language: loads `qenomj/lang/qenomj_<code>.json` into
		`ctx.localizationManager` (which re-localizes every widget) and calls
		`UiStyle.apply` so the theme font matches the language.
		@param ctx the UI context.
		@param setting 0 auto (`hxd.System.lang` prefix, fallback "en"), otherwise one-based index in SUPPORTED.
	**/
	public static function set(ctx:UIContext, setting:Int):Void {
		var code = codeFor(setting);
		var data = load(code);
		if (data == null && code != "en") {
			code = "en";
			data = load(code);
		}
		current = code;
		manager = ctx.localizationManager;
		if (managers.indexOf(manager) < 0)
			managers.push(manager);
		table = data;
		UiStyle.apply(ctx, code);
		apply(manager);
	}

	/**
		Sets the names layouts give themselves in other languages (`LayoutInfo.names`, from a
		map's `@name[<code>]` details), keyed by the layout's `name`, and re-localizes every
		widget. They translate that name where the language table has no entry for it: a
		table entry (a shipped layout, a UI string) always wins, so a player's layout cannot
		rename a button. When two layouts share a name, the first given wins.
		@param layouts every layout that can be shown.
	**/
	public static function setLayoutNames(layouts:Array<LayoutInfo>):Void {
		layoutNames = new Map();
		for (l in layouts)
			if (!layoutNames.exists(l.name) && l.names.keys().hasNext())
				layoutNames.set(l.name, l.names);
		for (m in managers)
			apply(m);
	}

	/**
		Fills `target` with the active table plus the layout names of the active language
		(`setLayoutNames`) that the table does not translate.
	**/
	static function apply(target:LocalizationManager):Void {
		var items:Array<TranslationItem> = table != null ? table.translations.copy() : [];
		var known = new Map<String, Bool>();
		for (it in items)
			known.set(it.key, true);
		for (name => byLang in layoutNames) {
			var value = byLang.get(current);
			if (value != null && !known.exists(name))
				items.push({key: name, value: value});
		}
		if (table == null && items.length == 0)
			return;
		target.setLanguage({lang: table != null ? table.lang : current, translations: items});
	}

	/**
		The language code a settings value selects (no side effects).
		@param setting 0 auto, one-based index in SUPPORTED; out of range means auto.
	**/
	public static function codeFor(setting:Int):String {
		if (setting >= 1 && setting <= SUPPORTED.length)
			return SUPPORTED[setting - 1];
		return detect();
	}

	/**
		The system language if it is supported, else "en". Compares only the language prefix
		of `hxd.System.lang` ("ru", "ru_RU", "ru-RU" → "ru").
	**/
	public static function detect():String {
		var sys:String = null;
		try {
			sys = hxd.System.lang;
		} catch (e:Dynamic) {
			sys = null;
		}
		return matchLanguage(sys);
	}

	/**
		Maps a locale string to a supported code by its two-letter prefix, "en" when unknown.
		Pure helper of `detect`, exposed for tests.
		@param locale e.g. "ru_RU", "en-US", "ru"; null gives "en".
	**/
	public static function matchLanguage(locale:Null<String>):String {
		if (locale == null || locale.length < 2)
			return "en";
		var prefix = locale.substr(0, 2).toLowerCase();
		return SUPPORTED.indexOf(prefix) >= 0 ? prefix : "en";
	}

	/**
		Translates a key with the active table; returns the key itself when it is missing
		or before the first `set`.
		@param key English source string.
		@param values numbers for the "(0)", "(1)", ... of the text and its plural forms
		"[0:tile|tiles]". Not for names: the engine translates the values too (see `App.format`).
	**/
	public static function tr(key:String, ?values:Array<Dynamic>):String {
		return manager == null ? key : manager.get(key, values);
	}

	/** An explicit translation may be identical to the source, for example "Robot". **/
	public static function hasTranslation(key:String):Bool {
		if (table != null)
			for (item in table.translations)
				if (item.key == key)
					return true;
		return false;
	}

	/**
		The text for an error message, to be shown to the player. Errors are thrown with technical
		English messages; the ones a player can act on have an entry in the language tables. Any
		other gives `fallback`. The message itself goes to the log.
		@param message the message of the error.
		@param fallback key of the text for a message without an entry.
	**/
	public static function reason(message:Null<String>, fallback:String = "Unknown error."):String {
		trace('Error shown to the player: $message');
		return tr(hasTranslation(message) ? message : fallback);
	}

	/**
		Reads and parses a language table, unescaping the literal `\n` sequences the Godot CSV
		stored in `about_text` (Godot called `c_unescape()` on it). Null when the file is
		missing or unreadable.
	**/
	static function load(code:String):Null<LanguageData> {
		var path = 'qenomj/lang/qenomj_$code.json';
		try {
			if (!hxd.Res.loader.exists(path))
				return null;
			var parsed:Dynamic = haxe.Json.parse(hxd.Res.load(path).toText());
			var items:Array<Dynamic> = parsed.translations;
			var out:Array<TranslationItem> = [];
			if (items != null) {
				for (it in items) {
					var key:String = it.key;
					var value:String = it.value;
					if (key == null || value == null)
						continue;
					if (key == "about_text")
						value = StringTools.replace(value, "{version}", App.VERSION);
					out.push({key: key, value: unescape(value)});
				}
			}
			var lang:String = parsed.lang != null ? parsed.lang : code;
			return {lang: lang, translations: out};
		} catch (e:Dynamic) {
			trace('Lang: cannot load $path: $e');
			return null;
		}
	}

	/** Replaces the two-character sequences `\n` and `\t` with real newline / tab. **/
	static function unescape(s:String):String {
		if (s.indexOf("\\") < 0)
			return s;
		return StringTools.replace(StringTools.replace(s, "\\n", "\n"), "\\t", "\t");
	}
}
