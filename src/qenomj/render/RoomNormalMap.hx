package qenomj.render;

/**
	Godot Forward+ `NORMAL_MAP` for the full room (docs/research/visual_gap.md D8):
	materials/room.tres:3,22-24,38,44 samples `interior_bump.dds` (2048x2048 DXT1 with 12
	mips) through a `hint_normal` sampler into NORMAL_MAP, so the tatami fibres and the wall
	relief shade under the spots. The port loads `interior_bump.png` (the same image) with a
	GPU mip chain and linear (non-sRGB) texels.

	Godot 4.4-stable source:
	- scene/resources/surface_tool.cpp `mikktSetTSpaceDefault`: the vertex tangent is
	  MikkTSpace's tangent (along +U), the binormal its bitangent negated ("for some reason
	  these are reversed"), i.e. along -V with Godot's top-left V
	  (editor/import/3d/resource_importer_obj.cpp: `uv.y = 1.0 - v`; models/Room.obj.import:
	  `generate_tangents=true`). That is the OpenGL (Y+) normal map convention.
	- servers/rendering/renderer_rd/shaders/forward_clustered/scene_forward_clustered.glsl:697
	  `binormal = normalize(cross(normal, tangent) * binormal_sign)`, and :1323-1328
	  `normal_map.xy = normal_map.xy * 2 - 1; normal_map.z = sqrt(max(0, 1 - dot(xy, xy)))`
	  (blue is ignored), `normal = normalize(mix(normal, tangent * x + binormal * y + normal * z,
	  normal_map_depth))` with the default depth 1.

	The bitangent sign: GodotSpace is a reflection (determinant -1) and ObjLoader flips V, so
	the sign is not taken from Godot's data but derived again, in Heaps space, from what the
	binormal must point along: `-dP/dV` of the converted mesh (`h3d.prim.Polygon.addTangents`,
	called by `RoomView.buildRoom`). The shader
	then builds `cross(N, T) * sign` in the same Heaps space, so both reflections cancel.
	The sign travels in the tangent length (1 = +1, 0.5 = -1), as h3d.shader.NormalMap does.

	Godot's mesh is DXT1-compressed; here the texels are the PNG. The tangents are the SDK's
	(per welded vertex, corner-angle weighted, as MikkTSpace). Since SDK 0.0.0-dev.4d031ad32 they
	differ from the port's former builder (summed per welded vertex) only at three vertices of
	Room.obj where faces of opposite UV orientation meet (5 sign flips, 14 tangents turned by 30
	degrees or more, of 29631 corners); the reference view is pixel-identical either way.
**/
class RoomNormalMap extends hxsl.Shader {
	static var SRC = {
		@input var input:{
			var tangent:Vec3;
		};

		/** The normal map (linear texels, Godot's `hint_normal` sampler). **/
		@param var texture:Sampler2D;

		var calculatedUV:Vec2;
		var transformedNormal:Vec3;
		var modelView:Mat4;

		@var var roomTangent:Vec4;

		function __init__vertex() {
			roomTangent = vec4(input.tangent * modelView.mat3(), input.tangent.dot(input.tangent) > 0.5 ? 1. : -1.);
		}

		function fragment() {
			var n = transformedNormal.normalize();
			var t = roomTangent.xyz.normalize();
			var b = n.cross(t).normalize() * roomTangent.w;
			var m = texture.get(calculatedUV).rg * 2. - 1.;
			var z = sqrt(max(0., 1. - dot(m, m)));
			transformedNormal = (t * m.x + b * m.y + n * z).normalize();
		}
	};

	/** Creates a shader using the supplied room normal map. */
	public function new(texture:h3d.mat.Texture) {
		super();
		this.texture = texture;
	}
}
