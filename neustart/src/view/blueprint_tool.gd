## Blaupausen speichern und platzieren (Edit-Modus).
## B über einem Grundstück: Namen eingeben, Enter speichert den Aufbau als Blaupause.
## P: Liste der Blaupausen mit Preis. "Platzieren" zeigt eine Vorschau an der Maus,
## Linksklick baut eine unabhängige Kopie (Grundstück, Gebäude, Bänder, Wege, Stapler, Rohre),
## Rechtsklick oder Esc bricht ab. Gespeichert in user://blaupausen.json.
class_name BlueprintTool
extends Node3D

const TOOL_ID: String = "blueprint"

var cell_size: float = 2.0
var file: String = "user://blaupausen.json"
var plot_builder: PlotBuilder
var docks: BuildingBuilder
var belt_builder: BeltBuilder
var track_builder: TrackBuilder
var pipe_builder: PipeBuilder
var camera_rig: CameraRig
var mode: ModeState
var tools: ToolState
var economy: Economy
var data: DataRegistry

## Alle Blaupausen (Dictionaries aus Blueprint.capture).
var blueprints: Array = []
var _active: int = -1
var _hover_cell: Vector2i
var _has_hover: bool = false
var _ghost: Node3D
var _ghost_ok: bool = true
var _ok_mat: StandardMaterial3D
var _bad_mat: StandardMaterial3D
var _ui: CanvasLayer
var _list_panel: PanelContainer
var _list_box: VBoxContainer
var _save_panel: PanelContainer
var _name_edit: LineEdit
var _save_plot: int = -1
var _toast: Label
var _toast_left: float = 0.0


func _ready() -> void:
	_ok_mat = _transparent(Color(0.2, 0.85, 0.5, 0.35))
	_bad_mat = _transparent(Color(0.95, 0.25, 0.25, 0.35))
	tools.names[TOOL_ID] = "Blaupause"
	_build_ui()
	load_file()
	mode.changed.connect(func(e: bool) -> void:
		if not e:
			_close_all())
	tools.changed.connect(func(t: String) -> void:
		if t != TOOL_ID:
			_active = -1
			_clear_ghost())


func _process(delta: float) -> void:
	var cell: Variant = camera_rig.ground_cell_at(get_viewport().get_mouse_position(), cell_size)
	_has_hover = cell != null
	if _has_hover:
		_hover_cell = cell
	_update_ghost()
	if _toast_left > 0.0:
		_toast_left -= delta
		_toast.modulate.a = clampf(_toast_left, 0.0, 1.0)


func _unhandled_input(event: InputEvent) -> void:
	if not mode.is_edit:
		return
	var mb := event as InputEventMouseButton
	if mb != null and tools.current == TOOL_ID and _active >= 0:
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			place(_active, _origin())
			get_viewport().set_input_as_handled()
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
			tools.select(ToolState.PLOT)
			get_viewport().set_input_as_handled()
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or key.ctrl_pressed:
		return
	if key.physical_keycode == KEY_B and _has_hover and plot_builder.grid.plot_at(_hover_cell) >= 0:
		_open_save(plot_builder.grid.plot_at(_hover_cell))
		get_viewport().set_input_as_handled()
	elif key.physical_keycode == KEY_P:
		_list_panel.visible = not _list_panel.visible
		if _list_panel.visible:
			_fill_list()
		get_viewport().set_input_as_handled()
	elif key.physical_keycode == KEY_ESCAPE and (tools.current == TOOL_ID or _list_panel.visible):
		_close_all()
		get_viewport().set_input_as_handled()


## Speichert den Aufbau eines Grundstücks als Blaupause.
func save_plot(plot_id: int, name: String) -> Dictionary:
	var rect: Rect2i = plot_builder.grid.get_rect(plot_id)
	var bp: Dictionary = Blueprint.capture(name, rect, docks.buildings, plot_id, belt_builder.belts,
			track_builder.forklifts if track_builder else null, pipe_builder.pipes if pipe_builder else null)
	blueprints.append(bp)
	save_file()
	return bp


## Preis einer Kopie.
func price(i: int) -> float:
	return Blueprint.cost(blueprints[i], data, economy, docks.tier_cost_factor,
			track_builder.track_cost if track_builder else 0.0, track_builder.forklift_cost if track_builder else 0.0,
			pipe_builder.pipe_cost if pipe_builder else 0.0)


