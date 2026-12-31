package qenomj;

/** Outcome of `Screenshot.save`. **/
typedef ScreenshotResult = {
	/** Whether the image was written (desktop), handed to the browser (html5) or to the share sheet (mobile). **/
	var ok:Bool;

	/** Where it went: the file written, or the download's file name. **/
	var path:String;

	/** Why it failed, when `ok` is false. **/
	var ?error:String;
}

/**
	Saving screenshots of the statistics panels (docs/ui/match-statistics.md). The capture
	itself is `App.screenshot` (it needs the application's render pass); this class crops the
	captured frame and stores the PNG:
	- desktop (hl): `<user data folder>/screenshots/<name>.png`, the folder of the saves
	  (`qenesis.core.UserDataSaves.directory`), or `screenshots` in the working directory when
	  saves have no user data folder;
	- html5: a download of `<name>.png`, as `LayoutStore` downloads maps;
	- iOS and Android: the system share sheet for `<name>.png` (`qenesis.core.ShareSheet`), from
	  which the player sends it to another app or saves it to the photos;
	- elsewhere: not available.
**/
class Screenshot {
	/** Whether this platform can save screenshots. **/
	public static var available(get, never):Bool;

	static function get_available():Bool {
		#if (js || (hl && !(android || ios)))
		return true;
		#else
		return qenesis.core.ShareSheet.available;
		#end
	}

	/** Whether a screenshot goes to the system share sheet (iOS and Android) instead of a file. **/
	public static inline var SHARES:Bool = #if (android || ios) true #else false #end;

	/** A file name `omj-<kind>-<YYYYMMDD-HHMMSS>.png` for a capture taken now. **/
	public static function fileName(kind:String):String {
		return 'omj-$kind-${StatsFormat.stamp(Date.now().getTime())}.png';
	}

	/**
		The `w` × `h` region of `pixels` (RGBA, top row first) at `x`, `y`, clamped to the
		image. Alpha is forced to opaque (the back buffer's alpha is not meaningful).
		Returns null when nothing of the region is inside the image.
	**/
	public static function crop(pixels:hxd.Pixels, x:Int, y:Int, w:Int, h:Int):Null<hxd.Pixels> {
		var x0 = clampInt(x, 0, pixels.width);
		var y0 = clampInt(y, 0, pixels.height);
		var x1 = clampInt(x + w, 0, pixels.width);
		var y1 = clampInt(y + h, 0, pixels.height);
		var cw = x1 - x0;
		var ch = y1 - y0;
		if (cw <= 0 || ch <= 0)
			return null;
		pixels.convert(RGBA);
		var src = pixels.bytes;
		var srcStride = pixels.width * 4;
		var out = haxe.io.Bytes.alloc(cw * ch * 4);
		for (row in 0...ch)
			out.blit(row * cw * 4, src, pixels.offset + (y0 + row) * srcStride + x0 * 4, cw * 4);
		for (i in 0...cw * ch)
			out.set(i * 4 + 3, 255);
		return new hxd.Pixels(cw, ch, out, RGBA);
	}

	/**
		Halves `pixels` (RGBA) in each direction, averaging each 2x2 block: renders made at twice
		the size come out smoothed, as the offscreen target has no multisampling.
	**/
	public static function halve(pixels:hxd.Pixels):hxd.Pixels {
		pixels.convert(RGBA);
		var w = pixels.width >> 1;
		var h = pixels.height >> 1;
		var src = pixels.bytes;
		var stride = pixels.width * 4;
		var out = haxe.io.Bytes.alloc(w * h * 4);
		for (y in 0...h) {
			var row0 = pixels.offset + y * 2 * stride;
			var row1 = row0 + stride;
			for (x in 0...w) {
				var a = row0 + x * 8;
				var b = row1 + x * 8;
				var o = (y * w + x) * 4;
				for (k in 0...3)
					out.set(o + k, (src.get(a + k) + src.get(a + 4 + k) + src.get(b + k) + src.get(b + 4 + k) + 2) >> 2);
				out.set(o + 3, 255);
			}
		}
		return new hxd.Pixels(w, h, out, RGBA);
	}

