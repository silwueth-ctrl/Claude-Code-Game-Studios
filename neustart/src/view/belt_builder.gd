## Förderbänder bauen: Linksklick halten und ziehen baut eine Gerade in eine der vier Richtungen.
## Setzt eine neue Gerade an einem bestehenden Band an, wird diese Stelle automatisch zur Kurve.
## Ein einzelner Klick baut ein Stück in Richtung R. Abreissen mit Rechtsklick oder Entf.
## Verteiler (eigenes Werkzeug): Klick setzt einen Verteiler, auf einem Band wird es zum Verteiler.
## Zeichnet auch die Ware auf allen Bändern: kleine Würfel, Paletten als Holzpalette mit Ladung.
class_name BeltBuilder
extends Node3D

const CLICK_TOLERANCE_PX: float = 5.0
const TOOL_ID: String = "belt"
const ITEM_SIZE: float = 0.6
const BELT_HEIGHT: float = 0.35
const PALLET_SIZE: float = 0.95
const PALLET_HEIGHT: float = 0.15
const LOAD_HEIGHT: float = 0.5

var cell_size: float = 2.0
var data: DataRegistry
var plots: PlotGrid
var buildings: BuildingGrid
var belts: BeltSystem
var camera_rig: CameraRig
var mode: ModeState
var tools: ToolState

var _belt_mat: StandardMaterial3D
var _chevron_mat: StandardMaterial3D
var _ok_mat: StandardMaterial3D
var _bad_mat: StandardMaterial3D
var _visuals: Dictionary = {}  # Zelle -> Node3D
var _ghosts: Array[Node3D] = []
var _ghost_key: String = ""
var _items: MultiMeshInstance3D
var _pallets: MultiMeshInstance3D
var _loads: MultiMeshInstance3D
var _curtain_mat: StandardMaterial3D
var _opening_mat: StandardMaterial3D
var _hover_cell: Vector2i
var _has_hover: bool = false
var _dragging: bool = false
var _drag_start: Vector2i
var _rotation: int = 0
var _right_press_pos: Vector2
var _split_mat: StandardMaterial3D
var economy: Economy


func _ready() -> void:
	_belt_mat = _solid(Color(0.16, 0.17, 0.19))
	_chevron_mat = _solid(Color(0.85, 0.75, 0.3))
	_ok_mat = _transparent(Color(0.2, 0.85, 0.5, 0.5))
	_bad_mat = _transparent(Color(0.95, 0.25, 0.25, 0.5))

	_split_mat = _solid(Color(0.82, 0.84, 0.86))
	_opening_mat = _solid(Color(0.22, 0.24, 0.27))
	_curtain_mat = _transparent(Color(0.75, 0.88, 0.95, 0.55))
	_curtain_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	_curtain_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_items = _make_multimesh(Vector3(ITEM_SIZE, ITEM_SIZE, ITEM_SIZE), null)
	_pallets = _make_multimesh(Vector3(PALLET_SIZE, PALLET_HEIGHT, PALLET_SIZE), _solid(Color(0.78, 0.6, 0.38)))
	_loads = _make_multimesh(Vector3(PALLET_SIZE * 0.85, LOAD_HEIGHT, PALLET_SIZE * 0.85), null)

	mode.changed.connect(func(_e: bool) -> void: _cancel())
	tools.changed.connect(func(_t: String) -> void: _cancel())


func _process(_delta: float) -> void:
	var cell: Variant = camera_rig.ground_cell_at(get_viewport().get_mouse_position(), cell_size)
	_has_hover = cell != null
	if _has_hover:
		_hover_cell = cell
	_update_ghost()
	_draw_items()


## Setzt beim Laden viele Bänder auf einmal: [{"cell", "dir", "split", "items"}].
func restore(list: Array) -> void:
	var cells: Array[Vector2i] = []
	for e: Dictionary in list:
		if e["split"]:
			belts.set_splitter(e["cell"], e["dir"])
		else:
			belts.set_belt(e["cell"], e["dir"])
		belts.cells[e["cell"]]["items"] = (e.get("items", []) as Array).duplicate(true)
		cells.append(e["cell"])
	_refresh_around(cells)


