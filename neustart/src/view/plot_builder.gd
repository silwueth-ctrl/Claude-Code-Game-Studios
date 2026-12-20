## Aufziehen und Abreissen von Fabrik-Grundstücken im Edit-Modus.
## Linksklick halten und ziehen zieht ein Rechteck auf, Loslassen baut es
## (grün = passt, rot = zu klein, zu gross, überlappt oder ausserhalb).
## Rechtsklick ohne Ziehen oder Entf auf einem Grundstück reisst es ab.
class_name PlotBuilder
extends Node3D

## Maus darf sich beim Rechtsklick höchstens so weit bewegen, sonst gilt es als Kamera-Ziehen.
const CLICK_TOLERANCE_PX: float = 5.0

var cell_size: float = 2.0
var grid: PlotGrid
var catalog: PlotCatalog
var camera_rig: CameraRig
var mode: ModeState
var tools: ToolState
## Wird gerufen, bevor ein Grundstück verschwindet (z. B. damit seine Docks mit abgerissen werden).
var on_plot_removed: Callable = Callable()
var economy: Economy

var _ghost: MeshInstance3D
var _ghost_box: BoxMesh
var _size_label: Label3D
var _ghost_ok_mat: StandardMaterial3D
var _ghost_bad_mat: StandardMaterial3D
var _cursor_mat: StandardMaterial3D
var _plot_mat: StandardMaterial3D
var _border_mat: StandardMaterial3D
var _visuals: Dictionary = {}  # id -> Node3D
var _hover_cell: Vector2i
var _has_hover: bool = false
var _dragging: bool = false
var _drag_start: Vector2i
var _right_press_pos: Vector2


func _ready() -> void:
	_ghost_ok_mat = _make_transparent(Color(0.2, 0.85, 0.5, 0.35))
	_ghost_bad_mat = _make_transparent(Color(0.95, 0.25, 0.25, 0.35))
	_cursor_mat = _make_transparent(Color(0.9, 0.9, 0.9, 0.25))
	_plot_mat = StandardMaterial3D.new()
	_plot_mat.albedo_color = Color(0.27, 0.31, 0.34)
	_border_mat = StandardMaterial3D.new()
	_border_mat.albedo_color = Color(0.10, 0.45, 0.55)  # Petrolblau

	_ghost_box = BoxMesh.new()
	_ghost = MeshInstance3D.new()
	_ghost.mesh = _ghost_box
	_ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ghost.visible = false
	add_child(_ghost)

	_size_label = Label3D.new()
	_size_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_size_label.no_depth_test = true
	_size_label.pixel_size = 0.02
	_size_label.font_size = 48
	_size_label.outline_size = 12
	_size_label.visible = false
	add_child(_size_label)

	mode.changed.connect(_on_mode_changed)
	tools.changed.connect(func(_t: String) -> void: _on_mode_changed(mode.is_edit))


func _process(_delta: float) -> void:
	var hit: Variant = camera_rig.ground_point_at(get_viewport().get_mouse_position())
	_has_hover = hit != null
	if _has_hover:
		var p := hit as Vector3
		var cell := Vector2i(floori(p.x / cell_size), floori(p.z / cell_size))
		# Die Zelle innerhalb des Testareals halten, damit das Ziehen am Rand sauber stoppt.
		_hover_cell = cell.clamp(grid.area.position, grid.area.end - Vector2i.ONE)
	_update_ghost()


func _unhandled_input(event: InputEvent) -> void:
	if not mode.is_edit:
		return
	var mb := event as InputEventMouseButton
	if mb != null:
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed and _has_hover and tools.current == ToolState.PLOT:
				_dragging = true
				_drag_start = _hover_cell
			elif not mb.pressed and _dragging:
				_dragging = false
				_try_place(PlotGrid.rect_from_cells(_drag_start, _hover_cell))
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				_right_press_pos = mb.position
				_dragging = false  # Rechtsklick bricht ein laufendes Aufziehen ab
			elif mb.position.distance_to(_right_press_pos) <= CLICK_TOLERANCE_PX:
				_try_remove()
		return
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo:
		if key.physical_keycode == KEY_DELETE:
			_try_remove()
		elif key.physical_keycode == KEY_ESCAPE:
			_dragging = false


## true, wenn das Rechteck gebaut werden darf (Grösse und Platz).
func can_build(rect: Rect2i) -> bool:
	return catalog.size_ok(rect) and grid.can_place(rect)


func _try_place(rect: Rect2i) -> void:
	if not _can_buy(rect):
		return
	if place_plot(rect) >= 0:
		economy.pay_build(economy.plot_cost(rect))


