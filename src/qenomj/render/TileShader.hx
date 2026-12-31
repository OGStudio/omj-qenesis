package qenomj.render;

/**
	Albedo stage of Shaders/tile_shader.gdshader (and tile_shader_lite.gdshader):

	```
	col = tex.rgb;
	if (Tint) col = min(LayerColor.rgb, tex.rgb);   // odd layers: per-channel cap -> pale green
	```

	Added to the tile material's main pass at the default priority 0, so it runs after the
	material's texture shader (which wrote `pixelColor = texture`) and before the forward
	lighting multiply. `min` commutes with the sRGB transfer curve, so doing it on the
	gamma-space Heaps colour gives exactly Godot's result.

	The `Selected` emission of the Godot shader is a separate shader that must run after
	lighting: the material's SDK emission (full, `BoardView`) and `CompatLight` (lite). In full mode on hl the face
	textures are sRGB-format (`TileTextures.srgb`), so `pixelColor` holds linear light here:
	`linearTex` decodes `layerColor` once (min commutes with the curve, so the result is
	exactly lin(Godot's min)) and the material's `forward.albedoLinear` makes the SDK look skip
	its decode; otherwise the look decodes `pixelColor` after this shader.

	**Subsurface scattering (`sss`, full mode only; docs/research/visual_gap.md D5).**
	tile_shader.gdshader:23 sets `SSS_STRENGTH = 0.2`. Godot Forward+ then writes the tile's
	linear diffuse light (emission + diffuse + ambient) with the strength in alpha
	(scene_forward_clustered.glsl:2761) and blurs it in screen space after the opaque pass:
	two separable passes of the 11-sample kernel (quality Low, the default of
	rendering_server.cpp:3708; project.godot sets no subsurface keys), each tap offset
	`kernel.y * scale * strength / 3` in screen UV, `scale = mix(0.05, unit_size / depth, 0.01)`
	(subsurface_scattering.glsl:69-77,141-185; defaults rendering_server.cpp:3709-3710). A
	direction stops at the first pixel without SSS (`:116-118`), so tiles never take the
	table's colour. A Godot probe with SSS_STRENGTH 0 makes the glyph ink black again (D5
	Done note).

	This port approximates the 2D kernel (the product of the two passes) in texture space:
	each tap's screen offset is mapped to a face UV offset with the screen derivatives of the
	UV, and the taps are averaged in linear light (sRGB-format texture, or decoded per tap),
	before lighting. On the flat face the lighting is almost constant across the ≈25x14 px kernel, so blurring the
	linear albedo and then lighting equals Godot's blur of the lit colour (an offline emulation
	of Godot's two passes on the port's no-SSS capture agrees with the 11-tap reference within 1/255 on
	the face interiors, D5 Done note). The taps read texture level 0, like Godot's mip-less
	Neo faces. The blur only runs on the flat picture face and its taps are clamped to that
	face rectangle, as Godot's break keeps the blur on the tile; the bevels and sides keep
	the material's trilinear sample of the mip chain (`TileTextures.mips`), which stands in
	for Godot's SSS smoothing of their wood grain. Not modelled: Godot's blur also
	crosses tile borders in screen space (bevel lighting, the dark underside strip and the
	neighbouring tiles), which is the remaining full_tiles_centre gap (sd 42 vs 36).
	gl_compatibility has no SSS, so lite never enables it.
**/
class TileShader extends hxsl.Shader {
	static var SRC = {
		@global var global:{
			var pixelSize:Vec2;
		};
		var pixelColor:Vec4;
		var calculatedUV:Vec2;

		/** Godot `Tint` (true on odd layers, tile.gd `init`: `tint = place.l % 2 == 1`). **/
		@perInstance @param var tint:Float;

		/** Lite selection highlight, consumed by CompatLight after albedo. **/
		@perInstance @param var selectionEmission:Float;
		var tileEmission:Float;

		/** Godot `LayerColor`, default (0.7216, 0.9020, 0.7216); decoded when `linearTex`. **/
		@param var layerColor:Vec3;

		/** The texture is sRGB-format: `pixelColor` and the taps are linear light. **/
		@const var linearTex:Bool;

		/** Full mode: Godot's subsurface-scattering blur of the face (see the class doc). **/
		@const var sss:Bool;

		/** The tile's face texture (the material texture), sampled by the blur taps. **/
		@param var faceTex:Sampler2D;

		/** Screen-UV offset per kernel unit: `scale * SSS_STRENGTH / 3`. **/
		@param var sssStep:Float;

		/** Flat picture face in the tile UVs: (u0, v0, u1, v1). **/
		@param var faceRect:Vec4;

		/**
			subsurface_scattering.glsl:69-77 (USE_11_SAMPLES): the 1D kernel mirrored, as
			(offset in kernel units, weight). `:180-183` adds the centre and both directions.
		**/
		#if !omjReferenceSSS
		// Combine the three least-weighted outer taps on each side near their weighted centroid.
		final SSS_TAPS = 7;
		final sssKernel:Array<Vec2, SSS_TAPS> = [
			vec2(-1.0, 0.06039001), vec2(-0.32, 0.0821904), vec2(-0.08, 0.0771802), vec2(0.0, 0.560479),
			vec2(0.08, 0.0771802), vec2(0.32, 0.0821904), vec2(1.0, 0.06039001)
		];
		#else
		final SSS_TAPS = 11;
		final sssKernel:Array<Vec2, SSS_TAPS> = [
			vec2(-2.0, 0.00471691), vec2(-1.28, 0.0192831), vec2(-0.72, 0.03639), vec2(-0.32, 0.0821904),
			vec2(-0.08, 0.0771802), vec2(0.0, 0.560479), vec2(0.08, 0.0771802), vec2(0.32, 0.0821904),
			vec2(0.72, 0.03639), vec2(1.28, 0.0192831), vec2(2.0, 0.00471691),
		];
		#end

		function srgbToLinear(c:Vec3):Vec3 {
			var lo = c / 12.92;
			var hi = pow((c + 0.055) / 1.055, vec3(2.4));
			return mix(hi, lo, step(c, vec3(0.04045)));
		}

		function linearToSrgb(l:Vec3):Vec3 {
			var c = saturate(l);
			var lo = c * 12.92;
			var hi = 1.055 * pow(c, vec3(1. / 2.4)) - 0.055;
			return mix(hi, lo, step(c, vec3(0.0031308)));
		}

		function fragment() {
			tileEmission = selectionEmission;
			var tinted = tint > 0.5;
			if (sss) {
				var uv = calculatedUV;
				var ddxUv = dFdx(uv);
				var ddyUv = dFdy(uv);
				var screen = 2. / global.pixelSize;
				var stepX = ddxUv * (screen.x * sssStep);
				var stepY = ddyUv * (screen.y * sssStep);
				if (uv.x >= faceRect.x && uv.x <= faceRect.z && uv.y >= faceRect.y && uv.y <= faceRect.w) {
					var acc = vec3(0.);
					var wsum = 0.;
					for (j in 0...SSS_TAPS) {
						var ky = sssKernel[j];
						for (i in 0...SSS_TAPS) {
							var kx = sssKernel[i];
							var tuv = clamp(uv + stepX * kx.x + stepY * ky.x, faceRect.xy, faceRect.zw);
							var c = faceTex.getLod(tuv, 0.).rgb;
							if (tinted)
								c = min(layerColor, c);
							var w = kx.y * ky.y;
							acc += (linearTex ? c : srgbToLinear(c)) * w;
							wsum += w;
						}
					}
					pixelColor.rgb = linearTex ? acc / wsum : linearToSrgb(acc / wsum);
				} else if (tinted)
					pixelColor.rgb = min(layerColor, pixelColor.rgb);
			} else if (tinted)
				pixelColor.rgb = min(layerColor, pixelColor.rgb);
		}
	};

