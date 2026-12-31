package qenomj.editor;

/** Selects the base URL for layout and challenge links. */
class LayoutShareUrl {
	/** Returns the configured sharing URL, current web app URL, or null. */
	public static function base():Null<String> {
		var configured = LayoutCode.cleanBaseUrl(haxe.macro.Compiler.getDefine("layoutShareUrl"));
		if (configured != null)
			return configured;
		#if js
		return LayoutCode.cleanBaseUrl(js.Browser.location.href);
		#else
		return null;
		#end
	}
}
