package qenomj.render;

import h3d.scene.fwd.DirLight;
import qenomj.ScenePreset;
import qenesis.scene3d.ForwardMaterialBlock;
import qenesis.scene3d.MaterialBuilder;
import qenesis.scene3d.MaterialDef;
import qenesis.scene3d.look.LookColorSpace;
import qenesis.scene3d.look.LookInstallation;
import qenesis.scene3d.look.LookShadowMap;
import qenesis.scene3d.look.LookSpotLight;

/**
	The static scene around the board: room, table, light, ambient and shadows.

	Ports the "Environment" and "Field/Table" nodes of game.tscn (full detail) and
	game_lite.tscn (lite), plus default_env.tres / lite_env.tres:

	| Godot | Here |
	|---|---|
	| Room.obj + room.material (albedo `interior.png`, emission `interior_emission.png`, normal map `interior_bump.dds`) | full: mesh with tangents + `RoomNormalMap` (D8) + the SDK forward material fields (linear albedo on hl, the linear emission map), under the look's linear lighting |
	| mipmaps/generate=false on Room.png, interior.png, interior_emission.png, table.png (textures/*.png.import:25) | no mips in both modes (`ownTexture`, D7); the normal map keeps a chain like its DDS |
	| Room_lite.obj at (-503.542, 0, 403.971) + room_lite.material (`Room.png`) | lite: mesh + `CompatLight` |
	| Table.obj at y = -0.25, table.material (`table.png`) | both modes; receives the tile shadows on the light term only (lite: `CompatLight`; full: the look shadow term on the key only, plus `KeySpecularShadow`); full: plus the constant sheen (D4) |
	| MainLight SpotLight3D energy 1.3 + 3 fill spots 0.25 (full) / DirectionalLight3D 0.55 (lite) | full: four SDK `LookSpotLight`s (`makeSpot`), the key the look's shadow light (perspective `LookShadowMap`, `buildKeyShadow`); lite: one DirLight (shadow direction only) |
	| ambient_light_color (0.3, 0.3, 0.3) | full: forward `LightSystem.ambientLight` lin(0.3); lite: `CompatLight.ambient` |
	| Forward+ renderer (full) / gl_compatibility (lite) | full: the SDK scene look (`LookInstallation`: `LookRenderer` + `LookLightSystem`) with its look shadow path (`buildKeyShadow`) and linear lighting on; lite: the stock forward renderer |

	Lite (Godot gl_compatibility, the web renderer) is lit by `CompatLight` on the room,
	table and tiles (docs/research/visual_gap.md W1): the forward lights are off on those
	materials and the DirLight only drives the shadow map (direction, light camera); the
	forward ambient, light colour and shadow colour do not reach them.

	Full (Godot Forward+) is lit in linear light (visual_gap.md D1) by the SDK look's linear
	lighting: the room, table and tile albedos are already linear on hl (sRGB-format textures,
	`forward.albedoLinear`) or decoded by the look on js, the forward ambient (times the tiles'
	AO, `forward.ambientFactor`) and spots sum linear light with Godot's own (already linear)
	values, the materials' emission is added (`applyForward`), and the look encodes once to
	sRGB (exposure `FULL_EXPOSURE`).
	The four Godot spots are the SDK's `LookSpotLight`s (visual_gap.md D2,
	`makeSpot`): Godot 4.4's per-pixel range window and cone, so the floor and table fall off
	as in Godot, the fills' 180-degree cone included (`makeSpot`). The key's
	shadow (visual_gap.md D3) is Godot's spot shadow on the SDK look shadow path
	(`buildKeyShadow`): the look renderer's `LookShadowMap` draws a perspective map from the
	key, and shadow apply "light" removes only the key's term where it is shadowed ("pcf"), so
	ambient and fills survive in shadow; `KeySpecularShadow` also removes the key's specular on
	the table. Full mode has no DirLight.

	In full mode the scene renders through the SDK's scene look (`look`, installed with
	`LookInstallation.tryInstall` before anything else is built), so the ambient and the
	shadow settings land on the look light system and renderer. Its shadow path and linear
	lighting are on (no post pass, so LookRenderer.render draws as the stock forward
	renderer). If the look cannot be installed (the scene's renderer is not the stock one),
	the stock renderer stays and the scene is drawn without the key's shadow and without the
	decode and encode (the look spot lights link under any forward light system). On hl the
	albedos are linear (`forward.albedoLinear`) and are then shown without an encode, too
	dark, and the SDK warns once (`ALBEDO_LINEAR_DISPLAY_WARNING`). The game never replaces
	the renderer, so this does not happen.

	Godot Y-up coordinates map to Heaps Z-up with GodotSpace `(x, y, z) -> (-x, -z, y)`
	(ObjLoader does this for the meshes; see GodotSpace for the deviation from the contract).
**/
class RoomView {
	/** Root of everything this view created (child of the scene). */
	public var root(default, null):h3d.scene.Object;

