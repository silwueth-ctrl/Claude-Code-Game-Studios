## Bauen, Drehen und Abreissen aller Gebäude (Werkzeug 2 und höher): Docks und Maschinen.
## Docks müssen innen am Rand eines Grundstücks stehen und richten sich selbst aus.
## Maschinen stehen irgendwo im Grundstück und werden mit R gedreht.
## Pfeile zeigen, in welche Richtung die Ware fliesst.
class_name BuildingBuilder
extends Node3D

const CLICK_TOLERANCE_PX: float = 5.0

var cell_size: float = 2.0
var data: DataRegistry
var plots: PlotGrid
var buildings: BuildingGrid
var belts: BeltSystem
var sim: Simulation
var camera_rig: CameraRig
var mode: ModeState
var tools: ToolState
## Ab dieser Auslastung grün, ab ok_ratio gelb, darunter rot (aus data/stats.json).
var good_ratio: float = 0.9
var ok_ratio: float = 0.5
var economy: Economy

var _ghost: Node3D
var _mats: Dictionary = {}
var _visuals: Dictionary = {}  # Gebäude-id -> Node3D
var _labels: Dictionary = {}  # Gebäude-id -> Label3D
var _hover_cell: Vector2i
var _has_hover: bool = false
var _right_press_pos: Vector2
var _rotation: int = 0


func _ready() -> void:
	_mats["ok"] = _transparent(Color(0.2, 0.85, 0.5, 0.45))
	_mats["bad"] = _transparent(Color(0.95, 0.25, 0.25, 0.45))
	_mats["dock_in"] = _solid(Color(0.30, 0.52, 0.58))
	_mats["dock_out"] = _solid(Color(0.66, 0.48, 0.28))
	_mats["machine"] = _solid(Color(0.55, 0.56, 0.58))
	_mats["port_in"] = _solid(Color(0.25, 0.55, 0.85))
	_mats["port_out"] = _solid(Color(0.95, 0.6, 0.2))
	_mats["arrow"] = _solid(Color(0.92, 0.92, 0.88))
	mode.changed.connect(func(_e: bool) -> void: _clear_ghost())
	tools.changed.connect(func(_t: String) -> void: _clear_ghost())


func _process(_delta: float) -> void:
	var cell: Variant = camera_rig.ground_cell_at(get_viewport().get_mouse_position(), cell_size)
	_has_hover = cell != null
	if _has_hover:
		_hover_cell = cell
	_update_ghost()
	_update_labels()


## Wird vom PlotBuilder gerufen, wenn ein Grundstück abgerissen wird: seine Gebäude verschwinden mit.
func remove_on_plot(plot_id: int) -> void:
	for id: int in buildings.ids_on_plot(plot_id):
		_remove(id)


func _unhandled_input(event: InputEvent) -> void:
	if not mode.is_edit:
		return
	var mb := event as InputEventMouseButton
	if mb != null:
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and _is_building_tool() and _has_hover:
			_try_place()
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				_right_press_pos = mb.position
			elif mb.position.distance_to(_right_press_pos) <= CLICK_TOLERANCE_PX and _remove_hovered():
				get_viewport().set_input_as_handled()
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.physical_keycode == KEY_DELETE and _remove_hovered():
		get_viewport().set_input_as_handled()
	elif key.physical_keycode == KEY_R and _is_building_tool():
		_rotation = posmod(_rotation + 1, 4)


func _is_building_tool() -> bool:
	return data.buildings.has(tools.current)


func _def() -> Dictionary:
	return data.buildings[tools.current]


## Wo das Gebäude unter der Maus stehen würde: Rechteck, Grundstück, Richtung, ob es passt.
func _placement() -> Dictionary:
	var def: Dictionary = _def()
	var is_dock: bool = def["edge"]
	var size: Vector2i = def["size"] if is_dock else BuildingGrid.rotated_size(def["size"], _rotation)
	var rect := Rect2i(_hover_cell - Vector2i(size.x / 2, size.y / 2), size)
	var plot_id: int = plots.plot_at(_hover_cell)
	var dir: Vector2i = Vector2i(0, 1) if is_dock else BuildingGrid.dir_from_rotation(_rotation)
	var ok: bool = false
	if plot_id >= 0:
		var plot_rect: Rect2i = plots.get_rect(plot_id)
		# Ins Grundstück schieben, falls es übersteht (Docks rasten so am Rand ein).
		rect.position = rect.position.clamp(plot_rect.position, plot_rect.end - size)
		ok = buildings.can_place(rect, plot_rect) and not _covers_belt(rect) \
				and (economy == null or economy.can_afford(float(def.get("cost", 0.0))))
		if is_dock:
			var inward: Vector2i = BuildingGrid.edge_inward(rect, plot_rect)
			ok = ok and inward != Vector2i.ZERO
			if inward != Vector2i.ZERO:
				dir = inward
	return {"rect": rect, "plot": plot_id, "dir": dir, "ok": ok}


func _covers_belt(rect: Rect2i) -> bool:
	for x in range(rect.position.x, rect.end.x):
		for y in range(rect.position.y, rect.end.y):
			if belts.has_belt(Vector2i(x, y)):
				return true
	return false


