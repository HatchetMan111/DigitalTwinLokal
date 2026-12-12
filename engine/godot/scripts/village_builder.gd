## Baut die Dorfwelt aus den JSON-Daten: Terrain-Mesh, Gebäude mit Dachschrägen,
## Straßenbänder, Bäume und Ortsnamen – analog zu iso.js, aber in Godot.
extends Node3D
class_name VillageBuilder

const R_EARTH := 6378137.0

signal built()

var village: Dictionary = {}
var buildings_root: Node3D
var roads_root: Node3D
var trees_root: Node3D
var labels_root: Node3D

var _k: float = 1.0
var _cx: float = 0.0
var _cy: float = 0.0
var _width: float = 1.0
var _depth: float = 1.0
var grid: Dictionary = {}

# Farbpalette – identisch zu iso.js / karte.html
const ROOF_MIX := [
	["#8b4a33", 34], ["#7d4230", 16], ["#8f8a82", 14], ["#7b776f", 12],
	["#6b4b3a", 12], ["#8f5138", 8], ["#6e7176", 4],
]
const ROAD_W := {
	"motorway": 10.0, "trunk": 9.0, "primary": 9.0, "secondary": 8.0,
	"tertiary": 7.0, "unclassified": 6.0, "residential": 6.0,
	"living_street": 5.0, "service": 4.0, "track": 3.2, "path": 1.6,
	"footway": 1.6, "cycleway": 1.8, "bridleway": 2.0, "steps": 2.4, "road": 4.0,
}
const ROAD_C := {
	"motorway": "#e7dbbd", "trunk": "#e7dbbd", "primary": "#e9dfc4",
	"secondary": "#ece2c9", "tertiary": "#eee5cf", "unclassified": "#efe6d2",
	"residential": "#f1e8d5", "living_street": "#f1e8d6", "service": "#e9dfc9",
	"track": "#d8c9a6", "path": "#cdbf9c", "footway": "#cdbf9c",
	"cycleway": "#d2c5a3", "bridleway": "#d2c5a3", "steps": "#d8ccb0", "road": "#eee5cf",
}

func _mx(lon: float) -> float:
	return lon * deg_to_rad(1.0) * R_EARTH * _k

func _my(lat: float) -> float:
	return R_EARTH * log(tan(PI / 4.0 + lat * deg_to_rad(1.0) / 2.0)) * _k

func project(lat: float, lon: float) -> Vector3:
	return Vector3(_mx(lon) - _cx, 0.0, -(_my(lat) - _cy))

func setup_projection() -> void:
	var b: Array = village.get("bbox", [0, 0, 0, 0])
	_k = cos(deg_to_rad((float(b[1]) + float(b[3])) * 0.5))
	_cx = (_mx(float(b[0])) + _mx(float(b[2]))) * 0.5
	_cy = (_my(float(b[1])) + _my(float(b[3]))) * 0.5
	_width = _mx(float(b[2])) - _mx(float(b[0]))
	_depth = _my(float(b[3])) - _my(float(b[1]))

## Höhe an einer Weltposition (bilinear aus height.json).
func sample_height(x: float, z: float) -> float:
	if grid.is_empty():
		return 0.0
	var size: int = int(grid.get("size", 0))
	if size <= 0:
		return 0.0
	var h: Array = grid.get("h", [])
	var u: float = clamp(x / _width + 0.5, 0.0, 1.0)
	var v: float = clamp(1.0 - (z / _depth + 0.5), 0.0, 1.0)
	var gi: float = u * float(size)
	var gj: float = v * float(size)
	var i: int = clampi(int(gi), 0, size - 1)
	var j: int = clampi(int(gj), 0, size - 1)
	var fx: float = gi - float(i)
	var fj: float = gj - float(j)
	var row0: Array = h[j] if j < h.size() else []
	var row1: Array = h[j + 1] if j + 1 < h.size() else row0
	if row0.is_empty() or row1.is_empty():
		return 0.0
	var a: float = float(row0[i]) * (1.0 - fx) + float(row0[mini(i + 1, size)]) * fx
	var b: float = float(row1[i]) * (1.0 - fx) + float(row1[mini(i + 1, size)]) * fx
	return a * (1.0 - fj) + b * fj

