package qenomj.playtest;

#if macro
import haxe.macro.Context;
import haxe.macro.Expr;
#end

/**
	The project's playtest scripts (`playtests/*.hscript`), compiled into debug builds so that a
	phone or tablet, which has no project folder, can run them from the debug panel.
**/
class PlaytestCatalog {
	/** The file put in front of every script: shared helper functions. **/
	public static inline var PRELUDE_ID = "_common";

	/** Every embedded file, sorted by name, the prelude included. **/
	public static macro function embedded():Expr {
		var dir = "playtests";
		var items:Array<Expr> = [];
		if (sys.FileSystem.exists(dir)) {
			var names = sys.FileSystem.readDirectory(dir).filter(n -> StringTools.endsWith(n, ".hscript"));
			names.sort(Reflect.compare);
			for (name in names) {
				var path = '$dir/$name';
				Context.registerModuleDependency(Context.getLocalModule(), path);
				var id = name.substr(0, name.length - ".hscript".length);
				var source = StringTools.replace(sys.io.File.getContent(path), "\r", "");
				items.push(macro {id: $v{id}, source: $v{source}});
			}
		}
		return macro($a{items} : Array<{id:String, source:String}>);
	}
}