func _try_place() -> void:
	var p: Dictionary = _placement()
	if not p["ok"]:
		return
	if add_building(tools.current, p["rect"], p["plot"], p["dir"]) >= 0 and economy != null:
		economy.pay_build(float(_def().get("cost", 0.0)))


## Baut ein Gebäude samt Simulation, Modell und Anzeige (auch beim Laden). Gibt die id zurück.
func add_building(type_id: String, rect: Rect2i, plot_id: int, dir: Vector2i) -> int:
	if not data.buildings.has(type_id):
		return -1
	var def: Dictionary = data.buildings[type_id]
	var p: Dictionary = {"rect": rect, "dir": dir}
	var id: int = buildings.add(type_id, rect, plot_id, dir)
	match def["kind"]:
		"dock_in", "dock_out":
			sim.objects[id] = SimDock.new(def["kind"] == "dock_in", str(def.get("product", "")),
					float(def.get("rate_per_min", 0.0)), int(def.get("buffer", 10)))
		"machine":
			var rec: Dictionary = def.get("recipe", {"in": {}, "out": {}, "seconds": 1.0})
			sim.objects[id] = SimMachine.new(rec["in"], rec["out"], rec["seconds"], int(def.get("buffer", 10)))
	var v: Node3D = _make_visual(def, p["rect"], p["dir"], null)
	add_child(v)
	_visuals[id] = v
	var label := Label3D.new()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.fixed_size = true  # gleich gross, egal wie weit weg
	label.pixel_size = 0.0006
	label.font_size = 28
	label.outline_size = 8
	label.no_depth_test = true
	label.position = _rect_center(p["rect"], 4.5 if def["kind"] != "machine" else 6.0)
	add_child(label)
	_labels[id] = label
	return id


func _remove_hovered() -> bool:
	if not _has_hover:
		return false
	var id: int = buildings.building_at(_hover_cell)
	if id < 0:
		return false
	_remove(id)
	return true


func _remove(id: int) -> void:
	var type_id: String = str(buildings.get_item(id).get("type", ""))
	if economy != null and data.buildings.has(type_id):
		economy.refund_build(float(data.buildings[type_id].get("cost", 0.0)))
	buildings.remove(id)
	sim.forget(id)
	for dict: Dictionary in [_visuals, _labels]:
		if dict.has(id):
			(dict[id] as Node).queue_free()
			dict.erase(id)


func _clear_ghost() -> void:
	if _ghost:
		_ghost.queue_free()
		_ghost = null


func _update_ghost() -> void:
	if not (mode.is_edit and _is_building_tool() and _has_hover):
		_clear_ghost()
		return
	var p: Dictionary = _placement()
	var key: String = "%s|%s|%s|%s" % [tools.current, p["rect"], p["dir"], p["ok"]]
	if _ghost and _ghost.get_meta("key", "") == key:
		return
	_clear_ghost()
	_ghost = _make_visual(_def(), p["rect"], p["dir"], _mats["ok"] if p["ok"] else _mats["bad"])
	_ghost.set_meta("key", key)
	add_child(_ghost)


func _update_labels() -> void:
	for id: int in _labels:
		var l: Label3D = _labels[id]
		var o: Variant = sim.objects.get(id)
		l.modulate = Color.WHITE
		if o is SimDock:
			var d := o as SimDock
			if d.is_input:
				l.text = "Eingang: %s\n%d / %d im Puffer" % [data.product_name(d.product_id), d.buffer, d.capacity]
			else:
				l.text = "Ausgang\n%d geliefert\n%.1f pro Min" % [d.delivered, sim.rate_per_min(id)]
		elif o is SimMachine:
			var m := o as SimMachine
			var name: String = data.buildings[buildings.get_item(id)["type"]]["name"]
			var ist: float = sim.rate_per_min(id)
			var soll: float = sim.target_per_min(id)
			var ratio: float = ist / soll if soll > 0.0 else 0.0
			var product: String = data.product_name(m.recipe_out.keys()[0]) if not m.recipe_out.is_empty() else ""
			l.text = "%s\n%s %.1f / %.0f pro Min  (%d %%)\n%s\n%s" % [name, product, ist, soll,
					roundi(ratio * 100.0), _state_text(m), _inputs_text(m)]
			if not mode.is_edit or sim.time > 0.0:
				l.modulate = _ratio_color(ratio)


## Zustand in Worten: arbeitet, wartet auf welche Zutat, oder Ausgang voll.
func _state_text(m: SimMachine) -> String:
	match m.state():
		SimMachine.STATE_WAITING:
			return "wartet auf %s" % data.product_name(m.missing_input())
		SimMachine.STATE_WORKING:
			return "arbeitet %d %%" % int(m.progress_ratio() * 100.0)
		_:
			return "Ausgang voll"


## Füllstand der Eingangspuffer, z.B. "Eisenerz 4/10 · Kohle 2/10".
func _inputs_text(m: SimMachine) -> String:
	var parts: PackedStringArray = []
	for id: String in m.recipe_in:
		parts.append("%s %d/%d" % [data.product_name(id), m.in_buffer[id], m.capacity])
	return " · ".join(parts)


