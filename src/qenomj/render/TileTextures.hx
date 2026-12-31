package qenomj.render;

/**
	Cache of the 42 tile face textures of one theme.

	Ports the texture part of scripts/tile.gd `init()`, which loaded
	`theme.texture_folder + tile_name + "." + theme.texture_format` per tile. The Godot DDS
	files were converted to PNG (`res/qenomj/textures/theme_<theme>/<kind>.png`). The Neo DDS
	files declare zero mip levels, which Heaps used to load blank (docs/research/gap.md b2);
	the SDK now loads them (qenesis 5a85685f), but the PNGs are kept for portability: the DDS
	files are DXT1, which not every WebGL or mobile GPU supports. For the Classic theme mip
	maps are generated on the GPU at upload.

	In lite, Neo and NY faces have no mips (see `mips`), like Godot: those DDS files hold a
	single 256x256 DXT1 level (32896 B, mip count 0, `textures/theme_neo/*.dds`) loaded as is
	by scripts/tile.gd:96, so both Godot renderers sample level 0 with plain linear filtering
	(no filter hint at Shaders/tile_shader.gdshader:7 / tile_shader_lite.gdshader:7). Classic's
	DDS files carried 8 authored mips, so Classic keeps its (generated) chain.
	docs/research/visual_gap.md W4 (lite). On desktop every theme keeps the chain: the picture
	face is sampled at level 0 by the `TileShader` SSS taps anyway (a Godot Forward+ probe with
	SSS off shows the crisp level-0 glyphs, D5), while the rounded bevels and sides, which
	Godot's screen-space SSS blur smooths and the port's face-only blur does not reach, keep
	trilinear filtering instead of aliasing the wood grain (D5 checker fix).
**/
class TileTextures {
	/** Theme folder suffix, e.g. "neo" for `qenomj/textures/theme_neo/`. */
	public var theme(default, null):String;

	/**
		Whether the face textures are mip-mapped: false for Neo and NY in lite (Godot samples
		their single DDS level), true for Classic and on desktop (see the class doc).
	**/
	public var mips(default, null):Bool;

	/**
		Whether the face textures use an sRGB format (desktop on hl): the GPU decodes each
		texel to linear light before filtering and mip generation, as Godot Forward+ does for
		the `source_color` face sampler (Shaders/tile_shader.gdshader:7, an SRGB8 texture).
		Filtering the gamma values instead blends a glyph edge darker (a 50/50 mix of ink 0
		and ivory 232 is 116 in gamma, 170 in linear light) and gives softer, thicker strokes,
		which the SSS blur then spreads as extra ink (docs/research/visual_gap.md D5). Shaders
		reading these textures get linear values (`TileShader`; the tile material sets
		`forward.albedoLinear`, so the SDK look does not decode them again). false in lite (the gl_compatibility look W1-W4 matched pixel-exact keeps the
		gamma path) and always on js: the web build runs lite, and WebGL1 has no SRGB_ALPHA
		format (the SDK allocates it on WebGL2 only, GlDriver.isSupportedFormat).
	**/
	public var srgb(default, null):Bool;

	var cache:Map<String, h3d.mat.Texture> = new Map();

	/** Creates an empty cache for `theme` (`lite` = App.LITE, see `srgb`); textures load lazily on `get`. */
	public function new(theme:String = "classic", lite:Bool = false) {
		this.theme = theme;
		mips = !lite || !(theme == "neo" || theme == "ny");
		srgb = #if js false #else !lite #end;
	}

	/**
		Texture of tile kind `kind` (e.g. "bamboo3", "flowers2"), loaded on first use from
		`qenomj/textures/theme_<theme>/<kind>.png`, mip-mapped unless `mips` is false, and cached.
	**/
	public function get(kind:String):h3d.mat.Texture {
		var t = cache.get(kind);
		if (t == null) {
			t = loadTexture('qenomj/textures/theme_$theme/$kind.png', false, mips, srgb);
			cache.set(kind, t);
		}
		return t;
	}

	/** Disposes every cached texture. Meshes still using them must be removed first. */
	public function dispose():Void {
		for (t in cache)
			disposeTexture(t);
		cache.clear();
	}

	/** Frees a texture made by `loadTexture` for good (clears `realloc` so it is not re-created). */
	public static function disposeTexture(t:h3d.mat.Texture):Void {
		t.realloc = null;
		t.dispose();
	}

	/**
		Loads an image resource into a linearly filtered texture: trilinear mip-mapped when
		`mips` is true, otherwise a single level with `mipMap = None` (GL_LINEAR, no chain).
		`repeat` sets the Repeat wrap mode (needed by Room.obj, whose UVs leave 0..1).
		`srgb` stores the texels as SRGB_ALPHA: sampling then returns linear light, filtered and
		mip-mapped in linear light. On js this needs WebGL2 (no SRGB_ALPHA on WebGL1); every
		js caller passes false (`srgb`, RoomView.ROOM_SRGB).
		The texture re-uploads itself if the GPU context is lost (`realloc`).
		Shared with RoomView for the room and table textures.
	**/
	public static function loadTexture(path:String, repeat:Bool, mips:Bool = true, srgb:Bool = false):h3d.mat.Texture {
		var image = hxd.Res.load(path).toImage();
		var size = image.getSize();
		var format = srgb ? hxd.PixelFormat.SRGB_ALPHA : h3d.mat.Texture.nativeFormat;
		var tex = new h3d.mat.Texture(size.width, size.height, mips ? [MipMapped] : [], format);
		tex.setName(path);
		tex.mipMap = mips ? Linear : None;
		tex.filter = Linear;
		if (repeat)
			tex.wrap = Repeat;
		function upload() {
			var pixels = image.getPixels(srgb ? RGBA : h3d.mat.Texture.nativeFormat);
			if (srgb)
				pixels.convert(SRGB_ALPHA);
			tex.uploadPixels(pixels);
			pixels.dispose();
		}
		upload();
		tex.realloc = upload;
		return tex;
	}
}