## Baut eine Kopie mit linker oberer Ecke bei origin. Gibt die Grundstücks-id zurück oder -1.
func place(i: int, origin: Vector2i) -> int:
	var bp: Dictionary = blueprints[i]
	var w: Dictionary = Blueprint.at(bp, origin)
	var cost: float = price(i)
	if not plot_builder.can_build(w["plot"]) or (economy != null and not economy.can_afford(cost)):
		_show("Hier passt die Blaupause nicht hin" if not plot_builder.can_build(w["plot"]) else "Zu wenig Geld")
		return -1
	var plot_id: int = plot_builder.place_plot(w["plot"])
	if plot_id < 0:
		return -1
	if economy != null:
		economy.pay_build(cost)
	for b: Dictionary in w["buildings"]:
		if docks.buildings.can_place(b["rect"], w["plot"]):
			var id: int = docks.add_building(b["type"], b["rect"], plot_id, b["dir"])
			if id >= 0:
				docks.apply_tier(id, int(b["tier"]))
	belt_builder.restore(w["belts"])
	if track_builder != null:
		for c: Vector2i in w["tracks"]:
			track_builder.forklifts.set_track(c)
		track_builder._refresh(w["tracks"])
		for c: Vector2i in w["forklifts"]:
			track_builder.forklifts.add_forklift(c)
	if pipe_builder != null:
		for c: Vector2i in w["pipes"]:
			pipe_builder.pipes.set_pipe(c)
		pipe_builder._refresh(w["pipes"])
	_show("%s platziert (%s)" % [bp.get("name", "Blaupause"), economy.format(cost) if economy else ""])
	return plot_id


func load_file() -> void:
	blueprints.clear()
	if not FileAccess.file_exists(file):
		return
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(file))
	if d is Dictionary and d.get("blueprints") is Array:
		for e: Variant in d["blueprints"]:
			if e is Dictionary and e.get("size") is Array:
				blueprints.append(e)


func save_file() -> void:
	var f := FileAccess.open(file, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"version": 1, "blueprints": blueprints}))
		f.close()


func _origin() -> Vector2i:
	var s: Array = blueprints[_active]["size"]
	return _hover_cell - Vector2i(int(s[0]) / 2, int(s[1]) / 2)


func _select(i: int) -> void:
	_active = i
	_list_panel.visible = false
	_clear_ghost()
	tools.select(TOOL_ID)
	_ghost = _make_ghost(blueprints[i])
	add_child(_ghost)


func _close_all() -> void:
	_list_panel.visible = false
	_save_panel.visible = false
	if tools.current == TOOL_ID:
		tools.select(ToolState.PLOT)


func _update_ghost() -> void:
	if _ghost == null:
		return
	_ghost.visible = mode.is_edit and _has_hover and tools.current == TOOL_ID
	if not _ghost.visible:
		return
	var o: Vector2i = _origin()
	_ghost.position = Vector3(o.x * cell_size, 0, o.y * cell_size)
	var ok: bool = plot_builder.can_build(Blueprint.plot_rect(blueprints[_active], o)) \
			and (economy == null or economy.can_afford(price(_active)))
	if ok != _ghost_ok:
		_ghost_ok = ok
		for c: Node in _ghost.get_children():
			(c as MeshInstance3D).material_override = _ok_mat if ok else _bad_mat


## Vorschau: Grundstücksplatte und Gebäude als durchsichtige Klötze.
func _make_ghost(bp: Dictionary) -> Node3D:
	var root := Node3D.new()
	var w: Dictionary = Blueprint.at(bp, Vector2i.ZERO)
	var pr: Rect2i = w["plot"]
	_box(root, Vector3(pr.size.x * cell_size, 0.12, pr.size.y * cell_size), _center(pr, 0.06))
	for b: Dictionary in w["buildings"]:
		var r: Rect2i = b["rect"]
		_box(root, Vector3(r.size.x * cell_size * 0.9, 1.6, r.size.y * cell_size * 0.9), _center(r, 0.8))
	for e: Dictionary in w["belts"]:
		_box(root, Vector3(cell_size * 0.6, 0.7, cell_size * 0.6), _center(Rect2i(e["cell"], Vector2i.ONE), 0.35))
	for c: Vector2i in w["pipes"]:
		_box(root, Vector3(cell_size * 0.3, 0.3, cell_size * 0.3), _center(Rect2i(c, Vector2i.ONE), 0.7))
	_ghost_ok = true
	return root


func _clear_ghost() -> void:
	if _ghost != null:
		_ghost.queue_free()
		_ghost = null


