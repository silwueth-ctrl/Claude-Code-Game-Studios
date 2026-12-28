## Freie Dreh-/Neige-Kamera über dem Raster (wie Google Earth 3D).
## Steuerung: Mausrad = Zoom zur Mausposition hin, Mitteltaste ziehen = drehen und neigen,
## Rechtsklick ziehen = verschieben, WASD/Pfeile = verschieben, Q/E = drehen.
class_name CameraRig
extends Node3D

## Kleinster und grösster Abstand der Kamera zum Blickpunkt in Metern.
@export var min_distance: float = 6.0
@export var max_distance: float = 160.0
## Kleinste und grösste Neigung in Grad (90 = senkrecht von oben).
@export var min_pitch_deg: float = 20.0
@export var max_pitch_deg: float = 88.0
## Zoomfaktor pro Mausrad-Raste.
@export var zoom_step: float = 1.15
## Drehgeschwindigkeit mit der Maus in Grad pro Pixel.
@export var mouse_rotate_deg_per_px: float = 0.3
## Tastatur-Drehung in Grad pro Sekunde.
@export var key_rotate_deg_per_s: float = 90.0
## Tastatur-Verschiebung als Anteil des Abstands pro Sekunde (weiter weg = schneller).
@export var key_pan_speed: float = 1.2
## Wie schnell die Kamera dem Ziel folgt (höher = direkter).
@export var smoothing: float = 14.0
## Grenzen des Blickpunkts auf dem Boden (x, z).
@export var bounds_min: Vector2 = Vector2(-100.0, -100.0)
@export var bounds_max: Vector2 = Vector2(100.0, 100.0)

var _camera: Camera3D
# Zielwerte (werden sofort gesetzt) und aktuelle Werte (folgen weich).
var _target_focus: Vector3 = Vector3.ZERO
var _target_yaw: float = deg_to_rad(45.0)
var _target_pitch: float = deg_to_rad(50.0)
var _target_distance: float = 40.0
var _focus: Vector3
var _yaw: float
var _pitch: float
var _distance: float
var _rotating: bool = false
var _panning: bool = false


func _ready() -> void:
	_camera = Camera3D.new()
	_camera.fov = 50.0
	_camera.far = 2000.0
	add_child(_camera)
	_camera.make_current()
	_focus = _target_focus
	_yaw = _target_yaw
	_pitch = _target_pitch
	_distance = _target_distance
	_apply()


func _input(event: InputEvent) -> void:
	# Loslassen immer sehen, auch wenn ein Bau-Werkzeug den Klick schon verarbeitet hat.
	var mb := event as InputEventMouseButton
	if mb != null and not mb.pressed:
		if mb.button_index == MOUSE_BUTTON_MIDDLE:
			_rotating = false
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			_panning = false


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if mb.pressed:
					_zoom_towards(mb.position, 1.0 / zoom_step)
			MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed:
					_zoom_towards(mb.position, zoom_step)
			MOUSE_BUTTON_MIDDLE:
				_rotating = mb.pressed
			MOUSE_BUTTON_RIGHT:
				_panning = mb.pressed
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		# Sicherheitsnetz: Wenn ein anderes Werkzeug das Loslassen der Taste abgefangen hat,
		# merken wir es spätestens hier an der gedrückten Tasten-Maske.
		_rotating = _rotating and (mm.button_mask & MOUSE_BUTTON_MASK_MIDDLE) != 0
		_panning = _panning and (mm.button_mask & MOUSE_BUTTON_MASK_RIGHT) != 0
		if _rotating:
			_target_yaw -= deg_to_rad(mm.relative.x * mouse_rotate_deg_per_px)
			_target_pitch = clampf(_target_pitch + deg_to_rad(mm.relative.y * mouse_rotate_deg_per_px),
					deg_to_rad(min_pitch_deg), deg_to_rad(max_pitch_deg))
		elif _panning:
			_pan_by_mouse(mm.position - mm.relative, mm.position)


func _process(delta: float) -> void:
	_handle_keys(delta)
	var t: float = 1.0 - exp(-smoothing * delta)
	_focus = _focus.lerp(_target_focus, t)
	_yaw = lerp_angle(_yaw, _target_yaw, t)
	_pitch = lerpf(_pitch, _target_pitch, t)
	_distance = lerpf(_distance, _target_distance, t)
	_apply()


## Punkt auf dem Boden (y = 0) unter einer Bildschirmposition, oder null wenn keiner.
func ground_point_at(screen_pos: Vector2) -> Variant:
	var origin: Vector3 = _camera.project_ray_origin(screen_pos)
	var dir: Vector3 = _camera.project_ray_normal(screen_pos)
	return Plane(Vector3.UP, 0.0).intersects_ray(origin, dir)


## Rasterzelle unter einer Bildschirmposition (Vector2i), oder null wenn keine.
func ground_cell_at(screen_pos: Vector2, cell_size: float) -> Variant:
	var hit: Variant = ground_point_at(screen_pos)
	if hit == null:
		return null
	var p := hit as Vector3
	return Vector2i(floori(p.x / cell_size), floori(p.z / cell_size))


func _handle_keys(delta: float) -> void:
	# Beim Tippen (z.B. Suche im Baumenü) die Kamera nicht bewegen
	if get_viewport().gui_get_focus_owner() is LineEdit:
		return
	var move := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		move.y -= 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		move.y += 1.0
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		move.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		move.x += 1.0
	if move != Vector2.ZERO:
		# Bewegung relativ zur Blickrichtung, nur auf dem Boden.
		var forward := Vector3(-sin(_target_yaw), 0.0, -cos(_target_yaw))
		var right := Vector3(cos(_target_yaw), 0.0, -sin(_target_yaw))
		var step: float = key_pan_speed * _target_distance * delta
		_set_focus(_target_focus + (right * move.x - forward * move.y).normalized() * step)
	if Input.is_physical_key_pressed(KEY_Q):
		_target_yaw += deg_to_rad(key_rotate_deg_per_s) * delta
	if Input.is_physical_key_pressed(KEY_E):
		_target_yaw -= deg_to_rad(key_rotate_deg_per_s) * delta


func _zoom_towards(screen_pos: Vector2, factor: float) -> void:
	var new_distance: float = clampf(_target_distance * factor, min_distance, max_distance)
	var hit: Variant = ground_point_at(screen_pos)
	if hit != null:
		# Blickpunkt Richtung Mauszeiger verschieben, damit der Punkt unter der Maus bleibt.
		var ratio: float = 1.0 - new_distance / _target_distance
		_set_focus(_target_focus + ((hit as Vector3) - _target_focus) * ratio)
	_target_distance = new_distance


func _pan_by_mouse(from_pos: Vector2, to_pos: Vector2) -> void:
	var a: Variant = ground_point_at(from_pos)
	var b: Variant = ground_point_at(to_pos)
	if a != null and b != null:
		# Boden "greifen": der Punkt unter der Maus bleibt unter der Maus.
		_set_focus(_target_focus + ((a as Vector3) - (b as Vector3)))


func _set_focus(p: Vector3) -> void:
	_target_focus = Vector3(clampf(p.x, bounds_min.x, bounds_max.x), 0.0,
			clampf(p.z, bounds_min.y, bounds_max.y))


func _apply() -> void:
	var offset := Vector3(sin(_yaw) * cos(_pitch), sin(_pitch), cos(_yaw) * cos(_pitch)) * _distance
	_camera.position = _focus + offset
	_camera.look_at(_focus, Vector3.UP)
