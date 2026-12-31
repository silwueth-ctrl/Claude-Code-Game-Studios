## Gekoppelte Docks zwischen zwei Fabriken (Konzept Phase 0: "vereinfachte Kopplung"):
## Ein Versand-Dock nimmt Ware vom Band an und gibt sie sofort an sein Empfangs-Dock weiter,
## das sie in der Nachbarfabrik wieder aufs Band legt. Kein Fahrzeug, kein Weg.
class_name SimLink
extends RefCounted

const STATE_UNLINKED: String = "nicht verbunden"
const STATE_FULL: String = "Partner voll"
const STATE_OK: String = "verbunden"

var is_sender: bool
var capacity: int
## Gegenstück (Versand <-> Empfang) oder null.
var partner: SimLink
## Empfang: Ware, die auf das Band wartet (älteste zuerst).
var queue: Array[String] = []
## Versand: insgesamt weitergegebene Stück.
var sent: int = 0


func _init(sender: bool, buffer_size: int) -> void:
	is_sender = sender
	capacity = maxi(buffer_size, 1)


func tick(_dt: float) -> void:
	pass


## Versand: nimmt ein Stück an, wenn der Partner Platz hat, und reicht es durch.
func accept(product_id: String) -> bool:
	if not is_sender or partner == null or partner.queue.size() >= partner.capacity:
		return false
	partner.queue.append(product_id)
	sent += 1
	return true


## Empfang: Ware, die bereit fürs Band ist, oder "".
func ready_product() -> String:
	return queue[0] if not is_sender and not queue.is_empty() else ""


## Empfang: gibt ein Stück ans Band ab.
func take_output(product_id: String) -> bool:
	if is_sender or queue.is_empty() or queue[0] != product_id:
		return false
	queue.pop_front()
	return true


func state() -> String:
	if partner == null:
		return STATE_UNLINKED
	if is_sender and partner.queue.size() >= partner.capacity:
		return STATE_FULL
	return STATE_OK


func get_state() -> Dictionary:
	return {"queue": queue.duplicate(), "sent": sent}


func set_state(d: Dictionary) -> void:
	sent = maxi(int(d.get("sent", sent)), 0)
	queue.clear()
	var q: Variant = d.get("queue")
	if q is Array:
		for p: Variant in q:
			if queue.size() < capacity:
				queue.append(str(p))
