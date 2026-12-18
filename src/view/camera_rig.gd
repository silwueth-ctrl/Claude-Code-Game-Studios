class_name CameraRig
extends Node3D
## Free orbit camera (rotate and tilt around a point, pan, zoom), like the 3D
## view in Google Earth. Driven by [InputRouter] intents, not raw events.

@export var min_distance := 8.0
@export var max_distance := 160.0
@export var min_pitch_deg := 15.0
@export var max_pitch_deg := 85.0

var yaw := deg_to_rad(-30.0)
var pitch := deg_to_rad(55.0)
var distance := 55.0
var camera: Camera3D

## Running camera flight (see [method fly_to]); empty when the camera is free.
var _fly := {}


func _ready() -> void:
	camera = Camera3D.new()
	camera.fov = 50.0
	camera.far = 1500.0
	camera.near = 0.5
	add_child(camera)
	_apply()


## True while an animated flight runs.
func flying() -> bool:
	return not _fly.is_empty()


## Eased flight to [param point] at [param dist] metres over [param secs].
## Any manual pan, orbit or zoom cancels it.
func fly_to(point: Vector3, dist: float, secs: float = 0.7) -> void:
	_fly = {"t": 0.0, "secs": maxf(secs, 0.05), "from_pos": position,
		"from_dist": distance, "to_pos": point, "to_dist": clampf(dist, min_distance, max_distance)}


func _process(delta: float) -> void:
	if _fly.is_empty():
		return
	_fly["t"] = float(_fly["t"]) + delta / float(_fly["secs"])
	var k := smoothstep(0.0, 1.0, float(_fly["t"]))
	position = (_fly["from_pos"] as Vector3).lerp(_fly["to_pos"], k)
	# Distance eases in log space so zooming feels even at every scale.
	distance = exp(lerpf(log(float(_fly["from_dist"])), log(float(_fly["to_dist"])), k))
	if float(_fly["t"]) >= 1.0:
		_fly = {}
	_apply()


func orbit(dx: float, dy: float) -> void:
	_fly = {}
	yaw -= dx * 0.008
	pitch = clampf(pitch + dy * 0.006, deg_to_rad(min_pitch_deg), deg_to_rad(max_pitch_deg))
	_apply()


## Pans by screen pixels.
func pan(dx: float, dy: float) -> void:
	_fly = {}
	var scale := distance * 0.0016
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
	position += (-right * dx + fwd * dy) * scale
	_apply()


## Pans in world units along the view (keyboard).
func pan_world(v: Vector2) -> void:
	_fly = {}
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
	position += (right * v.x + fwd * v.y) * distance * 0.02
	_apply()


func zoom(steps: float) -> void:
	distance = clampf(distance * pow(0.88, steps), min_distance, max_distance)
	_apply()


## Zooms towards the point under [param screen_pos]: that point stays
## under the cursor (like Google Earth).
func zoom_at(steps: float, screen_pos: Vector2) -> void:
	_fly = {}
	var before: Variant = ground_point(screen_pos, position.y)
	zoom(steps)
	if before == null:
		return
	var after: Variant = ground_point(screen_pos, position.y)
	if after != null:
		var d: Vector3 = (before as Vector3) - (after as Vector3)
		position += Vector3(d.x, 0.0, d.z)
		_apply()


func focus(point: Vector3, dist: float = -1.0) -> void:
	_fly = {}
	position = point
	if dist > 0.0:
		distance = dist
	_apply()


func _apply() -> void:
	if camera == null:
		return
	var offset := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * distance
	camera.position = offset
	camera.look_at(global_position, Vector3.UP)


## Point on the plane y = [param height] (a floor) under a screen position,
## or null.
func ground_point(screen_pos: Vector2, height: float = 0.0) -> Variant:
	var from := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	if absf(dir.y) < 0.0001:
		return null
	var t := (height - from.y) / dir.y
	if t < 0.0:
		return null
	return from + dir * t
