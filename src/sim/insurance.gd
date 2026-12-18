class_name Insurance
extends RefCounted
## Phase 2: insurance policies of the [CapitalMarket]. Three kinds of accident
## (fire, supply chain, storm) hit what the company owns from time to time. A
## policy costs a small premium per minute on the value it covers and pays the
## damage minus a deductible. Without a policy the company pays the whole damage.
## Damage is a few percent of the covered value, never the whole company, so an
## accident hurts but never ends the game. Numbers come from region.json
## "capital"."insurance" (placeholders). Same seed, same accidents.
## Booked under "praemie" (premium), "schaden" (damage) and "versicherung" (payout).

signal incident(text: String)   ## an accident happened (for the toast)

var cfg: Dictionary
var policies: Dictionary = {}   ## type id -> true while a policy runs
var log: Array[Dictionary] = [] ## newest first: {t, id, name, damage, paid}
var total_damage := 0.0
var total_paid := 0.0
var total_premium := 0.0
var _rng := RandomNumberGenerator.new()
var _values: Dictionary = {}    ## type id -> covered value, refreshed every step


func _init(insurance_cfg: Dictionary, seed_value: int) -> void:
	cfg = insurance_cfg
	_rng.seed = seed_value


## The kinds of accident, as set in the config.
func types() -> Array:
	return cfg.get("types", [])


func type_by_id(id: String) -> Dictionary:
	for t: Dictionary in types():
		if String(t.get("id", "")) == id:
			return t
	return {}


## Value of what accident [param t] can hit, from [param assets] (see [method WorldSim.asset_values]).
func covered_value(t: Dictionary, assets: Dictionary) -> float:
	var v := 0.0
	for k in t.get("covers", []):
		v += float(assets.get(String(k), 0.0))
	return v


## Value of the last step, for the window (only changes while the game runs).
func value_of(id: String) -> float:
	return float(_values.get(id, 0.0))


func is_insured(id: String) -> bool:
	return bool(policies.get(id, false))


## Premium per minute of [param id] on its current value.
func premium_per_min(id: String) -> float:
	return value_of(id) * float(type_by_id(id).get("rate_per_min", 0.0006))


## Premium of all running policies per minute.
func premiums_per_min() -> float:
	var v := 0.0
	for id: String in policies:
		if is_insured(id):
			v += premium_per_min(id)
	return v


## Average damage per minute without a policy (what the window shows as risk).
func expected_damage_per_min(id: String) -> float:
	var t := type_by_id(id)
	var mean := maxf(1.0, float(t.get("mean_interval_min", 90.0)))
	return value_of(id) * 0.5 * (float(t.get("dmg_min", 0.03)) + float(t.get("dmg_max", 0.08))) / mean


## Takes out the policy [param id]. Returns "" or the reason it is refused.
func subscribe(w: WorldSim, id: String) -> String:
	var t := type_by_id(id)
	if t.is_empty():
		return "Police nicht gefunden"
	if is_insured(id):
		return "Die Police läuft schon"
	refresh(w)
	if value_of(id) <= 0.0:
		return "Es gibt noch nichts, was sie versichern würde"
	policies[id] = true
	return ""


func cancel(id: String) -> String:
	if not is_insured(id):
		return "Keine Police"
	policies.erase(id)
	return ""


## Recomputes the covered values from the world.
func refresh(w: WorldSim) -> void:
	var assets := w.asset_values()
	for t: Dictionary in types():
		_values[String(t["id"])] = covered_value(t, assets)


## One second of insurance business: premiums, then maybe an accident per kind.
func step(w: WorldSim, dt: float) -> void:
	refresh(w)
	var f := dt / 60.0
	var premium := premiums_per_min() * f
	if premium > 0.0:
		total_premium += premium
		if not w.infinite_money:
			w.set_money(w.money - premium)
		if w.economy != null:
			w.economy.book("praemie", -premium, w.time)
	if w.time < float(cfg.get("grace_min", 10.0)) * 60.0:
		return   # a quiet start: nothing happens in the first minutes
	for t: Dictionary in types():
		var id := String(t["id"])
		var value := value_of(id)
		if value <= 0.0:
			continue
		var p := f / maxf(1.0, float(t.get("mean_interval_min", 90.0)))
		if _rng.randf() < p:
			_happen(w, t, value)


## Triggers one accident of kind [param t] on [param value] (also used by tests).
func _happen(w: WorldSim, t: Dictionary, value: float) -> void:
	var id := String(t["id"])
	var damage := value * _rng.randf_range(float(t.get("dmg_min", 0.03)), float(t.get("dmg_max", 0.08)))
	damage = minf(damage, float(cfg.get("max_damage", 150000.0)))
	damage = snappedf(damage, 1.0)
	var paid := 0.0
	if is_insured(id):
		paid = snappedf(damage * (1.0 - float(t.get("deductible", 0.1))), 1.0)
	total_damage += damage
	total_paid += paid
	if not w.infinite_money:
		w.set_money(w.money - damage + paid)
	if w.economy != null:
		w.economy.book("schaden", -damage, w.time)
		if paid > 0.0:
			w.economy.book("versicherung", paid, w.time)
	log.push_front({"t": w.time, "id": id, "name": String(t.get("incident", "Schaden")), "damage": damage, "paid": paid})
	if log.size() > int(cfg.get("log_size", 12)):
		log.resize(int(cfg.get("log_size", 12)))
	var msg := "%s: Schaden %s" % [t.get("incident", "Schaden"), WorldSim.format_money(damage)]
	msg += ", Versicherung zahlt %s" % WorldSim.format_money(paid) if paid > 0.0 else ", nicht versichert"
	incident.emit(msg)


# --- save ----------------------------------------------------------------------

func to_dict() -> Dictionary:
	return {"policies": policies.duplicate(), "log": log.duplicate(true), "damage": total_damage, "paid": total_paid,
		"premium": total_premium, "rng_state": str(_rng.state)}


func from_dict(d: Dictionary) -> void:
	policies = d.get("policies", {}).duplicate()
	log.clear()
	for e: Dictionary in d.get("log", []):
		log.append({"t": float(e.get("t", 0.0)), "id": String(e.get("id", "")), "name": String(e.get("name", "")),
			"damage": float(e.get("damage", 0.0)), "paid": float(e.get("paid", 0.0))})
	total_damage = float(d.get("damage", 0.0))
	total_paid = float(d.get("paid", 0.0))
	total_premium = float(d.get("premium", 0.0))
	if d.has("rng_state"):
		_rng.state = int(String(d["rng_state"]))
