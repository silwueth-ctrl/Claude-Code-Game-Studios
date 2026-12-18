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
signal plant_remove_requested(parcel: Vector2i)
signal hub_remove_requested(parcel: Vector2i)
signal finance_closed
signal route_from_chosen(ep: Dictionary, mode: String)    ## start planning a route here ("lkw" or "zug")
signal route_to_chosen(ep: Dictionary)      ## finish it with this target
signal route_cancelled
signal route_auto_chosen(ep: Dictionary)      ## let the route planner find the way from here
signal plan_selected(index: int)
signal plan_vehicles_changed(delta: int)
signal plan_confirmed
signal plan_cancelled
signal scout_buy_requested
signal scout_dismiss_requested(scout_id: int)
signal route_trucks_changed(route_id: int, delta: int)
signal route_removed(route_id: int)
signal rename_requested(site_key: String)
signal overlay_toggled(layer: String, on: bool)

var game: Node   ## Main
var _root: Control
var _tools_panel: PanelContainer
var _tools_box: VBoxContainer
var _tool_btns: Dictionary = {}   ## tool -> Button
var _info_panel: PanelContainer
var _info_box: VBoxContainer
var _tabs: InfoTabs
var _hover_lbl: Label
var _finance: PanelContainer
var _finance_box: VBoxContainer
var _sig := ""
var _bp_sig := ""
var _routes_panel: PanelContainer
var _routes_box: VBoxContainer
var _routes_btn: Button
var _routes_sig := ""
var _scout_box: VBoxContainer     ## one line per scout (filled in refresh)
var _scout_sig := ""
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
	_build_routes_panel()
	_build_overlays()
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
	if w.has_trains():
		_add_tool("hub", "Umladestelle  ·  %s" % WorldSim.format_money(w.hub_cost()))
		_add_tool("rail", "Gleis ziehen  ·  %s / Abschnitt" % WorldSim.format_money(w.rail_cost()))
		_add_tool("rail_remove", "Gleis abreissen")
	if w.scouts != null and w.scouts.enabled():
		_section(_tools_box, "Erkundung")
		var buy := _button("Scout kaufen  ·  %s" % WorldSim.format_money(w.scouts.cost()))
		buy.pressed.connect(func() -> void: scout_buy_requested.emit())
		_tools_box.add_child(buy)
		_add_tool("scout", "Scout losschicken  ·  %s / Einsatz" % WorldSim.format_money(w.scouts.mission_cost()))
		_scout_box = VBoxContainer.new()
		_scout_box.add_theme_constant_override("separation", 2)
		_tools_box.add_child(_scout_box)
		_scout_sig = ""
	_section(_tools_box, "Strom")
	_add_tool("power", "Stromleitung ziehen  ·  %s / Abschnitt" % WorldSim.format_money(w.grid.line_cost()))
	_add_tool("power_remove", "Stromleitung abreissen")
	for pt: String in w.grid.plant_types():
		var pd := w.grid.plant_def(pt)
		_add_tool("plant:" + pt, "%s %d kW  ·  %s" % [String(pd.get("name", pt)), int(pd.get("kw", 0)), WorldSim.format_money(float(pd.get("cost", 0.0)))])
	_routes_btn = _button("Lkw-Routen", true)
	_routes_btn.toggled.connect(func(on: bool) -> void:
		_routes_panel.visible = on
		_routes_sig = ""
		_refresh_routes())
	_tools_box.add_child(_routes_btn)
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
	var hint := _label("Klick wählt eine Parzelle. Doppelklick auf eine Fabrik geht hinein. Strassen und Stromleitungen zieht man von Ecke zu Ecke entlang der Parzellengrenzen. Fabriken brauchen eine Stromleitung bis zum Umspannwerk oder zu einem Kraftwerk. Rechtsklick bricht ab.", true, 12)
	hint.custom_minimum_size.x = 226
	_tools_box.add_child(hint)
	_bp_sig = str(names)


func _add_tool(tool: String, text: String) -> void:
	var b := _button(text, true)
	b.pressed.connect(func() -> void: tool_chosen.emit(tool))
	_tools_box.add_child(b)
	_tool_btns[tool] = b


const OVERLAY_HELP := {
	"fluss": "Lkw-Routen mit Pfeilen in Fahrtrichtung: Breite = Paletten pro min, grau = nichts unterwegs",
	"probleme": "Rot Stopp/Engpass · gelb Warnung",
	"besitz": "Türkis = deins · frei: grün billig … rot teuer",
	"finanzen": "Gewinn pro min je Standort: grün plus · rot minus",
	"produktion": "Was jeder Standort pro min liefert",
	"nachfrage": "Rund um die Stadt: je röter, desto mehr Bedarf offen",
	"strom": "Fabriken: grün voller Strom · gelb gedrosselt · rot kein Anschluss; Leitungen gelb",
}
var _overlay_panel: PanelContainer
var overview_box: HBoxContainer   ## Standorte, Statistik, Ketten (added by the dashboards)
var _overlay_btns: Dictionary = {}
var _overlay_help: Label


