package qenomj.core;

/** State of a running game (field.gd `can_play` plus the victory/fail windows). */
enum GameState {
	/** Moves are accepted. */
	Playing;
	/** Every tile was removed (field.gd post_turn → victory_window). */
	Won;
	/** No move is possible (field.gd post_turn → fail_window). Undo returns to Playing. */
	Failed;
}
