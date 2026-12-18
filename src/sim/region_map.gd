class_name RegionMap
extends RefCounted
## Phase 1: the map region (level 2) as parcels. Every parcel has a terrain
## from region.json, can be bought (land grid) and can carry one site: a
## factory plot (big ones span several parcels) or a Förderanlage on a
## resource deposit. Roads run on the parcel borders: a segment is
## Vector3i(x, y, d), d = 0 from corner (x, y) to (x + 1, y), d = 1 from
## (x, y) to (x, y + 1). Pure data, no nodes.
## Parcel p covers the cells [p * parcel_cells, (p + 1) * parcel_cells).

const EDGE_H := 0   ## segment along the top border of parcel (x, y)
const EDGE_V := 1   ## segment along the left border of parcel (x, y)

var cfg: Dictionary
var size := Vector2i.ZERO            ## parcels across and down
var parcel_cells := 24
var terrain_keys: Array[String] = [] ## one terrain key per parcel, row by row
var terrain_defs: Dictionary = {}    ## key -> terrain dict
var owned: Dictionary = {}           ## Vector2i parcel -> true
var sites: Dictionary = {}           ## Vector2i parcel -> plot id standing there
var city_parcels: Array[Vector2i] = []   ## parcels of all cities
var cities: Array = []               ## one per town: {"parcels": Array[Vector2i], "center": Vector2 (parcels), "site": [Vector2i, int]}
var _city_of: Dictionary = {}        ## Vector2i parcel -> city id
var deposits: Dictionary = {}        ## Vector2i parcel -> {"product", "rate_per_min"} (all of them, found or not)
var known: Dictionary = {}           ## Vector2i parcel -> true: deposits found by scouts (see [method is_known])
var mines: Dictionary = {}           ## Vector2i parcel -> SimMine
var roads: Dictionary = {}           ## Vector3i segment -> true
var rails: Dictionary = {}           ## Vector3i segment -> true (railway, Phase 2; own network like roads, may share a border with a road)
var power_lines: Dictionary = {}     ## Vector3i segment -> true (own network, may share a border with a road)
var hubs: Dictionary = {}            ## Vector2i parcel -> SimHub (Umladestellen)
var plants: Dictionary = {}          ## Vector2i parcel -> {"type", "name"} (power plants)


func _init(config: Dictionary) -> void:
	cfg = config
	parcel_cells = int(cfg.get("parcel_cells", 24))
	terrain_defs = cfg.get("terrain", {})
	var rows: Array = cfg.get("map", [])
	size = Vector2i(0, rows.size())
	for r: String in rows:
		size.x = maxi(size.x, r.length())
	for y in size.y:
		var row: String = rows[y]
		for x in size.x:
			var k := row[x] if x < row.length() else "."
			if not terrain_defs.has(k):
				k = "."
			terrain_keys.append(k)
			if String(terrain_defs.get(k, {}).get("id", "")) == "stadt":
				city_parcels.append(Vector2i(x, y))
	for d: Dictionary in cfg.get("deposits", []):
		var pp: Array = d.get("parcel", [0, 0])
		deposits[Vector2i(int(pp[0]), int(pp[1]))] = {"product": String(d.get("product", "")), "rate_per_min": float(d.get("rate_per_min", 60.0))}
	_find_cities()
	if cfg.has("scout"):
		reveal_near_town()
	else:
		reveal_all()   # no scouts in the data: everything is known


## Groups the city parcels into towns: touching parcels (also diagonally)
## are one town. Towns are numbered in reading order of their first parcel.
func _find_cities() -> void:
	for start in city_parcels:
		if _city_of.has(start):
			continue
		var id := cities.size()
		var members: Array[Vector2i] = []
		var todo: Array[Vector2i] = [start]
		_city_of[start] = id
		while not todo.is_empty():
			var c: Vector2i = todo.pop_back()
			members.append(c)
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var n := c + Vector2i(dx, dy)
					if not _city_of.has(n) and terrain_id(n) == "stadt":
						_city_of[n] = id
						todo.append(n)
		var sum := Vector2.ZERO
		var lo := members[0]
		var hi := members[0]
		for c in members:
			sum += Vector2(c) + Vector2(0.5, 0.5)
			lo = Vector2i(mini(lo.x, c.x), mini(lo.y, c.y))
			hi = Vector2i(maxi(hi.x, c.x), maxi(hi.y, c.y))
		cities.append({"parcels": members, "center": sum / members.size(), "site": [lo, maxi(hi.x - lo.x, hi.y - lo.y) + 1]})