## Row of overlay switches at the bottom left of the map (combinable).
func _build_overlays() -> void:
	_overlay_panel = _panel()
	_overlay_panel.anchor_top = 1.0
	_overlay_panel.anchor_bottom = 1.0
	_overlay_panel.offset_left = 12
	_overlay_panel.offset_bottom = -40
	_overlay_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var v := VBoxContainer.new()
	_overlay_panel.add_child(v)
	overview_box = HBoxContainer.new()
	v.add_child(overview_box)
	v.add_child(_label("Karten-Overlays (kombinierbar)", true, 12))
	var h := HBoxContainer.new()
	v.add_child(h)
	for k: String in MapOverlays.LAYERS:
		var b := _button(String(MapOverlays.LAYERS[k]), true)
		b.add_theme_font_size_override("font_size", 12)
		b.tooltip_text = String(OVERLAY_HELP[k])
		var layer := k
		b.toggled.connect(func(on: bool) -> void:
			overlay_toggled.emit(layer, on)
			_overlay_help_text())
		h.add_child(b)
		_overlay_btns[k] = b
	_overlay_help = _label("", true, 12)
	_overlay_help.visible = false
	v.add_child(_overlay_help)


func _overlay_help_text() -> void:
	var lines: Array[String] = []
	for k: String in _overlay_btns:
		if (_overlay_btns[k] as Button).button_pressed:
			lines.append("%s: %s" % [MapOverlays.LAYERS[k], OVERLAY_HELP[k]])
	_overlay_help.text = "\n".join(lines)
	_overlay_help.visible = not lines.is_empty()


## Switches overlay [param layer] on or off (command line, tests).
func set_overlay(layer: String, on: bool) -> void:
	if _overlay_btns.has(layer):
		(_overlay_btns[layer] as Button).button_pressed = on


func _build_info() -> void:
	_info_panel = _panel()
	_info_panel.anchor_left = 1.0
	_info_panel.anchor_right = 1.0
	_info_panel.offset_left = -312
	_info_panel.offset_right = -12
	_info_panel.offset_top = 12
	_info_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_tabs = InfoTabs.new(game.world.reg.bal("stats", "ranges_s", [300, 1800, 7200, 0]))
	_tabs.custom_minimum_size.x = 276
	_info_panel.add_child(_tabs)
	_info_box = _tabs.status
	_info_box.add_theme_constant_override("separation", 6)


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
	_routes_panel.visible = on and _routes_btn != null and _routes_btn.button_pressed
	_overlay_panel.visible = on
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
	for c: Control in [_tools_panel, _info_panel, _finance, _routes_panel, _overlay_panel]:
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
		if k in ["buy", "mine", "hub", "road", "power", "rail", "scout"] or k.begins_with("factory:") or k.begins_with("bp:") or k.begins_with("plant:"):
			b.disabled = w.money < 0.0 and not (w.freebuild or w.infinite_money)
	_refresh_scouts()
	if _routes_btn:
		var nt := w.fleet.vehicle_count(TruckFleet.MODE_TRAIN)
		_routes_btn.text = "Routen  ·  %d Routen, %d Lkw%s" % [w.fleet.routes.size(), w.fleet.vehicle_count(TruckFleet.MODE_TRUCK), (", %d Züge" % nt) if w.has_trains() else ""]
	if _info_panel.visible:
		_refresh_info()
	if _routes_panel.visible:
		_refresh_routes()
	if _finance.visible:
		_refresh_finance()


## One line per scout under the "Erkundung" tools: state, deposits found, sell button.
func _refresh_scouts() -> void:
	var w: WorldSim = game.world
	if _scout_box == null or not is_instance_valid(_scout_box) or w.scouts == null:
		return
	var sig := ""
	for sc: Dictionary in w.scouts.scouts:
		var pos: Vector2 = sc["pos"]
		sig += "%d:%s:%d:%d:%d;" % [int(sc["id"]), sc["state"], int(sc["found"]), roundi(pos.x * 2.0), roundi(pos.y * 2.0)]
	sig += "%d/%d" % [w.region.known.size(), w.region.deposits.size()]
	if sig == _scout_sig:
		return
	_scout_sig = sig
	for c in _scout_box.get_children():
		c.queue_free()
	_scout_box.add_child(_label("Vorkommen gefunden: %d von %d" % [w.region.known.size(), w.region.deposits.size()], true, 12))
	for sc: Dictionary in w.scouts.scouts:
		var row := HBoxContainer.new()
		var l := _label("%s  ·  %s  ·  %d gefunden" % [sc["name"], ScoutFleet.STATES.get(String(sc["state"]), ""), int(sc["found"])], false, 12)
		l.custom_minimum_size.x = 190
		row.add_child(l)
		var sell := _button("✕")
		sell.tooltip_text = "Scout verkaufen, halber Preis zurück"
		var sid := int(sc["id"])
		sell.pressed.connect(func() -> void: scout_dismiss_requested.emit(sid))
		row.add_child(sell)
		_scout_box.add_child(row)


