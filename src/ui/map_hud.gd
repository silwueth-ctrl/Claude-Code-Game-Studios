class_name MapHud
extends CanvasLayer
## Phase-1 region UI: map tools (select, buy land, build a factory hall,
## place a blueprint), the info panel of the chosen parcel, a hover label
## and the account panel ("Konto"). Reads the world, sends intents back.

signal tool_chosen(tool: String)              ## "select", "buy", "factory:<size>", "bp:<name>"
signal buy_requested(parcel: Vector2i)
signal sell_requested(parcel: Vector2i)
signal enter_requested(plot_id: int)
signal remove_requested(plot_id: int)
signal mine_remove_requested(parcel: Vector2i)
signal finance_closed

var game: Node   ## Main
var _root: Control
var _tools_panel: PanelContainer
var _tools_box: VBoxContainer
var _tool_btns: Dictionary = {}   ## tool -> Button
var _info_panel: PanelContainer
var _info_box: VBoxContainer
var _hover_lbl: Label
var _finance: PanelContainer
var _finance_box: VBoxContainer
var _sig := ""
var _bp_sig := ""
var _t := 0.0


func setup(g: Node) -> void:
	game = g
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = UiTheme.make()
	add_child(_root)
	_build_tools()
	_build_info()
	_build_finance()
	_hover_lbl = Label.new()
	_hover_lbl.add_theme_font_size_override("font_size", 13)
	_hover_lbl.add_theme_color_override("font_outline_color", UiTheme.PANEL)
	_hover_lbl.add_theme_constant_override("outline_size", 6)
	_hover_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hover_lbl.visible = false
	_root.add_child(_hover_lbl)


func _panel() -> PanelContainer:
	var p := PanelContainer.new()
	_root.add_child(p)
	UiTheme.decorate(p)
	return p


func _button(text: String, toggle: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = toggle
	b.focus_mode = Control.FOCUS_NONE
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	return b


func _label(text: String, dim: bool = false, size: int = 14) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size)
	if dim:
		l.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	return l


func _section(v: VBoxContainer, text: String) -> void:
	var l := _label(text.to_upper(), true, 11)
	l.add_theme_color_override("font_color", UiTheme.TEAL)
	v.add_child(l)


func _build_tools() -> void:
	_tools_panel = _panel()
	_tools_panel.offset_left = 12
	_tools_panel.offset_top = 12
	_tools_panel.custom_minimum_size = Vector2(250, 0)
	_tools_box = VBoxContainer.new()
	_tools_box.add_theme_constant_override("separation", 6)
	_tools_panel.add_child(_tools_box)
	_fill_tools()


func _fill_tools() -> void:
	for c in _tools_box.get_children():
		c.queue_free()
	_tool_btns.clear()
	var w: WorldSim = game.world
	var title := _label("Karte · %s" % String(w.region.cfg.get("name", "Region")), false, 16)
	_tools_box.add_child(title)
	_section(_tools_box, "Werkzeug")
	_add_tool("select", "Auswählen")
	_add_tool("buy", "Land kaufen")
	_section(_tools_box, "Rohstoffe und Strassen")
	_add_tool("mine", "Förderanlage  ·  %s" % WorldSim.format_money(float(w.region.cfg.get("mine", {}).get("cost", 15000.0))))
	_add_tool("road", "Strasse ziehen  ·  %s / Abschnitt" % WorldSim.format_money(w.road_cost()))
	_add_tool("road_remove", "Strasse abreissen")
	_section(_tools_box, "Fabrikhalle bauen")
	for sid in w.reg.plot_order:
		var ps: Dictionary = w.reg.plot_sizes[sid]
		var span := w.economy.hall_span(sid)
		_add_tool("factory:" + sid, "%s %d×%d%s  ·  %s" % [ps["name"], int(ps["size"][0]), int(ps["size"][1]), "  (2×2 Parz.)" if span > 1 else "", WorldSim.format_money(w.economy.hall_cost(sid))])
	var names: Array[String] = w.blueprints.names()
	if not names.is_empty():
		_section(_tools_box, "Blueprint platzieren")
		for n in names:
			var layout: Dictionary = w.blueprints.get_layout(n)
			var cost := Blueprint.cost(w.reg, layout) + w.economy.hall_cost(String(layout.get("size_id", "")))
			_add_tool("bp:" + n, "%s  ·  %s" % [n, WorldSim.format_money(cost)])
	var hint := _label("Klick wählt eine Parzelle. Doppelklick auf eine Fabrik geht hinein. Strassen zieht man von Ecke zu Ecke entlang der Parzellengrenzen. Rechtsklick bricht ab.", true, 12)
	hint.custom_minimum_size.x = 226
	_tools_box.add_child(hint)
	_bp_sig = str(names)