	/**
		Lite: the scene's shadow light (shadow direction and light camera), Godot's
		DirectionalLight3D (its colour is unused, CompatLight lights). Null in full mode: the
		key is `keyLight`, the look light system's shadow light (`buildKeyShadow`).
	**/
	public var light(default, null):DirLight;

	/** The table mesh (Table.obj); receives the tile shadows. */
	public var table(default, null):h3d.scene.Mesh;

	/** The room mesh (Room.obj or Room_lite.obj). */
	public var room(default, null):h3d.scene.Mesh;

	var s3d:h3d.scene.Scene;
	var lite:Bool;
	var ownTextures:Array<h3d.mat.Texture> = [];
	var backdropTextures:Array<h3d.mat.Texture> = [];
	var newYear:NewYearRoom;
	var backdropRoot:Null<h3d.scene.Object> = null;
	var prevAmbient:h3d.Vector;
	var prevShadowSize:Int = -1;

	/**
		Full mode: the SDK scene look installed on `s3d` (renderer and light system), put
		back in `dispose`. Null in lite, or when `LookInstallation.tryInstall` refused (it
		then warns once through MaterialBuilder.warn).
	**/
	var look:Null<LookInstallation>;

	/**
		Godot full MainLight pointing direction (-Z of its basis in game.tscn:
		(-0.6095, -0.6221, -0.4914)), converted with GodotSpace (-x, -z, y).
	**/
	public static var FULL_LIGHT_DIR(default, never) = new h3d.Vector(0.609463, 0.491434, -0.622131);

	/**
		Godot full MainLight +Y basis axis (the up of its spot shadow camera, game.tscn:82:
		(-0.716414, 0.166675, 0.677474)), converted with GodotSpace (-x, -z, y).
	**/
	public static var FULL_LIGHT_UP(default, never) = new h3d.Vector(0.716414, -0.677474, 0.166675);

	/**
		Godot lite MainLight (DirectionalLight3D) pointing direction (-Z of its basis in
		game_lite.tscn: (-0.5209, -0.6281, -0.5781)), converted with GodotSpace (-x, -z, y).
	**/
	public static var LITE_LIGHT_DIR(default, never) = new h3d.Vector(0.520913, 0.578065, -0.628085);

	/**
		Full ambient, linear: default_env.tres:7-8 ambient_light_source 2 (colour),
		ambient_light_color 0.3 sRGB, energy 1 -> lin(0.3) = 0.0732. Tiles see 0.9 of it
		(`TILE_AO`). Lite does not use this: see `CompatLight`.
	**/
	public static var FULL_AMBIENT(default, never) = LookColorSpace.srgbToLinear(0.3);

	/**
		Full exposure of the look's linear lighting (`LookLightSystem.exposure`): Godot's
		tonemap_exposure, which default_env.tres:1-8 does not set, so 1 (Linear tonemap).
	**/
	public static inline var FULL_EXPOSURE = 1.;

	/** Shaders/tile_shader.gdshader:22 `AO = 0.9`: Godot scales only the ambient light by it. */
	public static inline var TILE_AO = 0.9;

	/** Godot spot_range of the MainLight and the three fills (game.tscn:89,95,103,111). */
	public static inline var FULL_SPOT_RANGE = 300.;

	/**
		Godot sRGB light_color of the MainLight and of SpotLight2 / SpotLight3
		(game.tscn:83,101,109); SpotLight1 keeps the default white (game.tscn:92-97).
	**/
	static var WARM_LIGHT(default, never) = [0.92549, 0.901961, 0.858824];

	/**
		Full key light (visual_gap.md D2), a `LookSpotLight` (`makeSpot`): game.tscn:81-90 MainLight at Godot
		(124.045, 97.0762, 87.8415), pointing along `FULL_LIGHT_DIR`, energy 1.3, spot_range 300,
		spot_attenuation 0, default spot_angle 45 / spot_angle_attenuation 1 (light_3d.cpp:489-490).
		Colour = 1.3 x lin(light_color) = (1.090, 1.029, 0.921) linear (light_storage.cpp:860-883,
		the PI cancels the lambert 1 / PI). Its shadow is the look's (`buildKeyShadow`,
		visual_gap.md D3).
	**/
	public static var FULL_KEY_POS(default, never) = GodotSpace.toHeaps(124.045, 97.0762, 87.8415);

