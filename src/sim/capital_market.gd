class_name CapitalMarket
extends RefCounted
## Phase 2: the capital market. Three things beside the factories:
## - **Kredite** (bank): borrow against what the company owns, pay interest and
##   a fixed instalment per minute, repay early at any time for free.
## - **Staatsanleihen**: park cash at a small, steady yield. Sell at par any time.
## - **Aktien** of NPC companies: prices move on their own simulated performance
##   (a slow mean-reverting trend plus a market-wide mood), dividends are paid
##   at fixed intervals. A small fee on every trade.
## Numbers come from region.json "capital" (all placeholders). The market is
## deterministic: same seed, same prices. Money moves through the [WorldSim]
## and is booked under "kreditzins", "anlage" and "gebuehr".

var cfg: Dictionary
var loans: Array[Dictionary] = []   ## {id, principal, remaining, rate, instalment, taken}
var bonds := 0.0                    ## money parked in bonds (par value)
var stocks: Array[Dictionary] = []  ## per company: {id, name, sector, base, x, price, history, owned, cost, dividends, ...}
var mood := 0.0                     ## market-wide log mood, shared by every company
var last_dividend := 0.0            ## what the last payout brought in
var _rng := RandomNumberGenerator.new()
var _next_loan_id := 1
var _acc_s := 0.0      ## seconds since the last cost tick
var _acc_market := 0.0 ## seconds since the last price step
var _acc_div := 0.0    ## seconds since the last dividend payout


func _init(capital_cfg: Dictionary) -> void:
	cfg = capital_cfg
	_rng.seed = int(cfg.get("seed", 4711))
	for c: Dictionary in cfg.get("stocks", {}).get("companies", []):
		var base := float(c.get("price", 100.0))
		stocks.append({
			"id": String(c.get("id", "")), "name": String(c.get("name", "?")),
			"sector": String(c.get("sector", "")), "base": base, "x": 0.0, "price": base,
			"vol": float(c.get("vol", 0.03)), "beta": float(c.get("beta", 1.0)),
			"yield": float(c.get("yield_per_min", 0.0003)), "growth": float(c.get("growth_per_min", 0.0001)),
			"total": int(c.get("shares", 5000)), "history": PackedFloat32Array([base]),
			"owned": 0, "cost": 0.0, "dividends": 0.0, "div_per_share": 0.0,
		})


# --- numbers ----------------------------------------------------------------

func _sec(name: String) -> Dictionary:
	return cfg.get(name, {})


## Sum of what is still owed.
func loan_total() -> float:
	var v := 0.0
	for l: Dictionary in loans:
		v += float(l["remaining"])
	return v


## Value of all shares at today's price.
func stock_value() -> float:
	var v := 0.0
	for s: Dictionary in stocks:
		v += float(s["owned"]) * float(s["price"])
	return v


## Bonds plus shares.
func securities_value() -> float:
	return bonds + stock_value()


## How much the bank would lend in total, given what the company owns
## ([param gross_assets] = everything owned, before debts).
func credit_limit(gross_assets: float) -> float:
	var l := _sec("loans")
	var cap := gross_assets * float(l.get("limit_share", 0.5))
	return clampf(cap, float(l.get("limit_min", 100000.0)), float(l.get("limit_max", 2000000.0)))


## Interest per minute (a fraction) a loan of [param amount] gets today:
## the more of the limit is used, the dearer.
func loan_rate(amount: float, gross_assets: float) -> float:
	var l := _sec("loans")
	var lim := maxf(1.0, credit_limit(gross_assets))
	var util := clampf((loan_total() + amount) / lim, 0.0, 1.0)
	return float(l.get("rate_base", 0.0003)) + float(l.get("rate_risk", 0.0003)) * util


## Interest the open loans cost per minute.
func interest_per_min() -> float:
	var v := 0.0
	for l: Dictionary in loans:
		v += float(l["remaining"]) * float(l["rate"])
	return v


## Instalments (repayment) due per minute.
func instalments_per_min() -> float:
	var v := 0.0
	for l: Dictionary in loans:
		v += minf(float(l["instalment"]), float(l["remaining"]))
	return v


## What the bonds yield per minute.
func bond_income_per_min() -> float:
	return bonds * float(_sec("bonds").get("yield_per_min", 0.0002))


## Dividends the shares held would pay per minute on average.
func dividend_per_min() -> float:
	var v := 0.0
	for s: Dictionary in stocks:
		v += float(s["owned"]) * _dividend_per_share(s) / _div_interval_min()
	return v


func stock_by_id(id: String) -> Dictionary:
	for s: Dictionary in stocks:
		if String(s["id"]) == id:
			return s
	return {}


func loan_by_id(id: int) -> Dictionary:
	for l: Dictionary in loans:
		if int(l["id"]) == id:
			return l
	return {}


## Change of the price over the history kept, in percent.
func change_pct(s: Dictionary) -> float:
	var h: PackedFloat32Array = s["history"]
	if h.size() < 2 or h[0] <= 0.0:
		return 0.0
	return (float(s["price"]) / h[0] - 1.0) * 100.0


