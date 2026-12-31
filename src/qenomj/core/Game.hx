package qenomj.core;

import haxe.Int64;
import qenomj.core.DealGenerator.DealResult;

using qenomj.core.GameMode.GameModes;

/**
	One game: the deal (layout.gd `init`/`generate_deal`) and the turn logic of
	`scripts/field.gd` (`select`, `post_turn`, `undo`) plus the hint button logic of
	`scripts/playscreen.gd` `_on_HintButton_pressed`. Render-free; the app maps the
	returned outcomes to animations, sounds and dialogs.

	Fixes applied (proto-logic.md §7): undo updates the counters and clears the selection
	(#3); smart hints use t1 + t2 weights (#2, in Board).
**/
class Game {
	/** Challenge generation contract. Bump when rules, RNG, place order, or dealing changes starting tiles. */
	public static inline final GENERATION_VERSION = 1;

	/** The layout this game is played on. */
	public var layout(default, null):LayoutInfo;

	/** Local Mahjong geometry and rules stay fixed for this deal, even across moves and Undo. **/
	@:allow(qenomj.Progress) var progressSignature:Null<String>;

	/**
		The rule set used for the deal, as chosen by the caller: the difficulty rules, or the
		layout's forced rule set (`LayoutInfo.forceRules`, test_rule for "test"; App does this).
	**/
	public var rules(default, null):RuleSet;

	/** Difficulty 0 Relaxing … 3 Hard; selects the generator profile. */
	public var difficulty(default, null):Int;

	/** Seed of this deal (unsigned 32-bit for normal games). */
	public var seed(default, null):Int64;

	/** Rule state (free tiles, undo stack, hints). */
	public var board(default, null):Board;

	/** The places, indexed by `Place.index`. */
	public var places(get, never):Array<Place>;

	/** Playing, Won or Failed. */
	public var state(default, null):GameState;

	/** The selected tile, or null (field.gd `selected`). */
	public var selected(default, null):Null<Place>;

	/** Tiles removed so far (field.gd `tiles_removed`). */
	public var tilesRemoved(default, null):Int = 0;

	/** Whether the player has made a match on this deal, even if it was undone. */
	public var hasPlayedMove(default, null):Bool = false;

	/** Number of places (field.gd `tiles_max`). */
	public var total(get, never):Int;

	/** Last `Board.countFree()` value: the "possible moves" counter. */
	public var possibleMoves(default, null):Int = 0;

	/** Generator solution: place indices, pairs in forward play order ([] if the deal failed). */
	public var solution(default, null):Array<Int>;

	/** Share of random playouts that cleared the deal (-1 if the deal failed). */
	public var ease(default, null):Float = -1.0;

	/** Manager.smart_hints: hint() uses findHintSmart when nothing is selected. */
	public var smartHints:Bool = true;

	/**
		The mahjong deal generator (depends only on the layout geometry; reusable for later
		deals). Null in Shisen-Sho, which deals with `ShisenDealer`.
	**/
	public var generator(default, null):Null<DealGenerator>;

	/** The game mode (the layout's `mode`). */
	public var mode(default, null):GameMode;

	/**
		Shisen-Sho: the joining line of the last removed pair, as `shisenPath` gave it just
		before the removal (gravity may move tiles right after), or null (Mahjong, or nothing
		removed yet). `lastRemovalLayers` holds the layers of its start and end tile.
	**/
	public var lastRemovalPath(default, null):Null<Array<Int>> = null;

	/** Layers of the last removed pair, in selection order. */
	public var lastRemovalLayers(default, null):Array<Int> = [0, 0];

	/**
		The player's counters of this match: `select` counts each removed pair, `undo` each pair
		taken back, `hint` each hint that showed a pair. The playing time is added by the caller.
	**/
	public var stats(default, null):MatchStats = new MatchStats();