	/** Key light intensity in full graphics mode. */
	public static inline var FULL_KEY_ENERGY = 1.3;
	/** Key spotlight cone angle in degrees in full graphics mode. */
	public static inline var FULL_KEY_ANGLE = 45.;

	/**
		The three 0.25-energy, 90-degree fill spots of game.tscn:92-113 (no shadows), pointing
		straight down (basis -Z = Godot (0, -1, 0) = Heaps (0, 0, -1)) from Godot y = 99.4862 at
		z = -71.8249 (SpotLight1, white), 82.4858 (SpotLight2) and 1.76747 (SpotLight3; both warm),
		as `LookSpotLight`s (`makeSpot`, visual_gap.md D2). Colour = 0.25 x lin(light_color).
	**/
	public static var FULL_FILL_POS(default, never) = [
		GodotSpace.toHeaps(0, 99.4862, 1.76747),
		GodotSpace.toHeaps(0, 99.4862, -71.8249),
		GodotSpace.toHeaps(0, 99.4862, 82.4858),
	];

	static var FULL_FILL_WARM(default, never) = [true, false, true];

	/** Fill light intensity in full graphics mode. */
	public static inline var FULL_FILL_ENERGY = 0.25;
	/** Fill spotlight cone angle in degrees in full graphics mode. */
	public static inline var FULL_FILL_ANGLE = 90.;

	/** The key spot (full only; null in lite). */
	public var keyLight(default, null):LookSpotLight;

	/** The fill spots (full only; empty in lite). */
	public var fillLights(default, null):Array<LookSpotLight> = [];

	/**
		Edge of the key's perspective shadow map: Godot's 2048, half of the 4096 positional
		atlas with quadrant 0 subdivision 1 (ui/elements/ViewportContainer.tscn:20-21; the
		MainLight is the only shadowed light, game.tscn:85). With the 90-degree field of view
		a texel is 2 x tan 45 / 2048 x distance, as in Godot.
	**/
	public static inline var KEY_SHADOW_SIZE = 2048;

	/**
		World radius of the key shadow's `"pcf"` disk (its farthest tap). Godot's disk is 2
		texels of the map in UV (soft_shadow_scale = shadow_blur 1 x SOFT_MEDIUM radius 2,
		light_storage.cpp:1012-1017, renderer_scene_render_rd.cpp:970-974), its farthest Vogel
		tap at 0.968 of it: 0.968 x 2 x (2 / 2048) x distance = 0.34 at the board (distance
		~179), each tap a bilinear 2x2 compare adding about half a texel (0.09) of smoothing.
	**/
	public static var KEY_SHADOW_SOFTNESS = 0.40;

	/**
		World distance a key shadow receiver moves along its normal: Godot's shadow_normal_bias
		0.3 x 10 / 2048 (game.tscn:87, light_storage.cpp:961) x light distance x (1 - |N.L|)
		(scene_forward_lights_inc.glsl:750-752) at the board centre: 0.00146 x 179 x 0.46 =
		0.12 (Godot's varies from about 0.09 to 0.15 over the shadowed table).
	**/
	public static var KEY_SHADOW_NORMAL_BIAS = 0.12;

	/**
		World distance a key shadow receiver moves toward the light. Godot's shadow_bias 0.03
		(game.tscn:86) has no measurable effect on its default 16-bit atlas
		(visual_gap.md D3, Q4), so 0.
	**/
	public static inline var KEY_SHADOW_DEPTH_BIAS = 0.;

	/**
		Table sheen (visual_gap.md D4), linear grey added after lighting: materials/table.tres:11-23
		writes only ALBEDO, so Godot's default SPECULAR 0.5 / ROUGHNESS 1 GGX applies; the
		Godot table pixels fit 0.78 lin(a) + 0.0097 (77,38,25 on the near table).
	**/
	public static inline var TABLE_SHEEN = 0.0097;

	/** Godot BaseMaterial / shader default SPECULAR 0.5 of the table (table.tres:11-23 writes only ALBEDO). */
	public static inline var TABLE_SPECULAR = 0.5;

