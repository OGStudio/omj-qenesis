package qenomj.render;

import qenesis.tweens.Ease;
import qenesis.tweens.Tween;
import qenesis.tweens.TweenCall;
import qenesis.tweens.TweenManager;
import qenesis.tweens.TweenProperty;
import qenesis.tweens.TweenSequence;
import qenomj.core.Place;

/**
	Camera of the game: Godot's "Rotator" node with scripts/camera_rotator.gd and its child
	Camera3D, including the 1 s "Start" intro animation of game.tscn / game_lite.tscn.

	The manual rig keeps the Godot transform and recomputes the Heaps camera from it:

	- Rotator: `rotation_degrees.x` / `.z` (pitch / roll of the table view) and `position.x` /
	  `.z`. Godot's default Euler order YXZ with y = 0 gives basis `Rx * Rz`.
	- Camera3D (child): local position `(0, 40, 28)` (lite `(0, 40, 20)`) and a pitch of -66
	  degrees about X; the intro animates them linearly from `(0, 0, 100)` / 0 degrees.
	- world position = rotatorPos + R * camPos, forward = R * Rx(pitch) * (0, 0, -1),
	  up = R * Rx(pitch) * (0, 1, 0); converted to Heaps Z-up with GodotSpace `(-x, -z, y)`.

	At rest this is exactly pos (0, -28, 40), looking down 66 degrees towards (0, -10.2, 0)
	(gap.md: fovY 70, up (0, 0, 1)). A board that does not fit into the window from there moves
	the camera back, up or sideways, without turning it (`fit`).

	The manual pose is the resting view. Pointer-driven motion adds a smoothed orbit about
	the table center while preserving the framing of that view. The orbit grows in during the
	intro, so the flight ends where the pointer holds the camera.
**/
class CameraRig {
	/** Current pointer-driven camera strength. */
	public var mode:CameraMode = Off;

	/** Tilted orbit limit calibrated to match the former horizontal travel. */
	static final MAX_AUTO_SIDE_ANGLE = 10 * Math.PI / 180;
	static final MAX_AUTO_ELEVATION = 9 * Math.PI / 180;
	static inline var AUTO_RESPONSE_TIME = 0.18;
	static inline var MAX_AUTO_STEP = 0.05;

	/** Godot `rotator_shift` (rotator translation amplitude). */
	public var shiftX:Float;

	/** Vertical translation amplitude of the manual rig. */
	public var shiftY:Float = 15;

	/** Godot `rotator_static` (manual mode rotation limits, degrees). */
	public var staticX:Float = 30;

	/** Manual rotation limit for vertical input, in degrees. */
	public var staticY:Float = 15;

	/** Godot `_rotator_dead_zone` in pixels at 1920x1080 (scaled to the window). */
	public var deadZoneX:Float = 5;

	/** Vertical pointer dead zone in design pixels. */
	public var deadZoneY:Float = 5;

	/** True while the intro animation runs. */
	public var introPlaying(default, null):Bool = false;

	var camera:h3d.Camera;

	var pointerInside:Bool = false;
	var pointerX:Float = 0;
	var pointerY:Float = 0;
	var pointerOriginX:Float = 0;
	var pointerOriginY:Float = 0;
	var autoSideAngle:Float = 0;
	var autoElevation:Float = 0;
	var orbitRotation = new h3d.Matrix();

	var rotX:Float = 0;
	var rotZ:Float = 0;
	var posX:Float = 0;
	var posZ:Float = 0;

	var mx:Float = 0;
	var my:Float = 0;
	var drag:Bool = false;
	var deadzone:Bool = false;

	/** Intro progress 0..1 (1 = Camera3D at its scene transform). */
	var intro:Float = 1;
	var showRoom:Bool = false;

	/** Godot Camera3D final local position y / z (game.tscn: 40 / 28, game_lite.tscn: 40 / 20). */
	static inline var REST_Y = 40.;

	var restZ:Float;

	/** The final local position for the board and window of now: the one above, or moved by `fit`. */
	var camX:Float = 0;

	var camY:Float = REST_Y;
	var camZ:Float;

	/** Intro start: Camera3D local position (0, 0, 100), rotation 0. */
	static inline var INTRO_Z = 100.;

	/** Camera3D pitch at rest (degrees, rotation about Godot X). */
	static inline var PITCH = -66.;

	/** Intro length (s), game.tscn AnimationPlayer "Start". */
	public static inline var INTRO_TIME = 1.0;

