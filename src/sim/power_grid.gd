class_name PowerGrid
extends RefCounted
## Phase 1: the power network of the region (concept "Strom & Energieversorgung").
## Power lines run on parcel borders like roads but form their own network.
## A factory is connected when a line touches its border; all machines inside
## share that connection. Each network gets power from its plants and, when it
## reaches the feed point (Umspannwerk), from automatic import at a fixed
## price; surplus there is sold at a lower price. A network without the feed
## point and too few plants throttles its factories; a factory without any
## line gets no power and stands still. Numbers: region.json "power".

var cfg: Dictionary
var feed_node := Vector2i(-1, -1)

## Last computed state (updated by [method update]).
var plot_factor: Dictionary = {}  ## plot id -> 0..1 share of the power it needs
var plot_net: Dictionary = {}     ## plot id -> network id (-1 = no line)
var plant_net: Dictionary = {}    ## Vector2i parcel -> network id (-1 = no line)
var nets: Dictionary = {}         ## network id -> {"demand", "supply", "import", "export", "feed", "plots", "plants"}
var import_kw := 0.0
var export_kw := 0.0
var demand_kw := 0.0
var supply_kw := 0.0


func _init(config: Dictionary) -> void:
	cfg = config
	var f: Array = cfg.get("feed_node", [-1, -1])
	feed_node = Vector2i(int(f[0]), int(f[1]))


## Name of the feed point.
func feed_name() -> String:
	return String(cfg.get("feed_name", "Umspannwerk"))


func line_cost() -> float:
	return float(cfg.get("line_cost_per_segment", 600.0))


func line_upkeep() -> float:
	return float(cfg.get("line_upkeep_per_min", 0.2))


## Data of the plant type [param type] ("windrad" ...).
func plant_def(type: String) -> Dictionary:
	return cfg.get("plants", {}).get(type, {})


func plant_types() -> Array:
	return cfg.get("plants", {}).keys()


func import_price_kwh() -> float:
	return float(cfg.get("import_price_kwh", 3.0))


func export_price_kwh() -> float:
	return float(cfg.get("export_price_kwh", 2.0))


## Money per minute for importing [param kw] (kW × 1/60 h × price).
func import_cost_per_min(kw: float) -> float:
	return kw / 60.0 * import_price_kwh()


func export_income_per_min(kw: float) -> float:
	return kw / 60.0 * export_price_kwh()


## Share of its power that plot [param plot_id] got in the last update.
func factor_of(plot_id: int) -> float:
	return float(plot_factor.get(plot_id, 1.0))


## Network id of plot [param plot_id] (-1 = no line).
func net_of_plot(plot_id: int) -> int:
	return int(plot_net.get(plot_id, -1))


## Recomputes all networks from the lines, sites and plants of
## [param region] and the power the plots of [param world] draw now. Sets the
## power factor of every floor in the region.
func update(world: WorldSim) -> void:
	var region := world.region
	# 1. Union-find over corner nodes joined by lines.
	var parent := {}
	for seg: Vector3i in region.power_lines:
		var ns := RegionMap.segment_nodes(seg)
		_union(parent, ns[0], ns[1])
	# A site joins every line node at its border (the building links them).
	var plot_nodes := {}
	for p: FactoryPlot in world.plots:
		var at := region.site_parcel(p.id)
		if at.x < 0:
			continue
		var nodes := region.site_power_nodes(at, world.economy.hall_span(p.size_id))
		plot_nodes[p.id] = nodes
		for i in range(1, nodes.size()):
			_union(parent, nodes[0], nodes[i])
	var pl_nodes := {}
	for q: Vector2i in region.plants:
		var nodes := region.site_power_nodes(q, 1)
		pl_nodes[q] = nodes
		for i in range(1, nodes.size()):
			_union(parent, nodes[0], nodes[i])
	# 2. Networks with demand and supply.
	nets.clear()
	plot_net.clear()
	plant_net.clear()
	plot_factor.clear()
	var ids := {}
	var feed_root: Variant = _find(parent, feed_node) if parent.has(feed_node) else null
	for p: FactoryPlot in world.plots:
		var nodes: Array = plot_nodes.get(p.id, [])
		if nodes.is_empty():
			plot_net[p.id] = -1
			continue
		var nid := _net_id(ids, _find(parent, nodes[0]))
		plot_net[p.id] = nid
		var n := _net(nid)
		(n["plots"] as Array).append(p.id)
		if not p.edit_mode:
			n["demand"] = float(n["demand"]) + world.plot_power_kw(p).y
	for q: Vector2i in region.plants:
		var nodes: Array = pl_nodes[q]
		if nodes.is_empty():
			plant_net[q] = -1
			continue
		var nid := _net_id(ids, _find(parent, nodes[0]))
		plant_net[q] = nid
		var n := _net(nid)
		(n["plants"] as Array).append(q)
		n["supply"] = float(n["supply"]) + float(plant_def(String(region.plants[q]["type"])).get("kw", 0.0))
	if feed_root != null:
		var nid := _net_id(ids, feed_root)
		_net(nid)["feed"] = true
	# 3. Balance every network.
	import_kw = 0.0
	export_kw = 0.0
	demand_kw = 0.0
	supply_kw = 0.0
	for nid: int in nets:
		var n: Dictionary = nets[nid]
		var dem := float(n["demand"])
		var sup := float(n["supply"])
		var factor := 1.0
		if bool(n["feed"]):
			n["import"] = maxf(0.0, dem - sup)
			n["export"] = maxf(0.0, sup - dem)
		elif dem > sup:
			factor = sup / dem if dem > 0.0 else 1.0
		n["factor"] = factor
		import_kw += float(n["import"])
		export_kw += float(n["export"])
		demand_kw += dem
		supply_kw += sup
		for pid: int in n["plots"]:
			plot_factor[pid] = factor
	for p: FactoryPlot in world.plots:
		if not plot_factor.has(p.id):
			plot_factor[p.id] = 0.0
		for f: FactorySim in p.floors:
			f.power_factor = float(plot_factor[p.id])


func _net(nid: int) -> Dictionary:
	if not nets.has(nid):
		nets[nid] = {"demand": 0.0, "supply": 0.0, "import": 0.0, "export": 0.0, "feed": false, "factor": 1.0, "plots": [], "plants": []}
	return nets[nid]


func _net_id(ids: Dictionary, root: Vector2i) -> int:
	if not ids.has(root):
		ids[root] = ids.size()
	return int(ids[root])


func _find(parent: Dictionary, n: Vector2i) -> Vector2i:
	if not parent.has(n):
		parent[n] = n
		return n
	var r: Vector2i = n
	while parent[r] != r:
		r = parent[r]
	while parent[n] != r:
		var next: Vector2i = parent[n]
		parent[n] = r
		n = next
	return r


func _union(parent: Dictionary, a: Vector2i, b: Vector2i) -> void:
	var ra := _find(parent, a)
	var rb := _find(parent, b)
	if ra != rb:
		parent[rb] = ra
