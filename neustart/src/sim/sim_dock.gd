## Simulation eines Docks. Ein Eingangs-Dock liefert mit fester Rate eine Ware in seinen Puffer,
## bis der Puffer voll ist. Ein Ausgangs-Dock nimmt Ware an und zählt sie.
class_name SimDock
extends RefCounted

var is_input: bool
var product_id: String
var rate_per_min: float
var capacity: int
## Stück im Puffer (Eingang: bereit zum Abholen).
var buffer: int = 0
## Ausgang: insgesamt angenommene Stück.
var delivered: int = 0
var _progress: float = 0.0
## Test-Quelle (/spawnbox): Ware und Rate gehören zum einzelnen Gebäude und kommen in den Spielstand.
var custom: bool = false


func _init(input: bool, product: String, rate: float, buffer_size: int) -> void:
	is_input = input
	product_id = product
	rate_per_min = rate
	capacity = buffer_size


## Lässt die Zeit um dt Sekunden laufen.
func tick(dt: float) -> void:
	if not is_input or rate_per_min <= 0.0:
		return
	if buffer >= capacity:
		_progress = 0.0  # voller Puffer: Lieferung stockt, kein Vorrat sammelt sich an
		return
	_progress += dt * rate_per_min / 60.0
	while _progress >= 1.0 and buffer < capacity:
		_progress -= 1.0
		buffer += 1


## Nimmt ein Stück aus dem Puffer (für Bänder ab Schritt 5). Gibt false zurück, wenn leer.
func take_one() -> bool:
	if buffer <= 0:
		return false
	buffer -= 1
	return true


## Zustand für den Spielstand.
func get_state() -> Dictionary:
	var d: Dictionary = {"buffer": buffer, "delivered": delivered, "progress": _progress}
	if custom:
		d["product"] = product_id
		d["rate"] = rate_per_min
	return d


## Stellt den Zustand aus dem Spielstand wieder her (fehlende Werte bleiben, wie sie sind).
func set_state(d: Dictionary) -> void:
	if d.has("product"):
		custom = true
		product_id = str(d["product"])
		rate_per_min = maxf(float(d.get("rate", rate_per_min)), 0.0)
	buffer = clampi(int(d.get("buffer", buffer)), 0, capacity)
	delivered = maxi(int(d.get("delivered", delivered)), 0)
	_progress = clampf(float(d.get("progress", _progress)), 0.0, 1.0)


## Ausgang: nimmt ein Stück an. Gibt false zurück, wenn es kein Ausgang ist.
func accept_one() -> bool:
	if is_input:
		return false
	delivered += 1
	return true
