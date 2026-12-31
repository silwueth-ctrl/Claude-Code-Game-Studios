## Infopanel rechts (Konzept: Stats-Panel pro Maschine und pro Fabrik).
## Live-Modus: Linksklick auf ein Gebäude zeigt die Maschine, Klick auf freien Boden eines
## Grundstücks zeigt die ganze Fabrik mit ihren Engpässen. Edit-Modus: Taste I über dem Gebäude.
## Esc oder Klick ins Leere schliesst das Panel.
class_name InfoPanel
extends CanvasLayer

const REFRESH_S: float = 0.5
const BAR_WIDTH: int = 16

var sim: Simulation
var data: DataRegistry
var buildings: BuildingGrid
var plots: PlotGrid
var docks: BuildingBuilder
var rig: CameraRig
var mode: ModeState
var economy: Economy
var cell_size: float = 2.0
var good_ratio: float = 0.9
var ok_ratio: float = 0.5

var _panel: PanelContainer
var _text: RichTextLabel
var _building: int = -1
var _plot: int = -1
var _timer: float = 0.0
var _sell_btn: Button
## Staplerwege und Stapler (für den Lager-Teil im Fabrik-Panel). Darf null sein.
var forklifts: ForkliftSystem
## Rohrleitungen (für den Rohr-Teil im Fabrik-Panel). Darf null sein.
var pipes: PipeSystem


func _ready() -> void:
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", UiStyle.glass())
	_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_panel.position = Vector2(-392, 110)
	_panel.custom_minimum_size = Vector2(380, 0)
	add_child(_panel)
	_text = RichTextLabel.new()
	_text.bbcode_enabled = true
	_text.fit_content = true
	_text.scroll_active = false
	_text.custom_minimum_size = Vector2(360, 0)
	_text.add_theme_font_size_override("normal_font_size", 14)
	_text.add_theme_font_size_override("bold_font_size", 17)
	_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := VBoxContainer.new()
	_panel.add_child(box)
	box.add_child(_text)
	_sell_btn = Button.new()
	_sell_btn.visible = false
	_sell_btn.add_theme_stylebox_override("normal", UiStyle.tile(Color(0.85, 0.55, 0.25), false))
	_sell_btn.add_theme_stylebox_override("hover", UiStyle.tile(Color(0.85, 0.55, 0.25), false, true))
	_sell_btn.pressed.connect(func() -> void:
		sell_stock(_plot)
		_refresh())
	box.add_child(_sell_btn)
	_panel.visible = false


func _unhandled_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and not mode.is_edit:
		_inspect_at(mb.position)
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.physical_keycode == KEY_ESCAPE and _panel.visible:
		close()
		get_viewport().set_input_as_handled()
	elif key.physical_keycode == KEY_I:
		_inspect_at(get_viewport().get_mouse_position())
		get_viewport().set_input_as_handled()


func _inspect_at(screen: Vector2) -> void:
	var c: Variant = rig.ground_cell_at(screen, cell_size)
	if c == null:
		close()
		return
	var id: int = buildings.building_at(c)
	if id >= 0:
		show_building(id)
	elif plots.plot_at(c) >= 0:
		show_plot(plots.plot_at(c))
	else:
		close()


func show_building(id: int) -> void:
	_building = id
	_plot = -1
	_panel.visible = true
	_refresh()


func show_plot(plot_id: int) -> void:
	_plot = plot_id
	_building = -1
	_panel.visible = true
	_refresh()


func close() -> void:
	_building = -1
	_plot = -1
	_panel.visible = false


func _process(delta: float) -> void:
	if not _panel.visible:
		return
	_timer -= delta
	if _timer <= 0.0:
		_timer = REFRESH_S
		_refresh()


func _refresh() -> void:
	_sell_btn.visible = false
	if _building >= 0:
		if buildings.get_item(_building).is_empty():
			close()
			return
		_text.text = building_text(_building)
	elif _plot >= 0:
		if plots.get_rect(_plot).size == Vector2i.ZERO:
			close()
			return
		_text.text = plot_text(_plot)
		var value: float = stock_value(_plot)
		if value > 0.0 and economy != null:
			_sell_btn.visible = true
			_sell_btn.text = "Lager an Händler verkaufen (%s, %d %%)" % [economy.format(value),
					roundi(economy.trader_ratio * 100.0)]


