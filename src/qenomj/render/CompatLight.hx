package qenomj.render;

/**
	Lite (web) lighting: Godot 4.4's gl_compatibility renderer, as measured.

	project.godot:71 selects `gl_compatibility` for the web build. That renderer draws the
	scene's shadowed DirectionalLight3D (game_lite.tscn:74-81) in a separate additive pass,
	and every pass is sRGB-encoded on its own before the framebuffer blend:

	```
	display = enc(lin(a) * ambient + emission) + enc(lin(a) * light * max(N.L, 0) * shadow)
	```

	with `a` the sRGB albedo, `lin` / `enc` the exact piecewise sRGB curves, `ambient`
	lin(0.3) = 0.0732 (lite_env.tres:7-8) and `light` the energy 0.55 (game_lite.tscn:78).
	Probes fit every channel within about 1/255 (docs/research/visual_gap.md section 1, web
	cause 1). The -0.055 toe of each encode crushes the low channels, which gives the warm,
	saturated, contrasty Godot web look; in shadow only the ambient pass remains.

	The Heaps forward light shaders are not used: each material using this shader sets
	`mainPass.enableLights = false` (after `Material.create`, whose refreshProps resets it),
	so h3d.pass.Output skips the ambient and light shaders and this shader owns the light.
	`pixelColor` must hold the sRGB albedo when it runs (texture shader, then TileShader's
	sRGB-space min()), so it is created at post-lighting priority -2, like the full pipeline's material emission.

	Shadow (`receiveShadow`, the lite table only): 16 PCF taps (4 on software WebGL) of an ESM test on the forward
	renderer's (blurred) shadow map, globals redeclared from h3d/shader/Shadow.hx:6-12,
	applied to the light term only, as Godot removes only the directional light. The stock
	receiver darkens the ambient too and never reaches its umbra; here the bias is small and
	RoomView sets `shadowPower` and `shadowKernel` per frame from the light camera's bounds
	(visual_gap.md W2), so the umbra is the ambient pass alone (lit/shadow ~0.27, as Godot)
	with a soft edge. The stock Shadow shader is not on these materials (receiveShadows off).

	Emission (the tile `Selected` highlight, tile_shader_lite.gdshader:9,18) is
	added in the ambient (base) pass, where gl_compatibility adds EMISSION (W3; placement
	reasoned, not measured).
**/
class CompatLight extends hxsl.Shader {
	static var SRC = {
		@global var shadow:{
			map:Channel,
			viewProj:Mat3x4,
			color:Vec3,
			power:Float,
			bias:Float,
		};
		var pixelColor:Vec4;
		var transformedNormal:Vec3;
		var pixelTransformedPosition:Vec3;

		/** Light pointing direction (Heaps space, normalized), as h3d.shader.DirLight `direction`. **/
		@param var lightDir:Vec3;

		/** Linear light colour x energy: 0.55 grey. **/
		@param var lightColor:Vec3;

		/** Linear ambient: lin(0.3) = 0.0732 grey. **/
		@param var ambient:Vec3;

		/** Linear emission supplied by TileShader on tiles. **/
		var tileEmission:Float;
		/** Whether to include the tile selection emission. */
		@const var tile:Bool;

		/** true: the light term is shadowed by the forward shadow map. **/
		@const var receiveShadow:Bool;
		@const var softwareShadow:Bool;

		/** ESM exponent for the shadow test (per depth unit of the light camera, 0-1). **/
		@param var shadowPower:Float;

		/** ESM bias for the shadow test (depth units). **/
		@param var shadowBias:Float;

		/** PCF disk radius in shadow-map UV (x, y): a world radius over the light camera's size. **/
		@param var shadowKernel:Vec2;

		/** Poisson disk of h3d/shader/ShadowSampling.hx:11-17, unrotated (no per-pixel noise). **/
		final PCF_TAPS = 16;
		final poissonDisk:Array<Vec2, PCF_TAPS> = [
			vec2(-0.94201624, -0.39906216), vec2(0.94558609, -0.76890725), vec2(-0.09418410, -0.92938870), vec2(0.34495938, 0.29387760),
			vec2(-0.91588581, 0.45771432), vec2(-0.81544232, -0.87912464), vec2(-0.38277543, 0.27676845), vec2(0.97484398, 0.75648379),
			vec2(0.44323325, -0.97511554), vec2(0.53742981, -0.47373420), vec2(-0.26496911, -0.41893023), vec2(0.79197514, 0.19090188),
			vec2(-0.24188840, 0.99706507), vec2(-0.81409955, 0.91437590), vec2(0.19984126, 0.78641367), vec2(0.14383161, -0.14100790),
		];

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

		function visibility(uv:Vec2, zMax:Float):Float {
			var depth = shadow.map.get(uv);
			var delta = (depth + shadowBias).min(zMax) - zMax;
			return exp(shadowPower * delta).saturate();
		}

		function fragment() {
			var la = srgbToLinear(saturate(pixelColor.rgb));
			var ndl = max(dot(transformedNormal, -lightDir), 0.);
			var sh = 1.;
			if (receiveShadow) {
				var shadowPos = pixelTransformedPosition * shadow.viewProj;
				var uv = screenToUv(shadowPos.xy);
				var zMax = shadowPos.z.saturate();
				if (softwareShadow) {
					// The map is already blurred. Sample the four quadrants symmetrically.
					var d = shadowKernel * 0.5;
					var e = vec2(d.x, -d.y);
					sh = (visibility(uv + d, zMax) + visibility(uv - d, zMax)
						+ visibility(uv + e, zMax) + visibility(uv - e, zMax)) * 0.25;
				} else {
					var vis = 0.;
					@unroll for (i in 0...PCF_TAPS)
						vis += visibility(uv + poissonDisk[i] * shadowKernel, zMax);
					sh = vis / PCF_TAPS;
				}
			}
			var emission = tile ? tileEmission : 0.;
			var base = linearToSrgb(la * ambient + vec3(emission));
			var lit = linearToSrgb(la * lightColor * (ndl * sh));
			pixelColor.rgb = saturate(base + lit);
		}
	};