func _refresh_info() -> void:
	var w: WorldSim = game.world
	var p: Vector2i = game.map_selection
	var plot: FactoryPlot = w.plot_by_id(int(w.region.sites[p])) if w.region.sites.has(p) else null
	var mine: SimMine = w.region.mines.get(p)
	var sig := "%s|%s|%s|%s|%d|%d|%d|%d|%s|%d|%s|%d|%d|%d" % [p, w.region.owned.has(p), plot.edit_mode if plot else "-", plot.floors.size() if plot else 0, int(w.money) / 500, w.region.roads.size() + w.region.rails.size() * 1000, w.region.power_lines.size(), w.region.plants.size() + w.region.hubs.size() * 100, w.region.plants.get(p, {}).get("name", "") if not w.region.hubs.has(p) else "h%d" % int(w.region.hubs[p].total_pallets()), int(mine.stock) if mine else -1, game.route_from, game.map_truck, game.route_pick_plot, int(w.time)]
	sig += "|%s" % _plan_sig()
	_tabs.set_context(_map_context(), w)
	_tabs.refresh_pages()
	sig += "|%d|%d" % [w.fleet.routes.size(), w.fleet.truck_count()]
	if plot:
		sig += "|%d" % roundi(w.economy.plot_upkeep(plot))
	if sig == _sig:
		return
	_sig = sig
	for c in _info_box.get_children():
		c.queue_free()
	if not (game.route_plan as Dictionary).is_empty():
		_plan_card()
		return
	if not (game.route_from as Dictionary).is_empty():
		_route_banner()
		if int(game.route_pick_plot) >= 0:
			_dock_choice(w.plot_by_id(int(game.route_pick_plot)), true)
			return
	if int(game.map_truck) >= 0:
		_truck_info(int(game.map_truck))
		return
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
		if w.region.is_known(p):
			var dep: Dictionary = w.region.deposits[p]
			var prod := String(dep["product"])
			txt += "Vorkommen  [b]%s[/b], %d %s/min\n" % [w.reg.display_name(prod), int(dep["rate_per_min"]), "L" if w.reg.is_liquid(prod) else "Stück"]
		txt += "Besitz  %s" % ("[color=#%s]deine Parzelle[/color]" % UiTheme.OK.to_html(false) if w.region.owned.has(p) else "zu kaufen")
	elif String(t.get("id", "")) == "stadt":
		txt += "Hier wohnen die Leute, die deine Waren kaufen."
	else:
		txt += "Lässt sich nicht bebauen."
	rows.text = txt
	_info_box.add_child(rows)
	if String(t.get("id", "")) == "stadt" and w.city_by_id(w.region.city_at(p)) != null:
		_city_info(w.region.city_at(p))
		_summary()
		return
	if mine:
		_info_box.add_child(HSeparator.new())
		_name_row(mine.name, "mine:%d_%d" % [p.x, p.y])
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
		_routes_here({"kind": "mine", "parcel": p}, "Neue Lkw-Route von hier", "Neue Zugroute von hier")
		var rmm := _button("Förderanlage abreissen  ·  +%s" % WorldSim.format_money(float(w.region.cfg.get("mine", {}).get("cost", 15000.0))))
		rmm.alignment = HORIZONTAL_ALIGNMENT_CENTER
		rmm.pressed.connect(func() -> void: mine_remove_requested.emit(p))
		_info_box.add_child(rmm)
	elif w.region.plants.has(p):
		_plant_info(p)
	elif w.region.hubs.has(p):
		_hub_info(p)
	elif plot:
		_info_box.add_child(HSeparator.new())
		_name_row(plot.name, "f%d" % plot.id)
		var pt := RichTextLabel.new()
		pt.bbcode_enabled = true
		pt.fit_content = true
		pt.scroll_active = false
		var state := "[color=#%s]Live[/color]" % UiTheme.OK.to_html(false) if not plot.edit_mode else "[color=#%s]Edit (steht, kostet nichts)[/color]" % UiTheme.WAIT.to_html(false)
		var machines := 0
		for f: FactorySim in plot.floors:
			machines += f.machines.size()
		var top := w.region.site_parcel(plot.id)
		pt.text = "Zustand  %s\nMaschinen  %d  ·  Arbeiter  %d\nLöhne  %s/min\nUnterhalt  %s/min\n%s\n%s" % [state, machines, w.economy.plot_workers(plot), WorldSim.format_money(w.economy.plot_wages(plot)), WorldSim.format_money(w.economy.plot_upkeep(plot)), _road_text(top, w.economy.hall_span(plot.size_id)), power_text(w, plot)]
		_info_box.add_child(pt)
		_dock_choice(plot, false)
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
		if w.region.is_known(p):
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


## Inspect context of what is selected on the map ({} = no Verlauf/Technik pages).
func _map_context() -> Dictionary:
	var w: WorldSim = game.world
	var p: Vector2i = game.map_selection
	if not (game.route_from as Dictionary).is_empty():
		return {}
	if int(game.map_truck) >= 0:
		return {"kind": "truck", "id": int(game.map_truck)}
	if not w.region.in_bounds(p):
		return {}
	if String(w.region.terrain(p).get("id", "")) == "stadt" and w.city_by_id(w.region.city_at(p)) != null:
		return {"kind": "city", "id": w.region.city_at(p)}
	if w.region.mines.has(p):
		return {"kind": "mine", "parcel": p}
	if w.region.sites.has(p):
		return {"kind": "plot", "plot": int(w.region.sites[p])}
	return {}


## Name row with a rename button.
func _name_row(name: String, key: String) -> void:
	var h := HBoxContainer.new()
	var l := _label(name, false, 15)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)
	var b := _button("✎")
	b.tooltip_text = "Umbenennen"
	b.pressed.connect(func() -> void: rename_requested.emit(key))
	h.add_child(b)
	_info_box.add_child(h)