	/**
		The match screenshot: `board` on the left and `panel` on the right, both RGBA and opaque,
		top-aligned on a `background` (0xRRGGBB) image as tall as the taller of them.
	**/
	public static function sideBySide(board:hxd.Pixels, panel:hxd.Pixels, background:Int):hxd.Pixels {
		board.convert(RGBA);
		panel.convert(RGBA);
		var w = board.width + panel.width;
		var h = board.height > panel.height ? board.height : panel.height;
		var out = haxe.io.Bytes.alloc(w * h * 4);
		for (i in 0...w * h) {
			out.set(i * 4, (background >> 16) & 0xFF);
			out.set(i * 4 + 1, (background >> 8) & 0xFF);
			out.set(i * 4 + 2, background & 0xFF);
			out.set(i * 4 + 3, 255);
		}
		for (row in 0...board.height)
			out.blit(row * w * 4, board.bytes, board.offset + row * board.width * 4, board.width * 4);
		for (row in 0...panel.height)
			out.blit((row * w + board.width) * 4, panel.bytes, panel.offset + row * panel.width * 4, panel.width * 4);
		return new hxd.Pixels(w, h, out, RGBA);
	}

	static inline function clampInt(v:Int, lo:Int, hi:Int):Int {
		return v < lo ? lo : (v > hi ? hi : v);
	}

	/** Longest folder shown in full by `displayPath`; longer ones are cut in the middle. **/
	static inline var DISPLAY_FOLDER_CHARS:Int = 64;

	/**
		`path` for a status line: the folder, a line break and the file name (a path has no
		spaces to wrap at), the folder cut in the middle with "..." when it is long.
	**/
	public static function displayPath(path:String, folderChars:Int = DISPLAY_FOLDER_CHARS):String {
		var cut = Std.int(Math.max(path.lastIndexOf("/"), path.lastIndexOf("\\")));
		if (cut < 0)
			return path;
		var folder = path.substr(0, cut + 1);
		var file = path.substr(cut + 1);
		if (folder.length > folderChars) {
			var head = Std.int(folderChars / 3);
			var tail = folderChars - head - 1;
			folder = folder.substr(0, head) + "..." + folder.substr(folder.length - tail);
		}
		return folder + "\n" + file;
	}

	/** Stores `png` as `name` (see the class doc). **/
	public static function save(png:haxe.io.Bytes, name:String):ScreenshotResult {
		#if js
		try {
			var blob = new js.html.Blob([png.getData()], {type: "image/png"});
			var url = js.html.URL.createObjectURL(blob);
			var a = js.Browser.document.createAnchorElement();
			a.href = url;
			a.download = name;
			js.Browser.document.body.appendChild(a);
			a.click();
			a.remove();
			haxe.Timer.delay(() -> js.html.URL.revokeObjectURL(url), 10000);
			return {ok: true, path: name};
		} catch (e:Dynamic) {
			return {ok: false, path: name, error: Std.string(e)};
		}
		#elseif (hl && !(android || ios))
		var base = qenesis.core.UserDataSaves.directory;
		var dir = haxe.io.Path.join([base != null ? base : Sys.getCwd(), "screenshots"]);
		var path = haxe.io.Path.join([dir, name]);
		try {
			if (!sys.FileSystem.exists(dir))
				sys.FileSystem.createDirectory(dir);
			sys.io.File.saveBytes(path, png);
			return {ok: true, path: sys.FileSystem.fullPath(path)};
		} catch (e:Dynamic) {
			return {ok: false, path: path, error: Std.string(e)};
		}
		#else
		var error = qenesis.core.ShareSheet.share(png, name, "image/png");
		return error == null ? {ok: true, path: name} : {ok: false, path: name, error: error};
		#end
	}
}
