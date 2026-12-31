package qenomj.audio;

/**
	Music and sound effects of the game.

	Ports the audio side of the Godot prototype:
	- `Manager.music_player` (manager.tscn `AudioStreamPlayer` on the "Music" bus), now a playlist;
	- the `AudioStreamPlayer`s of ui/playscreen.tscn (`start_sound`, `remove_sound`,
	  `victory_sound`, `fail_sound`, `undo_sound`) and the tile's `select_sound`, all on the
	  "Sounds" bus, which audio/audiobuslayout.tres sets to -5 dB (volume 0.56).

	Two `hxd.snd.ChannelGroup`s stand for the Godot buses (gap.md b3, eng-io.md §3.2).
	Sounds are loaded lazily through `hxd.Res` and cached; a missing or undecodable file is
	reported once with `trace` and then ignored, so audio problems never stop the game.
	HashLink needs `-lib hlopenal` and html5 `-lib stb_ogg_sound` (both set in buildingtool.json).
**/
class Audio {
	/**
		Manifest listing all available music tracks (`name`, `file`, `web`).
		Edit `res/qenomj/audio/tracks.json` to reorder tracks or toggle `"web": true/false`.
	**/
	public static inline var TRACKS_MANIFEST = "qenomj/audio/tracks.json";

	/** Fallback playlist when `TRACKS_MANIFEST` is missing or unreadable. **/
	public static var DEFAULT_TRACKS(default, never):Array<{name:String, path:String}> = [
		{name: "Eastern Thought", path: "qenomj/audio/eastern_thought.ogg"},
		{name: "Floating Cities", path: "qenomj/audio/floating_cities.ogg"},
		{name: "Memory Lane", path: "qenomj/audio/memory_lane.ogg"}
	];

	/** Godot "Sounds" bus: -5 dB = 10^(-5/20) ≈ 0.56. **/
	public static inline var SFX_VOLUME = 0.56;

	/** Active playlist in playback order. **/
	public var tracks(default, null):Array<{name:String, path:String}>;

	/** Index of the selected track in `tracks`, including while stopped. **/
	public var currentTrack(default, null):Int;

	var musicEnabled:Bool = true;
	var musicGroup:hxd.snd.ChannelGroup;
	var sfxGroup:hxd.snd.ChannelGroup;
	var music:Null<hxd.snd.Channel> = null;
	var cache:Map<String, hxd.res.Sound> = new Map();
	var failed:Map<String, Bool> = new Map();

	/** Applies separate sound and music volume settings. */
	public function setVolumes(sounds:Int, music:Int):Void {
		sfxGroup.volume = SFX_VOLUME * sounds / 100;
		musicGroup.volume = music / 100;
	}

	/** Creates the two buses ("music" at 0 dB, "sounds" at -5 dB). Plays nothing yet. **/
	public function new(?webOnly:Bool) {
		var isWeb = webOnly != null ? webOnly : #if js true #else false #end;
		tracks = loadTracks(isWeb);
		currentTrack = tracks.length > 0 ? Std.random(tracks.length) : -1;
		musicGroup = new hxd.snd.ChannelGroup("music");
		sfxGroup = new hxd.snd.ChannelGroup("sounds");
		sfxGroup.volume = SFX_VOLUME;
	}

	/** Parses `tracks.json`, returning only `"web": true` entries when `webOnly` is true. **/
	public static function parseTracks(jsonText:String, webOnly:Bool):Array<{name:String, path:String}> {
		var result:Array<{name:String, path:String}> = [];
		try {
			var data:Dynamic = haxe.Json.parse(jsonText);
			var raw:Array<Dynamic> = Reflect.field(data, "tracks");
			if (raw != null) {
				for (item in raw) {
					var name:Null<String> = Reflect.field(item, "name");
					var file:Null<String> = Reflect.field(item, "file");
					if (name == null || file == null || StringTools.trim(file) == "")
						continue;
					var web = Reflect.field(item, "web") == true;
					if (webOnly && !web)
						continue;
					var path = StringTools.startsWith(file, "qenomj/") ? file : 'qenomj/audio/$file';
					result.push({name: name, path: path});
				}
			}
		} catch (e:Dynamic) {
			trace('Audio: cannot parse $TRACKS_MANIFEST: $e');
		}
		return result;
	}