func _rich(text: String) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.custom_minimum_size.x = 276
	r.text = text
	return r


func _center_button(text: String) -> Button:
	var b := _button(text)
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	return b


## While a route is being planned: where it starts, what to click, cancel.
func _route_banner() -> void:
	var w: WorldSim = game.world
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", UiTheme.card(Color(UiTheme.ACCENT, 0.22)))
	var v := VBoxContainer.new()
	box.add_child(v)
	var kind := "Automatische Route" if game.route_mode == "auto" else ("Neue Zugroute" if game.route_mode == "zug" else "Neue Lkw-Route")
	v.add_child(_label("%s ab %s" % [kind, w.fleet.endpoint_name(game.route_from)], false, 14))
	v.add_child(_label("Ziel anklicken: eine Fabrik (dann Eingangs-Dock wählen), eine Umladestelle oder die Stadt.", true, 12))
	var c := _center_button("Abbrechen")
	c.pressed.connect(func() -> void: route_cancelled.emit())
	v.add_child(c)
	_info_box.add_child(box)


## Routes that start or end at [param ep], with truck +/- and delete, and
## (when [param start_text] is set) a button to plan a new one from here.
func _routes_here(ep: Dictionary, start_text: String, train_text: String = "") -> void:
	var w: WorldSim = game.world
	for r: Dictionary in w.fleet.routes_at(ep):
		_route_row(_info_box, r, r["from"] == ep)
	if not start_text.is_empty():
		var b := _center_button(start_text)
		b.pressed.connect(func() -> void: route_from_chosen.emit(ep, TruckFleet.MODE_TRUCK))
		_info_box.add_child(b)
		var ba := _center_button("Automatische Route …")
		ba.pressed.connect(func() -> void: route_auto_chosen.emit(ep))
		_info_box.add_child(ba)
		if not train_text.is_empty() and w.has_trains():
			var bt := _center_button(train_text)
			bt.pressed.connect(func() -> void: route_from_chosen.emit(ep, TruckFleet.MODE_TRAIN))
			_info_box.add_child(bt)


func _plan_sig() -> String:
	var plan: Dictionary = game.route_plan
	if plan.is_empty():
		return "-"
	var sig := "%d" % int(plan["sel"])
	for p: Dictionary in plan["plans"]:
		sig += "/%d,%d,%s" % [int(p["vehicles"]), int(p["new_count"]), p["affordable"]]
	return sig


## The route planner's proposal: one card per mode (best first), vehicle count,
## missing segments, costs; build or cancel.
func _plan_card() -> void:
	var w: WorldSim = game.world
	var f: TruckFleet = w.fleet
	var plan: Dictionary = game.route_plan
	var plans: Array = plan["plans"]
	var sel := int(plan["sel"])
	_info_box.add_child(_label("Routenplan", false, 16))
	_info_box.add_child(_label("%s → %s" % [f.endpoint_name(plan["from"]), f.endpoint_name(plan["to"])], true, 12))
	var first_ok := true
	for i in plans.size():
		var p: Dictionary = plans[i]
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UiTheme.card(Color(UiTheme.ACCENT, 0.22) if i == sel else UiTheme.PANEL_2))
		var v := VBoxContainer.new()
		card.add_child(v)
		var ok := String(p["error"]).is_empty()
		var multi: bool = p["mode"] == RoutePlanner.MODE_MULTI
		var head := "%s%s" % [("Umsteigen: %s" % p["vehicle"]) if multi else ("Zug" if p["mode"] == "zug" else "Lkw"), ("  ·  schnellste" if ok and first_ok else "")]
		if ok:
			first_ok = false
		v.add_child(_label(head, false, 14))
		if not ok:
			v.add_child(_rich("[color=#%s]%s[/color]" % [UiTheme.BAD.to_html(false), p["error"]]))
		elif multi:
			var legs: Array = p["legs"]
			var txt := "über [b]%s[/b]\n" % (("neue Umladestelle (%s)" % WorldSim.format_money(p["hub_cost"])) if bool(p["new_hub"]) else f.endpoint_name(p["hub"]))
			for leg: Dictionary in legs:
				txt += "%s: %.0f s, %d × %s%s, neu %d Abschnitte\n" % [leg["vehicle"], leg["travel_s"], leg["vehicles"], leg["vehicle"], " (Route gibt es)" if bool(leg["existing"]) else "", leg["new_count"]]
			var mcap_ok := float(p["per_vehicle_per_min"]) >= float(p["source_per_min"]) * 0.98
			var mcol := UiTheme.OK if mcap_ok else UiTheme.WAIT
			txt += "Gesamt [b]%.0f s[/b] inkl. Umladen · Neu %s\n" % [p["travel_s"], WorldSim.format_money(float(p["infra_cost"]) + float(p["hub_cost"]))]
			txt += "Fahrzeuge %s · [color=#%s]%.1f[/color] von %.1f Pal./min" % [WorldSim.format_money(p["vehicle_cost"]), mcol.to_html(false), p["per_vehicle_per_min"], p["source_per_min"]]
			v.add_child(_rich(txt))
			var msb := _center_button("Diesen Plan wählen")
			msb.visible = i != sel
			msb.pressed.connect(func() -> void: plan_selected.emit(i))
			v.add_child(msb)
		else:
			var cap_ok := float(p["per_vehicle_per_min"]) * int(p["vehicles"]) >= float(p["source_per_min"]) * 0.98
			var col := UiTheme.OK if cap_ok else UiTheme.WAIT
			var txt := "Fahrzeit [b]%.0f s[/b] · Weg %.0f m\n" % [p["travel_s"], p["length_m"]]
			txt += "Neu: [b]%d[/b] Abschnitte (%s), vorhanden %d\n" % [p["new_count"], WorldSim.format_money(p["infra_cost"]), p["reused_count"]]
			txt += "%d × %s (%s) · [color=#%s]%.1f[/color] von %.1f Pal./min" % [p["vehicles"], p["vehicle"], WorldSim.format_money(p["vehicle_cost"]), col.to_html(false), float(p["per_vehicle_per_min"]) * int(p["vehicles"]), p["source_per_min"]]
			v.add_child(_rich(txt))
			var sb := _center_button("Diesen Plan wählen")
			sb.visible = i != sel
			sb.pressed.connect(func() -> void: plan_selected.emit(i))
			v.add_child(sb)
		_info_box.add_child(card)
	var cur: Dictionary = plans[sel]
	if String(cur["error"]).is_empty():
		var h := HBoxContainer.new()
		h.visible = cur["mode"] != RoutePlanner.MODE_MULTI
		var minus := _center_button("− %s" % cur["vehicle"])
		minus.disabled = int(cur["vehicles"]) <= 1
		minus.pressed.connect(func() -> void: plan_vehicles_changed.emit(-1))
		h.add_child(minus)
		var plus := _center_button("+ %s" % cur["vehicle"])
		plus.disabled = int(cur["vehicles"]) >= int(w.region.cfg.get("planner", {}).get("max_vehicles", 12))
		plus.pressed.connect(func() -> void: plan_vehicles_changed.emit(1))
		h.add_child(plus)
		_info_box.add_child(h)
		var go := _center_button("Bauen und kaufen  ·  %s" % WorldSim.format_money(cur["total_cost"]))
		go.disabled = not bool(cur["affordable"])
		go.pressed.connect(func() -> void: plan_confirmed.emit())
		_info_box.add_child(go)
		if not bool(cur["affordable"]):
			_info_box.add_child(_label("Nicht genug Geld für diesen Plan.", true, 12))
	var c := _center_button("Abbrechen")
	c.pressed.connect(func() -> void: plan_cancelled.emit())
	_info_box.add_child(c)