## Largest number of shares of [param s] the player may hold.
func max_owned(s: Dictionary) -> int:
	return int(floor(float(s["total"]) * float(_sec("stocks").get("max_share", 0.4))))


func _fee() -> float:
	return float(_sec("stocks").get("fee", 0.01))


func _div_interval_min() -> float:
	return maxf(0.1, float(_sec("stocks").get("dividend_interval_min", 10.0)))


## Dividend of one share per payout: grows with the company's simulated performance.
func _dividend_per_share(s: Dictionary) -> float:
	var fair := float(s["base"]) * exp(float(s["growth"]) * _time_min)
	return fair * float(s["yield"]) * _div_interval_min() * exp(1.5 * float(s["x"]))


var _hist_n := 0
var _time_min := 0.0   ## market age in minutes (drives the slow growth of every company)


# --- trading -----------------------------------------------------------------

## Takes a loan of [param amount]. Returns "" or the reason it is refused.
func take_loan(w: WorldSim, amount: float) -> String:
	if amount <= 0.0:
		return "Kreditbetrag fehlt"
	var gross := w.net_worth() + loan_total()
	var room := credit_limit(gross) - loan_total()
	if amount > room + 0.5:
		return "Über dem Kreditrahmen (frei: %s)" % WorldSim.format_money(maxf(0.0, room))
	var term := maxf(1.0, float(_sec("loans").get("term_min", 120.0)))
	loans.append({
		"id": _next_loan_id, "principal": amount, "remaining": amount,
		"rate": loan_rate(amount, gross), "instalment": amount / term, "taken": w.time,
	})
	_next_loan_id += 1
	w.set_money(w.money + amount)
	return ""


## Repays [param amount] of loan [param id] now (0 or less = all of it).
## Needs the cash; no fee for repaying early.
func repay_loan(w: WorldSim, id: int, amount: float = 0.0) -> String:
	var l := loan_by_id(id)
	if l.is_empty():
		return "Kredit nicht gefunden"
	var pay := float(l["remaining"]) if amount <= 0.0 else minf(amount, float(l["remaining"]))
	if not w.infinite_money and w.money < pay:
		return "Zu wenig Geld (nötig: %s)" % WorldSim.format_money(pay)
	if not w.infinite_money:
		w.set_money(w.money - pay)
	l["remaining"] = float(l["remaining"]) - pay
	if float(l["remaining"]) < 0.01:
		loans.erase(l)
	return ""


func buy_bond(w: WorldSim, amount: float) -> String:
	if amount <= 0.0:
		return "Betrag fehlt"
	if not w.infinite_money and w.money < amount:
		return "Zu wenig Geld"
	if not w.infinite_money:
		w.set_money(w.money - amount)
	bonds += amount
	return ""


func sell_bond(w: WorldSim, amount: float) -> String:
	if amount <= 0.0 or amount > bonds + 0.01:
		return "So viel liegt nicht in Anleihen"
	bonds = maxf(0.0, bonds - amount)
	w.set_money(w.money + amount)
	return ""


func buy_stock(w: WorldSim, id: String, count: int) -> String:
	var s := stock_by_id(id)
	if s.is_empty() or count <= 0:
		return "Aktie oder Anzahl fehlt"
	if int(s["owned"]) + count > max_owned(s):
		return "Mehr als %d Aktien von %s darf man nicht halten" % [max_owned(s), s["name"]]
	var gross := float(count) * float(s["price"])
	var fee := gross * _fee()
	if not w.infinite_money and w.money < gross + fee:
		return "Zu wenig Geld (nötig: %s)" % WorldSim.format_money(gross + fee)
	if not w.infinite_money:
		w.set_money(w.money - gross - fee)
		if w.economy != null:
			w.economy.book("gebuehr", -fee, w.time)
	s["owned"] = int(s["owned"]) + count
	s["cost"] = float(s["cost"]) + gross + fee
	return ""


func sell_stock(w: WorldSim, id: String, count: int) -> String:
	var s := stock_by_id(id)
	if s.is_empty() or count <= 0 or count > int(s["owned"]):
		return "So viele Aktien hast du nicht"
	var gross := float(count) * float(s["price"])
	var fee := gross * _fee()
	var share := float(count) / float(s["owned"])
	s["cost"] = float(s["cost"]) * (1.0 - share)
	s["owned"] = int(s["owned"]) - count
	w.set_money(w.money + gross - fee)
	if w.economy != null:
		w.economy.book("gebuehr", -fee, w.time)
	return ""


## Gain (or loss) on [param s] against what was paid, shares only, without dividends.
func stock_gain(s: Dictionary) -> float:
	return float(s["owned"]) * float(s["price"]) - float(s["cost"])


# --- time --------------------------------------------------------------------

