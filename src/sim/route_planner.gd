class_name RoutePlanner
extends RefCounted
## Automatic route planner (Phase 2): for two endpoints it finds the way over
## the road and rail network, counts what is still missing (new road or rail
## segments), how many vehicles the source needs, and what all that costs.
## Nothing is built until [method apply] is called. Criterion: shortest
## travel time, so fewest segments; among equal ways the one that reuses
## the most existing segments.

const MODE_MULTI := "multi"   ## plan mode: two legs with a change at a Umladestelle
const OLD_COST := 1000        ## search weight of a segment that exists already
const NEW_COST := 1001        ## … and of one that would have to be built

var world: WorldSim


func _init(w: WorldSim) -> void:
	world = w


## One plan per available mode ("lkw", plus "zug" when the game has trains),
## best first (shortest travel time among the possible ones, then cheapest).
## Each plan: {"mode", "vehicle", "error" ("" = possible), "segments" (new ones),
## "new_count", "reused_count", "nodes", "length_m", "travel_s", "cycle_s",
## "vehicles", "per_vehicle_per_min", "source_per_min", "infra_cost",
## "vehicle_cost", "total_cost", "affordable"}.
func plan_all(from: Dictionary, to: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	out.append(plan(from, to, TruckFleet.MODE_TRUCK))
	if world.has_trains():
		out.append(plan(from, to, TruckFleet.MODE_TRAIN))
		out.append_array(plan_multi(from, to))
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ao: bool = String(a["error"]).is_empty()
		var bo: bool = String(b["error"]).is_empty()
		if ao != bo:
			return ao
		if not ao:
			return false
		if not is_equal_approx(float(a["travel_s"]), float(b["travel_s"])):
			return float(a["travel_s"]) < float(b["travel_s"])
		return float(a["total_cost"]) < float(b["total_cost"]))
	return out


## The plan for one [param mode]. [param source_override] (pallets/min, when
## 0 or more) replaces the source rate (the second leg of a multi-modal plan
## carries what the first one brings); [param allow_existing] skips the
## "this route exists already" check (a leg that is there already).
func plan(from: Dictionary, to: Dictionary, mode: String, source_override: float = -1.0, allow_existing: bool = false) -> Dictionary:
	var fleet := world.fleet
	var p := {"mode": mode, "vehicle": "Zug" if mode == TruckFleet.MODE_TRAIN else "Lkw", "error": "",
		"segments": [] as Array[Vector3i], "new_count": 0, "reused_count": 0, "nodes": [] as Array[Vector2i],
		"length_m": 0.0, "travel_s": 0.0, "cycle_s": 0.0, "vehicles": 1, "per_vehicle_per_min": 0.0,
		"source_per_min": 0.0, "infra_cost": 0.0, "vehicle_cost": 0.0, "total_cost": 0.0, "affordable": true}
	var err := fleet.endpoint_error(from, to, mode, not allow_existing)
	if not err.is_empty():
		p["error"] = err
		return p
	var rail := mode == TruckFleet.MODE_TRAIN
	var a := fleet.endpoint_site(from)
	var b := fleet.endpoint_site(to)
	if int(a[1]) == 0 or int(b[1]) == 0:
		p["error"] = "Start oder Ziel gibt es nicht mehr"
		return p
	var found := _search(a[0], int(a[1]), b[0], int(b[1]), rail)
	if found.is_empty():
		p["error"] = "Kein Weg: See oder Berg im Weg"
		return p
	p["segments"] = found["segments"]
	p["nodes"] = found["nodes"]
	p["new_count"] = (found["segments"] as Array).size()
	p["reused_count"] = maxi(0, (found["nodes"] as Array).size() - 1) - _new_on_path(found)
	var seg_cost := world.rail_cost() if rail else world.road_cost()
	p["infra_cost"] = seg_cost * float(p["new_count"])
	# Vehicle numbers from a stand-in route with one vehicle.
	var pm := world.region.parcel_cells * VisualFactory.CELL
	var stand_in := {"mode": mode, "from": from, "to": to, "trucks": [{}], "length_m": float((found["nodes"] as Array).size()) * pm}
	if source_override >= 0.0:
		stand_in["source_override"] = source_override
	p["length_m"] = stand_in["length_m"]
	p["travel_s"] = fleet.travel_s(stand_in)
	p["cycle_s"] = fleet.cycle_s(stand_in)
	p["per_vehicle_per_min"] = fleet.capacity_per_min(stand_in)
	p["source_per_min"] = fleet.source_per_min(stand_in)
	var n := 1
	if float(p["per_vehicle_per_min"]) > 0.0 and float(p["source_per_min"]) > 0.0:
		n = clampi(ceili(float(p["source_per_min"]) / float(p["per_vehicle_per_min"]) - 0.001), 1, max_vehicles())
	p["vehicles"] = n
	p["vehicle_cost"] = fleet.truck_cost(stand_in) * n
	p["total_cost"] = float(p["infra_cost"]) + float(p["vehicle_cost"])
	p["affordable"] = world.can_pay(float(p["total_cost"]))
	return p