## Ampelfarbe zur Auslastung.
func _ratio_color(ratio: float) -> Color:
	if ratio >= good_ratio:
		return Color(0.45, 1.0, 0.55)
	if ratio >= ok_ratio:
		return Color(1.0, 0.85, 0.35)
	return Color(1.0, 0.45, 0.4)


## Baut das Grey-Box-Modell eines Gebäudes. ghost_mat != null: durchsichtige Vorschau.
func _make_visual(def: Dictionary, rect: Rect2i, dir: Vector2i, ghost_mat: StandardMaterial3D) -> Node3D:
	var root := Node3D.new()
	root.position = _rect_center(rect, 0.0)
	var sx: float = rect.size.x * cell_size
	var sz: float = rect.size.y * cell_size
	var kind: String = def["kind"]
	var m := func(key: String) -> StandardMaterial3D: return ghost_mat if ghost_mat else _mats[key]

	if kind == "machine":
		var body: StandardMaterial3D = ghost_mat if ghost_mat else _machine_mat(def)
		_add_box(root, Vector3(sx * 0.9, 3.0, sz * 0.9), Vector3(0, 1.5, 0), body)
		# Kamine aus den Daten, damit man die Maschinen auseinanderhält (Hochofen 1, Stahlwerk 2)
		var count: int = int(def.get("chimneys", 1))
		var back := Vector3(-dir.x, 0, -dir.y) * minf(sx, sz) * 0.2
		var side := Vector3(dir.y, 0, -dir.x) * minf(sx, sz) * 0.22
		for i in count:
			var chimney := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.5 if count == 1 else 0.35
			cyl.bottom_radius = 0.7 if count == 1 else 0.5
			cyl.height = 2.5
			chimney.mesh = cyl
			chimney.material_override = body
			var offset: float = 0.0 if count == 1 else (float(i) / float(count - 1) * 2.0 - 1.0)
			chimney.position = back + side * offset + Vector3(0, 4.2, 0)
			root.add_child(chimney)
		# Anschlüsse: blau hinten = Eingang, orange vorne = Ausgang
		var depth: float = (sx if dir.x != 0 else sz) * 0.45
		var fwd := Vector3(dir.x, 0, dir.y)
		var plate := Vector3(1.2, 1.2, 0.3) if dir.x == 0 else Vector3(0.3, 1.2, 1.2)
		_add_box(root, plate, fwd * depth + Vector3(0, 0.7, 0), m.call("port_out"))
		_add_box(root, plate, -fwd * depth + Vector3(0, 0.7, 0), m.call("port_in"))
		_add_arrow(root, Vector2(dir), 3.15, m.call("arrow"))
	else:
		var is_input: bool = kind == "dock_in"
		_add_box(root, Vector3(sx * 0.9, 1.6, sz * 0.9), Vector3(0, 0.8, 0),
				m.call("dock_in" if is_input else "dock_out"))
		_add_arrow(root, Vector2(dir) if is_input else -Vector2(dir), 1.7, m.call("arrow"))
		# Würfel in der Farbe der Ware, damit man Erz- und Kohle-Dock unterscheiden kann
		if is_input and data.products.has(str(def.get("product", ""))):
			var pm: StandardMaterial3D = ghost_mat if ghost_mat else _product_mat(str(def["product"]))
			_add_box(root, Vector3(0.9, 0.9, 0.9), Vector3(-dir.x, 0, -dir.y) * 0.9 + Vector3(0, 2.05, 0), pm)
	return root


func _machine_mat(def: Dictionary) -> StandardMaterial3D:
	var key: String = "m_" + str(def["id"])
	if not _mats.has(key):
		_mats[key] = _solid(Color.from_string(str(def.get("color", "")), (_mats["machine"] as StandardMaterial3D).albedo_color))
	return _mats[key]


func _product_mat(product_id: String) -> StandardMaterial3D:
	var key: String = "p_" + product_id
	if not _mats.has(key):
		_mats[key] = _solid(data.products[product_id]["color"])
	return _mats[key]


func _add_box(parent: Node3D, size: Vector3, pos: Vector3, mat: StandardMaterial3D) -> void:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)


## Flacher Pfeil (vierseitiger Kegel) in Flussrichtung, auf Höhe y.
func _add_arrow(parent: Node3D, flow: Vector2, y: float, mat: StandardMaterial3D) -> void:
	var arrow := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.9
	cone.height = 1.8
	cone.radial_segments = 4
	arrow.mesh = cone
	arrow.material_override = mat
	arrow.position.y = y
	arrow.rotation = Vector3(PI / 2.0, 0.0, 0.0)  # liegt flach, Spitze nach +z
	var holder := Node3D.new()
	holder.rotation.y = atan2(flow.x, flow.y)
	holder.add_child(arrow)
	parent.add_child(holder)


func _rect_center(rect: Rect2i, y: float) -> Vector3:
	var c := Vector2(rect.position) + Vector2(rect.size) * 0.5
	return Vector3(c.x * cell_size, y, c.y * cell_size)


func _transparent(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return mat


func _solid(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	return mat
