package qenomj;

/**
	Copying text to the system clipboard (the match statistics "Copy code" button). Desktop:
	SDL's clipboard (`hxd.System.setClipboardText`). Web: `navigator.clipboard.writeText`,
	which only works on https or localhost; elsewhere, and when the browser refuses, the
	older `document.execCommand("copy")` from a hidden text area.
**/
class Clipboard {
	/** Copies `text`; `done(ok)` is called once it is known whether it worked (on js, later). **/
	public static function copy(text:String, done:Bool->Void):Void {
		#if js
		var clipboard = js.Browser.navigator.clipboard;
		if (clipboard != null) {
			try {
				clipboard.writeText(text).then(function(_) done(true)).catchError(function(_) done(copyWithTextArea(text)));
				return;
			} catch (e:Dynamic) {}
		}
		done(copyWithTextArea(text));
		#else
		var ok = try hxd.System.setClipboardText(text) catch (e:Dynamic) false;
		done(ok);
		#end
	}

	#if js
	static function copyWithTextArea(text:String):Bool {
		var doc = js.Browser.document;
		var area = doc.createTextAreaElement();
		area.value = text;
		area.style.position = "fixed";
		area.style.opacity = "0";
		doc.body.appendChild(area);
		area.select();
		var ok = try doc.execCommand("copy") catch (e:Dynamic) false;
		area.remove();
		return ok;
	}
	#end
}
