## Welches Bau-Werkzeug aktiv ist. Taste 1 = Grundstück, 2, 3, 4 ... = Gebäude in der
## Reihenfolge aus data/buildings.json, danach Förderband und Verteiler.
class_name ToolState
extends Node

signal changed(tool: String)

const PLOT: String = "plot"
const BELT: String = "belt"
const SPLITTER: String = "splitter"

## Tasten der Werkzeuge in Reihenfolge: 1 bis 9, dann 0.
const KEYS: Array[Key] = [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9, KEY_0]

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
	var index: int = KEYS.find(key.physical_keycode)
	if index >= 0 and index < order.size():
		select(order[index])


## Beschriftung der Taste für das Werkzeug an Stelle index ("1" ... "9", "0").
static func key_label(index: int) -> String:
	return str((index + 1) % 10)
