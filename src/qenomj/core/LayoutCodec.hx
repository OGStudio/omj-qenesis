package qenomj.core;

import haxe.io.Bytes;
import haxe.io.BytesBuffer;

/** QMJL v1 layout metadata and ordered tiles, as defined in docs/QMJL_V1.md. */
class LayoutCodec {
	/** Maximum encoded layout size in bytes. */
	public static inline final MAX_BYTES:Int = 80 * 1024;
	/** Maximum tile count in a layout. */
	public static inline final MAX_TILES:Int = 1024;
	/** Maximum size along each layout axis. */
	public static inline final MAX_DIMENSION:Int = 255;
	static inline final MAX_COLUMN:Int = 255;
	static inline final ROW_STRIDE:Int = 512;
	static inline final DICTIONARY_SIZE:Int = 16;
	static inline final NAME:Int = 1;
	static inline final HIDDEN:Int = 2;
	static inline final RULES:Int = 4;
	static inline final MANUAL:Int = 8;
	static inline final ORDER:Int = 16;
	static inline final REFLECT_X:Int = 32;
	static inline final REFLECT_Y:Int = 64;

	/** Reads a whole UTF-8 text file with the same scalar validation as QMJL text. */
	public static function decodeText(bytes:Bytes):String {
		return LayoutReader.utf8(bytes, 0, bytes.length);
	}

	/** Encodes a Mahjong layout or throws if it is outside the v1 bounds. */
	public static function encode(info:LayoutInfo, places:Array<Place>):Bytes {
		var count = places.length;
		checkDimensions(info.w, info.h, info.d, count);
		if (info.mode != Mahjong)
			throw "QMJL only supports Mahjong layouts";

		var positions = new Map<Int, Int>();
		for (i in 0...count) {
			var p = places[i];
			recordAnchor(info, positions, p.c, p.r, p.l, i);
		}

		var sorted = places.copy();
		sorted.sort(comparePlaces);
		var order = new Array<Int>();
		var explicitOrder = false;
		for (i in 0...count) {
			var p = sorted[i];
			var original = positions.get(anchorKey(info, p.c, p.r, p.l));
			order[original] = i;
			if (original != i)
				explicitOrder = true;
		}

		var sumX = reflectionSum(info, sorted, positions, true);
		var sumY = reflectionSum(info, sorted, positions, false);
		var name = info.name != LayoutInfo.nameFromId(info.id) ? textBytes(info.name, 1, 127) : null;
		var rules = info.forceRules != null ? textBytes(info.forceRules, 1, 63) : null;
		var manual = info.keepsMapTiles();
		var flags = (name == null ? 0 : NAME) | (info.menuIndex < 0 ? HIDDEN : 0) | (rules == null ? 0 : RULES)
			| (manual ? MANUAL : 0) | (explicitOrder ? ORDER : 0) | (sumX < 0 ? 0 : REFLECT_X) | (sumY < 0 ? 0 : REFLECT_Y);

		var out = new LayoutWriter();
		out.bytes.addString("QMJL");
		out.bytes.addByte(1);
		out.bytes.addByte(flags);
		out.bytes.addByte(info.w);
		out.bytes.addByte(info.h);
		out.bytes.addByte(info.d);
		out.u16(count);
		if (name != null)
			out.text(name);
		if (rules != null)
			out.text(rules);
		if (count > 0) {
			writeGeometry(out, info, sorted, sumX, sumY);
			if (explicitOrder) {
				var width = indexWidth(count);
				for (index in order)
					out.bits(index, width);
			}
			out.align();
		}
		if (manual)
			writeFaces(out, places);

		var body = out.bytes.getBytes();
		if (body.length + 2 > MAX_BYTES)
			throw "QMJL payload exceeds the size limit";
		var result = Bytes.alloc(body.length + 2);
		result.blit(0, body, 0, body.length);
		var check = crc16(body, body.length);
		result.set(body.length, check >>> 8);
		result.set(body.length + 1, check & 0xff);
		return result;
	}

