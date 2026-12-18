class_name ChainView
extends Control
## Produktionsketten-Überblick (concept "Hilfs-Tools"): full-screen view of
## the whole chain of an end product, raw materials on the left, the end
## product on the right. Every box says where the product is made right now
## (which factories, Förderanlagen, how much per minute) and colours it:
## green made, yellow built but waiting, red stuck, grey not built anywhere.
## Only shows the state, never proposes what to build. Clicking a box jumps
## to the first place that makes it.

signal jump_requested(target: Dictionary)

const BOX := Vector2(230, 84)
const GAP := Vector2(56, 14)

var game: Node
var world: WorldSim:
	get:
		return game.world
var chain: ProductionChain
var _picker: OptionButton
var _search: LineEdit
var _canvas: Control
var _scroll: ScrollContainer
var _info: Label
var _status: Dictionary = {}   ## product -> {"rate", "where": Array[String], "color", "target"}
var _hover := ""
var _t := 0.0
var _choices: Array[String] = []


func setup(g: Node) -> void:
	game = g
	chain = ProductionChain.new(g.world.reg)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiTheme.make()
	visible = false
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.06, 0.07, 0.97)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 20
	v.offset_top = 16
	v.offset_right = -20
	v.offset_bottom = -16
	v.add_theme_constant_override("separation", 10)
	add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	v.add_child(head)
	var title := Label.new()
	title.text = "Produktionskette"
	title.add_theme_font_size_override("font_size", 20)
	head.add_child(title)
	_search = LineEdit.new()
	_search.placeholder_text = "Endprodukt suchen …"
	_search.custom_minimum_size.x = 200
	_search.text_changed.connect(func(_t2: String) -> void: _fill_picker(_current()))
	head.add_child(_search)
	_picker = OptionButton.new()
	_picker.focus_mode = Control.FOCUS_NONE
	_picker.custom_minimum_size.x = 260
	_picker.item_selected.connect(func(i: int) -> void: show_product(String(_picker.get_item_metadata(i))))
	head.add_child(_picker)
	_info = Label.new()
	_info.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_info)
	var close := Button.new()
	close.text = "✕  Schliessen (Esc)"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(self.close)
	head.add_child(close)
	var legend := Label.new()
	legend.text = "Rohstoffe links, Endprodukt rechts · grün wird hergestellt · gelb gebaut, wartet · rot steht · grau nirgends gebaut · \"je 1/min\" = Menge für 1 Endprodukt pro min · Klick springt hin"
	legend.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	legend.add_theme_font_size_override("font_size", 12)
	v.add_child(legend)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_scroll)
	_canvas = Control.new()
	_canvas.mouse_filter = Control.MOUSE_FILTER_PASS
	_canvas.draw.connect(_draw_chain)
	_canvas.gui_input.connect(_canvas_input)
	_scroll.add_child(_canvas)


func _current() -> String:
	return chain.product


## Opens the view; [param product] "" keeps the last one or picks one that is made.
func open(product: String = "") -> void:
	var p := product
	if p.is_empty() or chain.producer(p).is_empty():
		p = chain.product if not chain.product.is_empty() else _default_product()
	visible = true
	_search.text = ""
	_fill_picker(p)
	show_product(p)


func close() -> void:
	visible = false
	_search.release_focus()


func _default_product() -> String:
	var best := ""
	var rate := -1.0
	for k: String in world.stats.series:
		if k.begins_with("prod:") and world.stats.latest(k) > rate:
			rate = world.stats.latest(k)
			best = k.substr(5)
	if best.is_empty() or chain.producer(best).is_empty():
		var m := chain.makeable()
		return "stahlbleche" if m.has("stahlbleche") else (m[0] if not m.is_empty() else "")
	return best


func _fill_picker(selected: String) -> void:
	_picker.clear()
	_choices.clear()
	var q := _search.text.strip_edges().to_lower()
	for p: String in chain.makeable():
		if q.is_empty() or world.reg.display_name(p).to_lower().contains(q) or p.contains(q):
			_choices.append(p)
	for p: String in _choices:
		_picker.add_item(world.reg.display_name(p))
		_picker.set_item_metadata(_picker.item_count - 1, p)
		if p == selected:
			_picker.select(_picker.item_count - 1)
	if not q.is_empty() and not _choices.is_empty() and not _choices.has(selected):
		show_product(_choices[0])
		_picker.select(0)


func show_product(p: String) -> void:
	if p.is_empty() or not chain.build(p):
		_info.text = "Keine Maschine stellt das her."
		return
	_canvas.custom_minimum_size = Vector2(chain.columns * (BOX.x + GAP.x) + 20, chain.rows() * (BOX.y + GAP.y) + 20)
	_info.text = "%d Stufen · %d Produkte" % [chain.columns, chain.nodes.size()]
	_refresh_status()


func _process(delta: float) -> void:
	if not visible:
		return
	_t -= delta
	if _t <= 0.0:
		_t = 1.0
		_refresh_status()