	/** Godot Light3D default light_specular 0.5 (light_storage.cpp:126); game.tscn:81-90 keeps it. */
	public static inline var KEY_LIGHT_SPECULAR = 0.5;

	/**
		Lite table shadow receiver (`CompatLight`, visual_gap.md W2), fitted against the Godot
		lite capture (game_lite.tscn:80 shadow on, PCF; table umbra 17,0,0 against 62,10,0 lit,
		ratio 0.27, with a ~4 px penumbra at 1080p):
		- `LITE_SHADOW_POWER`: ESM exponent per world unit of the light camera's depth range
		  (x zSize, about 53 on the_turtle, set per frame), so the falloff is a fixed world
		  distance. The stock receiver (power 30 / bias 0.01 per depth unit,
		  h3d/pass/Shadows.hx:31-32) never reached its umbra.
		- `LITE_SHADOW_BIAS`: in light depth units (0.004 x 53 ~ 0.2 world units).
		- `LITE_SHADOW_RADIUS`: PCF disk radius in world units (16 taps).
		Measured: 6-25 for the power, 0.001-0.008 for the bias change the edge by at most 1 px;
		radius 0.08 matches Godot's penumbra profile within ~1 px (0.15 and 0.25 are too soft).
	**/
	public static var LITE_SHADOW_POWER = 25.;

	/** Depth offset for shadows in low graphics mode. */
	public static var LITE_SHADOW_BIAS = 0.004;
	/** Low graphics shadow filter radius in world units. */
	public static var LITE_SHADOW_RADIUS = 0.08;

	/**
		Full mode on hl: the room and table albedo textures are SRGB_ALPHA, so the GPU filters
		them in linear light like Godot Forward+'s `source_color` samplers (room.tres:22,
		table.tres:13), and `forward.albedoLinear` tells the look to skip its decode (D7). Not on js, where GlDriver
		has no SRGB_ALPHA (GlDriver.hx:1144-1147), and never in lite (gl_compatibility path).
	**/
	static inline var ROOM_SRGB:Bool = #if js false #else true #end;

	/** Lite: the table's CompatLight (its shadow power and kernel follow the light camera). */
	var tableLight:CompatLight;


	/**
		Builds the room for `s3d`. `lite` picks game_lite.tscn's Room_lite and light, and a
		smaller shadow map (1024 instead of 2048). `sceneIndex` selects a `ScenePreset`.
	**/
	public function new(s3d:h3d.scene.Scene, lite:Bool, sceneIndex:Int = 0) {
		this.s3d = s3d;
		this.lite = lite;
		root = new h3d.scene.Object(s3d);
		root.name = "qenomj.RoomView";

		if (!lite) {
			look = LookInstallation.tryInstall(s3d);
			if (look != null && look.lightSystem != null) {
				look.lightSystem.linearLighting = true;
				look.lightSystem.exposure.linearExposure = FULL_EXPOSURE;
			}
		}
		setScene(sceneIndex);
		buildTable();
		buildShadowAnchor();
		buildLight();
	}

	/** Switches the scene backdrop (standard, seasonal or cubemap) while keeping table and lights. **/
	public function setScene(sceneIndex:Int):Void {
		if (root == null)
			return;
		clearBackdrop();
		var idx = sceneIndex < 0 ? 0 : (sceneIndex >= ScenePreset.OPTIONS.length ? 0 : sceneIndex);
		backdropRoot = new h3d.scene.Object(root);
		backdropRoot.name = "Backdrop";
		switch (ScenePreset.OPTIONS[idx].backdrop) {
			case MeshRoom:
				buildRoom();
			case NewYearsEve:
				buildRoom();
				newYear = new NewYearRoom(backdropRoot, room, lite);
			case Cubemap(folder):
				buildSkybox(folder);
		}
	}

	function clearBackdrop():Void {
		if (newYear != null) {
			newYear.dispose();
			newYear = null;
		}
		room = null;
		if (backdropRoot != null) {
			backdropRoot.remove();
			backdropRoot = null;
		}
		for (t in backdropTextures)
			TileTextures.disposeTexture(t);
		backdropTextures.resize(0);
		if (look != null && look.renderer != null) {
			look.renderer.skyEnabled = false;
			look.renderer.skyShader = null;
		}
	}

