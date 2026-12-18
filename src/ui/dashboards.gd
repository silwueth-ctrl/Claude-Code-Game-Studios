class_name Dashboards
extends Control
## The overview tools of the concept section "Hilfs-Tools (Überblick
## behalten)" that are not tied to one clicked object:
## - global statistics menu (Übersicht, Produktion, Vermögen, Kredite,
##   Versicherungen, Handel, Transport, Stadt) with drill-down,
## - statistics of one factory (throughput, utilisation, costs, bottleneck history),
## - the site list (every factory, Förderanlage and the city with a status lamp),
## - the small context display in a factory view,
## - the rename box.
## Display only: changes go out as signals (jump, rename, chain view).

signal jump_requested(target: Dictionary)   ## like a notification: plot_id/floor/cell or parcel/truck/city
signal rename_confirmed(site_key: String, new_name: String)
signal chain_requested(product: String)

var game: Node
var world: WorldSim:
	get:
		return game.world

var rename: RenamePopup
var _win: PanelContainer
var _win_title: Label
var _win_tabs: TabBar
var _win_body: VBoxContainer
var _win_scroll: ScrollContainer
var _mode := ""          ## "stats", "plot", "sites" or "" (closed)
var _plot_id := -1
var _tab_names: Array[String] = []
var _range: RangePicker
var _updaters: Array[Callable] = []
var _t := 0.0
var _struct_sig := ""
var _mini: PanelContainer
var _mini_title: Label
var _mini_text: RichTextLabel
var _mini_buttons: Array[Control] = []
var btn_stats: Button
var btn_sites: Button
var btn_chain: Button

const REGION_TABS: Array[String] = ["Übersicht", "Produktion", "Vermögen", "Kredite", "Versicherungen", "Handel", "Transport", "Stadt"]
const TEST_TABS: Array[String] = ["Übersicht", "Produktion", "Handel"]


func setup(g: Node) -> void:
	game = g
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = UiTheme.make()
	_build_window()
	_build_mini()
	rename = RenamePopup.new()
	add_child(rename)
	rename.confirmed.connect(func(k: String, n: String) -> void: rename_confirmed.emit(k, n))


## Adds the buttons "Standorte", "Statistik" and "Ketten" to [param bar] (the map).
func add_buttons(bar: HBoxContainer, at: int) -> void:
	btn_sites = _btn("Standorte", "Alle Fabriken, Förderanlagen und die Stadt mit Status (L)")
	btn_sites.pressed.connect(func() -> void: toggle("sites"))
	btn_stats = _btn("Statistik", "Finanzen, Produktion, Vermögen, Handel … (G)")
	btn_stats.pressed.connect(func() -> void: toggle("stats"))
	btn_chain = _btn("Ketten", "Produktionsketten-Überblick: Endprodukt wählen, ganze Kette sehen (J)")
	btn_chain.pressed.connect(func() -> void: chain_requested.emit(""))
	for b: Button in [btn_chain, btn_stats, btn_sites]:
		bar.add_child(b)
		bar.move_child(b, at)


func _btn(text: String, tip: String = "") -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	return b


func _label(text: String, dim: bool = false, size: int = 14) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	if dim:
		l.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	return l


func _rich(text: String = "") -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.text = UiTheme.bb(text)
	return r


# --- window ------------------------------------------------------------------

func _build_window() -> void:
	_win = PanelContainer.new()
	add_child(_win)
	UiTheme.decorate(_win)
	_win.set_anchors_preset(Control.PRESET_CENTER)
	_win.offset_left = -430
	_win.offset_right = 430
	_win.offset_top = -280
	_win.offset_bottom = 270
	_win.visible = false
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_win.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	_win_title = _label("", false, 18)
	_win_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_win_title)
	_range = RangePicker.new(world_ranges(), 1800.0)
	_range.changed.connect(func(_r: float) -> void: _update())
	head.add_child(_range)
	var close := _btn("✕", "Schliessen (Esc)")
	close.pressed.connect(close_window)
	head.add_child(close)
	_win_tabs = TabBar.new()
	_win_tabs.focus_mode = Control.FOCUS_NONE
	_win_tabs.tab_changed.connect(func(_i: int) -> void: _build_page())
	v.add_child(_win_tabs)
	_win_scroll = ScrollContainer.new()
	_win_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_win_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(_win_scroll)
	_win_body = VBoxContainer.new()
	_win_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_win_body.add_theme_constant_override("separation", 10)
	_win_scroll.add_child(_win_body)


func world_ranges() -> Array:
	return game.world.reg.bal("stats", "ranges_s", [300, 1800, 7200, 0])


func is_open() -> bool:
	return _win.visible or rename.is_open()


func is_over_ui(pos: Vector2) -> bool:
	# The mini display lets clicks through except on its buttons.
	if _mini.visible:
		for b: Control in _mini_buttons:
			if b.get_global_rect().has_point(pos):
				return true
	for c: Control in [_win, rename]:
		if c.visible and c.get_global_rect().has_point(pos):
			return true
	return false


## Opens or closes a window: "stats", "sites", or "plot" (factory statistics).
func toggle(mode: String, plot_id: int = -1) -> void:
	if _win.visible and _mode == mode and (mode != "plot" or plot_id == _plot_id):
		close_window()
	else:
		open(mode, plot_id)


func open(mode: String, plot_id: int = -1, tab: int = 0) -> void:
	_mode = mode
	_plot_id = plot_id
	_win.visible = true
	_win_tabs.clear_tabs()
	_tab_names = []
	match mode:
		"stats":
			_tab_names = REGION_TABS if world.is_region() else TEST_TABS
			_win_title.text = "Statistik"
		"sites":
			_win_title.text = "Standorte"
		"plot":
			var p := world.plot_by_id(plot_id)
			_win_title.text = "Statistik · %s" % (p.name if p else "?")
	for n in _tab_names:
		_win_tabs.add_tab(n)
	_win_tabs.visible = not _tab_names.is_empty()
	_range.visible = mode != "sites"
	if not _tab_names.is_empty():
		_win_tabs.current_tab = clampi(tab, 0, _tab_names.size() - 1)
	_build_page()
	_sync_buttons()


