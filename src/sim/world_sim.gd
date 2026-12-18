class_name WorldSim
extends RefCounted
## The game world: several factory plots, money, game speed and debug
## flags. Steps every plot with a fixed time step. Exit docks can be coupled
## to entry docks of other plots; goods then travel across directly.
## Two kinds: the Phase-0 test area (plots side by side, no running costs)
## and the Phase-1 region (see [method start_region]): a map of parcels
## that are bought, factories stand on own parcels, and wages, upkeep and
## interest run against the account ([Economy]).

signal plots_changed
signal money_changed(value: float)
signal links_changed
signal deposit_found(parcel: Vector2i)   ## a scout found a deposit (Phase 2)

var reg: DataRegistry
var plots: Array[FactoryPlot] = []
var money := 0.0
var trader_income := 0.0       ## total money from trader sales (this session)
var speed := 1
var paused := false
var freebuild := false
var infinite_money := false
var unlock_all := false
var show_debugstats := false
var show_bottlenecks := false
var _acc := 0.0
var _step: float
var _hist_interval: float
var _hist_max: int
var _hist_acc := 0.0
var _next_plot_id := 1
var blueprints := BlueprintStore.new("")  ## main replaces it with the file-backed store
var links: Array[Dictionary] = []   ## {"from": [plot_id, dock_id], "to": [plot_id, dock_id]}
var _travel_s: float
var _link_cap: int
var region: RegionMap = null   ## Phase 1 map; null in the test area
var economy: Economy = null    ## Phase 1 account; null in the test area
var fleet: TruckFleet = null   ## Phase 1 truck routes; null in the test area
var scouts: ScoutFleet = null  ## Phase 2 scouts that find deposits; null in the test area
var cities: Array[SimCity] = []   ## the towns of the region (index = city id); empty in the test area
var grid: PowerGrid = null     ## Phase 1 power network; null in the test area
var capital: CapitalMarket = null  ## Phase 2 loans, bonds and shares; null in the test area
var time := 0.0                ## game seconds since start (world clock)
var _cost_acc := 0.0
var stats := StatsHistory.new()   ## time series for the Verlauf pages and dashboards
var recorder: StatsRecorder       ## fills [member stats] every few seconds
var site_income: Dictionary = {}  ## site key ("f3", "mine:4_1") -> total money earned
var _site_meters: Dictionary = {} ## site key -> RateMeter of money earned
var problem_counts: Dictionary = {}  ## plot id -> open problems (set by the notification scan)


func _init(registry: DataRegistry) -> void:
	reg = registry
	money = float(reg.bal("start_money", "", 50000.0))
	_step = float(reg.bal("sim_step_s", "", 0.05))
	_hist_interval = float(reg.bal("history_interval_s", "", 2.0))
	_hist_max = int(reg.bal("history_samples", "", 60))
	_travel_s = float(reg.bal("dock_link", "travel_s", 8.0))
	_link_cap = int(reg.bal("dock_link", "buffer_items", 30))
	recorder = StatsRecorder.new(float(reg.bal("stats", "interval_s", 5.0)))


## Adds a plot of [param size_id] to the right of the existing ones, or at
## [param at] when given (the caller keeps plots from overlapping).
func add_plot(size_id: String, at := Vector2i(-1, -1)) -> FactoryPlot:
	var ps: Dictionary = reg.plot_sizes[size_id]
	var sz := Vector2i(int(ps["size"][0]), int(ps["size"][1]))
	var pos := at
	if pos.x < 0:
		pos = Vector2i(right_edge(), 0)
	var plot := FactoryPlot.new(_next_plot_id, "Fabrik %d" % _next_plot_id, size_id, pos, FactorySim.new(reg, sz))
	_next_plot_id += 1
	plots.append(plot)
	plots_changed.emit()
	return plot


## First free x cell right of all plots (with the usual gap).
func right_edge() -> int:
	var x := 0
	for p in plots:
		x = maxi(x, p.origin.x + p.sim.size.x + reg.plot_gap_cells)
	return x


## Removes every plot and coupling (before loading a save).
func reset() -> void:
	region = null
	economy = null
	fleet = null
	scouts = null
	cities.clear()
	grid = null
	time = 0.0
	stats = StatsHistory.new()
	recorder.reset()
	site_income.clear()
	_site_meters.clear()
	problem_counts.clear()
	plots.clear()
	links.clear()
	_next_plot_id = 1
	_acc = 0.0
	links_changed.emit()


## Adds a plot with a given id, name and place (loading a save).
func restore_plot(id: int, p_name: String, size_id: String, origin: Vector2i) -> FactoryPlot:
	var ps: Dictionary = reg.plot_sizes[size_id]
	var sz := Vector2i(int(ps["size"][0]), int(ps["size"][1]))
	var plot := FactoryPlot.new(id, p_name, size_id, origin, FactorySim.new(reg, sz))
	plots.append(plot)
	_next_plot_id = maxi(_next_plot_id, id + 1)
	return plot


func next_plot_id() -> int:
	return _next_plot_id


func set_next_plot_id(n: int) -> void:
	_next_plot_id = maxi(_next_plot_id, n)


func plot_by_id(id: int) -> FactoryPlot:
	for p in plots:
		if p.id == id:
			return p
	return null


func plot_at(world_cell: Vector2i) -> FactoryPlot:
	for p in plots:
		if p.contains_world_cell(world_cell):
			return p
	return null


