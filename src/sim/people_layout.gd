class_name PeopleLayout
extends RefCounted
## Where visible people stand and walk (concept: zoom/LOD, "Personen-
## Generierung"). The numbers (workers, inhabitants) are the truth; people
## are only drawn from them, with a fixed seed per building so the crew looks
## the same every time the camera comes back. Pure functions, no nodes.


## Seeded value in [0, 1) from three integers.
static func hash01(a: int, b: int, c: int = 0) -> float:
	var h := (a * 73856093) ^ (b * 19349663) ^ (c * 83492791)
	h = (h ^ (h >> 13)) * 1274126177
	return float(absi(h) % 10007) / 10007.0


## How many of [param real] workers of one machine are drawn.
static func shown_workers(real: int, reg: DataRegistry) -> int:
	return clampi(real, 0, int(reg.bal("people", "max_per_machine", 4)))


## Passers-by drawn for a city of [param population] inhabitants.
static func walker_count(population: int, reg: DataRegistry) -> int:
	var n := roundi(float(population) / 1000.0 * float(reg.bal("people", "city_per_1000", 3.0)))
	return clampi(n, int(reg.bal("people", "city_min", 8)), int(reg.bal("people", "city_max", 60)))


## Free floor cells next to [param m] where up to [param n] workers stand,
## in a seeded order. [param taken] (Vector2i -> true) is shared across the
## machines of one floor so two people never share a cell.
static func station_cells(sim: FactorySim, m: SimMachine, n: int, floor_idx: int, taken: Dictionary) -> Array[Vector2i]:
	var ring: Array[Vector2i] = []
	for x in range(m.origin.x - 1, m.origin.x + m.size.x + 1):
		for y in range(m.origin.y - 1, m.origin.y + m.size.y + 1):
			var c := Vector2i(x, y)
			var inside := x >= m.origin.x and x < m.origin.x + m.size.x and y >= m.origin.y and y < m.origin.y + m.size.y
			var corner := (x < m.origin.x or x >= m.origin.x + m.size.x) and (y < m.origin.y or y >= m.origin.y + m.size.y)
			if inside or corner or not sim.in_bounds(c) or sim.occupancy.has(c) or taken.has(c):
				continue
			ring.append(c)
	var keyed: Array = []
	for c in ring:
		keyed.append([hash01(c.x + m.id * 31, c.y + floor_idx * 17, 7), c])
	keyed.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var out: Array[Vector2i] = []
	for k: Array in keyed:
		if out.size() >= n:
			break
		out.append(k[1])
		taken[k[1]] = true
	return out


## A street segment for passer-by [param i] of a city: a line on the lot
## grid (lots of [param lot] metres, the gaps between the houses) inside the
## city parcels. [param parcels] are the city's parcel coordinates, [param pm]
## the parcel side in metres. Returns {"a": Vector2, "b": Vector2, "phase": float}
## in metres; empty when there are no parcels.
static func street_segment(parcels: Array, pm: float, lot: float, i: int, city_id: int) -> Dictionary:
	if parcels.is_empty():
		return {}
	var p: Vector2i = parcels[int(hash01(i, city_id, 11) * parcels.size()) % parcels.size()]
	var per := maxi(int(round(pm / lot)), 1)
	var line := 1 + int(hash01(i, city_id, 12) * (per - 1)) % maxi(per - 1, 1)   # inner lines only: never on the parcel rim
	var from_cell := int(hash01(i, city_id, 13) * per) % per
	var len_cells := 1 + int(hash01(i, city_id, 14) * 2.0)
	var to_cell := mini(from_cell + len_cells, per)
	var origin := Vector2(p.x * pm, p.y * pm)
	var a: Vector2
	var b: Vector2
	if hash01(i, city_id, 15) < 0.5:
		a = origin + Vector2(line * lot, from_cell * lot)
		b = origin + Vector2(line * lot, to_cell * lot)
	else:
		a = origin + Vector2(from_cell * lot, line * lot)
		b = origin + Vector2(to_cell * lot, line * lot)
	return {"a": a, "b": b, "phase": hash01(i, city_id, 16)}


## Position along a back-and-forth walk of [param seg] at [param t] seconds.
static func walk_pos(seg: Dictionary, t: float, speed: float) -> Vector2:
	var a: Vector2 = seg["a"]
	var b: Vector2 = seg["b"]
	var length := maxf(a.distance_to(b), 0.01)
	var d := fposmod((t * speed) + float(seg["phase"]) * 2.0 * length, 2.0 * length)
	if d > length:
		d = 2.0 * length - d
	return a.lerp(b, d / length)