## Text für eine Maschine (BBCode): Stufe, Ist/Soll, Zeitanteile, Puffer, Rezept.
func building_text(id: int) -> String:
	var it: Dictionary = buildings.get_item(id)
	var def: Dictionary = data.buildings[it["type"]]
	var o: Variant = sim.objects.get(id)
	var lines: PackedStringArray = ["[b]%s[/b]" % docks.display_name(id)]
	var soll: float = sim.target_per_min(id)
	var ist: float = sim.rate_per_min(id)
	if soll > 0.0:
		var ratio: float = ist / soll
		lines.append("Ist %.1f / Soll %.1f pro Min" % [ist, soll])
		lines.append("Auslastung %s %s" % [_bar(ratio), _pct(ratio)])
	elif o is SimDock and not (o as SimDock).is_input:
		lines.append("%.1f Stück pro Min abgegeben, %d insgesamt" % [ist, (o as SimDock).delivered])
	var shares: Dictionary = sim.state_shares(id)
	if not shares.is_empty():
		lines.append("")
		lines.append("[b]Zeit[/b] (letzte %d s)" % int(sim.window_s))
		for st: String in shares:
			if shares[st] >= 0.01:
				lines.append("%s %d %% %s" % [_bar(shares[st]), roundi(shares[st] * 100.0), st])
	if o is SimMachine:
		var m := o as SimMachine
		lines.append("")
		lines.append("[b]Eingang[/b]")
		for p: String in m.recipe_in:
			lines.append("%s %d/%d  %s (je %d)" % [_bar(float(m.in_buffer[p]) / m.capacity), m.in_buffer[p],
					m.capacity, data.product_name(p), m.recipe_in[p]])
		lines.append("[b]Ausgang[/b]")
		for p: String in m.recipe_out:
			lines.append("%s %d/%d  %s" % [_bar(float(m.out_buffer[p]) / m.capacity), m.out_buffer[p],
					m.capacity, data.product_name(p)])
		lines.append("")
		lines.append("%s s pro Durchgang, %d Durchgänge" % [str(snappedf(m.seconds, 0.01)), m.cycles_done])
		var hint: String = bottleneck_hint(id)
		if not hint.is_empty():
			lines.append("[color=#ff8a7a]%s[/color]" % hint)
	elif o is SimDock and (o as SimDock).is_input:
		var d := o as SimDock
		lines.append("liefert %s, %s pro Min" % [data.product_name(d.product_id), str(d.rate_per_min)])
		lines.append("bereit %s %d/%d" % [_bar(float(d.buffer) / d.capacity), d.buffer, d.capacity])
	elif o is SimRack:
		var r := o as SimRack
		lines.append("Plätze %s %d/%d" % [_bar(float(r.slots.size()) / r.capacity), r.slots.size(), r.capacity])
		var counts: Dictionary = {}
		for p: String in r.slots:
			counts[p] = int(counts.get(p, 0)) + 1
		for p: String in counts:
			lines.append("   %d × %s" % [counts[p], data.product_name(p)])
		if forklifts != null and forklifts.station_cells(buildings.get_item(id)["rect"]).is_empty():
			lines.append("[color=#ff8a7a]Kein Staplerweg am Regal: Stapler kommen nicht hin[/color]")
	if docks.can_upgrade(id) and mode.is_edit:
		lines.append("U: aufrüsten auf Stufe %d" % (buildings.tier(id) + 1))
	var size: Vector2i = def["size"]
	lines.append("[color=#9aa4ae]%d × %d Zellen · Unterhalt %s/Min[/color]" % [size.x, size.y,
			economy.format(def["upkeep_per_min"]) if economy != null else str(def["upkeep_per_min"])])
	return "\n".join(lines)


