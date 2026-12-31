package qenomj.render;

import h3d.Vector;
import h3d.prim.Polygon;
import h3d.prim.UV;
import h3d.scene.Mesh;
import h3d.scene.Object;
import qenesis.scene3d.SceneFabricator3d;
import qenesis.scene3d.ScenePackage3dCodec;

/** Seasonal dressing in Heaps Z-up coordinates. Two batches for all the foliage,
	cords and lights, independent of the board's lighting and shadow map. */
class NewYearRoom {
	final grain = grainTexture();
	final solid = new Polygon([], new hxd.IndexBuffer());
	final glow = new Polygon([], new hxd.IndexBuffer());
	final up = new Vector(0, 0, 1);
	static final TAU = Math.PI * 2;

	/** Builds the seasonal scene and its mode-specific lighting. */
	public function new(parent:Object, room:Mesh, lite:Bool) {
		var scene = ScenePackage3dCodec.decode(hxd.Res.load("qenomj/scenes/new_year/eve.scene.json").toText());
		var decor = SceneFabricator3d.build(scene.root);
		parent.addChild(decor);
		if (lite)
			for (id in ["offering", "plum", "leftPine", "rightPine", "leftString", "rightString"])
				decor.getObjectByName(id).z += 4.043;
		function anchor(id:String) {
			var node = decor.getObjectByName(id);
			return new Vector(node.x, node.y, node.z);
		}
		solid.colors = [];
		solid.normals = [];
		glow.uvs = [];
		glow.colors = [];
		for (id in ["leftPine", "rightPine"])
			pine(anchor(id));
		floweringPlum(anchor("plum"));
		var fruit = anchor("offering").add(new Vector(0, 0, 12.45));
		stem(fruit, fruit.add(new Vector(2.6, 0.5, -0.4)), 1, 0x40733b, 0);
		wreath(anchor("shimekazari"));
		var beam = anchor("beam");
		for (side in [-1, 1]) {
			strand(beam, new Vector(side * 112, 0, 0), 19, 15, 1.35);
			strand(beam.add(new Vector(side * 112, 0, 0)), new Vector(0, -216, 0), 32, 12, 1.25);
		}
		var left = anchor("leftString"), right = anchor("rightString");
		for (p in [left, right])
			strand(p.add(new Vector(0, -49, 0)), new Vector(0, 98, 0), 16, 0, 0.75);

		var wash = new NightWash();
		wash.setPriority(-100);
		wash.left = left;
		wash.right = right;
		wash.beam = beam;
		wash.offering = anchor("offering");
		wash.plum = anchor("plum");
		wash.pine = anchor("rightPine");
		room.material.mainPass.addShader(wash);
		for (mesh in decor.getMeshes())
			for (mat in mesh.getMaterials(null, false))
				dress(mat, mesh.name, lite, wash);
		var opaque = batch(parent, solid, "Evergreens and cords");
		opaque.mainPass.addShader(new h3d.shader.VertexColor());
		dress(opaque, "Foliage", lite, wash);
		var light = batch(parent, glow, "Fairy lights");
		light.blendMode = Add;
		light.mainPass.depthWrite = false;
		light.mainPass.addShader(new Halo());
	}

	static function grainTexture() {
		var texture = new h3d.mat.Texture(128, 128, [MipMapped]);
		texture.wrap = Repeat;
		texture.realloc = function() {
			var pixels = hxd.Pixels.alloc(128, 128, RGBA);
			var rng = new hxd.Rand(2027);
			for (y in 0...128)
				for (x in 0...128)
					pixels.setPixel(x, y, 0xff000000 | rng.random(0x1000000));
			texture.uploadPixels(pixels);
			pixels.dispose();
		};
		texture.realloc();
		return texture;
	}

