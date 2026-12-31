package qenomj.ui;

/**
	What the result popup and the match statistics popup show about a finished match
	(docs/ui/match-statistics.md). Names are translation keys; the rest are plain values.
**/
typedef MatchInfo = {
	/** Whether the match ended in victory. */
	var won:Bool;

	/** Mode display name (translation key), e.g. "Mahjong". **/
	var modeName:String;

	/** Layout display name (translation key), e.g. "The Turtle". **/
	var layoutName:String;

	/** 0 Relaxing … 3 Hard (`Dialogs.DIFFICULTY_KEYS`). **/
	var difficulty:Int;

	/** Number of tiles removed when the match ended. */
	var tilesRemoved:Int;
	/** Number of tiles at the start of the match. */
	var total:Int;
	/** Number of pair removals, including those later undone. */
	var moves:Int;
	/** Number of hints used. */
	var hints:Int;
	/** Number of undo actions. */
	var undos:Int;
	/** Elapsed playing time in seconds. */
	var playSeconds:Float;

	/** The deal's seed, decimal. **/
	var seed:String;

	/** The game code (`GameCode`), or null when the deal cannot be written as one. **/
	var code:Null<String>;
}

/** One mode tab of the statistics window. **/
typedef HistoryMode = {
	/** Element id suffix (`histTab_<id>`). **/
	var id:String;

	/** Display name (translation key). **/
	var name:String;

	/** `Std.string(GameMode)`, as in `MatchRecord.mode`. **/
	var mode:String;

	/** Layout ids of the mode in menu order (orders the layout switcher). **/
	var layoutOrder:Array<String>;
}