## True when the deposit on [param p] is found (and so shown, priced, buildable).
func is_known(p: Vector2i) -> bool:
	return deposits.has(p) and known.has(p)


## Marks the deposit on [param p] as found. Returns true when it was new.
func reveal(p: Vector2i) -> bool:
	if not deposits.has(p) or known.has(p):
		return false
	known[p] = true
	return true


## Finds every deposit (tests, old saves, debugging).
func reveal_all() -> void:
	for p: Vector2i in deposits:
		known[p] = true


## Finds the deposits within `scout.start_known_radius_parcels` of the first town (the start help).
func reveal_near_town() -> void:
	var r := float(cfg.get("scout", {}).get("start_known_radius_parcels", 0.0))
	if cities.is_empty() or r <= 0.0:
		return
	for p: Vector2i in deposits:
		if (Vector2(p) + Vector2(0.5, 0.5)).distance_to(cities[0]["center"]) <= r:
			known[p] = true


## Finds the deposits whose parcel middle lies within [param radius] parcels of
## [param pos] (in parcels). Returns the parcels newly found.
func reveal_around(pos: Vector2, radius: float) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for p: Vector2i in deposits:
		if not known.has(p) and (Vector2(p) + Vector2(0.5, 0.5)).distance_to(pos) <= radius:
			known[p] = true
			out.append(p)
	return out


## Id of the town that parcel [param p] belongs to, or -1.
func city_at(p: Vector2i) -> int:
	return int(_city_of.get(p, -1))


## Top-left parcel and span of town [param id] (a square around its parcels), as [Vector2i, int].
func city_site(id: int = 0) -> Array:
	if id < 0 or id >= cities.size():
		return [Vector2i.ZERO, 0]
	return cities[id]["site"]


## Name of town [param id] from the data ("cities" list, else "city_name").
func city_name(id: int) -> String:
	var own: Array = cfg.get("cities", [])
	if id >= 0 and id < own.size() and (own[id] as Dictionary).has("name"):
		return String(own[id]["name"])
	return String(cfg.get("city_name", "Stadt")) if id == 0 else "Stadt %d" % (id + 1)


## Middle of town [param id] in parcels.
func city_center(id: int = 0) -> Vector2:
	return cities[id]["center"] if id >= 0 and id < cities.size() else Vector2.ZERO


func in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < size.x and p.y < size.y


## Terrain dictionary of parcel [param p] (empty outside the map).
func terrain(p: Vector2i) -> Dictionary:
	if not in_bounds(p):
		return {}
	return terrain_defs.get(terrain_keys[p.y * size.x + p.x], {})


func terrain_id(p: Vector2i) -> String:
	return String(terrain(p).get("id", ""))


func buildable(p: Vector2i) -> bool:
	return bool(terrain(p).get("buildable", false))


## Parcel that contains the world cell [param cell].
func parcel_of_cell(cell: Vector2i) -> Vector2i:
	return Vector2i(floori(float(cell.x) / parcel_cells), floori(float(cell.y) / parcel_cells))


## Size of the whole region in cells.
func cells() -> Vector2i:
	return size * parcel_cells


## Distance from parcel [param p] to the middle of the nearest town, in parcels.
func city_distance(p: Vector2i) -> float:
	var best := INF
	for c: Dictionary in cities:
		best = minf(best, (Vector2(p) + Vector2(0.5, 0.5)).distance_to(c["center"]))
	return best


## Fixed price of parcel [param p] (0 if it cannot be bought).
func price(p: Vector2i) -> float:
	if not buildable(p):
		return 0.0
	var land: Dictionary = cfg.get("land", {})
	var base := float(land.get("base_price", 10000.0)) * float(terrain(p).get("price_factor", 1.0))
	var radius := float(land.get("city_radius_parcels", 6.0))
	var near := maxf(0.0, 1.0 - city_distance(p) / radius) if radius > 0.0 else 0.0
	var bonus := float(land.get("deposit_bonus", 0.5)) if is_known(p) else 0.0
	return round(base * (1.0 + float(land.get("city_bonus", 1.0)) * near + bonus) / 100.0) * 100.0