## Wird gerufen, wenn ein Grundstück abgerissen wird: Bänder darauf verschwinden mit.
func remove_in_rect(rect: Rect2i) -> void:
	for cell: Vector2i in _visuals.keys():
		if rect.has_point(cell):
			_remove(cell)


func _unhandled_input(event: InputEvent) -> void:
	if not mode.is_edit:
		return
	var mb := event as InputEventMouseButton
	if mb != null:
		if mb.button_index == MOUSE_BUTTON_LEFT and tools.current == ToolState.SPLITTER:
			if mb.pressed and _has_hover:
				_place_splitter(_hover_cell)
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_LEFT and tools.current == TOOL_ID:
			if mb.pressed and _has_hover:
				_dragging = true
				_drag_start = _hover_cell
			elif not mb.pressed and _dragging:
				var path: Dictionary = _current_path()  # erst berechnen, solange der Startpunkt noch gilt
				_dragging = false
				_build(path)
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
	elif key.physical_keycode == KEY_R and (tools.current == TOOL_ID or tools.current == ToolState.SPLITTER):
		_rotation = posmod(_rotation + 1, 4)
	elif key.physical_keycode == KEY_ESCAPE:
		_dragging = false


## Der gerade gezogene Pfad: Zellen und Richtungen, und ob er gebaut werden darf.
func _current_path() -> Dictionary:
	var start: Vector2i = _drag_start if _dragging else _hover_cell
	var path: Array[Vector2i] = BeltSystem.straight_cells(start, _hover_cell)
	var dirs: Array[Vector2i] = BeltSystem.path_dirs(path, BuildingGrid.dir_from_rotation(_rotation))
	var plot_id: int = plots.plot_at(start)
	var ok: bool = plot_id >= 0
	for c: Vector2i in path:
		if plots.plot_at(c) != plot_id or buildings.building_at(c) >= 0:
			ok = false
			break
	var cost: float = _path_cost(path)
	if economy != null and not economy.can_afford(cost):
		ok = false
	return {"cells": path, "dirs": dirs, "ok": ok, "cost": cost}


## Kosten für die neuen Bandstücke eines Pfads (bestehende Bänder kosten nichts).
func _path_cost(path: Array[Vector2i]) -> float:
	if economy == null:
		return 0.0
	var n: int = 0
	for c: Vector2i in path:
		if not belts.has_belt(c):
			n += 1
	return n * economy.belt_cost


func _build(p: Dictionary) -> void:
	if not p["ok"]:
		return
	var cells: Array[Vector2i] = p["cells"]
	if economy != null and not economy.pay_build(float(p.get("cost", 0.0))):
		return
	for i in cells.size():
		belts.set_belt(cells[i], p["dirs"][i])
	_refresh_around(cells)


## Verteiler an einer Zelle: auf einem Band behält er dessen Richtung, sonst gilt R.
func _splitter_ok(cell: Vector2i) -> bool:
	return plots.plot_at(cell) >= 0 and buildings.building_at(cell) < 0 and not belts.is_splitter(cell) \
			and (economy == null or economy.can_afford(_splitter_price(cell)))


## Aus einem Band wird ein Verteiler: nur der Aufpreis wird fällig.
func _splitter_price(cell: Vector2i) -> float:
	if economy == null:
		return 0.0
	return economy.splitter_cost - (economy.belt_cost if belts.has_belt(cell) else 0.0)


func _splitter_dir(cell: Vector2i) -> Vector2i:
	return belts.cells[cell]["dir"] if belts.has_belt(cell) else BuildingGrid.dir_from_rotation(_rotation)


