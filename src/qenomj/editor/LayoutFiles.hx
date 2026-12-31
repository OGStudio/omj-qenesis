package qenomj.editor;

import haxe.io.Bytes;
import haxe.io.Path;
import qenomj.core.LayoutCatalog;
import qenomj.core.LayoutCatalog.CatalogLayout;
import qenomj.core.LayoutCodec;

typedef SelectedLayoutFile = {
	/** Name of the selected file. */
	var name:String;
	/** Contents of the selected file. */
	var bytes:Bytes;
}

/** Platform controls for receiving files and exporting portable QMJL copies. */
class LayoutFiles {
	#if js
	static var webInput:Null<js.html.InputElement>;
	#end

	/** Reports a file, cancellation (null), or an I/O failure. */
	public static function requestOpen(done:Null<SelectedLayoutFile>->Void, failed:String->Void):Void {
		#if js
		if (webInput != null)
			webInput.remove();
		var input = js.Browser.document.createInputElement();
		webInput = input;
		input.type = "file";
		input.accept = ".qmjl,.txt,.layout";
		input.style.display = "none";
		function detach() {
			input.remove();
			if (webInput == input)
				webInput = null;
		}
		input.addEventListener("cancel", _ -> {
			detach();
			done(null);
		});
		input.onchange = _ -> {
			var file = input.files.item(0);
			detach();
			if (file == null) {
				done(null);
				return;
			}
			if (file.size > LayoutCodec.MAX_BYTES) {
				failed("Layout file is too large");
				return;
			}
			var reader = new js.html.FileReader();
			reader.onload = _ -> done({name: file.name, bytes: Bytes.ofData(cast reader.result)});
			reader.onerror = _ -> failed("The layout file could not be read");
			reader.onabort = _ -> done(null);
			reader.readAsArrayBuffer(file);
		};
		js.Browser.document.body.appendChild(input);
		try input.click() catch (error:haxe.Exception) {
			detach();
			failed(error.message);
		}
		#elseif (hl && qenesis_android)
		requestAndroidPath(null, uri -> {
			if (uri == null) {
				done(null);
				return;
			}
			var file:SelectedLayoutFile;
			try file = readAndroid(uri) catch (error:haxe.Exception) {
				failed(error.message);
				return;
			}
			done(file);
		}, failed);
		#elseif hl
		var filters = #if qenesis_ios [] #else [{name: "Mahjong layouts", exts: ["qmjl", "txt", "layout"]}] #end;
		qenesis.tools.editor.NativeFileDialogs.requestOpenPath("Import Layout", filters, path -> {
			if (path == null) {
				done(null);
				return;
			}
			var bytes:Bytes;
			try bytes = readLocal(path) catch (error:haxe.Exception) {
				failed(error.message);
				return;
			}
			done({name: Path.withoutDirectory(path), bytes: bytes});
		}, failed);
		#else
		failed("File import is unavailable on this platform");
		#end
	}

	/** Writes a standalone copy with an explicit name, even if the file gets renamed later. */
	public static function requestExport(layout:CatalogLayout, done:Bool->Void, failed:String->Void):Void {
		var file = LayoutFormat.idFor(layout.info.name).substr(0, 64) + ".qmjl";
		var info = layout.info.clone();
		info.id = "";
		var bytes:Bytes;
		try bytes = LayoutCodec.encode(info, layout.places) catch (error:haxe.Exception) {
			failed(error.message);
			return;
		}
		#if js
		try {
			var blob = new js.html.Blob([bytes.getData()], {type: "application/octet-stream"});
			var url = js.html.URL.createObjectURL(blob);
			var link = js.Browser.document.createAnchorElement();
			link.href = url;
			link.download = file;
			js.Browser.document.body.appendChild(link);
			link.click();
			link.remove();
			haxe.Timer.delay(() -> js.html.URL.revokeObjectURL(url), 10000);
		} catch (error:haxe.Exception) {
			failed(error.message);
			return;
		}
		done(true);
		#elseif (hl && qenesis_android)
		requestAndroidPath(file, uri -> {
			if (uri == null) {
				done(false);
				return;
			}
			try writeAndroid(uri, bytes) catch (error:haxe.Exception) {
				failed(error.message);
				return;
			}
			done(true);
		}, failed);
		#elseif (hl && qenesis_ios)
		var error = qenesis.core.ShareSheet.share(bytes, file, "application/octet-stream");
		if (error != null)
			failed(error);
		else
			done(true);
		#elseif hl
		qenesis.tools.editor.NativeFileDialogs.requestSavePath(file, "Export Layout", "QMJL layout", ["qmjl"], "qmjl", path -> {
			if (path == null) {
				done(false);
				return;
			}
			try {
				if (sys.FileSystem.exists(path))
					throw "A file with that name already exists";
				sys.io.File.saveBytes(path, bytes);
			} catch (error:haxe.Exception) {
				failed(error.message);
				return;
			}
			done(true);
		}, failed);
		#else
		failed("File export is unavailable on this platform");
		#end
	}

