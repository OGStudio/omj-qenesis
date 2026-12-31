package qenomj.ui;

import qenesis.uielements.core.UIElement;
import qenesis.uielements.popups.FullscreenModal;

/**
	A full-screen modal layer for the game dialogs, with Godot's "door" swing animations
	and a close notification.

	Godot (`ui/animations/*.anim`, decoded in proto-visuals.md §4) rotates the whole
	1920×1080 dialog layer about a screen corner: victory/fail about the top-left corner
	(`open.anim`: −90° → 0 at 0.3 s → −5° at 0.5 s → 0 at 0.7 s, linear, 1 s long), settings
	about the top-right corner (`open_settings.anim`, mirrored signs) and closes with
	`close_settings.anim` (0 → −90° over 0.5 s, hidden at 0.5 s; `playCloseThenClose`).
	Victory/fail close with `close.anim` (decoded: CenterContainer `visible = false` at 0 s,
	`queue_free` at 0.5 s): the dialog disappears at once and its invisible full-screen root
	is removed 0.5 s later (`hideThenClose`).

	`finishedNormally` tells an `onClosed` handler whether the modal ended through one of
	these timed paths (`playCloseThenClose`, `hideThenClose`, `closeAfter`) or was cut off
	by a direct `close()` (e.g. `Dialogs.closeAll`).

	Here the modal itself (an `h2d.Object` whose overlay, batch and interactives are its
	children) is rotated with `rotation` and translated so the chosen corner stays fixed:
	for a pivot P = (px, 0), position = P − R(θ)·P = (px − px·cosθ, −px·sinθ). The modal
	re-centres its content every frame, so the dialog panel swings with the layer.

	Time comes from `haxe.Timer.stamp()`, so it does not matter how often `update` runs.
	The modal never closes on Escape or on a backdrop click (Godot dialogs had neither).
**/
class DialogModal extends FullscreenModal {
	/** Godot `open.anim` key times (seconds). **/
	static final OPEN_TIMES:Array<Float> = [0.0, 0.3, 0.5, 0.7];

	/** Godot `open.anim` key values for the top-right hinge (radians); the top-left hinge negates them. **/
	static final OPEN_ANGLES:Array<Float> = [Math.PI / 2, 0.0, 5.0 * Math.PI / 180.0, 0.0];

	/** Length of the open animation (`open.anim` length 1.0 s; nothing moves after 0.7 s). **/
	static inline var OPEN_LENGTH:Float = 1.0;

	/** Length of the settings close swing (`close_settings.anim`, hidden at 0.5 s). **/
	static inline var CLOSE_LENGTH:Float = 0.5;

	/** Called once after the modal was closed (by any path). **/
	public var onClosed:Null<Void->Void> = null;

	/** True once `close` ran. **/
	public var closed(default, null):Bool = false;

	/** True while the closing swing plays or a timed close is pending; dialog buttons ignore clicks then. **/
	public var closing(default, null):Bool = false;

	/**
		True when the modal was closed by the end of a timed close (`playCloseThenClose`,
		`hideThenClose`, `closeAfter`), false when `close()` was called directly. Valid in
		`onClosed`.
	**/
	public var finishedNormally(default, null):Bool = false;

	/** `haxe.Timer.stamp()` time of a pending timed close, or -1. **/
	var closeAt:Float = -1;

	/** Actions waiting for `afterFrames`, with the updates still to pass. **/
	var pendingActions:Array<{frames:Int, action:Void->Void}> = [];

	/** The element of `addFooter` and its distance from the bottom of the screen. **/
	var footer:Null<UIElement> = null;

	var footerMargin:Float = 0;

	var animating:Bool = false;
	var opening:Bool = false;
	var hingeRight:Bool = false;
	var animStart:Float = 0;

	/**
		@param overlayColor ARGB colour of the full-screen backdrop; alpha 0 gives Godot's
		undimmed look while still blocking clicks to the 3D world.
	**/
	public function new(overlayColor:Int) {
		super();
		this.overlayColor = overlayColor;
		closeOnBackdropClick = false;
		closeOnEscape = false;
	}

	/**
		Adds `element` centred at the bottom of the screen, `margin` above the edge, while the
		modal's other content stays in the middle.
	**/
	public function addFooter(element:UIElement, margin:Float):Void {
		footer = element;
		footerMargin = margin;
		add(element);
	}

	override function centerContent():Void {
		if (footer == null) {
			super.centerContent();
			return;
		}
		for (child in uiElements) {
			child.measure(elementWidth, elementHeight);
			var free = elementHeight - child.measuredHeight;
			child.setElementPosition((elementWidth - child.measuredWidth) / 2, child == footer ? free - footerMargin : free / 2);
		}
	}

	/**
		Starts the open swing; call right after `show`.
		@param hingeRight false: pivot at the top-left corner (victory/fail); true: top-right (settings).
	**/
	public function playOpen(hingeRight:Bool):Void {
		this.hingeRight = hingeRight;
		opening = true;
		animating = true;
		animStart = haxe.Timer.stamp();
		applyAnimation();
	}

