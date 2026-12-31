## Palettenregal im Lager (Konzept "Palettenregale einzeln platzieren"): feste Zahl Plätze,
## beliebig gemischte Paletten. Nur Stapler stellen ein und holen ab, Bänder liefern nicht hinein.
class_name SimRack
extends RefCounted

const STATE_EMPTY: String = "leer"
const STATE_FULL: String = "voll"
const STATE_OK: String = "belegt"

var capacity: int
## Eingelagerte Paletten (ids), älteste zuerst.
var slots: Array[String] = []
## Plätze, für die schon ein Stapler unterwegs ist (damit zwei nicht denselben Platz wollen).
var reserved: int = 0


func _init(places: int) -> void:
	capacity = maxi(places, 1)


func tick(_dt: float) -> void:
	pass


func free_places() -> int:
	return capacity - slots.size() - reserved


func store(pallet_id: String) -> bool:
	if slots.size() >= capacity:
		return false
	slots.append(pallet_id)
	return true


func take(pallet_id: String) -> bool:
	var i: int = slots.find(pallet_id)
	if i < 0:
		return false
	slots.remove_at(i)
	return true


func count(pallet_id: String) -> int:
	return slots.count(pallet_id)


func state() -> String:
	if slots.is_empty():
		return STATE_EMPTY
	return STATE_FULL if slots.size() >= capacity else STATE_OK


func get_state() -> Dictionary:
	return {"slots": slots.duplicate()}


func set_state(d: Dictionary) -> void:
	slots.clear()
	var s: Variant = d.get("slots")
	if s is Array:
		for p: Variant in s:
			if slots.size() < capacity:
				slots.append(str(p))
