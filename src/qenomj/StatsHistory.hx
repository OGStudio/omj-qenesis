package qenomj;

/**
	One finished match in the statistics history (docs/ui/match-statistics.md, "What a match
	records"). Stored as is through `hxd.Save`, so every field is a plain value.
**/
typedef MatchRecord = {
	/** Identifies the match, so a match that ends again after an Undo replaces its record. **/
	var id:String;

	/** When the match ended: milliseconds since 1970 (`Date.getTime`). **/
	var ended:Float;

	/** `Std.string(GameMode)`: "Mahjong", "ShisenSho" or "ShisenGravity". **/
	var mode:String;

	/**
		Content id of the layout (`LayoutInfo.hash`): the same board keeps its statistics when
		its file is renamed or shared, and two boards never share them.
	**/
	var layout:String;

	/** Layout display name (a translation key), kept for layouts that are gone later. **/
	var layoutName:String;

	/** Difficulty 0 Relaxing … 3 Hard. **/
	var difficulty:Int;

	/** Victory (true) or failure. **/
	var won:Bool;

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

	/** Playing time in seconds. **/
	var playSeconds:Float;

	/** The deal's seed, decimal. **/
	var seed:String;
}

/**
	The results of past matches, newest last, kept through `hxd.Save` under `omj-stats`
	(`omj-stats.sav` in the user data folder on desktop, `localStorage` in the browser).

	The list logic (`add`, `sanitize`) is pure, for tests; `load` / `record` read and write
	the save. A damaged save, or a record with a missing or wrong field, is dropped rather
	than failing.
**/
class StatsHistory {
	static inline var SAVE_NAME = "omj-stats";
	static inline var VERSION = 1;

	/** Records kept; the oldest go first. **/
	public static inline var LIMIT = 500;

	/** The saved records, oldest first; [] when there are none or the save is unreadable. **/
	public static function load():Array<MatchRecord> {
		var data:Dynamic = try hxd.Save.load(null, SAVE_NAME, true) catch (e:Dynamic) null;
		if (data == null || Type.typeof(data) != TObject || data.version != VERSION || !Std.isOfType(data.records, Array))
			return [];
		return sanitize(data.records);
	}

	/**
		Adds `record` to the saved history (replacing a record with the same id) and saves it.
		@return false when the history could not be written.
	**/
	public static function record(record:MatchRecord):Bool {
		var records = add(load(), record, LIMIT);
		try {
			hxd.Save.save({version: VERSION, records: records}, SAVE_NAME, true);
			return true;
		} catch (e:Dynamic) {
			trace('StatsHistory: cannot save: $e');
			return false;
		}
	}

	/**
		`records` with `record` added at the end, or put in the place of the record that has
		its id; then cut to the newest `limit`. Does not modify `records`.
	**/
	public static function add(records:Array<MatchRecord>, record:MatchRecord, limit:Int):Array<MatchRecord> {
		var result:Array<MatchRecord> = [];
		var replaced = false;
		for (r in records) {
			if (r.id != record.id)
				result.push(r);
			else if (!replaced) {
				result.push(record);
				replaced = true;
			}
		}
		if (!replaced)
			result.push(record);
		if (limit >= 0 && result.length > limit)
			result = result.slice(result.length - limit);
		return result;
	}

	/** The well-formed records of a loaded array, in order. **/
	public static function sanitize(raw:Array<Dynamic>):Array<MatchRecord> {
		var out:Array<MatchRecord> = [];
		if (raw == null)
			return out;
		for (r in raw) {
			if (r == null || Type.typeof(r) != TObject)
				continue;
			if (!isString(r.id) || !isNumber(r.ended) || !isString(r.mode) || !isString(r.layout) || !isString(r.layoutName)
				|| !Std.isOfType(r.difficulty, Int) || !Std.isOfType(r.won, Bool) || !Std.isOfType(r.tilesRemoved, Int)
				|| !Std.isOfType(r.total, Int) || !Std.isOfType(r.moves, Int) || !Std.isOfType(r.hints, Int)
				|| !Std.isOfType(r.undos, Int) || !isNumber(r.playSeconds) || !isString(r.seed))
				continue;
			out.push({
				id: r.id,
				ended: r.ended,
				mode: r.mode,
				layout: r.layout,
				layoutName: r.layoutName,
				difficulty: r.difficulty,
				won: r.won,
				tilesRemoved: r.tilesRemoved,
				total: r.total,
				moves: r.moves,
				hints: r.hints,
				undos: r.undos,
				playSeconds: r.playSeconds,
				seed: r.seed
			});
		}
		return out;
	}

	static inline function isString(v:Dynamic):Bool {
		return Std.isOfType(v, String);
	}

	static function isNumber(v:Dynamic):Bool {
		if (!Std.isOfType(v, Float) && !Std.isOfType(v, Int))
			return false;
		var f:Float = v;
		return !Math.isNaN(f) && Math.isFinite(f) && f >= 0;
	}
}