	function dress(mat:h3d.mat.Material, name:String, lite:Bool, wash:NightWash) {
		if (lite)
			new CompatLight(false).applyTo(mat);
		else {
			mat.mainPass.enableLights = true;
			mat.specularAmount = 0;
		}
		var finish = new OrnamentFinish();
		finish.setPriority(-100);
		finish.grain = grain;
		finish.left = wash.left;
		finish.right = wash.right;
		finish.beam = wash.beam;
		finish.offering = wash.offering;
		finish.plum = wash.plum;
		finish.pine = wash.pine;
		switch (name) {
			case "Celadon": finish.surface.set(0.16, 0., 0.54, 42.);
			case "Lacquer" | "Band": finish.surface.set(0.09, 0., 0.32, 48.);
			case "Gilt" | "Gold" | "Cord": finish.surface.set(0.19, 0., 0.47, 24.);
			case "Daidai": finish.surface.set(0.25, 0., 0.18, 15.);
			case "Rice": finish.surface.set(0.09, 0., 0.09, 7.);
			case "Straw" | "Tie": finish.surface.set(0.26, 0.52, 0.04, 12.);
			case "Heaven" | "Earth" | "Man": finish.surface.set(0.15, 0.29, 0.17, 26.);
			default: finish.surface.set(0.115, 0., 0.045, 10.);
		}
		mat.mainPass.addShader(finish);
	}

	static function batch(parent:Object, geometry:Polygon, name:String) {
		var mat = h3d.mat.Material.create();
		mat.castShadows = mat.receiveShadows = false;
		mat.mainPass.enableLights = false;
		mat.mainPass.culling = None;
		new Mesh(geometry, mat, parent).name = name;
		return mat;
	}

	/** Releases the seasonal texture and mesh geometry. */
	public function dispose() {
		grain.dispose();
		solid.dispose();
		glow.dispose();
	}

	static function quad(g:Polygon, a:Int, b:Int, c:Int, d:Int) {
		for (i in [a,b,c,a,c,d]) g.idx.push(i);
	}

	function stem(a:Vector, b:Vector, radius:Float, color:Int, tip:Float = 1) {
		var n = b.sub(a).normalized();
		var u = n.cross(Math.abs(n.z) > 0.95 ? new Vector(1,0,0) : up).normalized();
		var v = n.cross(u);
		var start = solid.points.length;
		var rgb = new Vector((color >> 16) / 255, ((color >> 8) & 255) / 255, (color & 255) / 255);
		for (i in 0...6) {
			var t = TAU * i / 6;
			var dir = u.scaled(Math.cos(t)).add(v.scaled(Math.sin(t)));
			var normal = dir.add(n.scaled(radius*(1-tip)/a.distance(b))).normalized();
			solid.normals.push(normal);
			solid.normals.push(normal);
			solid.points.push(a.add(dir.scaled(radius)));
			solid.points.push(b.add(dir.scaled(radius * tip)));
			solid.colors.push(rgb);
			solid.colors.push(rgb);
			var j = start + 2*i, k = start + 2*((i+1)%6);
			quad(solid, j, k, k+1, j+1);
		}
	}

	function bead(p:Vector, r:Float, color:Int, height:Float = 1) {
		var start = solid.points.length;
		for (i in 0...5) {
			var lat = Math.PI * (i/4 - 0.5);
			for (j in 0...8) {
				var t = j * TAU/8;
				var n = new Vector(Math.cos(t)*Math.cos(lat), Math.sin(t)*Math.cos(lat), Math.sin(lat));
				solid.points.push(p.add(new Vector(n.x*r,n.y*r,n.z*r*height)));
				solid.normals.push(new Vector(n.x,n.y,n.z/height).normalized());
				solid.colors.push(new Vector(color>>16,(color>>8)&255,color&255).scaled(1/255));
				var k = start + i*8 + j, next = start + i*8 + (j+1)%8;
				if (i > 0) quad(solid,k,next,next-8,k-8);
			}
		}
	}

	function bulb(p:Vector, size:Float) {
		var i = glow.points.length;
		for (corner in 0...4) {
			glow.points.push(p);
			glow.uvs.push(new UV(corner == 0 || corner == 3 ? -1 : 1, corner < 2 ? -1 : 1));
			glow.colors.push(new Vector(size, i * 2.37, i % 12 == 0 ? 0.82 : 1));
		}
		quad(glow, i, i+1, i+2, i+3);
	}

