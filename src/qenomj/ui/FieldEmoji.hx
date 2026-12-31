package qenomj.ui;

/**
	Puts one character in the place of each emoji of a text and back, for `TextField`. The
	characters are private ones, which no font of the game has, so each is drawn as one "?".
**/
class FieldEmoji {
	static inline var FIRST:Int = 0xE000;
	static inline var LAST:Int = 0xF8FF;

	/** What the characters from `FIRST` on stand for. Only grows: the field's undo steps keep using them. **/
	final known:Array<String> = [];

	/** Creates the parser for emoji embedded in field labels. */
	public function new() {}

	/** `text` with one private character for each emoji, and for each private character it already has. **/
	public function encode(text:String):String {
		var out = new StringBuf();
		var i = 0;
		while (i < text.length) {
			var end = LayoutName.emojiEnd(text, i);
			if (end == i && isPrivate(StringTools.fastCodeAt(text, i)))
				end++;
			if (end > i) {
				out.add(characterFor(text.substring(i, end)));
				i = end;
			} else
				out.addSub(text, i++, 1);
		}
		return out.toString();
	}

	/** The real text of an encoded one. **/
	public function decode(text:String):String {
		if (known.length == 0)
			return text;
		var out = new StringBuf();
		for (i in 0...text.length) {
			var code = StringTools.fastCodeAt(text, i);
			if (isPrivate(code))
				out.add(known[code - FIRST]);
			else
				out.addSub(text, i, 1);
		}
		return out.toString();
	}

	/** A text with more different emoji than there are private characters gets a real "?" for the rest. **/
	function characterFor(emoji:String):String {
		var index = known.indexOf(emoji);
		if (index < 0) {
			if (FIRST + known.length > LAST)
				return "?";
			index = known.push(emoji) - 1;
		}
		return String.fromCharCode(FIRST + index);
	}

	static inline function isPrivate(code:Int):Bool {
		return code >= FIRST && code <= LAST;
	}
}
