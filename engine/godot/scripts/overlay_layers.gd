## Overlay-Layer: Parcel, Zoning, FEMA-Flood, Crash-Daten – als GeoJSON-Polygone.
##
## Die Layers liegen als data/overlays/<name>.json vor:
##   {"name":"parcels","label":"Flurstücke","color":"#8d4a34",
##    "type":"FeatureCollection","features":[…GeoJSON…]}
##
## Godot rendert sie als flache Mesh-Polygone kurz über dem Terrain mit
## Transparenz und optionaler Schraffur.
extends Node3D
class_name OverlayLayers

const R_EARTH := 6378137.0

var _layers: Dictionary = {}      # name -> MeshInstance3D
var _visible_state: Dictionary = {}  # name -> bool

func _mx(lon: float, k: float) -> float:
	return lon * deg_to_rad(1.0) * R_EARTH * k

func _my(lat: float, k: float) -> float:
	return R_EARTH * log(tan(PI / 4.0 + lat * deg_to_rad(1.0) / 2.0)) * k

## Layer aus einer Datei laden und rendern.
func add_layer(data: Dictionary, bbox: Array, sample_height: Callable, y_offset: float) -> void:
	var name: String = str(data.get("name", "overlay"))
	var color := Color(str(data.get("color", "#8d4a34")))
	color.a = float(data.get("alpha", 0.35))
	var k: float = cos(deg_to_rad((float(bbox[1]) + float(bbox[3])) * 0.5))
	var cx: float = (_mx(float(bbox[0]), k) + _mx(float(bbox[2]), k)) * 0.5
	var cy: float = (_my(float(bbox[1]), k) + _my(float(bbox[3]), k)) * 0.5

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n_tris: int = 0

	for f in data.get("features", []):
		var geom: Dictionary = f.get("geometry", {})
		var gtype: String = str(geom.get("type", ""))
		var polys: Array = []
		if gtype == "Polygon":
			polys = [geom.get("coordinates", [])]
		elif gtype == "MultiPolygon":
			polys = geom.get("coordinates", [])
		for poly in polys:
			for ring in poly:
				if (ring as Array).size() < 3:
					continue
				var pts: Array = []
				for p in ring:
					var x: float = _mx(float(p[0]), k) - cx
					var z: float = -(_my(float(p[1]), k) - cy)
					var y: float = float(sample_height.call(x, z)) + y_offset
					pts.append(Vector3(x, y, z))
				# Fächer-Triangulierung (ausreichend für konvexe Flurstücke)
				for i in range(1, pts.size() - 1):
					st.set_color(color)
					st.add_vertex(pts[0])
					st.set_color(color)
					st.add_vertex(pts[i])
					st.set_color(color)
					st.add_vertex(pts[i + 1])
					n_tris += 1

	if n_tris == 0:
		return

	st.generate_normals()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.no_depth_test = false

	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.name = "overlay_" + name
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	_layers[name] = mi
	_visible_state[name] = true
	print("Overlay '%s': %d Dreiecke" % [name, n_tris])

func set_layer_visible(name: String, vis: bool) -> void:
	if _layers.has(name):
		(_layers[name] as MeshInstance3D).visible = vis
		_visible_state[name] = vis

func toggle(name: String) -> bool:
	var now: bool = not bool(_visible_state.get(name, true))
	set_layer_visible(name, now)
	return now

func layer_names() -> Array:
	return _layers.keys()