	function strand(start:Vector, span:Vector, count:Int, sag:Float, size:Float) {
		var last = start;
		for (i in 1...count+1) {
			var f = i / count;
			var p = start.add(span.scaled(f));
			p.z -= 4 * sag * f * (1 - f);
			if (sag == 0)
				p.x += (start.x < 0 ? -1 : 1) * (3*Math.sin(f*12) + 5*Math.exp(-Math.pow((f-0.64)*14,2)));
			stem(last, p, 0.16 * size, 0x203731);
			var end = p.add(up.scaled(-size));
			stem(p, end, 0.32 * size, 0x8e622d);
			bulb(end, size);
			last = p;
		}
	}

	function pine(base:Vector) {
		for (i in 0...28) {
			var t = i * TAU / 28;
			var dir = new Vector(Math.cos(t), Math.sin(t), 0);
			var root = base.add(up.scaled(14)).add(dir.scaled(6));
			var end = root.add(dir.scaled(5 + i%3)).add(up.scaled(5 + (i*7)%11));
			stem(root, end, 0.6, 0x30543a, 0);
			for (j in 0...12) {
				var f = j/12;
				var a = root.add(end.sub(root).scaled(f));
				var b = a.add(new Vector(3*Math.cos(j*2.4),3*Math.sin(j*2.4),4));
				stem(a, b, 0.68, [0x22674b,0x639348,0x194e3b][j%3], 0);
			}
			if (i%2 == 0) bulb(root.add(dir.scaled(5)).add(up.scaled(5)), 1);
			else bead(end, 1.15, 0xdb2824);
		}
	}

	function floweringPlum(base:Vector) {
		var start = base.add(up.scaled(8));
		for (i in 0...5) {
			var a = start;
			for (j in 0...6) {
				var t = i*2.4 + Math.sin(j*1.8)*0.52;
				var b = a.add(new Vector(1.65*Math.cos(t),1.6*Math.sin(t),1.1 + i*0.29));
				stem(a,b,0.42-j*0.055,0x673224,0.86);
				if (j >= 2) {
					var p = b.add(new Vector(-2*Math.sin(t),2*Math.cos(t),1.1));
					stem(b,p,0.18,0x693421,0.5);
					for (k in 0...5) {
						var angle = k*TAU/5;
						bead(p.add(new Vector(Math.sin(angle),Math.cos(angle),0.25*Math.sin(angle))),0.85,
							(i+j)%3 == 0 ? 0xffeee2 : 0xee5d70, 0.52);
					}
					bead(p.add(up.scaled(0.18)),0.48,0xffce64);
				}
				a = b;
			}
		}
	}

	function wreath(center:Vector) {
		for (i in 0...3) {
			var last = center;
			for (j in 0...97) {
				var t = TAU * j/96, twist = t*12 + TAU*i/3;
				var r = 13 + 1.28*Math.cos(twist);
				var p = center.add(new Vector(r*Math.cos(t),1.28*Math.sin(twist),r*Math.sin(t)));
				if (j > 0) stem(last, p, 1.38, [0xf0bd69,0xc5833b,0xffda85][i]);
				last = p;
			}
		}
		for (side in [-1,1]) {
			var a = center.add(new Vector(6*side,-2,-10));
			var leaf = center.add(new Vector(0,-4,-10));
			for (i in 0...7)
				stem(leaf, leaf.add(new Vector(side*(6+i),-2,8-i*1.3)),1.6, i%2 == 0 ? 0x2e7649 : 0x689048,0);
			for (j in 0...5) {
				var b = a.add(new Vector((j%2 == 0 ? 5 : -3)*side,0,-3.3));
				var k = solid.points.length;
				for (pt in [a,b]) {
					solid.points.push(pt.add(new Vector(-2,0,0)));
					solid.points.push(pt.add(new Vector(2,0,0)));
					solid.normals.push(new Vector(0,-1,0));
					solid.normals.push(new Vector(0,-1,0));
					var shade = j%2 == 0 ? 1.0 : 0.78;
					for (i in 0...2) solid.colors.push(new Vector(shade,shade,shade*0.93));
				}
				quad(solid,k,k+1,k+3,k+2);
				a = b;
			}
		}
		bead(center.add(new Vector(0,-3,-11)),4.6,0xff7515);
	}
}

