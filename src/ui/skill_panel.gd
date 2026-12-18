class_name SkillPanel
extends Control
## Skilltree screen (concept "Skilltree: Maschinen verbessern"), style 7a.
## One big connected tree on a canvas you pan (drag) and zoom (wheel): the
## centre, a node per machine category, a node per machine and small circles
## around every node that are bought in ranks. Click a node to see and buy
## its circles in the panel on the right. Numbers and layout: skills.json.

const NODE_R := 18.0
const SAT_R := 8.0
const ZOOM_MIN := 0.12
const ZOOM_MAX := 3.0

var game: Node
var world: WorldSim:
	get:
		return game.world
var _canvas: Control
var _header: HBoxContainer
var _side: PanelContainer
var _side_box: VBoxContainer
var _hover_lbl: Label
var _zoom := 0.3
var _offset := Vector2.ZERO
var _selected := ""
var _hover := ""
var _hover_stat := ""
var _press := Vector2.ZERO
var _dragging := false
var _pressed := false
var _sig := ""
var _msg := ""
var _fitted := false
var _t := 0.0


func setup(g: Node) -> void:
	game = g
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiTheme.make()
	visible = false
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.06, 0.07, 1.0)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	_canvas = Control.new()
	_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_canvas.clip_contents = true
	_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	_canvas.draw.connect(_draw_tree)
	_canvas.gui_input.connect(_canvas_input)
	_canvas.mouse_exited.connect(func() -> void:
		_hover = ""
		_hover_lbl.visible = false
		_canvas.queue_redraw())
	add_child(_canvas)
	_header = HBoxContainer.new()
	_header.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_header.offset_left = 20
	_header.offset_right = -20
	_header.offset_top = 14
	_header.add_theme_constant_override("separation", 14)
	add_child(_header)
	_side = PanelContainer.new()
	_side.anchor_left = 1.0
	_side.anchor_right = 1.0
	_side.anchor_top = 0.0
	_side.offset_left = -352
	_side.offset_right = -16
	_side.offset_top = 74
	_side.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	UiTheme.decorate(_side)
	add_child(_side)
	_side_box = VBoxContainer.new()
	_side_box.custom_minimum_size.x = 308
	_side_box.add_theme_constant_override("separation", 6)
	_side.add_child(_side_box)
	_hover_lbl = Label.new()
	_hover_lbl.add_theme_font_size_override("font_size", 12)
	_hover_lbl.visible = false
	_hover_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hover_lbl.add_theme_stylebox_override("normal", UiTheme.card(UiTheme.PANEL, 4))
	add_child(_hover_lbl)


func open() -> void:
	visible = true
	_sig = ""
	if not _fitted:
		fit_view()
	_refresh()
	_canvas.queue_redraw()


func close() -> void:
	visible = false


func toggle() -> void:
	if visible:
		close()
	else:
		open()


## Zooms so the whole tree is visible.
func fit_view() -> void:
	var sk := world.reg.skills
	var ext := sk.extent() + 90.0
	var sz := get_viewport_rect().size
	_zoom = clampf(minf(sz.x - 360.0, sz.y - 80.0) / (2.0 * ext), ZOOM_MIN, ZOOM_MAX)
	_offset = Vector2((sz.x - 340.0) * 0.5, sz.y * 0.5 + 30.0)
	_fitted = true


## Selects node [param id] and centres the view on it.
func focus_node(id: String) -> void:
	var sk := world.reg.skills
	if not sk.nodes.has(id):
		return
	_selected = id
	_zoom = 1.1
	var sz := get_viewport_rect().size
	_offset = Vector2((sz.x - 340.0) * 0.5, sz.y * 0.5) - (sk.nodes[id]["pos"] as Vector2) * _zoom
	_fitted = true
	_sig = ""
	_refresh()
	_canvas.queue_redraw()


func _process(delta: float) -> void:
	if not visible:
		return
	_t -= delta
	if _t > 0.0:
		return
	_t = 0.3
	_refresh()


func _signature() -> String:
	var sk := world.reg.skills
	return "%s|%d|%d|%d|%s|%s|%s" % [_selected, world.skill_level(), world.skill_points_free(), sk.unlocked.size(), str(sk.ranks), _msg, "m" if world.money >= sk.respec_cost() else "p"]


func _refresh() -> void:
	var sig := _signature()
	if sig == _sig:
		return
	_sig = sig
	for c in _header.get_children():
		c.queue_free()
	for c in _side_box.get_children():
		c.queue_free()
	_build_header()
	_build_side()
	_canvas.queue_redraw()


