package qenomj.render;

import h3d.col.Point;
import h3d.prim.Polygon;
import h3d.prim.UV;
import qenesis.scene3d.obj.ObjParser;
import qenesis.scene3d.obj.ObjPolygon;

/**
	Loads the game's Wavefront OBJ meshes (models/*.obj, which the Godot prototype imported
	through Godot's OBJ importer) as unindexed `h3d.prim.Polygon`s in Heaps space.

	Parsing and polygon building are the SDK's runtime OBJ module `qenesis.scene3d.obj`
	(engine commit 45888231 moved the parser out of the mesh editor, issue P7):
	`ObjParser.parse` reads the `v`, `vt`, `vn` and `f` records (faces fan-triangulated,
	negative indices supported, V flipped `1 - v` from OBJ's bottom-left origin to the
	Heaps/Godot top-left one) and `ObjPolygon.build` keeps the file's normals and UVs per
	corner, in file axes and winding. On top of that this class applies the game's conversion:

	- positions and normals are converted from Godot to Heaps with `GodotSpace`:
	  `(x, y, z) -> (-x, -z, y)`. That mapping is a reflection, so every triangle is emitted
	  with reversed corner order: the OBJ files are counter-clockwise outward (checked for
	  every face of the shipped models: the fan winding agrees with the `vn` normals) and so
	  are the output triangles, which is what Heaps' back-face culling expects (like
	  `h3d.prim.Cube`);
	- one output vertex per triangle corner (no welding), so UV seams and split normals stay
	  and the tangents (`Polygon.addTangents`) see each triangle on its own. `ObjPolygon.build`
	  shares identical corners through an index, which is expanded here.

	Every face of the shipped models has `vt` and `vn`. A corner without `vn` would get the
	SDK's smooth normal; a file without any `vt` gets UV (0, 0) everywhere.
**/
class ObjLoader {
	/**
		Parses OBJ text into an unindexed Polygon with normals and uvs (V flipped by ObjParser),
		converting Godot Y-up to Heaps Z-up. Deviation from the contract text: the conversion is
		GodotSpace's (-x, -z, y), not (x, -z, y) (see GodotSpace for why), and the winding is
		reversed to match. The OBJ coordinates are treated as Godot coordinates; place the
		resulting mesh with a node transform (e.g. Room_lite's offset). Throws when the text
		holds no valid triangle.
	**/
	public static function load(objText:String):Polygon {
		var built = ObjPolygon.build(ObjParser.parse(objText));
		if (built == null)
			throw "ObjLoader: no valid triangle in the OBJ text";
		var idx = built.idx;
		var count = idx != null ? idx.length : built.points.length;
		var outPoints:Array<Point> = [];
		var outNormals:Array<Point> = [];
		var outUvs:Array<UV> = [];
		var tri = 0;
		while (tri + 2 < count) {
			for (k in [0, 2, 1]) {
				var v = idx != null ? idx[tri + k] : tri + k;
				outPoints.push(toHeaps(built.points[v]));
				outNormals.push(toHeaps(built.normals[v]));
				outUvs.push(built.uvs != null ? built.uvs[v].clone() : new UV(0, 0));
			}
			tri += 3;
		}
		var poly = new Polygon(outPoints);
		poly.normals = outNormals;
		poly.uvs = outUvs;
		return poly;
	}

	/**
		Rotates every point and normal of `poly` in place by +90 degrees about the X axis:
		`(x, y, z) -> (x, -z, y)` (a proper rotation; winding kept). Used by BoardView for the tile models, whose Godot node
		("visual" in entities/tile_orig.tscn) adds a -90 degree X rotation on top of the mesh.
	**/
	public static function rotateXPlus90(poly:Polygon):Void {
		for (p in poly.points) {
			var y = p.y;
			p.y = -p.z;
			p.z = y;
		}
		if (poly.normals != null)
			for (n in poly.normals) {
				var y = n.y;
				n.y = -n.z;
				n.z = y;
			}
	}

	/** A Godot point/vector as a new Heaps point (GodotSpace mapping). */
	static inline function toHeaps(p:Point):Point {
		return GodotSpace.toHeaps(p.x, p.y, p.z);
	}
}