func _place_splitter(cell: Vector2i) -> void:
	if not _splitter_ok(cell):
		return
	if economy != null:
		economy.pay_build(_splitter_price(cell))
	belts.set_splitter(cell, _splitter_dir(cell))
	_refresh_around([cell])


func _remove_hovered() -> bool:
	if not _has_hover or not belts.has_belt(_hover_cell):
		return false
	_remove(_hover_cell)
	return true


func _remove(cell: Vector2i) -> void:
	if economy != null and belts.has_belt(cell):
		economy.refund_build(economy.splitter_cost if belts.is_splitter(cell) else economy.belt_cost)
	belts.remove_belt(cell)
	if _visuals.has(cell):
		(_visuals[cell] as Node3D).queue_free()
		_visuals.erase(cell)
	_refresh_around([cell])


## Zeichnet die Zellen und ihre Nachbarn neu, weil sich dort Kurven ändern können.
func _refresh_around(cells: Array[Vector2i]) -> void:
	var todo: Dictionary = {}
	for c: Vector2i in cells:
		for d: Vector2i in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if belts.has_belt(c + d):
				todo[c + d] = true
	for c: Vector2i in todo:
		if _visuals.has(c):
			(_visuals[c] as Node3D).queue_free()
		if belts.is_splitter(c):
			_visuals[c] = _make_splitter(c, belts.cells[c]["dir"], null)
		else:
			_visuals[c] = _make_belt(c, belts.cells[c]["dir"], null, belts.incoming_dir(c))
		add_child(_visuals[c])


func _cancel() -> void:
	_dragging = false
	_clear_ghosts()


func _clear_ghosts() -> void:
	for g: Node3D in _ghosts:
		g.queue_free()
	_ghosts.clear()
	_ghost_key = ""


func _update_ghost() -> void:
	if mode.is_edit and tools.current == ToolState.SPLITTER and _has_hover:
		var ok: bool = _splitter_ok(_hover_cell)
		var skey: String = "s|%s|%s|%s" % [_hover_cell, _splitter_dir(_hover_cell), ok]
		if skey != _ghost_key:
			_clear_ghosts()
			_ghost_key = skey
			var g: Node3D = _make_splitter(_hover_cell, _splitter_dir(_hover_cell), _ok_mat if ok else _bad_mat)
			add_child(g)
			_ghosts.append(g)
		return
	if not (mode.is_edit and tools.current == TOOL_ID and _has_hover):
		_clear_ghosts()
		return
	var p: Dictionary = _current_path()
	var key: String = "%s|%s|%s" % [p["cells"], p["dirs"], p["ok"]]
	if key == _ghost_key:
		return
	_clear_ghosts()
	_ghost_key = key
	var cells: Array[Vector2i] = p["cells"]
	for i in cells.size():
		var g: Node3D = _make_belt(cells[i], p["dirs"][i], _ok_mat if p["ok"] else _bad_mat)
		add_child(g)
		_ghosts.append(g)