	/**
		A tiny shadow caster hidden under the table top. The forward renderer only runs its
		shadow pass when some visible mesh casts shadows. With no caster the SDK publishes
		neutral `shadow.*` globals (4eac5199), which covers the lite table's `CompatLight`;
		the anchor is part of the lite map's caster fit, which `LITE_SHADOW_BIAS` (light depth
		units) was tuned with. In full mode it is a caster of the key's perspective map too,
		below the table and so shadowing nothing; with no caster the look shadow path
		publishes its neutral set (LookShadowMap.publishWithoutCasters), so full mode does not
		need it.
	**/
	function buildShadowAnchor():Void {
		var cube = new h3d.prim.Cube(0.01, 0.01, 0.01, true);
		cube.addNormals();
		var mat = h3d.mat.Material.create();
		mat.castShadows = true;
		mat.receiveShadows = false;
		var anchor = new h3d.scene.Mesh(cube, mat, root);
		anchor.name = "ShadowAnchor";
		anchor.setPosition(0, 0, -2);
	}

	/** Room mesh: game.tscn "Environment/Room" or game_lite.tscn "Environment/Room_lite". */
	function buildRoom():Void {
		if (!lite) {
			var prim = ObjLoader.load(hxd.Res.load("qenomj/models/Room.obj").toText());
			prim.addTangents();
			var albedo = backdropTexture("qenomj/textures/interior.png", true, ROOM_SRGB);
			var emission = backdropTexture("qenomj/textures/interior_emission.png", true);
			var mat = h3d.mat.Material.create(albedo);
			mat.castShadows = false;
			mat.receiveShadows = false;
			var bump = TileTextures.loadTexture("qenomj/textures/interior_bump.png", true, true);
			backdropTextures.push(bump);
			mat.mainPass.addShader(new RoomNormalMap(bump));
			applyForward(mat, {emissionLinear: true, albedoLinear: ROOM_SRGB ? true : null}, emission);
			room = new h3d.scene.Mesh(prim, mat, backdropRoot);
			room.name = "Room";
		} else {
			var prim = ObjLoader.load(hxd.Res.load("qenomj/models/Room_lite.obj").toText());
			var tex = backdropTexture("qenomj/textures/Room.png", true);
			var mat = h3d.mat.Material.create(tex);
			mat.castShadows = false;
			new CompatLight(false).applyTo(mat);
			room = new h3d.scene.Mesh(prim, mat, backdropRoot);
			room.name = "Room_lite";
			room.setPosition(GodotSpace.hx(-503.542, 0, 403.971), GodotSpace.hy(-503.542, 0, 403.971), GodotSpace.hz(-503.542, 0, 403.971));
		}
	}

	static final CUBE_FACES:Array<String> = ["back_rt", "back_lf", "back_up", "back_dn", "back_fr", "back_bk"];

	/** Cubemap skybox backdrop from `qenomj/scenes/<folder>/back_*.png`. */
	function buildSkybox(folder:String):Void {
		var images = [for (f in CUBE_FACES) hxd.Res.load('qenomj/scenes/$folder/$f.png').toImage()];
		var size = images[0].getSize();
		var tex = new h3d.mat.Texture(size.width, size.height, [Cube], h3d.mat.Texture.nativeFormat);
		tex.setName('qenomj/scenes/$folder');
		tex.mipMap = None;
		tex.filter = Linear;
		tex.wrap = Clamp;
		function upload() {
			for (face in 0...CUBE_FACES.length) {
				var pixels = images[face].getPixels(h3d.mat.Texture.nativeFormat);
				tex.uploadPixels(pixels, 0, face);
				pixels.dispose();
			}
		}
		upload();
		tex.realloc = upload;
		backdropTextures.push(tex);

		var shader = new SkyboxShader(tex);
		if (!lite && look != null && look.renderer != null) {
			look.renderer.skyShader = shader;
			look.renderer.skyEnabled = true;
		} else {
			var cube = new h3d.prim.Cube(200, 200, 200, true);
			var mat = h3d.mat.Material.create();
			mat.castShadows = false;
			mat.receiveShadows = false;
			mat.mainPass.enableLights = false;
			mat.mainPass.culling = Front;
			mat.mainPass.depthWrite = false;
			mat.mainPass.depthTest = LessEqual;
			mat.mainPass.addShader(shader);
			var skyMesh = new h3d.scene.Mesh(cube, mat, backdropRoot);
			skyMesh.name = "Skybox";
			new SkyboxFollow(s3d.camera, skyMesh, backdropRoot);
		}
	}