## Build price of [param def_id], with the Skilltree discount of its category.
func cost_of(def_id: String) -> float:
	return float(reg.get_def(def_id).get("cost", 0.0)) * reg.skills.machine_mult(def_id, "cost")


## Builds on the current floor of [param plot]; checks money. Returns ""
## or an error text. Floor connections join this floor and the one above.
func build(plot: FactoryPlot, def_id: String, local: Vector2i, rotation: int) -> String:
	var vertical := reg.logistics_kind(def_id) == "vertical"
	var err := plot.vertical_error(def_id, local, plot.current_floor) if vertical else plot.sim.placement_error(def_id, local, rotation)
	if err.is_empty() and reg.docks.has(def_id) and plot.current_floor != 0:
		err = "Docks nur im Erdgeschoss"
	if not err.is_empty():
		return err
	var cost := cost_of(def_id)
	if not _free() and money < cost:
		return "Nicht genug Geld (%s benötigt)" % format_money(cost)
	if vertical:
		err = plot.place_vertical(def_id, local, plot.current_floor)
		if not err.is_empty():
			return err
	elif plot.sim.place(def_id, local, rotation) < 0:
		return "Platzieren fehlgeschlagen"
	_spend(cost, "bau")
	return ""


## Total revenue so far (sales to cities, traders and the grid); drives the Skilltree level.
func skill_revenue() -> float:
	if economy == null:
		return trader_income
	var sum := 0.0
	for cat: String in ["stadt", "haendler", "strom_verkauf"]:
		sum += maxf(float(economy.totals.get(cat, 0.0)), 0.0)
	return sum


func skill_level() -> int:
	return reg.skills.level_for(skill_revenue())


func skill_points_free() -> int:
	return reg.skills.points_free(skill_revenue())


## Buys the next rank of a skill circle. Returns "" or the reason it failed.
func buy_skill(node_id: String, stat: String) -> String:
	return reg.skills.buy(node_id, stat, skill_revenue())


## Unlocks a node of the Skilltree. Returns "" or the reason it failed.
func unlock_skill(node_id: String) -> String:
	return reg.skills.unlock(node_id, skill_revenue())


## Resets all skills for money. Returns "" or an error text.
func respec_skills() -> String:
	var cost := reg.skills.respec_cost()
	if reg.skills.spent_total <= 0:
		return "Nichts zurückzusetzen"
	if not _free() and money < cost:
		return "Nicht genug Geld (%s benötigt)" % format_money(cost)
	reg.skills.respec()
	_spend(cost, "bau")
	return ""


## Upgrades a machine one tier. Returns "" or an error text.
func upgrade(plot: FactoryPlot, machine_id: int) -> String:
	var m: SimMachine = plot.sim.machines.get(machine_id)
	if m == null:
		return "Keine Maschine"
	if not plot.edit_mode:
		return "Ausbauen nur im Edit-Modus (Tab)"
	var cost := reg.upgrade_cost(m.def_id, m.tier)
	if cost < 0.0:
		return "Schon auf höchster Stufe"
	if not _free() and money < cost:
		return "Nicht genug Geld (%s benötigt)" % format_money(cost)
	plot.sim.set_machine_tier(machine_id, m.tier + 1)
	_spend(cost, "bau")
	return ""


## Everything paid for a machine: base price plus its upgrades.
func invested(m: SimMachine) -> float:
	var total := cost_of(m.def_id)
	for t in m.tier:
		total += maxf(reg.upgrade_cost(m.def_id, t), 0.0)
	return total


## Demolishes at [param local]; refunds the full price (with upgrades).
## Returns the removed def id.
func demolish(plot: FactoryPlot, local: Vector2i) -> String:
	var v := plot.vertical_at(plot.current_floor, local)
	if not v.is_empty() and not plot.sim.pipes.has(local):
		var vid := plot.remove_vertical(v)
		_spend(-cost_of(vid) * float(reg.bal("refund_factor", "", 1.0)), "bau")
		return vid
	var m := plot.sim.machine_at(local)
	var refund := invested(m) if m != null else 0.0
	var dk := plot.sim.dock_at(local)
	if dk != null and plot.current_floor == 0 and not plot.sim.pipes.has(local):
		unlink_dock(plot, dk.id)
	var removed := plot.sim.remove_at(local)
	if m == null and not removed.is_empty():
		refund = cost_of(removed)
	if not removed.is_empty() and removed != FactorySim.SPAWNBOX_ID:
		_spend(-refund * float(reg.bal("refund_factor", "", 1.0)), "bau")
	return removed


## Price of one more floor on [param plot] ([param office]: furnished
## office floor, office_cost_factor of a production floor).
func floor_cost(plot: FactoryPlot, office: bool = false) -> float:
	var sz := plot.ground().size
	var c := float(reg.bal("floors", "cost_per_cell", 20.0)) * sz.x * sz.y
	return c * float(reg.bal("floors", "office_cost_factor", 0.6)) if office else c


## Adds a floor on top of [param plot]; [param office] adds the cosmetic
## office floor, already furnished. Returns "" or an error text.
func add_floor(plot: FactoryPlot, office: bool = false) -> String:
	var cost := floor_cost(plot, office)
	if not _free() and money < cost:
		return "Nicht genug Geld (%s benötigt)" % format_money(cost)
	var err := plot.add_floor(int(reg.bal("floors", "max", 4)), office)
	if not err.is_empty():
		return err
	if office:
		OfficeLayout.furnish(plot.floors[-1])
	_spend(cost, "bau")
	plots_changed.emit()
	return ""