## One route: names, trucks with − / +, rate against the source, delete.
func _route_row(parent: VBoxContainer, r: Dictionary, outgoing: bool) -> void:
	var w: WorldSim = game.world
	var f: TruckFleet = w.fleet
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UiTheme.card(UiTheme.PANEL_2))
	var v := VBoxContainer.new()
	card.add_child(v)
	var other: Dictionary = r["to"] if outgoing else r["from"]
	var prod := f.route_product(r)
	var vn := f.vehicle_name(r)
	var title := ("→ " if outgoing else "← ") + f.endpoint_name(other)
	if outgoing == false and parent == _routes_box:
		title = "%s → %s" % [f.endpoint_name(r["from"]), f.endpoint_name(r["to"])]
	if TruckFleet.mode_of(r) == TruckFleet.MODE_TRAIN:
		title = "Zug · " + title
	v.add_child(_label(title, false, 13))
	var cap := f.capacity_per_min(r)
	var src := f.source_per_min(r)
	var col := UiTheme.OK if cap >= src * 0.98 else UiTheme.WAIT
	var no_path := (r["path"] as Array).is_empty()
	var info := "%s%d %s · Weg %.0f m · Umlauf %.0f s\nTransport [color=#%s]%.1f[/color] / Quelle %.1f Paletten/min" % [("%s · " % w.reg.display_name(prod)) if not prod.is_empty() else "", (r["trucks"] as Array).size(), vn, float(r["length_m"]), f.cycle_s(r), col.to_html(false), cap, src]
	if no_path:
		info = "[color=#%s]Keine %s mehr[/color]" % [UiTheme.BAD.to_html(false), "Gleisverbindung" if vn == "Zug" else "Strassenverbindung"]
	elif cap < src * 0.98:
		info += "\n[color=#%s]Zu wenig %s: %d würden reichen[/color]" % [UiTheme.WAIT.to_html(false), "Züge" if vn == "Zug" else "Lkw", ceili(src / maxf(cap / maxf(1.0, (r["trucks"] as Array).size()), 0.001))]
	v.add_child(_rich(info))
	var h := HBoxContainer.new()
	var rid := int(r["id"])
	var minus := _center_button("− " + vn)
	minus.disabled = (r["trucks"] as Array).size() <= 1
	minus.pressed.connect(func() -> void: route_trucks_changed.emit(rid, -1))
	h.add_child(minus)
	var plus := _center_button("+ %s  %s" % [vn, WorldSim.format_money(f.truck_cost(r))])
	plus.disabled = not w.can_pay(f.truck_cost(r))
	plus.pressed.connect(func() -> void: route_trucks_changed.emit(rid, 1))
	h.add_child(plus)
	var del := _center_button("Route löschen")
	del.pressed.connect(func() -> void: route_removed.emit(rid))
	h.add_child(del)
	v.add_child(h)
	parent.add_child(card)


