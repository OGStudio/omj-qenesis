package qenomj;

enum LinkShareResult {
	/** The platform accepted the share request. */
	Shared;
	/** The user dismissed the browser share sheet. */
	Cancelled;
	/** The text was copied to the clipboard. */
	Copied;
	/** Sharing and the clipboard fallback failed. */
	Failed;
}

/** Platform operations for self-contained share links. **/
class LinkShare {
	/** Copies a link and reports the clipboard result. */
	public static function copy(url:String, done:LinkShareResult->Void):Void {
		Clipboard.copy(url, ok -> done(ok ? Copied : Failed));
	}

	#if (hl && (qenesis_android || qenesis_ios))
	/** Sends a link or portable code through the native sheet, with a clipboard fallback. */
	public static function sendNative(text:String, done:LinkShareResult->Void):Void {
		if (qenomj.editor.MobileLayoutShare.shareText(text))
			done(Shared);
		else
			copy(text, done);
	}
	#end

	#if js
	/** Reports the initial fragment and every later change. Returns a listener cleanup. **/
	public static function watch(onFragment:String->Void):Void->Void {
		var window = js.Browser.window;
		function onChange(?event:js.html.Event):Void {
			onFragment(window.location.hash);
		}
		window.addEventListener("hashchange", onChange);
		onChange();
		return () -> window.removeEventListener("hashchange", onChange);
	}

	/** Whether the browser exposes the Web Share API. */
	public static function browserAvailable():Bool {
		return Reflect.isFunction(Reflect.field(js.Browser.navigator, "share"));
	}

	/** Call from a click to preserve the user activation required by Web Share and Clipboard. **/
	public static function send(url:String, done:LinkShareResult->Void):Void {
		var navigator = js.Browser.navigator;
		var share = Reflect.field(navigator, "share");
		if (Reflect.isFunction(share)) {
			try {
				var pending:js.lib.Promise<Dynamic> = Reflect.callMethod(navigator, share, [{url: url}]);
				pending.then(_ -> done(Shared), error -> {
					if (error != null && error.name == "AbortError")
						done(Cancelled);
					else
						copy(url, done);
				});
				return;
			} catch (_:Dynamic) {}
		}
		copy(url, done);
	}
	#end
}
