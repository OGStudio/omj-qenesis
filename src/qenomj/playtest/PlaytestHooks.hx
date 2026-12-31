package qenomj.playtest;

#if (debug && sys)
/** What `PlaytestRunner` needs from the application. **/
typedef PlaytestHooks = {
	/** Renders the current frame, 3D and UI, and reads it (RGBA, top row first). **/
	var capture:Void->hxd.Pixels;

	/** Layout mistakes of the UI on screen (`UiAudit`). **/
	var audit:Void->Array<String>;

	/** `app.info`, stored in the report. **/
	var info:Void->Dynamic;

	/** Whether this is a phone or tablet build. **/
	var mobile:Bool;

	/** Remembers the player's running game, before the saves are redirected. **/
	var suspend:Void->Void;

	/** The state every script starts from: default settings, English, no history, a fixed deal. **/
	var reset:Void->Void;

	/** Back to the player's own settings and game, after the saves were given back. **/
	var resume:Void->Void;

	/** Closes / opens the debug panel, which would take the scripts' clicks. **/
	var showPanel:Bool->Void;
}
#end
