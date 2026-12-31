package qenomj;

/** Text of the statistics values: playing time, dates, tile counts. Pure, for tests. **/
class StatsFormat {
	/** "m:ss" below an hour, "h:mm:ss" from one hour; negative or invalid values read 0:00. **/
	public static function time(seconds:Float):String {
		var total = (Math.isNaN(seconds) || !Math.isFinite(seconds) || seconds < 0) ? 0 : Math.floor(seconds);
		var h = Std.int(total / 3600);
		var m = Std.int((total % 3600) / 60);
		var s = Std.int(total % 60);
		return h > 0 ? '$h:${pad(m)}:${pad(s)}' : '$m:${pad(s)}';
	}

	/** "YYYY-MM-DD HH:MM" in local time of a `Date.getTime` value. **/
	public static function date(ms:Float):String {
		var d = Date.fromTime(ms);
		return '${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}';
	}

	/** "YYYYMMDD-HHMMSS" in local time, for file names. **/
	public static function stamp(ms:Float):String {
		var d = Date.fromTime(ms);
		return '${d.getFullYear()}${pad(d.getMonth() + 1)}${pad(d.getDate())}-${pad(d.getHours())}${pad(d.getMinutes())}${pad(d.getSeconds())}';
	}

	/** "removed / total". **/
	public static function tiles(removed:Int, total:Int):String {
		return '$removed / $total';
	}

	static inline function pad(v:Int):String {
		return v < 10 ? '0$v' : Std.string(v);
	}
}