	/** Table mesh: "Field/Table", Table.obj at Godot y = -0.25 (Heaps z = -0.25). */
	function buildTable():Void {
		var prim = ObjLoader.load(hxd.Res.load("qenomj/models/Table.obj").toText());
		var srgb = !lite && ROOM_SRGB;
		var tex = ownTexture("qenomj/textures/table.png", true, srgb);
		var mat = h3d.mat.Material.create(tex);
		mat.castShadows = false;
		if (lite) {
			tableLight = new CompatLight(true);
			tableLight.shadowBias = LITE_SHADOW_BIAS;
			tableLight.applyTo(mat);
		} else {
			mat.receiveShadows = false;
			applyForward(mat, {
				emissionColor: 0xFFFFFF,
				emissionStrength: TABLE_SHEEN,
				emissionLinear: true,
				albedoLinear: srgb ? true : null
			});
		}
		table = new h3d.scene.Mesh(prim, mat, root);
		table.name = "Table";
		table.setPosition(0, 0, -0.25);
		if (lite)
			new ShadowPowerSync(this, root);
	}

	/** Key light, ambient and the forward shadow map. */
	function buildLight():Void {
		if (lite) {
			light = new DirLight(LITE_LIGHT_DIR.clone(), root);
			light.name = "MainLight";
			light.color.set(CompatLight.LIGHT_ENERGY, CompatLight.LIGHT_ENERGY, CompatLight.LIGHT_ENERGY);
			light.enableSpecular = false;
		} else {
			keyLight = makeSpot(FULL_KEY_POS, FULL_LIGHT_DIR, FULL_KEY_ANGLE, linearLight(WARM_LIGHT, FULL_KEY_ENERGY));
			keyLight.name = "MainLight.spot";
			for (i in 0...FULL_FILL_POS.length) {
				var fill = makeSpot(FULL_FILL_POS[i], new h3d.Vector(0, 0, -1), FULL_FILL_ANGLE,
					linearLight(FULL_FILL_WARM[i] ? WARM_LIGHT : [1., 1., 1.], FULL_FILL_ENERGY));
				fill.name = "FillLight" + i;
				fillLights.push(fill);
			}
		}

		var ls = Std.downcast(s3d.lightSystem, h3d.scene.fwd.LightSystem);
		if (ls != null) {
			prevAmbient = ls.ambientLight.clone();
			var a = lite ? CompatLight.AMBIENT : FULL_AMBIENT;
			ls.ambientLight.set(a, a, a);
		}
		if (s3d.lightSystem != null)
			s3d.lightSystem.shadowLight = light;

		var r = Std.downcast(s3d.renderer, h3d.scene.fwd.Renderer);
		if (lite && r != null) {
			prevShadowSize = r.shadow.size;
			r.shadow.size = #if js qenomj.WebViewport.software ? 512 : #end 1024;
		}
		if (!lite && look != null)
			buildKeyShadow();
	}

	/**
		Full: Godot's spot shadow of the key (visual_gap.md D3) on the SDK look shadow path.
		The key is the look light system's shadow light, so the look renderer's
		`LookShadowMap` draws a perspective map from it (field of view = its 90-degree cone,
		far plane = its range 300, near plane = the nearest caster; Godot:
		renderer_scene_cull.cpp:2601-2606), and shadow apply `"light"` gives the key its
		`SHADOWED` constant: only the key's diffuse is multiplied by the look shadow term, so
		the ambient and the fills survive in shadow (the fills cast no shadow,
		game.tscn:92-113). Only the table receives (its stock receiver is the marker, neutral
		on the look path; `shadowReceiveAll` stays off), and `KeySpecularShadow` removes the
		key's specular there. Shadow colour black: the key's term is removed entirely.

		Against Godot 4.4 (scene_forward_lights_inc.glsl:750-758, :817-820, :281-305;
		light_storage.cpp:960-1017; renderer_scene_render_rd.cpp:970-974): the same map size
		(`KEY_SHADOW_SIZE`), field of view and far plane, so the same texel size; `"pcf"` is
		16 point compares on a Poisson disk of constant world radius (`KEY_SHADOW_SOFTNESS`)
		rotated by a hash of the world position, where Godot does 8 bilinear compares on a
		Vogel disk of 2 texels rotated by screen-space noise; the normal bias is a constant
		(`KEY_SHADOW_NORMAL_BIAS`) where Godot's varies per pixel; the map's up axis is
		(0, 0, 1), not the key's +Y (the texel grid is rotated about the axis).
	**/
	function buildKeyShadow():Void {
		var ls = look.lightSystem;
		var sm = look.renderer != null ? Std.downcast(look.renderer.shadow, LookShadowMap) : null;
		if (ls == null || sm == null)
			return;
		ls.shadowLight = keyLight;
		ls.shadowApply = Light;
		ls.shadowFilter = Pcf;
		ls.shadowSoftness = KEY_SHADOW_SOFTNESS;
		sm.size = KEY_SHADOW_SIZE;
		sm.softness = KEY_SHADOW_SOFTNESS;
		sm.depthBias = KEY_SHADOW_DEPTH_BIAS;
		sm.normalBias = KEY_SHADOW_NORMAL_BIAS;
		sm.slopeBias = 0;
		var mat = table.material;
		mat.receiveShadows = true;
		mat.mainPass.addShader(new KeySpecularShadow(keyLight.color, FULL_KEY_POS, FULL_LIGHT_DIR, FULL_SPOT_RANGE, FULL_KEY_ANGLE,
			TABLE_SPECULAR, KEY_LIGHT_SPECULAR));
	}