func open_tab(name: String) -> void:
	var tabs: Array[String] = REGION_TABS if world.is_region() else TEST_TABS
	var i := tabs.find(name)
	open("stats", -1, maxi(0, i))


func close_window() -> void:
	_win.visible = false
	_mode = ""
	_sync_buttons()


func _sync_buttons() -> void:
	if btn_stats and is_instance_valid(btn_stats):
		btn_stats.add_theme_color_override("font_color", UiTheme.TEAL if _mode == "stats" else UiTheme.TEXT)
		btn_sites.add_theme_color_override("font_color", UiTheme.TEAL if _mode == "sites" else UiTheme.TEXT)


func _process(delta: float) -> void:
	_t -= delta
	if _t > 0.0:
		return
	_t = 0.5
	if _win.visible:
		var sig := _structure_sig()
		if sig != _struct_sig:
			_build_page()
		else:
			_update()
	_update_mini()


## Changes in what exists (not in values) rebuild the open page.
func _structure_sig() -> String:
	var s := "%s|%d|%d|" % [_mode, _plot_id, _win_tabs.current_tab]
	for p: FactoryPlot in world.plots:
		s += "%d:%s:%s;" % [p.id, p.name, p.edit_mode]
	if world.region != null:
		s += "m%d r%d" % [world.region.mines.size(), world.fleet.routes.size()]
		for m: SimMine in world.region.mines.values():
			s += m.name
	return s


func _update() -> void:
	for u in _updaters:
		u.call()


func _clear() -> void:
	_updaters.clear()
	for c in _win_body.get_children():
		c.queue_free()


func _build_page() -> void:
	_struct_sig = _structure_sig()
	_clear()
	match _mode:
		"stats":
			var name := _tab_names[_win_tabs.current_tab] if not _tab_names.is_empty() else "Übersicht"
			match name:
				"Übersicht":
					_page_overview()
				"Produktion":
					_page_production()
				"Vermögen":
					_page_assets()
				"Kredite":
					_page_debt()
				"Versicherungen":
					_page_insurance()
				"Handel":
					_page_trade()
				"Transport":
					_page_transport()
				"Stadt":
					_page_city()
		"plot":
			_page_plot()
		"sites":
			_page_sites()
	_update()


# --- building blocks -------------------------------------------------------------

func _heading(text: String, parent: Control = null) -> void:
	var l := _label(text, true, 13)
	(parent if parent else _win_body).add_child(l)


## Row of key figures: [[label, Callable -> [text, Color]]].
func _kpis(items: Array) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	_win_body.add_child(h)
	for it: Array in items:
		var p := PanelContainer.new()
		p.add_theme_stylebox_override("panel", UiTheme.card(UiTheme.PANEL_2, UiTheme.RADIUS_BUTTON))
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(p)
		var v := VBoxContainer.new()
		p.add_child(v)
		v.add_child(_label(String(it[0]), true, 12))
		var val := Label.new()
		val.add_theme_font_override("font", UiTheme.mono())
		val.add_theme_font_size_override("font_size", 18)
		v.add_child(val)
		var f: Callable = it[1]
		_updaters.append(func() -> void:
			var r: Array = f.call()
			val.text = String(r[0])
			val.add_theme_color_override("font_color", r[1] if r.size() > 1 else UiTheme.TEXT))


## Line chart of history keys: [[key, label], ...].
func _chart(title: String, fmt: String, keys: Array, height: float = 150.0, parent: Control = null) -> LineChart:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	(parent if parent else _win_body).add_child(box)
	_heading(title, box)
	var ch := LineChart.new()
	ch.fmt = fmt
	ch.custom_minimum_size = Vector2(300, height)
	box.add_child(ch)
	_updaters.append(func() -> void:
		var s: Array[Dictionary] = []
		for k: Array in keys:
			var e := {"label": String(k[1]), "pts": world.stats.points(String(k[0]), _range.range_s, world.time)}
			if k.size() > 2:
				e["color"] = k[2]
			s.append(e)
		ch.set_series(s))
	return ch


func _bars(title: String, capacity: bool, rows_fn: Callable, on_click: Callable = Callable(), parent: Control = null) -> BarList:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	(parent if parent else _win_body).add_child(box)
	_heading(title, box)
	var bl := BarList.new()
	bl.capacity = capacity
	bl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(bl)
	if on_click.is_valid():
		bl.row_clicked.connect(on_click)
	_updaters.append(func() -> void: bl.set_rows(rows_fn.call()))
	return bl


func _donut(title: String, seg_fn: Callable, on_click: Callable = Callable(), parent: Control = null) -> DonutChart:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	(parent if parent else _win_body).add_child(box)
	_heading(title, box)
	var d := DonutChart.new()
	d.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(d)
	if on_click.is_valid():
		d.segment_clicked.connect(on_click)
	_updaters.append(func() -> void:
		var r: Array = seg_fn.call()
		d.set_segments(r[0], String(r[1])))
	return d


func _row2() -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	_win_body.add_child(h)
	return h


func _note(text: String) -> void:
	var r := _rich("[color={DIM}]%s[/color]" % text)
	_win_body.add_child(r)


static func _money(v: float) -> Array:
	return [WorldSim.format_money(v), UiTheme.OK if v > 0.5 else (UiTheme.BAD if v < -0.5 else UiTheme.TEXT)]


