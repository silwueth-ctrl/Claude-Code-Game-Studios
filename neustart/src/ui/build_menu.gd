## Baumenü (nur im Edit-Modus): links die Kategorien, oben die Suche, daneben die Kacheln
## aller Gebäude der Kategorie. Klick auf eine Kachel wählt das Gebäude als Werkzeug.
## Kategorien und Farben kommen aus data/buildings.json ("category") und data/ui.json.
class_name BuildMenu
extends CanvasLayer

const ALL: String = "Alle"
const RECENT: String = "Zuletzt"
const PANEL_WIDTH: float = 560.0
const TILE_SIZE: Vector2 = Vector2(124, 62)

var data: DataRegistry
var tools: ToolState
var mode: ModeState
var economy: Economy
## Kategorie -> Farbe (dünner Rand an den Kacheln)
var category_colors: Dictionary = {}

var _panel: PanelContainer
var _search: LineEdit
var _grid: GridContainer
var _cat_box: VBoxContainer
var _category: String = ALL
var _cat_buttons: Dictionary = {}
var _tiles: Dictionary = {}  # Werkzeug-id -> Button


func _ready() -> void:
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", UiStyle.glass())
	_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_panel.position = Vector2(12, 0)
	_panel.custom_minimum_size = Vector2(PANEL_WIDTH, 330)
	add_child(_panel)
	var root := HBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	_panel.add_child(root)
	_cat_box = VBoxContainer.new()
	_cat_box.add_theme_constant_override("separation", 2)
	root.add_child(_cat_box)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(right)
	var fixed := GridContainer.new()
	fixed.columns = 3  # 6 feste Werkzeuge in zwei Reihen, damit die Namen lesbar bleiben
	for i in ToolState.FIXED.size():
		var t: String = ToolState.FIXED[i]
		var b := _tile_button(t, "%d  %s" % [i + 1, tools.names[t]], "", Color(0.45, 0.6, 0.75))
		b.custom_minimum_size = Vector2(0, 34)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fixed.add_child(b)
	right.add_child(fixed)
	_search = LineEdit.new()
	_search.placeholder_text = "Suchen (Maschine oder Produkt) ..."
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_t: String) -> void: _fill())
	right.add_child(_search)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 220)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(scroll)
	_grid = GridContainer.new()
	_grid.columns = 3
	_grid.add_theme_constant_override("h_separation", 6)
	_grid.add_theme_constant_override("v_separation", 6)
	scroll.add_child(_grid)
	for c: String in [ALL, RECENT] + categories():
		var cb := Button.new()
		cb.text = c
		cb.toggle_mode = true
		cb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		cb.custom_minimum_size = Vector2(118, 0)
		cb.focus_mode = Control.FOCUS_NONE
		cb.add_theme_font_size_override("font_size", 13)
		cb.pressed.connect(func() -> void: _set_category(c))
		_cat_box.add_child(cb)
		_cat_buttons[c] = cb
	mode.changed.connect(func(e: bool) -> void: _panel.visible = e)
	tools.changed.connect(_on_tool_changed)
	_panel.visible = mode.is_edit
	_set_category(ALL)
	_panel.resized.connect(_place)
	get_viewport().size_changed.connect(_place)
	_place.call_deferred()


## Kategorien in der Reihenfolge, in der sie in den Daten zuerst vorkommen.
func categories() -> Array[String]:
	var out: Array[String] = []
	for id: String in data.buildings:
		var c: String = str(data.buildings[id].get("category", "Sonstiges"))
		if not out.has(c) and not bool(data.buildings[id].get("debug", false)):
			out.append(c)
	return out


## Gebäude-ids, die zur Kategorie und zum Suchtext passen (Name, Rezept-Produkte).
func matches(category: String, query: String) -> Array[String]:
	var out: Array[String] = []
	var q: String = query.strip_edges().to_lower()
	var pool: Array = tools.recent if category == RECENT else data.buildings.keys()
	for id: String in pool:
		var def: Dictionary = data.buildings[id]
		if bool(def.get("debug", false)):
			continue
		if category != ALL and category != RECENT and str(def.get("category", "Sonstiges")) != category:
			continue
		if q.is_empty() or _search_text(def).contains(q):
			out.append(id)
	return out


func _search_text(def: Dictionary) -> String:
	var parts: PackedStringArray = [str(def["name"])]
	var recipe: Variant = def.get("recipe")
	if recipe is Dictionary:
		for k: String in (recipe["in"] as Dictionary).keys() + (recipe["out"] as Dictionary).keys():
			parts.append(data.product_name(k))
	if def.has("product"):
		parts.append(data.product_name(str(def["product"])))
	return " ".join(parts).to_lower()


