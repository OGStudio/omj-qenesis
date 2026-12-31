package qenomj;

/**
	Two-finger pinch and pan on touch screens, from raw window events (all touches, also those
	the UI takes, so a finger resting on the HUD still counts).

	A gesture starts when a second finger touches (`onStart`). While two fingers are down,
	every move of either reports the change of the pair (`onPinch`): their midpoint before and
	after and the ratio of their distances (above 1 when they spread). It ends when the last
	finger lifts (`onEnd`), not when the second does, so the finger left behind does not turn
	into a camera drag or a tile click. Fingers beyond the first two are ignored.

	Coordinates are scene pixels (`relX` / `relY`). Mouse events are not touches: feed this
	only on touch devices (`hxd.System.getValue(IsTouch)`).
**/
class PinchTracker {
	/** A second finger touched: a pinch begins. **/
	public var onStart:Void->Void = null;

	/** The pair moved: (midX0, midY0, midX1, midY1, distanceRatio). **/
	public var onPinch:Float->Float->Float->Float->Float->Void = null;

	/** The last finger of a pinch lifted (or focus was lost). **/
	public var onEnd:Void->Void = null;

	/** Whether a pinch is in progress (from the second touch until the last finger lifts). **/
	public var active(default, null):Bool = false;

	/** Fingers down, in touch order: id, x, y. **/
	var ids:Array<Int> = [];

	var xs:Array<Float> = [];
	var ys:Array<Float> = [];

	/** Distances below this (pixels) give no ratio: the fingers are on top of each other. **/
	static inline var MIN_DISTANCE = 8.;

	/** Creates a tracker with no active touch points. */
	public function new() {}

	/** Updates touch positions and pinch state from a window event. */
	public function handle(e:hxd.Event):Void {
		switch (e.kind) {
			case EPush:
				if (ids.indexOf(e.touchId) >= 0)
					return;
				ids.push(e.touchId);
				xs.push(e.relX);
				ys.push(e.relY);
				if (ids.length >= 2 && !active) {
					active = true;
					if (onStart != null)
						onStart();
				}
			case EMove:
				var i = ids.indexOf(e.touchId);
				if (i < 0)
					return;
				if (!active || i > 1 || ids.length < 2) {
					xs[i] = e.relX;
					ys[i] = e.relY;
					return;
				}
				var mx0 = (xs[0] + xs[1]) / 2;
				var my0 = (ys[0] + ys[1]) / 2;
				var d0 = distance();
				xs[i] = e.relX;
				ys[i] = e.relY;
				var mx1 = (xs[0] + xs[1]) / 2;
				var my1 = (ys[0] + ys[1]) / 2;
				var d1 = distance();
				var ratio = d0 >= MIN_DISTANCE && d1 >= MIN_DISTANCE ? d1 / d0 : 1;
				if (onPinch != null)
					onPinch(mx0, my0, mx1, my1, ratio);
			case ERelease | EReleaseOutside:
				var i = ids.indexOf(e.touchId);
				if (i < 0)
					return;
				ids.splice(i, 1);
				xs.splice(i, 1);
				ys.splice(i, 1);
				if (ids.length == 0)
					finish();
			case EFocusLost:
				ids.resize(0);
				xs.resize(0);
				ys.resize(0);
				finish();
			default:
		}
	}

	function distance():Float {
		var dx = xs[1] - xs[0];
		var dy = ys[1] - ys[0];
		return Math.sqrt(dx * dx + dy * dy);
	}

	function finish():Void {
		if (!active)
			return;
		active = false;
		if (onEnd != null)
			onEnd();
	}
}
