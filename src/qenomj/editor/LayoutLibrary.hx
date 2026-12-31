package qenomj.editor;

import haxe.io.Bytes;
import qenomj.core.LayoutCatalog.CatalogLayout;
import qenomj.core.LayoutCodec;

typedef LayoutLibraryResult = {
	/** Whether the library operation succeeded. */
	var ok:Bool;
	/** Identifier of the affected layout, when available. */
	var id:Null<String>;
	/** Error message returned when the operation fails. */
	var ?error:String;
}

private typedef LibraryEntry = {
	var id:String;
	var sourceId:String;
	var bytes:Bytes;
}

private typedef LibrarySnapshot = {
	var version:Int;
	var revision:Int;
	var entries:Array<LibraryEntry>;
}

/** Device-local QMJL copies, stored through the same `hxd.Save` routing as game settings. */
class LayoutLibrary {
	static inline final SAVE_NAME = "omj-layouts";
	static inline final VERSION = 1;
	static inline final ID_PREFIX = "local:";
	static inline final DEFAULT_SOURCE_ID = "custom_layout";

	/** Whether the identifier belongs to the local layout namespace. */
	public static function isLocalId(id:String):Bool {
		return StringTools.startsWith(id, ID_PREFIX);
	}

	/**
		Android's SDK starts with a system working directory. Install saves into the app's
		private files directory before `UIApp` loads settings. The SDK already puts iOS in
		the app's Documents directory and routes desktop and browser saves.
	**/
	public static function prepareStorage():Null<String> {
		#if (hl && (qenesis_android || qenesis_ios))
		if (qenesis.core.UserDataSaves.directory != null)
			return qenesis.core.UserDataSaves.directory;
		#if qenesis_ios
		// SDL_main enters Documents before Haxe starts. Keep the existing .sav paths
		// and use the SDK's mobile sandbox handling instead of desktop path discovery.
		var directory = Sys.getCwd();
		#if (debug && omjResumeCheck)
		return qenesis.core.UserDataSaves.installSandbox("omj-resume-check", directory, false);
		#end
		#else
		var path = androidFilesPath();
		if (path == null)
			return null;
		var directory = @:privateAccess String.fromUTF8(path);
		#end
		#if debug
		var sandbox = qenesis.core.LaunchArgs.get(qenesis.core.UserDataSaves.SANDBOX_ARGUMENT);
		if (sandbox != null && sandbox != "")
			return qenesis.core.UserDataSaves.installSandbox(sandbox, directory);
		#end
		qenesis.core.UserDataSaves.install(directory);
		return directory;
		#else
		return null;
		#end
	}

	#if (hl && qenesis_android)
	@:hlNative("SDL", "GetAndroidInternalStoragePath")
	static function androidFilesPath():hl.Bytes {
		return null;
	}
	#end

	/** Lists independently decoded layouts in creation order, skipping any damaged entry. */
	public static function readAll():Array<CatalogLayout> {
		var result:Array<CatalogLayout> = [];
		for (entry in latest().entries) {
			var layout = decode(entry);
			if (layout != null)
				result.push(layout);
		}
		return result;
	}

	/** Returns a fresh layout for `id` when its bytes are intact. */
	public static function get(id:String):Null<CatalogLayout> {
		var entries = latest().entries;
		var index = indexOf(entries, id);
		return index < 0 ? null : decode(entries[index]);
	}

	/** Returns an independent copy of the stored QMJL bytes when intact. */
	public static function getBytes(id:String):Null<Bytes> {
		var entries = latest().entries;
		var index = indexOf(entries, id);
		return index < 0 || decode(entries[index]) == null ? null : entries[index].bytes;
	}

	/** Adds a new copy, even for identical bytes. `sourceId` supplies the QMJL fallback name. */
	public static function add(bytes:Bytes, ?sourceId:String):LayoutLibraryResult {
		return update(null, (entries, _) -> {
			var id:String;
			do {
				id = ID_PREFIX + [for (_ in 0...4) StringTools.hex(Std.random(0x40000000), 8)].join("").toLowerCase();
			} while (indexOf(entries, id) >= 0);
			entries.push(makeEntry(id, bytes, sourceId ?? DEFAULT_SOURCE_ID));
			return id;
		});
	}

	/** Replaces a local copy's QMJL, keeping its ID and its fallback name unless supplied. */
	public static function replace(id:String, bytes:Bytes, ?sourceId:String):LayoutLibraryResult {
		return updateExisting(id, (entries, index) -> {
			entries[index] = makeEntry(id, bytes, sourceId ?? entries[index].sourceId);
		});
	}

	/** Writes a new display name while keeping the layout's other metadata and geometry. */
	public static function rename(id:String, name:String):LayoutLibraryResult {
		return updateExisting(id, (entries, index) -> {
			var entry = entries[index];
			var layout = LayoutCodec.decode(entry.sourceId, entry.bytes);
			var trimmed = name != null ? StringTools.trim(name) : "";
			if (trimmed == "")
				throw "Enter a name for the layout.";
			layout.info.name = trimmed;
			entry.bytes = LayoutCodec.encode(layout.info, layout.places);
		});
	}

	/** Deletes only the specified local copy. */
	public static function remove(id:String):LayoutLibraryResult {
		return updateExisting(id, (entries, index) -> {
			entries.splice(index, 1);
		});
	}

	static function makeEntry(id:String, bytes:Bytes, sourceId:String):LibraryEntry {
		if (bytes == null)
			throw "The layout has no QMJL data.";
		var fallback = StringTools.trim(sourceId);
		if (fallback == "")
			fallback = DEFAULT_SOURCE_ID;
		LayoutCodec.decode(fallback, bytes);
		return {id: id, sourceId: fallback, bytes: bytes};
	}