	static function loadTracks(webOnly:Bool):Array<{name:String, path:String}> {
		try {
			var text = hxd.Res.load(TRACKS_MANIFEST).toText();
			var parsed = parseTracks(text, webOnly);
			if (parsed.length > 0)
				return parsed;
		} catch (e:Dynamic) {
			trace('Audio: cannot load $TRACKS_MANIFEST: $e');
		}
		return DEFAULT_TRACKS.copy();
	}

	/** Returns the current track's display name, if available. */
	public function currentTrackName():Null<String> {
		if (currentTrack < 0 || currentTrack >= tracks.length)
			return null;
		return tracks[currentTrack].name;
	}

	#if (debug && sys)
	/** Returns the playback position when music is active. */
	public function musicPosition():Null<Float> {
		return music == null ? null : music.position;
	}
	#end

	/** Whether the current music channel is active. */
	public function isMusicPlaying():Bool {
		return music != null;
	}

	/** Starts the selection when needed, skipping unavailable tracks in playlist order. **/
	public function startMusic(direction:Int = 1):Void {
		if (!musicEnabled || music != null || currentTrack < 0 || tracks.length == 0)
			return;
		for (offset in 0...tracks.length) {
			var index = wrapTrack(currentTrack + offset * direction);
			var path = tracks[index].path;
			var snd = sound(path);
			if (snd == null)
				continue;
			try {
				music = snd.play(false, 1.0, musicGroup);
				currentTrack = index;
				return;
			} catch (e:Dynamic) {
				reportFailure(path, e);
			}
		}
	}

	/** Switches tracks, leaving a stopped player stopped. **/
	public function stepMusic(direction:Int):Void {
		if (currentTrack < 0 || tracks.length == 0)
			return;
		var wasPlaying = isMusicPlaying();
		stopMusic();
		currentTrack = wrapTrack(currentTrack + direction);
		if (wasPlaying)
			startMusic(direction);
	}

	function wrapTrack(index:Int):Int {
		return (index + tracks.length) % tracks.length;
	}

	/** Starts or stops music playback. */
	public function toggleMusic():Void {
		setMusicEnabled(!isMusicPlaying());
	}

	/** Applies the music playback state. */
	public function setMusicEnabled(on:Bool):Void {
		musicEnabled = on;
		if (musicEnabled)
			startMusic();
		else
			stopMusic();
	}

	/** Heaps releases a non-looping channel when it finishes. Advance on the next frame. **/
	public function updateMusic():Bool {
		if (music == null || !music.isReleased())
			return false;
		stepMusic(1);
		return true;
	}

	/** Stops the music (Godot `music_player.stop()` on victory / failure). **/
	public function stopMusic():Void {
		if (music != null) {
			try {
				music.stop();
			} catch (e:Dynamic) {}
			music = null;
		}
	}

	/**
		Plays one sound effect on the "sounds" bus: `select`, `start`, `tiles_removed`, `undo`,
		`you_win`, `you_lose` or `click` (file `qenomj/audio/<name>.ogg`).
	**/
	public function sfx(name:String):Void {
		var path = 'qenomj/audio/$name.ogg';
		var snd = sound(path);
		if (snd == null)
			return;
		try {
			snd.play(false, 1.0, sfxGroup);
		} catch (e:Dynamic) {
			reportFailure(path, e);
		}
	}

	/** Stops everything (used when the application is disposed). **/
	public function dispose():Void {
		stopMusic();
	}

	/** Cached `hxd.res.Sound` for a resource path, or null if it cannot be loaded. **/
	function sound(path:String):Null<hxd.res.Sound> {
		if (failed.exists(path))
			return null;
		var s = cache.get(path);
		if (s != null)
			return s;
		try {
			s = hxd.Res.load(path).toSound();
		} catch (e:Dynamic) {
			reportFailure(path, e);
			return null;
		}
		cache.set(path, s);
		return s;
	}

	function reportFailure(path:String, e:Dynamic):Void {
		if (!failed.exists(path))
			trace('Audio: cannot play $path: $e');
		failed.set(path, true);
	}
}