func _add_tool(tool: String, text: String) -> void:
	var b := _button(text, true)
	b.pressed.connect(func() -> void: tool_chosen.emit(tool))
	_tools_box.add_child(b)
	_tool_btns[tool] = b


func _build_info() -> void:
	_info_panel = _panel()
	_info_panel.anchor_left = 1.0
	_info_panel.anchor_right = 1.0
	_info_panel.offset_left = -312
	_info_panel.offset_right = -12
	_info_panel.offset_top = 12
	_info_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_info_box = VBoxContainer.new()
	_info_box.add_theme_constant_override("separation", 6)
	_info_panel.add_child(_info_box)


func _build_finance() -> void:
	_finance = _panel()
	_finance.anchor_left = 0.5
	_finance.anchor_right = 0.5
	_finance.offset_left = -230
	_finance.offset_right = 230
	_finance.offset_top = 70
	_finance.visible = false
	_finance_box = VBoxContainer.new()
	_finance_box.custom_minimum_size.x = 436
	_finance_box.add_theme_constant_override("separation", 4)
	_finance.add_child(_finance_box)


## Shows or hides the account panel.
func show_finance(on: bool) -> void:
	_finance.visible = on
	_refresh_finance()


func finance_open() -> bool:
	return _finance.visible


## Map tools and parcel info only on the map; the account panel also inside a factory.
func set_map_visible(on: bool) -> void:
	_tools_panel.visible = on
	_info_panel.visible = on
	if not on:
		_hover_lbl.visible = false


## Hover label next to the mouse for parcel [param p] (or hidden).
func show_hover(p: Vector2i, screen: Vector2) -> void:
	var w: WorldSim = game.world
	if not w.region.in_bounds(p):
		_hover_lbl.visible = false
		return
	var t := w.region.terrain(p)
	var text := String(t.get("name", ""))
	if w.region.sites.has(p):
		var plot := w.plot_by_id(int(w.region.sites[p]))
		text = plot.name if plot else text
	elif w.region.owned.has(p):
		text += " · deine"
	elif w.region.buildable(p):
		text += " · " + WorldSim.format_money(w.region.price(p))
	_hover_lbl.text = text
	_hover_lbl.position = screen + Vector2(16, 14)
	_hover_lbl.visible = true


func hide_hover() -> void:
	_hover_lbl.visible = false


func is_over_ui(pos: Vector2) -> bool:
	for c: Control in [_tools_panel, _info_panel, _finance]:
		if c.visible and c.get_global_rect().has_point(pos):
			return true
	return false


func _process(delta: float) -> void:
	_t -= delta
	if _t > 0.0:
		return
	_t = 0.25
	refresh()


func refresh() -> void:
	var w: WorldSim = game.world
	if not w.is_region():
		return
	if str(w.blueprints.names()) != _bp_sig:
		_fill_tools()
	var tool: String = game.map_tool
	for k: String in _tool_btns:
		var b: Button = _tool_btns[k]
		b.set_pressed_no_signal(k == tool)
		if k in ["buy", "mine", "road"] or k.begins_with("factory:") or k.begins_with("bp:"):
			b.disabled = w.money < 0.0 and not (w.freebuild or w.infinite_money)
	if _info_panel.visible:
		_refresh_info()
	if _finance.visible:
		_refresh_finance()