## Removes the empty top floor of [param plot] and refunds it.
func remove_top_floor(plot: FactoryPlot) -> String:
	var office := plot.floors[-1].office
	var err := plot.remove_top_floor()
	if not err.is_empty():
		return err
	_spend(-floor_cost(plot, office) * float(reg.bal("refund_factor", "", 1.0)), "bau")
	plots_changed.emit()
	return ""


## Couples the exit dock [param exit_id] of [param a] to the entry dock
## [param entry_id] of another plot [param b]. Returns "" or an error text.
func link_docks(a: FactoryPlot, exit_id: int, b: FactoryPlot, entry_id: int) -> String:
	if region != null:
		return "In der Region bringen Lkw die Ware: Route auf der Karte anlegen"
	if a == b:
		return "Nur Docks verschiedener Fabriken lassen sich koppeln"
	var out: SimDock = a.ground().docks.get(exit_id)
	var inn: SimDock = b.ground().docks.get(entry_id)
	if out == null or out.is_input:
		return "Kein Ausgangs-Dock"
	if inn == null or not inn.is_input or inn.is_spawnbox:
		return "Kein Eingangs-Dock"
	unlink_dock(a, exit_id)
	unlink_dock(b, entry_id)
	out.linked = true
	out.link_cap = _link_cap
	inn.linked = true
	links.append({"from": [a.id, exit_id], "to": [b.id, entry_id]})
	links_changed.emit()
	a.ground().layout_changed.emit()
	b.ground().layout_changed.emit()
	return ""


## Removes the coupling of a dock (either end). Goods on the way are lost.
func unlink_dock(plot: FactoryPlot, dock_id: int) -> void:
	for l: Dictionary in links.duplicate():
		if (l["from"] == [plot.id, dock_id]) or (l["to"] == [plot.id, dock_id]):
			_drop_link(l)


## The coupling a dock takes part in, or an empty dictionary.
func link_of(plot: FactoryPlot, dock_id: int) -> Dictionary:
	for l: Dictionary in links:
		if l["from"] == [plot.id, dock_id] or l["to"] == [plot.id, dock_id]:
			return l
	return {}


## Dock at one end of a link: [param side] is "from" or "to".
func link_dock(l: Dictionary, side: String) -> SimDock:
	var p := plot_by_id(int(l[side][0]))
	return p.ground().docks.get(int(l[side][1])) if p != null else null


func _drop_link(l: Dictionary) -> void:
	links.erase(l)
	for side: String in ["from", "to"]:
		var d := link_dock(l, side)
		if d != null:
			d.linked = false
			d.outbox.clear()
			d.inbox.clear()
			plot_by_id(int(l[side][0])).ground().layout_changed.emit()
	links_changed.emit()


## Moves loaded goods from coupled exit docks to their entry docks.
func _transfer() -> void:
	for l: Dictionary in links.duplicate():
		var out := link_dock(l, "from")
		var inn := link_dock(l, "to")
		if out == null or inn == null:
			_drop_link(l)
			continue
		while not out.outbox.is_empty() and inn.inbox.size() < _link_cap:
			inn.inbox.append({"item": out.outbox.pop_front(), "wait": _travel_s})


## Saves [param plot] as a blueprint layout.
func capture_blueprint(plot: FactoryPlot, name: String) -> Dictionary:
	return Blueprint.capture(plot, name)


## Places a blueprint as a new plot next to the others. Checks and takes the
## total price. Returns the new plot, or null with [param err] filled.
func place_blueprint(layout: Dictionary, err: Array[String]) -> FactoryPlot:
	var size_id := String(layout.get("size_id", ""))
	if not reg.plot_sizes.has(size_id):
		err.append("Unbekannte Grundstücksgrösse im Blueprint")
		return null
	var total := Blueprint.cost(reg, layout)
	if not _free() and money < total:
		err.append("Nicht genug Geld (%s benötigt)" % format_money(total))
		return null
	var plot := add_plot(size_id)
	plot.name = "%s (%s)" % [plot.name, layout.get("name", "Blueprint")]
	var e := Blueprint.build_into(plot, layout)
	if not e.is_empty():
		err.append(e)
	_spend(total, "bau")
	plots_changed.emit()
	return plot


## Region: wages and upkeep of every live factory and interest on debt for
## [param dt] game seconds.
func _charge_running_costs(dt: float) -> void:
	var rc := running_costs()
	var wages := float(rc["lohn"])
	var upkeep := float(rc["unterhalt"])
	var f := dt / 60.0
	var interest := economy.interest(money)
	for pair: Array in [["lohn", wages], ["unterhalt", upkeep], ["zinsen", interest], ["strom", float(rc["strom"])]]:
		var amount := float(pair[1]) * f
		if amount > 0.0 and not infinite_money:
			_set_money(money - amount)
			economy.book(String(pair[0]), -amount, time)
	if grid != null and grid.export_kw > 0.0:
		var earned := grid.export_income_per_min(grid.export_kw) * f
		_set_money(money + earned)
		economy.book("strom_verkauf", earned, time)