/** Camera-facing additive quads. The bright core and softer falloff share a depth test. */
private class Halo extends hxsl.Shader {
	static var SRC = {
		@global var camera : {var proj:Mat4;};
		@global var global : {var time:Float;};
		@input var input : {var uv:Vec2; var color:Vec3;};
		var projectedPosition:Vec4;
		var pixelColor:Vec4;
		function vertex() {
			projectedPosition.xy += input.uv * input.color.x * 6.0 * vec2(camera.proj[0].x,camera.proj[1].y);
		}
		function fragment() {
			var d = dot(input.uv,input.uv);
			var pulse = 0.91 + 0.09 * sin(global.time * 1.55 + input.color.y);
			var core = 1.0 - smoothstep(0.009,0.019,d);
			var haze = exp(-d*6.0)*0.36 + exp(-d*32.0)*0.78;
			pixelColor = vec4(vec3(1.,0.93,0.65)*core + vec3(1.,0.48*input.color.z,0.11)*pulse*haze,1.);
		}
	};
}

/** Room-only pools of warm light. No extra forward lights competing with tile highlights. */
private class NightWash extends hxsl.Shader {
	static var SRC = {
		/** World position of the left floor light string. */
		@param var left:Vec3;
		/** World position of the right floor light string. */
		@param var right:Vec3;
		/** World position of the overhead light strand anchor. */
		@param var beam:Vec3;
		/** World position of the offering stand. */
		@param var offering:Vec3;
		/** World position of the flowering plum display. */
		@param var plum:Vec3;
		/** World position of the right pine, mirrored for the left. */
		@param var pine:Vec3;
		var pixelTransformedPosition:Vec3;
		var pixelColor:Vec4;
		function fragment() {
			var p = pixelTransformedPosition;
			var side = mix(left,right,step(0.,p.x));
			var f = clamp((p.y-side.y+49.)/98.,0.,1.);
			var curve = sign(side.x)*(3.*sin(f*12.)+5.*exp(-196.*(f-0.64)*(f-0.64)));
			var floor = p - side - vec3(curve,98.*f-49.,0.);
			var u = clamp(abs(p.x-beam.x)/112.,0.,1.);
			var wall = vec3(max(0.,abs(p.x-beam.x)-112.),p.y-beam.y,p.z-beam.z+60.*u*(1.-u));
			var bulb = floor.y + 6.125*(fract(f*16.+0.5)-0.5);
			var pool = vec3(floor.x,bulb,floor.z+0.75);
			var spill = 0.64*exp(-dot(floor,floor)/74.) + 0.49*exp(-dot(pool,pool)/7.) + exp(-dot(wall,wall)/440.);
			pixelColor.rgb = pixelColor.rgb * vec3(0.39,0.53,0.78) + vec3(0.43,0.19,0.045)*spill;
			var d = p - mix(offering,plum,step(0.,p.x));
			var radius = mix(48.,16.,step(0.,p.x));
			var contact = exp(-dot(d,d)/radius);
			var penumbra = d.xy - vec2(4.,3.);
			var base = p - vec3(sign(p.x)*abs(pine.x),pine.y,pine.z);
			var shadow = 0.73*contact + 0.34*exp(-dot(penumbra,penumbra)/(radius*2.4)) + 0.75*exp(-dot(base,base)/135.);
			var apron = max(abs(p.xy-vec2(2.,2.))-vec2(38.,32.),vec2(0.));
			shadow += 0.59*exp(-dot(apron,apron)/85.)*(1.-smoothstep(-12.,0.,p.z));
			pixelColor.rgb *= max(0.12,1.-shadow);
		}
	};
}

/** Surface finish over the room's normal light pass. The lamps tint nearby
	surfaces and reflect in the glaze without adding lights to the board. */
