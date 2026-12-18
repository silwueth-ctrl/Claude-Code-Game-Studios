class_name TruckFleet
extends RefCounted
## Phase 1: macro transport by truck, assigned by hand (no route planner).
## A route goes from a source (Förderanlage or a factory's exit dock) to a
## target (a factory's entry dock or the city) over the built roads. Each
## of its trucks loads at the source, drives the road path, unloads, and
## drives back. Trucks are the visible playback of the pallet flow; they do
## not collide. Endpoints:
##   {"kind": "mine", "parcel": Vector2i}
##   {"kind": "dock", "plot": int, "dock": int}
##   {"kind": "city", "id": town id}
##   {"kind": "hub", "parcel": Vector2i}   (Umladestelle: target of one route, start of the next)

const STATES := {
	"laden": "lädt an der Quelle",
	"hin": "fährt zum Ziel",
	"entladen": "lädt ab",
	"zurueck": "fährt zurück",
	"keine_strasse": "keine Verbindung",
}

## The world (held weakly: the world owns the fleet).
var world: WorldSim:
	get:
		return _wr.get_ref() as WorldSim
var _wr: WeakRef
var cfg: Dictionary               ## region.json "truck"
var train_cfg: Dictionary         ## region.json "rail" → "train" (Phase 2); empty = no trains
var routes: Array[Dictionary] = []
## Route: {"id", "mode": "lkw" or "zug", "from", "to", "path": Array[Vector2i], "length_m", "trucks": Array[Dictionary],
##   "moved": float (pieces/litres delivered), "meter": RateMeter (pallets delivered)}
## Truck: {"id", "state", "t", "cargo": Array[Dictionary] (items {"p","n","pal"}), "units": pallets loaded,
##   "waiting": bool (could not go on: nothing to load or target full)}
var _next_route := 1
var _next_truck := 1
var _roads_sig := ""

const MODE_TRUCK := "lkw"
const MODE_TRAIN := "zug"


func _init(w: WorldSim, truck_cfg: Dictionary, rail_train_cfg: Dictionary = {}) -> void:
	_wr = weakref(w)
	cfg = truck_cfg
	train_cfg = rail_train_cfg


## Mode of route [param r] ("lkw" for a route without the key, e.g. old saves).
static func mode_of(r: Dictionary) -> String:
	return String(r.get("mode", MODE_TRUCK))


## Vehicle settings (truck or train) for route [param r] ({} = truck).
func vcfg(r: Dictionary = {}) -> Dictionary:
	return train_cfg if mode_of(r) == MODE_TRAIN and not train_cfg.is_empty() else cfg


## "Lkw" or "Zug".
func vehicle_name(r: Dictionary = {}) -> String:
	return "Zug" if mode_of(r) == MODE_TRAIN else "Lkw"


func pallets_per_truck(r: Dictionary = {}) -> float:
	return float(roundi(float(vcfg(r).get("pallets", 4)) * _skill("capacity", r)))


func speed_mps(r: Dictionary = {}) -> float:
	return float(vcfg(r).get("speed_kmh", 50.0)) / 3.6 * _skill("speed", r)


func truck_cost(r: Dictionary = {}) -> float:
	return float(vcfg(r).get("cost", 12000.0)) * _skill("cost", r)


## Skilltree factor of the truck or train node of route [param r] for [param stat] (1.0 without skills).
func _skill(stat: String, r: Dictionary = {}) -> float:
	return world.reg.skills.mult("v:zug" if mode_of(r) == MODE_TRAIN else "v:lkw", stat)


## Number of vehicles of [param mode] over all routes.
func vehicle_count(mode: String) -> int:
	var n := 0
	for r in routes:
		if mode_of(r) == mode:
			n += (r["trucks"] as Array).size()
	return n


