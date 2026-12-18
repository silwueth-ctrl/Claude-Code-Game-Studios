class_name CapitalPanel
extends Control
## Phase 2: window "Bank & Börse" (key N): loans, bonds and shares of the
## [CapitalMarket]. Style 7a "Petrol" (colours only from [UiTheme]). Display and
## buttons only: every deal goes through the market's own methods.

var game: Node
var world: WorldSim:
	get:
		return game.world

var btn: Button
var _win: PanelContainer
var _tabs: TabBar
var _body: VBoxContainer
var _msg: Label
var _updaters: Array[Callable] = []
var _sig := ""
var _t := 0.0

const TABS: Array[String] = ["Kredite", "Anleihen", "Aktien"]


## Small price chart that scales between its own minimum and maximum.
class _Spark extends Control:
	var values := PackedFloat32Array()

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), UiTheme.SUNKEN)
		if values.size() < 2:
			return
		var lo := values[0]
		var hi := values[0]
		for v in values:
			lo = minf(lo, v)
			hi = maxf(hi, v)
		var span := maxf(hi - lo, 0.001)
		var pts := PackedVector2Array()
		for i in values.size():
			pts.append(Vector2(float(i) / float(values.size() - 1) * size.x, size.y - 3.0 - (values[i] - lo) / span * (size.y - 6.0)))
		var up := values[values.size() - 1] >= values[0]
		draw_polyline(pts, UiTheme.OK if up else UiTheme.BAD, 2.0, true)


func setup(g: Node) -> void:
	game = g
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = UiTheme.make()
	_win = PanelContainer.new()
	add_child(_win)
	UiTheme.decorate(_win)
	_win.set_anchors_preset(Control.PRESET_CENTER)
	_win.offset_left = -420
	_win.offset_right = 420
	_win.offset_top = -270
	_win.offset_bottom = 270
	_win.visible = false
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_win.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var title := _label("Bank & Börse", false, 18)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close := _button("✕", "Schliessen (Esc)")
	close.pressed.connect(close_window)
	head.add_child(close)
	_tabs = TabBar.new()
	_tabs.focus_mode = Control.FOCUS_NONE
	for n in TABS:
		_tabs.add_tab(n)
	_tabs.tab_changed.connect(func(_i: int) -> void: _build())
	v.add_child(_tabs)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 10)
	scroll.add_child(_body)
	_msg = _label("", true, 12)
	_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_msg)


## Adds the button "Bank & Börse" to [param bar] at position [param at].
func add_button(bar: HBoxContainer, at: int) -> void:
	btn = _button("Bank & Börse", "Kredite, Anleihen und Aktien (N)")
	btn.pressed.connect(toggle)
	bar.add_child(btn)
	bar.move_child(btn, at)


func is_open() -> bool:
	return _win.visible


func is_over_ui(pos: Vector2) -> bool:
	return _win.visible and _win.get_global_rect().has_point(pos)


func toggle() -> void:
	if _win.visible:
		close_window()
	else:
		open()


## Opens the window on tab [param tab] (0 Kredite, 1 Anleihen, 2 Aktien).
func open(tab: int = -1) -> void:
	if world.capital == null:
		return
	_win.visible = true
	if tab >= 0:
		_tabs.current_tab = clampi(tab, 0, TABS.size() - 1)
	_build()
	_sync_button()


func close_window() -> void:
	_win.visible = false
	_sync_button()


func _sync_button() -> void:
	if btn and is_instance_valid(btn):
		btn.add_theme_color_override("font_color", UiTheme.TEAL if _win.visible else UiTheme.TEXT)


func _process(delta: float) -> void:
	_t -= delta
	if _t > 0.0 or not _win.visible:
		return
	_t = 0.4
	if world.capital == null:
		close_window()
		return
	if _structure_sig() != _sig:
		_build()
	else:
		for u in _updaters:
			u.call()


## Loans appearing or ending rebuild the page; values only update.
func _structure_sig() -> String:
	var s := "%d|" % _tabs.current_tab
	for l: Dictionary in world.capital.loans:
		s += "%d;" % int(l["id"])
	return s