## Sets the vehicle count of plan [param p] to [param n] (1 to the maximum) and
## recomputes costs.
func set_vehicles(p: Dictionary, n: int) -> void:
	if String(p["mode"]) == MODE_MULTI:
		return
	p["vehicles"] = clampi(n, 1, max_vehicles())
	p["vehicle_cost"] = world.fleet.truck_cost({"mode": p["mode"]}) * int(p["vehicles"])
	p["total_cost"] = float(p["infra_cost"]) + float(p["vehicle_cost"])
	p["affordable"] = world.can_pay(float(p["total_cost"]))


## Builds the missing segments and buys the vehicles of [param p] (a plan
## from [method plan], optionally with "vehicles" changed by the player).
## Returns [route or {}, error].
func apply(p: Dictionary, from: Dictionary, to: Dictionary) -> Array:
	if not String(p["error"]).is_empty():
		return [{}, String(p["error"])]
	if String(p["mode"]) == MODE_MULTI:
		return _apply_multi(p)
	var mode := String(p["mode"])
	var rail := mode == TruckFleet.MODE_TRAIN
	var err := world.fleet.endpoint_error(from, to, mode)
	if not err.is_empty():
		return [{}, err]
	var n := maxi(1, int(p["vehicles"]))
	var seg_cost := world.rail_cost() if rail else world.road_cost()
	var cost := seg_cost * float((p["segments"] as Array).size()) + world.fleet.truck_cost({"mode": mode}) * n
	if not world.can_pay(cost):
		return [{}, "Nicht genug Geld: der Plan kostet %s" % WorldSim.format_money(cost)]
	var net: Dictionary = world.region.rails if rail else world.region.roads
	for seg: Vector3i in p["segments"]:
		var e := world.region.rail_error(seg) if rail else world.region.road_error(seg)
		if not e.is_empty():
			return [{}, e]
	for seg: Vector3i in p["segments"]:
		net[seg] = true
		world.pay(seg_cost, "bau")
	world.plots_changed.emit()
	var res: Array = world.fleet.add_route(from, to, mode)
	if not String(res[1]).is_empty():
		return res
	for i in n - 1:
		world.fleet.add_truck(res[0])
	return res


# --- Multi-modal (Umladestelle) ------------------------------------------------

