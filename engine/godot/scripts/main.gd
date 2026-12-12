## Hauptszene: lädt die JSON-Daten (village/buildings/roads/places/height),
## baut die Welt, verbindet Kamera + Tile-Streaming und zeigt das HUD.
##
## Datenquelle: res://data/ (per tools/export_engine_data.py erzeugt).
## Alternativ: --data-dir /pfad/ als Kommandozeilen-Argument beim Start.
extends Node3D

const TileManagerScript := preload("res://scripts/tile_manager.gd")
const VillageBuilderScript := preload("res://scripts/village_builder.gd")
const IsoCameraScript := preload("res://scripts/iso_camera.gd")
const OverlayLayersScript := preload("res://scripts/overlay_layers.gd")

const R_EARTH := 6378137.0

var data_dir: String = "res://data/"
var builder: Node3D
var cam_rig: Node3D
var tile_manager: Node
var overlays: Node3D
var hud: CanvasLayer
var village: Dictionary = {}
var _radius_for_hud: float = 0.0
var _tex_ok: bool = false

func _ready() -> void:
	_parse_args()
	_setup_environment()

	cam_rig = IsoCameraScript.new()
	cam_rig.name = "iso_camera"
	add_child(cam_rig)

	tile_manager = TileManagerScript.new()
	tile_manager.name = "tile_manager"
	add_child(tile_manager)

	builder = VillageBuilderScript.new()
	builder.name = "village_builder"
	add_child(builder)

	overlays = OverlayLayersScript.new()
	overlays.name = "overlays"
	add_child(overlays)

	_build_hud()
	_load_world()

func _parse_args() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--data-dir="):
			data_dir = arg.split("=")[1]
			if not data_dir.ends_with("/"):
				data_dir += "/"

func _setup_environment() -> void:
	var we := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("#eee7d7")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("#f2efe6")
	e.ambient_light_energy = 0.38
	# Wie im Original-Atlas: ACES-Tonemapping – sonst clippen Sonne+Ambient zu Weiß
	e.tonemap_mode = Environment.TONE_MAPPER_ACES
	e.tonemap_exposure = 0.62
	we.environment = e
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.light_color = Color("#fff1d6")
	sun.light_energy = 0.55
	sun.shadow_enabled = true
	sun.rotation_degrees = Vector3(-58.0, -42.0, 0.0)
	sun.directional_shadow_max_distance = 5000.0
	add_child(sun)

func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		push_warning("Datei fehlt: " + path)
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("Kann nicht öffnen: " + path)
		return null
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if parsed == null:
		push_error("JSON ungültig: " + path)
	return parsed

func _read_array(path: String) -> Array:
	var v: Variant = _read_json(path)
	return v if v is Array else []

## Weltmeter-Größe aus der Bbox (identisch zu iso.js).
func _world_size(bbox: Array) -> Vector2:
	var k: float = cos(deg_to_rad((float(bbox[1]) + float(bbox[3])) * 0.5))
	var mx_w: float = float(bbox[0]) * deg_to_rad(1.0) * R_EARTH * k
	var mx_e: float = float(bbox[2]) * deg_to_rad(1.0) * R_EARTH * k
	var my_s: float = R_EARTH * log(tan(PI / 4.0 + float(bbox[1]) * deg_to_rad(1.0) / 2.0)) * k
	var my_n: float = R_EARTH * log(tan(PI / 4.0 + float(bbox[3]) * deg_to_rad(1.0) / 2.0)) * k
	return Vector2(max(mx_e - mx_w, 1.0), max(my_n - my_s, 1.0))

