class_name BarList
extends Control
## Rows of horizontal bars (concept "Diagramm-Prinzip": utilisation is
## always a capacity bar, comparisons a bar chart). Capacity rows are
## segmented and coloured by the status colours; comparison rows share one
## scale. Clicking a row emits [signal row_clicked] with the row's "meta"
## (drill-down).

signal row_clicked(meta: Variant)

## Row: {"label": String, "value": float, "max": float (capacity rows; else the
## largest value is the scale), "text": String (shown right), "color": Color (optional),
## "meta": Variant (optional, makes the row clickable), "lamp": Color (optional)}
var rows: Array[Dictionary] = []
var capacity := true     ## true: each row against its own max, segmented
var label_w := 190.0
var row_h := 24.0
var empty_text := "Nichts da"
var _hover := -1


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	mouse_exited.connect(func() -> void:
		_hover = -1
		queue_redraw())


func set_rows(r: Array[Dictionary]) -> void:
	rows = r
	custom_minimum_size.y = maxf(row_h, rows.size() * row_h)
	queue_redraw()


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		var i := int((e as InputEventMouseMotion).position.y / row_h)
		_hover = i if i >= 0 and i < rows.size() and rows[i].has("meta") else -1
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if _hover >= 0 else Control.CURSOR_ARROW
		queue_redraw()
	elif e is InputEventMouseButton and (e as InputEventMouseButton).pressed and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var i := int((e as InputEventMouseButton).position.y / row_h)
		if i >= 0 and i < rows.size() and rows[i].has("meta"):
			row_clicked.emit(rows[i]["meta"])
			accept_event()


## Status colour of a utilisation fraction: green from 0.8, yellow from 0.4, else red.
static func util_color(frac: float) -> Color:
	if frac >= 0.8:
		return UiTheme.OK
	if frac >= 0.4:
		return UiTheme.WAIT
	return UiTheme.BAD


func _draw() -> void:
	var font := get_theme_default_font()
	var mono := UiTheme.mono()
	if rows.is_empty():
		draw_string(font, Vector2(4, 16), empty_text, HORIZONTAL_ALIGNMENT_LEFT, size.x, 13, UiTheme.TEXT_DIM)
		return
	var scale := 0.0
	for r in rows:
		scale = maxf(scale, absf(float(r.get("value", 0.0))))
	var text_w := 128.0
	var arrow := 14.0 if rows.any(func(r: Dictionary) -> bool: return r.has("meta")) else 0.0
	var lx := 0.0
	for i in rows.size():
		var r: Dictionary = rows[i]
		var y := i * row_h
		if i == _hover:
			draw_rect(Rect2(0, y, size.x, row_h), UiTheme.PANEL_2)
		lx = 4.0
		if r.has("lamp"):
			UiTheme.lamp(self, Vector2(10, y + row_h * 0.5), r["lamp"])
			lx = 22.0
		draw_string(font, Vector2(lx, y + row_h * 0.5 + 5), String(r.get("label", "")), HORIZONTAL_ALIGNMENT_LEFT, label_w - lx - 4, 13, UiTheme.TEXT)
		var bar := Rect2(label_w, y + 6, size.x - label_w - text_w - arrow - 8, row_h - 12)
		draw_rect(bar, UiTheme.SUNKEN)
		var v := float(r.get("value", 0.0))
		var frac := 0.0
		var col: Color
		if capacity:
			var mx := float(r.get("max", 1.0))
			frac = clampf(v / mx, 0.0, 1.0) if mx > 0.0 else 0.0
			col = r.get("color", util_color(frac))
		else:
			frac = absf(v) / scale if scale > 0.0 else 0.0
			col = r.get("color", UiTheme.BAD if v < 0.0 else UiTheme.ACCENT_HOVER)
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)), col)
		if capacity:
			var x := UiTheme.SEGMENT - 2.0
			while x < bar.size.x * frac:
				draw_rect(Rect2(bar.position.x + x, bar.position.y, 2, bar.size.y), Color(0, 0, 0, 0.45))
				x += UiTheme.SEGMENT
		draw_string(mono, Vector2(size.x - text_w - arrow, y + row_h * 0.5 + 5), String(r.get("text", "")), HORIZONTAL_ALIGNMENT_RIGHT, text_w - 4, 12, UiTheme.TEXT)
		if r.has("meta"):
			draw_string(font, Vector2(size.x - 10, y + row_h * 0.5 + 5), "›", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UiTheme.TEXT_DIM if i != _hover else UiTheme.TEAL)
