## Förderbänder bauen: Linksklick halten und ziehen baut eine Gerade in eine der vier Richtungen.
## Setzt eine neue Gerade an einem bestehenden Band an, wird diese Stelle automatisch zur Kurve.
## Ein einzelner Klick baut ein Stück in Richtung R. Abreissen mit Rechtsklick oder Entf.
## Kreuzt eine Gerade ein quer laufendes Band, wird dort automatisch eine Bandbrücke gebaut:
## Rampe hoch in der Zelle davor, Überführung, Rampe runter in der Zelle danach.
## Verteiler (eigenes Werkzeug): Klick setzt einen Verteiler, auf einem Band wird es zum Verteiler.
## Zeichnet auch die Ware auf allen Bändern: mit 3D-Modell (products.json "model"), sonst als
## Würfel bzw. Holzpalette mit Ladung. Der Verteiler nutzt splitter_model, wenn es das Modell gibt.
class_name BeltBuilder
extends Node3D

const CLICK_TOLERANCE_PX: float = 5.0
const TOOL_ID: String = "belt"
const ITEM_SIZE: float = 0.6
## Mass-Raster: Bandoberkante auf 0.7 m, Band 1.2 m breit, Gestell 1.6 m breit (Zelle 2 m).
const BELT_HEIGHT: float = 0.7
const BELT_WIDTH: float = 1.2
const FRAME_WIDTH: float = 1.6
const RAIL_SIZE: Vector2 = Vector2(0.2, 0.3)  # Breite, Höhe der Seitenwange
const SURFACE_THICK: float = 0.12
const LEG_SIZE: float = 0.14
const INTO_BUILDING: float = 0.35  # so weit läuft ein Band in ein Gebäude hinein (m)
const INTO_SPLITTER: float = 0.12
const PALLET_SIZE: float = 0.95
const PALLET_HEIGHT: float = 0.15
const EMPTY_PALLET_TOP: float = 0.25  # Oberkante der leeren Modell-Palette (1 m breit)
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
var _rail_mat: StandardMaterial3D
var _leg_mat: StandardMaterial3D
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
## Staplerwege: dort dürfen keine Bänder liegen (Stapler fahren am Boden). Darf null sein.
var forklifts: ForkliftSystem
## Rohrleitungen: dort dürfen keine Bänder liegen (gleiche Höhe 0.7 m). Darf null sein.
var pipes: PipeSystem
## 3D-Modell des Verteilers (aus data/belts.json), "" = Grey-Box.
var splitter_model: String = ""
## Leere Palette (aus data/belts.json): für Paletten-Waren ohne eigenes Modell, mit farbiger Ladung.
var empty_pallet_model: String = ""
const EMPTY_PALLET_KEY: String = "__leere_palette"
var _model_mms: Dictionary = {}  # Ware -> MultiMeshInstance3D mit ihrem Modell (null = kein Modell)
## Oberkante der Bandbrücke (data/belts.json bridge_height).
var bridge_height: float = 2.1
var _bridge_visuals: Dictionary = {}  # Zelle -> Node3D


func _ready() -> void:
	_belt_mat = _solid(Color(0.2, 0.21, 0.23))
	_rail_mat = _solid(Color(0.29, 0.42, 0.6))
	_leg_mat = _solid(Color(0.78, 0.8, 0.82))
	_chevron_mat = _solid(Color(0.95, 0.82, 0.35))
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
		if e.get("bridge", false):
			belts.set_bridge(e["cell"], e["dir"])
			belts.bridges[e["cell"]]["items"] = (e.get("items", []) as Array).duplicate(true)
			continue
		if e["split"]:
			belts.set_splitter(e["cell"], e["dir"])
		else:
			belts.set_belt(e["cell"], e["dir"])
		belts.cells[e["cell"]]["items"] = (e.get("items", []) as Array).duplicate(true)
		cells.append(e["cell"])
	_refresh_around(cells)
	_refresh_bridges()


