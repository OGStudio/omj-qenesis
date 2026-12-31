package qenomj;

/**
	The app's private files folder on Android. The engine knows no user data directory there
	(`qenesis.core.UserDataDir`), and the working directory is "/", which an app cannot write,
	so the game gives its saves this folder itself (`App.loadAssets`).
**/
class AndroidFiles {
	/** User ids of one Android user (profile, Samsung Secure Folder) span this many uids. **/
	static inline var UIDS_PER_USER:Int = 100000;

	/**
		The folder for a process, without a slash at the end, or null when the texts do not name one.
		@param cmdline `/proc/self/cmdline`: the package name, then zero bytes.
		@param status `/proc/self/status`: its "Uid:" line tells the Android user.
	**/
	public static function pathFor(cmdline:String, status:String):Null<String> {
		var name = cmdline.split(String.fromCharCode(0))[0].split(":")[0];
		if (!~/^[A-Za-z0-9_]+(\.[A-Za-z0-9_]+)+$/.match(name))
			return null;
		var uid = ~/(^|\n)Uid:\s*([0-9]+)/;
		if (!uid.match(status))
			return null;
		var user = Std.int(Std.parseInt(uid.matched(2)) / UIDS_PER_USER);
		return '/data/user/$user/$name/files';
	}

	#if android
	/** The folder of the running app, or null when it cannot be found. **/
	public static function directory():Null<String> {
		try {
			var files = pathFor(read("/proc/self/cmdline"), read("/proc/self/status"));
			if (files == null)
				trace("Cannot find the files folder: the process does not tell its package and user");
			return files;
		} catch (e:haxe.Exception) {
			trace('Cannot find the files folder: ${e.message}');
			return null;
		}
	}

	/** Reads to the end: files of `/proc` give no real size, which `File.getContent` relies on. **/
	static function read(path:String):String {
		var input = sys.io.File.read(path);
		var text = input.readAll().toString();
		input.close();
		return text;
	}
	#end
}