## Docks of [param plot] as route ends: exit docks can start a route;
## when [param pick_target] the entry docks are the choices.
func _dock_choice(plot: FactoryPlot, pick_target: bool) -> void:
	if plot == null:
		return
	var w: WorldSim = game.world
	var docks: Array = plot.ground().docks.values().filter(func(d: SimDock) -> bool: return not d.vertical and not d.is_spawnbox)
	if pick_target:
		_info_box.add_child(_label("Ziel-Dock in %s" % plot.name, false, 15))
	var any := false
	for d: SimDock in docks:
		var ep := {"kind": "dock", "plot": plot.id, "dock": d.id}
		if pick_target:
			if not d.is_input:
				continue
			any = true
			var b := _center_button("Eingang %d%s" % [d.id, (" · " + w.reg.display_name(d.product)) if not d.product.is_empty() else ""])
			b.pressed.connect(func() -> void: route_to_chosen.emit(ep))
			_info_box.add_child(b)
			continue
		any = true
		var what := ""
		if d.is_input:
			what = "Eingang %d%s" % [d.id, (" · " + w.reg.display_name(d.product)) if not d.product.is_empty() else ""]
		else:
			var prods: Array = d.delivered.keys()
			what = "Ausgang %d%s · %d auf Vorrat" % [d.id, (" · " + ", ".join(prods.map(func(x: String) -> String: return w.reg.display_name(x)))) if not prods.is_empty() else "", d.outbox.size()]
		_section(_info_box, what)
		_routes_here(ep, "" if d.is_input else "Lkw-Route ab Ausgang %d" % d.id, "" if d.is_input else "Zugroute ab Ausgang %d" % d.id)
	if not any:
		_info_box.add_child(_label("Keine Eingangs-Docks. Erst in der Fabrik ein Eingangs-Dock bauen." if pick_target else "Noch keine Docks: in der Fabrik Eingangs- und Ausgangs-Docks bauen, dann hier Lkw-Routen anlegen.", true, 12))
	if pick_target:
		_info_box.add_child(_label("Ohne Lkw liefern Eingangs-Docks in der Region nichts.", true, 12))


## The selected truck: what it carries, from where to where, what it does.
func _truck_info(truck_id: int) -> void:
	var w: WorldSim = game.world
	var f: TruckFleet = w.fleet
	for r: Dictionary in f.routes:
		for t: Dictionary in r["trucks"]:
			if int(t["id"]) != truck_id:
				continue
			_info_box.add_child(_label("%s %d" % [String(f.vcfg(r).get("name", f.vehicle_name(r))), truck_id], false, 16))
			var cargo := "leer"
			if float(t["units"]) > 0.0:
				var prod := String((t["cargo"] as Array)[0]["p"]) if not (t["cargo"] as Array).is_empty() else ""
				cargo = "%.1f von %d Paletten %s" % [float(t["units"]), int(f.pallets_per_truck(r)), w.reg.display_name(prod)]
			var state := String(TruckFleet.STATES.get(String(t["state"]), String(t["state"])))
			if bool(t.get("waiting", false)):
				state += " · wartet (%s)" % ("Ziel nimmt nichts mehr" if String(t["state"]) == "entladen" else "nichts zum Laden")
			var eta := ""
			if String(t["state"]) in ["hin", "zurueck"]:
				eta = "\nAnkunft in  %.0f s" % maxf(0.0, f.travel_s(r) - float(t["t"]))
			_info_box.add_child(_rich("Ladung  [b]%s[/b]\nVon  %s\nNach  %s\nZustand  %s%s" % [cargo, f.endpoint_name(r["from"]), f.endpoint_name(r["to"]), state, eta]))
			_route_row(_info_box, r, true)
			return
	_info_box.add_child(_label("Lkw nicht mehr da", true, 13))


## City: needs, open demand, fixed price and how much of it you cover.
func _city_info(city_id: int) -> void:
	var w: WorldSim = game.world
	var c: SimCity = w.city_by_id(city_id)
	_info_box.add_child(HSeparator.new())
	_info_box.add_child(_label("%s · %d Einwohner" % [c.name, c.population], false, 15))
	var g := GridContainer.new()
	g.columns = 4
	g.add_theme_constant_override("h_separation", 10)
	for hdr: String in ["Ware", "Bedarf/min", "Preis", "gedeckt"]:
		var l := _label(hdr, true, 11)
		l.autowrap_mode = TextServer.AUTOWRAP_OFF
		g.add_child(l)
	var rows: Array = c.needs.keys()
	rows.sort_custom(func(a: String, b: String) -> bool: return float(c.needs[a]) * c.unit_price(a) > float(c.needs[b]) * c.unit_price(b))
	for p: String in rows:
		var cov := c.coverage(p, w.time)
		var name := _label(w.reg.display_name(p), false, 12)
		name.autowrap_mode = TextServer.AUTOWRAP_OFF
		g.add_child(name)
		g.add_child(_num("%.1f%s" % [float(c.needs[p]), " L" if w.reg.is_liquid(p) else ""], UiTheme.TEXT))
		g.add_child(_num(WorldSim.format_money(c.unit_price(p)) if c.unit_price(p) >= 1.0 else "%.2f $" % c.unit_price(p), UiTheme.TEXT_DIM))
		g.add_child(_num("%d %%" % roundi(cov * 100.0), UiTheme.OK if cov >= 0.95 else (UiTheme.WAIT if cov > 0.0 else UiTheme.GREY)))
	_info_box.add_child(g)
	_info_box.add_child(_label("Eine Lieferung wird bis zum offenen Bedarf (höchstens 10 Minuten) zum festen Preis verkauft. Verkauft bisher: %s" % WorldSim.format_money(c.income), true, 12))
	_info_box.add_child(_label("Wächst bis %d Einwohner, wenn mindestens die Hälfte der Waren zur Hälfte gedeckt ist (jetzt %d %%)." % [c.max_population(), roundi(c.satisfied_share(w.time) * 100.0)], true, 12))
	if not c.order.is_empty():
		var oc := UiTheme.WAIT
		var ol := _label("Sonderauftrag: %d × %s, noch %d min, Preis × %.1f" % [int(c.order["n"]), w.reg.display_name(String(c.order["p"])), int(ceilf(float(c.order["left_s"]) / 60.0)), float(c.order["price_factor"])], false, 12)
		ol.add_theme_color_override("font_color", oc)
		_info_box.add_child(ol)
	_routes_here({"kind": "city", "id": city_id}, "")
	if not (game.route_from as Dictionary).is_empty():
		var b := _center_button("Route hierher (Stadt)")
		b.pressed.connect(func() -> void: route_to_chosen.emit({"kind": "city", "id": city_id}))
		_info_box.add_child(b)