## Where every product of the chain is made right now.
func _refresh_status() -> void:
	_status.clear()
	var w := world
	for p: String in chain.nodes:
		_status[p] = {"rate": 0.0, "where": [] as Array[String], "built": false, "stuck": false, "target": {}}
	for pl: FactoryPlot in w.plots:
		for fi in pl.floors.size():
			var f: FactorySim = pl.floors[fi]
			for m: SimMachine in f.machines.values():
				var tr: Dictionary = w.reg.machine_target_rates(m.def_id, m.tier)
				for prod: String in tr:
					if not _status.has(prod):
						continue
					var st: Dictionary = _status[prod]
					st["built"] = true
					st["rate"] = float(st["rate"]) + m.out_meter.per_minute(f.time) * float(tr[prod]) / maxf(0.001, float(tr.values()[0]))
					if not (st["where"] as Array).has(pl.name):
						(st["where"] as Array).append(pl.name)
					if not pl.edit_mode and m.health(f.time) == SimMachine.State.BLOCKED:
						st["stuck"] = true
					if (st["target"] as Dictionary).is_empty():
						st["target"] = {"plot_id": pl.id, "floor": fi, "cell": m.origin}
			for d: SimDock in f.docks.values():
				if d.is_input and not d.vertical and _status.has(d.product) and chain.producer(d.product).is_empty():
					var st: Dictionary = _status[d.product]
					st["built"] = true
					st["rate"] = float(st["rate"]) + d.meter.per_minute(f.time)
					if not (st["where"] as Array).has(pl.name + " (Dock)"):
						(st["where"] as Array).append(pl.name + " (Dock)")
					if (st["target"] as Dictionary).is_empty():
						st["target"] = {"plot_id": pl.id, "floor": fi, "cell": d.cell}
	if w.region != null:
		for c: Vector2i in w.region.mines:
			var mn: SimMine = w.region.mines[c]
			if _status.has(mn.product):
				var st: Dictionary = _status[mn.product]
				st["built"] = true
				st["rate"] = float(st["rate"]) + mn.meter.per_minute(w.time)
				(st["where"] as Array).append(mn.name)
				if (st["target"] as Dictionary).is_empty():
					st["target"] = {"parcel": c}
	_canvas.queue_redraw()


func _color(p: String) -> Color:
	var st: Dictionary = _status.get(p, {})
	if not bool(st.get("built", false)):
		return UiTheme.GREY
	if bool(st.get("stuck", false)):
		return UiTheme.BAD
	return UiTheme.OK if float(st.get("rate", 0.0)) > 0.05 else UiTheme.WAIT


func _box(p: String) -> Rect2:
	var n: Dictionary = chain.nodes[p]
	return Rect2(Vector2(10 + int(n["col"]) * (BOX.x + GAP.x), 10 + int(n["row"]) * (BOX.y + GAP.y)), BOX)


func _draw_chain() -> void:
	var font := _canvas.get_theme_default_font()
	var mono := UiTheme.mono()
	for e: Array in chain.edges:
		if not chain.nodes.has(e[0]) or not chain.nodes.has(e[1]):
			continue
		var a := _box(String(e[0]))
		var b := _box(String(e[1]))
		var p0 := Vector2(a.end.x, a.get_center().y)
		var p3 := Vector2(b.position.x, b.get_center().y)
		var mid := (p0.x + p3.x) * 0.5
		var pts := PackedVector2Array()
		for i in 13:
			var t := float(i) / 12.0
			var q := p0.bezier_interpolate(Vector2(mid, p0.y), Vector2(mid, p3.y), p3, t)
			pts.append(q)
		var hot := _hover == String(e[0]) or _hover == String(e[1])
		_canvas.draw_polyline(pts, UiTheme.TEAL if hot else Color(1, 1, 1, 0.22), 2.0 if hot else 1.5, true)
	for p: String in chain.nodes:
		var r := _box(p)
		var col := _color(p)
		var st: Dictionary = _status.get(p, {})
		_canvas.draw_rect(r, UiTheme.PANEL_2 if p != _hover else Color(1, 1, 1, 0.12))
		_canvas.draw_rect(Rect2(r.position, Vector2(4, r.size.y)), col)
		_canvas.draw_rect(r, col if p == _hover else UiTheme.LINE, false, 1.0)
		var icon := ModelCatalog.icon(p)
		var tx := r.position.x + 10
		if icon:
			_canvas.draw_texture_rect(icon, Rect2(r.position + Vector2(8, 8), Vector2(34, 34)), false)
			tx += 40
		_canvas.draw_string(font, Vector2(tx, r.position.y + 20), world.reg.display_name(p), HORIZONTAL_ALIGNMENT_LEFT, r.end.x - tx - 6, 15, UiTheme.TEXT)
		var m := String(chain.nodes[p]["machine"])
		var sub := world.reg.display_name(m) if not m.is_empty() else "Rohstoff"
		_canvas.draw_string(font, Vector2(tx, r.position.y + 38), sub, HORIZONTAL_ALIGNMENT_LEFT, r.end.x - tx - 6, 12, UiTheme.TEXT_DIM)
		var rate := float(st.get("rate", 0.0))
		var line := "%.1f%s/min · je 1/min: %.2f" % [rate, world.reg.unit(p), float(chain.nodes[p]["need"])]
		_canvas.draw_string(mono, Vector2(r.position.x + 10, r.position.y + 58), line, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 16, 12, col if bool(st.get("built", false)) else UiTheme.TEXT_DIM)
		var where: Array = st.get("where", [])
		var wt := ", ".join(where) if not where.is_empty() else "nirgends gebaut"
		_canvas.draw_string(font, Vector2(r.position.x + 10, r.position.y + 76), wt, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 16, 12, UiTheme.TEXT_DIM)


func _at(pos: Vector2) -> String:
	for p: String in chain.nodes:
		if _box(p).has_point(pos):
			return p
	return ""


func _canvas_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		var h := _at((e as InputEventMouseMotion).position)
		if h != _hover:
			_hover = h
			var st: Dictionary = _status.get(h, {})
			_canvas.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if not (st.get("target", {}) as Dictionary).is_empty() else Control.CURSOR_ARROW
			_canvas.queue_redraw()
	elif e is InputEventMouseButton and (e as InputEventMouseButton).pressed and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var p := _at((e as InputEventMouseButton).position)
		var st: Dictionary = _status.get(p, {})
		var target: Dictionary = st.get("target", {})
		if not target.is_empty():
			close()
			jump_requested.emit(target)
