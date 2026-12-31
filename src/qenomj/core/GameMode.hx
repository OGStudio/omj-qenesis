package qenomj.core;

/**
	The game modes. The mode belongs to the layout (`LayoutInfo.mode`): the layout menu shows
	the layouts of the selected mode, and `Game` picks the rules and the dealer from it.
	Every mode but `Mahjong` is a Shisen-Sho variant (`isShisen`).
**/
enum GameMode {
	/**
		Mahjong solitaire on a stacked layout: a tile is free when nothing lies on it and one
		of its long sides is open (`Board`); tiles are dealt by `DealGenerator`.
	**/
	Mahjong;

	/**
		Shisen-Sho on a grid: two matching tiles are removed when a line with at most two
		turns, running through empty cells or around the board, joins them (`ShisenBoard`);
		tiles are dealt by `ShisenDealer`.
	**/
	ShisenSho;

	/**
		Shisen-Sho with gravity, flat or stacked: the Shisen-Sho rules, and after each removal
		the tiles above a removed tile in its column (farther from the camera, lower rows) move
		down one row, so a column never has a gap (`ShisenBoard.gravity`).
	**/
	ShisenGravity;
}

/** Helpers for `GameMode` (`using qenomj.core.GameMode.GameModes`). */
class GameModes {
	/** Whether `mode` is a Shisen-Sho variant (grid layouts, `ShisenBoard`, `ShisenDealer`). */
	public static function isShisen(mode:GameMode):Bool {
		return mode != Mahjong;
	}
}
