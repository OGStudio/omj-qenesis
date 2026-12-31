package qenomj.ui;

import qenesis.uielements.core.FontUtil.resolveFont;
import qenesis.uielements.widgets.InputField;

/**
	A single-line `InputField` in the game's font at `UiStyle.TEXT_SIZE`. The engine field
	takes the theme's default text size and ignores a `fontSize` in its style overrides, which
	left the save dialog's name tiny next to the 32 px labels.

	The engine field also takes each UTF-16 unit for a character, so one key press would delete
	half an emoji. Here it edits a text with one character for each emoji (`FieldEmoji`); `text`
	and the clipboard have the real one, `onChange` passes the edited one.
**/
class TextField extends InputField {
	/** Font that stays whatever the language (`UiStyle.fontFor`), or null for the language's. **/
	var fixedFont:Null<qenesis.uielements.types.FontChoice>;

	final emoji = new FieldEmoji();

	/** @param fixedFont a font to keep in every language, e.g. for a name typed in another language. **/
	public function new(width:Float, height:Float, ?fixedFont:qenesis.uielements.types.FontChoice) {
		super("", 0, 0, width, height, UiStyle.inputField());
		this.fixedFont = fixedFont;
		applyFont();
	}

	override private function onThemeChanged():Void {
		super.onThemeChanged();
		applyFont();
	}

	function applyFont():Void {
		if (textDisplay != null)
			textDisplay.font = resolveFont(null, UiStyle.TEXT_SIZE, fixedFont ?? UiStyle.currentFont, themeManager);
	}

	override private function get_text():String {
		return emoji.decode(_text);
	}

	override private function set_text(value:String):String {
		super.set_text(emoji.encode(value));
		return value;
	}

	override private function insertAtSelectionOrCaret(txt:String):Void {
		super.insertAtSelectionOrCaret(emoji.encode(txt));
	}

	override private function writeClipboardText(txt:String, ?onComplete:Bool->Void):Void {
		super.writeClipboardText(emoji.decode(txt), onComplete);
	}
}