	/** Decodes a bounded v1 payload or throws if the data is invalid. The caller provides its id. */
	public static function decode(id:String, bytes:Bytes):{info:LayoutInfo, places:Array<Place>} {
		if (bytes.length < 13 || bytes.length > MAX_BYTES)
			throw "Invalid QMJL payload length";
		var end = bytes.length - 2;
		var check = (bytes.get(end) << 8) | bytes.get(end + 1);
		if (crc16(bytes, end) != check)
			throw "Invalid QMJL checksum";

		var input = new LayoutReader(bytes, end);
		if (input.byte() != "Q".code || input.byte() != "M".code || input.byte() != "J".code || input.byte() != "L".code)
			throw "Invalid QMJL magic";
		if (input.byte() != 1)
			throw "Unsupported QMJL version";
		var flags = input.byte();
		if ((flags & 0x80) != 0)
			throw "Unknown QMJL flags";
		var w = input.byte();
		var h = input.byte();
		var d = input.byte();
		var count = input.u16();
		checkDimensions(w, h, d, count);
		if (count == 0 && (flags & (ORDER | REFLECT_X | REFLECT_Y)) != 0)
			throw "Unexpected geometry flags for an empty QMJL layout";

		var name = (flags & NAME) != 0 ? input.text(1, 127) : LayoutInfo.nameFromId(id);
		var manual = (flags & MANUAL) != 0;
		var info = new LayoutInfo(id, name, w, h, d, 0, manual ? LayoutInfo.KEEP_MAP_TILES : 1, (flags & HIDDEN) != 0 ? -1 : 0);
		if ((flags & RULES) != 0)
			info.forceRules = input.text(1, 63);

		var places:Array<Place> = [];
		if (count > 0) {
			places = readGeometry(input, info, flags, count);
			if ((flags & ORDER) != 0)
				places = readOrder(input, places);
			input.align();
		}
		if (manual)
			readFaces(input, places);
		if (!input.atEnd())
			throw "Unexpected trailing QMJL data";
		for (i in 0...places.length)
			places[i].index = i;
		info.computeHash(places);
		return {info: info, places: places};
	}

	static function checkDimensions(w:Int, h:Int, d:Int, count:Int):Void {
		if (w < 0 || w > MAX_DIMENSION || h < 0 || h > MAX_DIMENSION || d < 0 || d > MAX_DIMENSION || count > MAX_TILES)
			throw "Invalid QMJL dimensions or tile count";
		if (count > 0 && (w < 2 || h < 2 || d < 1))
			throw "Invalid dimensions for nonempty QMJL geometry";
	}

	/** Validates an anchor while allowing legacy maps with understated widths. */
	static function checkAnchor(info:LayoutInfo, x:Int, y:Int, layer:Int):Void {
		if (x < 0 || x > MAX_COLUMN || y < 0 || y > info.h - 2 || layer < 0 || layer >= info.d)
			throw "QMJL anchor is outside the allowed bounds";
	}

	static inline function anchorKey(info:LayoutInfo, x:Int, y:Int, layer:Int):Int
		return (layer * info.h + y) * ROW_STRIDE + x;

	/** Rejects overlaps using padded keys that cannot alias across rows or layers. */
	static function recordAnchor(info:LayoutInfo, positions:Map<Int, Int>, x:Int, y:Int, layer:Int, index:Int):Void {
		checkAnchor(info, x, y, layer);
		var key = anchorKey(info, x, y, layer);
		for (dy in -1...2)
			for (dx in -1...2)
				if (positions.exists(key + dy * ROW_STRIDE + dx))
					throw "Overlapping QMJL tile footprints";
		positions.set(key, index);
	}

	static function comparePlaces(a:Place, b:Place):Int {
		if (a.l != b.l)
			return a.l - b.l;
		if (a.r != b.r)
			return a.r - b.r;
		return a.c - b.c;
	}