	/**
		Takes over `camera` (usually `s3d.camera`): sets fovY 70, near/far planes, the default
		left-handed projection (required by GodotSpace) and the resting pose. `lite` uses
		game_lite.tscn's camera distance and rotator shift.
	**/
	public function new(camera:h3d.Camera, lite:Bool) {
		this.camera = camera;
		camZ = restZ = lite ? 20 : 28;
		shiftX = lite ? 8 : 10;
		camera.fovY = 70;
		camera.zNear = 0.5;
		camera.zFar = 1000;
		camera.up.set(0, 0, 1);
		camera.rightHanded = false;
		apply();
	}

	/**
		game.tscn "Start": over 1 s (linear) the Camera3D goes from (0, 0, 100) with no pitch
		(level, at table height, looking at the table edge) to its resting pose. `onDone` runs
		at the end (Godot `report_startup`).
	**/
	public function playIntro(?onDone:Void->Void, showRoom:Bool = false):Void {
		this.showRoom = showRoom;
		TweenManager.stopProperty(this, "intro");
		intro = 0;
		introPlaying = true;
		apply();
		var seq:Array<Tween> = [
			TweenProperty.get(() -> intro, v -> {
				intro = v;
				apply();
			}, 1., INTRO_TIME, Ease.linear),
			new TweenCall(() -> {
				introPlaying = false;
				if (onDone != null)
					onDone();
			})
		];
		TweenManager.run(this, new TweenSequence(seq), "intro");
	}

	/** Left button pressed at (x, y) (camera_rotator.gd `_input`, button down). */
	public function press(x:Float, y:Float):Void {
		if (!drag) {
			deadzone = true;
			drag = true;
			mx = x;
			my = y;
		}
	}

	/**
		Pointer moved (camera_rotator.gd `_input`, mouse motion). A drag outside
		the dead zone rotates the table view: roll += dx / 10 (clamped to +-staticX), pitch -=
		dy / 10 (clamped to +-staticY), and the rotator shifts with them.
		Returns true once the pointer has left the dead zone (the press became a drag).
	**/
	public function move(x:Float, y:Float, windowW:Float, windowH:Float):Bool {
		var dzX = deadZoneX * windowW / 1920;
		var dzY = deadZoneY * windowH / 1080;
		if (deadzone && (Math.abs(x - mx) > dzX || Math.abs(y - my) > dzY))
			deadzone = false;

		if (!deadzone) {
			if (drag && !(mx == x && my == y)) {
				var dx = clamp(rotZ + (x - mx) / 10.0, -staticX, staticX);
				var dy = clamp(rotX - (y - my) / 10.0, -staticY, staticY);
				rotZ = dx;
				rotX = dy;
				posX = -shiftX * dx / (2 * staticX);
				posZ = shiftY * dy / (2 * staticY) - 1;
				apply();
			}
			mx = x;
			my = y;
		}
		return drag && !deadzone;
	}

	/** End the drag and make its end point neutral for subsequent pointer-driven motion. */
	public function release():Void {
		if (drag && !deadzone) {
			pointerOriginX = pointerX;
			pointerOriginY = pointerY;
		}
		drag = false;
	}

	/** Tracks window-space pointer input independently of UI and world gesture capture. */
	public function handlePointer(event:hxd.Event, windowW:Float, windowH:Float):Void {
		switch (event.kind) {
			case EOut | EReleaseOutside | EFocusLost:
				pointerInside = false;
			case EMove | EPush:
				var x = event.relX, y = event.relY;
				pointerInside = x >= 0 && x < windowW && y >= 0 && y < windowH;
				if (pointerInside) {
					pointerX = 1 - 2 * x / windowW;
					pointerY = 1 - 2 * y / windowH;
				}
			default:
		}
	}

	/** Smooths the pointer-driven orbit and applies the camera pose. */
	public function update(dt:Float):Void {
		if (mode == Off) {
			autoSideAngle = autoElevation = 0;
		} else if (pointerInside && dt > 0 && (!drag || !deadzone)) {
			var strength = drag ? 0. : mode.orbitStrength();
			var x = clamp(pointerX - pointerOriginX, -1, 1);
			var y = clamp(pointerY - pointerOriginY, -1, 1);
			var weight = 1 - Math.exp(-Math.min(dt, MAX_AUTO_STEP) / AUTO_RESPONSE_TIME);
			var side = x * MAX_AUTO_SIDE_ANGLE * strength;
			var elevation = y * MAX_AUTO_ELEVATION * strength;
			autoSideAngle += (side - autoSideAngle) * weight;
			autoElevation += (elevation - autoElevation) * weight;
			#if js
			// End the software motion pass once the orbit's remaining travel is subpixel.
			if (qenomj.WebViewport.software && Math.abs(side - autoSideAngle) < 0.0001
					&& Math.abs(elevation - autoElevation) < 0.0001) {
				autoSideAngle = side;
				autoElevation = elevation;
			}
			#end
		}
		apply();
	}

