package qenomj.editor;

import haxe.Int64;
import haxe.crypto.Base64;
import haxe.crypto.Crc32;
import haxe.io.Bytes;
import qenomj.core.Game;
import qenomj.core.GameMode;
import qenomj.core.LayoutCatalog.CatalogLayout;
import qenomj.core.LayoutCodec;
import qenomj.core.RuleSet;
import qenomj.core.Seed;

typedef ChallengeData = {
	/** Decoded custom layout and tile positions. */
	var layout:CatalogLayout;
	/** Unsigned seed for replaying the shared deal. */
	var seed:Int64;
	/** Difficulty of the shared deal. */
	var difficulty:Int;
}

/**
	An exact starting deal carried in an unpadded Base64URL #c= fragment. The v1 body holds
	one byte each for format version, generation version, mode, and difficulty, then a
	little-endian unsigned 32-bit seed and the ordered QMJL layout. A little-endian CRC-32
	of the whole body detects corruption of the layout and deal metadata.
**/
class ChallengeCode {
	/** URL fragment prefix for a shared challenge. */
	public static inline final FRAGMENT_PREFIX = "#c=";
	static inline final WIRE_VERSION = 1;
	static inline final HEADER_BYTES = 8;
	static inline final CHECKSUM_BYTES = 4;
	static inline final MAX_BYTES = HEADER_BYTES + LayoutCodec.MAX_BYTES + CHECKSUM_BYTES;
	/** Maximum accepted challenge link length. */
	public static final MAX_TEXT_CHARS = LayoutCode.MAX_TEXT_CHARS + Std.int((HEADER_BYTES + CHECKSUM_BYTES) * 4 / 3);
	static inline final INVALID = "Invalid challenge code or link.";
	static inline final LAYOUT_ID = "shared_challenge";

	/** Returns a shareable link when an app URL is available, or a pasteable fragment. */
	public static function encode(game:Game, ?baseUrl:String):String {
		if (!Seed.isValid(game.seed) || game.difficulty < 0 || game.difficulty > 3)
			throw INVALID;
		var info = game.layout.clone();
		info.id = LAYOUT_ID;
		var mode = switch (info.mode) {
			case Mahjong: 0;
			case ShisenSho: 1;
			case ShisenGravity: 2;
		};
		var places = mode == 0 ? game.places : info.gridPlaces();
		info.mode = Mahjong;
		var layout = LayoutCodec.encode(info, places);
		var end = HEADER_BYTES + layout.length;
		var bytes = Bytes.alloc(end + CHECKSUM_BYTES);
		bytes.set(0, WIRE_VERSION);
		bytes.set(1, Game.GENERATION_VERSION);
		bytes.set(2, mode);
		bytes.set(3, game.difficulty);
		bytes.setInt32(4, game.seed.low);
		bytes.blit(HEADER_BYTES, layout, 0, layout.length);
		bytes.setInt32(end, checksum(bytes, end));
		return (LayoutCode.cleanBaseUrl(baseUrl) ?? "") + FRAGMENT_PREFIX + Base64.urlEncode(bytes);
	}

	/** Returns null for other text. Rejects unsupported versions before reading their fields. */
	public static function decode(text:String, rules:Map<String, RuleSet>):Null<ChallengeData> {
		var bytes = LayoutCode.decodePayload(text, null, FRAGMENT_PREFIX, MAX_BYTES, INVALID, "The challenge code is too large.");
		if (bytes == null)
			return null;
		var end = bytes.length - CHECKSUM_BYTES;
		if (end < HEADER_BYTES || bytes.getInt32(end) != checksum(bytes, end))
			throw INVALID;
		if (bytes.get(0) != WIRE_VERSION)
			throw "Unsupported challenge format version.";
		if (bytes.get(1) != Game.GENERATION_VERSION)
			throw "Unsupported challenge generation version.";
		var mode:GameMode = switch (bytes.get(2)) {
			case 0: Mahjong;
			case 1: ShisenSho;
			case 2: ShisenGravity;
			default: throw INVALID;
		};
		var difficulty = bytes.get(3);
		if (difficulty > 3)
			throw INVALID;
		var layout = LayoutImport.readBinary(LAYOUT_ID, bytes.sub(HEADER_BYTES, end - HEADER_BYTES), rules);
		if (mode != Mahjong)
			checkGrid(layout);
		layout.info.mode = mode;
		return {layout: layout, seed: Int64.make(0, bytes.getInt32(4)), difficulty: difficulty};
	}

	static function checkGrid(layout:CatalogLayout):Void {
		var info = layout.info;
		if (info.keepsMapTiles() || (info.w & 1) != 0 || (info.h & 1) != 0
			|| info.cols() * info.rows() * info.layers() != layout.places.length)
			throw "Invalid challenge grid.";
		var grid = info.gridPlaces();
		for (i in 0...grid.length) {
			var tile = layout.places[i];
			var cell = grid[i];
			if (tile.r != cell.r || tile.c != cell.c || tile.l != cell.l)
				throw "Invalid challenge grid.";
		}
	}

	static function checksum(bytes:Bytes, end:Int):Int {
		var crc = new Crc32();
		crc.update(bytes, 0, end);
		return crc.get();
	}
}