func _refresh_info() -> void:
	var w: WorldSim = game.world
	var p: Vector2i = game.map_selection
	var plot: FactoryPlot = w.plot_by_id(int(w.region.sites[p])) if w.region.sites.has(p) else null
	var mine: SimMine = w.region.mines.get(p)
	var sig := "%s|%s|%s|%s|%d|%d|%d" % [p, w.region.owned.has(p), plot.edit_mode if plot else "-", plot.floors.size() if plot else 0, int(w.money) / 500, w.region.roads.size(), int(mine.stock) if mine else -1]
	if plot:
		sig += "|%d" % roundi(w.economy.plot_upkeep(plot))
	if sig == _sig:
		return
	_sig = sig
	for c in _info_box.get_children():
		c.queue_free()
	if not w.region.in_bounds(p):
		_info_box.add_child(_label("Region", false, 16))
		_info_box.add_child(_label("Wähle eine Parzelle auf der Karte. Land kaufst du mit \"Land kaufen\", danach baust du darauf eine Fabrikhalle.", true, 13))
		_summary()
		return
	var t := w.region.terrain(p)
	_info_box.add_child(_label("Parzelle %d·%d" % [p.x + 1, p.y + 1], false, 16))
	var rows := RichTextLabel.new()
	rows.bbcode_enabled = true
	rows.fit_content = true
	rows.scroll_active = false
	rows.custom_minimum_size.x = 276
	var txt := "Gelände  [b]%s[/b]\n" % String(t.get("name", ""))
	if w.region.buildable(p):
		txt += "Preis  %s\n" % WorldSim.format_money(w.region.price(p))
		var dist := w.region.city_distance(p)
		if dist < INF:
			txt += "Zur Stadt  %.0f Parzellen\n" % dist
		if w.region.deposits.has(p):
			var dep: Dictionary = w.region.deposits[p]
			var prod := String(dep["product"])
			txt += "Vorkommen  [b]%s[/b], %d %s/min\n" % [w.reg.display_name(prod), int(dep["rate_per_min"]), "L" if w.reg.is_liquid(prod) else "Stück"]
		txt += "Besitz  %s" % ("[color=#%s]deine Parzelle[/color]" % UiTheme.OK.to_html(false) if w.region.owned.has(p) else "zu kaufen")
	elif String(t.get("id", "")) == "stadt":
		txt += "Hier wohnen die Leute, die später deine Waren kaufen."
	else:
		txt += "Lässt sich nicht bebauen."
	rows.text = txt
	_info_box.add_child(rows)
	if mine:
		_info_box.add_child(HSeparator.new())
		_info_box.add_child(_label("Förderanlage · %s" % w.reg.display_name(mine.product), false, 15))
		var per := w.per_pallet(mine.product)
		var unit := "L" if mine.liquid else "Stück"
		var bar := ProgressBar.new()
		bar.max_value = mine.capacity
		bar.value = mine.stock
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(276, 12)
		_info_box.add_child(bar)
		var mt := RichTextLabel.new()
		mt.bbcode_enabled = true
		mt.fit_content = true
		mt.scroll_active = false
		var state := "[color=#%s]Lager voll, wartet auf Lkw[/color]" % UiTheme.WAIT.to_html(false) if mine.full() else "[color=#%s]fördert[/color]" % UiTheme.OK.to_html(false)
		mt.text = "Lager  %d / %d %s (%.1f Paletten)\nRate  %d %s/min  ·  %s\nArbeiter  %d  ·  Löhne %s/min\n%s" % [int(mine.stock), int(mine.capacity), unit, mine.stock / per, int(mine.rate_per_min), unit, state, int(w.region.cfg.get("mine", {}).get("workers", 6)), WorldSim.format_money(w.economy.mine_wages()), _road_text(p, 1)]
		_info_box.add_child(mt)
		var rmm := _button("Förderanlage abreissen  ·  +%s" % WorldSim.format_money(float(w.region.cfg.get("mine", {}).get("cost", 15000.0))))
		rmm.alignment = HORIZONTAL_ALIGNMENT_CENTER
		rmm.pressed.connect(func() -> void: mine_remove_requested.emit(p))
		_info_box.add_child(rmm)
	elif plot:
		_info_box.add_child(HSeparator.new())
		_info_box.add_child(_label(plot.name, false, 15))
		var pt := RichTextLabel.new()
		pt.bbcode_enabled = true
		pt.fit_content = true
		pt.scroll_active = false
		var state := "[color=#%s]Live[/color]" % UiTheme.OK.to_html(false) if not plot.edit_mode else "[color=#%s]Edit (steht, kostet nichts)[/color]" % UiTheme.WAIT.to_html(false)
		var machines := 0
		for f: FactorySim in plot.floors:
			machines += f.machines.size()
		var top := w.region.site_parcel(plot.id)
		pt.text = "Zustand  %s\nMaschinen  %d  ·  Arbeiter  %d\nLöhne  %s/min\nUnterhalt  %s/min\n%s" % [state, machines, w.economy.plot_workers(plot), WorldSim.format_money(w.economy.plot_wages(plot)), WorldSim.format_money(w.economy.plot_upkeep(plot)), _road_text(top, w.economy.hall_span(plot.size_id))]
		_info_box.add_child(pt)
		var enter := _button("Fabrik betreten")
		enter.alignment = HORIZONTAL_ALIGNMENT_CENTER
		var pid := plot.id
		enter.pressed.connect(func() -> void: enter_requested.emit(pid))
		_info_box.add_child(enter)
		var rm := _button("Leere Fabrik abreissen  ·  +%s" % WorldSim.format_money(w.economy.hall_cost(plot.size_id)))
		rm.alignment = HORIZONTAL_ALIGNMENT_CENTER
		rm.pressed.connect(func() -> void: remove_requested.emit(pid))
		_info_box.add_child(rm)
	elif w.region.owned.has(p):
		var hint := "Frei. Wähle links eine Fabrikhalle und klicke auf die Parzelle."
		if w.region.deposits.has(p):
			hint = "Hier liegt ein Vorkommen: mit \"Förderanlage\" abbauen."
		_info_box.add_child(_label(hint, true, 13))
		var sell := _button("Parzelle verkaufen  ·  +%s" % WorldSim.format_money(w.region.price(p)))
		sell.alignment = HORIZONTAL_ALIGNMENT_CENTER
		sell.pressed.connect(func() -> void: sell_requested.emit(p))
		_info_box.add_child(sell)
	elif w.region.buildable(p):
		var buy := _button("Parzelle kaufen  ·  %s" % WorldSim.format_money(w.region.price(p)))
		buy.alignment = HORIZONTAL_ALIGNMENT_CENTER
		buy.disabled = w.money < w.region.price(p) and not (w.freebuild or w.infinite_money)
		buy.pressed.connect(func() -> void: buy_requested.emit(p))
		_info_box.add_child(buy)
	_summary()