## Wird gerufen, wenn ein Grundstück abgerissen wird: Bänder darauf verschwinden mit.
func remove_in_rect(rect: Rect2i) -> void:
	for cell: Vector2i in belts.bridges.keys():
		if rect.has_point(cell) and belts.has_bridge(cell):
			_remove_bridge(cell)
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
	var bridge: Array[bool] = _bridge_cells(path, dirs)
	if bridge.is_empty():
		ok = false
		bridge.resize(path.size())
	for i in path.size():
		var c: Vector2i = path[i]
		if plots.plot_at(c) != plot_id or buildings.building_at(c) >= 0 \
				or (forklifts != null and forklifts.has_track(c)) or (pipes != null and pipes.has_pipe(c)):
			ok = false
			break
		# eine bestehende Brücke wird nicht von einem Band überschrieben
		if not bridge[i] and belts.has_bridge(c):
			ok = false
			break
	var cost: float = _path_cost(path, bridge)
	if economy != null and not economy.can_afford(cost):
		ok = false
	return {"cells": path, "dirs": dirs, "ok": ok, "cost": cost, "bridge": bridge}


## Welche Zellen des Pfads Brücke werden: jede Zelle im Inneren, die ein quer laufendes Band
## (kein Verteiler) kreuzt, dazu je eine freie Rampenzelle davor und danach.
## Gibt [] zurück, wenn eine Kreuzung nicht überbrückt werden kann.
func _bridge_cells(path: Array[Vector2i], dirs: Array[Vector2i]) -> Array[bool]:
	var out: Array[bool] = []
	out.resize(path.size())
	var cross: Array[bool] = []
	cross.resize(path.size())
	for i in path.size():
		var c: Vector2i = path[i]
		if belts.has_bridge(c) and belts.bridges[c]["dir"] == dirs[i] and belts.has_belt(c):
			cross[i] = true
		elif i > 0 and i < path.size() - 1 and belts.has_belt(c) and not belts.is_splitter(c) \
				and not belts.has_bridge(c):
			var d: Vector2i = belts.cells[c]["dir"]
			cross[i] = d.x * dirs[i].x + d.y * dirs[i].y == 0
	for i in path.size():
		if not cross[i]:
			continue
		out[i] = true
		for j: int in [i - 1, i + 1]:
			if j < 0 or j >= path.size():
				return []
			if cross[j]:
				continue
			var r: Vector2i = path[j]
			var same_bridge: bool = belts.has_bridge(r) and belts.bridges[r]["dir"] == dirs[i]
			if belts.has_belt(r) or (belts.has_bridge(r) and not same_bridge):
				return []  # Rampe braucht eine freie Zelle
			out[j] = true
	return out


## Kosten für die neuen Bandstücke und Brückenzellen eines Pfads (Bestehendes kostet nichts).
func _path_cost(path: Array[Vector2i], bridge: Array[bool] = []) -> float:
	if economy == null:
		return 0.0
	var total: float = 0.0
	for i in path.size():
		var c: Vector2i = path[i]
		if i < bridge.size() and bridge[i]:
			if not belts.has_bridge(c):
				total += economy.bridge_cost
		elif not belts.has_belt(c):
			total += economy.belt_cost
	return total


func _build(p: Dictionary) -> void:
	if not p["ok"]:
		return
	var cells: Array[Vector2i] = p["cells"]
	if economy != null and not economy.pay_build(float(p.get("cost", 0.0))):
		return
	var bridge: Array[bool] = p.get("bridge", [] as Array[bool])
	for i in cells.size():
		if i < bridge.size() and bridge[i]:
			belts.set_bridge(cells[i], p["dirs"][i])
		else:
			belts.set_belt(cells[i], p["dirs"][i])
	_refresh_around(cells)
	_refresh_bridges()


## Verteiler an einer Zelle: auf einem Band behält er dessen Richtung, sonst gilt R.
func _splitter_ok(cell: Vector2i) -> bool:
	return plots.plot_at(cell) >= 0 and buildings.building_at(cell) < 0 and not belts.is_splitter(cell) \
			and not belts.has_bridge(cell) \
			and (forklifts == null or not forklifts.has_track(cell)) and (pipes == null or not pipes.has_pipe(cell)) \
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
	if _has_hover and belts.has_bridge(_hover_cell):
		_remove_bridge(_hover_cell)
		return true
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