func _box(parent: Node3D, size: Vector3, pos: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _ok_mat
	mi.position = pos
	parent.add_child(mi)


func _center(r: Rect2i, y: float) -> Vector3:
	return Vector3((r.position.x + r.size.x * 0.5) * cell_size, y, (r.position.y + r.size.y * 0.5) * cell_size)


func _transparent(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


# ---------- Oberfläche ----------

func _build_ui() -> void:
	_ui = CanvasLayer.new()
	add_child(_ui)
	_list_panel = PanelContainer.new()
	_list_panel.add_theme_stylebox_override("panel", UiStyle.glass())
	_list_panel.set_anchors_preset(Control.PRESET_CENTER)
	_list_panel.position = Vector2(-220, -180)
	_list_panel.custom_minimum_size = Vector2(440, 0)
	_list_panel.visible = false
	_ui.add_child(_list_panel)
	_list_box = VBoxContainer.new()
	_list_box.add_theme_constant_override("separation", 6)
	_list_panel.add_child(_list_box)

	_save_panel = PanelContainer.new()
	_save_panel.add_theme_stylebox_override("panel", UiStyle.glass())
	_save_panel.set_anchors_preset(Control.PRESET_CENTER)
	_save_panel.position = Vector2(-180, -60)
	_save_panel.custom_minimum_size = Vector2(360, 0)
	_save_panel.visible = false
	_ui.add_child(_save_panel)
	var sv := VBoxContainer.new()
	_save_panel.add_child(sv)
	var t := Label.new()
	t.text = "Fabrik als Blaupause speichern"
	t.add_theme_font_size_override("font_size", 17)
	sv.add_child(t)
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Name der Blaupause"
	_name_edit.text_submitted.connect(func(_s: String) -> void: _confirm_save())
	sv.add_child(_name_edit)
	var row := HBoxContainer.new()
	sv.add_child(row)
	var ok := Button.new()
	ok.text = "Speichern (Enter)"
	ok.pressed.connect(_confirm_save)
	row.add_child(ok)
	var cancel := Button.new()
	cancel.text = "Abbrechen (Esc)"
	cancel.pressed.connect(func() -> void: _save_panel.visible = false)
	row.add_child(cancel)
	_name_edit.gui_input.connect(func(ev: InputEvent) -> void:
		var k := ev as InputEventKey
		if k != null and k.pressed and k.physical_keycode == KEY_ESCAPE:
			_save_panel.visible = false
			_name_edit.release_focus())

	_toast = Label.new()
	_toast.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_toast.position = Vector2(-300, -110)
	_toast.size = Vector2(600, 30)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.add_theme_font_size_override("font_size", 18)
	_toast.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	_toast.modulate.a = 0.0
	_ui.add_child(_toast)


func _open_save(plot_id: int) -> void:
	_save_plot = plot_id
	_name_edit.text = "Fabrik %d" % (blueprints.size() + 1)
	_save_panel.visible = true
	_name_edit.grab_focus()
	_name_edit.select_all()


func _confirm_save() -> void:
	if _save_plot < 0 or plot_builder.grid.get_rect(_save_plot).size == Vector2i.ZERO:
		_save_panel.visible = false
		return
	var name: String = _name_edit.text.strip_edges()
	if name.is_empty():
		name = "Fabrik %d" % (blueprints.size() + 1)
	var bp: Dictionary = save_plot(_save_plot, name)
	_save_panel.visible = false
	_name_edit.release_focus()
	_show("Blaupause \"%s\" gespeichert (%d Gebäude). P zeigt alle." % [name, (bp["buildings"] as Array).size()])


func _fill_list() -> void:
	for c: Node in _list_box.get_children():
		c.queue_free()
	var t := Label.new()
	t.text = "Blaupausen"
	t.add_theme_font_size_override("font_size", 18)
	_list_box.add_child(t)
	if blueprints.is_empty():
		var e := Label.new()
		e.text = "Noch keine. Im Edit-Modus Maus über ein Grundstück, Taste B."
		_list_box.add_child(e)
	for i in blueprints.size():
		var bp: Dictionary = blueprints[i]
		var row := HBoxContainer.new()
		var l := Label.new()
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.text = "%s   %d × %d, %d Gebäude, %s" % [bp.get("name", "?"), int(bp["size"][0]), int(bp["size"][1]),
				(bp.get("buildings", []) as Array).size(), economy.format(price(i)) if economy else ""]
		row.add_child(l)
		var place_btn := Button.new()
		place_btn.text = "Platzieren"
		place_btn.pressed.connect(_select.bind(i))
		row.add_child(place_btn)
		var del := Button.new()
		del.text = "Löschen"
		del.pressed.connect(func() -> void:
			blueprints.remove_at(i)
			save_file()
			_fill_list())
		row.add_child(del)
		_list_box.add_child(row)
	var hint := Label.new()
	hint.text = "Platzieren: Linksklick baut eine Kopie, Rechtsklick oder Esc bricht ab."
	hint.add_theme_color_override("font_color", Color(0.65, 0.7, 0.75))
	_list_box.add_child(hint)


func _show(text: String) -> void:
	_toast.text = text
	_toast_left = 3.0
