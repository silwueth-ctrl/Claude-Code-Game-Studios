class_name ScoutFleet
extends RefCounted
## Phase 2: scouts. Deposits are unknown until a scout flies past. A scout is
## bought once (it is a small drone/plane: it flies in a straight line over
## any terrain), is sent by hand to a parcel, reveals every deposit within
## its search radius on the way, then returns to the first town and waits.
## Each mission costs a fixed fee. Pure data, no nodes.
##   scout: {"id", "name", "pos": Vector2 (parcels), "home": Vector2, "target": Vector2 (parcels),
##           "state": "bereit" | "hin" | "zurueck", "found": int (deposits found so far)}

signal deposit_found(parcel: Vector2i)

const STATES := {"bereit": "wartet in der Stadt", "hin": "fliegt zum Ziel", "zurueck": "fliegt zurück"}

var world: WorldSim:
	get:
		return _wr.get_ref() as WorldSim
var _wr: WeakRef
var cfg: Dictionary            ## region.json "scout"
var scouts: Array[Dictionary] = []
var _next_id := 1


func _init(w: WorldSim, scout_cfg: Dictionary) -> void:
	_wr = weakref(w)
	cfg = scout_cfg


## False when the data has no "scout" entry (then every deposit is known from the start).
func enabled() -> bool:
	return not cfg.is_empty()


func cost() -> float:
	return float(cfg.get("cost", 20000.0))


func mission_cost() -> float:
	return float(cfg.get("mission_cost", 1500.0))


func radius() -> float:
	return float(cfg.get("reveal_radius_parcels", 1.5))


func max_scouts() -> int:
	return int(cfg.get("max_scouts", 4))


## Flying speed in parcels per second.
func speed() -> float:
	var parcel_m := float(world.region.parcel_cells) * VisualFactory.CELL
	return float(cfg.get("speed_kmh", 120.0)) / 3.6 / parcel_m


func count() -> int:
	return scouts.size()


func by_id(id: int) -> Dictionary:
	for s in scouts:
		if int(s["id"]) == id:
			return s
	return {}


func _home() -> Vector2:
	return world.region.city_center(0)


## Buys a scout. Returns "" or an error.
func buy() -> String:
	if not enabled():
		return "Es gibt keine Scouts"
	if scouts.size() >= max_scouts():
		return "Höchstens %d Scouts" % max_scouts()
	if not world.can_pay(cost()):
		return "Nicht genug Geld (%s benötigt)" % WorldSim.format_money(cost())
	world.pay(cost(), "bau")
	var h := _home()
	scouts.append({"id": _next_id, "name": "Scout %d" % _next_id, "pos": h, "home": h, "target": h, "state": "bereit", "found": 0})
	_next_id += 1
	return ""


## Sells scout [param id] (half its price back).
func dismiss(id: int) -> String:
	var s := by_id(id)
	if s.is_empty():
		return "Diesen Scout gibt es nicht"
	scouts.erase(s)
	world.pay(-cost() * 0.5, "bau")
	return ""


## First scout that waits at home (or flies back), or {}.
func free_scout() -> Dictionary:
	for s in scouts:
		if String(s["state"]) == "bereit":
			return s
	for s in scouts:
		if String(s["state"]) == "zurueck":
			return s
	return {}


## Why a scout cannot be sent to parcel [param p], or "".
func send_error(p: Vector2i) -> String:
	if not world.region.in_bounds(p):
		return "Ausserhalb der Karte"
	if scouts.is_empty():
		return "Erst einen Scout kaufen"
	if free_scout().is_empty():
		return "Alle Scouts sind unterwegs"
	if not world.can_pay(mission_cost()):
		return "Nicht genug Geld (%s pro Einsatz)" % WorldSim.format_money(mission_cost())
	return ""


## Sends a free scout to the middle of parcel [param p] ([param scout_id] < 0: the first free one).
## Returns "" or an error.
func send(p: Vector2i, scout_id: int = -1) -> String:
	var e := send_error(p)
	if not e.is_empty():
		return e
	var s := by_id(scout_id) if scout_id >= 0 else free_scout()
	if s.is_empty() or String(s["state"]) == "hin":
		return "Dieser Scout ist unterwegs"
	world.pay(mission_cost(), "bau")
	s["target"] = Vector2(p) + Vector2(0.5, 0.5)
	s["state"] = "hin"
	return ""


## Moves the scouts for [param dt] game seconds and reveals deposits on the way.
func step(dt: float) -> void:
	for s in scouts:
		var state := String(s["state"])
		if state == "bereit":
			continue
		var goal: Vector2 = s["target"] if state == "hin" else s["home"]
		var pos: Vector2 = s["pos"]
		var left := speed() * dt
		var d := pos.distance_to(goal)
		# Small steps so a fast scout does not jump over a deposit.
		while left > 0.0:
			var stepl := minf(left, 0.25)
			if d <= stepl:
				pos = goal
				left = 0.0
			else:
				pos += (goal - pos) / d * stepl
				left -= stepl
			d = pos.distance_to(goal)
			for q in world.region.reveal_around(pos, radius()):
				s["found"] = int(s["found"]) + 1
				deposit_found.emit(q)
		s["pos"] = pos
		if pos.distance_to(goal) < 0.001:
			s["state"] = "zurueck" if state == "hin" else "bereit"


## Running costs per minute: {"lohn", "unterhalt"} of all scouts.
func running_costs() -> Dictionary:
	var n := float(scouts.size())
	var wage := float(world.economy.cfg.get("wage_per_worker_min", 6.0)) if world.economy != null else 6.0
	return {"lohn": n * float(cfg.get("workers", 1)) * wage, "unterhalt": n * float(cfg.get("upkeep_per_min", 6.0))}


func to_list() -> Array:
	var out := []
	for s in scouts:
		var pos: Vector2 = s["pos"]
		var t: Vector2 = s["target"]
		out.append({"id": s["id"], "name": s["name"], "pos": [pos.x, pos.y], "target": [t.x, t.y], "state": s["state"], "found": s["found"]})
	return out


func from_list(list: Array) -> void:
	scouts.clear()
	var h := _home()
	for e: Dictionary in list:
		var pos: Array = e.get("pos", [h.x, h.y])
		var t: Array = e.get("target", [h.x, h.y])
		var id := int(e.get("id", _next_id))
		scouts.append({"id": id, "name": String(e.get("name", "Scout %d" % id)), "pos": Vector2(float(pos[0]), float(pos[1])), "home": h,
			"target": Vector2(float(t[0]), float(t[1])), "state": String(e.get("state", "bereit")), "found": int(e.get("found", 0))})
		_next_id = maxi(_next_id, id + 1)
