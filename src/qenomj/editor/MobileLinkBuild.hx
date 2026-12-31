package qenomj.editor;

import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

/** Uses one site URL for native link registration and the static association files. */
class MobileLinkBuild {
	static function site(value:String):{host:String, path:String} {
		var label = '[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?';
		var pattern = new EReg('^https://($label(?:\\.$label)+)(/[a-zA-Z0-9._~/-]*)?$$', '');
		if (value.length > 2048 || !pattern.match(value) || pattern.matched(0) != value)
			throw "layoutShareUrl must be an HTTPS URL with a lowercase DNS host and a plain path, without a port, query or fragment";
		var host = pattern.matched(1);
		var path = pattern.matched(2);
		if (host.length > 253 || ~/^[0-9.]+$/.match(host))
			throw "layoutShareUrl must name a DNS host";
		if (path == null)
			path = "/";
		if (path.indexOf("//") != -1 || path.split("/").contains(".") || path.split("/").contains(".."))
			throw "layoutShareUrl must use a canonical path";
		return {host: host, path: path};
	}

	#if macro
	/** qbt runs the compiler before either native packager reads its project template. */
	public static function configure():Void {
		var value = haxe.macro.Context.definedValue("layoutShareUrl");
		var endpoint = value == null ? null : site(value);
		if (haxe.macro.Context.defined("qenesis_android")) {
			var directory = "templates/android/";
			var source = File.getContent(directory + "AndroidManifest.xml.in.template");
			var links = endpoint == null ? "" : androidFilter(endpoint.host, endpoint.path);
			write(directory + "AndroidManifest.xml.in", StringTools.replace(source, "@QENOMJ_LAYOUT_LINKS@", links));
		}
		if (haxe.macro.Context.defined("qenesis_ios")) {
			var output = haxe.macro.Compiler.getOutput();
			var content = endpoint == null ? "" : '${endpoint.host}\n${endpoint.path}\n';
			write(Path.join([Path.directory(output), "layout-share-site.txt"]), content);
		}
	}

	static function androidFilter(host:String, path:String):String {
		var root = path == "/" ? '\n\t\t\t\t<data android:path="" />' : "";
		return '<meta-data android:name="org.qenomj.layoutShareHost" android:value="$host" />
			<meta-data android:name="org.qenomj.layoutSharePath" android:value="$path" />
			<intent-filter android:autoVerify="true">
				<action android:name="android.intent.action.VIEW" />
				<category android:name="android.intent.category.DEFAULT" />
				<category android:name="android.intent.category.BROWSABLE" />
				<data android:scheme="http" />
				<data android:scheme="https" android:host="$host" android:path="$path" />$root
			</intent-filter>';
	}
	#else
	static function main():Void {
		var args = Sys.args();
		if (args.length != 5) {
			Sys.stderr().writeString("Usage: haxe -cp src --run qenomj.editor.MobileLinkBuild <layoutShareUrl> <site-root> <android-package> <sha256-fingerprints> <apple-app-id>\n");
			Sys.exit(1);
		}
		try {
			var endpoint = site(args[0]);
			var packageName = args[2];
			var fingerprints = args[3].toUpperCase().split(",");
			var appId = args[4];
			var packagePattern = ~/^[a-zA-Z][a-zA-Z0-9_]*(\.[a-zA-Z][a-zA-Z0-9_]*)+$/;
			if (!packagePattern.match(packageName) || packagePattern.matched(0) != packageName)
				throw "Expected the Android application ID";
			for (fingerprint in fingerprints)
				if (fingerprint.length != 95 || !~/^[0-9A-F]{2}(:[0-9A-F]{2}){31}$/.match(fingerprint))
					throw "Expected colon-separated SHA-256 signing certificate fingerprints, separated by commas";
			var appIdPattern = ~/^[A-Z0-9]{10}(\.[a-zA-Z0-9-]+){2,}$/;
			if (!appIdPattern.match(appId) || appIdPattern.matched(0) != appId)
				throw "Expected the Apple application identifier, consisting of the app ID prefix and bundle ID";

			var directory = Path.join([args[1], ".well-known"]);
			var android = [{
				relation: ["delegate_permission/common.handle_all_urls"],
				target: {namespace: "android_app", package_name: packageName, sha256_cert_fingerprints: fingerprints}
			}];
			var components = [for (prefix in ["l=*", "c=*"]) {"/": endpoint.path, "#": prefix}];
			var ios = {applinks: {details: [{appIDs: [appId], components: components}]}};
			write(Path.join([directory, "assetlinks.json"]), haxe.Json.stringify(android, null, "  ") + "\n");
			write(Path.join([directory, "apple-app-site-association"]), haxe.Json.stringify(ios, null, "  ") + "\n");
			Sys.println('Publish $directory at https://${endpoint.host}/.well-known/.');
		} catch (error:Dynamic) {
			Sys.stderr().writeString(Std.string(error) + "\n");
			Sys.exit(1);
		}
	}
	#end

	static function write(file:String, content:String):Void {
		if (FileSystem.exists(file) && File.getContent(file) == content)
			return;
		var directory = Path.directory(file);
		if (directory != "")
			FileSystem.createDirectory(directory);
		File.saveContent(file, content);
	}
}