func build(data: Dictionary) -> void:
	village = data.get("village", {})
	setup_projection()
	_build_terrain(data.get("height", {}), data.get("ground_tex"))
	_build_buildings(data.get("buildings", {}))
	_build_roads(data.get("roads", []))
	_build_places(data.get("places", []))
	built.emit()

# ── Terrain ────────────────────────────────────────────────────────────────
func _build_terrain(height: Dictionary, ground_tex: Texture2D = null) -> void:
	grid = height
	var size: int = int(height.get("size", 0))
	if size <= 0:
		# flaches Gelände als Notlösung
		var plane := PlaneMesh.new()
		plane.size = Vector2(_width, _depth)
		var mi := MeshInstance3D.new()
		mi.mesh = plane
		mi.position = Vector3(0, 0, 0)
		add_child(mi)
		return

	var step_x: float = _width / float(size)
	var step_z: float = _depth / float(size)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var verts: Array = []
	var uvs: Array = []
	for j in range(size + 1):
		var row: Array = []
		var urow: Array = []
		for i in range(size + 1):
			var x: float = -_width * 0.5 + float(i) * step_x
			var z: float = -_depth * 0.5 + float(j) * step_z
			row.append(Vector3(x, sample_height(x, z), z))
			urow.append(Vector2(float(i) / float(size), float(j) / float(size)))
		verts.append(row)
		uvs.append(urow)

	for j in range(size):
		for i in range(size):
			var a: Vector3 = verts[j][i]
			var b: Vector3 = verts[j][i + 1]
			var c: Vector3 = verts[j + 1][i + 1]
			var d: Vector3 = verts[j + 1][i]
			# zwei Dreiecke, Normale nach oben – mit UVs für das Bodenbild
			st.set_uv(uvs[j][i]); st.add_vertex(a)
			st.set_uv(uvs[j][i + 1]); st.add_vertex(b)
			st.set_uv(uvs[j + 1][i + 1]); st.add_vertex(c)
			st.set_uv(uvs[j][i]); st.add_vertex(a)
			st.set_uv(uvs[j + 1][i + 1]); st.add_vertex(c)
			st.set_uv(uvs[j + 1][i]); st.add_vertex(d)

	st.generate_normals()
	var mesh: ArrayMesh = st.commit()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.name = "terrain"
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Terrain: Leicht glänzend für nasse Optik, Textur kommt durch Beleuchtung
	var mat := StandardMaterial3D.new()
	if ground_tex != null:
		mat.albedo_texture = ground_tex
	else:
		mat.albedo_color = Color("#dfe3d0")
	mat.roughness = 0.85
	mat.metallic = 0.02
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	add_child(mi)

func _min_height(height: Dictionary) -> float:
	var h: Array = height.get("h", [])
	var mn: float = 1e18
	for row in h:
		for v in row:
			mn = min(mn, float(v))
	return 0.0 if mn == 1e18 else mn

# ── Gebäude ────────────────────────────────────────────────────────────────
func _roof_color(seed_str: String) -> Color:
	var h: int = _hash(seed_str) % 100
	for entry in ROOF_MIX:
		var weight: int = int(entry[1])
		if h < weight:
			return Color(entry[0])
		h -= weight
	return Color(ROOF_MIX[0][0])

func _hash(s: String) -> int:
	var h: int = 2166136261
	for i in range(s.length()):
		h = h ^ s.unicode_at(i)
		h = int((h * 16777619) & 0xFFFFFFFF)
	return h

var _building_count: int = 0

func building_count() -> int:
	return _building_count

## Gesamt-AABB aller Gebäude (Weltkoordinaten).
func building_bounds() -> AABB:
	var bb := AABB()
	if buildings_root == null:
		return bb
	var first := true
	for c in buildings_root.get_children():
		if c is MeshInstance3D:
			var a: AABB = (c as MeshInstance3D).get_aabb()
			if first:
				bb = a
				first = false
			else:
				bb = bb.merge(a)
	return bb