	/** Godot's default `LayerColor` (sRGB components as written in the .gdshader). */
	public static inline var LAYER_R = 0.721569;
	/** Green component of the default layer tint in sRGB. */
	public static inline var LAYER_G = 0.901961;
	/** Blue component of the default layer tint in sRGB. */
	public static inline var LAYER_B = 0.721569;

	/** Shaders/tile_shader.gdshader:23 `SSS_STRENGTH = 0.2`. */
	public static inline var SSS_STRENGTH = 0.2;

	/** rendering_server.cpp:3709 subsurface_scattering_scale default 0.05 (not set in project.godot). */
	public static inline var SSS_SCALE = 0.05;

	/** rendering_server.cpp:3710 subsurface_scattering_depth_scale default 0.01. */
	public static inline var SSS_DEPTH_SCALE = 0.01;

	/**
		`unit_size / depth` of subsurface_scattering.glsl:158-162 at the board centre:
		unit_size is the projection's x scale (ss_effects.cpp:1639-1641) =
		1 / (16/9 * tan(70°/2)) = 0.8032 (game.tscn:64 fov 70, keep_height, 1920x1080), over the
		view depth of the board centre from the camera at (0, 40, 28) pitched -66°
		(game.tscn:62): 40 * 0.9135 + 28 * 0.4067 = 47.93. It weighs 1% in `scale`, so its
		variation over the board (depth ≈35-60) changes the blur radius by < 0.3%.
	**/
	public static inline var SSS_UNIT_OVER_DEPTH = 0.8032 / 47.93;

	/**
		Flat picture face (normal ±Z in TileHigh.obj, all three vertex normals) in Heaps UVs:
		u 0.031521-0.589899, v 1 - (0.95598 ... 0.10202) (ObjLoader flips v, ObjLoader.hx:116).
	**/
	public static inline var FACE_U0 = 0.031521;
	/** Upper U bound of the flat picture face. */
	public static inline var FACE_U1 = 0.589899;
	/** Lower V bound of the flat picture face in Heaps UVs. */
	public static inline var FACE_V0 = 1 - 0.95598;
	/** Upper V bound of the flat picture face in Heaps UVs. */
	public static inline var FACE_V1 = 1 - 0.10202;

	/**
		Creates the shader with Godot's `LayerColor`. With `face` (full
		mode) it also applies Godot's SSS blur to that texture (see the class doc).
		`linearTex`: the material texture is sRGB-format (`TileTextures.srgb`).
	**/
	public function new(?face:h3d.mat.Texture, linearTex:Bool = false) {
		super();
		tint = 0;
		selectionEmission = 0;
		this.linearTex = linearTex;
		if (linearTex)
			layerColor.set(qenesis.scene3d.look.LookColorSpace.srgbToLinear(LAYER_R), qenesis.scene3d.look.LookColorSpace.srgbToLinear(LAYER_G), qenesis.scene3d.look.LookColorSpace.srgbToLinear(LAYER_B));
		else
			layerColor.set(LAYER_R, LAYER_G, LAYER_B);
		sss = #if omjNoSSS false #else face != null #end;
		if (face != null) {
			faceTex = face;
			var scale = SSS_SCALE + (SSS_UNIT_OVER_DEPTH - SSS_SCALE) * SSS_DEPTH_SCALE;
			sssStep = scale * SSS_STRENGTH / 3;
			faceRect.set(FACE_U0, FACE_V0, FACE_U1, FACE_V1);
		}
	}
}
