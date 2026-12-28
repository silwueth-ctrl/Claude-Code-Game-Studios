## Welches Bau-Werkzeug aktiv ist. Taste 1 = Grundstück, 2 = Förderband, 3 = Verteiler,
## 4 = Staplerweg, 5 = Stapler, 6 = Rohrleitung, 7 bis 0 = zuletzt gebaute Gebäude. Alle Gebäude wählt man im Baumenü (BuildMenu).
class_name ToolState
extends Node

signal changed(tool: String)

const PLOT: String = "plot"
const BELT: String = "belt"
const SPLITTER: String = "splitter"
const TRACK: String = "track"
const FORKLIFT: String = "forklift"
const PIPE: String = "pipe"
## So viele zuletzt gewählte Gebäude merkt sich das Werkzeug (Tasten 7 bis 0).
const RECENT_MAX: int = 4

## Feste Werkzeuge auf den Tasten 1 bis 6.
const FIXED: Array[String] = [PLOT, BELT, SPLITTER, TRACK, FORKLIFT, PIPE]
const FIXED_KEYS: Array[Key] = [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6]
const RECENT_KEYS: Array[Key] = [KEY_7, KEY_8, KEY_9, KEY_0]

## Alle Werkzeug-ids: erst die festen, dann alle Gebäude in Daten-Reihenfolge.
var order: Array[String] = []
## Werkzeug-id -> Anzeigename
var names: Dictionary = {PLOT: "Grundstück", BELT: "Förderband", SPLITTER: "Verteiler",
		TRACK: "Staplerweg", FORKLIFT: "Stapler", PIPE: "Rohrleitung"}
## Zuletzt gewählte Gebäude, neuestes zuerst.
var recent: Array[String] = []
var current: String = PLOT


## Hängt alle Gebäude aus den Daten als Werkzeuge an.
func setup(data: DataRegistry) -> void:
	order.assign(FIXED)
	for id: String in data.buildings:
		order.append(id)
		names[id] = data.buildings[id]["name"]


## Wählt ein Werkzeug. Ein Gebäude kommt vorne in die Liste "zuletzt verwendet".
func select(tool: String) -> void:
	if not names.has(tool):
		return
	if not FIXED.has(tool):
		recent.erase(tool)
		recent.push_front(tool)
		if recent.size() > RECENT_MAX:
			recent.resize(RECENT_MAX)
	if tool != current:
		current = tool
		changed.emit(current)


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or key.ctrl_pressed:
		return
	var i: int = FIXED_KEYS.find(key.physical_keycode)
	if i >= 0:
		select(FIXED[i])
		return
	i = RECENT_KEYS.find(key.physical_keycode)
	if i >= 0 and i < recent.size():
		select(recent[i])