## Running costs per minute right now: {"lohn", "unterhalt", "zinsen", "strom", "summe"}
## ("strom" = imported power).
func running_costs() -> Dictionary:
	var out := {"lohn": 0.0, "unterhalt": 0.0, "zinsen": 0.0, "strom": 0.0}
	if economy == null:
		out["summe"] = 0.0
		return out
	for p in plots:
		if p.edit_mode:
			continue
		out["lohn"] += economy.plot_wages(p)
		out["unterhalt"] += economy.plot_upkeep(p)
	out["lohn"] += region.mines.size() * economy.mine_wages()
	out["unterhalt"] += region.mines.size() * float(region.cfg.get("mine", {}).get("upkeep_per_min", 15.0))
	out["lohn"] += region.hubs.size() * float(region.cfg.get("hub", {}).get("workers", 3)) * float(economy.cfg.get("wage_per_worker_min", 6.0))
	out["unterhalt"] += region.hubs.size() * float(region.cfg.get("hub", {}).get("upkeep_per_min", 10.0))
	out["unterhalt"] += region.roads.size() * float(region.cfg.get("road", {}).get("upkeep_per_min", 0.5))
	out["unterhalt"] += region.rails.size() * float(region.cfg.get("rail", {}).get("upkeep_per_min", 1.0))
	if fleet != null:
		for mode: String in [TruckFleet.MODE_TRUCK, TruckFleet.MODE_TRAIN]:
			var n := fleet.vehicle_count(mode)
			var vc := fleet.vcfg({"mode": mode})
			out["lohn"] += n * float(vc.get("workers", 1)) * float(economy.cfg.get("wage_per_worker_min", 6.0))
			out["unterhalt"] += n * float(vc.get("upkeep_per_min", 4.0))
	if scouts != null:
		var sc := scouts.running_costs()
		out["lohn"] += float(sc["lohn"])
		out["unterhalt"] += float(sc["unterhalt"])
	if grid != null:
		out["unterhalt"] += region.power_lines.size() * grid.line_upkeep()
		for q: Vector2i in region.plants:
			var pd := grid.plant_def(String(region.plants[q]["type"]))
			out["unterhalt"] += float(pd.get("upkeep_per_min", 0.0))
			out["lohn"] += float(pd.get("workers", 0)) * float(economy.cfg.get("wage_per_worker_min", 6.0))
		out["strom"] = grid.import_cost_per_min(grid.import_kw)
	out["zinsen"] = economy.interest(money)
	if capital != null:
		out["zinsen"] += capital.interest_per_min()
	out["summe"] = float(out["lohn"]) + float(out["unterhalt"]) + float(out["zinsen"]) + float(out["strom"])
	return out


# --- Phase 1: region ---------------------------------------------------------

## Starts a fresh Phase-1 region from region.json: empty map, no plots,
## start money of the region.
func start_region() -> void:
	reset()
	region = RegionMap.new(reg.region)
	economy = Economy.new(reg, reg.region)
	time = 0.0
	make_region_parts()
	_set_money(float(reg.region.get("start_money", 250000.0)))
	plots_changed.emit()


## Truck fleet and city of a fresh or loaded region.
func make_region_parts() -> void:
	fleet = TruckFleet.new(self, reg.region.get("truck", {}), reg.region.get("rail", {}).get("train", {}))
	grid = PowerGrid.new(reg.region.get("power", {}))
	if reg.region.has("capital"):
		capital = CapitalMarket.new(reg.region["capital"])
	scouts = ScoutFleet.new(self, reg.region.get("scout", {}))
	scouts.deposit_found.connect(func(q: Vector2i) -> void: deposit_found.emit(q))
	cities.clear()
	var base: Dictionary = reg.region.get("city", {})
	var own: Array = reg.region.get("cities", [])
	for i in region.cities.size():
		var cfg := base.duplicate(true)
		if i < own.size():
			cfg.merge(own[i], true)
		cities.append(SimCity.new(reg, cfg, time, i))


## Town [param id], or null.
func city_by_id(id: int) -> SimCity:
	return cities[id] if id >= 0 and id < cities.size() else null


## True when [param cost] may be spent now (free building, or enough money).
func can_pay(cost: float) -> bool:
	return _free() or money >= cost


## Pays [param amount] (negative = income) and books it under [param category].
func pay(amount: float, category: String) -> void:
	if amount < 0.0 and category in ["stadt", "haendler"]:
		_set_money(money - amount)
		if economy != null:
			economy.book(category, -amount, time)
		return
	_spend(amount, category)


func is_region() -> bool:
	return region != null


## Buys parcel [param p]. Returns "" or an error text.
func buy_parcel(p: Vector2i) -> String:
	var err := region.buy_error(p)
	if not err.is_empty():
		return err
	var cost := region.price(p)
	if not _free() and money < cost:
		return "Nicht genug Geld (%s benötigt)" % format_money(cost)
	region.owned[p] = true
	_spend(cost, "land")
	plots_changed.emit()
	return ""


## Sells an empty own parcel back. Returns "" or an error text.
func sell_parcel(p: Vector2i) -> String:
	var err := region.sell_error(p)
	if not err.is_empty():
		return err
	region.owned.erase(p)
	_spend(-region.price(p) * float(region.cfg.get("land", {}).get("sell_back_factor", 1.0)), "land")
	plots_changed.emit()
	return ""


## Why a factory of [param size_id] cannot go on parcel [param p], or "".
func factory_error(p: Vector2i, size_id: String) -> String:
	if not reg.plot_sizes.has(size_id):
		return "Unbekannte Grösse"
	return region.site_error(p, economy.hall_span(size_id))


