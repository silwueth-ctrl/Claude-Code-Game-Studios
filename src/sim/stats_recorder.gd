class_name StatsRecorder
extends RefCounted
## Samples every number with a Verlauf page into [member WorldSim.stats]
## every few seconds of game time (balance "stats" "interval_s").
## Keys:
##   g:geld, g:vermoegen, g:cashflow, g:einnahmen, g:ausgaben, g:schulden
##   f<plot>:durchsatz (pieces/min out of exit docks), :produktion (all machine
##     output/min), :auslastung (%), :kosten ($/min), :einnahmen ($/min), :probleme
##   o<plot>:<floor>:m<id>:rate / :busy, :d<id>:rate, :c<id>:rate,
##     :n<id>:flow / :fill, :r<id>:belegt, :k<id>:busy / :fahrten,
##     :b<x>_<y>:rate, :strecke:aktiv
##   mine:<x>_<y>:lager / :rate / :einnahmen
##   route:<id>:transport, truck:<id>:ladung
##   stadt:umsatz, stadt:deckung (all towns), stadt<id>:<product>, stadt<id>:deckung, stadt<id>:einwohner
##   prod:<product> (output/min over all factories)

var interval: float
var _acc := 0.0


func _init(interval_s: float = 5.0) -> void:
	interval = maxf(0.5, interval_s)


func reset() -> void:
	_acc = 0.0


## Called from [method WorldSim.advance].
func step(w: WorldSim, dt: float) -> void:
	_acc += dt
	if _acc + 0.0001 < interval:
		return
	_acc = 0.0
	sample(w)


## Takes one sample of everything right now.
func sample(w: WorldSim) -> void:
	var st := w.stats
	var t := w.time
	st.record("g:geld", w.money, t)
	if w.economy != null:
		var inc := w.economy.per_minute("stadt", t) + w.economy.per_minute("haendler", t) + w.economy.per_minute("strom_verkauf", t)
		var out := 0.0
		for c: String in ["lohn", "unterhalt", "zinsen", "strom"]:
			out -= w.economy.per_minute(c, t)
		st.record("g:einnahmen", inc, t)
		st.record("g:ausgaben", out, t)
		st.record("g:cashflow", inc - out, t)
		st.record("g:vermoegen", w.net_worth(), t)
		st.record("g:schulden", maxf(0.0, -w.money), t)
		if w.capital != null:
			st.record("g:kredite", w.capital.loan_total(), t)
			st.record("g:wertpapiere", w.capital.securities_value(), t)
		if w.grid != null:
			st.record("g:strom_bedarf", w.grid.demand_kw, t)
			st.record("g:strom_kraftwerke", w.grid.supply_kw, t)
			st.record("g:strom_zukauf", w.grid.import_kw, t)
			st.record("g:strom_verkauf", w.grid.export_kw, t)
	var per_product := {}
	for p: FactoryPlot in w.plots:
		_sample_plot(w, p, per_product)
	for prod: String in per_product:
		st.record("prod:" + prod, float(per_product[prod]), t)
	if w.region != null:
		for c: Vector2i in w.region.mines:
			var m: SimMine = w.region.mines[c]
			var k := "mine:%d_%d" % [c.x, c.y]
			st.record(k + ":lager", m.stock, t)
			st.record(k + ":rate", m.meter.per_minute(t), t)
			st.record(k + ":einnahmen", w.site_income_per_min(k), t)
	if w.fleet != null:
		for r: Dictionary in w.fleet.routes:
			var meter: RateMeter = r.get("meter")
			st.record("route:%d:transport" % int(r["id"]), meter.per_minute(t) if meter else 0.0, t)
			for tr: Dictionary in r["trucks"]:
				st.record("truck:%d:ladung" % int(tr["id"]), float(tr["units"]), t)
	if not w.cities.is_empty():
		st.record("stadt:umsatz", w.economy.per_minute("stadt", t) if w.economy else 0.0, t)
		var all_sum := 0.0
		var all_n := 0
		for c in w.cities:
			var sum := 0.0
			for prod: String in c.needs:
				var cov := c.coverage(prod, t) * 100.0
				sum += minf(cov, 100.0)
				st.record("stadt%d:%s" % [c.id, prod], cov, t)
			st.record("stadt%d:deckung" % c.id, sum / maxf(1.0, float(c.needs.size())), t)
			st.record("stadt%d:einwohner" % c.id, float(c.population), t)
			all_sum += sum
			all_n += c.needs.size()
		st.record("stadt:deckung", all_sum / maxf(1.0, float(all_n)), t)