## Statistics key of the site at endpoint [param ep]: "f<plot>", "mine:<x>_<y>" or "stadt".
static func site_key(ep: Dictionary) -> String:
	match String(ep.get("kind", "")):
		"mine":
			var p: Vector2i = ep["parcel"]
			return "mine:%d_%d" % [p.x, p.y]
		"dock":
			return "f%d" % int(ep["plot"])
		"hub":
			var hp: Vector2i = ep["parcel"]
			return "hub:%d_%d" % [hp.x, hp.y]
	return "stadt%d" % int(ep.get("id", 0))


func truck_count() -> int:
	var n := 0
	for r in routes:
		n += (r["trucks"] as Array).size()
	return n


# --- Endpoints -----------------------------------------------------------------

## Top-left parcel and span of the site behind endpoint [param ep]; span 0 if gone.
func endpoint_site(ep: Dictionary) -> Array:
	var reg := world.region
	match String(ep.get("kind", "")):
		"mine":
			var p: Vector2i = ep["parcel"]
			return [p, 1 if reg.mines.has(p) else 0]
		"dock":
			var plot := world.plot_by_id(int(ep["plot"]))
			if plot == null or not plot.ground().docks.has(int(ep["dock"])):
				return [Vector2i.ZERO, 0]
			return [reg.site_parcel(plot.id), world.economy.hall_span(plot.size_id)]
		"city":
			return reg.city_site(int(ep.get("id", 0)))
		"hub":
			var hp: Vector2i = ep["parcel"]
			return [hp, 1 if reg.hubs.has(hp) else 0]
	return [Vector2i.ZERO, 0]


## Display name, e.g. "Förderanlage Eisenerz", "Fabrik 2 · Eingang 3", "Talstadt".
## "Quelle → Ziel" of route [param r].
func route_name(r: Dictionary) -> String:
	return "%s → %s" % [endpoint_name(r["from"]), endpoint_name(r["to"])]


func endpoint_name(ep: Dictionary) -> String:
	match String(ep.get("kind", "")):
		"mine":
			var m: SimMine = world.region.mines.get(ep["parcel"])
			return m.name if m else "Förderanlage (weg)"
		"dock":
			var plot := world.plot_by_id(int(ep["plot"]))
			if plot == null:
				return "Fabrik (weg)"
			var d: SimDock = plot.ground().docks.get(int(ep["dock"]))
			if d == null:
				return "%s · Dock (weg)" % plot.name
			return "%s · %s %d" % [plot.name, "Eingang" if d.is_input else "Ausgang", d.id]
		"city":
			var c := world.city_by_id(int(ep.get("id", 0)))
			return c.name if c else "Stadt"
		"hub":
			var h: SimHub = world.region.hubs.get(ep["parcel"])
			return h.name if h else "Umladestelle (weg)"
	return "?"


func _dock(ep: Dictionary) -> SimDock:
	var plot := world.plot_by_id(int(ep.get("plot", -1)))
	return plot.ground().docks.get(int(ep.get("dock", -1))) if plot else null


## Why a route from [param from] to [param to] cannot be set up, or "".
func route_error(from: Dictionary, to: Dictionary, mode: String = MODE_TRUCK) -> String:
	var err := endpoint_error(from, to, mode)
	if not err.is_empty():
		return err
	var rail := mode == MODE_TRAIN
	var a := endpoint_site(from)
	var b := endpoint_site(to)
	if not world.region.site_connected(a[0], a[1], rail):
		return "%s hat %s" % [endpoint_name(from), "kein Gleis" if rail else "keine Strasse"]
	if not world.region.site_connected(b[0], b[1], rail):
		return "%s hat %s" % [endpoint_name(to), "kein Gleis" if rail else "keine Strasse"]
	if _find_path(from, to, mode).is_empty():
		return "Keine %s zwischen Start und Ziel" % ("Gleisverbindung" if rail else "Strassenverbindung")
	return ""


