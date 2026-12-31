package qenomj.render;

/**
	Full (desktop) table only: removes the key light's specular where the key is shadowed
	(docs/research/visual_gap.md D3, D4). The key's shadow itself is the SDK look's: the
	look renderer's perspective `LookShadowMap` from the key and the look term `lightShadow`
	(1 lit, 0 shadowed, `"pcf"`), applied to the key's own diffuse by its `SHADOWED`
	constant (shadow apply `"light"`, `RoomView.buildKeyShadow`), so the ambient and the fills
	survive in shadow as in Godot. The key's look spot has its specular off (`RoomView.makeSpot`;
	the look's specular is not Godot's GGX), so the table keeps its
	lit specular as the constant sheen, the table material's emission (`RoomView.TABLE_SHEEN`), and this
	shader takes the key's part of it back in shadow: without it the shadowed table keeps
	Godot's lit sheen (about 0.005 linear, +10-16 sRGB levels near black).

	Godot 4.4-stable source (github.com/godotengine/godot, tag 4.4-stable): the key's term
	(scene_forward_lights_inc.glsl:399-406, :736-739, :182-186, as the key's `LookSpotLight`
	adds it, see `RoomView.makeSpot`) times its Schlick-GGX specular at ROUGHNESS 1
	(lights.glsl:16-25, :42-46, :222-234), scaled by light_specular x 2
	(light_storage.cpp:884) and removed with weight `1 - lightShadow` (Godot multiplies the
	whole light term by the shadow, scene_forward_lights_inc.glsl:817-820).

	Priority -1 (the stock Shadow slot): after the lighting, before the look's emission add
	(`LookEmissionAddShader`, -2) adds the sheen; nothing clamps in between, so the sum may dip
	below 0 here until the look's encode (-4) saturates. `lightShadow` is provided by the look's shadow term, which `LookLightSystem`
	links into every lit draw while its look shadow path is active (always here:
	`shadowFilter = Pcf`, LookLightSystem.resolveShadowApply).
**/
class KeySpecularShadow extends hxsl.Shader {
	static var SRC = {
		@global var camera:{
			var position:Vec3;
		};
		var pixelColor:Vec4;
		var transformedNormal:Vec3;
		var pixelTransformedPosition:Vec3;

		/** The look shadow term of the key (1 lit, 0 shadowed), LookShadowTermShader. **/
		var lightShadow:Float;

		/** Key light: lin(light_color) x energy. **/
		@param var keyColor:Vec3;

		/** Key position (Heaps world space). **/
		@param var keyPosition:Vec3;

		/** Key pointing direction (Heaps, normalized). **/
		@param var keyDirection:Vec3;

		/** 1 / spot_range. **/
		@param var keyInvRange:Float;

		/** cos(spot_angle). **/
		@param var keyConeCos:Float;

		/** 1 / spot_angle_attenuation. **/
		@param var keyConeAttenuation:Float;

		/** Key specular amount (light_specular x 2). **/
		@param var specularAmount:Float;

		/** Dielectric F0 = 0.16 x SPECULAR^2 of the receiving material. **/
		@param var specularF0:Float;

		function fragment() {
			var pos = pixelTransformedPosition;
			var n = normalize(transformedNormal);
			var rel = keyPosition - pos;
			var dist = length(rel);
			var l = rel / dist;
			var cndl = max(dot(n, l), 0.);
			var nd = dist * keyInvRange;
			nd *= nd;
			nd *= nd;
			nd = max(1. - nd, 0.);
			var att = nd * nd;
			var scos = max(dot(-l, keyDirection), keyConeCos);
			var rim = max(0.0001, (1. - scos) / (1. - keyConeCos));
			att *= 1. - pow(rim, keyConeAttenuation);
			var v = normalize(camera.position - pos);
			var ndv = max(dot(n, v), 0.0001);
			var ldh = saturate(dot(l, normalize(v + l)));
			var m = 1. - ldh;
			var fr = specularF0 + (1. - specularF0) * (m * m * m * m * m);
			var spec = keyColor * (specularAmount * cndl * att * fr * 0.5 / (cndl + ndv));
			pixelColor.rgb -= (1. - lightShadow) * spec;
		}
	};

	/**
		The specular removal for the key spot with linear colour `color` (lin(light_color) x
		energy), at Heaps `position`, pointing along `direction` (normalized), with Godot's
		spot_range `range`, spot_angle `angleDeg` (the half angle) and spot_angle_attenuation
		`angleAttenuation`, on a material with Godot's default Schlick-GGX specular at
		ROUGHNESS 1 and SPECULAR `specular` (the table, table.tres:11-23: defaults 0.5 / 1),
		lit with the key's light_specular `lightSpecular` (default 0.5, light_storage.cpp:126,
		x 2 at :884). The values are copied (the key never changes).
	**/
	public function new(color:h3d.Vector, position:h3d.Vector, direction:h3d.Vector, range:Float, angleDeg:Float, specular:Float, lightSpecular:Float,
			angleAttenuation:Float = 1.) {
		super();
		setPriority(-1);
		keyColor.load(color);
		keyPosition.load(position);
		keyDirection.load(direction);
		keyDirection.normalize();
		keyInvRange = 1 / range;
		keyConeCos = Math.cos(angleDeg * Math.PI / 180);
		keyConeAttenuation = 1 / angleAttenuation;
		specularF0 = 0.16 * specular * specular;
		specularAmount = lightSpecular * 2;
	}
}