## Text für den Tooltip einer Kachel: Rezept, Grösse, Preis.
func describe(id: String) -> String:
	var def: Dictionary = data.buildings[id]
	var lines: PackedStringArray = [str(def["name"])]
	var recipe: Variant = def.get("recipe")
	if recipe is Dictionary:
		lines.append("%s  →  %s" % [_amounts(recipe["in"]), _amounts(recipe["out"])])
		lines.append("%s s pro Durchgang" % str(recipe["seconds"]))
		var fluids: PackedStringArray = []
		for k: String in (recipe["in"] as Dictionary).keys() + (recipe["out"] as Dictionary).keys():
			if data.is_liquid(k):
				fluids.append(data.product_name(k))
		if not fluids.is_empty():
			lines.append("über Rohr: %s" % ", ".join(fluids))
	elif def.get("kind") == "unpacker" and def.get("liquid", false):
		lines.append("Flüssigkeits-Palette hinten rein, Flüssigkeit ins Rohr")
	elif def.get("kind") == "palletizer" and def.get("liquid", false):
		lines.append("Flüssigkeit aus dem Rohr, Flüssigkeits-Palette vorne raus")
	elif def.has("product"):
		lines.append("liefert %s" % data.product_name(str(def["product"])))
	var size: Vector2i = def["size"]
	lines.append("Grösse %d × %d Zellen" % [size.x, size.y])
	if economy != null:
		lines.append("Preis %s, Unterhalt %s/Min" % [economy.format(def["cost"]),
				economy.format(def["upkeep_per_min"])])
	return "\n".join(lines)


func _amounts(d: Dictionary) -> String:
	var parts: PackedStringArray = []
	for k: String in d:
		parts.append("%d %s" % [int(d[k]), data.product_name(k)])
	return " + ".join(parts)


func _set_category(c: String) -> void:
	_category = c
	for k: String in _cat_buttons:
		(_cat_buttons[k] as Button).button_pressed = k == c
	_fill()


func _fill() -> void:
	for child: Node in _grid.get_children():
		child.queue_free()
	_tiles.clear()
	for id: String in matches(_category, _search.text):
		var def: Dictionary = data.buildings[id]
		var price: String = economy.format(def["cost"]) if economy != null else ""
		var col: Color = category_colors.get(str(def.get("category", "")), Color(0.5, 0.55, 0.6))
		var b := _tile_button(id, str(def["name"]), price, col)
		b.tooltip_text = describe(id)
		b.card = RecipeCard.tooltip.bind(data, def, col)
		_grid.add_child(b)
	_mark_current()


func _tile_button(tool: String, title: String, price: String, col: Color) -> TileButton:
	var b := TileButton.new()
	b.text = title if price.is_empty() else "%s\n%s" % [title, price]
	b.custom_minimum_size = TILE_SIZE
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.clip_text = true
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.add_theme_font_size_override("font_size", 12)
	b.add_theme_stylebox_override("normal", UiStyle.tile(col, false))
	b.add_theme_stylebox_override("hover", UiStyle.tile(col, false, true))
	b.add_theme_stylebox_override("pressed", UiStyle.tile(col, true))
	b.add_theme_stylebox_override("hover_pressed", UiStyle.tile(col, true))
	b.pressed.connect(func() -> void: tools.select(tool))
	if ToolState.FIXED.has(tool):
		_tiles[tool] = b
	else:
		_tiles[tool] = b
	return b


## Neues Werkzeug gewählt: markieren, und "Zuletzt" neu füllen (die Liste hat sich geändert).
## Nicht aus _fill heraus neu füllen, sonst füllt sich die Liste endlos selbst neu.
func _on_tool_changed(_t: String) -> void:
	if _category == RECENT:
		_fill.call_deferred()
	else:
		_mark_current()


func _mark_current() -> void:
	for t: String in _tiles:
		if is_instance_valid(_tiles[t]):
			(_tiles[t] as Button).set_pressed_no_signal(t == tools.current)


func _place() -> void:
	var vp: Vector2 = get_viewport().get_visible_rect().size
	_panel.position = Vector2(12, vp.y - _panel.size.y - 70)


## Kachel mit eigenem Tooltip (Mini-Grafik des Rezepts), wenn card gesetzt ist.
class TileButton extends Button:
	## Callable(text) -> Control, oder leer für den normalen Text-Tooltip.
	var card: Callable

	func _make_custom_tooltip(for_text: String) -> Object:
		return card.call(for_text) if card.is_valid() else null