func _sample_plot(w: WorldSim, p: FactoryPlot, per_product: Dictionary) -> void:
	var st := w.stats
	var t := w.time
	var fk := "f%d" % p.id
	var through := 0.0
	var made := 0.0
	var busy := 0.0
	var n := 0
	for fi in p.floors.size():
		var f: FactorySim = p.floors[fi]
		var now := f.time
		var o := "o%d:%d:" % [p.id, fi]
		for v: float in f.delivered_per_minute().values():
			through += v
		for m: SimMachine in f.machines.values():
			var rate := m.out_meter.per_minute(now)
			var b := m.busy_meter.fraction(now) * 100.0
			made += rate
			busy += b
			n += 1
			st.record(o + "m%d:rate" % m.id, rate, t)
			st.record(o + "m%d:busy" % m.id, b, t)
			var target: Dictionary = w.reg.machine_target_rates(m.def_id, m.tier)
			if not target.is_empty():
				var main_out: String = target.keys()[0]
				per_product[main_out] = float(per_product.get(main_out, 0.0)) + rate
		for d: SimDock in f.docks.values():
			var dr := d.pallet_meter.per_minute(now) if (d.as_pallets or not d.is_input) else d.meter.per_minute(now)
			st.record(o + "d%d:rate" % d.id, dr, t)
			st.record(o + "d%d:warten" % d.id, float(d.inbox.size() + d.outbox.size() + d.fork_out.size()), t)
		for cv: SimConverter in f.converters.values():
			st.record(o + "c%d:rate" % cv.id, cv.out_meter.per_minute(now), t)
		for net: SimPipeNet in f.nets:
			st.record(o + "n%d:flow" % net.id, net.out_meter.per_minute(now), t)
			st.record(o + "n%d:fill" % net.id, net.fill_fraction() * 100.0, t)
		for r: SimRack in f.racks.values():
			st.record(o + "r%d:belegt" % r.id, float(r.items.size()), t)
		var moving := 0
		for k: SimForklift in f.warehouse.forklifts:
			st.record(o + "k%d:busy" % k.id, k.busy_meter.fraction(now) * 100.0, t)
			st.record(o + "k%d:fahrten" % k.id, k.trip_meter.per_minute(now), t)
			if k.moving:
				moving += 1
		if not f.tracks.is_empty():
			st.record(o + "strecke:aktiv", float(moving), t)
		for c: Vector2i in f.belts:
			var bl: SimBelt = f.belts[c]
			if bl.passed != null:
				st.record(o + "b%d_%d:rate" % [c.x, c.y], bl.passed.per_minute(now), t)
		for c: Vector2i in f.crossings:
			var sum := 0.0
			for lane: SimBelt in f.crossings[c]:
				if lane.passed != null:
					sum += lane.passed.per_minute(now)
			st.record(o + "b%d_%d:rate" % [c.x, c.y], sum, t)
	st.record(fk + ":durchsatz", through, t)
	st.record(fk + ":produktion", made, t)
	st.record(fk + ":auslastung", busy / n if n > 0 else 0.0, t)
	st.record(fk + ":kosten", w.site_costs_per_min(fk), t)
	st.record(fk + ":einnahmen", w.site_income_per_min(fk), t)
	st.record(fk + ":probleme", float(w.problem_counts.get(p.id, 0)), t)
