package qenomj.render;

/**
	Conversion of Godot 3D coordinates (Y up, right-handed) to the Heaps scene used by this
	module (Z up, viewed through Heaps' default left-handed camera):

	`(x, y, z)_Godot -> (-x, -z, y)_Heaps`

	Why `-x` (the contract originally said `(x, -z, y)`; PORT_CONTRACTS.md now records this
	mapping): Heaps' default
	camera (`rightHanded = false`) puts world +X on the LEFT of the screen when it looks along
	+Y with Z up (`Camera.makeCameraMatrix`: screen x axis = up x forward). With the contract
	mapping the whole scene, tile faces included, would appear mirrored compared with Godot.
	A right-handed camera fixes the mirror but breaks the forward shadow map in practice
	(checked with a render capture: no tile shadows), so the mirror is taken out of the
	mapping instead. Because the mapping is a reflection (determinant -1), ObjLoader reverses
	the triangle winding to keep faces outward-facing.

	Everything else stays as in the contract and gap.md: the camera rests at Heaps
	(0, -28, 40) looking at (0, -10.2, 0) with Z up, layers stack along +Z, and Godot's +Z
	(towards the player) is Heaps' -Y. Only Godot's +X became Heaps' -X; it still shows on
	the right of the screen. Nothing outside `qenomj.render` sees world coordinates (picking
	and `screenPos` return indices and pixels).
**/
class GodotSpace {
	/** Heaps x of a Godot point/vector. */
	public static inline function hx(gx:Float, gy:Float, gz:Float):Float
		return -gx;

	/** Heaps y of a Godot point/vector. */
	public static inline function hy(gx:Float, gy:Float, gz:Float):Float
		return -gz;

	/** Heaps z of a Godot point/vector. */
	public static inline function hz(gx:Float, gy:Float, gz:Float):Float
		return gy;

	/** Converts a Godot point/vector to a new Heaps vector. */
	public static inline function toHeaps(gx:Float, gy:Float, gz:Float):h3d.Vector
		return new h3d.Vector(-gx, -gz, gy);
}
