## Edit- oder Live-Modus. Im Edit-Modus wird gebaut und die Zeit steht still,
## im Live-Modus läuft die Simulation (kommt ab Schritt 3).
class_name ModeState
extends Node

signal changed(is_edit: bool)

var is_edit: bool = true


## Wechselt zwischen Edit und Live.
func toggle() -> void:
	is_edit = not is_edit
	changed.emit(is_edit)


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo and key.physical_keycode == KEY_TAB:
		toggle()
		get_viewport().set_input_as_handled()
