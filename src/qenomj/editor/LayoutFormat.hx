package qenomj.editor;

import haxe.io.Bytes;
import qenomj.core.LayoutCatalog.CatalogLayout;
import qenomj.core.LayoutCodec;
import qenomj.core.LayoutInfo;

/** File output and ID generation for the layout editor. */
class LayoutFormat {
	/** Writes the editor's geometry in the place order used for play. */
	public static function write(model:LayoutModel, id:String, name:String):Bytes {
		var layout = snapshot(model, id, name);
		return LayoutCodec.encode(layout.info, layout.places);
	}

	/** Takes a portable snapshot of the current draft. */
	public static function snapshot(model:LayoutModel, id:String, name:String):CatalogLayout {
		var width = Std.int(Math.min(model.cols, LayoutCodec.MAX_DIMENSION));
		var height = Std.int(Math.min(model.rows, LayoutCodec.MAX_DIMENSION));
		var info = new LayoutInfo(id, name, width, height, model.depth, 0, 1, 0);
		return {info: info, places: model.toPlaces()};
	}

	/**
		A file id for a layout name: lower case ASCII letters and digits, other runs of
		characters as one `_` ("The Turtle" -> "the_turtle"). Names without such characters
		(e.g. Cyrillic) give "layout".
	**/
	public static function idFor(name:String):String {
		var out = new StringBuf();
		var gap = false;
		for (i in 0...name.length) {
			var ch = name.charCodeAt(i);
			if (ch >= "A".code && ch <= "Z".code)
				ch += 32;
			var ok = (ch >= "a".code && ch <= "z".code) || (ch >= "0".code && ch <= "9".code);
			if (ok) {
				if (gap && out.length > 0)
					out.add("_");
				out.addChar(ch);
				gap = false;
			} else
				gap = true;
		}
		var id = out.toString();
		return id == "" ? "layout" : id;
	}
}
