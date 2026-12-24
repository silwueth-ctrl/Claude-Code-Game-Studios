## Simulation eines Entpackers: nimmt volle Paletten an, packt eine nach der anderen aus
## und gibt den Inhalt Stück für Stück aufs Band. Die leere Palette verschwindet (vorerst).
class_name SimUnpacker
extends RefCounted

const STATE_WORKING: String = "packt aus"
const STATE_WAITING: String = "wartet auf Palette"
const STATE_BLOCKED: String = "gibt aus"

## Paletten-id -> {"of": Inhalt, "count": Stück}
var contents: Dictionary
var seconds: float
## Wie viele Paletten im Eingang warten dürfen.
var capacity: int
## Wartende Paletten (Paletten-ids) in Ankunftsreihenfolge.
var queue: Array[String] = []
## Ausgepackte Ware, die aufs Band will.
var out_product: String = ""
var out_count: int = 0
## Fertig ausgepackte Paletten und Stück insgesamt (für die Ist-Messung).
var pallets_done: int = 0
var items_done: int = 0
var _current: String = ""
var _progress: float = 0.0


func _init(pallet_contents: Dictionary, secs: float, buffer_size: int) -> void:
	contents = pallet_contents
	seconds = maxf(secs, 0.01)
	capacity = maxi(buffer_size, 1)


## Nimmt eine volle Palette an, wenn sie bekannt ist und im Eingang Platz hat.
func accept(product_id: String) -> bool:
	if not contents.has(product_id) or queue.size() >= capacity:
		return false
	queue.append(product_id)
	return true


## Lässt die Zeit um dt Sekunden laufen. Die nächste Palette wird erst geöffnet,
## wenn die vorige ganz aufs Band gegangen ist.
func tick(dt: float) -> void:
	if _current.is_empty():
		if out_count > 0 or queue.is_empty():
			return
		_current = queue.pop_front()
		_progress = 0.0
	_progress += dt
	if _progress >= seconds:
		var c: Dictionary = contents[_current]
		out_product = str(c["of"])
		out_count = int(c["count"])
		pallets_done += 1
		_current = ""
		_progress = 0.0


## Palette, die gerade ausgepackt wird, oder "".
func current_pallet() -> String:
	return _current


## Ware, die bereit fürs Band ist, oder "".
func ready_product() -> String:
	return out_product if out_count > 0 else ""


## Gibt ein ausgepacktes Stück ab. Gibt false zurück, wenn keins da ist.
func take_output(product_id: String) -> bool:
	if out_count <= 0 or product_id != out_product:
		return false
	out_count -= 1
	items_done += 1
	return true


## Zustand in Worten für die Anzeige.
func state() -> String:
	if not _current.is_empty():
		return STATE_WORKING
	if out_count > 0:
		return STATE_BLOCKED
	return STATE_WAITING


## Fortschritt der offenen Palette von 0 bis 1.
func progress_ratio() -> float:
	return clampf(_progress / seconds, 0.0, 1.0) if not _current.is_empty() else 0.0


## Soll: Stück pro Minute, wenn immer eine Palette da ist (Stück pro Palette / Zeit pro Palette).
## Nimmt die grösste Palette, die er kennt.
func target_per_min() -> float:
	var most: int = 0
	for id: String in contents:
		most = maxi(most, int(contents[id]["count"]))
	return float(most) * 60.0 / seconds


## Zustand für den Spielstand.
func get_state() -> Dictionary:
	return {"queue": queue.duplicate(), "current": _current, "progress": _progress,
			"out_product": out_product, "out_count": out_count,
			"pallets": pallets_done, "items": items_done}


## Stellt den Zustand aus dem Spielstand wieder her. Unbekannte Paletten werden verworfen.
func set_state(d: Dictionary) -> void:
	queue.clear()
	var q: Variant = d.get("queue")
	if q is Array:
		for p: Variant in q:
			if contents.has(str(p)) and queue.size() < capacity:
				queue.append(str(p))
	_current = str(d.get("current", ""))
	if not contents.has(_current):
		_current = ""
	_progress = clampf(float(d.get("progress", 0.0)), 0.0, seconds) if not _current.is_empty() else 0.0
	out_product = str(d.get("out_product", ""))
	out_count = maxi(int(d.get("out_count", 0)), 0) if not out_product.is_empty() else 0
	pallets_done = maxi(int(d.get("pallets", 0)), 0)
	items_done = maxi(int(d.get("items", 0)), 0)