func _build() -> void:
	_sig = _structure_sig()
	_updaters.clear()
	for c in _body.get_children():
		c.queue_free()
	match TABS[_tabs.current_tab]:
		"Kredite":
			_page_loans()
		"Anleihen":
			_page_bonds()
		"Aktien":
			_page_stocks()
	for u in _updaters:
		u.call()


# --- pages -------------------------------------------------------------------------

func _page_loans() -> void:
	var cap := world.capital
	var steps: Array = cap.cfg.get("loans", {}).get("steps", [25000, 100000, 500000])
	_kpis([
		["Schulden bei der Bank", func() -> Array: return [WorldSim.format_money(cap.loan_total()), UiTheme.BAD if cap.loan_total() > 0.0 else UiTheme.TEXT_DIM]],
		["Kreditrahmen frei", func() -> Array: return [WorldSim.format_money(maxf(0.0, _room())), UiTheme.TEXT]],
		["Zins pro min", func() -> Array: return [WorldSim.format_money(cap.interest_per_min()), UiTheme.TEXT]],
		["Raten pro min", func() -> Array: return [WorldSim.format_money(cap.instalments_per_min()), UiTheme.TEXT]],
	])
	_body.add_child(_label("KREDIT AUFNEHMEN", true, 12))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_body.add_child(row)
	for a in steps:
		var amount := float(a)
		var b := _button("")
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func() -> void: _say(cap.take_loan(world, amount), "Kredit über %s aufgenommen" % WorldSim.format_money(amount)))
		row.add_child(b)
		_updaters.append(func() -> void:
			var rate := cap.loan_rate(amount, world.net_worth() + cap.loan_total())
			b.text = "%s\n%.3f %% pro min" % [WorldSim.format_money(amount), rate * 100.0]
			b.disabled = amount > _room() + 0.5)
	var term := float(cap.cfg.get("loans", {}).get("term_min", 120.0))
	_body.add_child(_note("Der Rahmen hängt von dem ab, was du besitzt. Je mehr davon genutzt ist, desto teurer wird der Zins. Jeder Kredit wird in %d Minuten in gleichen Raten zurückgezahlt, früher tilgen kostet nichts. Reicht das Geld nicht, rutscht das Konto ins Minus (Überziehungszins), es gibt keinen Bankrott." % roundi(term)))
	_body.add_child(_label("OFFENE KREDITE", true, 12))
	if cap.loans.is_empty():
		_body.add_child(_label("Keine offenen Kredite.", true, 13))
	for l: Dictionary in cap.loans:
		_loan_row(l)
	_chart_note()


func _loan_row(l: Dictionary) -> void:
	var cap := world.capital
	var id := int(l["id"])
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	_body.add_child(h)
	var t := _mono("")
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(t)
	var part := _button("−10'000")
	part.pressed.connect(func() -> void: _say(cap.repay_loan(world, id, 10000.0), "10'000 $ getilgt"))
	h.add_child(part)
	var all := _button("Alles tilgen")
	all.pressed.connect(func() -> void: _say(cap.repay_loan(world, id), "Kredit zurückgezahlt"))
	h.add_child(all)
	_updaters.append(func() -> void:
		var cur := cap.loan_by_id(id)
		if cur.is_empty():
			return
		t.text = "Kredit %d   Rest %s   Zins %.3f %%/min   Rate %s/min" % [id, WorldSim.format_money(float(cur["remaining"])), float(cur["rate"]) * 100.0, WorldSim.format_money(minf(float(cur["instalment"]), float(cur["remaining"])))]
		part.disabled = world.money < 10000.0 and not world.infinite_money
		all.disabled = world.money < float(cur["remaining"]) and not world.infinite_money)


