package qenomj.render;

/**
	Samples a cubemap skybox using the camera-to-fragment view direction in Heaps world
	space, converted into the Ogre/OpenGL cubemap space (`(-d.x, d.z, d.y)`).
**/
class SkyboxShader extends hxsl.Shader {
	static var SRC = {
		@global var camera:{var position:Vec3;};
		/** Cubemap sampled behind the room. */
		@param var sky:SamplerCube;

		var pixelColor:Vec4;
		var pixelTransformedPosition:Vec3;

		function fragment() {
			var d = (pixelTransformedPosition - camera.position).normalize();
			var cubeDir = vec3(-d.x, d.z, d.y);
			pixelColor = vec4(sky.get(cubeDir).rgb, 1.0);
		}
	}

	/** Creates a skybox shader that samples the given cubemap. */
	public function new(sky:h3d.mat.Texture) {
		super();
		this.sky = sky;
	}
}