## Advances the market by [param dt] game seconds: prices, dividends, interest and instalments.
func step(w: WorldSim, dt: float) -> void:
	_acc_market += dt
	var tick := maxf(0.5, float(_sec("stocks").get("market_tick_s", 6.0)))
	while _acc_market >= tick:
		_acc_market -= tick
		_step_prices(tick)
	_acc_div += dt
	var every := _div_interval_min() * 60.0
	if _acc_div >= every:
		_acc_div -= every
		_pay_dividends(w)
	_acc_s += dt
	var cost_tick := 1.0
	if _acc_s >= cost_tick:
		_charge(w, _acc_s)
		_acc_s = 0.0


## One price step of [param tick_s] seconds for every company.
func _step_prices(tick_s: float) -> void:
	_time_min += tick_s / 60.0
	mood += -0.01 * mood + 0.004 * _rng.randfn()
	var hist_max := int(_sec("stocks").get("history", 120))
	for s: Dictionary in stocks:
		var x := float(s["x"])
		x += -0.01 * x + float(s["vol"]) * 0.5 * _rng.randfn()
		x = clampf(x, -1.0, 1.0)
		s["x"] = x
		var fair := float(s["base"]) * exp(float(s["growth"]) * _time_min)
		s["price"] = maxf(1.0, snappedf(fair * exp(x + float(s["beta"]) * mood), 0.01))
	_hist_n += 1
	if _hist_n % 10 == 0:   # a history point every 10 price steps keeps the chart readable
		for s: Dictionary in stocks:
			var h: PackedFloat32Array = s["history"]
			h.append(float(s["price"]))
			if h.size() > hist_max:
				h = h.slice(h.size() - hist_max)
			s["history"] = h


func _pay_dividends(w: WorldSim) -> void:
	var total := 0.0
	for s: Dictionary in stocks:
		var d := _dividend_per_share(s)
		s["div_per_share"] = d
		var got := d * float(s["owned"])
		s["dividends"] = float(s["dividends"]) + got
		total += got
	last_dividend = total
	if total > 0.0:
		w.set_money(w.money + total)
		if w.economy != null:
			w.economy.book("anlage", total, w.time)


func _charge(w: WorldSim, dt: float) -> void:
	var f := dt / 60.0
	var income := bond_income_per_min() * f
	if income > 0.0:
		w.set_money(w.money + income)
		if w.economy != null:
			w.economy.book("anlage", income, w.time)
	var interest := 0.0
	var repaid := 0.0
	for l: Dictionary in loans.duplicate():
		interest += float(l["remaining"]) * float(l["rate"]) * f
		var r := minf(float(l["instalment"]) * f, float(l["remaining"]))
		repaid += r
		l["remaining"] = float(l["remaining"]) - r
		if float(l["remaining"]) < 0.01:
			loans.erase(l)
	if (interest > 0.0 or repaid > 0.0) and not w.infinite_money:
		w.set_money(w.money - interest - repaid)
		if w.economy != null and interest > 0.0:
			w.economy.book("kreditzins", -interest, w.time)


# --- save --------------------------------------------------------------------

func to_dict() -> Dictionary:
	var st := []
	for s: Dictionary in stocks:
		st.append({"id": s["id"], "x": s["x"], "price": s["price"], "owned": s["owned"], "cost": s["cost"],
			"dividends": s["dividends"], "div_per_share": s["div_per_share"], "history": Array(s["history"])})
	return {"loans": loans.duplicate(true), "bonds": bonds, "mood": mood, "stocks": st, "next_loan_id": _next_loan_id,
		"rng_state": str(_rng.state), "time_min": _time_min, "last_dividend": last_dividend,
		"acc": [_acc_s, _acc_market, _acc_div]}


func from_dict(d: Dictionary) -> void:
	loans.clear()
	for l: Dictionary in d.get("loans", []):
		loans.append({"id": int(l["id"]), "principal": float(l["principal"]), "remaining": float(l["remaining"]),
			"rate": float(l["rate"]), "instalment": float(l["instalment"]), "taken": float(l.get("taken", 0.0))})
	_next_loan_id = int(d.get("next_loan_id", loans.size() + 1))
	bonds = float(d.get("bonds", 0.0))
	mood = float(d.get("mood", 0.0))
	_time_min = float(d.get("time_min", 0.0))
	last_dividend = float(d.get("last_dividend", 0.0))
	if d.has("rng_state"):
		_rng.state = int(String(d["rng_state"]))
	var acc: Array = d.get("acc", [0.0, 0.0, 0.0])
	_acc_s = float(acc[0])
	_acc_market = float(acc[1])
	_acc_div = float(acc[2])
	for e: Dictionary in d.get("stocks", []):
		var s := stock_by_id(String(e.get("id", "")))
		if s.is_empty():
			continue
		s["x"] = float(e.get("x", 0.0))
		s["price"] = float(e.get("price", s["price"]))
		s["owned"] = int(e.get("owned", 0))
		s["cost"] = float(e.get("cost", 0.0))
		s["dividends"] = float(e.get("dividends", 0.0))
		s["div_per_share"] = float(e.get("div_per_share", 0.0))
		var h := PackedFloat32Array()
		for v in e.get("history", [s["price"]]):
			h.append(float(v))
		s["history"] = h