## Like [method route_error] but only about the two ends and duplicates, not
## about roads or rails: what the route planner checks before it plans the way.
func endpoint_error(from: Dictionary, to: Dictionary, mode: String = MODE_TRUCK, check_duplicate: bool = true) -> String:
	if mode == MODE_TRAIN and train_cfg.is_empty():
		return "Keine Züge in diesem Spiel"
	match String(from.get("kind", "")):
		"mine":
			if not world.region.mines.has(from["parcel"]):
				return "Keine Förderanlage"
		"dock":
			var d := _dock(from)
			if d == null or d.is_input or d.vertical:
				return "Start muss ein Ausgangs-Dock sein"
		"hub":
			if not world.region.hubs.has(from["parcel"]):
				return "Keine Umladestelle"
		_:
			return "Start muss eine Förderanlage, ein Ausgangs-Dock oder eine Umladestelle sein"
	match String(to.get("kind", "")):
		"dock":
			var d := _dock(to)
			if d == null or not d.is_input or d.vertical or d.is_spawnbox:
				return "Ziel muss ein Eingangs-Dock sein"
			if String(from.get("kind", "")) == "dock" and int(from["plot"]) == int(to["plot"]):
				return "Start und Ziel liegen in derselben Fabrik"
		"city":
			if world.city_by_id(int(to.get("id", 0))) == null:
				return "Keine Stadt"
		"hub":
			if not world.region.hubs.has(to["parcel"]):
				return "Keine Umladestelle"
			if from == to:
				return "Start und Ziel sind dieselbe Umladestelle"
		_:
			return "Ziel muss ein Eingangs-Dock, eine Umladestelle oder die Stadt sein"
	var rail := mode == MODE_TRAIN
	for r in routes:
		if not check_duplicate:
			break
		if r["from"] == from and r["to"] == to and mode_of(r) == mode:
			return "Diese Route gibt es schon: dort %s dazukaufen" % ("Züge" if rail else "Lkw")
	return ""


func _find_path(from: Dictionary, to: Dictionary, mode: String = MODE_TRUCK) -> Array[Vector2i]:
	var a := endpoint_site(from)
	var b := endpoint_site(to)
	if int(a[1]) == 0 or int(b[1]) == 0:
		return []
	var rail := mode == MODE_TRAIN
	return world.region.road_path(world.region.site_road_nodes(a[0], a[1], rail), world.region.site_road_nodes(b[0], b[1], rail), rail)


# --- Routes and trucks -----------------------------------------------------------

## Sets up a route with one vehicle (bought now); [param mode] is "lkw" or "zug".
## Returns [route or {}, error].
func add_route(from: Dictionary, to: Dictionary, mode: String = MODE_TRUCK) -> Array:
	var err := route_error(from, to, mode)
	var probe := {"mode": mode}
	if err.is_empty() and not world.can_pay(truck_cost(probe)):
		err = "Nicht genug Geld für %s (%s)" % ["einen Zug" if mode == MODE_TRAIN else "einen Lkw", WorldSim.format_money(truck_cost(probe))]
	if not err.is_empty():
		return [{}, err]
	var r := {"id": _next_route, "mode": mode, "from": from, "to": to, "path": [] as Array[Vector2i], "length_m": 0.0,
		"trucks": [] as Array[Dictionary], "moved": 0.0, "meter": RateMeter.new(300.0, world.time)}
	_next_route += 1
	routes.append(r)
	_update_path(r)
	add_truck(r)
	_mark_docks()
	return [r, ""]


## Buys one more vehicle for [param r]. Returns "" or an error.
func add_truck(r: Dictionary) -> String:
	if not world.can_pay(truck_cost(r)):
		return "Nicht genug Geld für %s (%s)" % ["einen Zug" if mode_of(r) == MODE_TRAIN else "einen Lkw", WorldSim.format_money(truck_cost(r))]
	world.pay(truck_cost(r), "bau")
	(r["trucks"] as Array).append(_new_truck())
	return ""


func _new_truck() -> Dictionary:
	var t := {"id": _next_truck, "state": "laden", "t": 0.0, "cargo": [] as Array[Dictionary], "units": 0.0, "waiting": false}
	_next_truck += 1
	return t