func _page_bonds() -> void:
	var cap := world.capital
	var steps: Array = cap.cfg.get("bonds", {}).get("steps", [10000, 50000, 250000])
	var y := float(cap.cfg.get("bonds", {}).get("yield_per_min", 0.0002))
	_kpis([
		["Angelegt", func() -> Array: return [WorldSim.format_money(cap.bonds), UiTheme.TEXT]],
		["Ertrag pro min", func() -> Array: return [WorldSim.format_money(cap.bond_income_per_min()), UiTheme.OK if cap.bonds > 0.0 else UiTheme.TEXT_DIM]],
		["Zinssatz", func() -> Array: return ["%.3f %% pro min" % (y * 100.0), UiTheme.TEXT]],
		["Kontostand", func() -> Array: return [WorldSim.format_money(world.money), UiTheme.OK if world.money >= 0.0 else UiTheme.BAD]],
	])
	_body.add_child(_label("STAATSANLEIHEN KAUFEN", true, 12))
	var buy := HBoxContainer.new()
	buy.add_theme_constant_override("separation", 8)
	_body.add_child(buy)
	for a in steps:
		var amount := float(a)
		var b := _button(WorldSim.format_money(amount))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func() -> void: _say(cap.buy_bond(world, amount), "%s in Anleihen angelegt" % WorldSim.format_money(amount)))
		buy.add_child(b)
		_updaters.append(func() -> void: b.disabled = world.money < amount and not world.infinite_money)
	_body.add_child(_label("VERKAUFEN (ZUM NENNWERT)", true, 12))
	var sell := HBoxContainer.new()
	sell.add_theme_constant_override("separation", 8)
	_body.add_child(sell)
	for a in steps:
		var amount := float(a)
		var b := _button(WorldSim.format_money(amount))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func() -> void: _say(cap.sell_bond(world, amount), "%s aus Anleihen verkauft" % WorldSim.format_money(amount)))
		sell.add_child(b)
		_updaters.append(func() -> void: b.disabled = cap.bonds < amount - 0.01)
	var all := _button("Alle Anleihen verkaufen")
	all.pressed.connect(func() -> void: _say(cap.sell_bond(world, cap.bonds), "Alle Anleihen verkauft"))
	_body.add_child(all)
	_updaters.append(func() -> void: all.disabled = cap.bonds < 0.01)
	_body.add_child(_note("Sichere Parkmöglichkeit für überschüssiges Geld: kleiner, stetiger Ertrag, kein Kursrisiko, jederzeit zum vollen Betrag verkäuflich. Gebühr: keine."))


func _page_stocks() -> void:
	var cap := world.capital
	_kpis([
		["Depotwert", func() -> Array: return [WorldSim.format_money(cap.stock_value()), UiTheme.TEXT]],
		["Gewinn / Verlust", func() -> Array:
			var g := 0.0
			for s: Dictionary in cap.stocks:
				g += cap.stock_gain(s)
			return [("+" if g > 0.5 else "") + WorldSim.format_money(g), UiTheme.OK if g > 0.5 else (UiTheme.BAD if g < -0.5 else UiTheme.TEXT_DIM)]],
		["Dividende pro min", func() -> Array: return [WorldSim.format_money(cap.dividend_per_min()), UiTheme.OK if cap.dividend_per_min() > 0.0 else UiTheme.TEXT_DIM]],
		["Letzte Ausschüttung", func() -> Array: return [WorldSim.format_money(cap.last_dividend), UiTheme.TEXT]],
	])
	for s: Dictionary in cap.stocks:
		_stock_row(s)
	var fee := float(cap.cfg.get("stocks", {}).get("fee", 0.01)) * 100.0
	_body.add_child(_note("Kurse folgen der simulierten Leistung der Firmen und der Stimmung am Markt. Dividenden alle %d Minuten. Gebühr %.1f %% pro Kauf und Verkauf, höchstens %d %% einer Firma. Der Wert ist der aktuelle Kurs, nicht der Verkaufserlös." % [roundi(float(cap.cfg.get("stocks", {}).get("dividend_interval_min", 10.0))), fee, roundi(float(cap.cfg.get("stocks", {}).get("max_share", 0.4)) * 100.0)]))