	static function reflectionSum(info:LayoutInfo, places:Array<Place>, positions:Map<Int, Int>, horizontal:Bool):Int {
		if (places.length == 0)
			return -1;
		var min = 255;
		var max = 0;
		for (p in places) {
			var coordinate = horizontal ? p.c : p.r;
			if (coordinate < min)
				min = coordinate;
			if (coordinate > max)
				max = coordinate;
		}
		if (min == max)
			return -1;
		var sum = min + max;
		for (p in places) {
			var x = horizontal ? sum - p.c : p.c;
			var y = horizontal ? p.r : sum - p.r;
			if (!positions.exists(anchorKey(info, x, y, p.l)))
				return -1;
		}
		return sum;
	}

	static function writeGeometry(out:LayoutWriter, info:LayoutInfo, places:Array<Place>, sumX:Int, sumY:Int):Void {
		if (sumX >= 0)
			out.gamma(sumX + 1);
		if (sumY >= 0)
			out.gamma(sumY + 1);
		var rows:Array<{flat:Int, columns:Array<Int>}> = [];
		for (p in places) {
			if ((sumX >= 0 && 2 * p.c > sumX) || (sumY >= 0 && 2 * p.r > sumY))
				continue;
			var flat = p.l * info.h + p.r;
			if (rows.length == 0 || rows[rows.length - 1].flat != flat)
				rows.push({flat: flat, columns: []});
			rows[rows.length - 1].columns.push(p.c);
		}

		out.gamma(rows.length);
		var previousFlat = -1;
		var dictionary:Array<Array<Int>> = [];
		for (row in rows) {
			out.gamma(row.flat - previousFlat);
			previousFlat = row.flat;

			var index = findRow(dictionary, row.columns);
			out.gamma(index + 2);
			if (index < 0)
				writeRuns(out, row.columns);
			rememberRow(dictionary, row.columns, index);
		}
	}

	static function writeRuns(out:LayoutWriter, columns:Array<Int>):Void {
		var runs:Array<{start:Int, length:Int}> = [];
		var previous = -1;
		for (x in columns) {
			if (runs.length > 0 && x == previous + 2)
				runs[runs.length - 1].length++;
			else
				runs.push({start: x, length: 1});
			previous = x;
		}
		out.gamma(runs.length);
		var previousEnd = -1;
		for (run in runs) {
			out.gamma(run.start - previousEnd);
			out.gamma(run.length);
			previousEnd = run.start + 2 * (run.length - 1);
		}
	}

	static function readGeometry(input:LayoutReader, info:LayoutInfo, flags:Int, count:Int):Array<Place> {
		var sumX = (flags & REFLECT_X) != 0 ? input.gamma(2 * MAX_COLUMN + 1) - 1 : -1;
		var sumY = (flags & REFLECT_Y) != 0 ? input.gamma(2 * (info.h - 2) + 1) - 1 : -1;
		var rowCount = input.gamma(count);
		var previousFlat = -1;
		var reflectedX = false;
		var reflectedY = false;
		var dictionary:Array<Array<Int>> = [];
		var positions = new Map<Int, Int>();
		var places:Array<Place> = [];
		for (_ in 0...rowCount) {
			var flat = previousFlat + input.gamma(info.h * info.d - 1 - previousFlat);
			previousFlat = flat;
			var y = flat % info.h;
			var layer = Std.int(flat / info.h);
			var mirrorY = sumY >= 0 ? sumY - y : y;
			checkAnchor(info, 0, y, layer);
			checkAnchor(info, 0, mirrorY, layer);
			if (mirrorY < y)
				throw "Invalid QMJL mirrored row";
			reflectedY = reflectedY || mirrorY != y;

			var token = input.gamma(dictionary.length + 1);
			var index = token - 2;
			var columns = index < 0 ? readRuns(input, count - places.length) : dictionary[index];
			if (index < 0 && findRow(dictionary, columns) >= 0)
				throw "A QMJL literal row is already in the dictionary";
			rememberRow(dictionary, columns, index);
			for (x in columns) {
				var mirrorX = sumX >= 0 ? sumX - x : x;
				checkAnchor(info, mirrorX, y, layer);
				if (mirrorX < x)
					throw "Invalid QMJL mirrored column";
				reflectedX = reflectedX || mirrorX != x;
				var expansion = (mirrorX != x ? 2 : 1) * (mirrorY != y ? 2 : 1);
				if (expansion > count - places.length)
					throw "QMJL geometry exceeds the declared tile count";

				var columnsToAdd = mirrorX == x ? [x] : [x, mirrorX];
				var rowsToAdd = mirrorY == y ? [y] : [y, mirrorY];
				for (row in rowsToAdd)
					for (column in columnsToAdd) {
						recordAnchor(info, positions, column, row, layer, places.length);
						places.push(new Place(row, column, layer));
					}
			}
		}
		if (places.length != count)
			throw "QMJL geometry does not match the declared tile count";
		if ((sumX >= 0 && !reflectedX) || (sumY >= 0 && !reflectedY))
			throw "QMJL reflection has no distinct partner";
		places.sort(comparePlaces);
		return places;
	}

