## Welches Bau-Werkzeug aktiv ist. Taste 1 = Grundstück, 2, 3, 4 ... = Gebäude in der
## Reihenfolge aus data/buildings.json, danach Förderband und Verteiler.
class_name ToolState
extends Node

signal changed(tool: String)

const PLOT: String = "plot"
const BELT: String = "belt"
const SPLITTER: String = "splitter"

## Werkzeug-ids in Tasten-Reihenfolge.
var order: Array[String] = [PLOT]
## Werkzeug-id -> Anzeigename
var names: Dictionary = {PLOT: "Grundstück"}
var current: String = PLOT


## Hängt alle Gebäude aus den Daten als Werkzeuge an.
func setup(data: DataRegistry) -> void:
	for id: String in data.buildings:
		order.append(id)
		names[id] = data.buildings[id]["name"]
	order.append(BELT)
	names[BELT] = "Förderband"
	order.append(SPLITTER)
	names[SPLITTER] = "Verteiler"


## Wählt ein Werkzeug.
func select(tool: String) -> void:
	if tool != current and names.has(tool):
		current = tool
		changed.emit(current)


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	var index: int = key.physical_keycode - KEY_1
	if index >= 0 and index < mini(order.size(), 9):
		select(order[index])
