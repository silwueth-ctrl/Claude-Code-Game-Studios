class_name SimHub
extends RefCounted
## Phase 2: a Umladestelle (transfer hub). Lorries and trains deliver goods
## into its yard stock; the vehicles of the next route load them out again.
## It stands on one own parcel and needs both a road and a rail connection
## to be useful. Stock is kept in pieces (litres for a liquid) per product.

var parcel: Vector2i
var name := ""
var capacity_pallets := 40.0
var stock: Dictionary = {}       ## product -> pieces (litres)
var moved_in := 0.0              ## pallets received since built
var moved_out := 0.0             ## pallets handed on since built
var _pp: Callable                ## product -> pieces per pallet


func _init(p_parcel: Vector2i, p_capacity_pallets: float, per_pallet: Callable) -> void:
	parcel = p_parcel
	capacity_pallets = p_capacity_pallets
	_pp = per_pallet


## Pallets in the yard.
func total_pallets() -> float:
	var s := 0.0
	for p: String in stock:
		s += float(stock[p]) / float(_pp.call(p))
	return s


func room_pallets() -> float:
	return maxf(0.0, capacity_pallets - total_pallets())


func full() -> bool:
	return room_pallets() <= 0.001


## Takes up to [param amount] pieces of [param prod] into the yard (as far as
## there is room); returns what was accepted.
func deposit(prod: String, amount: float) -> float:
	var per := float(_pp.call(prod))
	var can := room_pallets() * per
	var got := minf(amount, can)
	if got < 0.0001:
		return 0.0
	stock[prod] = float(stock.get(prod, 0.0)) + got
	moved_in += got / per
	return got


## Hands out up to [param max_pallets] pallets as [[product, pieces], ...]
## (whole pieces; oldest product first).
func take(max_pallets: float) -> Array:
	var out := []
	var room := max_pallets
	for p: String in stock.keys():
		if room <= 0.001:
			break
		var per := float(_pp.call(p))
		var pieces := float(stock[p])
		var want := minf(pieces, room * per)
		want = floorf(want + 0.0001)
		if want <= 0.0:
			continue
		stock[p] = pieces - want
		if float(stock[p]) <= 0.0001:
			stock.erase(p)
		room -= want / per
		moved_out += want / per
		out.append([p, want])
	return out


## Pallets per product, e.g. {"stahl": 3.5}.
func pallets_by_product() -> Dictionary:
	var out := {}
	for p: String in stock:
		out[p] = float(stock[p]) / float(_pp.call(p))
	return out

