package qenomj.editor;

import haxe.io.Bytes;
import qenomj.core.LayoutCatalog;
import qenomj.core.LayoutCatalog.CatalogLayout;

/** Outcome of `LayoutStore.save`. */
typedef SaveResult = {
	/** Whether the map was written (desktop) or handed to the browser (html5). */
	var ok:Bool;

	/** Where it went: the file written, or the download's file name. */
	var path:String;

	/** Why it failed, when `ok` is false. */
	var ?error:String;
}

/**
	The layout map files: reading the layouts folder and saving a new map.

	Reading goes through `hxd.Res`, so it sees the same files as the rest of the game: the
	composed resource root on desktop (`-D resourcesPath`, `build/res`) and `res.pak` in the
	browser.

	Saving depends on the platform (`saveMode`):
	- desktop (hl): the project's own `res/qenomj/layouts/`, the source `qbt` composes the
	  resource root from, so the map survives the next build; the file is also written to the
	  resource root the running game reads, so the next start lists it without a build. When
	  the project's `res` cannot be found (a packaged game), only the resource root is written.
	- html5: the browser downloads the map (`<id>.qmjl`); put it into `res/qenomj/layouts/` to
	  ship it.
	- elsewhere (mobile): not available.
**/
class LayoutStore {
	/** Folder of the maps, relative to the resource root. */
	public static inline final DIR:String = "qenomj/layouts";

	#if debug
	/**
		While set (playtests), desktop saves go only to this folder: neither the project's
		`res` nor the resource root is written.
	**/
	public static var redirect:Null<String> = null;
	#end

	/** How `save` stores a map on this platform: "file", "download" or "none". */
	public static var saveMode(get, never):String;

	static function get_saveMode():String {
		#if js
		return "download";
		#elseif (hl && !(android || ios))
		return "file";
		#else
		return "none";
		#end
	}

	/** Decodes the packaged layouts and any legacy imports in the resource folder. */
	public static function readAll():Array<CatalogLayout> {
		var files = new Map<String, hxd.fs.FileEntry>();
		for (e in entries())
			files.set(e.entry.name, e.entry);
		return LayoutCatalog.read([for (file in files.keys()) file], file -> files[file].getBytes(),
			(file, err) -> trace('LayoutStore: cannot load $DIR/$file: ${err.message}'));
	}

	static function entries():Array<hxd.res.Any> {
		return try [for (e in hxd.Res.loader.dir(DIR)) if (!e.entry.isDirectory) e] catch (e:Dynamic) [];
	}

	/** Whether the layouts folder has a native or legacy file for `id`. */
	public static function exists(id:String):Bool {
		for (e in entries())
			if (LayoutCatalog.accepts(e.entry.name) && haxe.io.Path.withoutExtension(e.entry.name).toLowerCase() == id.toLowerCase())
				return true;
		return false;
	}

	/** Stores the QMJL payload as `<id>.qmjl` (see the class doc). */
	public static function save(id:String, bytes:Bytes):SaveResult {
		var file = '$id.${LayoutCatalog.NATIVE_EXTENSION}';
		#if js
		try {
			var blob = new js.html.Blob([bytes.getData()], {type: "application/octet-stream"});
			var url = js.html.URL.createObjectURL(blob);
			var a = js.Browser.document.createAnchorElement();
			a.href = url;
			a.download = file;
			js.Browser.document.body.appendChild(a);
			a.click();
			a.remove();
			haxe.Timer.delay(() -> js.html.URL.revokeObjectURL(url), 10000);
			return {ok: true, path: file};
		} catch (e:Dynamic) {
			return {ok: false, path: file, error: Std.string(e)};
		}
		#elseif (hl && !(android || ios))
		var targets = targetDirs();
		var written:Null<String> = null;
		try {
			for (dir in targets) {
				if (!sys.FileSystem.exists(dir))
					sys.FileSystem.createDirectory(dir);
				var path = haxe.io.Path.join([dir, file]);
				sys.io.File.saveBytes(path, bytes);
				if (written == null)
					written = path;
			}
		} catch (e:Dynamic) {
			return {ok: false, path: written ?? file, error: Std.string(e)};
		}
		return {ok: true, path: written};
		#else
		return {ok: false, path: file, error: "Saving layouts is not available on this platform."};
		#end
	}

	#if (hl && !(android || ios))
	/**
		The folders `save` writes, the project's own first: `res/qenomj/layouts` of the project
		that holds the composed resource root (`<project>/build/res`), or of the working
		directory, when that `res` exists; then the resource root the game reads.
	**/
	static function targetDirs():Array<String> {
		#if debug
		if (redirect != null)
			return [redirect];
		#end
		var root = resourceRoot();
		var result:Array<String> = [];
		var candidates:Array<String> = [];
		var norm = root.split("\\").join("/");
		if (StringTools.endsWith(norm.toLowerCase(), "/build/res"))
			candidates.push(haxe.io.Path.join([haxe.io.Path.directory(haxe.io.Path.directory(norm)), "res"]));
		candidates.push(haxe.io.Path.join([Sys.getCwd(), "res"]));
		for (c in candidates) {
			var full = sys.FileSystem.exists(c) ? sys.FileSystem.fullPath(c) : null;
			if (full != null && sys.FileSystem.isDirectory(haxe.io.Path.join([full, "qenomj"])) && !sameDir(full, root)) {
				result.push(haxe.io.Path.join([full, DIR]));
				break;
			}
		}
		result.push(haxe.io.Path.join([root, DIR]));
		return result;
	}

	/** Absolute path of the resource root the game reads. */
	static function resourceRoot():String {
		#if resourcesPath
		var root = haxe.macro.Compiler.getDefine("resourcesPath");
		#else
		var root = "res";
		#end
		return sys.FileSystem.exists(root) ? sys.FileSystem.fullPath(root) : root;
	}

	static function sameDir(a:String, b:String):Bool {
		inline function key(p:String)
			return haxe.io.Path.removeTrailingSlashes(p.split("\\").join("/")).toLowerCase();
		return key(a) == key(b);
	}
	#end
}
