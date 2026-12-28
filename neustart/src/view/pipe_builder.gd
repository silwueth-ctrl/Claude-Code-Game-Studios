## Rohrleitungen bauen und zeigen. Taste 6: Linksklick halten und ziehen = Gerade (wie ein Band).
## Rohre verbinden sich mit allen Nachbarrohren und haben Stutzen zu angrenzenden Gebäuden.
## Ein Netz führt nur eine Flüssigkeit: Verbindungen zwischen zwei Flüssigkeiten sind gesperrt.
## Rechtsklick oder Entf: Rohrstück abreissen (Geld zurück). Rohrachse auf 0.7 m (Mass-Raster).
class_name PipeBuilder
extends Node3D

const CLICK_TOLERANCE_PX: float = 5.0
const PIPE_Y: float = 0.7
const RADIUS: float = 0.22
const INTO_BUILDING: float = 0.3
const REFRESH_S: float = 0.3

var cell_size: float = 2.0
var plots: PlotGrid
var buildings: BuildingGrid
var belts: BeltSystem
var forklifts: ForkliftSystem
var pipes: PipeSystem
var camera_rig: CameraRig
var mode: ModeState
var tools: ToolState
var economy: Economy
var data: DataRegistry
var pipe_cost: float = 12.0

var _pipe_mat: StandardMaterial3D
var _support_mat: StandardMaterial3D
var _empty_mat: StandardMaterial3D
var _ok_mat: StandardMaterial3D
var _bad_mat: StandardMaterial3D
var _fluid_mats: Dictionary = {}
var _visuals: Dictionary = {}  # Zelle -> Node3D
var _rings: Dictionary = {}  # Zelle -> MeshInstance3D (Farbring = Flüssigkeit)
var _ghosts: Array[Node3D] = []
var _ghost_key: String = ""
var _hover_cell: Vector2i
var _has_hover: bool = false
var _dragging: bool = false
var _drag_start: Vector2i
var _right_press_pos: Vector2
var _timer: float = 0.0
var _last_rects: int = -1


func _ready() -> void:
	_pipe_mat = _solid(Color(0.86, 0.88, 0.9))
	_support_mat = _solid(Color(0.29, 0.42, 0.6))
	_empty_mat = _solid(Color(0.45, 0.47, 0.5))
	_ok_mat = _transparent(Color(0.2, 0.85, 0.5, 0.5))
	_bad_mat = _transparent(Color(0.95, 0.25, 0.25, 0.5))
	mode.changed.connect(func(_e: bool) -> void: _cancel())
	tools.changed.connect(func(_t: String) -> void: _cancel())


func _process(delta: float) -> void:
	var cell: Variant = camera_rig.ground_cell_at(get_viewport().get_mouse_position(), cell_size)
	_has_hover = cell != null
	if _has_hover:
		_hover_cell = cell
	_update_ghost()
	_timer -= delta
	if _timer <= 0.0:
		_timer = REFRESH_S
		_update_rings()
		# Gebäude gebaut oder abgerissen: Stutzen neu zeichnen
		if buildings.count() != _last_rects:
			_last_rects = buildings.count()
			_refresh(pipes.cells.keys())


func restore(state: Dictionary) -> void:
	pipes.set_state(state)
	for c: Vector2i in pipes.cells.keys():
		if plots.plot_at(c) < 0 or buildings.building_at(c) >= 0 or belts.has_belt(c):
			pipes.remove_pipe(c)
	_refresh(pipes.cells.keys())


func remove_in_rect(rect: Rect2i) -> void:
	var gone: Array = []
	for c: Vector2i in pipes.cells.keys():
		if rect.has_point(c):
			gone.append(c)
	for c: Vector2i in gone:
		_remove(c)


