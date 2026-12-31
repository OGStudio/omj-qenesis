package qenomj.core;

/**
	One Mahjong layout or Shisen-Sho grid. The legacy map readers port
	`scripts/layout.gd` (`import_places`, `import_kmahjong`).
**/
class LayoutInfo {
	/** File ID, e.g. "the_turtle" in `qenomj/layouts/the_turtle.qmjl`. */
	public var id:String;

	/**
		Display name; also the translation key (Layout.name). A map's `@name`, in whatever
		language its author wrote it.
	**/
	public var name:String;

	/**
		Names of this layout in other languages, by language code ("ru" => ...): the map's
		`@name[<code>]` details. `Lang.setLayoutNames` makes them the translations of `name`
		where the language table has none. Empty for most layouts.
	**/
	public var names:Map<String, String> = new Map();

	/**
		Content id of the layout (`hashOf`): 10 lower-case Crockford base32 characters, the same
		for every copy of the same board whatever its file name, `@name` or comments. Statistics,
		the saved game and game codes name a layout by it. Set by `fromMap`, `shisenSizes`,
		`gravitySizes` and `computeHash`; "" until then.
	**/
	public var hash:String = "";

	/** Board width in half-tile columns. Updated by a kmahjongg `w` header when parsed. */
	public var w:Int;

	/** Board height in half-tile rows (rows per layer). Updated by a kmahjongg `h` header. */
	public var h:Int;

	/** Depth (layers). Updated by a kmahjongg `d` header. */
	public var d:Int;

	/** Legacy Layout.map_format: 0 places list, 1 KMahjongg. QMJL decodes with 0. */
	public var format:Int;

	/**
		Layout.random_style (layout.gd): `KEEP_MAP_TILES` (2) on a placeslist map (format 0) keeps
		the tiles written in the map instead of dealing (see `keepsMapTiles`); any other value
		deals with DealGenerator. Every shipped layout has 1 (map detail `@random-style`, default 1).
	**/
	public var randomStyle:Int;

	/** Layout.random_style value "manual map" (layout.gd export hint: generated, generated, manual map). */
	public static inline var KEEP_MAP_TILES:Int = 2;

	/** Position in the layout menu (manager.tscn `layouts`), or -1 when not in the menu. */
	public var menuIndex:Int;

	/**
		Id of a rule set (key of rules.json) that this layout always deals with, whatever the
		difficulty, or null. Ports Layout.force_rule_set (layout.gd `init` prefers it over the
		difficulty rules); no shipped layout sets it, the tests' "test" fixture does (test_rule). Map detail `@rules`.
	**/
	public var forceRules:Null<String> = null;

	/**
		Game mode of this layout. Catalog layouts are `Mahjong`; the Shisen-Sho grids come from
		`shisenSizes` and have no map file (their places come from `gridPlaces`).
	**/
	public var mode:GameMode = Mahjong;

	/**
		Shisen-Sho grid sizes (cells): id, display name (translation key), columns, rows. Each
		size also comes stacked two and three layers high (`SHISEN_LAYERS`).
	**/
	public static var SHISEN_SIZES(default, never):Array<{id:String, name:String, cols:Int, rows:Int}> = [
		{id: "shisen_small", name: "Small", cols: 12, rows: 6},
		{id: "shisen_medium", name: "Medium", cols: 14, rows: 8},
		{id: "shisen_large", name: "Large", cols: 18, rows: 8}
	];

	/** Layer counts of the Shisen-Sho grids: every size flat, then stacked x2 and x3. */
	public static var SHISEN_LAYERS(default, never):Array<Int> = [1, 2, 3];

	/** Creates layout metadata with grid dimensions and menu position. */
	public function new(id:String, name:String, w:Int, h:Int, d:Int, format:Int, randomStyle:Int, menuIndex:Int) {
		this.id = id;
		this.name = name;
		this.w = w;
		this.h = h;
		this.d = d;
		this.format = format;
		this.randomStyle = randomStyle;
		this.menuIndex = menuIndex;
	}

	/**
		True when a game on this layout keeps the tiles of the parsed map instead of dealing:
		layout.gd `init` calls `init_random` only `if map_format > 0 or random_style != 2`.
	**/
	public function keepsMapTiles():Bool {
		return format == 0 && randomStyle == KEEP_MAP_TILES;
	}

	/** A copy with every field (including `forceRules`); parsePlaces on the copy leaves this one alone. */
	public function clone():LayoutInfo {
		var c = new LayoutInfo(id, name, w, h, d, format, randomStyle, menuIndex);
		c.forceRules = forceRules;
		c.mode = mode;
		c.names = names.copy();
		c.hash = hash;
		return c;
	}

	/** Grid columns of a Shisen-Sho layout (`w` counts half-tiles). */
	public function cols():Int {
		return w >> 1;
	}