## Warum schafft die Maschine ihr Soll nicht? "" wenn sie gut läuft.
func bottleneck_hint(id: int) -> String:
	var m := sim.objects.get(id) as SimMachine
	if m == null:
		return ""
	var shares: Dictionary = sim.state_shares(id)
	var waiting: float = float(shares.get(SimMachine.STATE_WAITING, 0.0))
	var blocked: float = float(shares.get(SimMachine.STATE_BLOCKED, 0.0))
	if waiting < 0.15 and blocked < 0.15:
		return ""
	if waiting >= blocked:
		var miss: String = m.missing_input()
		return "Engpass vorher: es fehlt %s" % data.product_name(miss) if not miss.is_empty() \
				else "Engpass vorher: Zutaten kommen zu langsam"
	return "Engpass danach: Ausgang voll, Ware wird nicht abgeholt"


## Text für eine ganze Fabrik (Grundstück): Maschinen, Abgabe, Unterhalt, Engpässe.
## Was die Paletten in allen Regalen des Grundstücks beim Händler bringen.
func stock_value(plot_id: int) -> float:
	var total: float = 0.0
	if economy == null:
		return total
	for id: int in buildings.ids_on_plot(plot_id):
		var r := sim.objects.get(id) as SimRack
		if r != null:
			for p: String in r.slots:
				total += economy.trader_price(p)
	return total


## Verkauft alle Paletten aus den Regalen des Grundstücks an den Händler.
func sell_stock(plot_id: int) -> int:
	var n: int = 0
	for id: int in buildings.ids_on_plot(plot_id):
		var r := sim.objects.get(id) as SimRack
		if r == null:
			continue
		for p: String in r.slots:
			if economy != null:
				economy.sell_to_trader(p)
			n += 1
		r.slots.clear()
	return n


## Lager-Teil des Fabrik-Panels (Konzept "Kapazitäts-Infopanel fürs Lagerhaus"): Regalplätze,
## wartende Paletten, Stapler-Auslastung und welcher Wert gerade begrenzt.
func storage_lines(plot_id: int) -> PackedStringArray:
	var lines: PackedStringArray = []
	var usage: Dictionary = ForkliftSystem.rack_usage(sim, plot_id)
	var rect: Rect2i = plots.get_rect(plot_id)
	var trucks: Array[Dictionary] = []
	var track_cells: int = 0
	if forklifts != null:
		for f: Dictionary in forklifts.forklifts:
			if rect.has_point(f["cell"]):
				trucks.append(f)
		for c: Vector2i in forklifts.tracks:
			if rect.has_point(c):
				track_cells += 1
	if int(usage["total"]) == 0 and trucks.is_empty() and track_cells == 0:
		return lines
	var waiting: int = 0
	for id: int in buildings.ids_on_plot(plot_id):
		var o: Variant = sim.objects.get(id)
		if o is SimRack:
			continue
		var p: String = sim.ready_product(o) if o != null else ""
		if sim.pallet_ids.has(p):
			waiting += (o as SimDock).buffer if o is SimDock else 1
	var util: float = 0.0
	var blocked: int = 0
	var no_target: int = 0
	for f: Dictionary in trucks:
		util += float(f["util"]) / trucks.size()
		if f["state"] == ForkliftSystem.BLOCKED:
			blocked += 1
		if f["state"] == ForkliftSystem.NO_TARGET:
			no_target += 1
	lines.append("")
	lines.append("[b]Lager[/b]")
	lines.append("Regalplätze: %d von %d belegt" % [usage["used"], usage["total"]])
	lines.append("Paletten warten auf Abholung: %d" % waiting)
	lines.append("Stapler: %d, Auslastung %s %s" % [trucks.size(), _bar(util), _pct(util)])
	lines.append("Staplerweg: %d Zellen" % track_cells)
	var hint: String = ""
	if int(usage["total"]) > 0 and int(usage["used"]) >= int(usage["total"]):
		hint = "Lager voll: mehr Regale bauen oder an den Händler verkaufen"
	elif trucks.is_empty() and (waiting > 0 or int(usage["total"]) > 0):
		hint = "Keine Stapler: Taste 5, dann Klick auf einen Staplerweg"
	elif no_target > 0:
		hint = "Stapler findet keinen Abnehmer: Regal oder Entpacker an den Weg bauen"
	elif waiting >= 3 and util > 0.85:
		hint = "Zu wenig Stapler: Paletten stauen sich, obwohl Platz frei ist"
	elif blocked > 0 and trucks.size() > 1:
		hint = "Stapler behindern sich: Weg verbreitern oder Ausweichstellen bauen"
	if not hint.is_empty():
		lines.append("[color=#ff8a7a]%s[/color]" % hint)
	return lines