## "Strasse: angeschlossen" or a hint, for a site of [param span] parcels at [param p].
func _road_text(p: Vector2i, span: int) -> String:
	if game.world.region.site_connected(p, span):
		return "Strasse  [color=#%s]angeschlossen[/color]" % UiTheme.OK.to_html(false)
	return "Strasse  [color=#%s]fehlt, Lkw kommen nicht hin[/color]" % UiTheme.WAIT.to_html(false)


## Short region summary under the parcel info.
func _summary() -> void:
	var w: WorldSim = game.world
	_info_box.add_child(HSeparator.new())
	var s := _label("Land %d Parzellen  ·  Fabriken %d  ·  Förderanlagen %d  ·  Strasse %d Abschnitte" % [w.region.owned.size(), w.plots.size(), w.region.mines.size(), w.region.roads.size()], true, 12)
	_info_box.add_child(s)


func _refresh_finance() -> void:
	var w: WorldSim = game.world
	if w.economy == null:
		return
	for c in _finance_box.get_children():
		c.queue_free()
	var head := HBoxContainer.new()
	var title := _label("Konto", false, 16)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close := _button("×")
	close.pressed.connect(func() -> void:
		show_finance(false)
		finance_closed.emit())
	head.add_child(close)
	_finance_box.add_child(head)
	var bal := _label("Kontostand  " + WorldSim.format_money(w.money), false, 15)
	bal.add_theme_font_override("font", UiTheme.mono())
	bal.add_theme_color_override("font_color", UiTheme.OK if w.money >= 0.0 else UiTheme.BAD)
	_finance_box.add_child(bal)
	if w.money < 0.0:
		_finance_box.add_child(_label("Im Minus: Schulden kosten Zins, die Fabriken laufen weiter, aber Kaufen geht erst wieder mit positivem Konto.", true, 12))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 18)
	for t: String in ["", "letzte Minute", "seit Start"]:
		var l := _label(t, true, 11)
		l.autowrap_mode = TextServer.AUTOWRAP_OFF
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if not t.is_empty() else HORIZONTAL_ALIGNMENT_LEFT
		grid.add_child(l)
	var sum_min := 0.0
	var sum_all := 0.0
	for cat: String in Economy.CATEGORIES:
		var pm := w.economy.per_minute(cat, w.time)
		var tot := float(w.economy.totals.get(cat, 0.0))
		sum_min += pm
		sum_all += tot
		var cl := _label(Economy.CATEGORIES[cat], false, 13)
		cl.autowrap_mode = TextServer.AUTOWRAP_OFF
		cl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(cl)
		grid.add_child(_money_cell(pm))
		grid.add_child(_money_cell(tot))
	var sl := _label("Summe", false, 13)
	sl.autowrap_mode = TextServer.AUTOWRAP_OFF
	grid.add_child(sl)
	grid.add_child(_money_cell(sum_min))
	grid.add_child(_money_cell(sum_all))
	_finance_box.add_child(grid)
	var rc: Dictionary = w.running_costs()
	_finance_box.add_child(_label("Laufende Kosten jetzt: Löhne %s, Unterhalt %s, Zinsen %s pro Minute. Fabriken im Edit-Modus kosten nichts." % [WorldSim.format_money(float(rc["lohn"])), WorldSim.format_money(float(rc["unterhalt"])), WorldSim.format_money(float(rc["zinsen"]))], true, 12))


func _money_cell(v: float) -> Label:
	var l := Label.new()
	l.text = ("+" if v > 0.5 else "") + WorldSim.format_money(v)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.add_theme_font_override("font", UiTheme.mono())
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", UiTheme.OK if v > 0.5 else (UiTheme.BAD if v < -0.5 else UiTheme.TEXT_DIM))
	return l
