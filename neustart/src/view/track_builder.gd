## Staplerwege und Stapler bauen und zeigen (Konzept "Stapler-Kurse").
## Staplerweg (Taste 4): Linksklick halten und ziehen = Gerade, wie beim Förderband.
## Stapler (Taste 5): Klick auf einen freien Weg setzt einen Stapler.
## Rechtsklick oder Entf: erst Stapler, dann Weg abreissen (Geld zurück).
## Wege liegen am Boden; dort darf kein Band und kein Gebäude stehen.
class_name TrackBuilder
extends Node3D

const CLICK_TOLERANCE_PX: float = 5.0
## Oberkante der Grundstücksplatte (plot_builder) und Dicke der Wegmarkierung.
const FLOOR_Y: float = 0.1
const TRACK_Y: float = 0.03
const LANE_WIDTH: float = 1.7
const STRIPE: float = 0.12
const FORK_LOW: float = 0.12
const FORK_HIGH: float = 0.45

var cell_size: float = 2.0
var plots: PlotGrid
var buildings: BuildingGrid
var belts: BeltSystem
var forklifts: ForkliftSystem
## Rohrleitungen versperren den Weg (darf null sein).
var pipes: PipeSystem
var camera_rig: CameraRig
var mode: ModeState
var tools: ToolState
var economy: Economy
var data: DataRegistry
var track_cost: float = 4.0
var forklift_cost: float = 800.0
## 3D-Modell des Staplers ("" oder fehlt = Grey-Box).
var forklift_model: String = "res://assets/models/stapler.glb"
## Richtung, in die das Modell schaut ("+x", "-x", "+z", "-z").
var forklift_front: String = "+x"
var forklift_scale: float = 1.0

var _floor_mat: StandardMaterial3D
var _stripe_mat: StandardMaterial3D
var _ok_mat: StandardMaterial3D
var _bad_mat: StandardMaterial3D
var _body_mat: StandardMaterial3D
var _mast_mat: StandardMaterial3D
var _wood_mat: StandardMaterial3D
var _visuals: Dictionary = {}  # Zelle -> Node3D
var _trucks: Array[Node3D] = []  # ein Knoten pro Stapler (gleiche Reihenfolge wie forklifts.forklifts)
var _ghosts: Array[Node3D] = []
var _ghost_key: String = ""
var _hover_cell: Vector2i
var _has_hover: bool = false
var _dragging: bool = false
var _drag_start: Vector2i
var _right_press_pos: Vector2
var _load_mats: Dictionary = {}


func _ready() -> void:
	_floor_mat = _solid(Color(0.36, 0.37, 0.39))
	_stripe_mat = _solid(Color(0.95, 0.8, 0.25))
	_ok_mat = _transparent(Color(0.2, 0.85, 0.5, 0.5))
	_bad_mat = _transparent(Color(0.95, 0.25, 0.25, 0.5))
	_body_mat = _solid(Color(0.95, 0.55, 0.15))
	_mast_mat = _solid(Color(0.3, 0.32, 0.35))
	_wood_mat = _solid(Color(0.78, 0.6, 0.38))
	mode.changed.connect(func(_e: bool) -> void: _cancel())
	tools.changed.connect(func(_t: String) -> void: _cancel())


func _process(_delta: float) -> void:
	var cell: Variant = camera_rig.ground_cell_at(get_viewport().get_mouse_position(), cell_size)
	_has_hover = cell != null
	if _has_hover:
		_hover_cell = cell
	_update_ghost()
	_update_trucks()


## Beim Laden: Wege und Stapler aus dem Spielstand.
func restore(state: Dictionary) -> void:
	forklifts.set_state(state)
	for c: Vector2i in forklifts.tracks.keys():
		if plots.plot_at(c) < 0 or buildings.building_at(c) >= 0 or belts.has_belt(c):
			forklifts.remove_track(c)
	_refresh(forklifts.tracks.keys())


## Wird gerufen, wenn ein Grundstück abgerissen wird.
func remove_in_rect(rect: Rect2i) -> void:
	var gone: Array = []
	for c: Vector2i in forklifts.tracks.keys():
		if rect.has_point(c):
			gone.append(c)
	for c: Vector2i in gone:
		_remove_track(c)


func _unhandled_input(event: InputEvent) -> void:
	if not mode.is_edit:
		return
	var mb := event as InputEventMouseButton
	if mb != null:
		if mb.button_index == MOUSE_BUTTON_LEFT and tools.current == ToolState.TRACK:
			if mb.pressed and _has_hover:
				_dragging = true
				_drag_start = _hover_cell
			elif not mb.pressed and _dragging:
				var p: Dictionary = _current_path()
				_dragging = false
				_build(p)
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_LEFT and tools.current == ToolState.FORKLIFT:
			if mb.pressed and _has_hover:
				_place_forklift(_hover_cell)
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				_right_press_pos = mb.position
				_dragging = false
			elif mb.position.distance_to(_right_press_pos) <= CLICK_TOLERANCE_PX and _remove_hovered():
				get_viewport().set_input_as_handled()
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.physical_keycode == KEY_DELETE and _remove_hovered():
		get_viewport().set_input_as_handled()
	elif key.physical_keycode == KEY_ESCAPE:
		_dragging = false