## Reisst die ganze Brücke ab, zu der cell gehört (Rampen und Überführung), samt Ware darauf.
func _remove_bridge(cell: Vector2i) -> void:
	var run: Array[Vector2i] = belts.bridge_run(cell)
	for c: Vector2i in run:
		if economy != null:
			economy.refund_build(economy.bridge_cost)
		belts.remove_bridge(c)
	_refresh_around(run)
	_refresh_bridges()


## Baut die Bilder aller Brücken neu (es gibt wenige, das ist billig).
func _refresh_bridges() -> void:
	for c: Vector2i in _bridge_visuals:
		(_bridge_visuals[c] as Node3D).queue_free()
	_bridge_visuals.clear()
	for c: Vector2i in belts.bridges:
		_bridge_visuals[c] = _make_bridge(c, belts.bridges[c]["dir"], belts.bridge_slope(c), null)
		add_child(_bridge_visuals[c])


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


## Baut die Bänder rund um ein Gebäude neu (es wurde gebaut oder abgerissen).
func refresh_rect(rect: Rect2i) -> void:
	var cells: Array[Vector2i] = []
	for x in range(rect.position.x - 1, rect.end.x + 1):
		for y in range(rect.position.y - 1, rect.end.y + 1):
			cells.append(Vector2i(x, y))
	_refresh_around(cells)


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
	var bridge: Array[bool] = p["bridge"]
	for i in cells.size():
		var mat: StandardMaterial3D = _ok_mat if p["ok"] else _bad_mat
		var g: Node3D
		if bridge[i]:
			var slope: int = 0
			if not belts.has_belt(cells[i]):
				var prev: bool = i > 0 and bridge[i - 1]
				var next: bool = i + 1 < cells.size() and bridge[i + 1]
				slope = 0 if prev and next else (1 if next else -1)
			g = _make_bridge(cells[i], p["dirs"][i], slope, mat)
		else:
			g = _make_belt(cells[i], p["dirs"][i], mat)
		add_child(g)
		_ghosts.append(g)


## Bandstück einer Zelle im Mass-Raster: dunkles Band (Oberkante 0.7 m) zwischen blauen
## Seitenwangen, darunter Stützbeine. Jede Zellseite ist offen (Ware läuft hier rein oder raus)
## oder zu (Wange). Offen sind: vorne, die Einlaufseite und jede Seite, von der ein anderes Band
## oder ein Verteiler zuliefert. So werden Geraden, Kurven und seitliche Einmündungen sauber
## verbunden. Grenzt eine offene Seite an ein Gebäude oder einen Verteiler, läuft das Band ein
## Stück hinein; an einem offenen Ende ohne Anschluss sitzt eine Umlenkrolle.
func _make_belt(cell: Vector2i, dir: Vector2i, ghost_mat: StandardMaterial3D,
		in_dir: Vector2i = Vector2i.ZERO) -> Node3D:
	if in_dir == Vector2i.ZERO:
		in_dir = dir
	var surf: StandardMaterial3D = ghost_mat if ghost_mat else _belt_mat
	var rail: StandardMaterial3D = ghost_mat if ghost_mat else _rail_mat
	var leg: StandardMaterial3D = ghost_mat if ghost_mat else _leg_mat
	var root := Node3D.new()
	root.position = _cell_center(cell, 0.0)
	var open: Array[Vector2i] = [dir, -in_dir]
	if ghost_mat == null:
		for f: Vector2i in belts.feeders(cell):
			if not open.has(-f):
				open.append(-f)
	for e: Vector2i in open:
		_belt_arm(root, cell, e, open, e == dir, surf, rail, ghost_mat == null)
	for e: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if not open.has(e):
			_belt_wall(root, e, open, rail)
	# Mittelfeld, damit sich die Arme ohne Lücke treffen
	var surf_y: float = BELT_HEIGHT - SURFACE_THICK * 0.5
	_add_box_to(root, Vector3(BELT_WIDTH, SURFACE_THICK, BELT_WIDTH), Vector3(0, surf_y, 0), surf)
	_legs(root, Vector3(dir.y, 0, -dir.x), leg)
	var chevron := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.3
	cone.height = 0.5
	cone.radial_segments = 3
	chevron.mesh = cone
	chevron.material_override = ghost_mat if ghost_mat else _chevron_mat
	chevron.rotation = Vector3(PI / 2.0, 0.0, 0.0)  # Spitze in Laufrichtung (+z lokal)
	chevron.scale = Vector3(1.0, 1.0, 0.1)
	chevron.position.y = BELT_HEIGHT + 0.01
	var holder := Node3D.new()
	holder.rotation.y = atan2(float(dir.x), float(dir.y))
	if in_dir != dir:
		holder.position = Vector3(dir.x, 0, dir.y) * cell_size * 0.25
	holder.add_child(chevron)
	root.add_child(holder)
	return root


