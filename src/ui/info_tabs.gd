class_name InfoTabs
extends VBoxContainer
## The three pages of every info panel (concept "Mehrseitige Infopanels"):
## Status (filled by the owning HUD), Verlauf (charts from [Inspect]) and
## Technik. The tab bar hides itself for objects without history.

## The status page; the owner puts its own controls in here.
var status: VBoxContainer
var _tabs: TabBar
var _history: VBoxContainer
var _range: RangePicker
var _charts_box: VBoxContainer
var _totals: RichTextLabel
var _tech: RichTextLabel
var _ctx: Dictionary = {}
var _ctx_sig := ""
var _charts: Array[LineChart] = []
var _defs: Array[Dictionary] = []


func _init(ranges: Array = [300, 1800, 7200, 0]) -> void:
	add_theme_constant_override("separation", 6)
	_tabs = TabBar.new()
	_tabs.add_tab("Status")
	_tabs.add_tab("Verlauf")
	_tabs.add_tab("Technik")
	_tabs.focus_mode = Control.FOCUS_NONE
	_tabs.tab_changed.connect(func(_i: int) -> void: _show_page())
	add_child(_tabs)
	status = VBoxContainer.new()
	add_child(status)
	_history = VBoxContainer.new()
	_history.add_theme_constant_override("separation", 6)
	add_child(_history)
	_range = RangePicker.new(ranges, 1800.0)
	_range.changed.connect(func(_r: float) -> void: _fill_charts())
	_history.add_child(_range)
	_charts_box = VBoxContainer.new()
	_history.add_child(_charts_box)
	_totals = _rich()
	_history.add_child(_totals)
	_tech = _rich()
	add_child(_tech)
	_show_page()


func _rich() -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.custom_minimum_size = Vector2(300, 0)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


## Index of the open page (0 Status, 1 Verlauf, 2 Technik).
func page() -> int:
	return _tabs.current_tab


func set_page(i: int) -> void:
	_tabs.current_tab = clampi(i, 0, 2)
	_show_page()


func _show_page() -> void:
	status.visible = _tabs.current_tab == 0 or not _tabs.visible
	_history.visible = _tabs.visible and _tabs.current_tab == 1
	_tech.visible = _tabs.visible and _tabs.current_tab == 2
	refresh_pages()


## Sets the object; [param ctx] empty or without charts hides the tabs.
func set_context(ctx: Dictionary, w: WorldSim) -> void:
	_world = w
	var sig := str(ctx)
	if sig != _ctx_sig:
		_ctx_sig = sig
		_ctx = ctx
		_defs = Inspect.charts(ctx, w) if not ctx.is_empty() else ([] as Array[Dictionary])
		for c in _charts_box.get_children():
			c.queue_free()
		_charts.clear()
		for d: Dictionary in _defs:
			var l := Label.new()
			l.text = String(d["title"])
			l.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
			l.add_theme_font_size_override("font_size", 12)
			_charts_box.add_child(l)
			var ch := LineChart.new()
			ch.fmt = String(d["fmt"])
			ch.custom_minimum_size = Vector2(300, 120)
			_charts_box.add_child(ch)
			_charts.append(ch)
		var has := not _defs.is_empty() or not Inspect.tech(ctx, w).is_empty()
		_tabs.visible = has and not ctx.is_empty()
		if not _tabs.visible:
			_tabs.current_tab = 0
		_show_page()


var _world: WorldSim


## Updates the open page (call a few times a second).
func refresh_pages() -> void:
	if _world == null or _ctx.is_empty():
		return
	if _history.visible:
		_fill_charts()
		_totals.text = UiTheme.bb(Inspect.totals(_ctx, _world))
	elif _tech.visible:
		_tech.text = UiTheme.bb(Inspect.tech(_ctx, _world))


func _fill_charts() -> void:
	if _world == null:
		return
	for i in mini(_defs.size(), _charts.size()):
		var s: Array[Dictionary] = []
		for e: Dictionary in _defs[i]["series"]:
			var se := {"label": String(e["label"]), "pts": _world.stats.points(String(e["key"]), _range.range_s, _world.time)}
			if e.has("color"):
				se["color"] = e["color"]
			s.append(se)
		_charts[i].set_series(s)
