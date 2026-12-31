package qenomj;

import qenesis.core.IInputLayer;

/**
	Pointer input for the 3D table: left press / drag / release that the UI did not take.

	Pattern of gap.md b4 and eng-io.md §1.2 (the engine editors' OrbitCamera pattern):
	- a gesture starts in `onUnhandled`, installed as `inputRouter.unhandledEventCallback`,
	  so it only sees presses no UI widget consumed (HUD buttons and modal dialogs win);
	- the layer itself sits on top of the router and returns false while idle, so it never
	  blocks the UI; while the button is held `hasCapture()` is true and the router's capture
	  lock sends every move and release here, even over HUD widgets.

	Ports the input half of scripts/camera_rotator.gd (drag rotates once the pointer leaves
	the dead zone) and scripts/tile.gd `_input_event` (left click selects a tile). Godot
	selected on press; here a click is a release that never left the dead zone, so a drag
	that starts on a tile does not select it (eng-io.md §1.2 design choice).

	The owner supplies the actions as callbacks; coordinates are scene pixels (`relX/relY`).
**/
class WorldInput implements IInputLayer {
	/** IInputLayer: disabled layers are skipped by the router. **/
	public var isInputEnabled:Bool = true;

	/** IInputLayer: never blocks the layers below. **/
	public var blocksLowerInput:Bool = false;

	/** Left button pressed on the world: (x, y). **/
	public var onPress:Float->Float->Void = null;

	/** Pointer moved while pressed: (x, y). Returns true once the press became a drag. **/
	public var onDrag:Float->Float->Bool = null;

	/** Left button released: (x, y, wasDrag). A release with `wasDrag == false` is a click. **/
	public var onRelease:Float->Float->Bool->Void = null;

	/** Right button pressed on the world, outside any gesture: (x, y). The Layout creator starts erasing. **/
	public var onSecondaryPress:Float->Float->Void = null;

	/** Pointer moved while the right button is held for a world gesture: (x, y). **/
	public var onSecondaryDrag:Float->Float->Void = null;

	/** The right-button gesture ended (released, or cancelled). **/
	public var onSecondaryEnd:Void->Void = null;

	/** Pointer moved over the world with no button held and no UI widget under it: (x, y). **/
	public var onHover:Float->Float->Void = null;

	/** A key press nobody else handled (keyboard shortcuts). **/
	public var onKey:hxd.Event->Void = null;

	/** Mouse wheel over the world: (x, y, wheelDelta); a positive delta scrolls down. **/
	public var onWheel:Float->Float->Float->Void = null;

	/**
		While true, no world gesture starts (a two-finger pinch is in progress). Set it after
		`cancel`, which ends a gesture already under way.
	**/
	public var suspended:Bool = false;

	/** Whether a button is held for a world gesture (the left one, or the right one when `secondary`). **/
	public var pressed(default, null):Bool = false;

	/** Whether the gesture in progress is a right-button one. **/
	public var secondary(default, null):Bool = false;

	var dragging:Bool = false;

	/** Creates the input arbiter with no active gesture. */
	public function new() {}

	/** IInputLayer: capture moves and releases while a world gesture is in progress. **/
	public function hasCapture():Bool {
		return pressed;
	}

	/**
		IInputLayer: only acts while pressed (the router then delivers moves and releases here
		through the capture lock). Idle: returns false so the UI below gets every event.
	**/
	public function processEvent(e:hxd.Event):Bool {
		if (!pressed)
			return false;
		switch (e.kind) {
			case EMove:
				if (secondary) {
					if (onSecondaryDrag != null)
						onSecondaryDrag(e.relX, e.relY);
				} else
					move(e.relX, e.relY);
				return true;
			case ERelease | EReleaseOutside:
				if (secondary) {
					if (e.button == hxd.Key.MOUSE_RIGHT || e.kind == EReleaseOutside)
						finishSecondary();
				} else if (e.button == hxd.Key.MOUSE_LEFT || e.kind == EReleaseOutside)
					finish(e.relX, e.relY, e.kind == ERelease);
				return true;
			case EFocusLost:
				cancel();
				return false;
			default:
				return false;
		}
	}

	/** IInputLayer: nothing to poll. **/
	public function update(dt:Float, isTopFocus:Bool):Void {}

	/** `inputRouter.unhandledEventCallback`: starts gestures and forwards shortcut keys. **/
	public function onUnhandled(e:hxd.Event):Void {
		switch (e.kind) {
			case EPush if (e.button == hxd.Key.MOUSE_LEFT):
				if (!isInputEnabled || suspended || pressed)
					return;
				pressed = true;
				dragging = false;
				if (onPress != null)
					onPress(e.relX, e.relY);
			case EMove:
				if (onHover != null)
					onHover(e.relX, e.relY);
			case EWheel:
				if (isInputEnabled && !suspended && onWheel != null)
					onWheel(e.relX, e.relY, e.wheelDelta);
			case EPush if (e.button == hxd.Key.MOUSE_RIGHT):
				if (!isInputEnabled || suspended || pressed || onSecondaryPress == null)
					return;
				pressed = true;
				secondary = true;
				onSecondaryPress(e.relX, e.relY);
			case EKeyDown:
				if (onKey != null)
					onKey(e);
			case EFocusLost:
				cancel();
			default:
		}
	}

	/** Drops a gesture in progress without a click (focus lost, new game, dialog opened). **/
	public function cancel():Void {
		if (!pressed)
			return;
		if (secondary) {
			finishSecondary();
			return;
		}
		pressed = false;
		dragging = false;
		if (onRelease != null)
			onRelease(-1, -1, true);
	}

	function move(x:Float, y:Float):Void {
		if (onDrag != null && onDrag(x, y))
			dragging = true;
	}

	function finishSecondary():Void {
		pressed = false;
		secondary = false;
		if (onSecondaryEnd != null)
			onSecondaryEnd();
	}

	function finish(x:Float, y:Float, inside:Bool):Void {
		pressed = false;
		var wasDrag = dragging || !inside;
		dragging = false;
		if (onRelease != null)
			onRelease(x, y, wasDrag);
	}
}