## Builds an empty factory hall of [param size_id] on own parcel(s) at
## [param p] (top-left). Returns the plot, or null with [param err] filled.
func build_factory(p: Vector2i, size_id: String, err: Array[String], extra_cost: float = 0.0) -> FactoryPlot:
	var e := factory_error(p, size_id)
	if not e.is_empty():
		err.append(e)
		return null
	var cost := economy.hall_cost(size_id) + extra_cost
	if not _free() and money < cost:
		err.append("Nicht genug Geld (%s benötigt)" % format_money(cost))
		return null
	var ps: Dictionary = reg.plot_sizes[size_id]
	var span := economy.hall_span(size_id)
	var plot := add_plot(size_id, region.plot_origin(p, span, Vector2i(int(ps["size"][0]), int(ps["size"][1]))))
	region.set_site(p, span, plot.id)
	_spend(economy.hall_cost(size_id), "bau")
	plots_changed.emit()
	return plot


## Places a blueprint as a new factory on own parcel(s) at [param p].
func place_blueprint_at(p: Vector2i, layout: Dictionary, err: Array[String]) -> FactoryPlot:
	var size_id := String(layout.get("size_id", ""))
	var inside := Blueprint.cost(reg, layout)
	var plot := build_factory(p, size_id, err, inside)
	if plot == null:
		return null
	plot.name = "%s (%s)" % [plot.name, layout.get("name", "Blueprint")]
	var e := Blueprint.build_into(plot, layout)
	if not e.is_empty():
		err.append(e)
	_spend(inside, "bau")
	plots_changed.emit()
	return plot


## Builds a Förderanlage on the own deposit parcel [param p]. Returns "" or an error.
func build_mine(p: Vector2i) -> String:
	var err := region.mine_error(p)
	if not err.is_empty():
		return err
	var mc: Dictionary = region.cfg.get("mine", {})
	var cost := float(mc.get("cost", 15000.0))
	if not _free() and money < cost:
		return "Nicht genug Geld (%s benötigt)" % format_money(cost)
	restore_mine(p)
	_spend(cost, "bau")
	plots_changed.emit()
	return ""


## Puts a Förderanlage on deposit parcel [param p] without checks or cost (loading).
func restore_mine(p: Vector2i) -> void:
	var dep: Dictionary = region.deposits[p]
	var prod := String(dep["product"])
	var liquid := reg.is_liquid(prod)
	var m := SimMine.new(p, prod, float(dep["rate_per_min"]), float(region.cfg.get("mine", {}).get("stock_pallets", 12)) * per_pallet(prod), liquid, time)
	m.name = _unique_name("Förderanlage %s" % reg.display_name(prod))
	region.mines[p] = m


## [param base], or "<base> 2", "<base> 3" ... when a site already has that name.
func _unique_name(base: String) -> String:
	var taken := {}
	for pl in plots:
		taken[pl.name] = true
	if region != null:
		for mm: SimMine in region.mines.values():
			taken[mm.name] = true
		for hb: SimHub in region.hubs.values():
			taken[hb.name] = true
		for pd: Dictionary in region.plants.values():
			taken[String(pd["name"])] = true
	if not taken.has(base):
		return base
	var i := 2
	while taken.has("%s %d" % [base, i]):
		i += 1
	return "%s %d" % [base, i]


## Renames a factory ("f<id>") or Förderanlage ("mine:<x>_<y>"). Returns "" or an error.
func rename_site(key: String, new_name: String) -> String:
	var n := new_name.strip_edges()
	if n.is_empty():
		return "Der Name darf nicht leer sein"
	if n.length() > 32:
		return "Höchstens 32 Zeichen"
	if key.begins_with("f"):
		var p := plot_by_id(int(key.substr(1)))
		if p == null:
			return "Fabrik nicht gefunden"
		p.name = n
	elif key.begins_with("mine:") and region != null:
		var xy := key.substr(5).split("_")
		var m: SimMine = region.mines.get(Vector2i(int(xy[0]), int(xy[1])))
		if m == null:
			return "Förderanlage nicht gefunden"
		m.name = n
	elif key.begins_with("kw:") and region != null:
		var xy := key.substr(3).split("_")
		var q := Vector2i(int(xy[0]), int(xy[1]))
		if not region.plants.has(q):
			return "Kraftwerk nicht gefunden"
		region.plants[q]["name"] = n
	elif key.begins_with("hub:") and region != null:
		var hxy := key.substr(4).split("_")
		var hb: SimHub = region.hubs.get(Vector2i(int(hxy[0]), int(hxy[1])))
		if hb == null:
			return "Umladestelle nicht gefunden"
		hb.name = n
	else:
		return "Kann nicht umbenannt werden"
	plots_changed.emit()
	return ""


## Display name of a site key ("f3", "mine:4_1", "stadt").
func site_name(key: String) -> String:
	if key.begins_with("f"):
		var p := plot_by_id(int(key.substr(1)))
		return p.name if p else "Fabrik (weg)"
	if key.begins_with("mine:") and region != null:
		var xy := key.substr(5).split("_")
		var m: SimMine = region.mines.get(Vector2i(int(xy[0]), int(xy[1])))
		return m.name if m else "Förderanlage (weg)"
	if key.begins_with("hub:") and region != null:
		var hxy := key.substr(4).split("_")
		var hb: SimHub = region.hubs.get(Vector2i(int(hxy[0]), int(hxy[1])))
		return hb.name if hb else "Umladestelle (weg)"
	if key.begins_with("kw:") and region != null:
		var xy := key.substr(3).split("_")
		var pd: Dictionary = region.plants.get(Vector2i(int(xy[0]), int(xy[1])), {})
		return String(pd.get("name", "Kraftwerk (weg)"))
	if key.begins_with("stadt"):
		var c := city_by_id(int(key.substr(5)) if key.length() > 5 else 0)
		return c.name if c != null else "Stadt"
	return key


