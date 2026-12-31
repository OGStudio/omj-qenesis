package qenomj;

/** Saved auto-camera strengths. The old Manual and Auto values map to Off and Weak. */
enum abstract CameraMode(Int) from Int to Int {
	/** Disables pointer-driven orbit. */
	var Off = 0;
	/** Uses one quarter of the maximum orbit. */
	var Weak = 1;
	/** Uses half of the maximum orbit. */
	var Slight = 2;
	/** Uses the maximum orbit. */
	var Strong = 3;

	/** Returns the fraction of maximum pointer-driven orbit. */
	public function orbitStrength():Float {
		return switch (cast this : CameraMode) {
			case Weak: 0.25;
			case Slight: 0.5;
			case Strong: 1;
			default: 0;
		};
	}
}