	/**
		A Godot 4.4 SpotLight3D of game.tscn:81-113 as an SDK `LookSpotLight` under `root`, at
		Heaps `pos`, shining along `dir`, with Godot's spot_angle `godotAngle` (the half angle,
		degrees) and the linear colour `color` (lin(light_color) x energy, `linearLight`).

		Godot 4.4-stable (scene_forward_lights_inc.glsl:399-406, :728-739, :182-186;
		light_storage.cpp:860-909) adds `color * max(N.L, 0) * max(1 - (d / spot_range)^4, 0)^2 *
		cone`, `cone = 1 - pow(max(1e-4, (1 - max(cos t, cos(spot_angle))) / (1 -
		cos(spot_angle))), 1 / spot_angle_attenuation)`, the PI of the light colour cancelling the
		lambert 1 / PI. The look spot (LookSpotLightShader) computes the same with `range` =
		spot_range (its window is Godot's), `angle` = the full cone 2 x spot_angle, `falloff` =
		1 / spot_angle_attenuation = 1 (the default of every spot here, light_3d.cpp:489-490)
		and `params` (1, 0, 0) for spot_attenuation 0 (no decay: `N.dvec / |d|` = N.L), with
		specular off (light_specular is not ported; tiles are SPECULAR 0 and the table sheen is
		the constant of D4). Only Godot's 1e-4 rim floor is missing (at most 1e-4 of the term,
		on the axis). The look takes the full cone up to 180 degrees (LookAttenuation.MAX_SPOT_ANGLE,
		SDK 0.0.0-dev.4d031ad32), so the 90-degree fills get Godot's `cone = max(cos t, 0)` exactly. The light is unshadowed (`shadowed` stays false).
	**/
	function makeSpot(pos:h3d.Vector, dir:h3d.Vector, godotAngle:Float, color:h3d.Vector):LookSpotLight {
		var spot = new LookSpotLight(root);
		spot.setPosition(pos.x, pos.y, pos.z);
		spot.setDirection(dir);
		spot.range = FULL_SPOT_RANGE;
		spot.angle = 2 * godotAngle;
		spot.falloff = 1;
		spot.params.set(1, 0, 0);
		spot.enableSpecular = false;
		spot.color.load(color);
		return spot;
	}

	/**
		Applies the SDK forward material fields in `forward` (emission, ambient factor, linear
		albedo) to `mat`, a material the port built itself, through `MaterialBuilder.apply`; the
		record sets nothing else, so the texture, shaders and shadow flags stay as they are.
		`emissionMap` is the emission texture, already loaded with the room's own settings.
		Linear values are given with `emissionLinear` and a white colour times
		`emissionStrength`, so they are not rounded to 8-bit display colours.
	**/
	public static function applyForward(mat:h3d.mat.Material, forward:ForwardMaterialBlock, ?emissionMap:h3d.mat.Texture):Void {
		var def = new MaterialDef({forward: forward});
		if (emissionMap != null)
			def.emissionTexture = emissionMap;
		MaterialBuilder.apply(def, mat);
	}

	/** Godot light colour x energy, linear (light_storage.cpp:881-883 with the PI cancelled). */
	static function linearLight(srgb:Array<Float>, energy:Float):h3d.Vector {
		return new h3d.Vector(LookColorSpace.srgbToLinear(srgb[0]) * energy, LookColorSpace.srgbToLinear(srgb[1]) * energy,
			LookColorSpace.srgbToLinear(srgb[2]) * energy);
	}

