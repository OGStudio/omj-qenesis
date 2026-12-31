package qenomj;

import haxe.Int64;
import haxe.crypto.Sha256;
import qenomj.core.Game;
import qenomj.core.LayoutInfo;
import qenomj.core.Place;
import qenomj.core.RuleSet;
import qenomj.core.Seed;
import qenomj.editor.LayoutLibrary;

typedef SavedProgress = {
	/** Save format version. */
	var version:Int;

	/** Content id of the layout (`LayoutInfo.hash`). **/
	var layout:String;
	/** Unsigned deal seed as decimal text. */
	var seed:String;
	/** Difficulty index from 0 (Relaxing) to 3 (Hard). */
	var difficulty:Int;
	/** Tile indices in removal order, two per pair. */
	var moves:Array<Int>;

	/** Versioned content fingerprint for mutable My Layouts boards. **/
	var ?layoutSignature:String;

	/**
		The match's counters (added with the statistics; absent in older saves, which then
		resume with the counters the replay gives). `statMoves` counts undone pairs too, so it
		can exceed `moves.length / 2`.
	**/
	var ?statMoves:Int;

	/** Number of hints used, when recorded. */
	var ?hints:Int;
	/** Number of undo actions, when recorded. */
	var ?undos:Int;
	/** Elapsed playing time in seconds, when recorded. */
	var ?playSeconds:Float;

	/** Match id of the statistics history, so a resumed match keeps its record (see `App.matchId`). **/
	var ?matchId:String;
}

/** The last saved deal, stored alongside settings through the engine's user data API. */
class Progress {
	public static inline var CREATOR_PLAY_ID = "__creator__";
	public static inline var RECEIVED_PLAY_ID = "__received__";

	/** These layouts exist only in memory. Neither may overwrite or clear the resume slot. **/
	public static inline function temporary(game:Game):Bool {
		return game.layout.id == CREATOR_PLAY_ID || game.layout.id == RECEIVED_PLAY_ID;
	}

	static inline var SAVE_NAME = "omj-progress";
	static inline var VERSION = 1;

	/** Returns validated progress, or null when the save is absent or invalid. */
	public static function load():Null<SavedProgress> {
		var data:Dynamic = hxd.Save.load(null, SAVE_NAME, true);
		if (Type.typeof(data) != TObject || data.version != VERSION || !Std.isOfType(data.layout, String)
			|| !Std.isOfType(data.seed, String) || !Std.isOfType(data.difficulty, Int)
			|| data.difficulty < 0 || data.difficulty > 3 || !Std.isOfType(data.moves, Array))
			return null;
		var moves:Array<Dynamic> = data.moves;
		for (index in moves)
			if (!Std.isOfType(index, Int))
				return null;
		if (Seed.parse(data.seed) == null)
			return null;
		for (name in ["statMoves", "hints", "undos"]) {
			var v:Dynamic = Reflect.field(data, name);
			if (v != null && (!Std.isOfType(v, Int) || (v : Int) < 0))
				Reflect.deleteField(data, name);
		}
		var t:Dynamic = data.playSeconds;
		if (t != null && (!Std.isOfType(t, Float) || Math.isNaN(t) || !Math.isFinite(t) || t < 0))
			Reflect.deleteField(data, "playSeconds");
		if (data.matchId != null && !Std.isOfType(data.matchId, String))
			Reflect.deleteField(data, "matchId");
		return data;
	}

	/** The state of `game` to resume it from later. */
	public static function capture(game:Game, ?matchId:String):SavedProgress {
		var data:SavedProgress = {
			version: VERSION,
			layout: game.layout.hash,
			seed: Int64.toStr(game.seed),
			difficulty: game.difficulty,
			moves: game.board.moveHistory(),
			statMoves: game.stats.moves,
			hints: game.stats.hints,
			undos: game.stats.undos,
			playSeconds: game.stats.playSeconds,
			matchId: matchId
		};
		if (LayoutLibrary.isLocalId(game.layout.id)) {
			if (game.progressSignature == null)
				game.progressSignature = layoutSignature(game.layout, game.places, game.rules);
			data.layoutSignature = game.progressSignature;
		}
		return data;
	}

	/** Returns false if the save could not be written. */
	public static function save(game:Game, ?matchId:String):Bool {
		if (temporary(game))
			return false;
		try {
			hxd.Save.save(capture(game, matchId), SAVE_NAME, true);
			return true;
		} catch (e:Dynamic) {
			trace('Progress: cannot save: $e');
			return false;
		}
	}

	/** A renamed local layout can resume. A changed board needs a new deal. **/
	public static function matchesLayout(progress:SavedProgress, layout:LayoutInfo, places:Array<Place>, rules:RuleSet):Bool {
		return progress.layout == layout.hash && (!LayoutLibrary.isLocalId(layout.id)
			|| progress.layoutSignature == layoutSignature(layout, places, rules));
	}

	static function layoutSignature(layout:LayoutInfo, places:Array<Place>, rules:RuleSet):String {
		var manual = layout.keepsMapTiles();
		var board:Array<Dynamic> = [Std.string(layout.mode), layout.w, layout.h, layout.d, layout.forceRules, manual];
		var orderedTiles = [for (p in places) {
			var tile:Array<Dynamic> = [p.r, p.c, p.l];
			if (manual)
				tile.push(p.tile);
			tile;
		}];
		var aliasNames = [for (name in rules.aliases.keys()) name];
		aliasNames.sort(Reflect.compare);
		var matching = [for (name in aliasNames) [name, rules.aliases[name]]];
		var dealRules:Array<Dynamic> = [rules.id, rules.kindsList, matching];
		var content:Array<Dynamic> = [1, board, orderedTiles, dealRules];
		return Sha256.encode(haxe.Json.stringify(content));
	}

	/**
		Puts the saved counters of `progress` back into `game` after `replayMoves` (which
		counted only the replayed pairs). Fields missing from an older save are left as the
		replay set them.
	**/
	public static function restoreStats(game:Game, progress:SavedProgress):Void {
		var s = game.stats;
		if (progress.statMoves != null && progress.statMoves >= s.moves)
			s.moves = progress.statMoves;
		if (progress.hints != null)
			s.hints = progress.hints;
		if (progress.undos != null)
			s.undos = progress.undos;
		if (progress.playSeconds != null)
			s.playSeconds = progress.playSeconds;
	}

	/** Clear only the save for the deal that was just solved. */
	public static function clearSolved(game:Game):Void {
		if (temporary(game))
			return;
		var data = load();
		if (data != null && data.seed == Int64.toStr(game.seed) && data.difficulty == game.difficulty
			&& matchesLayout(data, game.layout, game.places, game.rules))
			hxd.Save.delete(SAVE_NAME);
	}
}