	/**
		Deals a new game on already parsed `places` of `layout` (their tile/removed state is
		reset). Tiles are `kinds[i % kinds.length]` for each place index, dealt by the
		generator exactly as layout.gd `generate_deal`; when the tiles cannot be paired they are
		placed unshuffled and `solution` is empty, as Godot does. Then counts the free tiles and
		computes solver weights (field.gd `prepare` + `calculate_weights`). State is Playing,
		or Failed when no move exists.

		Layout.random_style 2 on a placeslist map (`layout.keepsMapTiles()`): layout.gd `init`
		skips `init_random`, so the tiles written in the map (the 4th field of each
		"row, col, layer, tile" line, parsed by `LayoutInfo.parsePlaces`) are kept as they are,
		`rules`, `seed` and `difficulty` do not change them, `solution` is empty and `ease` is -1
		(Godot leaves those two from the previous deal; here they are reset). The caller must
		pass places parsed from the map; this mode never writes `Place.tile`, so cached places
		keep the map tiles across games.
	**/
	public function new(layout:LayoutInfo, places:Array<Place>, rules:RuleSet, difficulty:Int, seed:Int64, ?generator:DealGenerator,
			?shisenDeal:DealResult) {
		this.layout = layout;
		this.rules = rules;
		this.difficulty = difficulty;
		this.seed = seed;
		this.mode = layout.mode;

		for (p in places)
			p.removed = false;
		if (mode.isShisen()) {
			layout.resetGrid(places);
			dealShisen(places, shisenDeal);
			board = new ShisenBoard(places, rules.aliases, layout.cols(), layout.rows(), mode == ShisenGravity);
			possibleMoves = board.countFree();
			board.calculateWeights();
			state = possibleMoves == 0 ? Failed : Playing;
			return;
		}
		this.generator = generator != null ? generator : new DealGenerator(places);
		if (layout.keepsMapTiles()) {
			solution = [];
			ease = -1.0;
		} else
			deal(places);

		board = new Board(places, rules.aliases);
		possibleMoves = board.countFree();
		board.calculateWeights();
		state = possibleMoves == 0 ? Failed : Playing;
	}

	/** layout.gd `generate_deal`: fills the tiles of `places` from the generator (or unshuffled when it fails). */
	function deal(places:Array<Place>):Void {
		var kinds = rules.kinds();
		var tiles = [for (i in 0...places.length) kinds.length > 0 ? kinds[i % kinds.length] : ""];
		var res = this.generator.generate(tiles, rules.aliases, seed, difficulty);
		if (res == null) {
			for (i in 0...places.length)
				places[i].tile = tiles[i];
			solution = [];
			ease = -1.0;
		} else {
			for (i in 0...places.length)
				places[i].tile = res.tiles[i];
			solution = res.solution;
			ease = res.ease;
		}
	}

	/** Shisen-Sho deal: fills the tiles of the grid `places` from `ShisenDealer`. */
	function dealShisen(places:Array<Place>, prepared:Null<DealResult>):Void {
		var res = prepared ?? new ShisenDealer(places, layout.cols(), layout.rows(), mode == ShisenGravity).generate(rules, seed, difficulty);
		for (i in 0...places.length)
			places[i].tile = res.tiles[i];
		solution = res.solution;
		ease = res.ease;
	}

	function get_places():Array<Place> {
		return board.places;
	}

	function get_total():Int {
		return board.places.length;
	}

	/**
		Port of field.gd `select` + `post_turn`. Ignored when not playing, the index is out of
		range, the tile is removed or not free, or it is already selected. Otherwise selects it,
		moves the selection to it (no match), or removes the matching pair and re-evaluates
		(victory → Won, no moves → Failed).
	**/
	public function select(index:Int):SelectOutcome {
		if (state != Playing || index < 0 || index >= board.places.length)
			return Ignored;
		var place = board.places[index];
		if (place.removed || !board.checkPlace(place))
			return Ignored;
		if (selected == place)
			return Ignored;
		if (selected == null) {
			selected = place;
			return Selected(index);
		}
		var prev = selected;
		if (board.canMatch(prev, place)) {
			lastRemovalPath = shisenPath(prev.index, index);
			lastRemovalLayers = [prev.l, place.l];
			board.removePair(place, prev);
			tilesRemoved += 2;
			stats.moves++;
			hasPlayedMove = true;
			selected = null;
			postTurn();
			return Removed(prev.index, index);
		}
		selected = place;
		return Reselected(prev.index, index);
	}

