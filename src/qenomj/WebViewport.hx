package qenomj;

/**
	Portrait-to-landscape -90° auto-rotation for web builds (`#if js`).

	When the browser viewport is portrait (`innerWidth < innerHeight`), `#webgl` is sized to
	`(vh, vw)` and CSS-rotated by `-90deg` around its top-left corner after `translateY(vh)`,
	while `hxd.Window.prototype` is patched before `new App()` so Heaps sees the unrotated
	landscape dimensions and inverse-rotated (`+90°`) mouse and touch coordinates.
**/
class WebViewport {
	/** Whether the web canvas is currently rotated -90° from portrait to landscape. **/
	public static var rotated(default, null):Bool = false;

	#if js
	/** Query the actual game context. Browser privacy settings may hide the adapter. **/
	public static function renderer():String {
		var canvas:js.html.CanvasElement = cast js.Browser.document.getElementById("webgl");
		var gl:Dynamic = canvas.getContext("webgl2") ?? canvas.getContext("webgl");
		if (gl == null)
			return "unknown";
		var info:Dynamic = gl.getExtension("WEBGL_debug_renderer_info");
		return gl.getParameter(info != null ? info.UNMASKED_RENDERER_WEBGL : gl.RENDERER);
	}

	public static var software(default, null) = false;

	/** Only scale software WebGL. Heaps uses this same ratio for input and the backing store. **/
	public static function configureRendering():Void {
		software = ~/swiftshader|llvmpipe|software rasterizer/i.match(renderer());
		if (software) {
			var window = hxd.Window.getInstance();
			@:privateAccess window.checkResize();
		}
	}

	static var installed:Bool = false;
	static var lastViewportW:Float = -1;
	static var lastViewportH:Float = -1;

	/**
		Applies initial CSS layout and installs the `hxd.Window.prototype` hooks before
		`hxd.Window.getInstance()` is created. Safe to call multiple times.
	**/
	public static function install():Void {
		if (installed || !js.Browser.supported)
			return;
		var canvas:Null<js.html.CanvasElement> = cast js.Browser.document.getElementById("webgl");
		if (canvas == null)
			return;
		installed = true;

		updateLayout(canvas);
		patchWindowPrototype();

		var refresh = function():Void {
			updateLayout(canvas);
			@:privateAccess hxd.Window.getInstance().checkResize();
		};
		js.Browser.window.addEventListener("orientationchange", function(_:Dynamic):Void {
			refresh();
			js.Browser.window.setTimeout(refresh, 50);
		});
		var visualViewport:Dynamic = (js.Browser.window : Dynamic).visualViewport;
		if (visualViewport != null && visualViewport.addEventListener != null)
			visualViewport.addEventListener("resize", function(_:Dynamic):Void refresh());
	}

	static function updateLayout(canvas:Null<js.html.CanvasElement>):Void {
		if (canvas == null)
			return;
		var vw:Float = js.Browser.window.innerWidth;
		var vh:Float = js.Browser.window.innerHeight;
		if (vw <= 0 || vh <= 0)
			return;
		if (vw == lastViewportW && vh == lastViewportH)
			return;
		lastViewportW = vw;
		lastViewportH = vh;

		var style = canvas.style;
		style.position = "fixed";
		style.left = "0px";
		style.top = "0px";
		style.transformOrigin = "0 0";

		if (vw < vh) {
			rotated = true;
			style.width = vh + "px";
			style.height = vw + "px";
			style.transform = "translateY(" + vh + "px) rotate(-90deg)";
		} else {
			rotated = false;
			style.width = vw + "px";
			style.height = vh + "px";
			style.transform = "";
		}
	}

	static function patchWindowPrototype():Void {
		var proto:Dynamic = untyped hxd.Window.prototype;
		var origCheckResize:Dynamic = proto.checkResize;
		var origGetWidth:Dynamic = proto.get_width;
		var origGetHeight:Dynamic = proto.get_height;
		var origGetMouseX:Dynamic = proto.get_mouseX;
		var origGetMouseY:Dynamic = proto.get_mouseY;
		var origTouchStart:Dynamic = proto.onTouchStart;
		var origTouchMove:Dynamic = proto.onTouchMove;
		var origTouchEnd:Dynamic = proto.onTouchEnd;

		proto.checkResize = function():Dynamic {
			var self:Dynamic = js.Lib.nativeThis;
			updateLayout(self.canvas);
			if (software) {
				var edge = Math.max(lastViewportW, lastViewportH);
				self.maxPixelRatio = Math.max(0.5, 896 / Math.max(1, edge));
			}
			return origCheckResize.call(self);
		};

		proto.get_width = function():Int {
			var self:Dynamic = js.Lib.nativeThis;
			if (!rotated)
				return origGetWidth.call(self);
			return Math.round(self.canvasPos.height * self.getPixelRatio());
		};

		proto.get_height = function():Int {
			var self:Dynamic = js.Lib.nativeThis;
			if (!rotated)
				return origGetHeight.call(self);
			return Math.round(self.canvasPos.width * self.getPixelRatio());
		};

		proto.get_mouseX = function():Int {
			var self:Dynamic = js.Lib.nativeThis;
			if (!rotated)
				return origGetMouseX.call(self);
			return Math.round((self.canvasPos.top + self.canvasPos.height - self.curMouseY) * self.getPixelRatio());
		};

		proto.get_mouseY = function():Int {
			var self:Dynamic = js.Lib.nativeThis;
			if (!rotated)
				return origGetMouseY.call(self);
			return Math.round((self.curMouseX - self.canvasPos.left) * self.getPixelRatio());
		};

		proto.onTouchStart = function(e:js.html.TouchEvent):Void {
			var self:Dynamic = js.Lib.nativeThis;
			if (!rotated) {
				origTouchStart.call(self, e);
				return;
			}
			dispatchRotatedTouch(self, e, hxd.Event.EventKind.EPush);
		};

		proto.onTouchMove = function(e:js.html.TouchEvent):Void {
			var self:Dynamic = js.Lib.nativeThis;
			if (!rotated) {
				origTouchMove.call(self, e);
				return;
			}
			dispatchRotatedTouch(self, e, hxd.Event.EventKind.EMove);
		};

		proto.onTouchEnd = function(e:js.html.TouchEvent):Void {
			var self:Dynamic = js.Lib.nativeThis;
			if (!rotated) {
				origTouchEnd.call(self, e);
				return;
			}
			dispatchRotatedTouch(self, e, hxd.Event.EventKind.ERelease);
		};
	}

	static function dispatchRotatedTouch(win:Dynamic, e:js.html.TouchEvent, kind:hxd.Event.EventKind):Void {
		e.preventDefault();
		var dpr:Float = win.getPixelRatio();
		var pos:Dynamic = win.canvasPos;
		var touches:js.html.TouchList = e.changedTouches;
		for (i in 0...touches.length) {
			var touch = touches.item(i);
			if (touch == null)
				continue;
			var x = Math.round((pos.top + pos.height - touch.clientY) * dpr);
			var y = Math.round((touch.clientX - pos.left) * dpr);
			var ev = new hxd.Event(kind, x, y);
			ev.touchId = touch.identifier;
			win.event(ev);
		}
	}
	#else
	/** No-op on non-JS targets. **/
	public static function install():Void {}
	#end
}