## Pieces (litres for a liquid) on one pallet of [param prod].
func per_pallet(prod: String) -> float:
	return float(reg.bal("pallet", "liquid_l", 1000.0)) if reg.is_liquid(prod) else float(reg.pallet_size(prod))


## Tears down the Förderanlage on [param p] and refunds it (its stock is lost).
func remove_mine(p: Vector2i) -> String:
	if not region.mines.has(p):
		return "Keine Förderanlage"
	region.mines.erase(p)
	_spend(-float(region.cfg.get("mine", {}).get("cost", 15000.0)), "bau")
	plots_changed.emit()
	return ""


## Price of one road segment.
func road_cost() -> float:
	return float(region.cfg.get("road", {}).get("cost_per_segment", 2000.0))


## True when this region has trains (a "rail" → "train" entry in region.json).
func has_trains() -> bool:
	return region != null and fleet != null and not fleet.train_cfg.is_empty()


## Price of one railway segment.
func rail_cost() -> float:
	return float(region.cfg.get("rail", {}).get("cost_per_segment", 5000.0))


## Builds railway segments on the straight line from corner [param a] to corner
## [param b] (same row or column), like [method build_road]. Returns [segments built, error or ""].
func build_rail(a: Vector2i, b: Vector2i) -> Array:
	if a.x != b.x and a.y != b.y:
		return [0, "Gleise nur gerade entlang der Parzellengrenzen"]
	var step := Vector2i(signi(b.x - a.x), signi(b.y - a.y))
	var built := 0
	var n := a
	while n != b:
		var seg := RegionMap.segment_between(n, n + step)
		n += step
		if region.rails.has(seg):
			continue
		var err := region.rail_error(seg)
		if err.is_empty() and not _free() and money < rail_cost():
			err = "Nicht genug Geld (%s pro Abschnitt)" % format_money(rail_cost())
		if not err.is_empty():
			if built > 0:
				plots_changed.emit()
			return [built, err]
		region.rails[seg] = true
		_spend(rail_cost(), "bau")
		built += 1
	if built > 0:
		plots_changed.emit()
	return [built, ""]


## Removes railway segment [param seg] and refunds it.
func remove_rail(seg: Vector3i) -> String:
	if not region.rails.has(seg):
		return "Hier ist kein Gleis"
	region.rails.erase(seg)
	_spend(-rail_cost(), "bau")
	plots_changed.emit()
	return ""


## Builds road segments on the straight line from corner [param a] to
## corner [param b] (same row or column). Already built segments are kept.
## Returns [segments built, error text or ""].
func build_road(a: Vector2i, b: Vector2i) -> Array:
	if a.x != b.x and a.y != b.y:
		return [0, "Strassen nur gerade entlang der Parzellengrenzen"]
	var step := Vector2i(signi(b.x - a.x), signi(b.y - a.y))
	var built := 0
	var n := a
	while n != b:
		var seg := RegionMap.segment_between(n, n + step)
		n += step
		if region.roads.has(seg):
			continue
		var err := region.road_error(seg)
		if err.is_empty() and not _free() and money < road_cost():
			err = "Nicht genug Geld (%s pro Abschnitt)" % format_money(road_cost())
		if not err.is_empty():
			if built > 0:
				plots_changed.emit()
			return [built, err]
		region.roads[seg] = true
		_spend(road_cost(), "bau")
		built += 1
	if built > 0:
		plots_changed.emit()
	return [built, ""]


# --- Phase 1: power ----------------------------------------------------------

## Builds power line segments on the straight line from corner [param a] to
## corner [param b] (same row or column). Returns [segments built, error or ""].
func build_power_line(a: Vector2i, b: Vector2i) -> Array:
	if a.x != b.x and a.y != b.y:
		return [0, "Stromleitungen nur gerade entlang der Parzellengrenzen"]
	var step := Vector2i(signi(b.x - a.x), signi(b.y - a.y))
	var built := 0
	var n := a
	while n != b:
		var seg := RegionMap.segment_between(n, n + step)
		n += step
		if region.power_lines.has(seg):
			continue
		var err := region.power_line_error(seg)
		if err.is_empty() and not _free() and money < grid.line_cost():
			err = "Nicht genug Geld (%s pro Abschnitt)" % format_money(grid.line_cost())
		if not err.is_empty():
			if built > 0:
				plots_changed.emit()
			return [built, err]
		region.power_lines[seg] = true
		_spend(grid.line_cost(), "bau")
		built += 1
	if built > 0:
		plots_changed.emit()
	return [built, ""]


## Removes power line segment [param seg] and refunds it.
func remove_power_line(seg: Vector3i) -> String:
	if not region.power_lines.has(seg):
		return "Hier ist keine Stromleitung"
	region.power_lines.erase(seg)
	_spend(-grid.line_cost(), "bau")
	plots_changed.emit()
	return ""


## Price of a Umladestelle.
func hub_cost() -> float:
	return float(region.cfg.get("hub", {}).get("cost", 40000.0))


