## Zeitsteuerung oben in der Mitte (nur im Live-Modus): Pause und 1x, 2x, 4x.
## Tasten: Leertaste = Pause, + und - = schneller und langsamer.
class_name TimeHud
extends CanvasLayer

var sim: Simulation
var mode: ModeState
var _box: HBoxContainer
var _pause: Button
var _speed_buttons: Dictionary = {}


func _ready() -> void:
	var panel := PanelContainer.new()
	var style := UiStyle.glass()
	style.set_content_margin_all(4)
	panel.add_theme_stylebox_override("panel", style)
	panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	panel.position = Vector2(-110, 44)
	add_child(panel)
	_box = HBoxContainer.new()
	panel.add_child(_box)
	_pause = _button("Pause", func() -> void: sim.set_paused(not sim.paused))
	for s: int in Simulation.SPEEDS:
		_speed_buttons[s] = _button("%dx" % s, func() -> void:
			sim.set_speed(s)
			sim.set_paused(false))
	sim.time_changed.connect(func(_p: bool, _s: int) -> void: _refresh())
	mode.changed.connect(func(e: bool) -> void: panel.visible = not e)
	panel.visible = not mode.is_edit
	_refresh()


func _button(text: String, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(52, 0)
	b.pressed.connect(on_press)
	_box.add_child(b)
	return b


func _refresh() -> void:
	_pause.set_pressed_no_signal(sim.paused)
	for s: int in _speed_buttons:
		(_speed_buttons[s] as Button).set_pressed_no_signal(not sim.paused and s == sim.speed)


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or mode.is_edit:
		return
	var i: int = Simulation.SPEEDS.find(sim.speed)
	match key.physical_keycode:
		KEY_SPACE:
			sim.set_paused(not sim.paused)
		KEY_EQUAL, KEY_KP_ADD, KEY_PLUS:
			sim.set_speed(Simulation.SPEEDS[mini(i + 1, Simulation.SPEEDS.size() - 1)])
		KEY_MINUS, KEY_KP_SUBTRACT:
			sim.set_speed(Simulation.SPEEDS[maxi(i - 1, 0)])
		_:
			return
	get_viewport().set_input_as_handled()
