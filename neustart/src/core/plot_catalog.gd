## Liest die Regeln für Fabrik-Grundstücke aus data/plots.json,
## damit Mindest- und Höchstgrösse ohne Code-Änderung anpassbar sind.
class_name PlotCatalog
extends RefCounted

const DEFAULT_PATH: String = "res://data/plots.json"

## Kleinste erlaubte Seitenlänge in Zellen.
var min_cells: int = 4
## Grösste erlaubte Seitenlänge in Zellen.
var max_cells: int = 30


## Lädt die Regeln aus einer JSON-Datei. Gibt false zurück, wenn die Datei fehlt oder ungültig ist.
func load_file(path: String = DEFAULT_PATH) -> bool:
	var text: String = FileAccess.get_file_as_string(path)
	if text.is_empty():
		push_error("PlotCatalog: Datei fehlt oder ist leer: %s" % path)
		return false
	return load_text(text)


## Lädt die Regeln aus JSON-Text (für Tests ohne Datei).
func load_text(text: String) -> bool:
	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary:
		push_error("PlotCatalog: ungültiges JSON")
		return false
	var d := parsed as Dictionary
	var lo: int = int(d.get("min_cells", 0))
	var hi: int = int(d.get("max_cells", 0))
	if lo < 1 or hi < lo:
		push_error("PlotCatalog: min_cells/max_cells fehlen oder passen nicht zusammen")
		return false
	min_cells = lo
	max_cells = hi
	return true


## true, wenn beide Seiten des Rechtecks zwischen min_cells und max_cells liegen.
func size_ok(rect: Rect2i) -> bool:
	return rect.size.x >= min_cells and rect.size.y >= min_cells \
			and rect.size.x <= max_cells and rect.size.y <= max_cells