## Bandarm von der Mitte zur offenen Seite e. Neben dem Arm, wo die Nachbarseite auch offen ist,
## sitzt ein kurzes Wangenstück bis zur Innenecke. Ragt in Gebäude und Verteiler hinein.
func _belt_arm(root: Node3D, cell: Vector2i, e: Vector2i, open: Array[Vector2i], is_out: bool,
		surf: StandardMaterial3D, rail: StandardMaterial3D, real: bool) -> void:
	var h: float = cell_size * 0.5
	var r: float = (FRAME_WIDTH - RAIL_SIZE.x) * 0.5
	var w2: float = BELT_WIDTH * 0.5
	var e3 := Vector3(e.x, 0, e.y)
	var surf_y: float = BELT_HEIGHT - SURFACE_THICK * 0.5
	var rail_y: float = BELT_HEIGHT - 0.12 + RAIL_SIZE.y * 0.5
	var reach: float = h
	var n: Vector2i = cell + e
	var next_to_belt: bool = belts.occupied(n)
	if real and buildings != null and buildings.building_at(n) >= 0:
		reach = h + INTO_BUILDING
	elif real and belts.is_splitter(n):
		reach = h + INTO_SPLITTER
	_segment(root, e3 * w2, e3 * reach, BELT_WIDTH, SURFACE_THICK, surf_y, surf)
	for p: Vector2i in [Vector2i(e.y, -e.x), Vector2i(-e.y, e.x)]:
		var p3 := Vector3(p.x, 0, p.y)
		if open.has(p):
			_segment(root, p3 * r + e3 * r, p3 * r + e3 * reach, RAIL_SIZE.x, RAIL_SIZE.y, rail_y, rail)
		elif reach > h:
			_segment(root, p3 * r + e3 * h, p3 * r + e3 * reach, RAIL_SIZE.x, RAIL_SIZE.y, rail_y, rail)
	if real and reach == h and not next_to_belt:
		# offenes Ende: Umlenkrolle quer zum Band
		var roller := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = SURFACE_THICK * 0.75
		cyl.bottom_radius = SURFACE_THICK * 0.75
		cyl.height = BELT_WIDTH
		roller.mesh = cyl
		roller.material_override = surf
		roller.position = e3 * (h - SURFACE_THICK * 0.75) + Vector3(0, surf_y, 0)
		roller.rotation = Vector3(0, 0, PI / 2.0) if e.x == 0 else Vector3(PI / 2.0, 0, 0)
		root.add_child(roller)


## Wange an einer geschlossenen Seite e: reicht bis an den Zellrand, wo die Nachbarseite offen ist,
## sonst bis zur Ecke.
func _belt_wall(root: Node3D, e: Vector2i, open: Array[Vector2i], rail: StandardMaterial3D) -> void:
	var h: float = cell_size * 0.5
	var r: float = (FRAME_WIDTH - RAIL_SIZE.x) * 0.5
	var e3 := Vector3(e.x, 0, e.y)
	var rail_y: float = BELT_HEIGHT - 0.12 + RAIL_SIZE.y * 0.5
	var p := Vector2i(e.y, -e.x)
	var p3 := Vector3(p.x, 0, p.y)
	var a: float = h if open.has(p) else r + RAIL_SIZE.x * 0.5
	var b: float = h if open.has(-p) else r + RAIL_SIZE.x * 0.5
	_segment(root, e3 * r + p3 * a, e3 * r - p3 * b, RAIL_SIZE.x, RAIL_SIZE.y, rail_y, rail)