func _per_min(cat: String) -> float:
	return world.economy.per_minute(cat, world.time) if world.economy else 0.0


# --- global statistics -----------------------------------------------------------

func _page_overview() -> void:
	var region := world.is_region()
	if region:
		_kpis([
			["Gesamtvermögen", func() -> Array: return [WorldSim.format_money(world.net_worth()), UiTheme.TEXT]],
			["Geld", func() -> Array: return _money(world.money)],
			["Cashflow pro min", func() -> Array:
				var c := _per_min("stadt") + _per_min("haendler") + _per_min("strom_verkauf") + _per_min("lohn") + _per_min("unterhalt") + _per_min("zinsen") + _per_min("strom")
				return _money(c)],
			["Schulden", func() -> Array: return [WorldSim.format_money(maxf(0.0, -world.money)), UiTheme.BAD if world.money < 0.0 else UiTheme.TEXT_DIM]],
		])
		_chart("Geld und Vermögen", "money", [["g:geld", "Geld"], ["g:vermoegen", "Vermögen"]])
		_chart("Cashflow pro min (Netto-Gewinn)", "money", [["g:cashflow", "Netto", UiTheme.TEAL], ["g:einnahmen", "Einnahmen", UiTheme.OK], ["g:ausgaben", "Ausgaben", UiTheme.BAD]], 130.0)
		var h := _row2()
		_donut("Einnahmen nach Quelle (gesamt)", func() -> Array:
			var t: Dictionary = world.economy.totals
			var segs: Array[Dictionary] = [
				{"label": "Verkauf Stadt", "value": maxf(0.0, float(t.get("stadt", 0.0))), "color": UiTheme.OK, "meta": "Stadt"},
				{"label": "Verkauf Händler", "value": maxf(0.0, float(t.get("haendler", 0.0))), "color": UiTheme.TEAL, "meta": "Handel"},
				{"label": "Verkauf Strom", "value": maxf(0.0, float(t.get("strom_verkauf", 0.0))), "color": UiTheme.WAIT, "meta": "Handel"},
			]
			return [segs, WorldSim.format_money(float(t.get("stadt", 0.0)) + float(t.get("haendler", 0.0)) + float(t.get("strom_verkauf", 0.0)))],
			func(meta: Variant) -> void: open_tab(String(meta)), h)
		_donut("Ausgaben nach Art (gesamt)", func() -> Array:
			var t: Dictionary = world.economy.totals
			var segs: Array[Dictionary] = []
			var spec := [["lohn", "Löhne", UiTheme.WAIT, "Produktion"], ["unterhalt", "Unterhalt", UiTheme.ACCENT_HOVER, "Produktion"], ["zinsen", "Schuldzinsen", UiTheme.BAD, "Kredite"], ["strom", "Stromzukauf", UiTheme.TEAL, "Handel"], ["bau", "Bauen", UiTheme.GREY, "Vermögen"], ["land", "Landkauf", UiTheme.MAGENTA, "Vermögen"]]
			var sum := 0.0
			for s: Array in spec:
				var v := maxf(0.0, -float(t.get(s[0], 0.0)))
				sum += v
				segs.append({"label": s[1], "value": v, "color": s[2], "meta": s[3]})
			return [segs, WorldSim.format_money(sum)],
			func(meta: Variant) -> void: open_tab(String(meta)), h)
	else:
		_kpis([
			["Geld", func() -> Array: return _money(world.money)],
			["Händler-Einnahmen gesamt", func() -> Array: return [WorldSim.format_money(world.trader_income), UiTheme.TEXT]],
			["Fabriken", func() -> Array: return ["%d" % world.plots.size(), UiTheme.TEXT]],
		])
		_chart("Geld", "money", [["g:geld", "Geld"]])
	_heading("Warnhinweise (nur was eine Entscheidung braucht)")
	var warn := VBoxContainer.new()
	_win_body.add_child(warn)
	var sig := [""]
	_updaters.append(func() -> void:
		var items: Array[Dictionary] = game.problems.items
		var s := ""
		for e: Dictionary in items.slice(0, 6):
			s += String(e["key"])
		if s == sig[0]:
			return
		sig[0] = s
		for c in warn.get_children():
			c.queue_free()
		if items.is_empty():
			warn.add_child(_label("Keine offenen Probleme.", true, 13))
		for e: Dictionary in items.slice(0, 6):
			warn.add_child(_problem_row(e)))


func _problem_row(e: Dictionary) -> Control:
	var h := HBoxContainer.new()
	var sev := int(e["sev"])
	var l := _label("●  %s" % String(e["text"]), false, 13)
	l.add_theme_color_override("font_color", UiTheme.BAD if sev >= 3 else (UiTheme.WAIT if sev == 2 else UiTheme.TEXT_DIM))
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	h.add_child(l)
	var go := _btn("Hin")
	var prob := e
	go.pressed.connect(func() -> void:
		close_window()
		jump_requested.emit(prob))
	h.add_child(go)
	return h


## Every site with its key numbers: [{key, name, kind, lamp, income, costs, through, util}].
func _site_rows() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for p: FactoryPlot in world.plots:
		var k := "f%d" % p.id
		out.append({"key": k, "name": p.name, "kind": "Fabrik", "lamp": plot_lamp(p), "plot": p.id,
			"income": world.site_income_per_min(k), "costs": world.site_costs_per_min(k),
			"through": world.stats.latest(k + ":durchsatz"), "util": world.stats.latest(k + ":auslastung")})
	if world.region != null:
		for c: Vector2i in world.region.mines:
			var m: SimMine = world.region.mines[c]
			var k := "mine:%d_%d" % [c.x, c.y]
			out.append({"key": k, "name": m.name, "kind": "Förderanlage", "lamp": mine_lamp(c), "parcel": c,
				"income": world.site_income_per_min(k), "costs": world.site_costs_per_min(k),
				"through": m.meter.per_minute(world.time), "util": m.stock / maxf(1.0, m.capacity) * 100.0})
	return out


