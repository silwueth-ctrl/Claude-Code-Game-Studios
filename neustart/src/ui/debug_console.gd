## Debug-Konsole: F1 oder die Taste links neben der 1 (§ bzw. ^) öffnet und schliesst sie.
## Befehle mit Enter ausführen, Pfeil hoch/runter holt frühere Befehle, Esc schliesst.
class_name DebugConsole
extends CanvasLayer

const MAX_LINES: int = 14

var commands: DebugCommands
var _panel: PanelContainer
var _log: Label
var _input: LineEdit
var _lines: PackedStringArray = []
var _history: PackedStringArray = []
var _hist_pos: int = 0


func _ready() -> void:
	layer = 20
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", UiStyle.glass())
	_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_panel.position = Vector2(-360, 80)
	_panel.custom_minimum_size = Vector2(720, 0)
	add_child(_panel)
	var box := VBoxContainer.new()
	_panel.add_child(box)
	_log = Label.new()
	_log.add_theme_font_size_override("font_size", 14)
	_log.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_log)
	_input = LineEdit.new()
	_input.placeholder_text = "/help für alle Befehle"
	_input.text_submitted.connect(_submit)
	_input.gui_input.connect(_on_input_key)
	box.add_child(_input)
	_panel.visible = false
	_print("Debug-Konsole. /help zeigt alle Befehle.")


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.physical_keycode == KEY_F1 or key.physical_keycode == KEY_QUOTELEFT:
		toggle()
		get_viewport().set_input_as_handled()


func toggle() -> void:
	_panel.visible = not _panel.visible
	if _panel.visible:
		_input.grab_focus.call_deferred()
	else:
		_input.release_focus()


func _on_input_key(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed:
		return
	match key.physical_keycode:
		KEY_ESCAPE, KEY_F1, KEY_QUOTELEFT:
			toggle()
			_input.accept_event()
		KEY_UP:
			if not _history.is_empty():
				_hist_pos = maxi(_hist_pos - 1, 0)
				_input.text = _history[_hist_pos]
				_input.caret_column = _input.text.length()
			_input.accept_event()
		KEY_DOWN:
			_hist_pos = mini(_hist_pos + 1, _history.size())
			_input.text = _history[_hist_pos] if _hist_pos < _history.size() else ""
			_input.accept_event()


func _submit(text: String) -> void:
	_input.clear()
	if text.strip_edges().is_empty():
		return
	_history.append(text)
	_hist_pos = _history.size()
	_print("> " + text)
	_print(commands.execute(text))


func _print(text: String) -> void:
	for l: String in text.split("\n"):
		_lines.append(l)
	while _lines.size() > MAX_LINES:
		_lines.remove_at(0)
	_log.text = "\n".join(_lines)