	/** Grid rows of a Shisen-Sho layout (`h` counts half-tiles). */
	public function rows():Int {
		return h >> 1;
	}

	/** Grid layers of a Shisen-Sho layout (`d`, at least 1). */
	public function layers():Int {
		return d < 1 ? 1 : d;
	}

	/**
		The Shisen-Sho layouts, in menu order: every `SHISEN_SIZES` entry for each count of
		`SHISEN_LAYERS` (the flat sizes first, then the x2 stacks, then x3), with `w`/`h` in
		half-tiles (2 per cell), `d` layers, mode `ShisenSho`. Stacked ids and names get an
		"_x2" / " x2" suffix.
	**/
	public static function shisenSizes():Array<LayoutInfo> {
		var result:Array<LayoutInfo> = [];
		for (layers in SHISEN_LAYERS)
			for (s in SHISEN_SIZES) {
				var id = layers == 1 ? s.id : s.id + "_x" + layers;
				var name = layers == 1 ? s.name : s.name + " x" + layers;
				var info = new LayoutInfo(id, name, s.cols * 2, s.rows * 2, layers, -1, 1, result.length);
				info.mode = ShisenSho;
				info.computeHash(info.gridPlaces());
				result.push(info);
			}
		return result;
	}

	/**
		The Shisen-Sho with gravity layouts, in menu order: the same grids as `shisenSizes`
		(flat, then x2, then x3), ids "gravity_<size>[_x<layers>]", the same names, mode
		`ShisenGravity`.
	**/
	public static function gravitySizes():Array<LayoutInfo> {
		var result = shisenSizes();
		for (info in result) {
			info.id = StringTools.replace(info.id, "shisen_", "gravity_");
			info.mode = ShisenGravity;
			info.computeHash(info.gridPlaces());
		}
		return result;
	}

	/**
		Puts grid places (from `gridPlaces`, in that order) back on their own cells: gravity
		moves tiles during a game, and the app reuses the places for the next one.
	**/
	public function resetGrid(places:Array<Place>):Void {
		var perLayer = cols() * rows();
		for (i in 0...places.length) {
			var k = i % perLayer;
			places[i].r = Std.int(k / cols()) * 2;
			places[i].c = (k % cols()) * 2;
			places[i].l = Std.int(i / perLayer);
		}
	}

	/**
		Places of a grid layout, layer by layer, row by row: cell (row, col) of layer `l` at
		`r = 2 * row`, `c = 2 * col`, `l`, `index` set 0..n-1. Every cell holds a full stack of
		`layers()` tiles.
	**/
	public function gridPlaces():Array<Place> {
		var places:Array<Place> = [];
		for (l in 0...layers())
			for (row in 0...rows())
				for (col in 0...cols()) {
					var p = new Place(row * 2, col * 2, l);
					p.index = places.length;
					places.push(p);
				}
		return places;
	}

	/** Legacy text extensions in order of preference. */
	public static var MAP_EXTENSIONS(default, never):Array<String> = ["txt", "layout"];

	/**
		The layout of map file `id` (its file name without extension) from the map text alone.
		There is no registry: everything comes from the file.

		- Format: kmahjongg (1) when the first non-empty line starts with `kmahjongg-layout`,
		  else placeslist (0).
		- Size: a kmahjongg map's `w` / `h` / `d` lines; without them (version 1.0) 30 x 16 x 5,
		  the values the layouts had in Godot. A placeslist map takes `# @size <w> <h> <d>`, else
		  the extent of its places.
		- Details, in `#` comment lines that both map parsers skip, `# @<key> [value]`:
		  `@name <display name>` (default: the id with `_` as spaces and words capitalized,
		  "the_turtle" -> "The Turtle"); `@name[<code>] <name>` (`names`: the name in the
		  language of that code, e.g. `@name[ru]`); `@hidden` (not in the layout menu);
		  `@rules <rule set id>` (`forceRules`); `@random-style <n>` (`randomStyle`, default 1).
		- `hash`: `hashOf` the parsed places.

		`menuIndex` is set by `scanCatalog`.
	**/
	public static function fromMap(id:String, text:String):LayoutInfo {
		var info = new LayoutInfo(id, nameFromId(id), 30, 16, 5, 0, 1, -1);
		var hidden = false;
		var size:Null<Array<Int>> = null;
		var sawContent = false;
		for (raw in text.split("\n")) {
			var line = StringTools.trim(raw);
			if (line == "")
				continue;
			if (!sawContent) {
				sawContent = true;
				if (StringTools.startsWith(line, "kmahjongg-layout"))
					info.format = 1;
			}
			if (StringTools.startsWith(line, "#")) {
				var body = StringTools.trim(line.substr(1));
				if (!StringTools.startsWith(body, "@"))
					continue;
				var space = body.indexOf(" ");
				var key = (space < 0 ? body.substr(1) : body.substr(1, space - 1)).toLowerCase();
				var value = space < 0 ? "" : StringTools.trim(body.substr(space + 1));
				switch (key) {
					case "name" if (value != ""):
						info.name = value;
					case "hidden":
						hidden = value != "false" && value != "0";
					case "rules" if (value != ""):
						info.forceRules = value;
					case "random-style":
						info.randomStyle = toInt(value);
					case "size":
						size = [for (v in value.split(" ")) if (v != "") toInt(v)];
					default:
						var code = translationCode(key);
						if (code != null && value != "")
							info.names.set(code, value);
				}
				continue;
			}
			if (info.format == 1) {
				var first = line.charAt(0);
				if (first == "w" || first == "h" || first == "d") {
					var v = toInt(line.substr(1));
					switch (first) {
						case "w": info.w = v;
						case "h": info.h = v;
						default: info.d = v;
					}
				}
			}
		}
		if (info.format == 0) {
			if (size != null && size.length >= 3) {
				info.w = size[0];
				info.h = size[1];
				info.d = size[2];
			} else {
				var w = 0, h = 0, d = 0;
				for (p in info.parsePlaces(text)) {
					w = Std.int(Math.max(w, p.c + 2));
					h = Std.int(Math.max(h, p.r + 2));
					d = Std.int(Math.max(d, p.l + 1));
				}
				info.w = w;
				info.h = h;
				info.d = d;
			}
		}
		info.menuIndex = hidden ? -1 : 0;
		info.computeHash(info.clone().parsePlaces(text));
		return info;
	}