## Grey-Box-Band: flache dunkle Platte mit gelbem Pfeil in Laufrichtung.
## Kommt die Ware von der Seite (in_dir != dir), wird es eine Kurve aus zwei halben Platten.
func _make_belt(cell: Vector2i, dir: Vector2i, ghost_mat: StandardMaterial3D,
		in_dir: Vector2i = Vector2i.ZERO) -> Node3D:
	if in_dir == Vector2i.ZERO:
		in_dir = dir
	var mat: StandardMaterial3D = ghost_mat if ghost_mat else _belt_mat
	var root := Node3D.new()
	root.position = _cell_center(cell, 0.0)
	var w: float = cell_size * 0.8
	if in_dir == dir:
		_add_plate(root, Vector3(w, BELT_HEIGHT, cell_size), Vector3.ZERO, dir, mat)
	else:
		# Einlauf-Hälfte (vom Rand bis zur Mitte) und Auslauf-Hälfte (von der Mitte zum Rand)
		var half: float = cell_size * 0.5
		var in3 := Vector3(in_dir.x, 0, in_dir.y)
		var out3 := Vector3(dir.x, 0, dir.y)
		_add_plate(root, Vector3(w, BELT_HEIGHT, half + w * 0.5), -in3 * (half - w * 0.5) * 0.5, in_dir, mat)
		_add_plate(root, Vector3(w, BELT_HEIGHT, half + w * 0.5), out3 * (half - w * 0.5) * 0.5, dir, mat)
	var chevron := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.45
	cone.height = 0.8
	cone.radial_segments = 3
	chevron.mesh = cone
	chevron.material_override = ghost_mat if ghost_mat else _chevron_mat
	chevron.rotation = Vector3(PI / 2.0, 0.0, 0.0)  # Spitze in Laufrichtung (+z lokal)
	chevron.scale = Vector3(1.0, 1.0, 0.15)
	chevron.position.y = BELT_HEIGHT + 0.02
	var holder := Node3D.new()
	holder.rotation.y = atan2(float(dir.x), float(dir.y))
	if in_dir != dir:
		holder.position = Vector3(dir.x, 0, dir.y) * cell_size * 0.25
	holder.add_child(chevron)
	root.add_child(holder)
	return root


## Verteiler: kleine Box auf einer Zelle mit Öffnungen auf allen vier Seiten,
## in jeder Öffnung hängt ein Vorhang aus Kunststoff-Streifen. Ein kleiner Pfeil oben zeigt den Einlauf.
func _make_splitter(cell: Vector2i, dir: Vector2i, ghost_mat: StandardMaterial3D) -> Node3D:
	var root := Node3D.new()
	root.position = _cell_center(cell, 0.0)
	var body: StandardMaterial3D = ghost_mat if ghost_mat else _split_mat
	var w: float = cell_size * 0.85  # Aussenmass der Box
	var post: float = 0.3  # Eckpfosten
	var open_h: float = 1.1  # Öffnung vom Boden bis hier
	var roof: float = 0.35
	# Band-Boden innen, damit die Ware sichtbar durchläuft
	_add_box_to(root, Vector3(w, BELT_HEIGHT, w), Vector3(0, BELT_HEIGHT * 0.5, 0), ghost_mat if ghost_mat else _belt_mat)
	# Vier Eckpfosten und das Dach
	for a: float in [-1.0, 1.0]:
		for b: float in [-1.0, 1.0]:
			_add_box_to(root, Vector3(post, open_h, post),
					Vector3(a * (w - post) * 0.5, open_h * 0.5, b * (w - post) * 0.5), body)
	_add_box_to(root, Vector3(w, roof, w), Vector3(0, open_h + roof * 0.5, 0), body)
	# Dunkle Leiste über jeder Öffnung, darunter die Streifen
	var strips: int = 5
	var inner: float = w - post * 2.0
	var strip_w: float = inner / strips * 0.9
	var strip_h: float = open_h - BELT_HEIGHT - 0.05
	var cmat: StandardMaterial3D = ghost_mat if ghost_mat else _curtain_mat
	for o: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var out3 := Vector3(o.x, 0, o.y)
		var across := Vector3(absf(o.y), 0, absf(o.x))
		_add_box_to(root, across * inner + Vector3(0, 0.08, 0) + out3.abs() * 0.08,
				out3 * (w * 0.5 - 0.04) + Vector3(0, open_h - 0.04, 0), ghost_mat if ghost_mat else _opening_mat)
		for i in strips:
			var off: float = (float(i) + 0.5) / strips * inner - inner * 0.5
			_add_box_to(root, across * strip_w + Vector3(0, strip_h, 0) + out3.abs() * 0.03,
					out3 * (w * 0.5 - 0.06) + across * off + Vector3(0, BELT_HEIGHT + 0.05 + strip_h * 0.5, 0), cmat)
	# Pfeil auf dem Dach: von hier kommt die Ware, verteilt wird nach vorne, links und rechts
	var chevron := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.4
	cone.height = 0.7
	cone.radial_segments = 3
	chevron.mesh = cone
	chevron.material_override = ghost_mat if ghost_mat else _chevron_mat
	chevron.rotation = Vector3(PI / 2.0, 0.0, 0.0)
	chevron.scale = Vector3(1.0, 1.0, 0.15)
	chevron.position = Vector3(0, open_h + roof + 0.02, 0)
	var holder := Node3D.new()
	holder.rotation.y = atan2(float(dir.x), float(dir.y))
	holder.add_child(chevron)
	root.add_child(holder)
	return root