func _stock_row(s: Dictionary) -> void:
	var cap := world.capital
	var id := String(s["id"])
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UiTheme.card(UiTheme.PANEL_2, UiTheme.RADIUS_BUTTON))
	_body.add_child(card)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	card.add_child(h)
	var name_box := VBoxContainer.new()
	name_box.custom_minimum_size.x = 150
	h.add_child(name_box)
	name_box.add_child(_label(String(s["name"]), false, 14))
	name_box.add_child(_label(String(s["sector"]), true, 11))
	var spark := _Spark.new()
	spark.custom_minimum_size = Vector2(110, 40)
	h.add_child(spark)
	var price := _mono("")
	price.custom_minimum_size.x = 120
	h.add_child(price)
	var held := _mono("")
	held.custom_minimum_size.x = 130
	held.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(held)
	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 4)
	h.add_child(btns)
	var specs := [["+10", 10], ["+100", 100], ["−10", -10], ["Alle", 0]]
	var buttons: Array[Button] = []
	for sp: Array in specs:
		var n := int(sp[1])
		var b := _button(String(sp[0]))
		b.pressed.connect(func() -> void:
			var cur := cap.stock_by_id(id)
			if n > 0:
				_say(cap.buy_stock(world, id, n), "%d Aktien %s gekauft" % [n, cur["name"]])
			else:
				var count := int(cur["owned"]) if n == 0 else mini(-n, int(cur["owned"]))
				_say(cap.sell_stock(world, id, count), "%d Aktien %s verkauft" % [count, cur["name"]]))
		btns.add_child(b)
		buttons.append(b)
	_updaters.append(func() -> void:
		var cur := cap.stock_by_id(id)
		spark.values = cur["history"]
		spark.queue_redraw()
		var ch := cap.change_pct(cur)
		price.text = "%.2f $\n%s%.1f %%" % [float(cur["price"]), "+" if ch >= 0.0 else "", ch]
		price.add_theme_color_override("font_color", UiTheme.OK if ch >= 0.0 else UiTheme.BAD)
		var gain := cap.stock_gain(cur)
		held.text = "%d Stück\n%s%s" % [int(cur["owned"]), "+" if gain > 0.5 else "", WorldSim.format_money(gain)] if int(cur["owned"]) > 0 else "keine Aktien"
		buttons[0].disabled = world.money < 10.0 * float(cur["price"]) * 1.01 and not world.infinite_money
		buttons[1].disabled = world.money < 100.0 * float(cur["price"]) * 1.01 and not world.infinite_money
		buttons[2].disabled = int(cur["owned"]) < 1
		buttons[3].disabled = int(cur["owned"]) < 1)


func _chart_note() -> void:
	_body.add_child(_note("Verlauf von Schulden und Wertpapieren: Statistik → Kredite und Vermögen."))


# --- helpers --------------------------------------------------------------------------

## Credit room still free (limit minus debts).
func _room() -> float:
	var cap := world.capital
	return cap.credit_limit(world.net_worth() + cap.loan_total()) - cap.loan_total()


func _say(err: String, ok: String) -> void:
	_msg.text = err if not err.is_empty() else ok
	_msg.add_theme_color_override("font_color", UiTheme.BAD if not err.is_empty() else UiTheme.OK)
	_t = 0.0


func _kpis(items: Array) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	_body.add_child(h)
	for it: Array in items:
		var p := PanelContainer.new()
		p.add_theme_stylebox_override("panel", UiTheme.card(UiTheme.PANEL_2, UiTheme.RADIUS_BUTTON))
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(p)
		var v := VBoxContainer.new()
		p.add_child(v)
		v.add_child(_label(String(it[0]), true, 12))
		var val := _mono("")
		val.add_theme_font_size_override("font_size", 16)
		v.add_child(val)
		var f: Callable = it[1]
		_updaters.append(func() -> void:
			var r: Array = f.call()
			val.text = String(r[0])
			val.add_theme_color_override("font_color", r[1] if r.size() > 1 else UiTheme.TEXT))


func _note(text: String) -> Label:
	var l := _label(text, true, 12)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func _mono(text: String) -> Label:
	var l := _label(text, false, 13)
	l.add_theme_font_override("font", UiTheme.mono())
	return l


func _button(text: String, tip: String = "") -> Button:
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