func _num(text: String, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.add_theme_font_override("font", UiTheme.mono())
	l.add_theme_font_size_override("font_size", 12)
	l.add_theme_color_override("font_color", col)
	return l


func _build_routes_panel() -> void:
	_routes_panel = _panel()
	_routes_panel.anchor_left = 0.5
	_routes_panel.anchor_right = 0.5
	_routes_panel.anchor_top = 1.0
	_routes_panel.anchor_bottom = 1.0
	_routes_panel.offset_left = -260
	_routes_panel.offset_right = 260
	_routes_panel.offset_bottom = -60
	_routes_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_routes_panel.visible = false
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(500, 260)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_routes_panel.add_child(sc)
	_routes_box = VBoxContainer.new()
	_routes_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_routes_box)


func _refresh_routes() -> void:
	var w: WorldSim = game.world
	var sig := "%d|%d|%d|%d" % [w.fleet.routes.size(), w.fleet.truck_count(), int(w.time) / 2, int(w.money) / 1000]
	if sig == _routes_sig:
		return
	_routes_sig = sig
	for c in _routes_box.get_children():
		c.queue_free()
	_routes_box.add_child(_label("Routen", false, 16))
	if w.fleet.routes.is_empty():
		_routes_box.add_child(_label("Noch keine Route. Wähle eine Förderanlage oder eine Fabrik mit Ausgangs-Dock und lege dort eine Lkw-Route (oder Zugroute) an.", true, 12))
	for r: Dictionary in w.fleet.routes:
		_route_row(_routes_box, r, false)


## "Strasse: angeschlossen" or a hint, for a site of [param span] parcels at [param p].
func _road_text(p: Vector2i, span: int) -> String:
	var w: WorldSim = game.world
	var t := "Strasse  [color=#%s]angeschlossen[/color]" % UiTheme.OK.to_html(false) if w.region.site_connected(p, span) else "Strasse  [color=#%s]fehlt, Lkw kommen nicht hin[/color]" % UiTheme.WAIT.to_html(false)
	if w.has_trains():
		t += "\nGleis  [color=#%s]angeschlossen[/color]" % UiTheme.OK.to_html(false) if w.region.site_connected(p, span, true) else "\nGleis  [color=#%s]fehlt, Züge kommen nicht hin[/color]" % UiTheme.TEXT_DIM.to_html(false)
	return t


## Power state of [param plot] as one BBCode line.
static func power_text(w: WorldSim, plot: FactoryPlot) -> String:
	if w.grid == null:
		return ""
	var kw := w.plot_power_kw(plot)
	var nid := w.grid.net_of_plot(plot.id)
	if nid < 0:
		return "Strom  [color=#%s]kein Anschluss, Maschinen stehen still[/color]" % UiTheme.BAD.to_html(false)
	var f := w.grid.factor_of(plot.id)
	var n: Dictionary = w.grid.nets.get(nid, {})
	var src := "Umspannwerk" if bool(n.get("feed", false)) else "nur Kraftwerk"
	if f < 0.999:
		return "Strom  [color=#%s]gedrosselt auf %d %%[/color] (%s)  ·  %d kW" % [UiTheme.WAIT.to_html(false), roundi(f * 100.0), src, roundi(kw.y)]
	return "Strom  [color=#%s]angeschlossen[/color] (%s)  ·  %d / %d kW" % [UiTheme.OK.to_html(false), src, roundi(kw.y), roundi(kw.x)]