	/**
		Plays the settings close swing about the current hinge, then closes the modal.
		Ignored when the modal is already closing or closed.
	**/
	public function playCloseThenClose():Void {
		if (closing || closed)
			return;
		closing = true;
		opening = false;
		animating = true;
		animStart = haxe.Timer.stamp();
		applyAnimation();
	}

	/**
		Victory/fail close (`close.anim`): hides the dialog content at once (`visible = false`
		at 0 s) and removes the modal `delay` seconds later (`queue_free` at 0.5 s). Until then
		the invisible modal still blocks clicks, as Godot's full-screen root Control (default
		mouse filter Stop) did until it was freed. Ignored when already closing or closed.
		@param delay seconds until removal.
	**/
	public function hideThenClose(delay:Float):Void {
		if (closing || closed)
			return;
		for (child in uiElements)
			child.visible = false;
		closeAfter(delay);
	}

	/**
		Removes the modal `delay` seconds from now (0 or less: at the next update) without
		any animation; the content stays as it is until then. A later call replaces the time.
		@param delay seconds until removal.
	**/
	public function closeAfter(delay:Float):Void {
		if (closed)
			return;
		closing = true;
		closeAt = haxe.Timer.stamp() + Math.max(0, delay);
	}

	/** Closes now as the end of a timed close (`finishedNormally` true in `onClosed`). **/
	public function finish():Void {
		if (closed)
			return;
		finishedNormally = true;
		close();
	}

	/**
		Runs `action` once `frames` updates of the modal have passed, so that changes made to its
		elements are laid out and drawn first. Dropped when the modal closes before.
	**/
	public function afterFrames(frames:Int, action:Void->Void):Void {
		if (!closed)
			pendingActions.push({frames: frames, action: action});
	}

	/** Cancels a pending `closeAfter` (not a running close swing). **/
	public function cancelTimedClose():Void {
		if (closeAt < 0 || closed)
			return;
		closeAt = -1;
		if (!animating || opening)
			closing = false;
	}

	/** Advances the swing and the timed close after the modal's own per-frame work. **/
	override public function update(dt:Float):Void {
		super.update(dt);
		if (animating)
			applyAnimation();
		if (pendingActions.length > 0) {
			var due = [];
			for (p in pendingActions.copy())
				if (--p.frames <= 0) {
					pendingActions.remove(p);
					due.push(p.action);
				}
			for (action in due)
				if (!closed)
					action();
		}
		if (closeAt >= 0 && !closed && haxe.Timer.stamp() >= closeAt) {
			closeAt = -1;
			finishedNormally = true;
			close();
		}
	}

	/**
		Closes immediately (cancelling any animation), disposes the dialog's elements and fires
		`onClosed` once. A closed modal is never shown again.
	**/
	override public function close():Void {
		if (closed)
			return;
		closed = true;
		animating = false;
		closing = false;
		closeAt = -1;
		pendingActions = [];
		setPose(0);
		super.close();
		var cb = onClosed;
		onClosed = null;
		disposeTree(this);
		if (cb != null)
			cb();
	}

	/**
		Calls `dispose` on every `UIElement` under `obj` (children first, then `obj`): drops
		theme listeners, focus registrations and signal handlers. Safe during a click
		dispatch (Signal.dispatch iterates over a copy of its listeners).
	**/
	public static function disposeTree(obj:h2d.Object):Void {
		for (child in obj)
			disposeTree(child);
		var el = Std.downcast(obj, qenesis.uielements.core.UIElement);
		if (el != null)
			el.dispose();
	}

	function applyAnimation():Void {
		var t = haxe.Timer.stamp() - animStart;
		if (opening) {
			if (t >= OPEN_LENGTH) {
				animating = false;
				setPose(0);
				return;
			}
			var sign = hingeRight ? 1.0 : -1.0;
			setPose(sign * sampleOpen(t));
		} else {
			if (t >= CLOSE_LENGTH) {
				animating = false;
				finishedNormally = true;
				close();
				return;
			}
			setPose(-Math.PI / 2 * (t / CLOSE_LENGTH));
		}
	}

	/** Linear interpolation of the `open.anim` rotation track (top-right signs). **/
	static function sampleOpen(t:Float):Float {
		var n = OPEN_TIMES.length;
		if (t <= OPEN_TIMES[0])
			return OPEN_ANGLES[0];
		for (i in 1...n) {
			if (t <= OPEN_TIMES[i]) {
				var t0 = OPEN_TIMES[i - 1];
				var k = (t - t0) / (OPEN_TIMES[i] - t0);
				return OPEN_ANGLES[i - 1] + (OPEN_ANGLES[i] - OPEN_ANGLES[i - 1]) * k;
			}
		}
		return OPEN_ANGLES[n - 1];
	}

	/** Rotates the layer by `angle` (radians, clockwise on screen) about the hinge corner. **/
	function setPose(angle:Float):Void {
		var px = hingeRight ? elementWidth : 0.0;
		if (hingeRight && px <= 0 && context != null)
			px = context.uiWidth;
		var nx = px - px * Math.cos(angle);
		var ny = -px * Math.sin(angle);
		if (rotation != angle)
			rotation = angle;
		if (x != nx)
			x = nx;
		if (y != ny)
			y = ny;
	}
}