## Status lamp of a factory: grey in edit mode, red/yellow with problems, else green.
func plot_lamp(p: FactoryPlot) -> Color:
	if p.edit_mode:
		return UiTheme.GREY
	var w: int = game.problems.worst_for(p.id)
	if w >= 3:
		return UiTheme.BAD
	if w >= 1:
		return UiTheme.WAIT
	return UiTheme.OK


func mine_lamp(c: Vector2i) -> Color:
	var m: SimMine = world.region.mines[c]
	if world.fleet.routes_at({"kind": "mine", "parcel": c}).is_empty():
		return UiTheme.BAD if m.full() else UiTheme.WAIT
	return UiTheme.WAIT if m.full() else UiTheme.OK


func _page_production() -> void:
	if world.is_region():
		_bars("Gewinn pro min je Standort (Einnahmen − laufende Kosten) · Klick öffnet die Fabrik-Statistik", false, func() -> Array[Dictionary]:
			var rows: Array[Dictionary] = []
			for r: Dictionary in _site_rows():
				var net := float(r["income"]) - float(r["costs"])
				var row := {"label": String(r["name"]), "value": net, "text": WorldSim.format_money(net), "lamp": r["lamp"]}
				row["meta"] = {"plot": r["plot"]} if r.has("plot") else {"parcel": r["parcel"]}
				rows.append(row)
			return rows, _on_site_meta)
	_heading("Fabriken")
	var grid := GridContainer.new()
	grid.columns = 7
	grid.add_theme_constant_override("h_separation", 14)
	_win_body.add_child(grid)
	for h: String in ["Name", "Durchsatz/min", "Auslastung", "Einnahmen/min", "Kosten/min", "", ""]:
		grid.add_child(_label(h, true, 12))
	for p: FactoryPlot in world.plots:
		var pid := p.id
		var name := _label(p.name)
		grid.add_child(name)
		var cells: Array[Label] = []
		for i in 4:
			var l := Label.new()
			l.add_theme_font_override("font", UiTheme.mono())
			l.add_theme_font_size_override("font_size", 13)
			grid.add_child(l)
			cells.append(l)
		var st := _btn("Statistik")
		st.pressed.connect(func() -> void: open("plot", pid))
		grid.add_child(st)
		var go := _btn("Zur Fabrik")
		go.pressed.connect(func() -> void:
			close_window()
			jump_requested.emit({"plot_id": pid, "floor": 0, "cell": Vector2i(-100, -100)}))
		grid.add_child(go)
		var k := "f%d" % pid
		_updaters.append(func() -> void:
			cells[0].text = "%.1f" % world.stats.latest(k + ":durchsatz")
			var u := world.stats.latest(k + ":auslastung")
			cells[1].text = "%d %%" % int(u)
			cells[1].add_theme_color_override("font_color", BarList.util_color(u / 100.0))
			cells[2].text = WorldSim.format_money(world.site_income_per_min(k))
			cells[3].text = WorldSim.format_money(world.site_costs_per_min(k)))
	_bars("Ausstoss pro Produkt über alle Fabriken (Stück pro min) · Klick zeigt die Produktionskette", false, func() -> Array[Dictionary]:
		var rows: Array[Dictionary] = []
		for k: String in world.stats.series:
			if not k.begins_with("prod:"):
				continue
			var v := world.stats.latest(k)
			var prod := k.substr(5)
			rows.append({"label": world.reg.display_name(prod), "value": v, "text": "%.1f%s" % [v, world.reg.unit(prod)], "meta": prod})
		rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["value"]) > float(b["value"]))
		return rows,
		func(meta: Variant) -> void:
			close_window()
			chain_requested.emit(String(meta)))
	if not world.cities.is_empty():
		_bars("Umsatz pro Produkt in den Städten ($ pro min)", false, func() -> Array[Dictionary]:
			var rows: Array[Dictionary] = []
			var sums: Dictionary = {}
			for c in world.cities:
				for prod: String in c.sold:
					sums[prod] = float(sums.get(prod, 0.0)) + c.delivered_per_min(prod, world.time) * c.unit_price(prod)
			for prod: String in sums:
				var v: float = sums[prod]
				rows.append({"label": world.reg.display_name(prod), "value": v, "text": WorldSim.format_money(v), "color": UiTheme.OK})
			return rows)


func _on_site_meta(meta: Variant) -> void:
	var m: Dictionary = meta
	if m.has("plot"):
		open("plot", int(m["plot"]))
	else:
		close_window()
		jump_requested.emit(m)


func _page_assets() -> void:
	var names := {"land": "Land", "hallen": "Fabrikhallen", "anlagen": "Maschinen und Einbauten", "foerderanlagen": "Förderanlagen", "umladestellen": "Umladestellen", "lkw": "Lkw", "strassen": "Strassen", "gleise": "Gleise", "zuege": "Züge", "strom": "Stromnetz und Kraftwerke", "anleihen": "Anleihen", "aktien": "Aktien"}
	_kpis([
		["Gesamtvermögen", func() -> Array: return [WorldSim.format_money(world.net_worth()), UiTheme.TEXT]],
		["davon Geld", func() -> Array: return _money(world.money)],
		["Grundstücke", func() -> Array: return ["%d Parzellen" % world.region.owned.size(), UiTheme.TEXT]],
	])
	var h := _row2()
	_donut("Woraus das Vermögen besteht", func() -> Array:
		var a := world.asset_values()
		var segs: Array[Dictionary] = [{"label": "Geld", "value": maxf(0.0, world.money)}]
		for k: String in a:
			segs.append({"label": names[k], "value": float(a[k])})
		return [segs, WorldSim.format_money(world.net_worth())], Callable(), h)
	_bars("Wert pro Art (Kaufpreis, Rückverkauf zum vollen Preis)", false, func() -> Array[Dictionary]:
		var a := world.asset_values()
		var rows: Array[Dictionary] = []
		for k: String in a:
			rows.append({"label": names[k], "value": float(a[k]), "text": WorldSim.format_money(float(a[k]))})
		return rows, Callable(), h)
	_chart("Vermögen", "money", [["g:vermoegen", "Vermögen"]])
	if world.capital != null:
		_chart("Anleihen und Aktien", "money", [["g:wertpapiere", "Wertpapiere"], ["g:kredite", "Kredite"]])
	_note("Anleihen und Aktien stehen mit ihrem aktuellen Wert drin, Kredite werden abgezogen (Bank & Börse, N). Abreissen und Verkaufen gibt den vollen Preis zurück.")