## Sells one truck of [param r] back (its load is lost). Returns "" or an error.
func remove_truck(r: Dictionary) -> String:
	var trucks: Array = r["trucks"]
	if trucks.size() <= 1:
		return "Der letzte %s geht nur mit der ganzen Route" % vehicle_name(r)
	# The one that is closest to home: prefer an empty one at the source.
	var best := trucks.size() - 1
	for i in trucks.size():
		if trucks[i]["state"] == "laden" and float(trucks[i]["units"]) == 0.0:
			best = i
	trucks.remove_at(best)
	world.pay(-truck_cost(r), "bau")
	return ""


## Removes route [param r] and sells all its trucks back.
func remove_route(r: Dictionary) -> void:
	world.pay(-truck_cost(r) * (r["trucks"] as Array).size(), "bau")
	routes.erase(r)
	_mark_docks()


## The route from [param from] to [param to] of [param mode] ({} when none).
func find_route(from: Dictionary, to: Dictionary, mode: String) -> Dictionary:
	for r in routes:
		if r["from"] == from and r["to"] == to and mode_of(r) == mode:
			return r
	return {}


## The route truck [param truck_id] drives ({} when none).
func route_of_truck(truck_id: int) -> Dictionary:
	for r in routes:
		for t: Dictionary in r["trucks"]:
			if int(t["id"]) == truck_id:
				return r
	return {}


func route_by_id(id: int) -> Dictionary:
	for r in routes:
		if int(r["id"]) == id:
			return r
	return {}


