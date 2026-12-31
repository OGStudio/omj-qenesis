package qenomj.ui;

/**
	A solid text outline (Godot `outline_size` / `font_outline_color` on a Label) that is
	rendered at the label's on-screen resolution.

	`h2d.filter.Outline` draws its object into an offscreen texture at the object's *local*
	resolution (`Filter.resolutionScale` 1, `useScreenResolution` false by default; see
	heaps h2d/Object.hx `drawFilters` and the class doc of h2d/filter/Filter.hx). The UI
	is authored in 1920×1080 design units and the `UIContext` root is scaled by `uiScale`,
	so above 1080p (uiScale > 1) the titles were rasterised at 1× and magnified bilinearly,
	which blurred them.

	This filter reads the object's absolute scale every frame in `sync` (which
	`drawFilters` calls before it reads `resolutionScale`) and renders at that scale times
	the scene's viewport scale, so the text and its outline are drawn 1:1 with the screen
	pixels at any window size, including resizes and the dialogs' swing (rotation keeps the
	matrix's column lengths). The outline width given in design units is converted to target
	texels (`h3d.pass.Outline.size` is in texels of the filter texture) so it keeps Godot's
	width relative to the text.
**/
class ScaledOutline extends h2d.filter.Outline {
	/** Outline width in the object's local (design) units, e.g. Godot `outline_size` 3. **/
	public var designSize(default, null):Float;

	/**
		@param size outline width in design pixels (Godot `outline_size`).
		@param color RGB outline colour.
		@param quality sample count factor of `h3d.pass.Outline` (kept constant: the sample
		count is a shader constant, so changing it per frame would compile new variants).
	**/
	public function new(size:Float, color:Int, quality:Float = 0.5) {
		super(size, color, quality, true);
		designSize = size;
		useScreenResolution = true;
	}

	/** Updates the outline thickness for the object's render scale. */
	override function sync(ctx:h2d.RenderContext, s:h2d.Object):Void {
		var scale = absoluteScale(s);
		if (resolutionScale != scale)
			resolutionScale = scale;
		var viewport = ctx.scene != null ? ctx.scene.viewportScaleX : 1.0;
		var texels = designSize * scale * viewport;
		if (size != texels)
			size = texels;
		super.sync(ctx, s);
	}

	/**
		The larger column length of `s`'s absolute 2D matrix (uniform UI scale, unaffected by
		rotation); 1 when the matrix is degenerate.
	**/
	static function absoluteScale(s:h2d.Object):Float {
		var a:Float, b:Float, c:Float, d:Float;
		@:privateAccess {
			a = s.matA;
			b = s.matB;
			c = s.matC;
			d = s.matD;
		}
		var sx = Math.sqrt(a * a + b * b);
		var sy = Math.sqrt(c * c + d * d);
		var k = Math.max(sx, sy);
		return (k > 1e-4 && Math.isFinite(k)) ? k : 1.0;
	}
}