func _cell_ok(c: Vector2i, plot_id: int) -> bool:
	return plots.plot_at(c) == plot_id and buildings.building_at(c) < 0 and not belts.has_belt(c) \
			and (pipes == null or not pipes.has_pipe(c))


func _current_path() -> Dictionary:
	var start: Vector2i = _drag_start if _dragging else _hover_cell
	var path: Array[Vector2i] = BeltSystem.straight_cells(start, _hover_cell)
	var plot_id: int = plots.plot_at(start)
	var ok: bool = plot_id >= 0
	var n: int = 0
	for c: Vector2i in path:
		if not _cell_ok(c, plot_id):
			ok = false
		if not forklifts.has_track(c):
			n += 1
	var cost: float = n * track_cost
	if economy != null and not economy.can_afford(cost):
		ok = false
	return {"cells": path, "ok": ok, "cost": cost}


func _build(p: Dictionary) -> void:
	if not p["ok"]:
		return
	if economy != null and not economy.pay_build(float(p["cost"])):
		return
	var cells: Array[Vector2i] = p["cells"]
	for c: Vector2i in cells:
		forklifts.set_track(c)
	_refresh(cells)


func _place_forklift(c: Vector2i) -> void:
	if not forklifts.has_track(c) or forklifts.forklift_at(c) >= 0:
		return
	if economy != null and not economy.pay_build(forklift_cost):
		return
	forklifts.add_forklift(c)


func _remove_hovered() -> bool:
	if not _has_hover:
		return false
	if forklifts.remove_forklift_at(_hover_cell):
		if economy != null:
			economy.refund_build(forklift_cost)
		return true
	if forklifts.has_track(_hover_cell):
		_remove_track(_hover_cell)
		return true
	return false


func _remove_track(c: Vector2i) -> void:
	var lost: int = forklifts.remove_track(c)
	if economy != null:
		economy.refund_build(track_cost + lost * forklift_cost)
	_refresh([c])


## Zeichnet Zellen und Nachbarn neu (gelbe Randlinie nur dort, wo kein Weg weitergeht).
func _refresh(cells: Array) -> void:
	var todo: Dictionary = {}
	for c: Vector2i in cells:
		todo[c] = true
		for d: Vector2i in ForkliftSystem.DIRS:
			todo[c + d] = true
	for c: Vector2i in todo:
		if _visuals.has(c):
			(_visuals[c] as Node3D).queue_free()
			_visuals.erase(c)
		if forklifts.has_track(c):
			_visuals[c] = _make_tile(c, null)
			add_child(_visuals[c])


func _make_tile(c: Vector2i, ghost: StandardMaterial3D) -> Node3D:
	var root := Node3D.new()
	root.position = _cell_center(c, FLOOR_Y)
	_box(root, Vector3(cell_size * 0.98, 0.02, cell_size * 0.98), Vector3(0, TRACK_Y * 0.5, 0), ghost if ghost else _floor_mat)
	if ghost != null:
		return root
	var w2: float = LANE_WIDTH * 0.5
	for d: Vector2i in ForkliftSystem.DIRS:
		if forklifts.has_track(c + d):
			continue
		var d3 := Vector3(d.x, 0, d.y)
		var across := Vector3(absf(d.y), 0, absf(d.x))
		_box(root, across * (LANE_WIDTH + STRIPE) + Vector3(0, 0.01, 0) + d3.abs() * STRIPE,
				d3 * w2 + Vector3(0, TRACK_Y + 0.005, 0), _stripe_mat)
	# Kleiner Punkt in der Mitte, damit man das Netz auch von weit oben erkennt
	_box(root, Vector3(0.25, 0.01, 0.25), Vector3(0, TRACK_Y + 0.005, 0), _stripe_mat)
	return root


func _update_ghost() -> void:
	var on: bool = mode.is_edit and _has_hover and (tools.current == ToolState.TRACK or tools.current == ToolState.FORKLIFT)
	if not on:
		_clear_ghosts()
		return
	var key: String
	var cells: Array[Vector2i] = []
	var ok: bool
	if tools.current == ToolState.TRACK:
		var p: Dictionary = _current_path()
		cells = p["cells"]
		ok = p["ok"]
		key = "t|%s|%s" % [cells, ok]
	else:
		cells = [_hover_cell]
		ok = forklifts.has_track(_hover_cell) and forklifts.forklift_at(_hover_cell) < 0 \
				and (economy == null or economy.can_afford(forklift_cost))
		key = "f|%s|%s" % [_hover_cell, ok]
	if key == _ghost_key:
		return
	_clear_ghosts()
	_ghost_key = key
	for c: Vector2i in cells:
		var g: Node3D
		if tools.current == ToolState.TRACK:
			g = _make_tile(c, _ok_mat if ok else _bad_mat)
		else:
			g = _make_truck(_ok_mat if ok else _bad_mat)
			g.position = _cell_center(c, FLOOR_Y)
		add_child(g)
		_ghosts.append(g)