## Kasten zwischen zwei Punkten am Boden (a, b), Breite quer dazu, Höhe, Mittelpunkt auf Höhe y.
func _segment(parent: Node3D, a: Vector3, b: Vector3, width: float, height: float, y: float,
		mat: StandardMaterial3D) -> void:
	var d: Vector3 = b - a
	var length: float = d.length()
	var along_x: bool = absf(d.x) > absf(d.z)
	var size := Vector3(length, height, width) if along_x else Vector3(width, height, length)
	_add_box_to(parent, size, (a + b) * 0.5 + Vector3(0, y, 0), mat)


## Zwei Stützbeine unter den Wangen in der Zellmitte, mit Querstrebe.
func _legs(parent: Node3D, side: Vector3, mat: StandardMaterial3D) -> void:
	var r: float = (FRAME_WIDTH - RAIL_SIZE.x) * 0.5
	var leg_h: float = BELT_HEIGHT - 0.12
	for sgn: float in [-1.0, 1.0]:
		_add_box_to(parent, Vector3(LEG_SIZE, leg_h, LEG_SIZE), side * r * sgn + Vector3(0, leg_h * 0.5, 0), mat)
	_segment(parent, -side * r, side * r, LEG_SIZE * 0.7, LEG_SIZE * 0.7, 0.2, mat)


## Brückenzelle: Band mit Wangen von Höhe y0 am Zelleingang bis y1 am Ausgang.
## Rampen stehen auf Stützen; die Überführung spannt frei über das Band darunter.
func _make_bridge(cell: Vector2i, dir: Vector2i, slope: int, ghost_mat: StandardMaterial3D) -> Node3D:
	var surf: StandardMaterial3D = ghost_mat if ghost_mat else _belt_mat
	var rail: StandardMaterial3D = ghost_mat if ghost_mat else _rail_mat
	var leg: StandardMaterial3D = ghost_mat if ghost_mat else _leg_mat
	var y0: float = _bridge_y(slope, 0.0)
	var y1: float = _bridge_y(slope, 1.0)
	var root := Node3D.new()
	root.position = _cell_center(cell, 0.0)
	root.rotation.y = atan2(float(dir.x), float(dir.y))  # lokal +z = Laufrichtung
	var tilt := Node3D.new()
	var dh: float = y1 - y0
	tilt.position.y = (y0 + y1) * 0.5
	tilt.rotation.x = -atan2(dh, cell_size)
	root.add_child(tilt)
	var length: float = sqrt(cell_size * cell_size + dh * dh) + 0.02
	var r: float = (FRAME_WIDTH - RAIL_SIZE.x) * 0.5
	_add_box_to(tilt, Vector3(BELT_WIDTH, SURFACE_THICK, length), Vector3(0, -SURFACE_THICK * 0.5, 0), surf)
	# Träger unter dem Band und Wangen links und rechts
	_add_box_to(tilt, Vector3(FRAME_WIDTH, 0.14, length), Vector3(0, -SURFACE_THICK - 0.07, 0), rail)
	for sgn: float in [-1.0, 1.0]:
		_add_box_to(tilt, Vector3(RAIL_SIZE.x, RAIL_SIZE.y, length), Vector3(r * sgn, RAIL_SIZE.y * 0.5 - 0.12, 0), rail)
	if slope != 0:
		# Stützen am hohen Ende der Rampe
		var z: float = cell_size * 0.5 * float(slope) * 0.8
		var h: float = maxf(y0, y1) - 0.3
		for sgn: float in [-1.0, 1.0]:
			_add_box_to(root, Vector3(LEG_SIZE, h, LEG_SIZE), Vector3(r * sgn, h * 0.5, z), leg)
		_add_box_to(root, Vector3(FRAME_WIDTH, LEG_SIZE * 0.7, LEG_SIZE * 0.7), Vector3(0, h * 0.5, z), leg)
	var chevron := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.3
	cone.height = 0.5
	cone.radial_segments = 3
	chevron.mesh = cone
	chevron.material_override = ghost_mat if ghost_mat else _chevron_mat
	chevron.rotation = Vector3(PI / 2.0, 0.0, 0.0)
	chevron.scale = Vector3(1.0, 1.0, 0.1)
	chevron.position.y = 0.01
	tilt.add_child(chevron)
	return root


