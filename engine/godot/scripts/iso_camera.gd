## Isometrische Kamera mit fester Blickrichtung – wie in iso.js, aber mit
## optionaler Rotation (Q/E) und echtem Streaming-Fokus.
##
## Steuerung:  WASD/Pfeile = verschieben, Scroll = zoomen,
##             Q/E = um 90° drehen, Shift = schneller verschieben.
extends Node3D
class_name IsoCamera

const BASE_H := 3000.0     # halbe sichtbare Höhe bei zoom = 1 (Weltmeter)
const MAP_PAD := 420.0
const MIN_ZOOM := 0.75
const MAX_ZOOM := 55.0
const AZ := 0.6124
const EL := 0.58   # ~33° wie im Original (0.5); Wände bleiben sichtbar, Hügel verdecken nicht

var camera: Camera3D
var target: Vector3 = Vector3.ZERO
var zoom: float = 4.0
var rotation_steps: int = 0

var _dragging := false
var _last_mouse := Vector2.ZERO
var _world_size: Vector2 = Vector2(3000, 3000)

signal focus_changed(pos: Vector3)

func _ready() -> void:
	get_viewport().size_changed.connect(_apply)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.far = 20000.0
	camera.current = true          # sonst rendert Godot mit keiner Kamera
	add_child(camera)
	_apply()

var focus_radius: float = 0.0   # aus meta.json, 0 = Gesamtansicht
var _ground_y: float = 0.0
var _fit_size_xz: Vector2 = Vector2.ZERO   # >0: aktiv geframtes Rechteck (Weltmeter)
var _fit_fill: float = 0.84                # Anteil der Bildhöhe, den das Rechteck füllt

func setup(world_size: Vector2, radius: float = 0.0) -> void:
	_world_size = world_size
	focus_radius = radius
	reset()

func reset() -> void:
	target = Vector3.ZERO
	_fit_size_xz = Vector2.ZERO
	# Formel 1:1 aus iso.js:
	#   zoom = min(BASE_H * aspect / (hw*1.35), BASE_H / (hd*1.35))
	# BASE_H ist dort die sichtbare Höhe bei zoom=1 (nicht die halbe!).
	# Fokus: Radius (wie meta.focus.radius); sonst halbe Welthöhe
	var hd: float = focus_radius if focus_radius > 0.0 \
		else max(_world_size.y * 0.5, 1.0)
	hd = max(hd, 1.0)
	var aspect: float = 1.0
	var vp: Vector2 = get_viewport().get_visible_rect().size
	if vp.y > 0.0:
		aspect = vp.x / vp.y
	var hw: float = hd * max(aspect, 0.1)
	var z: float = min(BASE_H * aspect / (hw * 1.35), BASE_H / (hd * 1.35))
	zoom = clamp(z, MIN_ZOOM, MAX_ZOOM)
	rotation_steps = 0
	_apply()

func zoom_by(factor: float) -> void:
	_fit_size_xz = Vector2.ZERO   # manuelles Zoomen beendet das Auto-Framing
	zoom = clamp(zoom * factor, MIN_ZOOM, MAX_ZOOM)
	_apply()

## Rechteck (Mitte + Größe in XZ, Weltmeter) bildfüllend framen.
## Die projizierte Fläche wird exakt gegen die Viewport-Größe gerechnet:
##   Breite  = dx*|cos(AZ)| + dz*|sin(AZ)|
##   Höhe    = sin(EL) * (dx*|sin(AZ)| + dz*|cos(AZ)|)
## Sichtbare Höhe = max(proj_h/fill, proj_w/(1.35*aspect)) – höhen-getrieben,
## damit der Ortskern das Bild randlos füllt (Seiten werden angeschnitten).
func fit_bounds(center: Vector3, size_xz: Vector2, fill: float = 0.84) -> void:
	_fit_size_xz = Vector2(max(size_xz.x, 1.0), max(size_xz.y, 1.0))
	_fit_fill = clamp(fill, 0.3, 1.0)
	rotation_steps = 0
	target = center
	_apply()