func _add_box_to(parent: Node3D, size: Vector3, pos: Vector3, mat: StandardMaterial3D) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)


func _make_multimesh(size: Vector3, mat: StandardMaterial3D) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var box := BoxMesh.new()
	box.size = size
	if mat == null:
		mat = StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
	box.material = mat
	mm.mesh = box
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	add_child(mmi)
	return mmi


func _add_plate(parent: Node3D, size: Vector3, offset: Vector3, dir: Vector2i, mat: StandardMaterial3D) -> void:
	var plate := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	plate.mesh = box
	plate.material_override = mat
	plate.rotation.y = atan2(float(dir.x), float(dir.y))
	plate.position = offset + Vector3(0, BELT_HEIGHT * 0.5, 0)
	parent.add_child(plate)


func _draw_items() -> void:
	var loose: Array[Transform3D] = []
	var loose_col: Array[Color] = []
	var pal: Array[Vector3] = []
	var pal_col: Array[Color] = []
	for cell: Vector2i in belts.cells:
		var belt: Dictionary = belts.cells[cell]
		var dir := Vector2(belt["dir"] as Vector2i)
		var in_dir := Vector2(belts.incoming_dir(cell))
		for it: Dictionary in belt["items"]:
			# Erste Hälfte in Einlaufrichtung zur Mitte, zweite Hälfte in Laufrichtung hinaus
			var t: float = float(it["t"])
			# Verteiler: ab der Mitte in den gewählten Ausgang
			var out_dir: Vector2 = Vector2(it["o"] as Vector2i) if it.has("o") else dir
			var offset: Vector2 = (in_dir * (t - 0.5) if t < 0.5 else out_dir * (t - 0.5)) * cell_size
			var base := _cell_center(cell, BELT_HEIGHT) + Vector3(offset.x, 0.0, offset.y)
			var pid: String = str(it["p"])
			var prod: Dictionary = data.products.get(pid, {})
			if not str(prod.get("pallet_of", "")).is_empty():
				pal.append(base)
				var inner: Dictionary = data.products.get(str(prod["pallet_of"]), prod)
				pal_col.append(inner.get("color", Color.GRAY))
			else:
				loose.append(Transform3D(Basis(), base + Vector3(0, ITEM_SIZE * 0.5, 0)))
				loose_col.append(prod.get("color", Color.GRAY))
	var mm: MultiMesh = _items.multimesh
	mm.instance_count = loose.size()
	for i in loose.size():
		mm.set_instance_transform(i, loose[i])
		mm.set_instance_color(i, loose_col[i])
	var pm: MultiMesh = _pallets.multimesh
	var lm: MultiMesh = _loads.multimesh
	pm.instance_count = pal.size()
	lm.instance_count = pal.size()
	for i in pal.size():
		pm.set_instance_transform(i, Transform3D(Basis(), pal[i] + Vector3(0, PALLET_HEIGHT * 0.5, 0)))
		pm.set_instance_color(i, Color.WHITE)
		lm.set_instance_transform(i, Transform3D(Basis(), pal[i] + Vector3(0, PALLET_HEIGHT + LOAD_HEIGHT * 0.5, 0)))
		lm.set_instance_color(i, pal_col[i])


func _cell_center(cell: Vector2i, y: float) -> Vector3:
	return Vector3((cell.x + 0.5) * cell_size, y, (cell.y + 0.5) * cell_size)


func _transparent(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


func _solid(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	return m