func _page_debt() -> void:
	var rate := float(world.economy.cfg.get("debt_interest_per_min", 0.0005))
	var cap := world.capital
	_kpis([
		["Kredite", func() -> Array: return [WorldSim.format_money(cap.loan_total() if cap else 0.0), UiTheme.BAD if cap and cap.loan_total() > 0.0 else UiTheme.TEXT_DIM]],
		["Kreditzins jetzt", func() -> Array: return [WorldSim.format_money(cap.interest_per_min() if cap else 0.0) + "/min", UiTheme.TEXT]],
		["Raten jetzt", func() -> Array: return [WorldSim.format_money(cap.instalments_per_min() if cap else 0.0) + "/min", UiTheme.TEXT]],
		["Kreditzinsen gezahlt", func() -> Array: return [WorldSim.format_money(-float(world.economy.totals.get("kreditzins", 0.0))), UiTheme.TEXT]],
	])
	_kpis([
		["Überzogen (Minus)", func() -> Array: return [WorldSim.format_money(maxf(0.0, -world.money)), UiTheme.BAD if world.money < 0.0 else UiTheme.TEXT_DIM]],
		["Überziehungszins", func() -> Array: return ["%.2f %% pro min" % (rate * 100.0), UiTheme.TEXT]],
		["Zinsen jetzt", func() -> Array: return [WorldSim.format_money(world.economy.interest(world.money)) + "/min", UiTheme.BAD if world.money < 0.0 else UiTheme.TEXT_DIM]],
		["Zinsen gezahlt", func() -> Array: return [WorldSim.format_money(-float(world.economy.totals.get("zinsen", 0.0))), UiTheme.TEXT]],
	])
	if cap:
		_chart("Kredite und Überziehung", "money", [["g:kredite", "Kredite bei der Bank"], ["g:schulden", "Überzogen"]])
		var b := _btn("Kredit aufnehmen oder tilgen (Bank & Börse, N)")
		b.pressed.connect(func() -> void: game.capital_panel.open(0))
		_win_body.add_child(b)
		_note("Kredite laufen über die Bank: fester Zins, Raten pro Minute, früher tilgen kostet nichts. Im Minus zahlst du zusätzlich Überziehungszins, die Fabriken laufen weiter und Bauen geht erst wieder im Plus – es gibt keinen Bankrott.")
	else:
		_chart("Schulden", "money", [["g:schulden", "Schulden"]])
		_note("Im Minus zahlst du Zins auf die Schulden, die Fabriken laufen weiter und Bauen geht erst wieder im Plus – es gibt keinen Bankrott.")


func _page_insurance() -> void:
	_note("Noch keine Versicherungen im Spiel. Sie kommen zusammen mit Schadensfällen (spätere Phase).")


func _page_trade() -> void:
	_kpis([
		["Händler gesamt", func() -> Array: return [WorldSim.format_money(world.trader_income), UiTheme.TEXT]],
		["Händler pro min", func() -> Array: return _money(_per_min("haendler"))],
		["Stadt pro min", func() -> Array: return _money(_per_min("stadt"))],
	])
	if world.is_region():
		_chart("Einnahmen pro min", "money", [["g:einnahmen", "Stadt + Händler"]])
	if world.grid != null:
		_kpis([
			["Strombedarf", func() -> Array: return ["%d kW" % roundi(world.grid.demand_kw), UiTheme.TEXT]],
			["Kraftwerke", func() -> Array: return ["%d kW" % roundi(world.grid.supply_kw), UiTheme.TEXT]],
			["Zukauf", func() -> Array: return [WorldSim.format_money(world.grid.import_cost_per_min(world.grid.import_kw)) + "/min", UiTheme.BAD if world.grid.import_kw > 0.0 else UiTheme.TEXT_DIM]],
			["Verkauf", func() -> Array: return [WorldSim.format_money(world.grid.export_income_per_min(world.grid.export_kw)) + "/min", UiTheme.OK if world.grid.export_kw > 0.0 else UiTheme.TEXT_DIM]],
		])
		_chart("Energiehandel: Strom in kW (Zukauf %s/kWh, Verkauf %s/kWh)" % [WorldSim.format_money(world.grid.import_price_kwh()), WorldSim.format_money(world.grid.export_price_kwh())], " kW", [["g:strom_bedarf", "Bedarf", UiTheme.TEXT], ["g:strom_kraftwerke", "Kraftwerke", UiTheme.OK], ["g:strom_zukauf", "Zukauf", UiTheme.BAD], ["g:strom_verkauf", "Verkauf", UiTheme.WAIT]], 130.0)
	_heading("Preise (fest) für alles, was gerade hergestellt wird oder die Stadt braucht")
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 24)
	_win_body.add_child(grid)
	for h: String in ["Produkt", "Händler", "Stadt"]:
		grid.add_child(_label(h, true, 12))
	var prods := {}
	for k: String in world.stats.series:
		if k.begins_with("prod:"):
			prods[k.substr(5)] = true
	for c in world.cities:
		for p: String in c.needs:
			prods[p] = true
	var ids: Array = prods.keys()
	ids.sort_custom(func(a: String, b: String) -> bool: return world.reg.display_name(a) < world.reg.display_name(b))
	for p: String in ids:
		grid.add_child(_label(world.reg.display_name(p), false, 13))
		var tl := _label("%s / %s" % [WorldSim.format_money(world.reg.trader_price(p) * world.reg.pallet_size(p)), "Palette"], false, 13)
		tl.add_theme_font_override("font", UiTheme.mono())
		grid.add_child(tl)
		var cp := "–"
		for c in world.cities:
			if c.wants(p):
				cp = "%s / %s" % [WorldSim.format_money(c.unit_price(p)), world.reg.unit(p).strip_edges() if not world.reg.unit(p).strip_edges().is_empty() else "Stück"]
				break
		var cl := _label(cp, false, 13)
		cl.add_theme_font_override("font", UiTheme.mono())
		grid.add_child(cl)