func _fit_visible_height() -> float:
	var az: float = AZ + float(rotation_steps) * (PI / 2.0)
	var saz: float = abs(sin(az))
	var caz: float = abs(cos(az))
	var dx: float = _fit_size_xz.x
	var dz: float = _fit_size_xz.y
	var proj_w: float = dx * caz + dz * saz
	var proj_h: float = sin(EL) * (dx * saz + dz * caz)
	var aspect: float = 1.0
	var vp: Vector2 = get_viewport().get_visible_rect().size
	if vp.y > 0.0:
		aspect = vp.x / vp.y
	# Höhen-getrieben framen: Der Ortskern soll die Bildhöhe füllen (wie die
	# Referenzkarte, randlos). Die Iso-Raute wird seitlich angeschnitten
	# (max. 35 % Überstand), statt oben/unten Creme-Ränder zu lassen.
	var need_h: float = proj_h / _fit_fill
	var need_w: float = proj_w / (1.35 * max(aspect, 0.1))
	return max(need_h, need_w)

## Ziel setzen (z. B. Dorfmitte aus meta.focus).
func focus_point(pos: Vector3) -> void:
	target = pos
	_apply()

## Höhe des Geländes am Zielpunkt setzen (Kamera schaut sonst unter das Terrain).
func set_ground_height(y: float) -> void:
	_ground_y = y
	target.y = y
	_apply()

func _clamp_target() -> void:
	var hx: float = _world_size.x * 0.5 + MAP_PAD
	var hz: float = _world_size.y * 0.5 + MAP_PAD
	target.x = clamp(target.x, -hx, hx)
	target.z = clamp(target.z, -hz, hz)
	target.y = _ground_y

func _apply() -> void:
	_clamp_target()
	var az: float = AZ + rotation_steps * (PI / 2.0)
	var dir: Vector3 = Vector3(sin(az) * cos(EL), sin(EL), cos(az) * cos(EL)).normalized()
	var dist: float = max(_world_size.length() * 2.5, 3500.0)
	global_position = target + dir * dist
	look_at(target, Vector3.UP)

	if camera:
		# Godot: size = VOLLE sichtbare Höhe (Three.js BASE_H war halbe Höhe)
		camera.keep_aspect = Camera3D.KEEP_HEIGHT
		if _fit_size_xz.x > 0.0:
			var h: float = _fit_visible_height()
			camera.size = h
			zoom = clamp((BASE_H * 2.0) / max(h, 1.0), MIN_ZOOM, MAX_ZOOM)
		else:
			camera.size = (BASE_H * 2.0) / zoom
		focus_changed.emit(target)

func _process(delta: float) -> void:
	var speed: float = (BASE_H / zoom) * 1.6 * delta
	if Input.is_key_pressed(KEY_SHIFT):
		speed *= 2.5
	var move := Vector3.ZERO
	var az: float = AZ + rotation_steps * (PI / 2.0)
	var fwd: Vector3 = Vector3(-sin(az), 0.0, -cos(az))
	var right: Vector3 = Vector3(cos(az), 0.0, -sin(az))
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		move += fwd
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		move -= fwd
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		move -= right
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		move += right
	if move != Vector3.ZERO:
		target += move.normalized() * speed
		_apply()
	if Input.is_key_pressed(KEY_Q):
		rotation_steps -= 1
		_apply()
	elif Input.is_key_pressed(KEY_E):
		rotation_steps += 1
		_apply()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			zoom_by(1.12)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			zoom_by(1.0 / 1.12)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mb.pressed
			_last_mouse = mb.position
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		var d: Vector2 = mm.position - _last_mouse
		_last_mouse = mm.position
		var az: float = AZ + rotation_steps * (PI / 2.0)
		var fwd: Vector3 = Vector3(-sin(az), 0.0, -cos(az))
		var right: Vector3 = Vector3(cos(az), 0.0, -sin(az))
		var scale: float = (BASE_H / zoom) * 2.0 / max(get_viewport().get_visible_rect().size.y, 1.0)
		target -= right * d.x * scale
		target += fwd * d.y * scale
		_apply()
