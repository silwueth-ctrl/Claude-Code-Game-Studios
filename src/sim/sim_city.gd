class_name SimCity
extends RefCounted
## Phase 1: the one city of the region with a basic demand. For every
## needed product an open demand grows with the population (needs per 1000
## inhabitants per minute) up to stock_minutes of demand. A truck delivery
## sells up to the open demand at the fixed price; the rest stays on the
## truck. Concept: "Lieferung = Verkauf, feste Preise".

var name := "Stadt"
var population := 10000
var needs: Dictionary = {}        ## product -> per minute (whole city)
var open: Dictionary = {}         ## product -> pieces (litres) the city would buy now
var sold: Dictionary = {}         ## product -> total pieces sold
var income := 0.0                 ## total money from deliveries
var _meters: Dictionary = {}      ## product -> RateMeter of pieces delivered
var _stock_minutes := 10.0
var _price_factor := 1.0
var _reg: DataRegistry


func _init(reg: DataRegistry, cfg: Dictionary, now: float) -> void:
	_reg = reg
	name = String(cfg.get("name", "Stadt"))
	population = int(cfg.get("population", 10000))
	_stock_minutes = float(cfg.get("stock_minutes", 10.0))
	_price_factor = float(cfg.get("price_factor", 1.0))
	var per_k: Dictionary = cfg.get("needs", {})
	for p: String in per_k:
		if reg.products.has(p):
			needs[p] = float(per_k[p]) * population / 1000.0
			open[p] = needs[p]   # one minute of demand right away
			_meters[p] = RateMeter.new(300.0, now)


## Lets the demand grow for [param dt] seconds.
func step(dt: float) -> void:
	for p: String in needs:
		open[p] = minf(float(open[p]) + float(needs[p]) * dt / 60.0, float(needs[p]) * _stock_minutes)


func wants(product: String) -> bool:
	return needs.has(product)


## Fixed price the city pays for one piece (litre) of [param product].
func unit_price(product: String) -> float:
	return _reg.price(product) * _price_factor


## Sells up to [param amount] of [param product]; returns [amount taken, money].
func deliver(product: String, amount: float, now: float) -> Array:
	if not needs.has(product):
		return [0.0, 0.0]
	var take := minf(amount, floorf(float(open[product])))
	if take <= 0.0:
		return [0.0, 0.0]
	open[product] = float(open[product]) - take
	sold[product] = float(sold.get(product, 0.0)) + take
	(_meters[product] as RateMeter).add(now, take)
	var money := take * unit_price(product)
	income += money
	return [take, money]


## Delivered per minute (last 5 minutes) of [param product].
func delivered_per_min(product: String, now: float) -> float:
	var m: RateMeter = _meters.get(product)
	return m.per_minute(now) if m != null else 0.0


## Share of the demand covered lately (0 = nothing, 1 = all).
func coverage(product: String, now: float) -> float:
	var need := float(needs.get(product, 0.0))
	return delivered_per_min(product, now) / need if need > 0.0 else 0.0


func to_dict() -> Dictionary:
	return {"open": open.duplicate(), "sold": sold.duplicate(), "income": income}


func from_dict(d: Dictionary) -> void:
	for p: String in d.get("open", {}):
		if open.has(p):
			open[p] = float(d["open"][p])
	for p: String in d.get("sold", {}):
		sold[p] = float(d["sold"][p])
	income = float(d.get("income", 0.0))