func _label(text: String, size: int = 14, color: Color = UiTheme.TEXT, mono: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if mono:
		l.add_theme_font_override("font", UiTheme.mono())
	return l


func _button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	return b


func _build_header() -> void:
	var sk := world.reg.skills
	var rev := world.skill_revenue()
	var lvl := world.skill_level()
	var title := _label("Skilltree", 20)
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	_header.add_child(title)
	var lv := _label("Level %d" % lvl, 15, UiTheme.TEAL, true)
	lv.autowrap_mode = TextServer.AUTOWRAP_OFF
	_header.add_child(lv)
	var free := world.skill_points_free()
	var fl := _label("%d freie Skillpunkte" % free, 15, UiTheme.OK if free > 0 else UiTheme.TEXT_DIM, true)
	fl.autowrap_mode = TextServer.AUTOWRAP_OFF
	_header.add_child(fl)
	var maxl := int(sk.cfg.get("levels", {}).get("max", 30))
	if lvl < maxl:
		var from := sk.revenue_for_level(lvl)
		var to := sk.revenue_for_level(lvl + 1)
		var bar := ProgressBar.new()
		bar.custom_minimum_size = Vector2(200, 12)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.show_percentage = false
		bar.max_value = 1.0
		bar.value = clampf((rev - from) / maxf(to - from, 1.0), 0.0, 1.0)
		UiTheme.segment(bar)
		_header.add_child(bar)
		var nl := _label("Umsatz %s von %s bis Level %d" % [WorldSim.format_money(rev), WorldSim.format_money(to), lvl + 1], 12, UiTheme.TEXT_DIM, true)
		nl.autowrap_mode = TextServer.AUTOWRAP_OFF
		_header.add_child(nl)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header.add_child(spacer)
	var fit := _button("Alles zeigen")
	fit.pressed.connect(func() -> void:
		fit_view()
		_canvas.queue_redraw())
	_header.add_child(fit)
	var reset := _button("Zurücksetzen · %s" % WorldSim.format_money(sk.respec_cost()))
	reset.tooltip_text = "Alle Punkte zurückgeben, kostet Geld"
	reset.disabled = sk.spent_total <= 0
	reset.pressed.connect(func() -> void:
		_msg = world.respec_skills())
	_header.add_child(reset)
	var close_btn := _button("×")
	close_btn.pressed.connect(close)
	_header.add_child(close_btn)


func _build_side() -> void:
	var sk := world.reg.skills
	var rev := world.skill_revenue()
	if not _msg.is_empty():
		_side_box.add_child(_label(_msg, 12, UiTheme.BAD))
	if _selected.is_empty() or not sk.nodes.has(_selected):
		_side_box.add_child(_label("KNOTEN WÄHLEN", 11, UiTheme.TEAL))
		_side_box.add_child(_label("Ziehen verschiebt, das Mausrad zoomt. Jeder Kreis ist eine Maschine, die kleinen Kreise darum sind ihre Verbesserungen. Ein Knoten lässt sich neben einem freigeschalteten freischalten. Kategorie-Kreise wirken auf alle Maschinen der Kategorie.", 12, UiTheme.TEXT_DIM))
		return
	var n: Dictionary = sk.nodes[_selected]
	var kind := String(n["kind"])
	_side_box.add_child(_label({"hub": "KATEGORIE", "machine": "MASCHINE", "vehicle": "FAHRZEUG", "root": "START"}.get(kind, ""), 11, UiTheme.TEAL))
	_side_box.add_child(_label(String(n["name"]), 18))
	if kind == "root":
		return
	var unl := sk.is_unlocked(_selected)
	if not unl:
		var why := sk.can_unlock(_selected, rev)
		var b := _button("Freischalten · 1 Punkt" if why.is_empty() else why)
		b.disabled = not why.is_empty()
		var id := _selected
		b.pressed.connect(func() -> void: _msg = world.unlock_skill(id))
		_side_box.add_child(b)
		_side_box.add_child(_label("Danach lassen sich die Kreise darum kaufen.", 12, UiTheme.TEXT_DIM))
	else:
		_side_box.add_child(_label("freigeschaltet", 12, UiTheme.OK))
	if kind == "hub":
		_side_box.add_child(_label("Wirkt auf alle Maschinen dieser Kategorie.", 12, UiTheme.TEXT_DIM))
	elif kind == "machine":
		var hub := sk.hub_of_machine(String(n["id"]).trim_prefix("m:"))
		var hs := sk.summary(hub)
		_side_box.add_child(_label("Kategorie bringt zusätzlich: " + (hs if not hs.is_empty() else "noch nichts"), 12, UiTheme.TEXT_DIM))
	for stat: String in sk.stats_of(_selected):
		var d: Dictionary = sk.stat_defs(_selected)[stat]
		var r := sk.rank(_selected, stat)
		_side_box.add_child(HSeparator.new())
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var nm := _label(String(d["name"]), 14, UiTheme.TEXT if stat != _hover_stat else UiTheme.TEAL)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(nm)
		for i in sk.max_rank():
			var pip := ColorRect.new()
			pip.custom_minimum_size = Vector2(22, 10)
			pip.color = UiTheme.TEAL if i < r else UiTheme.SUNKEN
			row.add_child(pip)
		_side_box.add_child(row)
		_side_box.add_child(_label(sk.effect_text(_selected, stat, r) if r > 0 else "keine Wirkung", 12, UiTheme.TEXT if r > 0 else UiTheme.TEXT_DIM, true))
		var why2 := sk.can_buy(_selected, stat, rev)
		var label := "Kaufen · nächste Stufe: " + sk.effect_text(_selected, stat, r + 1) if why2.is_empty() else (why2 if r < sk.max_rank() else "Voll")
		var buy := _button(label)
		buy.disabled = not why2.is_empty()
		var nid := _selected
		buy.pressed.connect(func() -> void: _msg = world.buy_skill(nid, stat))
		_side_box.add_child(buy)


# --- canvas ---------------------------------------------------------------

func _to_screen(p: Vector2) -> Vector2:
	return p * _zoom + _offset


func _sat_pos(id: String, i: int, k: int) -> Vector2:
	var sk := world.reg.skills
	var p: Vector2 = sk.nodes[id]["pos"]
	var out := p.angle() if p.length() > 1.0 else -PI * 0.5
	var sr := float(sk.cfg.get("layout", {}).get("satellite_radius", 44.0))
	return p + Vector2.from_angle(out + TAU / float(k) * (0.5 + float(i))) * sr


## Node under screen point [param sp] and the stat index of a circle if one was hit.
func _hit(sp: Vector2) -> Array:
	var sk := world.reg.skills
	var best := ""
	var best_stat := ""
	var best_d := 1e9
	for id: String in sk.nodes:
		var p: Vector2 = _to_screen(sk.nodes[id]["pos"])
		var d := p.distance_to(sp)
		if d <= maxf(NODE_R * _zoom, 6.0) and d < best_d:
			best = id
			best_stat = ""
			best_d = d
		var stats := sk.stats_of(id)
		if not stats.is_empty() and (sk.is_unlocked(id) or _zoom >= 0.5):
			for i in stats.size():
				var sd := _to_screen(_sat_pos(id, i, stats.size())).distance_to(sp)
				if sd <= maxf(SAT_R * _zoom, 5.0) and sd < best_d:
					best = id
					best_stat = stats[i]
					best_d = sd
	return [best, best_stat]


func _canvas_input(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		var mb := e as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			var f := 1.15 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.15
			var nz := clampf(_zoom * f, ZOOM_MIN, ZOOM_MAX)
			_offset = mb.position - (mb.position - _offset) * (nz / _zoom)
			_zoom = nz
			_canvas.queue_redraw()
		elif mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_MIDDLE:
			if mb.pressed:
				_pressed = true
				_dragging = false
				_press = mb.position
			else:
				if _pressed and not _dragging and mb.button_index == MOUSE_BUTTON_LEFT:
					var h := _hit(mb.position)
					_selected = String(h[0])
					_hover_stat = String(h[1])
					_msg = ""
				_pressed = false
				_dragging = false
				_canvas.queue_redraw()
	elif e is InputEventMouseMotion:
		var mm := e as InputEventMouseMotion
		if _pressed:
			if not _dragging and mm.position.distance_to(_press) > 5.0:
				_dragging = true
			if _dragging:
				_offset += mm.relative
				_canvas.queue_redraw()
		else:
			var h := _hit(mm.position)
			if String(h[0]) != _hover or String(h[1]) != _hover_stat:
				_hover = String(h[0])
				_hover_stat = String(h[1])
				_canvas.queue_redraw()
			_show_hover(mm.position)


func _show_hover(sp: Vector2) -> void:
	var sk := world.reg.skills
	if _hover.is_empty():
		_hover_lbl.visible = false
		return
	var n: Dictionary = sk.nodes[_hover]
	var t := String(n["name"])
	if not _hover_stat.is_empty():
		var d: Dictionary = sk.stat_defs(_hover)[_hover_stat]
		var r := sk.rank(_hover, _hover_stat)
		t += "\n%s %d/%d\n%s" % [String(d["name"]), r, sk.max_rank(), sk.effect_text(_hover, _hover_stat, maxi(r, 1)) if r > 0 else sk.effect_text(_hover, _hover_stat, 1) + " (1. Stufe)"]
	elif sk.is_unlocked(_hover):
		var s := sk.summary(_hover)
		if not s.is_empty():
			t += "\n" + s
	_hover_lbl.text = t
	_hover_lbl.position = sp + Vector2(16, 14)
	_hover_lbl.visible = true


func _draw_tree() -> void:
	var sk := world.reg.skills
	var c := _canvas
	var font := c.get_theme_default_font()
	# edges
	for id: String in sk.order:
		var par := String(sk.nodes[id]["parent"])
		if par.is_empty():
			continue
		var on := sk.is_unlocked(id) and sk.is_unlocked(par)
		var avail := sk.is_unlocked(par)
		var col := UiTheme.TEAL if on else (Color(UiTheme.TEAL, 0.45) if avail else UiTheme.LINE)
		c.draw_line(_to_screen(sk.nodes[par]["pos"]), _to_screen(sk.nodes[id]["pos"]), col, 2.0 if on else 1.0, true)
	# nodes and circles
	for id: String in sk.order:
		var n: Dictionary = sk.nodes[id]
		var sp := _to_screen(n["pos"])
		var kind := String(n["kind"])
		var unl := sk.is_unlocked(id)
		var avail := unl or sk.is_unlocked(String(n["parent"]))
		var r := maxf(NODE_R * _zoom * (1.5 if kind != "machine" else 1.0), 4.0)
		if kind == "root":
			r = maxf(NODE_R * 1.8 * _zoom, 6.0)
		var fill := UiTheme.ACCENT if unl else (UiTheme.PANEL if avail else UiTheme.SUNKEN)
		var edge := UiTheme.TEAL if avail else UiTheme.GREY
		c.draw_circle(sp, r, fill)
		c.draw_arc(sp, r, 0.0, TAU, 40, edge, 2.0, true)
		if id == _selected:
			c.draw_arc(sp, r + 4.0, 0.0, TAU, 40, UiTheme.TEXT, 2.0, true)
		elif id == _hover and _hover_stat.is_empty():
			c.draw_arc(sp, r + 3.0, 0.0, TAU, 40, UiTheme.TEAL, 1.5, true)
		var stats := sk.stats_of(id)
		if not stats.is_empty() and (unl or _zoom >= 0.5):
			var sr := maxf(SAT_R * _zoom, 3.0)
			for i in stats.size():
				var q := _to_screen(_sat_pos(id, i, stats.size()))
				var rk := sk.rank(id, stats[i])
				c.draw_line(sp, q, Color(edge, 0.5), 1.0)
				c.draw_circle(q, sr, UiTheme.PANEL if unl else UiTheme.SUNKEN)
				c.draw_arc(q, sr, 0.0, TAU, 20, UiTheme.GREY if not unl else Color(UiTheme.TEAL, 0.5), 1.5, true)
				var m := sk.max_rank()
				for k in rk:
					var a0 := -PI * 0.5 + TAU * float(k) / float(m) + 0.12
					var a1 := -PI * 0.5 + TAU * float(k + 1) / float(m) - 0.12
					c.draw_arc(q, sr * 0.62, a0, a1, 8, UiTheme.OK if rk == m else UiTheme.TEAL, maxf(sr * 0.5, 2.0), true)
				if id == _selected and stats[i] == _hover_stat:
					c.draw_arc(q, sr + 3.0, 0.0, TAU, 20, UiTheme.TEXT, 1.5, true)
		if kind != "root" and (kind != "machine" or _zoom >= 0.5) and font != null:
			var nm := String(n["name"])
			if nm.length() > 18:
				nm = nm.substr(0, 17) + "…"
			var fs := clampi(roundi((13 if kind != "machine" else 11) * clampf(_zoom, 0.7, 1.4)), 9, 20)
			var below := r + (maxf(SAT_R * _zoom, 3.0) * 2.2 if not stats.is_empty() else 0.0) + fs
			var w := font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			c.draw_string(font, sp + Vector2(-w * 0.5, below), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UiTheme.TEXT if unl else UiTheme.TEXT_DIM)