	/**
		The language code of a `name[<code>]` detail key (already lower case), or null for any
		other key. A code is 2 to 8 ASCII letters, optionally followed by `-` or `_` and more
		letters or digits ("ru", "pt-br"); `_` is read as `-`.
	**/
	public static function translationCode(key:String):Null<String> {
		if (!StringTools.startsWith(key, "name[") || !StringTools.endsWith(key, "]"))
			return null;
		var code = StringTools.replace(key.substr(5, key.length - 6), "_", "-");
		return ~/^[a-z]{2,8}(-[a-z0-9]{1,8})?$/.match(code) ? code : null;
	}

	/** Sets `hash` from `places` (this layout's, in deal order; see `hashOf`). */
	public function computeHash(places:Array<Place>):Void {
		hash = hashOf(places, mode, forceRules, keepsMapTiles());
	}

	/** Version tag of the text `hashOf` hashes; a change of that text needs a new tag. */
	static inline var HASH_VERSION = "v1";

	/** Characters of `hash`: 10 base32 characters, 50 bits. */
	public static inline var HASH_LENGTH:Int = 10;

	/**
		The content id of a board: the first 50 bits of the SHA-1 of a canonical text, as
		`HASH_LENGTH` lower-case Crockford base32 characters. The text holds everything that
		makes a game on the board what it is and nothing else:
		- `HASH_VERSION`, the game mode and the forced rule set (`forceRules`, or empty);
		- the places in the order given, which is the order the deal uses: the same seed deals
		  differently when the order changes, so a game code must not reach a board whose
		  places come in another order. Every place is shifted so that the smallest row, column
		  and layer are 0, since deals and moves only compare places with each other: padding
		  around the board or a different `@size` keeps the id;
		- with `keepTiles` (`keepsMapTiles`, a hand-placed deal) the tile of every place.

		Name, translations, comments, `@hidden` and the file name do not count.
	**/
	public static function hashOf(places:Array<Place>, mode:GameMode, forceRules:Null<String>, keepTiles:Bool):String {
		var minR = 0, minC = 0, minL = 0;
		for (i in 0...places.length) {
			var p = places[i];
			if (i == 0 || p.r < minR)
				minR = p.r;
			if (i == 0 || p.c < minC)
				minC = p.c;
			if (i == 0 || p.l < minL)
				minL = p.l;
		}
		var text = new StringBuf();
		text.add(HASH_VERSION + "|" + Std.string(mode) + "|" + (forceRules ?? "") + "|" + (keepTiles ? "tiles" : "deal") + "|");
		for (p in places) {
			text.add('${p.r - minR},${p.c - minC},${p.l - minL}');
			if (keepTiles)
				text.add("," + p.tile);
			text.add(";");
		}
		var digest = haxe.crypto.Sha1.make(haxe.io.Bytes.ofString(text.toString()));
		var out = new StringBuf();
		var bits = 0, acc = 0, i = 0;
		while (out.length < HASH_LENGTH) {
			if (bits < 5) {
				acc = ((acc << 8) | digest.get(i++)) & 0xFFFF;
				bits += 8;
			}
			bits -= 5;
			out.add(HASH_ALPHABET.charAt((acc >> bits) & 31));
		}
		return out.toString();
	}

