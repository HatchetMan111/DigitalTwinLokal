## Headless-Selbsttest: prüft Daten, Projektion, Weltaufbau und Streaming.
## Aufruf:  godot --headless --path . --script res://scripts/selftest.gd
extends SceneTree

func _init() -> void:
	var ok: bool = true
	print("── DigitalTwinLokal Godot-Selbsttest ──")

	# 1) Datenfiles
	for f in ["village.json", "buildings.json", "roads.json", "places.json", "tiles.json"]:
		var p: String = "res://data/" + f
		var exists: bool = FileAccess.file_exists(p)
		print(("  ✔ " if exists else "  ✘ ") + f)
		ok = ok and exists

	var village: Variant = _read("res://data/village.json")
	if not (village is Dictionary):
		_finish(false)
		return
	print("  ✔ village.json gelesen")

	var tiles_data: Variant = _read("res://data/tiles.json")
	var buildings: Variant = _read("res://data/buildings.json")
	var roads: Variant = _read("res://data/roads.json")

	# 2) Projektion + Tile-Index
	var TileManager: GDScript = load("res://scripts/tile_manager.gd")
	var tm: Node = TileManager.new()
	tm.setup(village, tiles_data if tiles_data is Dictionary else {})
	var ws: Vector2 = tm.world_size()
	print("  ✔ Weltgröße: %.0f × %.0f m" % [ws.x, ws.y])
	ok = ok and ws.x > 100.0 and ws.y > 100.0

	var cols: int = int((tiles_data as Dictionary).get("cols", 0))
	var rows: int = int((tiles_data as Dictionary).get("rows", 0))
	print("  ✔ Tile-Raster: %d × %d" % [cols, rows])
	ok = ok and cols > 0 and rows > 0

	# 3) Streaming: Mitte fokussieren, Kacheln zählen
	tm.update_focus(Vector3.ZERO)
	print("  ✔ Streaming aktiv: %d Kacheln" % tm.active_count())
	ok = ok and tm.active_count() > 0
	tm.free()

	# 4) Gebäude zählen + Projektion prüfen
	var n_b: int = 0
	if buildings is Dictionary:
		n_b = (buildings.get("features", []) as Array).size()
	print("  ✔ Gebäude: %d | Straßen: %d" % [n_b, (roads as Array).size() if roads is Array else 0])
	ok = ok and n_b > 0

	# 5) Tile-Zuordnung an mehreren Positionen
	var TileManager2: GDScript = load("res://scripts/tile_manager.gd")
	var tm2: Node = TileManager2.new()
	tm2.setup(village, tiles_data if tiles_data is Dictionary else {})
	var left: int = tm2.tile_at(Vector3(-ws.x * 0.4, 0, 0))
	var right: int = tm2.tile_at(Vector3(ws.x * 0.4, 0, 0))
	print("  ✔ Tile-Zuordnung: links #%d, rechts #%d" % [left, right])
	ok = ok and left != right
	tm2.free()

	# 6) Framing: Gebäudekern muss existieren und kleiner als die Welt sein
	var Builder: GDScript = load("res://scripts/village_builder.gd")
	var vb: Node = Builder.new()
	vb.village = village
	vb.setup_projection()
	var height: Variant = _read("res://data/height.json")
	vb.build({
		"village": village,
		"height": height if height is Dictionary else {},
		"buildings": buildings if buildings is Dictionary else {},
		"roads": [], "places": [], "ground_tex": null,
	})
	var core: Rect2 = vb.building_core_bounds()
	print("  ✔ Gebäudekern: %.0f × %.0f m (Welt %.0f × %.0f)" % [
		core.size.x, core.size.y, ws.x, ws.y])
	ok = ok and core.size.x > 50.0 and core.size.y > 50.0 \
		and core.size.x <= ws.x and core.size.y <= ws.y
	vb.free()

	_finish(ok)

func _read(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	return JSON.parse_string(f.get_as_text()) if f else null

func _finish(ok: bool) -> void:
	print("── Ergebnis: " + ("OK" if ok else "FEHLER") + " ──")
	quit(0 if ok else 1)