func _unhandled_input(event: InputEvent) -> void:
	if not mode.is_edit:
		return
	var mb := event as InputEventMouseButton
	if mb != null:
		if mb.button_index == MOUSE_BUTTON_LEFT and tools.current == ToolState.PIPE:
			if mb.pressed and _has_hover:
				_dragging = true
				_drag_start = _hover_cell
			elif not mb.pressed and _dragging:
				var p: Dictionary = _current_path()
				_dragging = false
				_build(p)
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				_right_press_pos = mb.position
				_dragging = false
			elif mb.position.distance_to(_right_press_pos) <= CLICK_TOLERANCE_PX and _has_hover \
					and pipes.has_pipe(_hover_cell):
				_remove(_hover_cell)
				get_viewport().set_input_as_handled()
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.physical_keycode == KEY_DELETE and _has_hover and pipes.has_pipe(_hover_cell):
		_remove(_hover_cell)
		get_viewport().set_input_as_handled()
	elif key.physical_keycode == KEY_ESCAPE:
		_dragging = false


func _cell_ok(c: Vector2i, plot_id: int) -> bool:
	return plots.plot_at(c) == plot_id and buildings.building_at(c) < 0 and not belts.has_belt(c) \
			and (forklifts == null or not forklifts.has_track(c))


## Gezogene Gerade: Zellen, ob baubar (auch: keine zwei Flüssigkeiten verbinden) und Kosten.
func _current_path() -> Dictionary:
	var start: Vector2i = _drag_start if _dragging else _hover_cell
	var path: Array[Vector2i] = BeltSystem.straight_cells(start, _hover_cell)
	var plot_id: int = plots.plot_at(start)
	var ok: bool = plot_id >= 0
	var n: int = 0
	for c: Vector2i in path:
		if not _cell_ok(c, plot_id):
			ok = false
		if not pipes.has_pipe(c):
			n += 1
	var mixed: bool = pipes.fluid_if_joined(path) == "#gemischt"
	var cost: float = n * pipe_cost
	if mixed or (economy != null and not economy.can_afford(cost)):
		ok = false
	return {"cells": path, "ok": ok, "cost": cost, "mixed": mixed}


func _build(p: Dictionary) -> void:
	if not p["ok"]:
		return
	if economy != null and not economy.pay_build(float(p["cost"])):
		return
	var cells: Array[Vector2i] = p["cells"]
	for c: Vector2i in cells:
		pipes.set_pipe(c)
	_refresh(cells)


func _remove(c: Vector2i) -> void:
	if pipes.remove_pipe(c) and economy != null:
		economy.refund_build(pipe_cost)
	_refresh([c])


func _refresh(cells: Array) -> void:
	var todo: Dictionary = {}
	for c: Vector2i in cells:
		todo[c] = true
		for d: Vector2i in PipeSystem.DIRS:
			todo[c + d] = true
	for c: Vector2i in todo:
		if _visuals.has(c):
			(_visuals[c] as Node3D).queue_free()
			_visuals.erase(c)
			_rings.erase(c)
		if pipes.has_pipe(c):
			_visuals[c] = _make_pipe(c, null)
			add_child(_visuals[c])