## Rohrnetze auf dem Grundstück: Flüssigkeit, Füllstand, Durchfluss.
func pipe_lines(plot_id: int) -> PackedStringArray:
	var lines: PackedStringArray = []
	if pipes == null:
		return lines
	var rect: Rect2i = plots.get_rect(plot_id)
	var shown: int = 0
	for n: Dictionary in pipes.nets:
		var first: Vector2i = n["cells"][0]
		if not rect.has_point(first):
			continue
		if shown == 0:
			lines.append("")
			lines.append("[b]Rohrnetze[/b]")
		shown += 1
		var f: String = str(n["fluid"])
		var fill: float = float(n["amount"]) / maxf(pipes.capacity(n), 0.001)
		lines.append("%s %s, %d Zellen, %s voll" % [_bar(fill), data.product_name(f) if not f.is_empty() else "leer",
				(n["cells"] as Array).size(), _pct(fill)])
	return lines


func plot_text(plot_id: int) -> String:
	var rect: Rect2i = plots.get_rect(plot_id)
	var ids: Array[int] = buildings.ids_on_plot(plot_id)
	var machines: int = 0
	var sold: float = 0.0
	var upkeep: float = 0.0
	var worst: Array = []  # [ratio, id]
	for id: int in ids:
		var def: Dictionary = data.buildings[buildings.get_item(id)["type"]]
		upkeep += float(def.get("upkeep_per_min", 0.0))
		var o: Variant = sim.objects.get(id)
		if o is SimDock and not (o as SimDock).is_input:
			sold += sim.rate_per_min(id)
		var soll: float = sim.target_per_min(id)
		if o is SimMachine:
			machines += 1
			worst.append([sim.rate_per_min(id) / soll if soll > 0.0 else 0.0, id])
	worst.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var lines: PackedStringArray = ["[b]Fabrik %d × %d Zellen[/b]" % [rect.size.x, rect.size.y]]
	lines.append("%d Gebäude, davon %d Maschinen" % [ids.size(), machines])
	lines.append("Abgabe %.1f Stück pro Min" % sold)
	lines.append("Unterhalt Gebäude %s/Min" % (economy.format(upkeep) if economy != null else str(upkeep)))
	if not worst.is_empty():
		lines.append("")
		lines.append("[b]Maschinen nach Auslastung[/b] (schwächste zuerst)")
		for i in mini(worst.size(), 8):
			var id: int = worst[i][1]
			var r: float = worst[i][0]
			var hint: String = bottleneck_hint(id)
			lines.append("%s %s %s" % [_bar(r), _pct(r), docks.display_name(id)])
			if not hint.is_empty():
				lines.append("      [color=#ff8a7a]%s[/color]" % hint)
	lines.append_array(storage_lines(plot_id))
	lines.append_array(pipe_lines(plot_id))
	return "\n".join(lines)


func _pct(r: float) -> String:
	var col: String = "#73e68c" if r >= good_ratio else ("#ffd95a" if r >= ok_ratio else "#ff7366")
	return "[color=%s]%d %%[/color]" % [col, roundi(r * 100.0)]


## Kleiner Balken aus Zeichen, z.B. "▮▮▮▮▯▯▯▯".
func _bar(r: float) -> String:
	var n: int = clampi(roundi(clampf(r, 0.0, 1.0) * 8.0), 0, 8)
	return "[color=#5aa0c0]%s[/color][color=#3a4450]%s[/color]" % ["▮".repeat(n), "▮".repeat(8 - n)]
