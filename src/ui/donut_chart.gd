class_name DonutChart
extends Control
## Ring chart for shares (concept "Diagramm-Prinzip": shares always as a
## donut). Legend with percentages to the right; hovering a segment or its
## legend line highlights it, clicking emits [signal segment_clicked] with
## the segment's "meta" (drill-down).

signal segment_clicked(meta: Variant)

## Segment: {"label": String, "value": float (>= 0), "color": Color (optional), "meta": Variant (optional)}
var segments: Array[Dictionary] = []
var center_text := ""
var empty_text := "Noch nichts"
var _hover := -1

const COLORS := [UiTheme.ACCENT_HOVER, UiTheme.TEAL, UiTheme.OK, UiTheme.WAIT, UiTheme.BAD, UiTheme.MAGENTA, UiTheme.GREY]


func _init() -> void:
	custom_minimum_size = Vector2(320, 140)
	mouse_filter = Control.MOUSE_FILTER_PASS
	mouse_exited.connect(func() -> void:
		_hover = -1
		queue_redraw())


func set_segments(s: Array[Dictionary], center: String = "") -> void:
	segments = s
	for i in segments.size():
		if not segments[i].has("color"):
			segments[i]["color"] = COLORS[i % COLORS.size()]
	center_text = center
	custom_minimum_size.y = maxf(140.0, segments.size() * 20.0 + 10.0)
	queue_redraw()


func _total() -> float:
	var t := 0.0
	for s in segments:
		t += maxf(0.0, float(s["value"]))
	return t


func _ring() -> Array:
	var r := minf(size.y, 140.0) * 0.5 - 6.0
	return [Vector2(r + 8.0, size.y * 0.5), r]


func _index_at(pos: Vector2) -> int:
	var ring := _ring()
	var c: Vector2 = ring[0]
	var r: float = ring[1]
	var legend_x := c.x + r + 20.0
	if pos.x >= legend_x:
		var i := int((pos.y - 5.0) / 20.0)
		return i if i >= 0 and i < segments.size() else -1
	var d := pos.distance_to(c)
	if d < r * 0.55 or d > r:
		return -1
	var tot := _total()
	if tot <= 0.0:
		return -1
	var ang := fposmod(atan2(pos.y - c.y, pos.x - c.x) + PI * 0.5, TAU)
	var acc := 0.0
	for i in segments.size():
		acc += maxf(0.0, float(segments[i]["value"])) / tot * TAU
		if ang <= acc:
			return i
	return -1


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		_hover = _index_at((e as InputEventMouseMotion).position)
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if _hover >= 0 and segments[_hover].has("meta") else Control.CURSOR_ARROW
		queue_redraw()
	elif e is InputEventMouseButton and (e as InputEventMouseButton).pressed and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var i := _index_at((e as InputEventMouseButton).position)
		if i >= 0 and segments[i].has("meta"):
			segment_clicked.emit(segments[i]["meta"])
			accept_event()


func _draw() -> void:
	var font := get_theme_default_font()
	var mono := UiTheme.mono()
	var ring := _ring()
	var c: Vector2 = ring[0]
	var r: float = ring[1]
	var tot := _total()
	var width := r * 0.42
	if tot <= 0.0:
		draw_arc(c, r - width * 0.5, 0, TAU, 64, UiTheme.SUNKEN, width, true)
		draw_string(font, Vector2(c.x + r + 20, c.y + 5), empty_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UiTheme.TEXT_DIM)
		return
	var a := -PI * 0.5
	for i in segments.size():
		var share := maxf(0.0, float(segments[i]["value"])) / tot
		if share <= 0.0:
			continue
		var b := a + share * TAU
		var col: Color = segments[i]["color"]
		var w := width + (5.0 if i == _hover else 0.0)
		draw_arc(c, r - width * 0.5, a + 0.01, b - 0.01, maxi(4, int(share * 96)), col, w, true)
		a = b
	if not center_text.is_empty():
		var sz := mono.get_string_size(center_text, HORIZONTAL_ALIGNMENT_CENTER, -1, 12)
		draw_string(mono, c + Vector2(-sz.x * 0.5, 5), center_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UiTheme.TEXT)
	var lx := c.x + r + 20.0
	for i in segments.size():
		var y := 5.0 + i * 20.0
		var s: Dictionary = segments[i]
		if i == _hover:
			draw_rect(Rect2(lx - 4, y, size.x - lx + 4, 20), UiTheme.PANEL_2)
		draw_rect(Rect2(lx, y + 6, 10, 10), s["color"])
		draw_string(font, Vector2(lx + 16, y + 15), String(s["label"]), HORIZONTAL_ALIGNMENT_LEFT, size.x - lx - 110, 13, UiTheme.TEXT)
		var pct := maxf(0.0, float(s["value"])) / tot * 100.0
		draw_string(mono, Vector2(size.x - 90, y + 15), "%d %%" % int(round(pct)), HORIZONTAL_ALIGNMENT_RIGHT, 84, 12, UiTheme.TEXT_DIM)