## Info for the Umladestelle on parcel [param p]: connections, yard stock, routes.
func _hub_info(p: Vector2i) -> void:
	var w: WorldSim = game.world
	var h: SimHub = w.region.hubs[p]
	var ep := {"kind": "hub", "parcel": p}
	_info_box.add_child(HSeparator.new())
	_name_row(h.name, "hub:%d_%d" % [p.x, p.y])
	var ok := UiTheme.OK.to_html(false)
	var bad := UiTheme.WAIT.to_html(false)
	var road := w.region.site_connected(p, 1, false)
	var rail := w.region.site_connected(p, 1, true)
	var txt := "Strasse  [color=#%s]%s[/color]\nGleis  [color=#%s]%s[/color]\n" % [ok if road else bad, "angeschlossen" if road else "fehlt", ok if rail else bad, "angeschlossen" if rail else "fehlt"]
	txt += "Hof  %.1f / %.0f Paletten\n" % [h.total_pallets(), h.capacity_pallets]
	var by := h.pallets_by_product()
	for prod: String in by:
		txt += "   %s  %.1f Pal.\n" % [w.reg.display_name(prod), float(by[prod])]
	txt += "Umgeschlagen  %.0f rein · %.0f raus\n" % [h.moved_in, h.moved_out]
	var cfg: Dictionary = w.region.cfg.get("hub", {})
	txt += "Arbeiter  %d  ·  Unterhalt %s/min" % [int(cfg.get("workers", 3)), WorldSim.format_money(float(cfg.get("upkeep_per_min", 10.0)))]
	_info_box.add_child(_rich(txt))
	var bar := ProgressBar.new()
	bar.max_value = h.capacity_pallets
	bar.value = h.total_pallets()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(276, 12)
	_info_box.add_child(bar)
	_routes_here(ep, "Neue Lkw-Route von hier", "Neue Zugroute von hier")
	var rm := _button("Umladestelle abreissen  ·  +%s" % WorldSim.format_money(w.hub_cost()))
	rm.alignment = HORIZONTAL_ALIGNMENT_CENTER
	rm.pressed.connect(func() -> void: hub_remove_requested.emit(p))
	_info_box.add_child(rm)


## Info for the power plant on parcel [param p].
func _plant_info(p: Vector2i) -> void:
	var w: WorldSim = game.world
	var pl: Dictionary = w.region.plants[p]
	var pd := w.grid.plant_def(String(pl["type"]))
	_info_box.add_child(HSeparator.new())
	_name_row(String(pl["name"]), "kw:%d_%d" % [p.x, p.y])
	var nid := int(w.grid.plant_net.get(p, -1))
	var t := RichTextLabel.new()
	t.bbcode_enabled = true
	t.fit_content = true
	t.scroll_active = false
	t.custom_minimum_size.x = 276
	var txt := "Leistung  %d kW\nUnterhalt  %s/min\n" % [int(pd.get("kw", 0)), WorldSim.format_money(float(pd.get("upkeep_per_min", 0.0)))]
	if nid < 0:
		txt += "Netz  [color=#%s]keine Leitung, Strom geht verloren[/color]" % UiTheme.WAIT.to_html(false)
	else:
		var n: Dictionary = w.grid.nets.get(nid, {})
		txt += "Netz  Bedarf %d kW, Leistung %d kW\n" % [roundi(float(n.get("demand", 0.0))), roundi(float(n.get("supply", 0.0)))]
		if bool(n.get("feed", false)):
			txt += "Am Umspannwerk  [color=#%s]Überschuss %d kW wird verkauft[/color]" % [UiTheme.OK.to_html(false), roundi(float(n.get("export", 0.0)))]
		else:
			txt += "Kein Umspannwerk im Netz: Überschuss geht verloren"
	t.text = txt
	_info_box.add_child(t)
	var rm := _button("%s abreissen  ·  +%s" % [String(pd.get("name", "Kraftwerk")), WorldSim.format_money(float(pd.get("cost", 0.0)))])
	rm.alignment = HORIZONTAL_ALIGNMENT_CENTER
	rm.pressed.connect(func() -> void: plant_remove_requested.emit(p))
	_info_box.add_child(rm)


## Short region summary under the parcel info.
func _summary() -> void:
	var w: WorldSim = game.world
	_info_box.add_child(HSeparator.new())
	var s := _label("Land %d Parzellen  ·  Fabriken %d  ·  Förderanlagen %d  ·  Strasse %d Abschnitte  ·  Gleis %d Abschnitte  ·  Stromleitung %d Abschnitte  ·  Strom: Bedarf %d kW, Kraftwerke %d kW, Zukauf %d kW" % [w.region.owned.size(), w.plots.size(), w.region.mines.size(), w.region.roads.size(), w.region.rails.size(), w.region.power_lines.size(), roundi(w.grid.demand_kw), roundi(w.grid.supply_kw), roundi(w.grid.import_kw)], true, 12)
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
	_finance_box.add_child(_label("Laufende Kosten jetzt: Löhne %s, Unterhalt %s, Stromzukauf %s, Zinsen %s pro Minute. Fabriken im Edit-Modus kosten nichts." % [WorldSim.format_money(float(rc["lohn"])), WorldSim.format_money(float(rc["unterhalt"])), WorldSim.format_money(float(rc["strom"])), WorldSim.format_money(float(rc["zinsen"]))], true, 12))


func _money_cell(v: float) -> Label:
	var l := Label.new()
	l.text = ("+" if v > 0.5 else "") + WorldSim.format_money(v)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.add_theme_font_override("font", UiTheme.mono())
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", UiTheme.OK if v > 0.5 else (UiTheme.BAD if v < -0.5 else UiTheme.TEXT_DIM))
	return l