## Builds a Umladestelle on own parcel [param p].
func build_hub(p: Vector2i) -> String:
	var err := region.hub_error(p)
	if not err.is_empty():
		return err
	if not _free() and money < hub_cost():
		return "Nicht genug Geld (%s benötigt)" % format_money(hub_cost())
	restore_hub(p)
	_spend(hub_cost(), "bau")
	plots_changed.emit()
	return ""


## Puts a Umladestelle on [param p] without checks or cost (loading).
func restore_hub(p: Vector2i, hub_name: String = "") -> SimHub:
	var cfg: Dictionary = region.cfg.get("hub", {})
	var h := SimHub.new(p, float(cfg.get("capacity_pallets", 40)), per_pallet)
	h.name = hub_name if not hub_name.is_empty() else _unique_name(String(cfg.get("name", "Umladestelle")))
	region.hubs[p] = h
	return h


## A Umladestelle that is not registered anywhere (the route planner puts it
## on the map for a moment to plan over it).
func restore_hub_detached(p: Vector2i) -> SimHub:
	var cfg: Dictionary = region.cfg.get("hub", {})
	return SimHub.new(p, float(cfg.get("capacity_pallets", 40)), per_pallet)


## Tears down the Umladestelle on [param p] and refunds it (its stock is lost);
## routes that start or end there are removed.
func remove_hub(p: Vector2i) -> String:
	if not region.hubs.has(p):
		return "Keine Umladestelle"
	region.hubs.erase(p)
	fleet.prune()
	_spend(-hub_cost(), "bau")
	plots_changed.emit()
	return ""


## Builds a power plant of [param type] on own parcel [param p].
func build_plant(p: Vector2i, type: String) -> String:
	var pd := grid.plant_def(type)
	if pd.is_empty():
		return "Unbekanntes Kraftwerk"
	var err := region.plant_error(p)
	if not err.is_empty():
		return err
	var cost := float(pd.get("cost", 0.0))
	if not _free() and money < cost:
		return "Nicht genug Geld (%s benötigt)" % format_money(cost)
	restore_plant(p, type)
	_spend(cost, "bau")
	plots_changed.emit()
	return ""


## Puts a power plant on [param p] without checks or cost (loading).
func restore_plant(p: Vector2i, type: String, plant_name: String = "") -> void:
	var pd := grid.plant_def(type)
	region.plants[p] = {"type": type, "name": plant_name if not plant_name.is_empty() else _unique_name(String(pd.get("name", "Kraftwerk")))}


## Tears down the power plant on [param p] and refunds it.
func remove_plant(p: Vector2i) -> String:
	if not region.plants.has(p):
		return "Kein Kraftwerk"
	var pd := grid.plant_def(String(region.plants[p]["type"]))
	region.plants.erase(p)
	_spend(-float(pd.get("cost", 0.0)), "bau")
	plots_changed.emit()
	return ""


## Power of all floors of [param p] in kW: [installed, drawing now].
func plot_power_kw(p: FactoryPlot) -> Vector2:
	var v := Vector2.ZERO
	for f: FactorySim in p.floors:
		v += f.power_kw()
	return v


## Removes road segment [param seg] and refunds it.
func remove_road(seg: Vector3i) -> String:
	if not region.roads.has(seg):
		return "Hier ist keine Strasse"
	region.roads.erase(seg)
	_spend(-road_cost(), "bau")
	plots_changed.emit()
	return ""


## Tears down an empty factory and refunds the hall. Returns "" or an error.
func remove_factory(plot: FactoryPlot) -> String:
	for f: FactorySim in plot.floors:
		if not f.occupancy.is_empty() or not f.pipes.is_empty():
			return "Erst alles in der Fabrik abreissen"
	if plot.floors.size() > 1:
		return "Erst die Stockwerke abreissen"
	for d: SimDock in plot.ground().docks.values():
		unlink_dock(plot, d.id)
	plots.erase(plot)
	if region != null:
		region.clear_site(plot.id)
		_spend(-economy.hall_cost(plot.size_id), "bau")
	plots_changed.emit()
	return ""


func _free() -> bool:
	return freebuild or infinite_money


## Pallets of [param product] in the racks of [param plot] (all floors)
## that a trader could take now (not promised to a forklift).
func sellable_pallets(plot: FactoryPlot) -> Dictionary:
	var out := {}
	for sim: FactorySim in plot.floors:
		for r: SimRack in sim.racks.values():
			for it: Dictionary in r.items:
				if not bool(it.get("res", false)):
					var p := String(it["p"])
					out[p] = int(out.get(p, 0)) + 1
	return out


## Value one pallet [param pallet] brings at the trader.
func pallet_value(pallet: Dictionary) -> float:
	return reg.trader_price(String(pallet["p"])) * float(pallet.get("n", 1))


## Händler-Notausgang: sells up to [param count] pallets of [param product]
## from the racks of [param plot] (all floors, -1 = all) at the trader price.
## Only [param rack_id] >= 0 on floor [param floor_idx] limits it to one
## rack. Returns [pallets sold, money earned].
func sell_pallets(plot: FactoryPlot, product: String, count: int = -1, floor_idx: int = -1, rack_id: int = -1) -> Array:
	var sold := 0
	var earned := 0.0
	for f in plot.floors.size():
		if floor_idx >= 0 and f != floor_idx:
			continue
		var sim: FactorySim = plot.floors[f]
		for r: SimRack in sim.racks.values():
			if rack_id >= 0 and r.id != rack_id:
				continue
			var i := 0
			while i < r.items.size():
				if count >= 0 and sold >= count:
					break
				var it: Dictionary = r.items[i]
				if String(it["p"]) == product and not bool(it.get("res", false)):
					earned += pallet_value(it)
					r.items.remove_at(i)
					sold += 1
				else:
					i += 1
	if sold > 0:
		_set_money(money + earned)
		trader_income += earned
		credit_site("f%d" % plot.id, earned)
		if economy != null:
			economy.book("haendler", earned, time)
	return [sold, earned]