private class OrnamentFinish extends hxsl.Shader {
	static var SRC = {
		@global var camera:{ var position:Vec3; };
		@input var input:{ var color:Vec3; };
		/** Noise texture used for grain, mottling, and fibers. */
		@param var grain:Sampler2D;
		/** Grain, fiber, and specular strengths followed by gloss exponent. */
		@param var surface:Vec4;
		/** World position of the left floor light string. */
		@param var left:Vec3;
		/** World position of the right floor light string. */
		@param var right:Vec3;
		/** World position of the overhead light strand anchor. */
		@param var beam:Vec3;
		/** World position of the offering stand. */
		@param var offering:Vec3;
		/** World position of the flowering plum display. */
		@param var plum:Vec3;
		/** World position of the right pine, mirrored for the left. */
		@param var pine:Vec3;
		var transformedNormal:Vec3;
		var pixelTransformedPosition:Vec3;
		var pixelColor:Vec4;
		function fragment() {
			var p = pixelTransformedPosition;
			var w = transformedNormal*transformedNormal;
			var uv = p*0.115;
			var fleck = grain.get(uv.xy).rgb*w.z + grain.get(uv.yz).rgb*w.x + grain.get(uv.zx).rgb*w.y - 0.5;
			var mottling = grain.get((p.xy + vec2(0.62,-0.87)*p.z)*0.009).r - 0.5;
			var fibre = grain.get(vec2(p.x + 0.78*p.y, p.z*0.06)*0.06).g - 0.5;
			var textureScale = 1. + surface.x*(fleck.r + 0.55*mottling) + surface.y*fibre;
			var n = normalize(transformedNormal + surface.x*0.23*fleck);
			var eye = normalize(camera.position - p);
			var base = input.color;
			var lit = pixelColor.rgb * vec3(0.78,0.80,0.87);
			var side = mix(left,right,step(0.,p.x));
			var f = clamp((p.y-side.y+49.)/98.,0.,1.);
			var curve = sign(side.x)*(3.*sin(f*12.)+5.*exp(-196.*(f-0.64)*(f-0.64)));
			var lamp = side + vec3(curve,98.*f-49.,-0.75);
			var foot = mix(offering,plum,step(0.,p.x));
			if (p.y > 65.) {
				foot = vec3(sign(p.x)*abs(pine.x),pine.y,pine.z);
				var radial = normalize(p.xy-foot.xy + vec2(0.001,0.));
				lamp = foot + vec3(radial*11.,19.);
				if (p.z > 45.)
					lamp = beam + vec3(p.x,0.,-0.54*abs(p.x));
			}
			var delta = lamp - p;
			var warm = vec3(1.,0.58,0.26);
			var power = 1./(1.+dot(delta,delta)*0.011);
			var facing = saturate(dot(n,normalize(delta)));
			lit += warm*base*power*(0.20+0.50*facing);
			var refl = reflect(-eye,n);
			var window = pow(saturate(dot(refl,normalize(vec3(0.,120.,62.)-p))), surface.w*0.4);
			var glint = pow(saturate(dot(refl,normalize(delta))),surface.w);
			var ceiling = pow(saturate(dot(refl,normalize(vec3(0.,0.,110.)-p))),surface.w*0.5);
			var shine = surface.z*(vec3(0.53,0.64,0.79)*window + warm*glint*power + vec3(0.84,0.76,0.64)*ceiling);
			var edge = pow(1.-saturate(dot(n,eye)),3.);
			shine += vec3(0.22,0.29,0.38)*surface.z*edge;
			lit += base*(0.10*saturate(n.z) + 0.045);
			var h = p.z-foot.z;
			var occlusion = 0.54 + 0.46*smoothstep(0.,3.8,h);
			if (length(p.xy-offering.xy) < 8.) {
				var tier = (h-6.68)*2.5;
				var fruit = (h-9.4)*1.9;
				occlusion *= 1. - 0.29*exp(-tier*tier) - 0.27*exp(-fruit*fruit);
				occlusion *= 0.63 + 0.37*smoothstep(2.6,3.65,h);
			}
			pixelColor.rgb = (lit*textureScale + shine)*occlusion;
		}
	};
}