	/**
		Sets the forward ambient light (linear grey levels in full mode). Full mode only in effect: in
		lite every visible material uses `CompatLight` (forward lights off), so this changes nothing.
	**/
	public function setAmbient(r:Float, g:Float, b:Float):Void {
		var ls = Std.downcast(s3d.lightSystem, h3d.scene.fwd.LightSystem);
		if (ls != null)
			ls.ambientLight.set(r, g, b);
	}

	/** Removes everything, frees the room/table textures, restores ambient/shadow settings and uninstalls the full-mode look. */
	public function dispose():Void {
		if (root == null)
			return;
		if (s3d.lightSystem != null && s3d.lightSystem.shadowLight == light)
			s3d.lightSystem.shadowLight = null;
		clearBackdrop();
		root.remove();
		root = null;
		for (t in ownTextures)
			TileTextures.disposeTexture(t);
		ownTextures.resize(0);
		var ls = Std.downcast(s3d.lightSystem, h3d.scene.fwd.LightSystem);
		if (ls != null && prevAmbient != null)
			ls.ambientLight.load(prevAmbient);
		var r = Std.downcast(s3d.renderer, h3d.scene.fwd.Renderer);
		if (r != null && prevShadowSize > 0)
			r.shadow.size = prevShadowSize;
		if (look != null) {
			look.restore();
			look = null;
		}
	}

	/**
		Lite: sets the table's ESM exponent and PCF kernel from the light camera's ortho bounds
		of the last shadow pass (fitted to the casters every frame, h3d/pass/DirShadowMap.hx:345),
		so the receiver's falloff and penumbra are fixed distances in world units.
	**/
	function syncShadowPower():Void {
		if (tableLight == null)
			return;
		var r = Std.downcast(s3d.renderer, h3d.scene.fwd.Renderer);
		if (r == null)
			return;
		var b:h3d.col.Bounds = @:privateAccess r.shadow.lightCamera.orthoBounds;
		var z = b.zMax - b.zMin;
		if (z > 0 && z < 1e6)
			tableLight.shadowPower = LITE_SHADOW_POWER * z;
		var sx = b.xMax - b.xMin, sy = b.yMax - b.yMin;
		if (sx > 0 && sy > 0 && sx < 1e6 && sy < 1e6)
			tableLight.shadowKernel.set(LITE_SHADOW_RADIUS / sx, LITE_SHADOW_RADIUS / sy);
	}

	/**
		Loads a room / table texture without mips in both modes (D7): Godot imports Room.png,
		interior.png, interior_emission.png and table.png with mipmaps/generate=false
		(textures/*.png.import:25), so its renderers sample level 0 with linear filtering.
		`srgb`: sRGB-format texels (full mode on hl, see `ROOM_SRGB`).
	**/
	function ownTexture(path:String, repeat:Bool, srgb:Bool = false):h3d.mat.Texture {
		var t = TileTextures.loadTexture(path, repeat, false, srgb);
		ownTextures.push(t);
		return t;
	}

	function backdropTexture(path:String, repeat:Bool, srgb:Bool = false):h3d.mat.Texture {
		var t = TileTextures.loadTexture(path, repeat, false, srgb);
		backdropTextures.push(t);
		return t;
	}
}

/** Keeps the lite-mode skybox cube centred on the active camera. */
private class SkyboxFollow extends h3d.scene.Object {
	var camera:h3d.Camera;
	var mesh:h3d.scene.Mesh;

	/** Creates a skybox follower for the supplied camera and mesh. */
	public function new(camera:h3d.Camera, mesh:h3d.scene.Mesh, parent:h3d.scene.Object) {
		super(parent);
		this.camera = camera;
		this.mesh = mesh;
		name = "SkyboxFollow";
	}

	/** Centers the skybox on the camera before rendering. */
	override function sync(ctx:h3d.scene.RenderContext):Void {
		super.sync(ctx);
		mesh.setPosition(camera.pos.x, camera.pos.y, camera.pos.z);
	}
}

/** Calls `RoomView.syncShadowPower` once per frame (scene sync, before the render). */
private class ShadowPowerSync extends h3d.scene.Object {
	var view:RoomView;

	/** Creates a per-frame updater for the room lighting. */
	public function new(view:RoomView, parent:h3d.scene.Object) {
		super(parent);
		this.view = view;
		name = "ShadowPowerSync";
	}

	/** Refreshes the room's shadow and specular light state. */
	override function sync(ctx:h3d.scene.RenderContext):Void {
		super.sync(ctx);
		@:privateAccess view.syncShadowPower();
	}
}