## Ein Rohrstück: Knoten in der Zellmitte, Arme zu Nachbarrohren und Stutzen in angrenzende
## Gebäude, Stütze zum Boden. Gerade Stücke ohne Abzweig bekommen keinen dicken Knoten.
func _make_pipe(c: Vector2i, ghost: StandardMaterial3D) -> Node3D:
	var root := Node3D.new()
	root.position = _cell_center(c, 0.0)
	var mat: StandardMaterial3D = ghost if ghost else _pipe_mat
	var arms: Array[Vector2i] = []
	for d: Vector2i in PipeSystem.DIRS:
		var n: Vector2i = c + d
		if pipes.has_pipe(n) or (ghost != null and _ghost_has(n)):
			arms.append(d)
		elif buildings.building_at(n) >= 0:
			arms.append(d * 10)  # Stutzen ins Gebäude
	var straight: bool = arms.size() == 2 and arms[0] + arms[1] == Vector2i.ZERO
	if not straight:
		var hub := MeshInstance3D.new()
		var sph := SphereMesh.new()
		sph.radius = RADIUS * 1.25
		sph.height = RADIUS * 2.5
		hub.mesh = sph
		hub.material_override = mat
		hub.position.y = PIPE_Y
		root.add_child(hub)
	var h: float = cell_size * 0.5
	for a: Vector2i in arms:
		var into: bool = absi(a.x) > 1 or absi(a.y) > 1
		var d: Vector2i = a / 10 if into else a
		var length: float = h + (INTO_BUILDING if into else 0.0)
		_cyl(root, Vector3(d.x, 0, d.y) * length * 0.5 + Vector3(0, PIPE_Y, 0), d, length, RADIUS, mat)
		if into:
			_cyl(root, Vector3(d.x, 0, d.y) * (h - 0.05) + Vector3(0, PIPE_Y, 0), d, 0.12, RADIUS * 1.5,
					ghost if ghost else _support_mat)
	if arms.is_empty():
		_cyl(root, Vector3(0, PIPE_Y, 0), Vector2i(1, 0), cell_size * 0.6, RADIUS, mat)
	# Stütze und Fuss
	_box(root, Vector3(0.12, PIPE_Y - RADIUS, 0.12), Vector3(0, (PIPE_Y - RADIUS) * 0.5 + 0.1, 0), ghost if ghost else _support_mat)
	_box(root, Vector3(0.4, 0.05, 0.4), Vector3(0, 0.125, 0), ghost if ghost else _support_mat)
	if ghost == null:
		# Farbring zeigt die Flüssigkeit im Netz (grau = leer)
		var ring := MeshInstance3D.new()
		var rc := CylinderMesh.new()
		rc.top_radius = RADIUS * 1.15
		rc.bottom_radius = RADIUS * 1.15
		rc.height = 0.25
		ring.mesh = rc
		ring.material_override = _empty_mat
		var axis: Vector2i = arms[0] if not arms.is_empty() and absi(arms[0].x) <= 1 and absi(arms[0].y) <= 1 else Vector2i(1, 0)
		ring.rotation = Vector3(0, 0, PI * 0.5) if axis.x != 0 else Vector3(PI * 0.5, 0, 0)
		ring.position.y = PIPE_Y
		root.add_child(ring)
		_rings[c] = ring
	return root


var _ghost_cells: Dictionary = {}


func _ghost_has(c: Vector2i) -> bool:
	return _ghost_cells.has(c)


func _update_rings() -> void:
	for c: Vector2i in _rings:
		var n: Dictionary = pipes.net_at(c)
		var f: String = str(n.get("fluid", ""))
		var ring := _rings[c] as MeshInstance3D
		if f.is_empty():
			ring.material_override = _empty_mat
		else:
			if not _fluid_mats.has(f):
				var col: Color = data.products[f]["color"] if data != null and data.products.has(f) else Color.CYAN
				_fluid_mats[f] = _solid(col)
			ring.material_override = _fluid_mats[f]


func _update_ghost() -> void:
	if not (mode.is_edit and _has_hover and tools.current == ToolState.PIPE):
		_clear_ghosts()
		return
	var p: Dictionary = _current_path()
	var key: String = "%s|%s" % [p["cells"], p["ok"]]
	if key == _ghost_key:
		return
	_clear_ghosts()
	_ghost_key = key
	_ghost_cells.clear()
	for c: Vector2i in p["cells"]:
		_ghost_cells[c] = true
	for c: Vector2i in p["cells"]:
		var g: Node3D = _make_pipe(c, _ok_mat if p["ok"] else _bad_mat)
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
	_ghost_cells.clear()


func _cyl(parent: Node3D, pos: Vector3, along: Vector2i, length: float, radius: float, mat: StandardMaterial3D) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = length
	cm.radial_segments = 12
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = Vector3(0, 0, PI * 0.5) if along.x != 0 else Vector3(PI * 0.5, 0, 0)
	parent.add_child(mi)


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
