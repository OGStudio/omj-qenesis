package qenomj.render;

#if js
/** Reuse a stationary 3D frame on software WebGL. The HUD still renders every frame. */
class SoftwareSceneCache {
	var color:h3d.mat.Texture;
	var moving:h3d.mat.Texture;
	// Keep the last full-detail frame through camera-only gestures. Resetting zoom
	// can then reuse it immediately, without another multisampled render.
	var cachedView = new h3d.Matrix();
	var lastView = new h3d.Matrix();
	var valid = false;
	var settleAt = 0.;
	var width = 0;
	var height = 0;

	static inline var MOTION_EDGE = 512;
	static inline var SETTLE_SECONDS = 0.065;

	// The renderer owns and disposes its shadow pass. The two frame targets
	// are independent of it and can be discarded on resize or scene changes.
	final shadow:SoftwareShadowMap;

	public function new(renderer:h3d.scene.fwd.Renderer) {
		shadow = new SoftwareShadowMap(renderer.shadow.size);
		renderer.shadow = shadow;
	}

	/** Keep the HUD and picking at the window scale. Only the moving 3D scene uses this target. */
	function drawMoving(engine:h3d.Engine, scene:h3d.scene.Scene, stationary:Bool):Void {
		if (moving == null) {
			var scale = Math.min(1., MOTION_EDGE / Math.max(engine.width, engine.height));
			moving = target(Math.round(Math.max(1, engine.width * scale)), Math.round(Math.max(1, engine.height * scale)), 0);
		}
		shadow.cameraOnly = stationary;
		try {
			draw(engine, scene, moving);
		} catch (error:Dynamic) {
			shadow.cameraOnly = false;
			updateProjection(engine, scene);
			throw error;
		}
		shadow.cameraOnly = false;
		updateProjection(engine, scene);
		h3d.pass.Copy.run(moving, null);
	}

	static function target(w:Int, h:Int, samples:Int):h3d.mat.Texture {
		var tex = new h3d.mat.Texture(w, h, [Target]);
		tex.depthBuffer = new h3d.mat.Texture(w, h, [Target], Depth24Stencil8);
		tex.samples = samples;
		return tex;
	}

	static function draw(engine:h3d.Engine, scene:h3d.scene.Scene, texture:h3d.mat.Texture):Void {
		engine.pushTarget(texture);
		try {
			engine.clear(engine.backgroundColor, 1, 0);
			scene.render(engine);
		} catch (error:Dynamic) {
			engine.popTarget();
			throw error;
		}
		engine.popTarget();
	}

	// Scene.render updates the camera from the current target. Rounding its size
	// can change the aspect ratio, so restore the window projection before input.
	static function updateProjection(engine:h3d.Engine, scene:h3d.scene.Scene):Void {
		scene.camera.screenRatio = engine.width / engine.height;
		scene.camera.update();
	}

	public function render(engine:h3d.Engine, scene:h3d.scene.Scene, stationary:Bool):Void {
		if (width != engine.width || height != engine.height || lost(color) || lost(moving)) {
			dispose();
			width = engine.width;
			height = engine.height;
		}

		updateProjection(engine, scene);
		var view = scene.camera.m;
		var changed = !lastView.equal(view);
		if (changed)
			lastView.load(view);
		if (!stationary)
			valid = false;
		if (valid && cachedView.equal(view)) {
			settleAt = 0.;
			h3d.pass.Copy.run(color, null);
			return;
		}
		// On a fresh surface use the first board frame to initialize the full-detail
		// pipeline. Otherwise its first use stalls just as the intro finishes.
		if (changed && color != null) {
			drawMoving(engine, scene, stationary);
			// Pointer events can arrive less often than updates. Avoid repeatedly
			// switching quality between two events in the same gesture.
			settleAt = stationary ? haxe.Timer.stamp() + SETTLE_SECONDS : 0.;
			return;
		}
		if (!stationary && color != null) {
			settleAt = 0.;
			scene.render(engine);
			return;
		}
		if (moving != null && haxe.Timer.stamp() < settleAt) {
			h3d.pass.Copy.run(moving, null);
			return;
		}
		if (color == null)
			color = target(width, height, engine.sampleCount);
		valid = false;
		draw(engine, scene, color);
		cachedView.load(view);
		valid = stationary;
		h3d.pass.Copy.run(color, null);
	}

	static inline function lost(t:h3d.mat.Texture):Bool
		return t != null && (t.isDisposed() || t.depthBuffer.isDisposed());

	public function dispose():Void {
		shadow.mode = Dynamic;
		valid = false;
		settleAt = 0.;
		for (t in [color, moving])
			if (t != null) {
				t.depthBuffer.dispose();
				t.dispose();
			}
		color = moving = null;
	}
}

/** Cache the directional shadow during camera-only motion. The light and casters stay put. */
private class SoftwareShadowMap extends h3d.pass.DefaultShadowMap {
	public var cameraOnly = false;
	var refresh = false;

	override function draw(passes, ?sort) {
		// Static bounds cover all casters, including tiles outside the current camera.
		refresh = cameraOnly && (mode != Static || staticTexture == null || staticTexture.isDisposed());
		mode = cameraOnly ? Static : Dynamic;
		super.draw(passes, sort);
		if (refresh) {
			if (staticTexture == null || staticTexture.isDisposed())
				staticTexture = new h3d.mat.Texture(size, size, [Target], format);
			h3d.pass.Copy.run(getShadowTex(), staticTexture);
		}
	}

	override function filterPasses(passes:h3d.pass.PassList):Bool {
		// All casters are fixed for this gesture, even though tiles can move between gestures.
		return refresh || super.filterPasses(passes);
	}
}
#end