	static function readRuns(input:LayoutReader, budget:Int):Array<Int> {
		var runs = input.gamma(budget);
		var columns:Array<Int> = [];
		var previousEnd = -1;
		for (i in 0...runs) {
			var start = previousEnd + input.gamma(MAX_COLUMN - previousEnd);
			if (i > 0 && start == previousEnd + 2)
				throw "A QMJL literal row splits a horizontal run";
			var maxLength = ((MAX_COLUMN - start) >> 1) + 1;
			var remaining = budget - columns.length - (runs - i - 1);
			var length = input.gamma(remaining < maxLength ? remaining : maxLength);
			for (j in 0...length)
				columns.push(start + 2 * j);
			previousEnd = start + 2 * (length - 1);
		}
		return columns;
	}

	static function findRow(dictionary:Array<Array<Int>>, columns:Array<Int>):Int {
		for (i in 0...dictionary.length) {
			var candidate = dictionary[i];
			if (candidate.length != columns.length)
				continue;
			var equal = true;
			for (j in 0...columns.length)
				if (candidate[j] != columns[j]) {
					equal = false;
					break;
				}
			if (equal)
				return i;
		}
		return -1;
	}

	static function rememberRow(dictionary:Array<Array<Int>>, columns:Array<Int>, index:Int):Void {
		if (index >= 0)
			dictionary.splice(index, 1);
		dictionary.unshift(columns);
		if (dictionary.length > DICTIONARY_SIZE)
			dictionary.pop();
	}

	static function readOrder(input:LayoutReader, sorted:Array<Place>):Array<Place> {
		var width = indexWidth(sorted.length);
		var ordered:Array<Place> = [];
		var seen = new Map<Int, Bool>();
		for (_ in 0...sorted.length) {
			var index = input.bits(width);
			if (index >= sorted.length || seen.exists(index))
				throw "Invalid QMJL place order";
			seen.set(index, true);
			ordered.push(sorted[index]);
		}
		return ordered;
	}

	static function writeFaces(out:LayoutWriter, places:Array<Place>):Void {
		var faces:Array<Bytes> = [];
		var faceIndex = new Map<String, Int>();
		var indices:Array<Int> = [];
		for (p in places) {
			var face = textBytes(p.tile, 0, 63);
			var key = face.toHex();
			var index = faceIndex.get(key);
			if (index == null) {
				index = faces.length;
				faces.push(face);
				faceIndex.set(key, index);
			}
			indices.push(index);
		}
		out.u16(faces.length);
		for (face in faces)
			out.text(face);
		var width = indexWidth(faces.length);
		for (index in indices)
			out.bits(index, width);
		out.align();
	}