	/** lite_env.tres:7-8 ambient_light_color 0.3 (sRGB), energy 1 -> linear. */
	public static var AMBIENT(default, never) = qenesis.scene3d.look.LookColorSpace.srgbToLinear(0.3);

	/** game_lite.tscn:78 MainLight light_energy 0.55, white. */
	public static inline var LIGHT_ENERGY = 0.55;

	/**
		Creates the shader at priority -2 with Godot's lite light (direction
		`RoomView.LITE_LIGHT_DIR`, energy 0.55, ambient lin(0.3)) and no emission.
		`receiveShadow` enables the light-term shadow test (see `shadowPower`).
	**/
	public function new(receiveShadow:Bool, tile:Bool = false) {
		super();
		setPriority(-2);
		this.receiveShadow = receiveShadow;
		#if js
		softwareShadow = receiveShadow && qenomj.WebViewport.software;
		#end
		this.tile = tile;
		var d = RoomView.LITE_LIGHT_DIR.clone();
		d.normalize();
		lightDir.set(d.x, d.y, d.z);
		lightColor.set(LIGHT_ENERGY, LIGHT_ENERGY, LIGHT_ENERGY);
		ambient.set(AMBIENT, AMBIENT, AMBIENT);
		shadowPower = 30.;
		shadowBias = 0.;
		shadowKernel.set(0, 0);
	}

	/**
		Switches `mat` to this lighting: adds the shader, turns the forward lights off and
		the stock shadow receiver off (the shadow test, if any, is done here).
	**/
	public function applyTo(mat:h3d.mat.Material):Void {
		mat.receiveShadows = false;
		mat.mainPass.enableLights = false;
		mat.mainPass.addShader(this);
	}
}