	static function decode(entry:LibraryEntry):Null<CatalogLayout> {
		try {
			var layout = LayoutCodec.decode(entry.sourceId, entry.bytes);
			layout.info.id = entry.id;
			return layout;
		} catch (e:haxe.Exception) {
			return null;
		}
	}

	static function updateExisting(id:String, edit:(Array<LibraryEntry>, Int)->Void):LayoutLibraryResult {
		if (id == null)
			return {ok: false, id: null, error: "The local layout could not be found."};
		return update(id, (entries, index) -> {
			edit(entries, index);
			return id;
		});
	}

	static function update(id:Null<String>, edit:(Array<LibraryEntry>, Int)->String):LayoutLibraryResult {
		try {
			var current = latest(true);
			var index = indexOf(current.entries, id);
			if (id != null && index < 0)
				throw "The local layout could not be found.";
			if (current.revision == 0x7fffffff)
				throw "The local layout library has reached its revision limit.";
			var revision = current.revision + 1;
			var savedId = edit(current.entries, index);
			commit({version: VERSION, revision: revision, entries: current.entries});
			return {ok: true, id: savedId};
		} catch (e:haxe.Exception) {
			return {ok: false, id: id, error: e.message};
		}
	}

	static function indexOf(entries:Array<LibraryEntry>, id:Null<String>):Int {
		for (index in 0...entries.length)
			if (entries[index].id == id)
				return index;
		return -1;
	}

	static function slotName(slot:Int):String {
		return '$SAVE_NAME-$slot';
	}

	/** Alternate slots so a truncated native write leaves the last complete snapshot readable. */
	static function commit(snapshot:LibrarySnapshot):Void {
		var slot = snapshot.revision & 1;
		var writeError:Null<haxe.Exception> = null;
		try hxd.Save.save(snapshot, slotName(slot), true) catch (e:haxe.Exception) writeError = e;
		var saved = readSlot(slot, false).snapshot;
		if (saved != null && matches(snapshot, saved))
			return;
		throw writeError ?? new haxe.Exception("The local layout library could not be written.");
	}

	static function matches(expected:LibrarySnapshot, saved:LibrarySnapshot):Bool {
		if (saved.revision != expected.revision || saved.entries.length != expected.entries.length)
			return false;
		for (index in 0...expected.entries.length) {
			var a = expected.entries[index];
			var b = saved.entries[index];
			if (a.id != b.id || a.sourceId != b.sourceId || a.bytes.compare(b.bytes) != 0)
				return false;
		}
		return true;
	}

	static function latest(writing = false):LibrarySnapshot {
		var evenSlot = readSlot(0, writing);
		var oddSlot = readSlot(1, writing);
		var even = evenSlot.snapshot;
		var odd = oddSlot.snapshot;
		if (even != null && odd != null)
			return even.revision > odd.revision ? even : odd;
		if (even != null || odd != null)
			return even ?? odd;
		if (writing && (evenSlot.occupied || oddSlot.occupied))
			throw "The local layout library could not be read.";
		return {version: VERSION, revision: 0, entries: []};
	}

	static function readSlot(slot:Int, writing:Bool):{snapshot:Null<LibrarySnapshot>, occupied:Bool} {
		var name = slotName(slot);
		var raw:Null<String>;
		try {
			raw = hxd.Save.readSaveData(name);
		} catch (e:haxe.Exception) {
			#if sys
			if (!sys.FileSystem.exists(qenesis.core.UserDataSaves.savePath(name)))
				return {snapshot: null, occupied: false};
			#end
			if (writing)
				throw e;
			return {snapshot: null, occupied: true};
		}
		if (raw == null)
			return {snapshot: null, occupied: false};

		var data:Dynamic = try @:privateAccess hxd.Save.loadData(raw, true, null) catch (e:haxe.Exception) null;
		if (writing && Type.typeof(data) == TObject && Reflect.field(data, "version") != VERSION)
			throw "The local layout library uses an unsupported version.";
		return {snapshot: parseSnapshot(slot, data), occupied: true};
	}

	static function parseSnapshot(slot:Int, data:Dynamic):Null<LibrarySnapshot> {
		if (Type.typeof(data) != TObject || Reflect.field(data, "version") != VERSION)
			return null;
		var revision:Dynamic = Reflect.field(data, "revision");
		var records:Dynamic = Reflect.field(data, "entries");
		if (!Std.isOfType(revision, Int) || revision <= 0 || (revision & 1) != slot || !Std.isOfType(records, Array))
			return null;

		var entries:Array<LibraryEntry> = [];
		var seen = new Map<String, Bool>();
		for (record in (records : Array<Dynamic>)) {
			if (Type.typeof(record) != TObject)
				continue;
			var id:Dynamic = Reflect.field(record, "id");
			var sourceId:Dynamic = Reflect.field(record, "sourceId");
			var bytes:Dynamic = Reflect.field(record, "bytes");
			if (!Std.isOfType(id, String) || !ID_PATTERN.match(id) || seen.exists(id) || !Std.isOfType(sourceId, String) || sourceId == ""
				|| !Std.isOfType(bytes, Bytes))
				continue;
			seen.set(id, true);
			entries.push({id: id, sourceId: sourceId, bytes: bytes});
		}
		return {version: VERSION, revision: revision, entries: entries};
	}

	static final ID_PATTERN = ~/^local:[0-9a-f]{32}$/;
}