## Baubar und bezahlbar.
func _can_buy(rect: Rect2i) -> bool:
	return can_build(rect) and (economy == null or economy.can_afford(economy.plot_cost(rect)))


## Baut ein Grundstück samt Darstellung (auch beim Laden). Gibt die id zurück oder -1.
func place_plot(rect: Rect2i) -> int:
	if not can_build(rect):
		return -1
	var id: int = grid.place(rect)
	if id >= 0:
		_visuals[id] = _make_plot_visual(rect)
	return id


func _try_remove() -> void:
	if _has_hover:
		remove_plot(grid.plot_at(_hover_cell))


## Reisst ein Grundstück ab, mit allem, was darauf steht.
func remove_plot(id: int) -> void:
	if id >= 0 and on_plot_removed.is_valid():
		on_plot_removed.call(id)
	var rect: Rect2i = grid.get_rect(id)
	if id >= 0 and grid.remove(id):
		if economy != null:
			economy.refund_build(economy.plot_cost(rect))
		(_visuals[id] as Node3D).queue_free()
		_visuals.erase(id)


func _on_mode_changed(_is_edit: bool) -> void:
	_dragging = false
	_update_ghost()


func _update_ghost() -> void:
	var show_cursor: bool = mode.is_edit and tools.current == ToolState.PLOT \
			and _has_hover and not _dragging \
			and grid.plot_at(_hover_cell) < 0
	_ghost.visible = mode.is_edit and _has_hover and (_dragging or show_cursor)
	_size_label.visible = _ghost.visible and _dragging
	if not _ghost.visible:
		return
	var rect: Rect2i
	if _dragging:
		rect = PlotGrid.rect_from_cells(_drag_start, _hover_cell)
		var ok: bool = _can_buy(rect)
		_ghost.material_override = _ghost_ok_mat if ok else _ghost_bad_mat
		_size_label.text = "%d × %d" % [rect.size.x, rect.size.y]
		if economy != null:
			_size_label.text += "\n" + economy.format(economy.plot_cost(rect))
		_size_label.modulate = Color(0.85, 1.0, 0.9) if ok else Color(1.0, 0.6, 0.6)
		_size_label.position = _rect_center(rect, 2.0)
	else:
		rect = Rect2i(_hover_cell, Vector2i.ONE)
		_ghost.material_override = _cursor_mat
	_ghost_box.size = Vector3(rect.size.x * cell_size, 0.2, rect.size.y * cell_size)
	_ghost.position = _rect_center(rect, 0.1)


func _make_plot_visual(rect: Rect2i) -> Node3D:
	var root := Node3D.new()
	root.position = _rect_center(rect, 0.0)
	var sx: float = rect.size.x * cell_size
	var sz: float = rect.size.y * cell_size
	# Bodenplatte
	var slab := MeshInstance3D.new()
	var slab_mesh := BoxMesh.new()
	slab_mesh.size = Vector3(sx, 0.1, sz)
	slab.mesh = slab_mesh
	slab.material_override = _plot_mat
	slab.position.y = 0.05
	root.add_child(slab)
	# Rasterlinien auf der Platte, damit man später Zellen abzählen kann
	var lines := GridFloor.new()
	lines.cell_size = cell_size
	lines.cells_per_side = rect.size.x
	lines.cells_z = rect.size.y
	lines.show_floor = false
	lines.line_height = 0.11
	lines.line_color = Color(0.36, 0.41, 0.45)
	lines.major_line_color = Color(0.36, 0.41, 0.45)
	root.add_child(lines)
	# Petrolblauer Rand aus vier schmalen Leisten
	var t: float = 0.25
	var bars: Array[Array] = [
		[Vector3(sx, 0.15, t), Vector3(0, 0.08, -(sz - t) * 0.5)],
		[Vector3(sx, 0.15, t), Vector3(0, 0.08, (sz - t) * 0.5)],
		[Vector3(t, 0.15, sz), Vector3(-(sx - t) * 0.5, 0.08, 0)],
		[Vector3(t, 0.15, sz), Vector3((sx - t) * 0.5, 0.08, 0)],
	]
	for b: Array in bars:
		var bar := MeshInstance3D.new()
		var bar_mesh := BoxMesh.new()
		bar_mesh.size = b[0]
		bar.mesh = bar_mesh
		bar.material_override = _border_mat
		bar.position = b[1]
		root.add_child(bar)
	add_child(root)
	return root


func _rect_center(rect: Rect2i, y: float) -> Vector3:
	var c := Vector2(rect.position) + Vector2(rect.size) * 0.5
	return Vector3(c.x * cell_size, y, c.y * cell_size)


func _make_transparent(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m
