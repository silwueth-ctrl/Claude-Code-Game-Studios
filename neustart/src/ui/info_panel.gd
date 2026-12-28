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
	_panel.add_child(_text)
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
	return "\n".join(lines)


func _pct(r: float) -> String:
	var col: String = "#73e68c" if r >= good_ratio else ("#ffd95a" if r >= ok_ratio else "#ff7366")
	return "[color=%s]%d %%[/color]" % [col, roundi(r * 100.0)]


## Kleiner Balken aus Zeichen, z.B. "▮▮▮▮▯▯▯▯".
func _bar(r: float) -> String:
	var n: int = clampi(roundi(clampf(r, 0.0, 1.0) * 8.0), 0, 8)
	return "[color=#5aa0c0]%s[/color][color=#3a4450]%s[/color]" % ["▮".repeat(n), "▮".repeat(8 - n)]
