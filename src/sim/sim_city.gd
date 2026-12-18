class_name SimCity
extends RefCounted
## A town of the region with a basic demand. For every needed product an
## open demand grows with the population (needs per 1000 inhabitants per
## minute) up to stock_minutes of demand. A truck delivery sells up to the
## open demand at the fixed price; the rest stays on the truck. Concept:
## "Lieferung = Verkauf, feste Preise".
## Phase 2: several towns (own id), growth (a town whose needs are mostly
## met gets more inhabitants, hence more demand) and special orders (one
## open order at a time: a larger amount of one product, paid with a bonus,
## within a time limit).

var id := 0
var name := "Stadt"
var population := 10000
var start_population := 10000
var order: Dictionary = {}        ## open special order: {"p", "n" (left), "price_factor", "left_s", "total"} or empty
var orders_done := 0
var orders_missed := 0
var order_income := 0.0           ## extra money earned from special orders
var _per_k: Dictionary = {}       ## product -> per minute per 1000 inhabitants
var _growth: Dictionary = {}
var _orders_cfg: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _next_order_s := 0.0
var _growth_acc := 0.0
var needs: Dictionary = {}        ## product -> per minute (whole city)
var open: Dictionary = {}         ## product -> pieces (litres) the city would buy now
var sold: Dictionary = {}         ## product -> total pieces sold
var income := 0.0                 ## total money from deliveries
var _meters: Dictionary = {}      ## product -> RateMeter of pieces delivered
var _stock_minutes := 10.0
var _price_factor := 1.0
var _reg: DataRegistry


func _init(reg: DataRegistry, cfg: Dictionary, now: float, city_id: int = 0) -> void:
	_reg = reg
	id = city_id
	name = String(cfg.get("name", "Stadt"))
	population = int(cfg.get("population", 10000))
	start_population = population
	_stock_minutes = float(cfg.get("stock_minutes", 10.0))
	_price_factor = float(cfg.get("price_factor", 1.0))
	_growth = cfg.get("growth", {})
	_orders_cfg = cfg.get("orders", {})
	_per_k = cfg.get("needs", {})
	for p: String in _per_k:
		if reg.products.has(p):
			needs[p] = float(_per_k[p]) * population / 1000.0
			open[p] = needs[p]   # one minute of demand right away
			_meters[p] = RateMeter.new(300.0, now)
	_rng.seed = 7919 * (city_id + 1)
	_next_order_s = _roll_order_wait()


## Lets the demand grow for [param dt] seconds. [param now] is the world time.
func step(dt: float, now: float = 0.0) -> void:
	for p: String in needs:
		open[p] = minf(float(open[p]) + float(needs[p]) * dt / 60.0, float(needs[p]) * _stock_minutes)
	_step_growth(dt, now)
	_step_orders(dt)


## Share (0..1) of the needs that were covered at least [member growth.cover_min]
## during the last minutes.
func satisfied_share(now: float) -> float:
	if needs.is_empty():
		return 0.0
	var ok := 0
	var cover := float(_growth.get("cover_min", 0.5))
	for p: String in needs:
		if coverage(p, now) >= cover:
			ok += 1
	return float(ok) / float(needs.size())


## Highest population the town may reach.
func max_population() -> int:
	return int(round(start_population * float(_growth.get("max_factor", 3.0))))


func _step_growth(dt: float, now: float) -> void:
	if _growth.is_empty():
		return
	_growth_acc += dt
	if _growth_acc < 10.0:
		return
	var span := _growth_acc
	_growth_acc = 0.0
	if satisfied_share(now) < float(_growth.get("share_min", 0.5)):
		return
	var cap := max_population()
	if population >= cap:
		return
	var add := float(population) * float(_growth.get("per_min", 0.01)) * span / 60.0
	set_population(mini(cap, population + maxi(1, int(round(add)))))


## Sets the inhabitants and scales the demand of every product with them.
func set_population(n: int) -> void:
	population = n
	for p: String in needs:
		needs[p] = float(_per_k[p]) * population / 1000.0


# --- Special orders -----------------------------------------------------------

func _roll_order_wait() -> float:
	var every := float(_orders_cfg.get("every_min", 0.0))
	if every <= 0.0:
		return INF
	return every * 60.0 * _rng.randf_range(0.7, 1.3)