## Höhe der Bandoberfläche auf einer Brückenzelle an Stelle t (0 = Eingang, 1 = Ausgang).
func _bridge_y(slope: int, t: float) -> float:
	match slope:
		1:
			return lerpf(BELT_HEIGHT, bridge_height, t)
		-1:
			return lerpf(bridge_height, BELT_HEIGHT, t)
	return bridge_height


## Verteiler: kleine Box auf einer Zelle mit Öffnungen auf allen vier Seiten,
## in jeder Öffnung hängt ein Vorhang aus Kunststoff-Streifen. Ein kleiner Pfeil oben zeigt den Einlauf.
func _make_splitter(cell: Vector2i, dir: Vector2i, ghost_mat: StandardMaterial3D) -> Node3D:
	if not splitter_model.is_empty() and ResourceLoader.exists(splitter_model):
		return _make_splitter_model(cell, dir, ghost_mat)
	var root := Node3D.new()
	root.position = _cell_center(cell, 0.0)
	var body: StandardMaterial3D = ghost_mat if ghost_mat else _split_mat
	var w: float = cell_size * 0.85  # Aussenmass der Box
	var post: float = 0.3  # Eckpfosten
	var open_h: float = 1.5  # Öffnung vom Boden bis hier (Ware bis 0.6 m hoch passt durch)
	var roof: float = 0.35
	# Band-Boden innen auf 0.7 m, damit die Ware sichtbar durchläuft
	_add_box_to(root, Vector3(w - 0.02, BELT_HEIGHT, w - 0.02), Vector3(0, BELT_HEIGHT * 0.5, 0),
			ghost_mat if ghost_mat else _belt_mat)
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


## Verteiler als 3D-Modell: füllt 90 % der Zelle, steht auf dem Boden, Pfeil auf dem Dach.
func _make_splitter_model(cell: Vector2i, dir: Vector2i, ghost_mat: StandardMaterial3D) -> Node3D:
	var root := Node3D.new()
	root.position = _cell_center(cell, 0.0)
	var model: Node3D = (load(splitter_model) as PackedScene).instantiate()
	var box := AABB()
	var meshes: Array[Node] = model.find_children("*", "MeshInstance3D", true, false)
	for i in meshes.size():
		var mi := meshes[i] as MeshInstance3D
		box = mi.get_aabb() if i == 0 else box.merge(mi.get_aabb())
		if ghost_mat:
			mi.material_override = ghost_mat
	var s: float = cell_size * 0.9 / maxf(maxf(box.size.x, box.size.z), 0.001)
	var c: Vector3 = box.get_center()
	model.position = Vector3(-c.x, -box.position.y, -c.z) * s
	model.scale = Vector3.ONE * s
	root.add_child(model)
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
	chevron.position = Vector3(0, box.size.y * s + 0.05, 0)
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


