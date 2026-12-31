package qenomj.ui;

/**
	A layout's name as the game draws it. Players name layouts as they like, and neither font has
	emoji: each UTF-16 unit without a glyph is drawn as "?", so one emoji would show as two or more.
**/
class LayoutName {
	static inline var JOINER:Int = 0x200D;
	static inline var KEYCAP:Int = 0x20E3;

	/**
		`name` with one "?" for each emoji, also for one made of several characters (a flag, a
		family, a skin colour). Everything else stays: a letter that a font lacks is a "?" or a
		plain letter already. Only for display; the stored name keeps its emoji.
	**/
	public static function shown(name:String):String {
		var out = new StringBuf();
		var i = 0;
		while (i < name.length) {
			var end = emojiEnd(name, i);
			if (end > i) {
				out.add("?");
				i = end;
			} else
				out.addSub(name, i++, 1);
		}
		return out.toString();
	}

	/** Where the emoji that starts at `at` ends, or `at` when none does. Any character of two units counts as one. **/
	public static function emojiEnd(name:String, at:Int):Int {
		var first = codeAt(name, at);
		var end = at + units(first);
		var next = codeAt(name, end);
		if (isFlagLetter(first))
			return isFlagLetter(next) ? end + 2 : end;
		if (first < 0x10000) {
			var keycap = next == KEYCAP || (isStyle(next) && codeAt(name, end + 1) == KEYCAP);
			if (!keycap && (first < 0x80 || (!isStyle(next) && !isSkin(next))))
				return at;
		}
		while (true) {
			if (isStyle(next) || next == KEYCAP || isSkin(next) || isTag(next))
				end += units(next);
			else if (next == JOINER && end + 1 < name.length)
				end += 1 + units(codeAt(name, end + 1));
			else
				return end;
			next = codeAt(name, end);
		}
	}

	/** The character at `i`, two units joined into one code; -1 past the end. **/
	static function codeAt(name:String, i:Int):Int {
		if (i >= name.length)
			return -1;
		var code = StringTools.fastCodeAt(name, i);
		if (code < 0xD800 || code > 0xDBFF || i + 1 >= name.length)
			return code;
		var low = StringTools.fastCodeAt(name, i + 1);
		return low < 0xDC00 || low > 0xDFFF ? code : ((code - 0xD800) << 10) + (low - 0xDC00) + 0x10000;
	}

	static inline function units(code:Int):Int {
		return code >= 0x10000 ? 2 : 1;
	}

	static inline function isFlagLetter(code:Int):Bool {
		return code >= 0x1F1E6 && code <= 0x1F1FF;
	}

	/** The invisible marks that ask for the plain or the coloured picture of the character before them. **/
	static inline function isStyle(code:Int):Bool {
		return code == 0xFE0E || code == 0xFE0F;
	}

	static inline function isSkin(code:Int):Bool {
		return code >= 0x1F3FB && code <= 0x1F3FF;
	}

	/** The invisible letters that name the region of a flag. **/
	static inline function isTag(code:Int):Bool {
		return code >= 0xE0020 && code <= 0xE007F;
	}
}