func _page_transport() -> void:
	_kpis([
		["Routen", func() -> Array: return ["%d" % world.fleet.routes.size(), UiTheme.TEXT]],
		["Lkw", func() -> Array: return ["%d" % world.fleet.vehicle_count(TruckFleet.MODE_TRUCK), UiTheme.TEXT]],
		["Züge", func() -> Array: return ["%d" % world.fleet.vehicle_count(TruckFleet.MODE_TRAIN), UiTheme.TEXT]],
		["Fahrzeugkosten", func() -> Array:
			var c := 0.0
			for mode: String in [TruckFleet.MODE_TRUCK, TruckFleet.MODE_TRAIN]:
				var vc := world.fleet.vcfg({"mode": mode})
				c += world.fleet.vehicle_count(mode) * (float(vc.get("workers", 1)) * float(world.economy.cfg.get("wage_per_worker_min", 6.0)) + float(vc.get("upkeep_per_min", 4.0)))
			return [WorldSim.format_money(c) + "/min", UiTheme.TEXT]],
	])
	var rb := _bars("Auslastung der Routen: geliefert / was die Fahrzeuge schaffen (Paletten pro min) · Klick zeigt ein Fahrzeug", true, func() -> Array[Dictionary]:
		var rows: Array[Dictionary] = []
		for r: Dictionary in world.fleet.routes:
			var cap := world.fleet.capacity_per_min(r)
			var moved := world.stats.latest("route:%d:transport" % int(r["id"]))
			var row := {"label": world.fleet.route_name(r), "value": moved, "max": cap, "text": "%.1f / %.1f" % [moved, cap]}
			if not (r["trucks"] as Array).is_empty():
				row["meta"] = {"truck": int(r["trucks"][0]["id"])}
			rows.append(row)
		return rows, _on_site_meta)
	rb.label_w = 330.0
	var keys: Array = []
	for r: Dictionary in world.fleet.routes.slice(0, 6):
		keys.append(["route:%d:transport" % int(r["id"]), "Route %d" % int(r["id"])])
	if not keys.is_empty():
		_chart("Transport pro Route (Paletten pro min)", "", keys)
	_note("Routen legst du auf der Karte an (Förderanlage oder Fabrik wählen → \"Neue Lkw-Route\" oder \"Neue Zugroute\").")


func _page_city() -> void:
	for c in world.cities:
		_city_section(c)
	_chart("Bedarf gedeckt (Durchschnitt aller Städte)", "percent", [["stadt:deckung", "gedeckt"]], 120.0)
	_chart("Umsatz in den Städten pro min", "money", [["stadt:umsatz", "Umsatz"]], 120.0)
	var pops: Array = []
	for c in world.cities:
		pops.append(["stadt%d:einwohner" % c.id, c.name])
	if not pops.is_empty():
		_chart("Einwohner", "", pops, 120.0)


## KPI row, special order and demand bars of one town.
func _city_section(c: SimCity) -> void:
	var head := _label("%s" % c.name, true, 15)
	_win_body.add_child(head)
	var cid := c.id
	_kpis([
		["Einwohner", func() -> Array: return ["%d / %d" % [c.population, c.max_population()], UiTheme.TEXT]],
		["Bedarf gedeckt Ø", func() -> Array:
			var v := world.stats.latest("stadt%d:deckung" % cid)
			return ["%d %%" % int(v), BarList.util_color(v / 100.0)]],
		["Sonderauftrag", func() -> Array:
			if c.order.is_empty():
				return ["keiner", UiTheme.GREY]
			return ["%s %d von %d · %d min" % [world.reg.display_name(String(c.order["p"])), int(c.order["n"]), int(c.order["total"]), int(ceilf(float(c.order["left_s"]) / 60.0))], UiTheme.WAIT]],
		["Aufträge", func() -> Array: return ["%d erfüllt · %d verpasst" % [c.orders_done, c.orders_missed], UiTheme.TEXT]],
	])
	_bars("%s: Bedarf gedeckt pro Ware (letzte Minute)" % c.name, true, func() -> Array[Dictionary]:
		var rows: Array[Dictionary] = []
		for prod: String in c.needs:
			var cov := c.coverage(prod, world.time) * 100.0
			rows.append({"label": world.reg.display_name(prod), "value": minf(cov, 100.0), "max": 100.0, "text": "%d %% von %.1f%s" % [int(cov), float(c.needs[prod]), world.reg.unit(prod)], "meta": prod})
		return rows,
		func(meta: Variant) -> void:
			close_window()
			chain_requested.emit(String(meta)))


# --- factory statistics ------------------------------------------------------------

