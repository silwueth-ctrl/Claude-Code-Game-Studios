## Simulation eines Palettierers: sammelt gleiche Ware, bis eine Palette voll ist,
## packt sie in einer festen Zeit ein und gibt die volle Palette aufs Band.
## Leere Paletten hat er vorerst unbegrenzt.
class_name SimPalletizer
extends RefCounted

const STATE_WORKING: String = "packt ein"
const STATE_WAITING: String = "sammelt"
const STATE_BLOCKED: String = "Ausgang voll"

## Ware -> {"pallet": Paletten-id, "count": Stück pro Palette}
var targets: Dictionary
var seconds: float
## Wie viele fertige Paletten im Ausgang warten dürfen.
var capacity: int
## Ware, die gerade gesammelt wird ("" = noch keine).
var current: String = ""
var collected: int = 0
## Fertige Paletten, die aufs Band wollen.
var out: Array[String] = []
## Fertige Paletten insgesamt (für die Ist-Messung).
var pallets_done: int = 0
var _working: bool = false
var _progress: float = 0.0


func _init(pallet_targets: Dictionary, secs: float, buffer_size: int) -> void:
	targets = pallet_targets
	seconds = maxf(secs, 0.01)
	capacity = maxi(buffer_size, 1)


## Nimmt ein Stück an, wenn es sich palettieren lässt, zur angefangenen Palette passt
## und die Palette noch nicht voll ist.
func accept(product_id: String) -> bool:
	if not targets.has(product_id) or _working:
		return false
	if not current.is_empty() and current != product_id:
		return false
	if collected >= int(targets[product_id]["count"]):
		return false
	current = product_id
	collected += 1
	return true


## Lässt die Zeit um dt Sekunden laufen.
func tick(dt: float) -> void:
	if not _working:
		if current.is_empty() or collected < int(targets[current]["count"]):
			return
		_working = true
		_progress = 0.0
	_progress += dt
	if _progress >= seconds and out.size() < capacity:
		out.append(str(targets[current]["pallet"]))
		pallets_done += 1
		current = ""
		collected = 0
		_working = false
		_progress = 0.0


## Fertige Palette, die bereit fürs Band ist, oder "".
func ready_product() -> String:
	return out[0] if not out.is_empty() else ""


## Gibt eine fertige Palette ab. Gibt false zurück, wenn keine da ist.
func take_output(product_id: String) -> bool:
	if out.is_empty() or out[0] != product_id:
		return false
	out.pop_front()
	return true


## Zustand in Worten für die Anzeige.
func state() -> String:
	if _working:
		return STATE_BLOCKED if _progress >= seconds else STATE_WORKING
	return STATE_WAITING


## Fortschritt des Einpackens von 0 bis 1.
func progress_ratio() -> float:
	return clampf(_progress / seconds, 0.0, 1.0) if _working else 0.0


## Stück pro Palette der gerade gesammelten Ware (0, wenn noch nichts gesammelt wird).
func needed() -> int:
	return int(targets[current]["count"]) if targets.has(current) else 0


## Soll: Paletten pro Minute, wenn die Ware nie fehlt.
func target_per_min() -> float:
	return 60.0 / seconds


## Zustand für den Spielstand.
func get_state() -> Dictionary:
	return {"current": current, "collected": collected, "out": out.duplicate(),
			"working": _working, "progress": _progress, "pallets": pallets_done}


## Stellt den Zustand aus dem Spielstand wieder her. Unbekannte Ware wird verworfen.
func set_state(d: Dictionary) -> void:
	current = str(d.get("current", ""))
	if not targets.has(current):
		current = ""
	collected = clampi(int(d.get("collected", 0)), 0, needed()) if not current.is_empty() else 0
	out.clear()
	var o: Variant = d.get("out")
	if o is Array:
		for p: Variant in o:
			if out.size() < capacity:
				out.append(str(p))
	_working = bool(d.get("working", false)) and not current.is_empty() and collected >= needed()
	_progress = clampf(float(d.get("progress", 0.0)), 0.0, seconds) if _working else 0.0
	pallets_done = maxi(int(d.get("pallets", 0)), 0)
