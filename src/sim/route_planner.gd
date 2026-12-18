class_name RoutePlanner
extends RefCounted
## Automatic route planner (Phase 2): for two endpoints it finds the way over
## the road and rail network, counts what is still missing (new road or rail
## segments), how many vehicles the source needs, and what all that costs.
## Nothing is built until [method apply] is called. Criterion: shortest
## travel time, so fewest segments; among equal ways the one that reuses
## the most existing segments.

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


## The plan for one [param mode].
func plan(from: Dictionary, to: Dictionary, mode: String) -> Dictionary:
	var fleet := world.fleet
	var p := {"mode": mode, "vehicle": "Zug" if mode == TruckFleet.MODE_TRAIN else "Lkw", "error": "",
		"segments": [] as Array[Vector3i], "new_count": 0, "reused_count": 0, "nodes": [] as Array[Vector2i],
		"length_m": 0.0, "travel_s": 0.0, "cycle_s": 0.0, "vehicles": 1, "per_vehicle_per_min": 0.0,
		"source_per_min": 0.0, "infra_cost": 0.0, "vehicle_cost": 0.0, "total_cost": 0.0, "affordable": true}
	var err := fleet.endpoint_error(from, to, mode)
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
