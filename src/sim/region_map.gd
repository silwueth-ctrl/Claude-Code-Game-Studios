class_name RegionMap
extends RefCounted
## Phase 1: the map region (level 2) as parcels. Every parcel has a terrain
## from region.json, can be bought (land grid) and can carry one site: a
## factory plot (big ones span several parcels). Pure data, no nodes.
## Parcel p covers the cells [p * parcel_cells, (p + 1) * parcel_cells).

var cfg: Dictionary
var size := Vector2i.ZERO            ## parcels across and down
var parcel_cells := 24
var terrain_keys: Array[String] = [] ## one terrain key per parcel, row by row
var terrain_defs: Dictionary = {}    ## key -> terrain dict
var owned: Dictionary = {}           ## Vector2i parcel -> true
var sites: Dictionary = {}           ## Vector2i parcel -> plot id standing there
var city_parcels: Array[Vector2i] = []
var city_center := Vector2.ZERO      ## in parcels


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
	if not city_parcels.is_empty():
		var sum := Vector2.ZERO
		for c in city_parcels:
			sum += Vector2(c) + Vector2(0.5, 0.5)
		city_center = sum / city_parcels.size()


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


## Distance from parcel [param p] to the middle of the city, in parcels.
func city_distance(p: Vector2i) -> float:
	if city_parcels.is_empty():
		return INF
	return (Vector2(p) + Vector2(0.5, 0.5)).distance_to(city_center)


## Fixed price of parcel [param p] (0 if it cannot be bought).
func price(p: Vector2i) -> float:
	if not buildable(p):
		return 0.0
	var land: Dictionary = cfg.get("land", {})
	var base := float(land.get("base_price", 10000.0)) * float(terrain(p).get("price_factor", 1.0))
	var radius := float(land.get("city_radius_parcels", 6.0))
	var near := maxf(0.0, 1.0 - city_distance(p) / radius) if radius > 0.0 else 0.0
	return round(base * (1.0 + float(land.get("city_bonus", 1.0)) * near) / 100.0) * 100.0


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
	if sites.has(p):
		return "Erst die Fabrik darauf abreissen"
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
		if sites.has(q):
			return "Hier steht schon etwas"
	return ""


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