	/** The normal view for a new deal: forgets the turn the player gave the last one. **/
	public function resetView():Void {
		rotX = rotZ = posX = posZ = 0;
		pointerOriginX = pointerOriginY = 0;
		reset();
	}

	/** Clears transient motion and keeps the player's resting view. */
	public function reset():Void {
		TweenManager.stopProperty(this, "intro");
		introPlaying = false;
		intro = 1;
		autoSideAngle = autoElevation = 0;
		drag = false;
		deadzone = false;
		resetZoom();
	}

	#if debug
	/** Playtests: the view of a new start, before the pointer has moved. **/
	public function resetStart():Void {
		pointerInside = false;
		resetView();
	}
	#end


	/** Share of the half window kept free at the sides and at the bottom of a board that is fitted. */
	static inline var FIT_MARGIN = 0.02;

	/**
		The farthest the camera goes back for a board, as a multiple of its normal distance:
		enough for every bundled board in a window shaped like an upright phone.
	**/
	static inline var MAX_FIT_DISTANCE = 3.;

	/** Corners of the board's tiles as seen from the camera: right, up and towards it, in turn. */
	var corners:Array<Float> = [];

	/** Window width by height, and the share of the height under the HUD bar. */
	var aspect:Float = 16 / 9;

	var topShare:Float = 0;

	/** Fits the view to a layout, from all its starting places; `w` / `h` as for `BoardView.build`. */
	public function setBoard(places:Array<Place>, w:Int, h:Int):Void {
		var pitch = PITCH * Math.PI / 180;
		var cp = Math.cos(pitch), sp = Math.sin(pitch);
		corners = [];
		for (p in places) {
			var gx = (p.c - w / 2 + 1) * BoardView.TILE_SIZE_X;
			var gy = p.l * BoardView.TILE_SIZE_Y + BoardView.TILE_SIZE_Y / 2;
			var gz = (p.r - h / 2 + 1) * BoardView.TILE_SIZE_Z;
			for (i in 0...8) {
				var y = gy + ((i & 1) == 0 ? -BoardView.TILE_HALF_Z : BoardView.TILE_HALF_Z);
				var z = gz + ((i & 2) == 0 ? -BoardView.TILE_HALF_Y : BoardView.TILE_HALF_Y);
				corners.push(gx + ((i & 4) == 0 ? -BoardView.TILE_HALF_X : BoardView.TILE_HALF_X));
				corners.push(y * cp + z * sp);
				corners.push(z * cp - y * sp);
			}
		}
		fit();
	}

	/** Back to the normal view, for a table without a fixed board (the Layout creator). */
	public function clearBoard():Void {
		corners = [];
		fit();
	}

	/** The window's shape, and the share of its height that the HUD bar covers at most. */
	public function setWindow(width:Float, height:Float, topShare:Float):Void {
		if (width <= 0 || height <= 0)
			return;
		aspect = width / height;
		this.topShare = topShare;
		fit();
	}

	/**
		Finds the resting place of the camera nearest to the normal one that shows the whole
		board below the HUD bar. The camera keeps its direction and never comes closer; it goes
		back only when a shift is not enough. A board that fits as it is keeps the normal view.
	**/
	function fit():Void {
		var pitch = PITCH * Math.PI / 180;
		var cp = Math.cos(pitch), sp = Math.sin(pitch);
		var restUp = REST_Y * cp + restZ * sp;
		var restBack = restZ * cp - REST_Y * sp;
		var x = 0., up = restUp, back = restBack;
		var tan = Math.tan(camera.fovY * Math.PI / 360);
		var tanTop = tan * (1 - 2 * topShare);
		for (margin in [0, FIT_MARGIN]) {
			var tanSide = tan * aspect * (1 - margin);
			var tanBottom = tan * (1 - margin);
			var right = Math.NEGATIVE_INFINITY, left = Math.POSITIVE_INFINITY;
			var top = Math.NEGATIVE_INFINITY, bottom = Math.POSITIVE_INFINITY;
			var i = 0;
			while (i < corners.length) {
				var cx = corners[i], cu = corners[i + 1], cb = corners[i + 2];
				right = Math.max(right, cx + tanSide * cb);
				left = Math.min(left, cx - tanSide * cb);
				top = Math.max(top, cu + tanTop * cb);
				bottom = Math.min(bottom, cu - tanBottom * cb);
				i += 3;
			}
			back = Math.max(restBack, Math.max((right - left) / (2 * tanSide), (top - bottom) / (tanTop + tanBottom)));
			back = Math.min(back, restBack * MAX_FIT_DISTANCE);
			x = nearest(0, right - tanSide * back, left + tanSide * back);
			up = nearest(restUp, top - tanTop * back, bottom + tanBottom * back);
			if (x == 0 && up == restUp && back == restBack)
				break;
		}
		camX = x;
		camY = REST_Y + (up - restUp) * cp - (back - restBack) * sp;
		camZ = restZ + (up - restUp) * sp + (back - restBack) * cp;
		apply();
	}