func _page_plot() -> void:
	var p := world.plot_by_id(_plot_id)
	if p == null:
		_note("Diese Fabrik gibt es nicht mehr.")
		return
	var k := "f%d" % p.id
	var pid := p.id
	var head := HBoxContainer.new()
	_win_body.add_child(head)
	var st := _label("", false, 13)
	st.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(st)
	_updaters.append(func() -> void:
		var pp := world.plot_by_id(pid)
		if pp:
			st.text = ("● Edit-Modus (steht)" if pp.edit_mode else "● Live")
			st.add_theme_color_override("font_color", plot_lamp(pp)))
	var rn := _btn("✎ Umbenennen")
	rn.pressed.connect(func() -> void: rename.open(k, world.site_name(k)))
	head.add_child(rn)
	var go := _btn("Zur Fabrik")
	go.pressed.connect(func() -> void:
		close_window()
		jump_requested.emit({"plot_id": pid, "floor": 0, "cell": Vector2i(-100, -100)}))
	head.add_child(go)
	var gl := _btn("Globale Statistik")
	gl.pressed.connect(func() -> void: open("stats"))
	head.add_child(gl)
	var kp := [
		["Durchsatz/min", func() -> Array: return ["%.1f" % world.stats.latest(k + ":durchsatz"), UiTheme.TEXT]],
		["Produktion/min", func() -> Array: return ["%.1f" % world.stats.latest(k + ":produktion"), UiTheme.TEXT]],
		["Auslastung", func() -> Array:
			var u := world.stats.latest(k + ":auslastung")
			return ["%d %%" % int(u), BarList.util_color(u / 100.0)]],
	]
	if world.economy != null:
		kp.append(["Kosten/min", func() -> Array: return [WorldSim.format_money(world.site_costs_per_min(k)), UiTheme.TEXT]])
		kp.append(["Einnahmen/min", func() -> Array: return _money(world.site_income_per_min(k))])
	_kpis(kp)
	_chart("Gesamtdurchsatz pro min", "/min", [[k + ":durchsatz", "raus über Docks"], [k + ":produktion", "alle Maschinen"]], 130.0)
	_chart("Auslastung über Zeit", "percent", [[k + ":auslastung", "Auslastung"]], 110.0)
	if world.economy != null:
		_chart("Laufende Kosten und Einnahmen dieser Fabrik pro min", "money", [[k + ":einnahmen", "Einnahmen", UiTheme.OK], [k + ":kosten", "Kosten", UiTheme.BAD]], 120.0)
	_bars("Auslastung je Maschine (jetzt) · Klick springt hin", true, func() -> Array[Dictionary]:
		var rows: Array[Dictionary] = []
		var pp := world.plot_by_id(pid)
		if pp == null:
			return rows
		for fi in pp.floors.size():
			var f: FactorySim = pp.floors[fi]
			for m: SimMachine in f.machines.values():
				var b := m.busy_meter.fraction(f.time)
				var lbl := world.reg.display_name(m.def_id) + ("" if pp.floors.size() == 1 else " (%s)" % FactoryPlot.floor_name(fi))
				rows.append({"label": lbl, "value": b, "max": 1.0, "text": "%d %%" % int(b * 100.0), "meta": {"plot_id": pid, "floor": fi, "cell": m.origin}, "lamp": UiTheme.ampel(m.health(f.time), pp.edit_mode)})
		return rows,
		func(meta: Variant) -> void:
			close_window()
			jump_requested.emit(meta))
	_bars("Ausstoss über die Docks pro Produkt (pro min)", false, func() -> Array[Dictionary]:
		var rows: Array[Dictionary] = []
		var pp := world.plot_by_id(pid)
		if pp == null:
			return rows
		var sum := {}
		for f: FactorySim in pp.floors:
			var d := f.delivered_per_minute()
			for prod: String in d:
				sum[prod] = float(sum.get(prod, 0.0)) + float(d[prod])
		for prod: String in sum:
			rows.append({"label": world.reg.display_name(prod), "value": float(sum[prod]), "text": "%.1f%s" % [float(sum[prod]), world.reg.unit(prod)]})
		return rows)
	_heading("Engpass-Historie (zeigt nur das Problem, nicht die Lösung)")
	var hist := VBoxContainer.new()
	_win_body.add_child(hist)
	var sig := [""]
	_updaters.append(func() -> void:
		var log: Array[Dictionary] = game.problems.log_for(pid)
		var s := "%d|" % log.size()
		for e: Dictionary in log.slice(0, 12):
			s += "%s%s;" % [e["key"], e["end"]]
		if s == sig[0]:
			return
		sig[0] = s
		for c in hist.get_children():
			c.queue_free()
		if log.is_empty():
			hist.add_child(_label("Bisher keine Engpässe.", true, 13))
		for e: Dictionary in log.slice(0, 12):
			var h := HBoxContainer.new()
			var when := "%s – %s" % [LineChart.format_time(float(e["start"])), "jetzt" if float(e["end"]) < 0.0 else LineChart.format_time(float(e["end"]))]
			var tl := _label(when, true, 12)
			tl.add_theme_font_override("font", UiTheme.mono())
			tl.custom_minimum_size.x = 130
			h.add_child(tl)
			var sev := int(e["sev"])
			var l := _label(String(e["text"]), false, 13)
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			l.add_theme_color_override("font_color", (UiTheme.BAD if sev >= 3 else UiTheme.WAIT) if float(e["end"]) < 0.0 else UiTheme.TEXT_DIM)
			h.add_child(l)
			var b := _btn("Hin")
			var ev := e
			b.pressed.connect(func() -> void:
				close_window()
				jump_requested.emit(ev))
			h.add_child(b)
			hist.add_child(h))


# --- site list -----------------------------------------------------------------------