	static function readFaces(input:LayoutReader, places:Array<Place>):Void {
		var count = input.u16();
		if (count > places.length || (count == 0 && places.length > 0))
			throw "Invalid QMJL face dictionary size";
		var faces:Array<String> = [];
		var seen = new Map<String, Bool>();
		for (_ in 0...count) {
			var face = input.text(0, 63);
			var key = Bytes.ofString(face).toHex();
			if (seen.exists(key))
				throw "Duplicate QMJL face";
			seen.set(key, true);
			faces.push(face);
		}
		var width = indexWidth(count);
		var nextNew = 0;
		for (p in places) {
			var index = input.bits(width);
			if (index >= count || index > nextNew)
				throw "Invalid QMJL face index";
			if (index == nextNew)
				nextNew++;
			p.tile = faces[index];
		}
		if (nextNew != count)
			throw "Unused QMJL face dictionary entry";
		input.align();
	}

	static function indexWidth(count:Int):Int {
		var remaining = count - 1;
		var width = 0;
		while (remaining > 0) {
			width++;
			remaining >>= 1;
		}
		return width;
	}

	static function textBytes(value:String, min:Int, max:Int):Bytes {
		if (value.length < min || value.length > max)
			throw "QMJL text length is outside the allowed bounds";
		if (hasHalfCharacter(value))
			throw "Invalid QMJL Unicode text";
		var bytes = Bytes.ofString(value);
		if (bytes.length < min || bytes.length > max)
			throw "QMJL UTF-8 length is outside the allowed bounds";
		if (LayoutReader.utf8(bytes, 0, bytes.length) != value)
			throw "Invalid QMJL Unicode text";
		return bytes;
	}

	/** Whether half of a two-unit character stands alone. HashLink crashes on turning such a text into bytes. **/
	static function hasHalfCharacter(value:String):Bool {
		var open = false;
		for (i in 0...value.length) {
			var code = StringTools.fastCodeAt(value, i);
			var second = code >= 0xdc00 && code <= 0xdfff;
			if (second != open)
				return true;
			open = code >= 0xd800 && code <= 0xdbff;
		}
		return open;
	}

	static function crc16(bytes:Bytes, length:Int):Int {
		var crc = 0xffff;
		for (i in 0...length) {
			crc ^= bytes.get(i) << 8;
			for (_ in 0...8)
				crc = ((crc << 1) ^ ((crc & 0x8000) != 0 ? 0x1021 : 0)) & 0xffff;
		}
		return crc;
	}
}

/** Byte fields and MSB-first bit fields share a buffer. Align before adding byte fields. */
private class LayoutWriter {
	/** Output buffer containing the completed bytes. */
	public final bytes = new BytesBuffer();
	var pending = 0;
	var used = 0;

	/** Creates a writer with an empty buffer. */
	public function new() {}

	/** Writes an unsigned 16-bit value in big-endian order. */
	public function u16(value:Int):Void {
		bytes.addByte(value >>> 8);
		bytes.addByte(value & 0xff);
	}

	/** Writes a byte length followed by the text bytes. */
	public function text(value:Bytes):Void {
		bytes.addByte(value.length);
		bytes.add(value);
	}

	/** Writes a positive integer using Elias gamma coding. */
	public function gamma(value:Int):Void {
		var remaining = value;
		var digits = 1;
		while (remaining > 1) {
			remaining >>= 1;
			digits++;
		}
		bits(0, digits - 1);
		bits(value, digits);
	}

	/** Writes the requested low bits, most significant first. */
	public function bits(value:Int, width:Int):Void {
		for (i in 0...width) {
			pending = (pending << 1) | ((value >>> (width - i - 1)) & 1);
			used++;
			if (used == 8)
				align();
		}
	}

	/** Pads the current byte with zeros and flushes it. */
	public function align():Void {
		if (used > 0) {
			bytes.addByte(pending << (8 - used));
			pending = 0;
			used = 0;
		}
	}
}

