class_name Problems
extends RefCounted
## The central notification list (concept "Hilfs-Tools"): collects what is
## wrong in the running factories, sorted by severity (production stop >
## bottleneck > warning), newest first within the same severity. It only
## names the problem, never the fix. Plots in edit mode are skipped (their
## time stands still).
##
## A problem: {"key", "kind", "sev", "text", "plot_id", "floor", "cell",
## "since"}, or on the map {"parcel": Vector2i} / {"truck": id} / {"city": town id}
## instead of plot_id. kind is one of KINDS; each kind can be muted for the
## alarm sound in the settings.
##
## [member log] keeps the history (game time when a problem showed up and
## ended) for the Engpass-Historie of the factory statistics.

const KINDS := {
	"stopp": "Produktionsstopp",
	"lager_voll": "Lager voll",
	"engpass": "Engpass",
	"warnung": "Warnung",
	"konto": "Konto im Minus",
	"transport": "Transport",
	"stadt": "Stadt unversorgt",
	"strom": "Strom fehlt",
}
const SEVERITY := {"stopp": 3, "lager_voll": 3, "engpass": 2, "warnung": 1, "konto": 3, "transport": 2, "stadt": 2, "strom": 3}

## History: {"key", "kind", "sev", "text", "plot_id" (or -1), "start": game s, "end": game s or -1}
var log: Array[Dictionary] = []
var log_max := 60
var _open_log: Dictionary = {}   ## key -> its log entry while the problem lasts

var items: Array[Dictionary] = []
var _first_seen: Dictionary = {}   ## key -> game seconds when it showed up
var _min_age: float
var _share: float


## [param min_age_s]: plot time before anything is reported (start-up),
## [param share]: part of the last minute a machine must be stuck.
func _init(min_age_s: float = 20.0, share: float = 0.5) -> void:
	_min_age = min_age_s
	_share = share


## Rescans [param world]. Returns the problems that are new since the last
## scan (for the alarm sound).
func scan(world: WorldSim, clock: float) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for p: FactoryPlot in world.plots:
		if p.edit_mode:
			continue
		for fi in p.floors.size():
			_scan_floor(world.reg, p, fi, found)
	if world.is_region():
		_scan_region(world, found)
	var fresh: Array[Dictionary] = []
	var keep := {}
	for e: Dictionary in found:
		keep[e["key"]] = true
		if not _first_seen.has(e["key"]):
			_first_seen[e["key"]] = clock
			fresh.append(e)
		e["since"] = _first_seen[e["key"]]
	for k: String in _first_seen.keys():
		if not keep.has(k):
			_first_seen.erase(k)
	_update_log(found, keep, world.time)
	var counts := {}
	for e: Dictionary in found:
		if e.has("plot_id"):
			counts[int(e["plot_id"])] = int(counts.get(int(e["plot_id"]), 0)) + 1
	world.problem_counts = counts
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["sev"]) != int(b["sev"]):
			return int(a["sev"]) > int(b["sev"])
		return float(a["since"]) > float(b["since"]))
	items = found
	return fresh


func _update_log(found: Array[Dictionary], keep: Dictionary, now: float) -> void:
	for e: Dictionary in found:
		if not _open_log.has(e["key"]):
			var entry := {"key": e["key"], "kind": e["kind"], "sev": e["sev"], "text": e["text"], "plot_id": int(e.get("plot_id", -1)), "start": now, "end": -1.0}
			for k: String in ["floor", "cell", "parcel", "truck", "city"]:
				if e.has(k):
					entry[k] = e[k]
			_open_log[e["key"]] = entry
			log.append(entry)
	for k: String in _open_log.keys():
		if not keep.has(k):
			(_open_log[k] as Dictionary)["end"] = now
			_open_log.erase(k)
	while log.size() > log_max:
		_open_log.erase(log[0]["key"])
		log.remove_at(0)


