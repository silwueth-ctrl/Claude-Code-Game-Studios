class_name StartMenu
extends CanvasLayer
## Start screen: new game in the Phase-1 region, the Phase-0 test area, or
## the saved game. Shown when the game starts without command-line options.

signal region_chosen
signal test_area_chosen
signal load_chosen


func setup(has_save: bool) -> void:
	layer = 10
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = UiTheme.make()
	add_child(root)
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.04, 0.05, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var p := PanelContainer.new()
	center.add_child(p)
	UiTheme.decorate(p)
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = 380
	v.add_theme_constant_override("separation", 10)
	p.add_child(v)
	var title := Label.new()
	title.text = "Wirtschaftsspiel"
	title.add_theme_font_size_override("font_size", 26)
	v.add_child(title)
	var sub := Label.new()
	sub.text = "Phase 1 · Region mit Land, Konto und Stadt"
	sub.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	v.add_child(sub)
	v.add_child(HSeparator.new())
	_add(v, "Neues Spiel in der Region", "Land kaufen, Fabriken bauen, laufende Kosten gegen ein echtes Konto.", region_chosen)
	_add(v, "Testareal (Phase 0)", "Fabriken frei ausprobieren, ohne Karte und ohne laufende Kosten.", test_area_chosen)
	var lb := _add(v, "Spielstand laden", "Den gespeicherten Stand fortsetzen.", load_chosen)
	lb.disabled = not has_save


func _add(v: VBoxContainer, text: String, info: String, sig: Signal) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size.y = 38
	b.pressed.connect(func() -> void:
		sig.emit()
		queue_free())
	v.add_child(b)
	var l := Label.new()
	l.text = info
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", 12)
	l.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	v.add_child(l)
	return b
