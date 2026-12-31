package qenomj;

import hxd.Key;
import qenesis.core.VirtualInput;

/**
	The key held for a shortcut such as undo: Ctrl on every computer, and also Cmd on an Apple one.

	Elsewhere the same key codes are the Windows and Menu keys, which must not count: the system
	can take their release, and a key that stays "held" would block the plain shortcuts (H, Tab).
**/
class CommandKey {
	/** Ctrl; the left and right codes are what desktop windows report besides the plain one. **/
	static final CTRL:Array<Int> = [Key.CTRL, Key.LCTRL, Key.RCTRL];

	/** Cmd in a desktop or mobile window: left and right. **/
	static final CMD:Array<Int> = [Key.LEFT_WINDOW_KEY, Key.RIGHT_WINDOW_KEY];

	/** Cmd in a browser: left and right in Chrome and Safari, then both in Firefox. **/
	static final CMD_WEB:Array<Int> = [91, 93, 224];

	/** The codes that count on this device. **/
	static final CODES:Array<Int> = codesFor(isApple(), #if js true #else false #end);

	/**
		The key codes that count as the command key.
		@param apple whether the device is a Mac, an iPhone or an iPad.
		@param web whether the codes come from a browser.
	**/
	public static function codesFor(apple:Bool, web:Bool):Array<Int> {
		return apple ? CTRL.concat(web ? CMD_WEB : CMD) : CTRL;
	}

	/** Whether the command key is held. @param codes the codes that count; this device's by default. **/
	public static function isHeld(input:VirtualInput, ?codes:Array<Int>):Bool {
		for (code in codes ?? CODES)
			if (input.isKeyDown(code))
				return true;
		return false;
	}

	/**
		Forgets a held command key. Call it when the window loses the focus: another window gets
		the release then (Cmd+Tab), and every later Z would undo.
	**/
	public static function release(input:VirtualInput, ?codes:Array<Int>):Void {
		for (code in codes ?? CODES)
			if (input.isKeyDown(code))
				input.releaseKey(code);
	}

	/** Whether this device has an Apple keyboard layout, by its system's name. **/
	static function isApple():Bool {
		#if js
		return js.Browser.supported && isApplePlatform(js.Browser.navigator.platform);
		#elseif ios
		return true;
		#elseif sys
		return isApplePlatform(Sys.systemName());
		#else
		return false;
		#end
	}

	/** Whether `name`, from `navigator.platform` or `Sys.systemName`, is a Mac, an iPhone or an iPad. **/
	public static function isApplePlatform(name:Null<String>):Bool {
		return name != null && ~/^(Mac|iPhone|iPad|iPod)/.match(name);
	}
}