func _load_world() -> void:
	var v: Variant = _read_json(data_dir + "village.json")
	if not (v is Dictionary) or v.is_empty():
		_show_error("village.json fehlt – tools/export_engine_data.py ausführen")
		return
	village = v

	var tiles_data: Variant = _read_json(data_dir + "tiles.json")
	if not (tiles_data is Dictionary):
		tiles_data = {"tiles": [], "cols": 0, "rows": 0}

	var height: Variant = _read_json(data_dir + "height.json")
	if height == null:
		height = _read_json(data_dir + "scene/height.json")

	# Echte Satellitendaten (ortho.jpg) als Boden – Fallback: gemaltes ground.jpg
	var ground_tex := _load_texture(data_dir + "ortho.jpg")
	if ground_tex == null:
		ground_tex = _load_texture(data_dir + "scene/ortho.jpg")
	if ground_tex == null:
		ground_tex = _load_texture(data_dir + "ground.jpg")
	if ground_tex == null:
		ground_tex = _load_texture(data_dir + "scene/ground.jpg")
	_tex_ok = ground_tex != null
	print("DIAGNOSE: Bodentextur geladen: ", _tex_ok, " | ", ground_tex)

	var buildings: Variant = _read_json(data_dir + "buildings.json")
	var roads: Array = _read_array(data_dir + "roads.json")
	var places: Array = _read_array(data_dir + "places.json")

	var bbox: Array = village.get("bbox", [0, 0, 0, 0])
	var ws: Vector2 = _world_size(bbox)

	builder.build({
		"village": village,
		"height": height if height is Dictionary else {},
		"buildings": buildings if buildings is Dictionary else {},
		"roads": roads,
		"places": places,
		"ground_tex": ground_tex,
	})

	# Kamera-Framing: Der Gebäudekern füllt das Bild (wie in der Referenzkarte),
	# statt die ganze Welt (2,5 km) klein zu zeigen. Fallback: meta.focus.
	cam_rig.setup(ws, 0.0)
	var core: Rect2 = builder.building_core_bounds()
	if core.size.x > 0.0 and core.size.y > 0.0:
		var center: Vector2 = core.get_center()
		cam_rig.fit_bounds(Vector3(center.x, 0.0, center.y), core.size, 1.0)
		_radius_for_hud = max(core.size.x, core.size.y) * 0.5
		print("Framing: Gebäudekern %.0f × %.0f m bei (%.0f, %.0f)" % [
			core.size.x, core.size.y, center.x, center.y])
	else:
		var focus: Variant = village.get("focus", null)
		if focus is Dictionary:
			var fp: Vector3 = builder.project(float(focus.get("lat", 0)), float(focus.get("lon", 0)))
			_radius_for_hud = float(focus.get("radius", 0.0))
			cam_rig.setup(ws, _radius_for_hud)
			cam_rig.focus_point(fp)
	cam_rig.set_ground_height(builder.sample_height(cam_rig.target.x, cam_rig.target.z))

	_load_overlays(bbox)

	tile_manager.setup(village, tiles_data)
	if not (tiles_data.get("tiles", []) as Array).is_empty():
		tile_manager.update_focus(cam_rig.target)

	_update_hud(buildings, roads)

func _load_texture(path: String) -> Texture2D:
	# Für den Export muss die Textur als Resource importiert geladen werden –
	# Image.load() würde im Web-Build fehlschlagen.
	if FileAccess.file_exists(path) or ResourceLoader.exists(path):
		var res: Resource = ResourceLoader.load(path)
		if res is Texture2D:
			return res
	return null

func _process(delta: float) -> void:
	if cam_rig and tile_manager:
		tile_manager.update_focus(cam_rig.target)
		_update_stats()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).keycode == KEY_ESCAPE:
			get_tree().quit()

## Overlay-Layer aus data/overlays/*.json laden (Parcel/Zoning/FEMA/Crash …).
func _load_overlays(bbox: Array) -> void:
	var dir := DirAccess.open(data_dir + "overlays/")
	if dir == null:
		return
	dir.list_dir_begin()
	var fname: String = dir.get_next()
	var loaded: int = 0
	while fname != "":
		if fname.ends_with(".json"):
			var data: Variant = _read_json(data_dir + "overlays/" + fname)
			if data is Dictionary:
				overlays.add_layer(data, bbox, Callable(builder, "sample_height"), 0.9)
				loaded += 1
		fname = dir.get_next()
	dir.list_dir_end()
	if loaded > 0:
		print("Overlays geladen: %d Layer" % loaded)