	/** `v` moved into lo..hi, or the middle when the range is empty. */
	static function nearest(v:Float, lo:Float, hi:Float):Float {
		return lo > hi ? (lo + hi) / 2 : clamp(v, lo, hi);
	}


	/**
		Least view scale: zoomed in fully, the camera is this share of its resting distance from
		the point it zooms to (3x closer).
	**/
	public static inline var MIN_VIEW_SCALE = 1 / 3;

	/**
		How far (Heaps units) the zoomed view may be panned from the resting view's centre, per
		unit of zoom (`1 - viewScale`): 0 at rest, about 24 at full zoom, enough to reach the
		edges of the largest layouts.
	**/
	static inline var PAN_LIMIT = 36.;

	/** Height of the plane zoom and pan points are taken on (the table top, Heaps z). */
	static inline var TABLE_Z = 0.;

	/**
		The zoom as a scaling of the whole pose, `p' = viewScale * p + viewOffset`, applied after
		the manual rig and the orbit: 1 and (0, 0, 0) is the resting view. A scaling keeps the
		viewing direction, so the point it is centred on stays at the same place on screen.
	**/
	public var viewScale(default, null):Float = 1;

	var viewOffset = new h3d.Vector();

	/** Whether the view is zoomed in. */
	public function isZoomed():Bool {
		return viewScale < 1;
	}

	/**
		Zooms by `factor` (above 1 zooms in) about the table point under the screen point (x, y),
		in pixels of a `sw` x `sh` scene, so that point stays under the cursor or the fingers.
		Zooming out stops at the resting view, which also takes back any pan.
	**/
	public function zoomAt(x:Float, y:Float, factor:Float, sw:Float, sh:Float):Void {
		if (introPlaying || factor <= 0 || !Math.isFinite(factor))
			return;
		var p = tablePoint(x, y, sw, sh);
		if (p == null)
			return;
		var s = clamp(viewScale / factor, MIN_VIEW_SCALE, 1);
		if (s >= 1) {
			resetZoom();
			return;
		}
		var r = s / viewScale;
		viewOffset.set(r * (viewOffset.x - p.x) + p.x, r * (viewOffset.y - p.y) + p.y, r * (viewOffset.z - p.z) + p.z);
		viewScale = s;
		apply();
	}

	/**
		Pans the zoomed view so that the table point under (x0, y0) moves to (x1, y1), screen
		pixels of a `sw` x `sh` scene (two fingers moving together). Does nothing at rest.
	**/
	public function panScreen(x0:Float, y0:Float, x1:Float, y1:Float, sw:Float, sh:Float):Void {
		if (viewScale >= 1 || introPlaying)
			return;
		var a = tablePoint(x0, y0, sw, sh);
		var b = tablePoint(x1, y1, sw, sh);
		if (a == null || b == null)
			return;
		viewOffset.set(viewOffset.x + a.x - b.x, viewOffset.y + a.y - b.y, viewOffset.z);
		apply();
	}

	/** Back to the resting view: no zoom, no pan. */
	public function resetZoom():Void {
		viewScale = 1;
		viewOffset.set(0, 0, 0);
		apply();
	}

	/** Where the ray through screen point (x, y) meets the table plane, or null when it does not. */
	function tablePoint(x:Float, y:Float, sw:Float, sh:Float):Null<h3d.Vector> {
		camera.update();
		var ray = camera.rayFromScreen(x, y, Std.int(sw), Std.int(sh));
		if (ray.lz >= -1e-6)
			return null;
		var t = (TABLE_Z - ray.pz) / ray.lz;
		return new h3d.Vector(ray.px + ray.lx * t, ray.py + ray.ly * t, TABLE_Z);
	}