	#if (hl && !qenesis_android)
	static function readLocal(path:String):Bytes {
		var input = sys.io.File.read(path);
		var buffer = Bytes.alloc(LayoutCodec.MAX_BYTES + 1);
		var size = 0;
		try {
			while (size < buffer.length)
				size += input.readBytes(buffer, size, buffer.length - size);
		} catch (_:haxe.io.Eof) {
		} catch (error:haxe.Exception) {
			input.close();
			throw error;
		}
		input.close();
		if (size > LayoutCodec.MAX_BYTES)
			throw "Layout file is too large";
		return buffer.sub(0, size);
	}
	#end

	#if (hl && qenesis_android)
	static var androidPickerOpen = false;
	static inline final SDL_IO_STATUS_EOF = 2;

	static function requestAndroidPath(file:Null<String>, done:Null<String>->Void, failed:String->Void):Void {
		if (androidPickerOpen) {
			failed("A layout file picker is already open");
			return;
		}
		var results = new sys.thread.Deque<{uri:Null<String>, ok:Bool}>();
		androidPickerOpen = true;
		var onResult = (files:hl.NativeArray<hl.Bytes>) -> {
			var uri = files == null || files.length == 0 ? null : @:privateAccess String.fromUTF8(files[0]);
			results.add({uri: uri, ok: files != null});
		};
		@:privateAccess {
			if (file == null)
				sdl.Sdl._showOpenFileDialog(onResult, null, null, null, false);
			else
				sdl.Sdl._showSaveFileDialog(onResult, null, null, file);
		}
		var event:haxe.MainLoop.MainEvent = null;
		event = haxe.MainLoop.add(() -> {
			var result = results.pop(false);
			if (result == null)
				return;
			event.stop();
			androidPickerOpen = false;
			if (result.ok)
				done(result.uri);
			else
				failed("The layout file picker could not be opened");
		});
		event.isBlocking = false;
	}

	static function readAndroid(uri:String):SelectedLayoutFile {
		var stream = @:privateAccess openStream(uri.toUtf8(), "rb".toUtf8());
		if (stream == null)
			throw "The layout file could not be opened";
		var buffer = Bytes.alloc(LayoutCodec.MAX_BYTES + 1);
		var data:hl.Bytes = buffer.getData();
		var size = 0;
		while (size < buffer.length && readByte(stream, data.offset(size)))
			size++;
		var atEnd = streamStatus(stream) == SDL_IO_STATUS_EOF;
		closeStream(stream);
		if (size > LayoutCodec.MAX_BYTES)
			throw "Layout file is too large";
		if (!atEnd)
			throw "The layout file could not be read";
		var name = Path.withoutDirectory(StringTools.urlDecode(uri.split("?")[0]));
		if (!LayoutCatalog.accepts(name))
			name = "Imported layout";
		return {name: name, bytes: buffer.sub(0, size)};
	}

	static function writeAndroid(uri:String, bytes:Bytes):Void {
		var stream = @:privateAccess openStream(uri.toUtf8(), "wb".toUtf8());
		if (stream == null)
			throw "The layout file could not be opened";
		var written = 0;
		while (written < bytes.length && writeByte(stream, bytes.get(written)))
			written++;
		if (!closeStream(stream) || written != bytes.length)
			throw "The layout file could not be written";
	}

	@:hlNative("SDL", "IOFromFile") static function openStream(path:hl.Bytes, mode:hl.Bytes):hl.Abstract<"sdl_iostream"> {
		return null;
	}

	@:hlNative("SDL", "ReadU8") static function readByte(stream:hl.Abstract<"sdl_iostream">, byte:hl.Bytes):Bool {
		return false;
	}

	@:hlNative("SDL", "WriteU8") static function writeByte(stream:hl.Abstract<"sdl_iostream">, byte:hl.UI8):Bool {
		return false;
	}

	@:hlNative("SDL", "GetIOStatus") static function streamStatus(stream:hl.Abstract<"sdl_iostream">):Int {
		return 0;
	}

	@:hlNative("SDL", "CloseIO") static function closeStream(stream:hl.Abstract<"sdl_iostream">):Bool {
		return false;
	}
	#end
}