/** All reads end before the CRC footer. Gamma decoding is bounded before any shift or expansion. */
private class LayoutReader {
	final bytes:Bytes;
	final end:Int;
	var offset = 0;
	var current = 0;
	var unread = 0;

	/** Creates a reader bounded by the exclusive payload end. */
	public function new(bytes:Bytes, end:Int) {
		this.bytes = bytes;
		this.end = end;
	}

	/** Reads one byte or throws at the payload boundary. */
	public function byte():Int {
		if (offset >= end)
			throw "Truncated QMJL payload";
		return bytes.get(offset++);
	}

	/** Reads a big-endian unsigned 16-bit value. */
	public function u16():Int {
		var high = byte();
		return (high << 8) | byte();
	}

	/** Reads length-prefixed UTF-8 within the given byte bounds. */
	public function text(min:Int, max:Int):String {
		var length = byte();
		if (length < min || length > max || length > end - offset)
			throw "Invalid QMJL UTF-8 length";
		var value = utf8(bytes, offset, length);
		offset += length;
		return value;
	}

	/** Reads a positive gamma-coded integer bounded by max. */
	public function gamma(max:Int):Int {
		if (max < 1)
			throw "QMJL gamma field has no remaining capacity";
		var zeros = 0;
		while (bit() == 0) {
			zeros++;
			if ((max >>> zeros) == 0)
				throw "QMJL gamma field exceeds the allowed bounds";
		}
		var value = (1 << zeros) | bits(zeros);
		if (value > max)
			throw "QMJL gamma field exceeds the allowed bounds";
		return value;
	}

	function bit():Int {
		if (unread == 0) {
			current = byte();
			unread = 8;
		}
		return (current >>> --unread) & 1;
	}

	/** Reads the requested number of bits, most significant first. */
	public function bits(width:Int):Int {
		var value = 0;
		for (_ in 0...width)
			value = (value << 1) | bit();
		return value;
	}

	/** Checks that unread padding bits are zero and discards them. */
	public function align():Void {
		if ((current & ((1 << unread) - 1)) != 0)
			throw "Nonzero QMJL padding";
		unread = 0;
	}

	/** Whether the payload and any buffered bits are exhausted. */
	public function atEnd():Bool {
		return offset == end && unread == 0;
	}

	/** Decode Unicode scalars consistently even on targets with lenient Bytes.getString. */
	public static function utf8(bytes:Bytes, start:Int, length:Int):String {
		var output = new StringBuf();
		var pos = start;
		var end = start + length;
		while (pos < end) {
			var lead = bytes.get(pos++);
			var continuation:Int;
			var code:Int;
			var minimum:Int;
			if (lead < 0x80) {
				output.addChar(lead);
				continue;
			} else if (lead >= 0xc2 && lead <= 0xdf) {
				continuation = 1;
				code = lead & 0x1f;
				minimum = 0x80;
			} else if (lead >= 0xe0 && lead <= 0xef) {
				continuation = 2;
				code = lead & 0x0f;
				minimum = 0x800;
			} else if (lead >= 0xf0 && lead <= 0xf4) {
				continuation = 3;
				code = lead & 0x07;
				minimum = 0x10000;
			} else
				throw "Invalid QMJL UTF-8 lead byte";
			if (continuation > end - pos)
				throw "Truncated QMJL UTF-8 sequence";
			for (_ in 0...continuation) {
				var next = bytes.get(pos++);
				if ((next & 0xc0) != 0x80)
					throw "Invalid QMJL UTF-8 continuation byte";
				code = (code << 6) | (next & 0x3f);
			}
			if (code < minimum || (code >= 0xd800 && code <= 0xdfff) || code > 0x10ffff)
				throw "Invalid QMJL Unicode scalar";
			#if js
			output.add(js.Syntax.code("String.fromCodePoint({0})", code));
			#else
			output.addChar(code);
			#end
		}
		return output.toString();
	}
}