	/**
		Applies the zoom to the pose. First keeps the pan inside `PAN_LIMIT * (1 - viewScale)`
		of the unzoomed view's centre (the base target), measured where that centre ends up.
	**/
	function applyZoom():Void {
		if (viewScale >= 1)
			return;
		var t = camera.target;
		var limit = PAN_LIMIT * (1 - viewScale);
		var cx = viewScale * t.x + viewOffset.x;
		var cy = viewScale * t.y + viewOffset.y;
		viewOffset.x += clamp(cx, t.x - limit, t.x + limit) - cx;
		viewOffset.y += clamp(cy, t.y - limit, t.y + limit) - cy;
		var p = camera.pos;
		p.set(viewScale * p.x + viewOffset.x, viewScale * p.y + viewOffset.y, viewScale * p.z + viewOffset.z);
		t.set(viewScale * t.x + viewOffset.x, viewScale * t.y + viewOffset.y, viewScale * t.z + viewOffset.z);
	}

	function apply():Void {
		applyManual();
		if (mode != Off && (autoSideAngle != 0 || autoElevation != 0))
			applyOrbit();
		applyZoom();
	}

	/** Orbit about the table center. The sideways arc lies in the plane of the elevated
		camera-to-center line and the screen's horizontal axis. */
	function applyOrbit():Void {
		var share = intro * intro * (3 - 2 * intro);
		var side = camera.up.cross(camera.pos);
		rotatePose(side, -autoElevation * share);
		rotatePose(camera.pos.cross(side), autoSideAngle * share);
	}

	function rotatePose(axis:h3d.Vector, angle:Float):Void {
		orbitRotation.initRotationAxis(axis, angle);
		camera.pos.transform3x3(orbitRotation);
		camera.target.transform3x3(orbitRotation);
		camera.up.transform3x3(orbitRotation);
	}

	/** Recomputes `camera.pos`, `target` and `up` from the manual Godot rig state. */
	function applyManual():Void {
		var t = showRoom ? intro * intro * (3 - 2 * intro) : intro;
		var cy = camY * t + (showRoom ? 33 * (1 - t) : 0);
		var cz = INTRO_Z + (camZ - INTRO_Z) * t;
		var pitch = PITCH * t * Math.PI / 180;
		var cp = Math.cos(pitch), sp = Math.sin(pitch);
		var fy = sp, fz = -cp;
		var uy = cp, uz = sp;

		var ax = rotX * Math.PI / 180, az = rotZ * Math.PI / 180;
		var cx = Math.cos(ax), sx = Math.sin(ax), cz2 = Math.cos(az), sz = Math.sin(az);

		inline function rot(vx:Float, vy:Float, vz:Float, out:Array<Float>) {
			var x1 = vx * cz2 - vy * sz;
			var y1 = vx * sz + vy * cz2;
			var z1 = vz;
			out[0] = x1;
			out[1] = y1 * cx - z1 * sx;
			out[2] = y1 * sx + z1 * cx;
		}

		rot(camX * t, cy, cz, tmpA);
		var gx = posX + tmpA[0], gy = tmpA[1], gz = posZ + tmpA[2];
		rot(0, fy, fz, tmpB);
		var gfx = tmpB[0], gfy = tmpB[1], gfz = tmpB[2];
		rot(0, uy, uz, tmpC);

		var dist = 30.;
		var tx = gx + gfx * dist, ty = gy + gfy * dist, tz = gz + gfz * dist;
		camera.pos.set(GodotSpace.hx(gx, gy, gz), GodotSpace.hy(gx, gy, gz), GodotSpace.hz(gx, gy, gz));
		camera.target.set(GodotSpace.hx(tx, ty, tz), GodotSpace.hy(tx, ty, tz), GodotSpace.hz(tx, ty, tz));
		camera.up.set(GodotSpace.hx(tmpC[0], tmpC[1], tmpC[2]), GodotSpace.hy(tmpC[0], tmpC[1], tmpC[2]),
			GodotSpace.hz(tmpC[0], tmpC[1], tmpC[2]));
	}

	var tmpA:Array<Float> = [0., 0., 0.];
	var tmpB:Array<Float> = [0., 0., 0.];
	var tmpC:Array<Float> = [0., 0., 0.];

	static inline function clamp(v:Float, lo:Float, hi:Float):Float {
		return v < lo ? lo : (v > hi ? hi : v);
	}
}
