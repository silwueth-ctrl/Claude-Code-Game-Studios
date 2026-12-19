class_name Economy
extends RefCounted
## Phase 1: the real account. Books every income and expense by category,
## works out the running costs of a factory (wages from its workers,
## upkeep of the hall and everything built in it) and the interest on
## debt. Numbers come from region.json ("economy", "factory").

## Display names of the booking categories, in the order the finance panel shows them.
const CATEGORIES := {
	"stadt": "Verkauf Stadt",
	"haendler": "Verkauf Händler",
	"strom_verkauf": "Verkauf Strom",
	"lohn": "Löhne",
	"unterhalt": "Unterhalt",
	"zinsen": "Schuldzinsen",
	"kreditzins": "Kreditzinsen",
	"anlage": "Erträge Anleihen und Aktien",
	"gebuehr": "Handelsgebühren",
	"dividende_aus": "Dividenden an Aktionäre",
	"praemie": "Versicherungsprämien",
	"schaden": "Schäden",
	"versicherung": "Versicherungsleistung",
	"strom": "Stromzukauf",
	"bau": "Bauen",
	"land": "Landkauf",
}

var cfg: Dictionary          ## region.json "economy"
var factory_cfg: Dictionary  ## region.json "factory"
var _region_cfg: Dictionary
var reg: DataRegistry
var totals: Dictionary = {}  ## category -> signed sum (income +, expense -)
var _meters: Dictionary = {} ## category -> RateMeter of signed amounts
var _window := 60.0


func _init(registry: DataRegistry, region_cfg: Dictionary) -> void:
	reg = registry
	cfg = region_cfg.get("economy", {})
	factory_cfg = region_cfg.get("factory", {})
	_region_cfg = region_cfg


## Books [param amount] (positive = income, negative = expense) at game time [param now].
func book(category: String, amount: float, now: float) -> void:
	totals[category] = float(totals.get(category, 0.0)) + amount
	if not _meters.has(category):
		_meters[category] = RateMeter.new(_window, now)
	(_meters[category] as RateMeter).add(now, amount)


## Signed amount per minute of [param category] over the last minute.
func per_minute(category: String, now: float) -> float:
	var m: RateMeter = _meters.get(category)
	return m.per_minute(now) if m != null else 0.0


## Workers one machine needs (field "workers", else by its cells).
func machine_workers(def_id: String) -> int:
	var def := reg.get_def(def_id)
	if def.has("workers"):
		return int(def["workers"])
	var s: Array = def.get("size", [1, 1])
	var n := roundi(float(int(s[0]) * int(s[1])) * float(cfg.get("workers_per_cell", 0.5)))
	return maxi(int(cfg.get("workers_min", 1)), n)


## All workers of [param plot] (every floor).
func plot_workers(plot: FactoryPlot) -> int:
	var n := 0
	for f: FactorySim in plot.floors:
		for m: SimMachine in f.machines.values():
			n += machine_workers(m.def_id)
	return n


## Wages of [param plot] per minute.
func plot_wages(plot: FactoryPlot) -> float:
	return plot_workers(plot) * float(cfg.get("wage_per_worker_min", 6.0))


## Upkeep of [param plot] per minute: the hall plus a share of the price of
## everything built inside (machines, docks, belts, racks ...).
func plot_upkeep(plot: FactoryPlot) -> float:
	var rate := float(cfg.get("upkeep_rate_per_min", 0.002))
	var hall := float(factory_cfg.get(plot.size_id, {}).get("upkeep_per_min", 0.0))
	return hall + plot_value(plot) * rate


## Purchase value of everything built inside [param plot] (not the hall).
func plot_value(plot: FactoryPlot) -> float:
	var value := 0.0
	for f: FactorySim in plot.floors:
		for m: SimMachine in f.machines.values():
			value += _cost(m.def_id)
		for d: SimDock in f.docks.values():
			if not d.vertical and not d.is_spawnbox:
				value += _cost(d.def_id)
		for cv: SimConverter in f.converters.values():
			value += _cost(cv.def_id)
		for r: SimRack in f.racks.values():
			value += _cost(r.def_id)
		value += f.belts.size() * _cost("foerderband")
		value += f.crossings.size() * _cost("bandkreuzung")
		value += f.pipes.size() * _cost("rohrleitung")
		value += f.tracks.size() * _cost("staplerweg")
	return value


## Running costs of [param plot] per minute while it runs (wages + upkeep).
func plot_costs(plot: FactoryPlot) -> float:
	return plot_wages(plot) + plot_upkeep(plot)


func _cost(def_id: String) -> float:
	return float(reg.get_def(def_id).get("cost", 0.0))


## Wages of one Förderanlage per minute.
func mine_wages() -> float:
	return float(_region_cfg.get("mine", {}).get("workers", 6)) * float(cfg.get("wage_per_worker_min", 6.0))


## Interest per minute on a negative balance [param money].
func interest(money: float) -> float:
	return -money * float(cfg.get("debt_interest_per_min", 0.0005)) if money < 0.0 else 0.0


## Price of a factory hall of [param size_id] on the map.
func hall_cost(size_id: String) -> float:
	return float(factory_cfg.get(size_id, {}).get("cost", 0.0))


## Parcels a factory of [param size_id] needs across (1 or 2).
func hall_span(size_id: String) -> int:
	return int(factory_cfg.get(size_id, {}).get("parcels", 1))


func to_dict() -> Dictionary:
	return {"totals": totals.duplicate()}


func from_dict(d: Dictionary) -> void:
	totals = d.get("totals", {}).duplicate()
	_meters.clear()
