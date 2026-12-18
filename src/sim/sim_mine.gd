class_name SimMine
extends RefCounted
## Phase 1: a Förderanlage on a resource deposit. Produces its raw product
## at the deposit's fixed rate (pieces, or litres for a liquid) into a yard
## stock; when the stock is full it stops. Trucks take loads from the stock.

var parcel: Vector2i
var name := ""               ## shown everywhere; set to "Förderanlage <Rohstoff>" when built, renamable
var product: String
var liquid := false
var rate_per_min := 60.0      ## pieces (litres) per minute
var stock := 0.0              ## pieces (litres) waiting for a truck
var capacity := 600.0         ## stock limit
var produced := 0.0           ## total since built
var meter: RateMeter          ## pieces (litres) produced, per minute


func _init(p_parcel: Vector2i, p_product: String, rate: float, cap: float, is_liquid: bool, now: float) -> void:
	parcel = p_parcel
	product = p_product
	rate_per_min = rate
	capacity = cap
	liquid = is_liquid
	meter = RateMeter.new(60.0, now)


## Produces for [param dt] seconds at game time [param now].
func step(dt: float, now: float) -> void:
	if stock >= capacity:
		return
	var add := minf(rate_per_min / 60.0 * dt, capacity - stock)
	stock += add
	produced += add
	meter.add(now, add)


func full() -> bool:
	return stock >= capacity - 0.001


## Takes up to [param amount] from the stock; returns what was taken.
func take(amount: float) -> float:
	var t := minf(amount, stock)
	stock -= t
	return t