	/** Replays saved matches on a fresh deal. Discard this instance if replay fails. */
	public function replayMoves(moves:Array<Int>):Bool {
		if (state != Playing || moves.length % 2 != 0 || moves.length >= total)
			return false;
		var i = 0;
		while (i < moves.length) {
			switch (select(moves[i])) {
				case Selected(_):
				default: return false;
			}
			switch (select(moves[i + 1])) {
				case Removed(_, _):
				default: return false;
			}
			i += 2;
		}
		hasPlayedMove = true;
		return true;
	}

	/** Port of field.gd `post_turn`. */
	function postTurn():Void {
		possibleMoves = board.countFree();
		if (board.isVictory())
			state = Won;
		else if (possibleMoves == 0)
			state = Failed;
	}

	/**
		Port of field.gd `undo` with bug #3 fixed: restores the last removed pair, decrements
		`tilesRemoved`, clears the selection, recounts moves and returns to Playing.
		Returns the restored place indices, or null when nothing can be undone.
	**/
	public function undo():Null<Array<Int>> {
		var pair = board.undoPair();
		if (pair == null)
			return null;
		tilesRemoved -= 2;
		stats.undos++;
		selected = null;
		possibleMoves = board.countFree();
		state = Playing;
		return [for (p in pair) p.index];
	}

	/**
		Hint button (playscreen.gd `_on_HintButton_pressed`): with a selection or smart hints off,
		`findHint(selected)` (cycles through pairs on repeated calls); otherwise `findHintSmart()`.
		Returns the indices of a matching free pair, or [].
	**/
	public function hint():Array<Int> {
		var pair = (selected != null || !smartHints) ? board.findHint(selected) : board.findHintSmart();
		if (pair.length == 2)
			stats.hints++;
		return [for (p in pair) p.index];
	}

	/** Gives up (runner.gd `surrender`): no moves are reported from now on, state → Failed. */
	public function surrender():Void {
		board.forceFail = true;
		possibleMoves = 0;
		if (state == Playing)
			state = Failed;
	}

	/** Next pair of the stored solution that is still present, free and matching, or []. */
	public function nextSolutionMove():Array<Int> {
		var k = 0;
		while (k + 1 < solution.length) {
			var a = board.places[solution[k]];
			var b = board.places[solution[k + 1]];
			if (!a.removed && !b.removed && board.checkPlace(a) && board.checkPlace(b) && board.canMatch(a, b))
				return [a.index, b.index];
			k += 2;
		}
		return [];
	}

	/**
		Number of distinct matching pairs among the present free tiles (for debugging; unlike
		`possibleMoves`, this is a real pair count).
	**/
	public function freePairCount():Int {
		return board.freePairCount();
	}

	/**
		Shisen-Sho: the joining path of two places as Godot-style grid corners
		`[row, col, row, col, ...]` (row/col -1 and rows/cols are outside the board), or null
		when they cannot be joined or the mode is Mahjong. Call before removing the pair.
	**/
	public function shisenPath(a:Int, b:Int):Null<Array<Int>> {
		var sb = Std.downcast(board, ShisenBoard);
		if (sb == null || a < 0 || b < 0 || a >= board.places.length || b >= board.places.length)
			return null;
		var p = sb.path(board.places[a], board.places[b]);
		return p == null ? null : [for (v in p) v - 1];
	}

	/**
		JSON-serializable summary for the debug API. Besides the counters it carries the dealt
		tile kind of every place (`tiles`, by place index) and which places are removed
		(`removed`), so two deals can be compared directly.
	**/
	public function debugState():Dynamic {
		return {
			mode: Std.string(mode),
			layout: layout.id,
			layoutName: layout.name,
			rules: rules.id,
			difficulty: difficulty,
			seed: Int64.toStr(seed),
			state: Std.string(state),
			tilesRemoved: tilesRemoved,
			total: total,
			possibleMoves: possibleMoves,
			selected: selected == null ? -1 : selected.index,
			freePairs: freePairCount(),
			undoDepth: board.removedPairCount,
			ease: ease,
			smartHints: smartHints,
			solutionLength: solution.length,
			moves: stats.moves,
			hints: stats.hints,
			undos: stats.undos,
			playSeconds: stats.playSeconds,
			tiles: [for (p in board.places) p.tile],
			removed: [for (p in board.places) p.removed]
		};
	}
}