## Routes touching endpoint [param ep] (as start or target), trucks and trains.
func routes_at(ep: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for r in routes:
		if r["from"] == ep or r["to"] == ep:
			out.append(r)
	return out


## Drops routes whose start or target is gone (dock, mine or factory removed).
func prune() -> void:
	for r in routes.duplicate():
		if int(endpoint_site(r["from"])[1]) == 0 or int(endpoint_site(r["to"])[1]) == 0:
			remove_route(r)


## Recomputes all road paths (after roads changed).
func update_paths() -> void:
	for r in routes:
		_update_path(r)


func _update_path(r: Dictionary) -> void:
	var path := _find_path(r["from"], r["to"], mode_of(r))
	r["path"] = path
	var pm := world.region.parcel_cells * VisualFactory.CELL
	# Road segments plus the way in and out of both sites.
	r["length_m"] = (maxf(0.0, path.size() - 1.0) + 1.0) * pm if not path.is_empty() else 0.0


## One-way driving time of route [param r] in seconds.
func travel_s(r: Dictionary) -> float:
	return float(r["length_m"]) / speed_mps(r)


## Seconds for one round trip (load, drive, unload, drive back).
func cycle_s(r: Dictionary) -> float:
	var c := vcfg(r)
	return float(c.get("load_s", 8.0)) + float(c.get("unload_s", 8.0)) + 2.0 * travel_s(r)


## Pallets per minute the trucks of [param r] can carry at most.
func capacity_per_min(r: Dictionary) -> float:
	var c := cycle_s(r)
	return (r["trucks"] as Array).size() * pallets_per_truck(r) / c * 60.0 if c > 0.0 else 0.0


## Pallets per minute the source of [param r] gives (a mine's rate; for a dock
## what it loaded lately).
func source_per_min(r: Dictionary) -> float:
	if r.has("source_override"):
		return float(r["source_override"])
	var from: Dictionary = r["from"]
	if String(from["kind"]) == "hub":
		return inflow_per_min(from)
	if String(from["kind"]) == "mine":
		var m: SimMine = world.region.mines.get(from["parcel"])
		return m.rate_per_min / world.per_pallet(m.product) if m else 0.0
	var d := _dock(from)
	if d == null:
		return 0.0
	var plot := world.plot_by_id(int(from["plot"]))
	var units := 0.0
	for p: String in d.product_meters:
		units += (d.product_meters[p] as RateMeter).per_minute(plot.ground().time) / world.per_pallet(p)
	return units


## Pallets per minute that routes bring into Umladestelle [param hub_ep] (what
## a route leaving it will have to carry on).
func inflow_per_min(hub_ep: Dictionary) -> float:
	var sum := 0.0
	for q in routes:
		if q["to"] == hub_ep:
			sum += (q["meter"] as RateMeter).per_minute(world.time)
	return sum


## What the trucks of [param r] carry (product name, or "" for mixed / unknown).
func route_product(r: Dictionary) -> String:
	var from: Dictionary = r["from"]
	if String(from["kind"]) == "hub":
		var h: SimHub = world.region.hubs.get(from["parcel"])
		return String(h.stock.keys()[0]) if h != null and h.stock.size() == 1 else ""
	if String(from["kind"]) == "mine":
		var m: SimMine = world.region.mines.get(from["parcel"])
		return m.product if m else ""
	var d := _dock(from)
	if d == null or d.delivered.is_empty():
		return ""
	return d.delivered.keys()[0] if d.delivered.size() == 1 else ""


## In the region every entry dock gets its goods only from trucks, and
## every exit dock keeps what it loads for a truck (up to a buffer).
func _mark_docks() -> void:
	var cap := int(cfg.get("dock_buffer_items", 200))
	for p: FactoryPlot in world.plots:
		for d: SimDock in p.ground().docks.values():
			if d.vertical or d.is_spawnbox:
				continue
			d.linked = true
			d.link_cap = cap


# --- Simulation --------------------------------------------------------------------

func step(dt: float) -> void:
	prune()
	var sig := "%d|%d|%d|%d" % [world.region.roads.size(), world.region.roads.hash(), world.region.rails.size(), world.region.rails.hash()]
	if sig != _roads_sig:
		_roads_sig = sig
		update_paths()
	_mark_docks()
	for r in routes:
		for t: Dictionary in r["trucks"]:
			_step_truck(r, t, dt)


func _step_truck(r: Dictionary, t: Dictionary, dt: float) -> void:
	if (r["path"] as Array).is_empty():
		t["state"] = "keine_strasse"
		return
	t["t"] = float(t["t"]) + dt
	match String(t["state"]):
		"keine_strasse":
			t["state"] = "laden"
			t["t"] = 0.0
		"laden":
			_load(r, t)
			var vc := vcfg(r)
			var full := float(t["units"]) >= pallets_per_truck(r) - 0.001
			var long := float(t["t"]) >= float(vc.get("max_wait_s", 20.0))
			t["waiting"] = float(t["units"]) <= 0.0 and long
			if float(t["t"]) >= float(vc.get("load_s", 8.0)) * _skill("load", r) and (full or (long and float(t["units"]) > 0.0)):
				t["state"] = "hin"
				t["t"] = 0.0
				t["waiting"] = false
		"hin":
			if float(t["t"]) >= travel_s(r):
				t["state"] = "entladen"
				t["t"] = 0.0
		"entladen":
			var before := float(t["units"])
			_unload(r, t)
			r["meter"].add(world.time, before - float(t["units"]))
			var uc := float(vcfg(r).get("unload_s", 8.0)) * _skill("load", r)
			t["waiting"] = float(t["units"]) > 0.001 and float(t["t"]) >= uc
			if float(t["units"]) <= 0.001 and float(t["t"]) >= uc:
				t["units"] = 0.0
				t["cargo"] = [] as Array[Dictionary]
				t["state"] = "zurueck"
				t["t"] = 0.0
		"zurueck":
			if float(t["t"]) >= travel_s(r):
				t["state"] = "laden"
				t["t"] = 0.0


func _units(item: Dictionary) -> float:
	return float(item.get("n", 1)) / world.per_pallet(String(item["p"]))


func _load(r: Dictionary, t: Dictionary) -> void:
	var room := pallets_per_truck(r) - float(t["units"])
	if room <= 0.001:
		return
	var from: Dictionary = r["from"]
	if String(from["kind"]) == "mine":
		var m: SimMine = world.region.mines.get(from["parcel"])
		if m == null:
			return
		var want := room * world.per_pallet(m.product)
		if not m.liquid:
			want = floorf(minf(want, m.stock) + 0.0001)   # whole pieces only
		var got := m.take(want)
		if got > 0.0:
			var cargo: Array = t["cargo"]
			if cargo.is_empty() or not bool(cargo[-1].get("bulk", false)):
				cargo.append({"p": m.product, "n": 0.0, "pal": false, "bulk": true})
			cargo[-1]["n"] = float(cargo[-1]["n"]) + got
			t["units"] = float(t["units"]) + got / world.per_pallet(m.product)
		return
	if String(from["kind"]) == "hub":
		var h: SimHub = world.region.hubs.get(from["parcel"])
		if h == null:
			return
		var cargo_h: Array = t["cargo"]
		for pr: Array in h.take(room):
			var prod := String(pr[0])
			cargo_h.append({"p": prod, "n": float(pr[1]), "pal": false, "bulk": true})
			t["units"] = float(t["units"]) + float(pr[1]) / world.per_pallet(prod)
		return
	var d := _dock(from)
	if d == null:
		return
	while not d.outbox.is_empty():
		var u := _units(d.outbox[0])
		if u > room + 0.001:
			break
		(t["cargo"] as Array).append(d.outbox.pop_front())
		t["units"] = float(t["units"]) + u
		room -= u


func _unload(r: Dictionary, t: Dictionary) -> void:
	var to: Dictionary = r["to"]
	var cargo: Array = t["cargo"]
	if String(to["kind"]) == "city":
		var town := world.city_by_id(int(to.get("id", 0)))
		if town == null:
			return
		var i := 0
		while i < cargo.size():
			var it: Dictionary = cargo[i]
			var res: Array = town.deliver(String(it["p"]), float(it["n"]), world.time)
			if float(res[0]) > 0.0:
				world.pay(-float(res[1]), "stadt")
				world.credit_site(site_key(r["from"]), float(res[1]))
				r["moved"] = float(r["moved"]) + float(res[0])
				it["n"] = float(it["n"]) - float(res[0])
				t["units"] = maxf(0.0, float(t["units"]) - float(res[0]) / world.per_pallet(String(it["p"])))
			if float(it["n"]) <= 0.001:
				cargo.remove_at(i)
			else:
				i += 1
		return
	if String(to["kind"]) == "hub":
		var h: SimHub = world.region.hubs.get(to["parcel"])
		if h == null:
			return
		var i := 0
		while i < cargo.size():
			var it: Dictionary = cargo[i]
			var prod := String(it["p"])
			var got := h.deposit(prod, float(it["n"]))
			if got > 0.0:
				it["n"] = float(it["n"]) - got
				r["moved"] = float(r["moved"]) + got
				t["units"] = maxf(0.0, float(t["units"]) - got / world.per_pallet(prod))
			if float(it["n"]) <= 0.001:
				cargo.remove_at(i)
			else:
				i += 1
		return
	var d := _dock(to)
	if d == null:
		return
	var cap := int(cfg.get("dock_buffer_items", 200))
	while not cargo.is_empty() and d.inbox.size() < cap:
		var it: Dictionary = cargo[0]
		var prod := String(it["p"])
		if bool(it.get("bulk", false)):
			# Bulk from a mine: as pallets (always for liquids) or as pieces, as the dock is set.
			var pal := d.as_pallets or world.reg.is_liquid(prod)
			var n := minf(float(it["n"]), world.per_pallet(prod) if pal else 1.0)
			if n < 1.0 and float(it["n"]) >= 1.0:
				n = 1.0
			d.inbox.append({"item": SimBelt.pallet(prod, int(round(n))) if pal else SimBelt.piece(prod), "wait": 0.0})
			it["n"] = float(it["n"]) - n
			r["moved"] = float(r["moved"]) + n
			t["units"] = maxf(0.0, float(t["units"]) - n / world.per_pallet(prod))
			if float(it["n"]) < 0.5:
				cargo.pop_front()
		else:
			d.inbox.append({"item": cargo.pop_front(), "wait": 0.0})
			r["moved"] = float(r["moved"]) + float(it.get("n", 1))
			t["units"] = maxf(0.0, float(t["units"]) - _units(it))


## Where truck [param t] of route [param r] is: [position (metres, y = 0),
## heading (unit vector)]. At the source or target it stands at the path end.
func truck_pose(r: Dictionary, t: Dictionary) -> Array:
	var path: Array = r["path"]
	var pm := world.region.parcel_cells * VisualFactory.CELL
	if path.is_empty():
		var s := endpoint_site(r["from"])
		var c := (Vector2(s[0]) + Vector2.ONE * 0.5 * float(maxi(1, int(s[1])))) * pm
		return [Vector3(c.x, 0, c.y), Vector3(1, 0, 0)]
	var frac := 0.0
	match String(t["state"]):
		"hin":
			frac = clampf(float(t["t"]) / maxf(travel_s(r), 0.01), 0.0, 1.0)
		"entladen":
			frac = 1.0
		"zurueck":
			frac = 1.0 - clampf(float(t["t"]) / maxf(travel_s(r), 0.01), 0.0, 1.0)
	var back := String(t["state"]) == "zurueck"
	var segs := path.size() - 1
	if segs <= 0:
		var n: Vector2i = path[0]
		return [Vector3(n.x * pm, 0, n.y * pm), Vector3(1, 0, 0)]
	var x := frac * segs
	var i := mini(int(floor(x)), segs - 1)
	var a: Vector2i = path[i]
	var b: Vector2i = path[i + 1]
	var pa := Vector3(a.x * pm, 0, a.y * pm)
	var pb := Vector3(b.x * pm, 0, b.y * pm)
	var dir := (pb - pa).normalized()
	if back:
		dir = -dir
	return [pa.lerp(pb, x - i), dir]


# --- Saving ----------------------------------------------------------------------

## Docks are saved by their cell, because loading rebuilds them with new ids.
func _ep_to_save(ep: Dictionary) -> Dictionary:
	var out := ep.duplicate()
	if out.has("parcel"):
		var p: Vector2i = out["parcel"]
		out["parcel"] = [p.x, p.y]
	if String(out.get("kind", "")) == "dock":
		var d := _dock(ep)
		out["cell"] = [d.cell.x, d.cell.y] if d else [-1, -1]
	return out


func _ep_from_save(d: Dictionary) -> Dictionary:
	var out := {"kind": String(d.get("kind", ""))}
	match out["kind"]:
		"city":
			out["id"] = int(d.get("id", 0))
		"mine", "hub":
			out["parcel"] = Vector2i(int(d["parcel"][0]), int(d["parcel"][1]))
		"dock":
			out["plot"] = int(d["plot"])
			out["dock"] = -1
			var plot := world.plot_by_id(int(d["plot"]))
			var c: Array = d.get("cell", [-1, -1])
			var dk: SimDock = plot.ground().dock_at(Vector2i(int(c[0]), int(c[1]))) if plot else null
			if dk:
				out["dock"] = dk.id
	return out


## Routes and how many trucks each has (loads on the way are not kept).
func to_list() -> Array:
	var out := []
	for r in routes:
		out.append({"mode": mode_of(r), "from": _ep_to_save(r["from"]), "to": _ep_to_save(r["to"]), "trucks": (r["trucks"] as Array).size(), "moved": r["moved"]})
	return out


## Restores routes from [method to_list] (no money changes).
func from_list(list: Array) -> void:
	routes.clear()
	for e: Dictionary in list:
		var r := {"id": _next_route, "mode": String(e.get("mode", MODE_TRUCK)), "from": _ep_from_save(e["from"]), "to": _ep_from_save(e["to"]), "path": [] as Array[Vector2i],
			"length_m": 0.0, "trucks": [] as Array[Dictionary], "moved": float(e.get("moved", 0.0)), "meter": RateMeter.new(300.0, world.time)}
		_next_route += 1
		for i in int(e.get("trucks", 1)):
			(r["trucks"] as Array).append(_new_truck())
		routes.append(r)
		_update_path(r)
	_mark_docks()
