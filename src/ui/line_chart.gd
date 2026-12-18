class_name LineChart
extends Control
## Line chart for values over game time (concept "Diagramm-Prinzip": money
## and every history is always a line chart). Several series in one chart
## take petrol, turquoise, then the status colours. Hovering shows the exact
## value and time of the nearest sample of every series.

## Series: {"label": String, "color": Color, "pts": PackedVector2Array (x = game s, y = value)}
var series: Array[Dictionary] = []
## "money", "percent" or a unit text such as "/min" (plain number + unit).
var fmt := ""
var empty_text := "Noch keine Daten – läuft das Spiel?"
var _hover := Vector2(-1, -1)

const PAD_L := 64.0
const PAD_R := 10.0
const PAD_T := 10.0
const PAD_B := 20.0
const COLORS := [UiTheme.TEAL, Color("#c8f1f3"), UiTheme.WAIT, UiTheme.MAGENTA, UiTheme.OK, UiTheme.BAD]


func _init() -> void:
	custom_minimum_size = Vector2(320, 150)
	mouse_filter = Control.MOUSE_FILTER_PASS
	mouse_exited.connect(func() -> void:
		_hover = Vector2(-1, -1)
		queue_redraw())


## Replaces the data. [param s] entries need "label" and "pts"; "color" is optional.
func set_series(s: Array[Dictionary], format: String = "") -> void:
	series = s
	for i in series.size():
		if not series[i].has("color"):
			series[i]["color"] = COLORS[i % COLORS.size()]
	if not format.is_empty():
		fmt = format
	queue_redraw()


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		_hover = (e as InputEventMouseMotion).position
		queue_redraw()


## Value text in the chart's format.
static func format_value(v: float, format: String) -> String:
	match format:
		"money":
			return WorldSim.format_money(v)
		"percent":
			return "%d %%" % int(round(v))
	if absf(v) >= 100.0:
		return "%d%s" % [int(round(v)), format]
	return "%.1f%s" % [v, format]


## Game time as "m:ss" or "h:mm:ss".
static func format_time(t: float) -> String:
	var s := int(t)
	if s >= 3600:
		return "%d:%02d:%02d" % [s / 3600, (s / 60) % 60, s % 60]
	return "%d:%02d" % [s / 60, s % 60]


func _draw() -> void:
	var font := get_theme_default_font()
	var mono := UiTheme.mono()
	draw_rect(Rect2(Vector2.ZERO, size), UiTheme.SUNKEN)
	var plot := Rect2(PAD_L, PAD_T, size.x - PAD_L - PAD_R, size.y - PAD_T - PAD_B)
	var x0 := INF
	var x1 := -INF
	var lo := 0.0
	var hi := -INF
	for s: Dictionary in series:
		for p: Vector2 in s["pts"]:
			x0 = minf(x0, p.x)
			x1 = maxf(x1, p.x)
			lo = minf(lo, p.y)
			hi = maxf(hi, p.y)
	if x0 == INF:
		draw_string(font, Vector2(12, size.y * 0.5 + 5), empty_text, HORIZONTAL_ALIGNMENT_LEFT, size.x - 24, 13, UiTheme.TEXT_DIM)
		return
	if hi <= lo:
		hi = lo + 1.0
	if fmt == "percent" and hi <= 100.0:
		hi = 100.0
	else:
		hi += (hi - lo) * 0.08
	if x1 <= x0:
		x1 = x0 + 1.0
	var to_px := func(p: Vector2) -> Vector2:
		return Vector2(plot.position.x + (p.x - x0) / (x1 - x0) * plot.size.x, plot.end.y - (p.y - lo) / (hi - lo) * plot.size.y)
	# grid with value labels
	for i in 5:
		var v := lo + (hi - lo) * float(i) / 4.0
		var y := plot.end.y - plot.size.y * float(i) / 4.0
		draw_line(Vector2(plot.position.x, y), Vector2(plot.end.x, y), UiTheme.LINE if i > 0 else Color(1, 1, 1, 0.25), 1.0)
		draw_string(mono, Vector2(4, y + 4), format_value(v, fmt), HORIZONTAL_ALIGNMENT_RIGHT, PAD_L - 10, 11, UiTheme.TEXT_DIM)
	if lo < 0.0:
		var zy: float = (to_px.call(Vector2(x0, 0.0)) as Vector2).y
		draw_line(Vector2(plot.position.x, zy), Vector2(plot.end.x, zy), Color(1, 1, 1, 0.35), 1.0)
	draw_string(mono, Vector2(plot.position.x, size.y - 5), format_time(x0), HORIZONTAL_ALIGNMENT_LEFT, 80, 11, UiTheme.TEXT_DIM)
	draw_string(mono, Vector2(plot.end.x - 80, size.y - 5), format_time(x1), HORIZONTAL_ALIGNMENT_RIGHT, 80, 11, UiTheme.TEXT_DIM)
	# lines
	for s: Dictionary in series:
		var pts := PackedVector2Array()
		for p: Vector2 in s["pts"]:
			pts.append(to_px.call(p))
		if pts.size() == 1:
			draw_circle(pts[0], 2.5, s["color"])
		elif pts.size() > 1:
			draw_polyline(pts, s["color"], 2.0, true)
	# legend (more than one series)
	if series.size() > 1:
		var lx := plot.position.x + 6.0
		for s: Dictionary in series:
			draw_rect(Rect2(lx, PAD_T + 4, 10, 3), s["color"])
			draw_string(font, Vector2(lx + 14, PAD_T + 10), String(s["label"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, UiTheme.TEXT_DIM)
			lx += 22.0 + font.get_string_size(String(s["label"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
	# hover: nearest sample per series
	if not plot.has_point(_hover):
		return
	var t := x0 + (_hover.x - plot.position.x) / plot.size.x * (x1 - x0)
	draw_line(Vector2(_hover.x, plot.position.y), Vector2(_hover.x, plot.end.y), Color(1, 1, 1, 0.3), 1.0)
	var lines: Array[String] = []
	var colors: Array[Color] = []
	var shown_t := t
	for s: Dictionary in series:
		var best := Vector2.ZERO
		var bd := INF
		for p: Vector2 in s["pts"]:
			if absf(p.x - t) < bd:
				bd = absf(p.x - t)
				best = p
		if bd == INF:
			continue
		shown_t = best.x
		draw_circle(to_px.call(best), 4.0, s["color"])
		lines.append("%s: %s" % [s["label"], format_value(best.y, fmt)])
		colors.append(s["color"])
	lines.push_front("Zeit %s" % format_time(shown_t))
	colors.push_front(UiTheme.TEXT_DIM)
	var w := 0.0
	for l in lines:
		w = maxf(w, mono.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x)
	var box := Rect2(_hover + Vector2(12, -8), Vector2(w + 16, lines.size() * 16 + 8))
	if box.end.x > size.x:
		box.position.x = _hover.x - box.size.x - 12
	box.position.y = clampf(box.position.y, 0, maxf(0.0, size.y - box.size.y))
	draw_rect(box, UiTheme.PANEL)
	draw_rect(box, UiTheme.CORNER, false, 1.0)
	for i in lines.size():
		draw_string(mono, box.position + Vector2(8, 16 + i * 16), lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, colors[i] if i > 0 else UiTheme.TEXT_DIM)