# ── HUD ────────────────────────────────────────────────────────────────────
func _build_hud() -> void:
	hud = CanvasLayer.new()
	hud.name = "hud"
	add_child(hud)

	var panel := PanelContainer.new()
	panel.name = "card"
	panel.position = Vector2(16, 14)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(1.0, 0.996, 0.96, 0.88)
	style.corner_radius_top_left = 10
	style.corner_radius_top_right = 10
	style.corner_radius_bottom_left = 10
	style.corner_radius_bottom_right = 10
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", style)
	hud.add_child(panel)

	var vb := VBoxContainer.new()
	vb.name = "vbox"
	panel.add_child(vb)

	var eyebrow := Label.new()
	eyebrow.name = "eyebrow"
	eyebrow.text = "ISOMETRISCHE KARTE"
	eyebrow.add_theme_font_size_override("font_size", 11)
	eyebrow.modulate = Color(0.24, 0.20, 0.14, 0.62)
	vb.add_child(eyebrow)

	var title := Label.new()
	title.name = "title"
	title.text = "Dorf"
	title.add_theme_font_size_override("font_size", 26)
	vb.add_child(title)

	var sub := Label.new()
	sub.name = "sub"
	sub.add_theme_font_size_override("font_size", 13)
	sub.modulate = Color(0.24, 0.20, 0.14, 0.72)
	vb.add_child(sub)

	var hint := Label.new()
	hint.name = "hint"
	hint.text = "Ziehen = verschieben · Scrollen = zoomen · Q/E = drehen · WASD = fliegen"
	hint.add_theme_font_size_override("font_size", 11)
	hint.modulate = Color(0.24, 0.20, 0.14, 0.5)
	hud.add_child(hint)

	var attr := Label.new()
	attr.name = "attr"
	attr.add_theme_font_size_override("font_size", 10)
	attr.modulate = Color(0.24, 0.20, 0.14, 0.55)
	hud.add_child(attr)

	var stats := Label.new()
	stats.name = "stats"
	stats.add_theme_font_size_override("font_size", 10)
	stats.modulate = Color(0.24, 0.20, 0.14, 0.45)
	hud.add_child(stats)

func _update_hud(buildings: Variant, roads: Array) -> void:
	if hud == null:
		return
	var title: Label = hud.get_node_or_null("card/vbox/title")
	var sub: Label = hud.get_node_or_null("card/vbox/sub")
	var eyebrow: Label = hud.get_node_or_null("card/vbox/eyebrow")
	var attr: Label = hud.get_node_or_null("attr")
	if title:
		title.text = str(village.get("title", "Dorfkarte"))
	if sub:
		sub.text = str(village.get("subtitle", ""))
	if eyebrow:
		eyebrow.text = str(village.get("eyebrow", "Isometrische Karte")).to_upper()
	if attr:
		attr.text = str(village.get("attribution", ""))
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var hint: Label = hud.get_node_or_null("hint")
	var stats: Label = hud.get_node_or_null("stats")
	if hint:
		hint.position = Vector2(16, vp.y - 52)
	if attr:
		attr.position = Vector2(16, vp.y - 30)
	if stats:
		stats.position = Vector2(vp.x - 320, 16)

func _update_stats() -> void:
	if hud == null:
		return
	var stats: Label = hud.get_node_or_null("stats")
	if stats == null:
		return
	var n_b: int = 0
	if builder and builder.has_method("building_count"):
		n_b = builder.building_count()
	stats.text = "%d Gebäude · %d Kacheln · Zoom %.1f · Tex:%s · R:%.0fm" % [
		n_b, tile_manager.active_count(), cam_rig.zoom if cam_rig else 0.0,
		"ja" if _tex_ok else "NEIN", _radius_for_hud
	]

func _show_error(msg: String) -> void:
	push_error(msg)
	var lbl := Label.new()
	lbl.text = msg
	lbl.add_theme_font_size_override("font_size", 18)
	lbl.position = Vector2(40, 140)
	add_child(lbl)