func _step_orders(dt: float) -> void:
	if _orders_cfg.is_empty():
		return
	if not order.is_empty():
		order["left_s"] = float(order["left_s"]) - dt
		if float(order["left_s"]) <= 0.0:
			orders_missed += 1
			order = {}
			_next_order_s = _roll_order_wait()
		return
	_next_order_s -= dt
	if _next_order_s <= 0.0 and not needs.is_empty():
		var keys: Array = needs.keys()
		keys.sort()
		var p: String = keys[_rng.randi() % keys.size()]
		var amount := floorf(float(needs[p]) * float(_orders_cfg.get("amount_minutes", 20.0)))
		order = {"p": p, "n": maxf(1.0, amount), "total": maxf(1.0, amount),
			"price_factor": float(_orders_cfg.get("price_factor", 1.5)),
			"left_s": float(_orders_cfg.get("time_limit_min", 30.0)) * 60.0}


func price_factor() -> float:
	return _price_factor


func stock_minutes() -> float:
	return _stock_minutes


func wants(product: String) -> bool:
	return needs.has(product)


## True when the open special order asks for [param product].
func order_wants(product: String) -> bool:
	return not order.is_empty() and String(order["p"]) == product


## Fixed price the city pays for one piece (litre) of [param product].
func unit_price(product: String) -> float:
	return _reg.price(product) * _price_factor


## Sells up to [param amount] of [param product]; returns [amount taken, money].
## A special order for the product is served first (at the bonus price), the
## rest goes against the normal open demand.
func deliver(product: String, amount: float, now: float) -> Array:
	if not needs.has(product):
		return [0.0, 0.0]
	var taken := 0.0
	var money := 0.0
	if order_wants(product):
		var t := minf(amount, floorf(float(order["n"])))
		if t > 0.0:
			var bonus := t * unit_price(product) * float(order["price_factor"])
			order["n"] = float(order["n"]) - t
			taken += t
			money += bonus
			order_income += bonus - t * unit_price(product)
			sold[product] = float(sold.get(product, 0.0)) + t
			(_meters[product] as RateMeter).add(now, t)
			if float(order["n"]) < 1.0:
				orders_done += 1
				order = {}
				_next_order_s = _roll_order_wait()
	var take := minf(amount - taken, floorf(float(open[product])))
	if take > 0.0:
		open[product] = float(open[product]) - take
		sold[product] = float(sold.get(product, 0.0)) + take
		(_meters[product] as RateMeter).add(now, take)
		taken += take
		money += take * unit_price(product)
	if taken <= 0.0:
		return [0.0, 0.0]
	income += money
	return [taken, money]


## Delivered per minute (last 5 minutes) of [param product].
func delivered_per_min(product: String, now: float) -> float:
	var m: RateMeter = _meters.get(product)
	return m.per_minute(now) if m != null else 0.0


## Share of the demand covered lately (0 = nothing, 1 = all).
func coverage(product: String, now: float) -> float:
	var need := float(needs.get(product, 0.0))
	return delivered_per_min(product, now) / need if need > 0.0 else 0.0


func to_dict() -> Dictionary:
	return {"open": open.duplicate(), "sold": sold.duplicate(), "income": income, "population": population,
		"order": order.duplicate(), "orders_done": orders_done, "orders_missed": orders_missed,
		"order_income": order_income, "next_order_s": _next_order_s if _next_order_s != INF else -1.0}


func from_dict(d: Dictionary) -> void:
	if d.has("population"):
		set_population(int(d["population"]))
	order = (d.get("order", {}) as Dictionary).duplicate()
	orders_done = int(d.get("orders_done", 0))
	orders_missed = int(d.get("orders_missed", 0))
	order_income = float(d.get("order_income", 0.0))
	if float(d.get("next_order_s", -1.0)) >= 0.0:
		_next_order_s = float(d["next_order_s"])
	for p: String in d.get("open", {}):
		if open.has(p):
			open[p] = float(d["open"][p])
	for p: String in d.get("sold", {}):
		sold[p] = float(d["sold"][p])
	income = float(d.get("income", 0.0))
