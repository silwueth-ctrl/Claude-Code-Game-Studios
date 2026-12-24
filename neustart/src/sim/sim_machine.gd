## Simulation einer Maschine mit einem Rezept: nimmt Zutaten aus dem Eingangspuffer,
## arbeitet eine feste Zeit und legt das Ergebnis in den Ausgangspuffer.
class_name SimMachine
extends RefCounted

const STATE_WORKING: String = "arbeitet"
const STATE_WAITING: String = "wartet"
const STATE_BLOCKED: String = "Ausgang voll"

## Produkt-id -> Stück pro Durchgang
var recipe_in: Dictionary
var recipe_out: Dictionary
var seconds: float
var capacity: int
## Produkt-id -> Stück im Puffer
var in_buffer: Dictionary = {}
var out_buffer: Dictionary = {}
## Fertige Durchgänge insgesamt.
var cycles_done: int = 0
var _working: bool = false
var _progress: float = 0.0


func _init(rin: Dictionary, rout: Dictionary, secs: float, buffer_size: int) -> void:
	recipe_in = rin
	recipe_out = rout
	seconds = maxf(secs, 0.01)
	capacity = buffer_size
	for id: String in recipe_in:
		in_buffer[id] = 0
	for id: String in recipe_out:
		out_buffer[id] = 0


## Lässt die Zeit um dt Sekunden laufen.
func tick(dt: float) -> void:
	if not _working:
		_try_start()
		if not _working:
			return
	_progress += dt
	if _progress >= seconds and _has_out_space():
		for id: String in recipe_out:
			out_buffer[id] += int(recipe_out[id])
		cycles_done += 1
		# Die Zeit, die über das Ende hinaus gelaufen ist, zählt für den nächsten Durchgang.
		# Sonst verliert jeder Durchgang bis zu einen Bildschirm-Frame, und der Ofen
		# schafft nur 14.9 statt 15 pro Minute.
		var leftover: float = _progress - seconds
		_working = false
		_progress = 0.0
		_try_start()  # direkt weiter, falls genug da ist
		if _working:
			_progress = leftover


## Nimmt ein Stück an, wenn es eine Zutat ist und im Puffer Platz hat.
func accept(product_id: String) -> bool:
	if not in_buffer.has(product_id) or in_buffer[product_id] >= capacity:
		return false
	in_buffer[product_id] += 1
	return true


## Gibt ein fertiges Stück ab. Gibt false zurück, wenn keins da ist.
func take_output(product_id: String) -> bool:
	if int(out_buffer.get(product_id, 0)) <= 0:
		return false
	out_buffer[product_id] -= 1
	return true


## Aktueller Zustand für die Anzeige.
func state() -> String:
	if _working:
		return STATE_BLOCKED if _progress >= seconds else STATE_WORKING
	return STATE_WAITING


## Welche Zutat fehlt (für "wartet auf ..."), oder "" wenn alles da ist.
func missing_input() -> String:
	for id: String in recipe_in:
		if in_buffer[id] < int(recipe_in[id]):
			return id
	return ""


## Fortschritt des laufenden Durchgangs von 0 bis 1.
func progress_ratio() -> float:
	return clampf(_progress / seconds, 0.0, 1.0) if _working else 0.0


## Soll-Ausstoss pro Minute für ein Produkt, wenn die Maschine nie warten muss.
func target_per_min(product_id: String) -> float:
	return float(recipe_out.get(product_id, 0)) * 60.0 / seconds


## Zustand für den Spielstand.
func get_state() -> Dictionary:
	return {"in": in_buffer.duplicate(), "out": out_buffer.duplicate(), "cycles": cycles_done,
			"working": _working, "progress": _progress}


## Stellt den Zustand aus dem Spielstand wieder her. Nur Produkte aus dem Rezept werden übernommen.
func set_state(d: Dictionary) -> void:
	for key: String in ["in", "out"]:
		var buf: Dictionary = in_buffer if key == "in" else out_buffer
		var saved: Variant = d.get(key)
		if saved is Dictionary:
			for id: String in buf:
				buf[id] = clampi(int(saved.get(id, buf[id])), 0, capacity)
	cycles_done = maxi(int(d.get("cycles", cycles_done)), 0)
	_working = bool(d.get("working", _working))
	_progress = clampf(float(d.get("progress", _progress)), 0.0, seconds) if _working else 0.0


func _try_start() -> void:
	for id: String in recipe_in:
		if in_buffer[id] < int(recipe_in[id]):
			return
	for id: String in recipe_in:
		in_buffer[id] -= int(recipe_in[id])
	_working = true
	_progress = 0.0


func _has_out_space() -> bool:
	for id: String in recipe_out:
		if out_buffer[id] + int(recipe_out[id]) > capacity:
			return false
	return true
