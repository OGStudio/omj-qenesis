package qenomj.core;

/**
	The player's counters of one match: pairs removed, hints and undos used, and the playing
	time. `Game` counts the moves, hints and undos in its own methods; the application adds
	the time (`addTime`) only while the player is actually playing (board accepting moves, no
	dialog, window focused).
**/
class MatchStats {
	/** Pairs the player removed, including pairs that were undone later. **/
	public var moves:Int = 0;

	/** Hints that showed a pair. **/
	public var hints:Int = 0;

	/** Pairs taken back. **/
	public var undos:Int = 0;

	/** Playing time in seconds. **/
	public var playSeconds:Float = 0;

	/** Creates an empty set of match counters. */
	public function new() {}

	/** Adds `dt` seconds of playing time (ignores negative or invalid values). **/
	public function addTime(dt:Float):Void {
		if (dt > 0 && !Math.isNaN(dt) && Math.isFinite(dt))
			playSeconds += dt;
	}
}
