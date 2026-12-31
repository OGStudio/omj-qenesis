package qenomj.editor;

/** Text sharing and incoming layout links for the Android and iOS builds. */
class MobileLayoutShare {
	/** Whether native layout sharing is compiled in. */
	public static var available(get, never):Bool;

	static function get_available():Bool {
		return #if (hl && (qenesis_android || qenesis_ios)) true #else false #end;
	}

	/** Presents the system share sheet. Dismissing the sheet has no effect on the app. */
	public static function shareText(text:String):Bool {
		#if (hl && (qenesis_android || qenesis_ios))
		return text != null && text != "" && shareNative(@:privateAccess text.toUtf8());
		#else
		return false;
		#end
	}

	/** Returns one queued link, including its fragment. Poll on the app thread once the UI is ready. */
	public static function takeIncomingLink():Null<String> {
		#if (hl && (qenesis_android || qenesis_ios))
		var bytes = takeNative();
		return bytes == null ? null : @:privateAccess String.fromUTF8(bytes);
		#else
		return null;
		#end
	}

	#if (hl && (qenesis_android || qenesis_ios))
	@:hlNative(#if qenesis_android "qenomj_android" #else "qenomj_ios" #end, "share_text")
	static function shareNative(text:hl.Bytes):Bool {
		return false;
	}

	@:hlNative(#if qenesis_android "qenomj_android" #else "qenomj_ios" #end, "take_layout_link")
	static function takeNative():hl.Bytes {
		return null;
	}
	#end
}