## Plans that change between lorry and train at a Umladestelle: over each
## existing hub and, when there is own land free, one new hub where the detour
## is smallest, in both orders (Lkw → Zug and Zug → Lkw). Returns the fastest
## and the cheapest possible one. Nothing is built.
func plan_multi(from: Dictionary, to: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not world.has_trains():
		return out
	var reg := world.region
	var a := world.fleet.endpoint_site(from)
	var b := world.fleet.endpoint_site(to)
	if int(a[1]) == 0 or int(b[1]) == 0:
		return out
	var hubs: Array[Dictionary] = []   ## {"parcel", "new"}
	for hp: Vector2i in reg.hubs:
		hubs.append({"parcel": hp, "new": false})
	var best_new := Vector2i(-1, -1)
	var best_detour := 1 << 30
	for q: Vector2i in reg.owned:
		if not reg.hub_error(q).is_empty():
			continue
		var detour := absi(q.x - a[0].x) + absi(q.y - a[0].y) + absi(q.x - b[0].x) + absi(q.y - b[0].y)
		if detour < best_detour:
			best_detour = detour
			best_new = q
	if best_new.x >= 0:
		hubs.append({"parcel": best_new, "new": true})
	var all: Array[Dictionary] = []
	for h: Dictionary in hubs:
		var hp: Vector2i = h["parcel"]
		var phantom := bool(h["new"])
		if phantom:
			reg.hubs[hp] = world.restore_hub_detached(hp)
		var ep := {"kind": "hub", "parcel": hp}
		for modes: Array in [[TruckFleet.MODE_TRUCK, TruckFleet.MODE_TRAIN], [TruckFleet.MODE_TRAIN, TruckFleet.MODE_TRUCK]]:
			var mp := _multi_plan(from, to, ep, String(modes[0]), String(modes[1]), phantom)
			if String(mp["error"]).is_empty():
				all.append(mp)
		if phantom:
			reg.hubs.erase(hp)
	if all.is_empty():
		return out
	var fastest := all[0]
	var cheapest := all[0]
	for mp in all:
		if float(mp["travel_s"]) < float(fastest["travel_s"]) - 0.001:
			fastest = mp
		if float(mp["total_cost"]) < float(cheapest["total_cost"]) - 0.001:
			cheapest = mp
	out.append(fastest)
	if not is_same(cheapest, fastest):
		out.append(cheapest)
	return out


## One two-leg plan over hub [param ep] with [param m1] from the start and
## [param m2] on to the target.
func _multi_plan(from: Dictionary, to: Dictionary, ep: Dictionary, m1: String, m2: String, new_hub: bool) -> Dictionary:
	var fleet := world.fleet
	var mp := {"mode": MODE_MULTI, "vehicle": "%s → %s" % [fleet.vehicle_name({"mode": m1}), fleet.vehicle_name({"mode": m2})],
		"error": "", "legs": [] as Array[Dictionary], "hub": ep, "new_hub": new_hub, "hub_cost": world.hub_cost() if new_hub else 0.0,
		"segments": [] as Array[Vector3i], "rail_segments": [] as Array[Vector3i], "new_count": 0, "reused_count": 0,
		"length_m": 0.0, "travel_s": 0.0, "vehicles": 0, "per_vehicle_per_min": 0.0, "source_per_min": 0.0,
		"infra_cost": 0.0, "vehicle_cost": 0.0, "total_cost": 0.0, "affordable": true}
	var l1 := plan(from, ep, m1, -1.0, true)
	if not String(l1["error"]).is_empty():
		mp["error"] = String(l1["error"])
		return mp
	var l2 := plan(ep, to, m2, float(l1["source_per_min"]), true)
	if not String(l2["error"]).is_empty():
		mp["error"] = String(l2["error"])
		return mp
	l1["from"] = from
	l1["to"] = ep
	l2["from"] = ep
	l2["to"] = to
	var cap := 1.0e9
	for leg: Dictionary in [l1, l2]:
		var ex := fleet.find_route(leg["from"], leg["to"], String(leg["mode"]))
		leg["existing"] = not ex.is_empty()
		if not ex.is_empty():
			# The route is there: it keeps its vehicles, nothing to buy.
			leg["vehicles"] = 0
			leg["vehicle_cost"] = 0.0
			leg["total_cost"] = float(leg["infra_cost"])
			cap = minf(cap, fleet.capacity_per_min(ex))
		else:
			cap = minf(cap, float(leg["per_vehicle_per_min"]) * int(leg["vehicles"]))
		(mp["legs"] as Array).append(leg)
		(mp["rail_segments"] if leg["mode"] == TruckFleet.MODE_TRAIN else mp["segments"]).append_array(leg["segments"])
		mp["new_count"] = int(mp["new_count"]) + int(leg["new_count"])
		mp["reused_count"] = int(mp["reused_count"]) + int(leg["reused_count"])
		mp["length_m"] = float(mp["length_m"]) + float(leg["length_m"])
		mp["travel_s"] = float(mp["travel_s"]) + float(leg["travel_s"])
		mp["vehicles"] = int(mp["vehicles"]) + int(leg["vehicles"])
		mp["infra_cost"] = float(mp["infra_cost"]) + float(leg["infra_cost"])
		mp["vehicle_cost"] = float(mp["vehicle_cost"]) + float(leg["vehicle_cost"])
	# Waiting for the change: unload at the hub, then load the next vehicle.
	mp["travel_s"] = float(mp["travel_s"]) + float(fleet.vcfg({"mode": m1}).get("unload_s", 8.0)) + float(fleet.vcfg({"mode": m2}).get("load_s", 8.0))
	mp["source_per_min"] = float(l1["source_per_min"])
	mp["per_vehicle_per_min"] = cap
	mp["total_cost"] = float(mp["infra_cost"]) + float(mp["vehicle_cost"]) + float(mp["hub_cost"])
	mp["affordable"] = world.can_pay(float(mp["total_cost"]))
	return mp


func _apply_multi(p: Dictionary) -> Array:
	var hp: Vector2i = p["hub"]["parcel"]
	var reg := world.region
	if bool(p["new_hub"]) and not reg.hubs.has(hp):
		var e := reg.hub_error(hp)
		if not e.is_empty():
			return [{}, e]
	elif not bool(p["new_hub"]) and not reg.hubs.has(hp):
		return [{}, "Die Umladestelle gibt es nicht mehr"]
	if not world.can_pay(float(p["total_cost"])):
		return [{}, "Nicht genug Geld: der Plan kostet %s" % WorldSim.format_money(float(p["total_cost"]))]
	if bool(p["new_hub"]):
		var he := world.build_hub(hp)
		if not he.is_empty():
			return [{}, he]
	var last := [{}, ""]
	for leg: Dictionary in p["legs"]:
		if bool(leg["existing"]):
			# Only the missing track or road, no new route.
			var net: Dictionary = reg.rails if leg["mode"] == TruckFleet.MODE_TRAIN else reg.roads
			var seg_cost := world.rail_cost() if leg["mode"] == TruckFleet.MODE_TRAIN else world.road_cost()
			for seg: Vector3i in leg["segments"]:
				net[seg] = true
				world.pay(seg_cost, "bau")
			world.plots_changed.emit()
			continue
		last = apply(leg, leg["from"], leg["to"])
		if not String(last[1]).is_empty():
			return last
	return last


## Most vehicles one plan suggests (region.json "planner" → "max_vehicles").
func max_vehicles() -> int:
	return int(world.region.cfg.get("planner", {}).get("max_vehicles", 12))


# --- Search ------------------------------------------------------------------

## Segments of the found path that are new (start/end edge segments are not
## counted here: they are not between path nodes).
func _new_on_path(found: Dictionary) -> int:
	var c := 0
	var nodes: Array = found["nodes"]
	var segs: Array = found["segments"]
	for i in range(nodes.size() - 1):
		if segs.has(RegionMap.segment_between(nodes[i], nodes[i + 1])):
			c += 1
	return c


## Cheapest way between two sites as {"nodes", "segments" (new)}, or {}.
## Starts at the road nodes of the first site (or at a new edge segment when
## none touches it) and ends the same way at the second.
func _search(pa: Vector2i, sa: int, pb: Vector2i, sb: int, rail: bool) -> Dictionary:
	var reg := world.region
	var net: Dictionary = reg.rails if rail else reg.roads
	var w := reg.size.x + 1
	var h := reg.size.y + 1
	var inf := 1 << 30
	var dist := PackedInt32Array()
	dist.resize(w * h)
	dist.fill(inf)
	var prev := PackedInt32Array()
	prev.resize(w * h)
	prev.fill(-1)
	var start_seg := {}   ## node index -> new edge segment the start needs
	var starts := _site_ends(pa, sa, rail)
	if starts.is_empty():
		return {}
	for s: Dictionary in starts:
		var i := _idx(s["node"], w)
		if int(s["cost"]) < dist[i]:
			dist[i] = int(s["cost"])
			prev[i] = i
			if s.has("seg"):
				start_seg[i] = s["seg"]
			else:
				start_seg.erase(i)
	var goals := {}
	for g: Dictionary in _site_ends(pb, sb, rail):
		var gi := _idx(g["node"], w)
		if not goals.has(gi) or int(g["cost"]) < int(goals[gi]["cost"]):
			goals[gi] = g
	if goals.is_empty():
		return {}
	var done := PackedByteArray()
	done.resize(w * h)
	while true:
		var best := -1
		var best_d := inf
		for i in w * h:
			if done[i] == 0 and dist[i] < best_d:
				best_d = dist[i]
				best = i
		if best < 0:
			break
		done[best] = 1
		var n := Vector2i(best % w, best / w)
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var m := n + d
			if not reg.node_in_bounds(m):
				continue
			var seg := RegionMap.segment_between(n, m)
			var c := OLD_COST
			if not net.has(seg):
				var e := reg.rail_error(seg) if rail else reg.road_error(seg)
				if not e.is_empty():
					continue
				c = NEW_COST
			var mi := _idx(m, w)
			if dist[mi] > best_d + c:
				dist[mi] = best_d + c
				prev[mi] = best
				start_seg.erase(mi)
	var pick := -1
	var pick_cost := inf
	for gi: int in goals:
		if dist[gi] < inf and dist[gi] + int(goals[gi]["cost"]) < pick_cost:
			pick_cost = dist[gi] + int(goals[gi]["cost"])
			pick = gi
	if pick < 0:
		return {}
	var nodes: Array[Vector2i] = []
	var i := pick
	while true:
		nodes.push_front(Vector2i(i % w, i / w))
		if prev[i] == i:
			break
		i = prev[i]
	var segs: Array[Vector3i] = []
	for k in range(nodes.size() - 1):
		var sg := RegionMap.segment_between(nodes[k], nodes[k + 1])
		if not net.has(sg) and not segs.has(sg):
			segs.append(sg)
	if start_seg.has(i) and not segs.has(start_seg[i]):
		segs.append(start_seg[i])
	var end_g: Dictionary = goals[pick]
	if end_g.has("seg") and not segs.has(end_g["seg"]) and not net.has(end_g["seg"]):
		segs.append(end_g["seg"])
	return {"nodes": nodes, "segments": segs}


## Where a path may begin or end at a site: its road nodes when it is
## connected, else both nodes of each buildable edge segment (cost of building it).
func _site_ends(p: Vector2i, span: int, rail: bool) -> Array[Dictionary]:
	var reg := world.region
	var out: Array[Dictionary] = []
	for n in reg.site_road_nodes(p, span, rail):
		out.append({"node": n, "cost": 0})
	if not out.is_empty():
		return out
	for seg in RegionMap.site_edges(p, span):
		var e := reg.rail_error(seg) if rail else reg.road_error(seg)
		if not e.is_empty():
			continue
		for n in RegionMap.segment_nodes(seg):
			out.append({"node": n, "cost": NEW_COST, "seg": seg})
	return out


static func _idx(n: Vector2i, w: int) -> int:
	return n.y * w + n.x
