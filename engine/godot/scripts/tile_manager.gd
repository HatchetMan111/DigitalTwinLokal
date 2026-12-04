## Tile-Manager: lädt Dorf-Kacheln beim Fliegen nach und gibt entfernte frei.
##
## Prinzip: Die Welt wird in ein Raster (tiles.json) geteilt. Jede Kachel hat
## eine Bbox und Zähler. Der Manager hält einen Ring aktiver Kacheln um die
## Kameraposition (Radius in Kacheln) und baut sie asynchron auf.
extends Node
class_name TileManager

const R_EARTH := 6378137.0
const LOAD_RADIUS := 2   # Kacheln um die Kamera, die geladen bleiben
const MAX_PER_FRAME := 4 # gleichzeitige Builder (pro Frame begrenzt)

signal tile_loaded(tile: Dictionary)
signal tile_unloaded(tile_id: int)

var village: Dictionary = {}
var tiles: Array = []
var cols: int = 0
var rows: int = 0

var _active: Dictionary = {}   # id -> true
var _queue: Array = []
var _k: float = 1.0            # cos(mittlere Breite)
var _cx: float = 0.0
var _cy: float = 0.0
var _width: float = 1.0
var _height: float = 1.0

func setup(village_data: Dictionary, tiles_data: Dictionary) -> void:
	village = village_data
	tiles = tiles_data.get("tiles", [])
	cols = int(tiles_data.get("cols", 0))
	rows = int(tiles_data.get("rows", 0))
	_build_projection()

## Web-Mercator-Tangentenprojektion – identisch zu iso.js/karte.html.
func _mx(lon: float) -> float:
	return lon * deg_to_rad(1.0) * R_EARTH * _k

func _my(lat: float) -> float:
	return R_EARTH * log(tan(PI / 4.0 + lat * deg_to_rad(1.0) / 2.0)) * _k

func _build_projection() -> void:
	var b: Array = village.get("bbox", [0, 0, 0, 0])
	_k = cos(deg_to_rad((float(b[1]) + float(b[3])) * 0.5))
	_cx = (_mx(float(b[0])) + _mx(float(b[2]))) * 0.5
	_cy = (_my(float(b[1])) + _my(float(b[3]))) * 0.5
	_width = max(_mx(float(b[2])) - _mx(float(b[0])), 1.0)
	_height = max(_my(float(b[3])) - _my(float(b[1])), 1.0)

## Geo-Koordinate → Weltmeter (x nach Osten, z nach Süden, y Höhe).
func project(lat: float, lon: float) -> Vector3:
	return Vector3(_mx(lon) - _cx, 0.0, -(_my(lat) - _cy))

func world_size() -> Vector2:
	return Vector2(_width, _height)

## Kachel unter einer Weltposition finden (0..tiles-1).
func tile_at(pos: Vector3) -> int:
	if cols <= 0 or tiles.is_empty():
		return 0
	var fx: float = clamp((pos.x + _width * 0.5) / _width, 0.0, 0.999)
	var fz: float = clamp((pos.z + _height * 0.5) / _height, 0.0, 0.999)
	var col: int = int(fx * float(cols))
	var row: int = int(fz * float(rows))
	return clampi(row * cols + col, 0, tiles.size() - 1)

## Kacheln im Umkreis laden / außerhalb freigeben (pro Kamera-Update aufrufen).
func update_focus(pos: Vector3) -> void:
	if tiles.is_empty():
		return
	var center: int = tile_at(pos)
	var center_row: int = center / cols
	var center_col: int = center % cols

	var want: Dictionary = {}
	for dr in range(-LOAD_RADIUS, LOAD_RADIUS + 1):
		for dc in range(-LOAD_RADIUS, LOAD_RADIUS + 1):
			var r: int = center_row + dr
			var c: int = center_col + dc
			if r < 0 or c < 0 or r >= rows or c >= cols:
				continue
			want[r * cols + c] = true

	for id in _active.keys():
		if not want.has(id):
			_active.erase(id)
			tile_unloaded.emit(int(id))

	for id in want.keys():
		if not _active.has(id):
			_active[id] = true
			_queue.append(int(id))

	var budget: int = MAX_PER_FRAME
	while budget > 0 and not _queue.is_empty():
		var id: int = _queue.pop_front()
		tile_loaded.emit(tiles[id])
		budget -= 1

func active_count() -> int:
	return _active.size()