func _page_sites() -> void:
	var grid := GridContainer.new()
	grid.columns = 7
	grid.add_theme_constant_override("h_separation", 12)
	_win_body.add_child(grid)
	for h: String in ["", "Name", "Art", "Kennzahl", "", "", ""]:
		grid.add_child(_label(h, true, 12))
	for r: Dictionary in _site_rows():
		var lamp := _label("●", false, 16)
		grid.add_child(lamp)
		var name := _label(String(r["name"]))
		name.custom_minimum_size.x = 220
		grid.add_child(name)
		grid.add_child(_label(String(r["kind"]), true, 13))
		var val := _label("", false, 13)
		val.add_theme_font_override("font", UiTheme.mono())
		val.custom_minimum_size.x = 200
		grid.add_child(val)
		var key := String(r["key"])
		var rn := _btn("✎")
		rn.tooltip_text = "Umbenennen"
		rn.pressed.connect(func() -> void: rename.open(key, world.site_name(key)))
		grid.add_child(rn)
		var go := _btn("Hin")
		var target: Dictionary = {"plot_id": int(r["plot"]), "floor": 0, "cell": Vector2i(-100, -100)} if r.has("plot") else {"parcel": r["parcel"]}
		go.pressed.connect(func() -> void:
			close_window()
			jump_requested.emit(target))
		grid.add_child(go)
		if r.has("plot"):
			var st := _btn("Statistik")
			var pid := int(r["plot"])
			st.pressed.connect(func() -> void: open("plot", pid))
			grid.add_child(st)
		else:
			grid.add_child(Control.new())
		_updaters.append(func() -> void:
			for rr: Dictionary in _site_rows():
				if String(rr["key"]) == key:
					lamp.add_theme_color_override("font_color", rr["lamp"])
					if rr.has("plot"):
						val.text = "%.1f/min · %d %%" % [float(rr["through"]), int(rr["util"])]
					else:
						val.text = "%.0f/min · Haufen %d %%" % [float(rr["through"]), int(rr["util"])]
					return)
	for c in world.cities:
		var cid := c.id
		var h := HBoxContainer.new()
		_win_body.add_child(h)
		var lamp := _label("●", false, 16)
		h.add_child(lamp)
		var name := _label("%s · Stadt" % c.name)
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(name)
		var val := _label("", false, 13)
		val.add_theme_font_override("font", UiTheme.mono())
		h.add_child(val)
		var go := _btn("Hin")
		go.pressed.connect(func() -> void:
			close_window()
			jump_requested.emit({"city": cid}))
		h.add_child(go)
		_updaters.append(func() -> void:
			var d := world.stats.latest("stadt%d:deckung" % cid)
			lamp.add_theme_color_override("font_color", UiTheme.OK if d >= 50.0 else (UiTheme.WAIT if d > 0.0 else UiTheme.GREY))
			val.text = "%d Einw. · gedeckt %d %%" % [c.population, int(d)])
	_note("Lampe: grün läuft · gelb beobachten · rot Engpass oder Stopp · grau steht (Edit-Modus).")


# --- context mini display ---------------------------------------------------------

func _build_mini() -> void:
	_mini = PanelContainer.new()
	add_child(_mini)
	UiTheme.decorate(_mini)
	_mini.offset_left = 252
	_mini.offset_right = 712
	_mini.offset_top = 72
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	_mini.add_child(v)
	var h := HBoxContainer.new()
	v.add_child(h)
	_mini_title = _label("", false, 14)
	_mini_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mini_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	h.add_child(_mini_title)
	var st := _btn("Statistik")
	st.tooltip_text = "Statistik dieser Fabrik (I)"
	st.add_theme_font_size_override("font_size", 12)
	st.pressed.connect(func() -> void:
		if game.current_plot:
			toggle("plot", game.current_plot.id))
	h.add_child(st)
	var gl := _btn("Übersicht")
	gl.tooltip_text = "Globale Statistik (G)"
	gl.add_theme_font_size_override("font_size", 12)
	gl.pressed.connect(func() -> void: toggle("stats"))
	h.add_child(gl)
	var si := _btn("Standorte", "Alle Standorte mit Status (L)")
	si.add_theme_font_size_override("font_size", 12)
	si.pressed.connect(func() -> void: toggle("sites"))
	h.add_child(si)
	var ch := _btn("Kette", "Produktionsketten-Überblick (J)")
	ch.add_theme_font_size_override("font_size", 12)
	ch.pressed.connect(func() -> void: chain_requested.emit(""))
	h.add_child(ch)
	_mini_buttons = [st, gl, si, ch]
	_mini.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mini_text = _rich()
	_mini_text.custom_minimum_size.x = 400
	v.add_child(_mini_text)


func _update_mini() -> void:
	var p: FactoryPlot = game.current_plot
	_mini.visible = p != null and not bool(game.map_mode)
	if not _mini.visible:
		return
	var k := "f%d" % p.id
	var col := plot_lamp(p)
	_mini_title.text = "● " + p.name
	_mini_title.add_theme_color_override("font_color", col)
	var t := "Durchsatz [b]%.1f[/b]/min · Auslastung [b]%d %%[/b]" % [world.stats.latest(k + ":durchsatz"), int(world.stats.latest(k + ":auslastung"))]
	if world.economy != null:
		t += " · Kosten [b]%s[/b]/min" % WorldSim.format_money(world.site_costs_per_min(k))
	if p.edit_mode:
		t += "\n[color={DIM}]Edit-Modus: Zeit steht.[/color]"
	else:
		var warn := ""
		for e: Dictionary in game.problems.items:
			if int(e.get("plot_id", -1)) == p.id:
				warn = String(e["text"])
				break
		t += "\n" + ("[color={WAIT}]%s[/color]" % warn if not warn.is_empty() else "[color={OK}]Keine Warnung.[/color]")
	_mini_text.text = UiTheme.bb(t)