## Pays [param amount] (negative = refund) unless building is free; books
## it under [param category] in the region.
func _spend(amount: float, category: String) -> void:
	if _free() or amount == 0.0:
		return
	_set_money(money - amount)
	if economy != null:
		economy.book(category, -amount, time)


func _set_money(v: float) -> void:
	money = v
	money_changed.emit(money)


func set_money(v: float) -> void:
	_set_money(v)


## Real-time tick from the game loop.
func tick(real_dt: float) -> void:
	if paused:
		return
	_acc += real_dt * float(speed)
	var guard := 0
	while _acc >= _step and guard < 400:
		_acc -= _step
		guard += 1
		advance(_step)


## Advances all running plots by [param dt] game seconds.
func advance(dt: float) -> void:
	time += dt
	if economy != null:
		_cost_acc += dt
		var tick := float(economy.cfg.get("cost_tick_s", 1.0))
		if _cost_acc >= tick:
			_charge_running_costs(_cost_acc)
			_cost_acc = 0.0
	if region != null:
		if grid != null:
			grid.update(self)
		for m: SimMine in region.mines.values():
			m.step(dt, time)
		for c in cities:
			c.step(dt, time)
		fleet.step(dt)
		if capital != null:
			capital.step(self, dt)
		scouts.step(dt)
	for p in plots:
		if not p.edit_mode:
			p.step(dt)
	if not links.is_empty():
		_transfer()
	recorder.step(self, dt)
	_hist_acc += dt
	if _hist_acc >= _hist_interval:
		_hist_acc = 0.0
		for p in plots:
			if p.edit_mode:
				continue
			for f: FactorySim in p.floors:
				for m: SimMachine in f.machines.values():
					m.history.append(m.out_meter.per_minute(f.time))
					if m.history.size() > _hist_max:
						m.history = m.history.slice(m.history.size() - _hist_max)


## Books [param amount] earned by the site [param key] ("f<plot id>" or
## "mine:<x>_<y>") for the per-site statistics.
func credit_site(key: String, amount: float) -> void:
	site_income[key] = float(site_income.get(key, 0.0)) + amount
	if not _site_meters.has(key):
		_site_meters[key] = RateMeter.new(60.0, time)
	(_site_meters[key] as RateMeter).add(time, amount)


## Money per minute the site [param key] earned over the last minute.
func site_income_per_min(key: String) -> float:
	var m: RateMeter = _site_meters.get(key)
	return m.per_minute(time) if m != null else 0.0


## Running costs of a site per minute: a live factory's wages and upkeep,
## a Förderanlage's wages and upkeep.
func site_costs_per_min(key: String) -> float:
	if economy == null:
		return 0.0
	if key.begins_with("f"):
		var p := plot_by_id(int(key.substr(1)))
		return economy.plot_costs(p) if p != null and not p.edit_mode else 0.0
	if key.begins_with("mine:"):
		return economy.mine_wages() + float(region.cfg.get("mine", {}).get("upkeep_per_min", 15.0))
	return 0.0


## What the company owns besides cash, by kind (region only):
## {"land", "hallen", "anlagen", "foerderanlagen", "lkw", "strassen", "strom"}.
func asset_values() -> Dictionary:
	var out := {"land": 0.0, "hallen": 0.0, "anlagen": 0.0, "foerderanlagen": 0.0, "lkw": 0.0, "strassen": 0.0, "strom": 0.0}
	for p in plots:
		if economy != null:
			out["hallen"] += economy.hall_cost(p.size_id)
			out["anlagen"] += economy.plot_value(p)
	if region == null:
		return out
	for c: Vector2i in region.owned:
		out["land"] += region.price(c)
	out["foerderanlagen"] = region.mines.size() * float(region.cfg.get("mine", {}).get("cost", 15000.0))
	out["umladestellen"] = region.hubs.size() * hub_cost()
	out["strassen"] = region.roads.size() * road_cost()
	out["gleise"] = region.rails.size() * rail_cost()
	if grid != null:
		out["strom"] = region.power_lines.size() * grid.line_cost()
		for q: Vector2i in region.plants:
			out["strom"] += float(grid.plant_def(String(region.plants[q]["type"])).get("cost", 0.0))
	if fleet != null:
		out["lkw"] = fleet.vehicle_count(TruckFleet.MODE_TRUCK) * fleet.truck_cost()
		out["zuege"] = fleet.vehicle_count(TruckFleet.MODE_TRAIN) * fleet.truck_cost({"mode": TruckFleet.MODE_TRAIN})
	if capital != null:
		out["anleihen"] = capital.bonds
		out["aktien"] = capital.stock_value()
	return out


## Cash plus everything owned.
func net_worth() -> float:
	var v := money
	var a := asset_values()
	for k: String in a:
		v += float(a[k])
	if capital != null:
		v -= capital.loan_total()
	return v


static func format_money(v: float) -> String:
	var n := int(round(v))
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "'" + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out + " $"