	/** Crockford base32 digits in lower case (no i, l, o, u). */
	public static inline var HASH_ALPHABET = "0123456789abcdefghjkmnpqrstvwxyz";

	/**
		The catalog from the map files of the layouts folder: `files` maps a file name
		("the_turtle.txt") to its text. Files without a `MAP_EXTENSIONS` extension are skipped.
		Sorted by id; the layouts that are not `@hidden` get menu positions 0, 1, ... in that order.
	**/
	public static function scanCatalog(files:Map<String, String>):Array<LayoutInfo> {
		var result:Array<LayoutInfo> = [];
		for (file => text in files) {
			var dot = file.lastIndexOf(".");
			if (dot <= 0 || MAP_EXTENSIONS.indexOf(file.substr(dot + 1).toLowerCase()) < 0)
				continue;
			result.push(fromMap(file.substr(0, dot), text));
		}
		result.sort((a, b) -> a.id < b.id ? -1 : (a.id > b.id ? 1 : 0));
		numberMenu(result);
		return result;
	}

	/** Gives the layouts in the menu (menuIndex >= 0) the positions 0, 1, ... in array order. */
	public static function numberMenu(all:Array<LayoutInfo>):Void {
		var next = 0;
		for (l in all)
			if (l.menuIndex >= 0)
				l.menuIndex = next++;
	}

	/** Display name of a map without `@name`: "the_turtle" -> "The Turtle". */
	public static function nameFromId(id:String):String {
		return [
			for (word in id.split("_"))
				if (word != "") word.charAt(0).toUpperCase() + word.substr(1)
		].join(" ");
	}

	/** Layouts shown in the layout menu (menuIndex >= 0), sorted by menuIndex. */
	public static function menu(all:Array<LayoutInfo>):Array<LayoutInfo> {
		var result = [for (l in all) if (l.menuIndex >= 0) l];
		result.sort((a, b) -> a.menuIndex - b.menuIndex);
		return result;
	}

	/**
		Parses a map exactly like `layout.gd` `import_places` (format 0) or `import_kmahjong`
		(format 1); kmahjongg `w`/`h`/`d` headers update this layout's w/h/d. Returns the places
		in import order with `index` set 0..n-1.

		Line endings: lines are split on "\n" and a trailing "\r" is stripped first, so CRLF
		files parse like the LF map strings Godot stored in the `.tres` files.
	**/
	public function parsePlaces(mapText:String):Array<Place> {
		var places:Array<Place> = [];
		var lines = mapText.split("\n");
		for (i in 0...lines.length) {
			var line = lines[i];
			if (StringTools.endsWith(line, "\r"))
				lines[i] = line.substr(0, line.length - 1);
		}
		if (format == 0)
			importPlaces(lines, places);
		else if (format == 1)
			importKmahjong(lines, places);
		for (i in 0...places.length)
			places[i].index = i;
		return places;
	}

	/** Port of `import_places`: one "row, col, layer[, tile]" per line; '#' lines and empty lines skipped. */
	function importPlaces(lines:Array<String>, places:Array<Place>):Void {
		for (line in lines) {
			if (line.substr(0, 1) == "#" || line == "")
				continue;
			var p = line.split(",");
			var col = toInt(p[1]);
			var row = toInt(p[0]);
			var layer = toInt(p[2]);
			var tile = "";
			if (p.length > 3)
				tile = StringTools.trim(p[3]);
			places.push(new Place(row, col, layer, tile));
		}
	}

	/**
		Port of `import_kmahjong`: '#'/'k' lines and empty lines are skipped, `d`/`h`/`w` lines set
		the size, every other line is one map row where each '1' creates a Place at (row, col, layer);
		after `h` rows the layer advances.
	**/
	function importKmahjong(lines:Array<String>, places:Array<Place>):Void {
		var row = 0;
		var col = 0;
		var layer = 0;
		for (line in lines) {
			var first = line.substr(0, 1);
			if (first == "#" || first == "k" || line == "")
				continue;
			if (first == "d") {
				d = toInt(line.substr(1));
				continue;
			}
			if (first == "h") {
				h = toInt(line.substr(1));
				continue;
			}
			if (first == "w") {
				w = toInt(line.substr(1));
				continue;
			}
			for (k in 0...line.length) {
				if (line.charAt(k) == "1")
					places.push(new Place(row, col, layer));
				col += 1;
			}
			col = 0;
			row += 1;
			if (row == h) {
				row = 0;
				layer += 1;
			}
		}
	}

	/** Lenient int parse (trimmed; invalid or missing → 0), standing in for GDScript `to_int()`. */
	static function toInt(s:Null<String>):Int {
		if (s == null)
			return 0;
		var v = Std.parseInt(StringTools.trim(s));
		return v == null ? 0 : v;
	}
}
