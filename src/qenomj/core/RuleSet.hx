package qenomj.core;

/**
	A rule set: which tiles are dealt and which tile names match each other.
	Port of `scripts/rules.gd` (class Rules) plus the `rules/*.tres` resources, which
	were converted to `res/qenomj/rules/rules.json`.
**/
class RuleSet {
	/** Difficulty index → rule set id, as `Manager.rules` in manager.tscn (Classic and Hard share "normal"). */
	public static var DIFFICULTY_RULES(default, never):Array<String> = ["relaxing", "easy", "normal", "normal"];

	/** Id of the rule set ("relaxing", "easy", "normal", "test_rule"). */
	public var id(default, null):String;

	/** Kind descriptors as in `Rules.kinds_list`, e.g. "bamboo:9:4". */
	public var kindsList(default, null):Array<String>;

	/** Tile name → match group (`Rules.kind_aliases`). Names not in the map match only themselves. */
	public var aliases(default, null):Map<String, String>;

	/**
		Creates a rule set. A null `aliases` means the `Rules` default (rules.gd): seasons1-4 →
		"seasons", flowers1-4 → "flowers". Pass an empty map for "no aliases".
	**/
	public function new(id:String, kindsList:Array<String>, ?aliases:Map<String, String>) {
		this.id = id;
		this.kindsList = kindsList;
		this.aliases = aliases != null ? aliases : defaultAliases();
	}

	/** The default `kind_aliases` of rules.gd. */
	public static function defaultAliases():Map<String, String> {
		var m = new Map<String, String>();
		for (i in 1...5) {
			m.set("seasons" + i, "seasons");
			m.set("flowers" + i, "flowers");
		}
		return m;
	}

	/**
		Expands `kindsList` exactly as `Rules.kinds()`:
		"name:N:M" → for i in 1..N, M copies of name+i; "name:N" → name1..nameN; "name" → itself;
		"" → nothing. Counts are parsed leniently like GDScript `to_int()` (invalid → 0).
	**/
	public function kinds():Array<String> {
		var result:Array<String> = [];
		for (k in kindsList) {
			var vals = k.split(":");
			if (vals.length == 3) {
				var n = toInt(vals[1]);
				var m = toInt(vals[2]);
				for (i in 0...n)
					for (j in 0...m)
						result.push(vals[0] + (i + 1));
			} else if (vals.length == 2) {
				var n = toInt(vals[1]);
				for (i in 0...n)
					result.push(vals[0] + (i + 1));
			} else if (vals[0] != "") {
				result.push(vals[0]);
			}
		}
		return result;
	}

	/**
		Parses `rules.json`: `{id: {kinds: [...], aliases: {...} | null}}`. A null (or missing)
		`aliases` gives the Rules default aliases (the `.tres` did not store `kind_aliases`, so
		Godot keeps the rules.gd default); an explicit `{}` (easy, relaxing, test_rule store
		`kind_aliases = {}`) gives an empty map, i.e. no aliases, as Godot loads it.
	**/
	public static function parseAll(rulesJson:String):Map<String, RuleSet> {
		var data:Dynamic = haxe.Json.parse(rulesJson);
		var all = new Map<String, RuleSet>();
		for (id in Reflect.fields(data)) {
			var entry:Dynamic = Reflect.field(data, id);
			var kinds:Array<String> = [];
			var rawKinds:Array<Dynamic> = Reflect.field(entry, "kinds");
			if (rawKinds != null)
				for (k in rawKinds)
					kinds.push(Std.string(k));
			var rawAliases:Dynamic = Reflect.field(entry, "aliases");
			var aliases:Map<String, String> = null;
			if (rawAliases != null) {
				aliases = new Map<String, String>();
				for (name in Reflect.fields(rawAliases))
					aliases.set(name, Std.string(Reflect.field(rawAliases, name)));
			}
			all.set(id, new RuleSet(id, kinds, aliases));
		}
		return all;
	}

	/** Rule set for a difficulty (0 Relaxing, 1 Easy, 2 Classic, 3 Hard; clamped), per `[relaxing, easy, normal, normal]`. */
	public static function forDifficulty(all:Map<String, RuleSet>, difficulty:Int):RuleSet {
		var i = difficulty < 0 ? 0 : (difficulty >= DIFFICULTY_RULES.length ? DIFFICULTY_RULES.length - 1 : difficulty);
		return all.get(DIFFICULTY_RULES[i]);
	}

	/**
		Rule set of a deal on `layout`, as layout.gd `init`: the layout's forced rule set
		(`LayoutInfo.forceRules`, from Layout.force_rule_set; test_rule for the "test" layout)
		when it names an existing entry of `all`, otherwise `forDifficulty(all, difficulty)`.
		Shared by the app and the tests so that both pick rules the same way.
	**/
	public static function forLayout(all:Map<String, RuleSet>, layout:LayoutInfo, difficulty:Int):RuleSet {
		if (layout != null && layout.forceRules != null && all.exists(layout.forceRules))
			return all.get(layout.forceRules);
		return forDifficulty(all, difficulty);
	}

	/** Lenient integer parse like GDScript `String.to_int()` for the simple cases used here. */
	static function toInt(s:String):Int {
		var v = Std.parseInt(StringTools.trim(s));
		return v == null ? 0 : v;
	}
}
