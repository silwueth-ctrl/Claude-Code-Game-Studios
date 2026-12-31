## Tooltip im Spielfeld: bleibt die Maus kurz über einem Gebäude stehen, erscheint neben dem
## Mauszeiger eine Glaskarte mit Name, Zustand, Ist/Soll und der Mini-Grafik des Rezepts.
## Verschwindet, sobald die Maus das Gebäude verlässt oder über einem Menü ist.
class_name HoverTooltip
extends CanvasLayer

const DELAY_S: float = 0.45

var cell_size: float = 2.0
var camera_rig: CameraRig
var docks: BuildingBuilder
var sim: Simulation
var data: DataRegistry
var category_colors: Dictionary = {}

var _id: int = -1
var _wait: float = 0.0
var _card: Control
var _text: Label
var _refresh: float = 0.0


func _ready() -> void:
	layer = 5


func _process(delta: float) -> void:
	var mouse: Vector2 = get_viewport().get_mouse_position()
	var id: int = -1
	if get_viewport().gui_get_hovered_control() == null:
		var cell: Variant = camera_rig.ground_cell_at(mouse, cell_size)
		if cell != null:
			id = docks.buildings.building_at(cell)
	if id != _id:
		_id = id
		_wait = DELAY_S
		_clear()
	if _id < 0:
		return
	if _card == null:
		_wait -= delta
		if _wait <= 0.0:
			_build()
		return
	_refresh -= delta
	if _refresh <= 0.0:
		_refresh = 0.5
		_text.text = status_text(_id)
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var pos: Vector2 = mouse + Vector2(18, 18)
	pos.x = minf(pos.x, vp.x - _card.size.x - 8)
	pos.y = minf(pos.y, vp.y - _card.size.y - 8)
	_card.position = pos


## Kurzer Zustand eines Gebäudes für den Tooltip.
func status_text(id: int) -> String:
	var lines: PackedStringArray = [docks.display_name(id)]
	var o: Variant = sim.objects.get(id)
	if o != null and o.has_method("state"):
		lines.append("Zustand: %s" % o.state())
	var soll: float = sim.target_per_min(id)
	if soll > 0.0:
		lines.append("Ist %.1f / Soll %.1f pro Min" % [sim.rate_per_min(id), soll])
	lines.append("Klick (Live) oder I (Edit): Details")
	return "\n".join(lines)


func _build() -> void:
	var it: Dictionary = docks.buildings.get_item(_id)
	var def: Dictionary = data.buildings.get(it["type"], {})
	var col: Color = category_colors.get(str(def.get("category", "")), Color(0.45, 0.55, 0.62))
	_card = RecipeCard.tooltip(status_text(_id), data, def, col)
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_text = _card.find_children("*", "Label", true, false)[0] as Label
	add_child(_card)
	_refresh = 0.5


func _clear() -> void:
	if _card != null:
		_card.queue_free()
		_card = null
