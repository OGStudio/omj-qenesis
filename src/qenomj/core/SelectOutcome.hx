package qenomj.core;

/** What `Game.select` did (the branches of field.gd `select`). */
enum SelectOutcome {
	/** Not free, already removed, already selected, or the game is not playing. */
	Ignored;
	/** First tile of a pair selected. */
	Selected(index:Int);
	/** The selection moved from `previous` to a non-matching free tile `index`. */
	Reselected(previous:Int, index:Int);
	/** The pair was removed: `a` was the selected tile, `b` the clicked one. Check `game.state` afterwards. */
	Removed(a:Int, b:Int);
}