## Robuste Kern-Ausdehnung der Gebäude (XZ als Rect2): 8.–92. Perzentil der
## Gebäude-Mittelpunkte, plus Randpuffer. Einzelne Außenhöfe/Rechenfehler
## blähen das Framing nicht auf – der sichtbare Ort füllt das Bild.
func building_core_bounds() -> Rect2:
	if buildings_root == null or buildings_root.get_child_count() == 0:
		return Rect2()
	var xs: Array = []
	var zs: Array = []
	for c in buildings_root.get_children():
		if c is MeshInstance3D:
			var ctr: Vector3 = (c as MeshInstance3D).get_aabb().get_center()
			xs.append(ctr.x)
			zs.append(ctr.z)
	if xs.is_empty():
		return Rect2()
	xs.sort()
	zs.sort()
	var lo: int = mini(int(xs.size() * 0.08), xs.size() - 1)
	var hi_x: int = maxi(int(xs.size() * 0.92), lo)
	var hi_z: int = maxi(int(zs.size() * 0.92), lo)
	var x0: float = float(xs[lo])
	var x1: float = float(xs[hi_x])
	var z0: float = float(zs[lo])
	var z1: float = float(zs[hi_z])
	# Puffer: halbe typische Hausgröße + 5 % der Ausdehnung
	var pad_x: float = (x1 - x0) * 0.05 + 12.0
	var pad_z: float = (z1 - z0) * 0.05 + 12.0
	return Rect2(Vector2(x0 - pad_x, z0 - pad_z),
		Vector2(max(x1 - x0 + pad_x * 2.0, 1.0), max(z1 - z0 + pad_z * 2.0, 1.0)))

func _build_buildings(fc: Dictionary) -> void:
	buildings_root = Node3D.new()
	buildings_root.name = "buildings"
	add_child(buildings_root)
	var features: Array = fc.get("features", [])
	_building_count = features.size()
	for f in features:
		var geom: Dictionary = f.get("geometry", {})
		var coords: Array = geom.get("coordinates", [])
		if coords.is_empty():
			continue
		var ring: Array = coords[0]
		if ring.size() < 3:
			continue
		var props: Dictionary = f.get("properties", {})
		var pts: Array = []
		for p in ring:
			pts.append(project(float(p[1]), float(p[0])))
		if pts.size() >= 2 and pts[0].is_equal_approx(pts[-1]):
			pts.pop_back()
		if pts.size() < 3:
			continue
		_make_house(pts, props)

func _make_house(pts: Array, props: Dictionary) -> void:
	# Wandhöhe + Dachneigung grob aus Gebäudetyp/Fläche (leicht überhöht,
	# damit die Häuser im Kartenmaßstab als 3D-Körper lesbar bleiben)
	var area: float = _poly_area(pts)
	var wall_h: float = clamp(sqrt(max(area, 20.0)) * 0.42, 3.0, 14.0)
	var roof_h: float = clamp(wall_h * 0.62, 1.2, 7.0)
	var roof_col := _roof_color(str(props.get("osm_id", "0")))
	var wall_col := Color("#f0e6d2")

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Terrain-Dreiecke interpolieren linear, sample_height bilinear – ohne
	# diesen Versatz versinken Gebäude in 16-m-Zellen des Höhenrasters.
	const LIFT := 1.2
	# Wandflächen
	for i in range(pts.size()):
		var p: Vector3 = pts[i]
		var q: Vector3 = pts[(i + 1) % pts.size()]
		var base_p: float = sample_height(p.x, p.z) + LIFT
		var base_q: float = sample_height(q.x, q.z) + LIFT
		var a := Vector3(p.x, base_p, p.z)
		var b := Vector3(q.x, base_q, q.z)
		var c := Vector3(q.x, base_q + wall_h, q.z)
		var d := Vector3(p.x, base_p + wall_h, p.z)
		_add_quad(st, a, b, c, d, wall_col)

	# Dach: First in der längeren Achse
	var c0: Vector3 = _centroid(pts)
	var max_dist: float = 0.0
	var axis: Vector3 = Vector3.RIGHT
	for i in range(pts.size()):
		var d: Vector3 = pts[(i + 1) % pts.size()] - pts[i]
		if d.length() > max_dist:
			max_dist = d.length()
			axis = d.normalized()
	var ortho := Vector3(-axis.z, 0.0, axis.x)

	var ridge: Array = []
	for p in pts:
		var rel: Vector3 = p - c0
		var along: float = rel.dot(ortho)
		ridge.append(Vector3(p.x - ortho.x * along, 0, p.z - ortho.z * along))
	# Dachflächen je Seite
	for i in range(pts.size()):
		var p: Vector3 = pts[i]
		var q: Vector3 = pts[(i + 1) % pts.size()]
		var rp: Vector3 = ridge[i]
		var rq: Vector3 = ridge[(i + 1) % pts.size()]
		var yp: float = sample_height(p.x, p.z) + LIFT + wall_h
		var yq: float = sample_height(q.x, q.z) + LIFT + wall_h
		var yrp: float = sample_height(rp.x, rp.z) + LIFT + wall_h + roof_h
		var yrq: float = sample_height(rq.x, rq.z) + LIFT + wall_h + roof_h
		_add_quad(st, Vector3(p.x, yp, p.z), Vector3(q.x, yq, q.z),
			Vector3(rq.x, yrq, rq.z), Vector3(rp.x, yrp, rp.z), roof_col)
		# Rückseite
		_add_quad(st, Vector3(rp.x, yrp, rp.z), Vector3(rq.x, yrq, rq.z),
			Vector3(q.x, yq, q.z), Vector3(p.x, yp, p.z), roof_col.darkened(0.12))

	st.generate_normals()
	var mesh: ArrayMesh = st.commit()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var bmat := StandardMaterial3D.new()
	bmat.vertex_color_use_as_albedo = true
	bmat.roughness = 1.0
	bmat.metallic = 0.0
	bmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = bmat
	buildings_root.add_child(mi)