func _cancel() -> void:
	_dragging = false
	_clear_ghosts()


func _clear_ghosts() -> void:
	for g: Node3D in _ghosts:
		g.queue_free()
	_ghosts.clear()
	_ghost_key = ""


## Stapler-Knoten nachführen: Position zwischen zwei Zellen, Blickrichtung, Gabel und Palette.
func _update_trucks() -> void:
	var list: Array[Dictionary] = forklifts.forklifts
	while _trucks.size() < list.size():
		var t: Node3D = _make_truck(null)
		add_child(t)
		_trucks.append(t)
	while _trucks.size() > list.size():
		_trucks.pop_back().queue_free()
	for i in list.size():
		var f: Dictionary = list[i]
		var t: Node3D = _trucks[i]
		var a: Vector3 = _cell_center(f["cell"], FLOOR_Y)
		var b: Vector3 = _cell_center(f["next"], FLOOR_Y)
		t.position = a.lerp(b, clampf(float(f["t"]), 0.0, 1.0))
		var hd: Vector2i = f["heading"]
		var target_yaw: float = atan2(-float(hd.y), float(hd.x))
		t.rotation.y = lerp_angle(t.rotation.y, target_yaw, 0.25)
		var forks: Node3D = t.get_node("Gabel")
		var cargo: String = f["cargo"]
		forks.position.y = FORK_HIGH if not cargo.is_empty() else FORK_LOW
		if str(forks.get_meta("p", "")) != cargo:
			forks.set_meta("p", cargo)
			for c: Node in forks.get_children():
				if c.name.begins_with("Ladung"):
					c.queue_free()
			if not cargo.is_empty():
				_add_cargo(forks, cargo)


## Stapler: Modell (zeigt nach +x im Knoten) oder Grey-Box; Kind "Gabel" hebt die Palette.
func _make_truck(ghost: StandardMaterial3D) -> Node3D:
	var root := Node3D.new()
	var used_model: bool = false
	if ghost == null and not forklift_model.is_empty() and ResourceLoader.exists(forklift_model):
		var scene := load(forklift_model) as PackedScene
		if scene != null:
			var m: Node3D = scene.instantiate()
			m.scale = Vector3.ONE * forklift_scale
			m.rotation.y = {"+x": 0.0, "-z": -PI * 0.5, "-x": PI, "+z": PI * 0.5}.get(forklift_front, 0.0)
			root.add_child(m)
			used_model = true
	if not used_model:
		var body: StandardMaterial3D = ghost if ghost else _body_mat
		var mast: StandardMaterial3D = ghost if ghost else _mast_mat
		_box(root, Vector3(1.1, 0.7, 0.9), Vector3(-0.2, 0.55, 0), body)
		_box(root, Vector3(0.5, 0.5, 0.8), Vector3(-0.45, 1.15, 0), body)
		_box(root, Vector3(0.1, 1.9, 0.7), Vector3(0.42, 0.95, 0), mast)
		for z: float in [-0.4, 0.4]:
			var wheel := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.22
			cyl.bottom_radius = 0.22
			cyl.height = 0.15
			wheel.mesh = cyl
			wheel.material_override = mast
			wheel.rotation.x = PI * 0.5
			wheel.position = Vector3(-0.1, 0.22, z * 1.15)
			root.add_child(wheel)
	var forks := Node3D.new()
	forks.name = "Gabel"
	forks.position = Vector3(0.0, FORK_LOW, 0)
	root.add_child(forks)
	if not used_model:
		for z: float in [-0.25, 0.25]:
			_box(forks, Vector3(0.9, 0.05, 0.12), Vector3(0.95, 0.0, z), ghost if ghost else _mast_mat)
	return root


func _add_cargo(forks: Node3D, pallet_id: String) -> void:
	var holder := Node3D.new()
	holder.name = "Ladung"
	holder.position = Vector3(0.7, 0.03, 0)
	forks.add_child(holder)
	_box(holder, Vector3(0.9, 0.12, 1.0), Vector3(0, 0.06, 0), _wood_mat)
	var shown: String = str(data.products[pallet_id].get("pallet_of", "")) if data != null and data.products.has(pallet_id) else ""
	if not _load_mats.has(pallet_id):
		var col: String = "#999999"
		if data != null:
			var src: String = shown if data.products.has(shown) else pallet_id
			col = str(data.products.get(src, {}).get("color", col))
		_load_mats[pallet_id] = _solid(Color.from_string(col, Color.GRAY))
	_box(holder, Vector3(0.8, 0.45, 0.9), Vector3(0, 0.345, 0), _load_mats[pallet_id])


func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: StandardMaterial3D) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)


func _cell_center(c: Vector2i, y: float) -> Vector3:
	return Vector3((c.x + 0.5) * cell_size, y, (c.y + 0.5) * cell_size)


func _solid(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	return m


func _transparent(c: Color) -> StandardMaterial3D:
	var m := _solid(c)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m