## Log entries of plot [param plot_id], newest first.
func log_for(plot_id: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in range(log.size() - 1, -1, -1):
		if int(log[i]["plot_id"]) == plot_id:
			out.append(log[i])
	return out


## Highest severity of the open problems of plot [param plot_id] (0 = none).
func worst_for(plot_id: int) -> int:
	var w := 0
	for e: Dictionary in items:
		if int(e.get("plot_id", -1)) == plot_id:
			w = maxi(w, int(e["sev"]))
	return w


func _scan_region(world: WorldSim, out: Array[Dictionary]) -> void:
	var reg := world.reg
	if world.money < 0.0 and not world.infinite_money:
		out.append({"key": "konto", "kind": "konto", "sev": SEVERITY["konto"], "text": "Konto im Minus (%s): Zins läuft, Bauen gesperrt" % WorldSim.format_money(world.money), "city": 0})
	for c: Vector2i in world.region.mines:
		var m: SimMine = world.region.mines[c]
		if m.full() and world.fleet.routes_at({"kind": "mine", "parcel": c}).is_empty():
			out.append({"key": "mine|%d|%d" % [c.x, c.y], "kind": "transport", "sev": SEVERITY["transport"], "text": "%s: Haufen voll, kein Lkw holt ab" % m.name, "parcel": c})
	for r: Dictionary in world.fleet.routes:
		for t: Dictionary in r["trucks"]:
			if String(t["state"]) == "keine_strasse":
				out.append({"key": "truck|%d" % int(t["id"]), "kind": "transport", "sev": SEVERITY["transport"], "text": "Lkw %d: keine Strassenverbindung (%s)" % [int(t["id"]), world.fleet.route_name(r)], "truck": int(t["id"])})
	if world.grid != null:
		for p: FactoryPlot in world.plots:
			if p.edit_mode or world.plot_power_kw(p).x <= 0.0:
				continue
			var f := world.grid.factor_of(p.id)
			var at := world.region.site_parcel(p.id)
			if world.grid.net_of_plot(p.id) < 0:
				out.append({"key": "strom|%d" % p.id, "kind": "strom", "sev": 3, "text": "%s: kein Stromanschluss, Maschinen stehen still" % p.name, "plot_id": p.id, "parcel": at})
			elif f < 0.999:
				out.append({"key": "strom|%d" % p.id, "kind": "strom", "sev": 2, "text": "%s: zu wenig Strom, läuft mit %d %%" % [p.name, roundi(f * 100.0)], "plot_id": p.id, "parcel": at})
	for c in world.cities:
		for prod: String in c.needs:
			var sk := "stadt%d:%s" % [c.id, prod]
			if c.sold.has(prod) and world.stats.has(sk) and world.stats.average(sk, 300.0, world.time) <= 0.0:
				out.append({"key": "stadt|%d|%s" % [c.id, prod], "kind": "stadt", "sev": SEVERITY["stadt"], "text": "%s bekommt keine %s mehr" % [c.name, reg.display_name(prod)], "city": c.id})


func _add(out: Array[Dictionary], kind: String, p: FactoryPlot, fi: int, cell: Vector2i, text: String) -> void:
	out.append({"key": "%s|%d|%d|%d|%d" % [kind, p.id, fi, cell.x, cell.y], "kind": kind, "sev": SEVERITY[kind], "text": text, "plot_id": p.id, "floor": fi, "cell": cell})


func _where(p: FactoryPlot, fi: int) -> String:
	return p.name if p.floors.size() == 1 else "%s %s" % [p.name, FactoryPlot.floor_name(fi)]


func _scan_floor(reg: DataRegistry, p: FactoryPlot, fi: int, out: Array[Dictionary]) -> void:
	var sim := p.floors[fi]
	var now := sim.time
	if now < _min_age:
		return
	var where := _where(p, fi)
	for m: SimMachine in sim.machines.values():
		var name := reg.display_name(m.def_id)
		if m.blocked_meter.fraction(now) >= _share:
			_add(out, "stopp", p, fi, m.origin, "%s · %s: Ausgang voll, steht" % [where, name])
		elif m.starved_meter.fraction(now) >= _share and not m.last_missing.is_empty():
			_add(out, "engpass", p, fi, m.origin, "%s · %s wartet auf %s" % [where, name, reg.display_name(m.last_missing)])
	var wh := sim.warehouse
	if not sim.racks.is_empty():
		var free := 0
		for r: SimRack in sim.racks.values():
			free += r.free_places()
		if free == 0 and wh.waiting_pallets() > 0:
			var r0: SimRack = sim.racks.values()[0]
			_add(out, "lager_voll", p, fi, r0.origin, "%s · Lager voll, %d Paletten warten (Händler kauft ab)" % [where, wh.waiting_pallets()])
	for k: String in wh.unserved_pickups():
		var c := wh.cell_of(k)
		_add(out, "warnung", p, fi, c, "%s · An %s holt kein Stapler ab" % [where, c])
	for f: SimForklift in wh.forklifts:
		if f.state == SimForklift.State.IDLE and f.waiting_for == "auftrag":
			_add(out, "warnung", p, fi, f.cell, "%s · Stapler bei %s hat keinen Auftrag" % [where, f.cell])