func _add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	st.set_color(col)
	st.add_vertex(a); st.set_color(col); st.add_vertex(b); st.set_color(col); st.add_vertex(c)
	st.set_color(col); st.add_vertex(a); st.set_color(col); st.add_vertex(c); st.set_color(col); st.add_vertex(d)

func _centroid(pts: Array) -> Vector3:
	var c := Vector3.ZERO
	for p in pts:
		c += p
	return c / float(pts.size())

func _poly_area(pts: Array) -> float:
	var a: float = 0.0
	for i in range(pts.size()):
		var p: Vector3 = pts[i]
		var q: Vector3 = pts[(i + 1) % pts.size()]
		a += p.x * q.z - q.x * p.z
	return abs(a) * 0.5

# ── Straßen ────────────────────────────────────────────────────────────────
func _build_roads(roads: Array) -> void:
	roads_root = Node3D.new()
	roads_root.name = "roads"
	add_child(roads_root)
	for rd in roads:
		var pts: Array = rd.get("p", [])
		if pts.size() < 2:
			continue
		var t: String = str(rd.get("t", "road"))
		var w: float = float(ROAD_W.get(t, 3.0))
		var col := Color(ROAD_C.get(t, ROAD_C["road"]))
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in range(pts.size() - 1):
			var p: Vector3 = project(float(pts[i][0]), float(pts[i][1]))
			var q: Vector3 = project(float(pts[i + 1][0]), float(pts[i + 1][1]))
			var dir: Vector3 = (q - p)
			if dir.length() < 0.01:
				continue
			dir = dir.normalized()
			var nrm := Vector3(-dir.z, 0.0, dir.x) * (w * 0.5)
			var yp: float = sample_height(p.x, p.z) + 0.6
			var yq: float = sample_height(q.x, q.z) + 0.6
			var a := Vector3(p.x + nrm.x, yp, p.z + nrm.z)
			var b := Vector3(p.x - nrm.x, yp, p.z - nrm.z)
			var c := Vector3(q.x - nrm.x, yq, q.z - nrm.z)
			var d := Vector3(q.x + nrm.x, yq, q.z + nrm.z)
			_add_quad(st, a, b, c, d, col)
		st.generate_normals()
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var rmat := StandardMaterial3D.new()
		rmat.vertex_color_use_as_albedo = true
		rmat.roughness = 1.0
		mi.material_override = rmat
		roads_root.add_child(mi)

# ── Ortsnamen ──────────────────────────────────────────────────────────────
func _build_places(places: Array) -> void:
	labels_root = Node3D.new()
	labels_root.name = "labels"
	add_child(labels_root)
	for pl in places:
		var pos: Vector3 = project(float(pl.get("lat", 0)), float(pl.get("lon", 0)))
		var lbl := Label3D.new()
		lbl.text = str(pl.get("name", ""))
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.no_depth_test = true
		lbl.font_size = 96
		lbl.outline_size = 18
		lbl.modulate = Color("#241f18")
		lbl.outline_modulate = Color(1.0, 0.988, 0.957, 0.78)
		lbl.pixel_size = 0.02
		lbl.position = pos + Vector3(0, 60.0, 0)
		labels_root.add_child(lbl)
