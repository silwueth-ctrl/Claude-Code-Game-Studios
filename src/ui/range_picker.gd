class_name RangePicker
extends HBoxContainer
## Time range for charts: the choices come from balance "stats" "ranges_s"
## (0 = everything). The game has no calendar yet, so ranges are in game
## minutes/hours instead of days/weeks.

signal changed(range_s: float)

var range_s := 1800.0
var _btns: Array[Button] = []


func _init(ranges: Array = [300, 1800, 7200, 0], start: float = 1800.0) -> void:
	add_theme_constant_override("separation", 4)
	range_s = start
	var group := ButtonGroup.new()
	for r in ranges:
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_NONE
		b.text = label_for(float(r))
		b.button_pressed = is_equal_approx(float(r), start)
		b.add_theme_font_size_override("font_size", 12)
		var rv := float(r)
		b.pressed.connect(func() -> void:
			range_s = rv
			changed.emit(rv))
		add_child(b)
		_btns.append(b)


static func label_for(r: float) -> String:
	if r <= 0.0:
		return "Alles"
	if r >= 3600.0:
		return "%d h" % int(r / 3600.0)
	return "%d min" % int(r / 60.0)
