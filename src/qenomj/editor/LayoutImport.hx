package qenomj.editor;

import haxe.io.Bytes;
import haxe.io.Path;
import qenomj.core.LayoutCatalog.CatalogLayout;
import qenomj.core.LayoutCodec;
import qenomj.core.LayoutInfo;
import qenomj.core.RuleSet;

/** Validates a received layout before it can be rendered, played or stored. */
class LayoutImport {
	/** Read QMJL, a KMahjongg map, or a legacy places list. The file name supplies the default ID. */
	public static function read(fileName:String, bytes:Bytes, rules:Map<String, RuleSet>):CatalogLayout {
		if (bytes.length > LayoutCodec.MAX_BYTES)
			throw "Layout file is too large";
		var name = Path.withoutDirectory(fileName);
		var id = LayoutFormat.idFor(Path.withoutExtension(name)).substr(0, 64);
		if (Path.extension(name).toLowerCase() == "qmjl" || (bytes.length >= 4 && bytes.get(0) == "Q".code
			&& bytes.get(1) == "M".code && bytes.get(2) == "J".code && bytes.get(3) == "L".code))
			return readBinary(id, bytes, rules);
		var layout = readLegacy(id, bytes);
		validate(layout, rules);
		return layout;
	}

	/** Shared by file and link import. The payload cannot define a library ID. */
	public static function readBinary(id:String, bytes:Bytes, rules:Map<String, RuleSet>):CatalogLayout {
		var layout:CatalogLayout = LayoutCodec.decode(LayoutFormat.idFor(id).substr(0, 64), bytes);
		validate(layout, rules);
		return layout;
	}

	static function validate(layout:CatalogLayout, rules:Map<String, RuleSet>):Void {
		if (layout.places.length == 0)
			throw "Layout has no tiles";
		var name = layout.info.name;
		if (StringTools.trim(name) == "" || hasControlCharacters(name))
			throw "Invalid layout name";
		var rule = layout.info.forceRules;
		if (rule != null && (hasControlCharacters(rule) || !rules.exists(rule)))
			throw "Unsupported layout rule set";
		var hasFaces = layout.info.keepsMapTiles();
		var knownFaces = new Map<String, Bool>();
		for (rule in rules)
			for (face in rule.kinds())
				knownFaces.set(face, true);
		for (place in layout.places)
			if ((hasFaces || place.tile != "") && (hasControlCharacters(place.tile) || !knownFaces.exists(place.tile)))
				throw "Unsupported layout tile face";
	}

	static function hasControlCharacters(value:String):Bool {
		return ~/[\x00-\x1f\x7f-\x9f]/.match(value);
	}

	static function readLegacy(id:String, bytes:Bytes):CatalogLayout {
		var text = LayoutCodec.decodeText(bytes);
		if (text.charCodeAt(0) == 0xfeff)
			text = text.substr(1);
		if (~/[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f]/.match(text))
			throw "Invalid legacy layout text";
		var lines = [for (raw in text.split("\n")) if (StringTools.trim(raw) != "") StringTools.trim(raw)];
		var first = 0;
		while (first < lines.length && StringTools.startsWith(lines[first], "#"))
			first++;
		if (first < lines.length && StringTools.startsWith(lines[first], "kmahjongg-layout")) {
			var header = lines.splice(first, 1)[0];
			checkKMahjongg(header, lines);
			lines.unshift(header);
		} else
			checkPlacesList(lines);

		var normalized = lines.join("\n");
		var info = LayoutInfo.fromMap(id, normalized);
		var places = info.parsePlaces(normalized);
		info.w = Std.int(Math.min(info.w, LayoutCodec.MAX_DIMENSION));
		LayoutCodec.encode(info, places);
		return {info: info, places: places};
	}

	static function checkPlacesList(lines:Array<String>):Void {
		var count = 0;
		for (line in lines) {
			if (StringTools.startsWith(line, "#")) {
				checkDetail(line);
				continue;
			}
			var parts = line.split(",");
			if (parts.length < 3 || parts.length > 4)
				throw "Invalid legacy tile record";
			for (i in 0...3)
				checkNumber(StringTools.trim(parts[i]));
			if (++count > LayoutCodec.MAX_TILES)
				throw "Layout has too many tiles";
		}
	}

	static function checkKMahjongg(header:String, lines:Array<String>):Void {
		if (header != "kmahjongg-layout-v1.0" && header != "kmahjongg-layout-v1.1")
			throw "Unsupported KMahjongg map version";
		var height = 16;
		var depth = 5;
		var rows = 0;
		var count = 0;
		var dimensions = new Map<String, Bool>();
		for (line in lines) {
			var key = line.charAt(0);
			if (key == "#") {
				checkDetail(line);
				continue;
			}
			if (key == "w" || key == "h" || key == "d") {
				if (rows > 0 || dimensions.exists(key))
					throw "Invalid KMahjongg dimension header";
				var value = checkNumber(StringTools.trim(line.substr(1)));
				dimensions.set(key, true);
				if (key == "h")
					height = value;
				else if (key == "d")
					depth = value;
				continue;
			}
			if (++rows > height * depth || line.length > 256 || ~/[^.1234]/.match(line))
				throw "Invalid KMahjongg row";
			for (i in 0...line.length)
				if (line.charCodeAt(i) == "1".code && ++count > LayoutCodec.MAX_TILES)
					throw "Layout has too many tiles";
		}
	}

	static function checkDetail(line:String):Void {
		var detail = StringTools.trim(line.substr(1));
		var space = detail.indexOf(" ");
		var key = (space < 0 ? detail : detail.substr(0, space)).toLowerCase();
		var value = space < 0 ? "" : StringTools.trim(detail.substr(space + 1));
		switch (key) {
			case "@size":
				var dimensions = [for (part in value.split(" ")) if (part != "") part];
				if (dimensions.length != 3)
					throw "Invalid legacy layout dimensions";
				for (dimension in dimensions)
					checkNumber(dimension);
			case "@random-style":
				if (checkNumber(value) > LayoutInfo.KEEP_MAP_TILES)
					throw "Unsupported legacy tile style";
			case "@name", "@rules":
				if (value == "")
					throw "Missing legacy layout detail";
			default:
		}
	}

	static function checkNumber(text:String):Int {
		if (text.length == 0 || text.length > 3 || ~/[^0-9]/.match(text))
			throw "Invalid legacy layout number";
		var value = Std.parseInt(text);
		if (value > LayoutCodec.MAX_DIMENSION)
			throw "Legacy layout number exceeds the format limit";
		return value;
	}
}
