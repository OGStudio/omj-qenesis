package qenomj.core;

import haxe.io.Bytes;
import haxe.io.Path;

typedef CatalogLayout = {
	/** Layout metadata and dimensions. */
	var info:LayoutInfo;
	/** Tile positions in layout order. */
	var places:Array<Place>;
}

/** Bundled and installed Mahjong maps, in ID order. */
class LayoutCatalog {
	/** File extension for the native layout format. */
	public static inline final NATIVE_EXTENSION = "qmjl";

	/** Whether the filename has a supported layout extension. */
	public static function accepts(file:String):Bool {
		var ext = Path.extension(file).toLowerCase();
		return ext == NATIVE_EXTENSION || LayoutInfo.MAP_EXTENSIONS.indexOf(ext) >= 0;
	}

	/**
		For duplicate IDs, try native QMJL first, then legacy .txt, then legacy .layout.
		File name resolves ties within an extension. Invalid files fall back to the next
		candidate. A valid empty map still owns its ID but is left out of the game.
	**/
	public static function read(files:Array<String>, readBytes:String->Bytes, onError:(String, haxe.Exception)->Void):Array<CatalogLayout> {
		var candidates = [for (file in files) if (accepts(file) && file.lastIndexOf(".") > 0) file];
		candidates.sort((a, b) -> {
			var diff = priority(a) - priority(b);
			return diff != 0 ? diff : Reflect.compare(a, b);
		});
		var seen = new Map<String, Bool>();
		var result:Array<CatalogLayout> = [];
		for (file in candidates) {
			var id = Path.withoutExtension(file);
			if (seen.exists(id))
				continue;
			try {
				var bytes = readBytes(file);
				var layout = priority(file) == 0 ? LayoutCodec.decode(id, bytes) : decodeLegacy(id, bytes.toString());
				seen.set(id, true);
				if (layout.places.length > 0)
					result.push(layout);
			} catch (error:haxe.Exception) {
				onError(file, error);
			}
		}
		result.sort((a, b) -> Reflect.compare(a.info.id, b.info.id));
		LayoutInfo.numberMenu([for (layout in result) layout.info]);
		return result;
	}

	static function priority(file:String):Int {
		var ext = Path.extension(file).toLowerCase();
		return ext == NATIVE_EXTENSION ? 0 : LayoutInfo.MAP_EXTENSIONS.indexOf(ext) + 1;
	}

	static function decodeLegacy(id:String, text:String):CatalogLayout {
		var info = LayoutInfo.fromMap(id, text);
		return {info: info, places: info.parsePlaces(text)};
	}
}