## Why parcel [param p] cannot be bought, or "".
func buy_error(p: Vector2i) -> String:
	if not in_bounds(p):
		return "Ausserhalb der Karte"
	if owned.has(p):
		return "Gehört dir schon"
	if not buildable(p):
		return "%s lässt sich nicht kaufen" % String(terrain(p).get("name", "Dieses Gelände"))
	return ""


## Why parcel [param p] cannot be sold back, or "".
func sell_error(p: Vector2i) -> String:
	if not owned.has(p):
		return "Gehört dir nicht"
	if sites.has(p) or mines.has(p) or plants.has(p) or hubs.has(p):
		return "Erst abreissen, was darauf steht"
	return ""


## Parcels a site of [param span]×[param span] parcels at top-left [param p]
## would cover.
static func span_parcels(p: Vector2i, span: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for dy in span:
		for dx in span:
			out.append(p + Vector2i(dx, dy))
	return out


## Why a site of [param span] parcels cannot go at [param p], or "".
func site_error(p: Vector2i, span: int) -> String:
	for q in span_parcels(p, span):
		if not in_bounds(q):
			return "Ausserhalb der Karte"
		if not owned.has(q):
			return "Erst das Land kaufen" if span == 1 else "Braucht %d×%d eigene Parzellen" % [span, span]
		if sites.has(q) or mines.has(q) or plants.has(q) or hubs.has(q):
			return "Hier steht schon etwas"
	return ""


## Why a Förderanlage cannot go on parcel [param p], or "".
func mine_error(p: Vector2i) -> String:
	if not is_known(p):
		return "Hier gibt es kein Vorkommen"
	if not owned.has(p):
		return "Erst das Land kaufen"
	if sites.has(p) or mines.has(p) or plants.has(p) or hubs.has(p):
		return "Hier steht schon etwas"
	return ""


## Why a power plant cannot go on parcel [param p], or "".
func plant_error(p: Vector2i) -> String:
	if not in_bounds(p):
		return "Ausserhalb der Karte"
	if not owned.has(p):
		return "Erst das Land kaufen"
	if sites.has(p) or mines.has(p) or plants.has(p) or hubs.has(p):
		return "Hier steht schon etwas"
	return ""


## Why a Umladestelle cannot go on parcel [param p], or "".
func hub_error(p: Vector2i) -> String:
	return plant_error(p)


## Why a power line cannot go on segment [param seg], or "".
func power_line_error(seg: Vector3i) -> String:
	var nodes := segment_nodes(seg)
	if seg.z < 0 or not node_in_bounds(nodes[0]) or not node_in_bounds(nodes[1]):
		return "Ausserhalb der Karte"
	if power_lines.has(seg):
		return "Hier ist schon eine Stromleitung"
	return ""


## Corner nodes at the border of the site (span parcels at p) that touch a
## power line. Empty when no line touches the site.
func site_power_nodes(p: Vector2i, span: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for seg in site_edges(p, span):
		if power_lines.has(seg):
			for n in segment_nodes(seg):
				if not out.has(n):
					out.append(n)
	return out


# --- Roads -------------------------------------------------------------------

## Parcels on both sides of road segment [param seg] (some may be outside).
static func segment_parcels(seg: Vector3i) -> Array[Vector2i]:
	if seg.z == EDGE_H:
		return [Vector2i(seg.x, seg.y), Vector2i(seg.x, seg.y - 1)]
	return [Vector2i(seg.x, seg.y), Vector2i(seg.x - 1, seg.y)]


## The two corner nodes of segment [param seg].
static func segment_nodes(seg: Vector3i) -> Array[Vector2i]:
	var a := Vector2i(seg.x, seg.y)
	return [a, a + (Vector2i(1, 0) if seg.z == EDGE_H else Vector2i(0, 1))]


## Segment between two neighbouring corner nodes (or z = -1 if they are not neighbours).
static func segment_between(a: Vector2i, b: Vector2i) -> Vector3i:
	var d := b - a
	match d:
		Vector2i(1, 0):
			return Vector3i(a.x, a.y, EDGE_H)
		Vector2i(-1, 0):
			return Vector3i(b.x, b.y, EDGE_H)
		Vector2i(0, 1):
			return Vector3i(a.x, a.y, EDGE_V)
		Vector2i(0, -1):
			return Vector3i(b.x, b.y, EDGE_V)
	return Vector3i(0, 0, -1)


func node_in_bounds(n: Vector2i) -> bool:
	return n.x >= 0 and n.y >= 0 and n.x <= size.x and n.y <= size.y


## Why a road cannot go on segment [param seg], or "".
func road_error(seg: Vector3i) -> String:
	var nodes := segment_nodes(seg)
	if seg.z < 0 or not node_in_bounds(nodes[0]) or not node_in_bounds(nodes[1]):
		return "Ausserhalb der Karte"
	if roads.has(seg):
		return "Hier ist schon eine Strasse"
	for q in segment_parcels(seg):
		var tid := terrain_id(q)
		if tid == "wasser" or tid == "berg":
			return "Keine Strasse am See oder am Berg"
	return ""


## Why a railway cannot go on segment [param seg], or "" (like roads: not at lake or mountain).
func rail_error(seg: Vector3i) -> String:
	var nodes := segment_nodes(seg)
	if seg.z < 0 or not node_in_bounds(nodes[0]) or not node_in_bounds(nodes[1]):
		return "Ausserhalb der Karte"
	if rails.has(seg):
		return "Hier ist schon ein Gleis"
	for q in segment_parcels(seg):
		var tid := terrain_id(q)
		if tid == "wasser" or tid == "berg":
			return "Kein Gleis am See oder am Berg"
	return ""


## Border segments around a site of [param span] parcels at [param p].
static func site_edges(p: Vector2i, span: int) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	for i in span:
		out.append(Vector3i(p.x + i, p.y, EDGE_H))
		out.append(Vector3i(p.x + i, p.y + span, EDGE_H))
		out.append(Vector3i(p.x, p.y + i, EDGE_V))
		out.append(Vector3i(p.x + span, p.y + i, EDGE_V))
	return out


## Road nodes at the border of the site (span parcels at p): where a truck
## can stop. Empty when no road touches the site.
func site_road_nodes(p: Vector2i, span: int, rail: bool = false) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var net: Dictionary = rails if rail else roads
	for seg in site_edges(p, span):
		if net.has(seg):
			for n in segment_nodes(seg):
				if not out.has(n):
					out.append(n)
	return out


func site_connected(p: Vector2i, span: int, rail: bool = false) -> bool:
	return not site_road_nodes(p, span, rail).is_empty()


## Corner nodes reachable over one road (or, with [param rail], railway) segment from [param n].
func road_neighbours(n: Vector2i, rail: bool = false) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var net: Dictionary = rails if rail else roads
	for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if net.has(segment_between(n, n + d)):
			out.append(n + d)
	return out


## Shortest road path (corner nodes) from any of [param from] to any of
## [param to]; empty when they are not connected.
func road_path(from: Array[Vector2i], to: Array[Vector2i], rail: bool = false) -> Array[Vector2i]:
	var prev := {}
	var queue: Array[Vector2i] = []
	for n in from:
		prev[n] = n
		queue.append(n)
	var head := 0
	while head < queue.size():
		var n := queue[head]
		head += 1
		if to.has(n):
			var path: Array[Vector2i] = [n]
			while prev[n] != n:
				n = prev[n]
				path.push_front(n)
			return path
		for m in road_neighbours(n, rail):
			if not prev.has(m):
				prev[m] = n
				queue.append(m)
	return []


## Cell origin for a plot of [param plot_size] cells centred on the
## [param span]×[param span] parcels at [param p].
func plot_origin(p: Vector2i, span: int, plot_size: Vector2i) -> Vector2i:
	var area := span * parcel_cells
	return p * parcel_cells + Vector2i((area - plot_size.x) / 2, (area - plot_size.y) / 2)


func set_site(p: Vector2i, span: int, plot_id: int) -> void:
	for q in span_parcels(p, span):
		sites[q] = plot_id


func clear_site(plot_id: int) -> void:
	for q: Vector2i in sites.keys():
		if int(sites[q]) == plot_id:
			sites.erase(q)


## Top-left parcel of the site of plot [param plot_id] (or (-1, -1)).
func site_parcel(plot_id: int) -> Vector2i:
	var best := Vector2i(-1, -1)
	for q: Vector2i in sites:
		if int(sites[q]) == plot_id and (best.x < 0 or q.y < best.y or (q.y == best.y and q.x < best.x)):
			best = q
	return best