func _draw_items() -> void:
	var loose: Array[Transform3D] = []
	var loose_col: Array[Color] = []
	var pal: Array[Vector3] = []
	var pal_col: Array[Color] = []
	var modeled: Dictionary = {}  # Ware -> Array[Transform3D]
	var loads_on_model: Array[Vector3] = []  # Ladung auf einer leeren Modell-Palette
	var loads_on_model_col: Array[Color] = []
	var entries: Array = []  # [Position, Laufrichtung, Ware]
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
			entries.append([_cell_center(cell, BELT_HEIGHT) + Vector3(offset.x, 0.0, offset.y),
					in_dir if t < 0.5 else out_dir, str(it["p"])])
	for cell: Vector2i in belts.bridges:
		var br: Dictionary = belts.bridges[cell]
		var bd := Vector2(br["dir"] as Vector2i)
		var slope: int = belts.bridge_slope(cell)
		for it: Dictionary in br["items"]:
			var t: float = float(it["t"])
			var off: Vector2 = bd * (t - 0.5) * cell_size
			entries.append([_cell_center(cell, _bridge_y(slope, t)) + Vector3(off.x, 0.0, off.y), bd, str(it["p"])])
	for en: Array in entries:
		var base: Vector3 = en[0]
		var flow: Vector2 = en[1]
		var pid: String = en[2]
		var prod: Dictionary = data.products.get(pid, {})
		if _model_mm(pid) != null:
			var size: float = PALLET_SIZE if data.is_pallet(pid) else 1.0
			var basis := Basis(Vector3.UP, atan2(-flow.y, flow.x)).scaled(Vector3.ONE * size)
			if not modeled.has(pid):
				modeled[pid] = []
			(modeled[pid] as Array).append(Transform3D(basis, base))
		elif not str(prod.get("pallet_of", "")).is_empty() and _model_mm(EMPTY_PALLET_KEY) != null:
			var pb := Basis(Vector3.UP, atan2(-flow.y, flow.x)).scaled(Vector3.ONE * PALLET_SIZE)
			if not modeled.has(EMPTY_PALLET_KEY):
				modeled[EMPTY_PALLET_KEY] = []
			(modeled[EMPTY_PALLET_KEY] as Array).append(Transform3D(pb, base))
			var load_of: Dictionary = data.products.get(str(prod["pallet_of"]), prod)
			loads_on_model.append(base)
			loads_on_model_col.append(load_of.get("color", Color.GRAY))
		elif not str(prod.get("pallet_of", "")).is_empty():
			pal.append(base)
			var inner: Dictionary = data.products.get(str(prod["pallet_of"]), prod)
			pal_col.append(inner.get("color", Color.GRAY))
		else:
			loose.append(Transform3D(Basis(), base + Vector3(0, ITEM_SIZE * 0.5, 0)))
			loose_col.append(prod.get("color", Color.GRAY))
	for pid: String in _model_mms:
		var mmi: MultiMeshInstance3D = _model_mms[pid]
		if mmi == null:
			continue
		var list: Array = modeled.get(pid, [])
		mmi.multimesh.instance_count = list.size()
		for i in list.size():
			mmi.multimesh.set_instance_transform(i, list[i])
	var mm: MultiMesh = _items.multimesh
	mm.instance_count = loose.size()
	for i in loose.size():
		mm.set_instance_transform(i, loose[i])
		mm.set_instance_color(i, loose_col[i])
	var pm: MultiMesh = _pallets.multimesh
	var lm: MultiMesh = _loads.multimesh
	pm.instance_count = pal.size()
	lm.instance_count = pal.size() + loads_on_model.size()
	for i in pal.size():
		pm.set_instance_transform(i, Transform3D(Basis(), pal[i] + Vector3(0, PALLET_HEIGHT * 0.5, 0)))
		pm.set_instance_color(i, Color.WHITE)
		lm.set_instance_transform(i, Transform3D(Basis(), pal[i] + Vector3(0, PALLET_HEIGHT + LOAD_HEIGHT * 0.5, 0)))
		lm.set_instance_color(i, pal_col[i])
	for j in loads_on_model.size():
		var top: float = EMPTY_PALLET_TOP * PALLET_SIZE
		lm.set_instance_transform(pal.size() + j,
				Transform3D(Basis(), loads_on_model[j] + Vector3(0, top + LOAD_HEIGHT * 0.5, 0)))
		lm.set_instance_color(pal.size() + j, loads_on_model_col[j])


## MultiMesh mit dem 3D-Modell einer Ware (einmal geladen), oder null, wenn sie keins hat.
## Die Modelle sind normiert: Mitte unten im Ursprung, Paletten 1 m breit.
func _model_mm(pid: String) -> MultiMeshInstance3D:
	if _model_mms.has(pid):
		return _model_mms[pid]
	var mmi: MultiMeshInstance3D = null
	var path: String = empty_pallet_model if pid == EMPTY_PALLET_KEY else str(data.products.get(pid, {}).get("model", ""))
	if not path.is_empty() and ResourceLoader.exists(path):
		var inst: Node = (load(path) as PackedScene).instantiate()
		var meshes: Array[Node] = inst.find_children("*", "MeshInstance3D", true, false)
		if not meshes.is_empty():
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = (meshes[0] as MeshInstance3D).mesh
			mmi = MultiMeshInstance3D.new()
			mmi.multimesh = mm
			add_child(mmi)
		inst.free()
	_model_mms[pid] = mmi
	return mmi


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
