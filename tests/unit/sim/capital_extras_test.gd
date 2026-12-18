extends TestBase
## Phase 2: Börsengang, Beteiligung/Übernahme and insurance of the capital market.


func _world() -> WorldSim:
	var w := WorldSim.new(real_registry())
	w.start_region()
	return w


# --- Börsengang ----------------------------------------------------------------

func test_ipo_needs_net_worth_then_brings_cash() -> void:
	var w := _world()
	w.set_money(1000.0)
	check(w.capital.sell_own_shares(w, 100) != "", "zu klein für die Börse")
	w.set_money(2000000.0)
	var m := w.money
	var price := w.capital.own_price(w)
	check(w.capital.sell_own_shares(w, 1000) == "", "Börsengang klappt")
	check_near(w.money, m + 1000.0 * price * 0.97, 0.5, "Erlös abzüglich 3 % Gebühr")
	check(w.capital.own_outside == 1000, "1000 Aktien draussen")
	check_near(w.capital.own_share(), 0.9, 0.0001, "90 % bleiben")
	check(w.capital.sell_own_shares(w, 9000) != "", "mehr als 75 % nicht verkaufbar")
	check(w.capital.sell_own_shares(w, 0) != "", "0 abgelehnt")


func test_outside_holders_get_dividends_and_buyback_ends_them() -> void:
	var w := _world()
	w.set_money(2000000.0)
	w.capital.sell_own_shares(w, 2000)
	var rate := w.capital.own_dividend_per_min(w)
	check(rate > 0.0, "Dividende an Aktionäre")
	var m := w.money
	w.capital.step(w, 60.0)
	check_near(m - w.money, rate, rate * 0.05 + 1.0, "eine Minute Dividende abgebucht")
	check(float(w.economy.totals.get("dividende_aus", 0.0)) < 0.0, "als Ausgabe gebucht")
	check(w.capital.buy_back_own(w, 5000) != "", "mehr zurückkaufen als draussen ist")
	check(w.capital.buy_back_own(w, 2000) == "", "alles zurückkaufen")
	check(w.capital.own_outside == 0 and w.capital.own_dividend_per_min(w) == 0.0, "keine Aktionäre, keine Dividende")


func test_losing_control_shrinks_credit_room() -> void:
	var w := _world()
	w.set_money(2000000.0)
	var gross := 400000.0
	var full := w.capital.credit_limit(gross)
	w.capital.sell_own_shares(w, 4000)
	check(not w.capital.lost_control(), "60 % reichen noch")
	check_near(w.capital.credit_limit(gross), full, 0.01, "Rahmen unverändert")
	w.capital.sell_own_shares(w, 2000)
	check(w.capital.lost_control(), "unter 50 % Kontrollverlust")
	check_near(w.capital.credit_limit(gross), full * 0.7, 0.01, "Rahmen 70 %")


# --- Beteiligung und Übernahme ---------------------------------------------------

func test_stake_gives_dividend_bonus() -> void:
	var w := _world()
	w.set_money(5000000.0)
	var s: Dictionary = w.capital.stock_by_id("agrar")
	w.capital.buy_stock(w, "agrar", 100)
	check(not w.capital.has_stake(s), "100 von 5000 ist keine Beteiligung")
	var small := w.capital.dividend_per_min() / 100.0
	w.capital.buy_stock(w, "agrar", 900)
	check(w.capital.has_stake(s), "20 % sind eine Beteiligung")
	check_near(w.capital.dividend_per_min() / 1000.0, small * 1.25, small * 0.001, "Bonus 1,25")


func test_takeover_needs_stake_pays_premium_and_blocks_trading() -> void:
	var w := _world()
	w.set_money(5000000.0)
	var s: Dictionary = w.capital.stock_by_id("agrar")
	check(w.capital.take_over(w, "agrar") != "", "ohne Beteiligung keine Übernahme")
	w.capital.buy_stock(w, "agrar", 1000)
	var cost := w.capital.takeover_cost(s)
	check_near(cost, 4000.0 * float(s["price"]) * 1.3, 0.01, "Rest plus 30 % Aufschlag")
	var m := w.money
	check(w.capital.take_over(w, "agrar") == "", "Übernahme klappt")
	check_near(m - w.money, cost * 1.02, 0.5, "inkl. 2 % Gebühr")
	check(bool(s["acquired"]) and int(s["owned"]) == 5000, "Tochterfirma, alle Aktien")
	check(w.capital.subsidiaries() == 1, "eine Tochter")
	check(w.capital.sell_stock(w, "agrar", 10) != "", "Tochter nicht verkaufbar")
	check(w.capital.buy_stock(w, "agrar", 1) != "", "nichts mehr zu kaufen")
	check(w.capital.take_over(w, "agrar") != "", "nicht doppelt")
	var per := float(s["owned"]) * w.capital._payout_per_share(s)
	check(per > 5000.0 * w.capital._dividend_per_share(s) * 3.9, "voller Gewinn (×4)")
	var tight := _world()
	tight.set_money(5000000.0)
	tight.capital.buy_stock(tight, "agrar", 1000)
	tight.set_money(1000.0)
	check(tight.capital.take_over(tight, "agrar") != "", "ohne Geld keine Übernahme")


# --- Versicherungen ------------------------------------------------------------------

func _insured_world() -> WorldSim:
	var w := _world()
	w.set_money(10000000.0)
	w.add_plot(w.reg.start_plot)   # something that can burn
	return w


func test_policy_needs_value_and_costs_premium() -> void:
	var w := _world()
	var ins := w.capital.insurance
	# a fresh region owns land only: nothing to cover for fire
	check(ins.subscribe(w, "feuer") != "", "ohne Hallen nichts zu versichern")
	check(ins.subscribe(w, "gibtsnicht") != "", "unbekannte Police")
	var w2 := _insured_world()
	var i2 := w2.capital.insurance
	check(i2.subscribe(w2, "feuer") == "", "Police abgeschlossen")
	check(i2.subscribe(w2, "feuer") != "", "nicht doppelt")
	check(i2.premium_per_min("feuer") > 0.0, "Prämie")
	var m := w2.money
	w2.capital.step(w2, 60.0)
	check(m - w2.money > 0.0, "Prämie abgebucht")
	check(float(w2.economy.totals.get("praemie", 0.0)) < 0.0, "Prämie gebucht")
	check(i2.cancel("feuer") == "" and i2.cancel("feuer") != "", "kündigen")


func test_premium_is_above_the_expected_payout() -> void:
	var w := _world()
	for t: Dictionary in w.capital.insurance.types():
		var avg := 0.5 * (float(t["dmg_min"]) + float(t["dmg_max"])) * (1.0 - float(t["deductible"])) / float(t["mean_interval_min"])
		check(float(t["rate_per_min"]) > avg, "%s: Prämie über dem erwarteten Schaden" % t["id"])


func test_insured_accident_pays_minus_deductible() -> void:
	var w := _insured_world()
	var ins := w.capital.insurance
	ins.subscribe(w, "feuer")
	var t := ins.type_by_id("feuer")
	var m := w.money
	ins._happen(w, t, ins.value_of("feuer"))
	var e: Dictionary = ins.log[0]
	check(float(e["damage"]) > 0.0, "Schaden")
	check_near(float(e["paid"]), float(e["damage"]) * 0.9, 1.0, "90 % bezahlt")
	check_near(m - w.money, float(e["damage"]) - float(e["paid"]), 1.0, "nur Selbstbehalt bleibt")
	check(float(w.economy.totals.get("versicherung", 0.0)) > 0.0, "Leistung gebucht")


func test_uninsured_accident_costs_everything_but_never_more_than_cap() -> void:
	var w := _insured_world()
	var ins := w.capital.insurance
	var t := ins.type_by_id("feuer")
	var m := w.money
	ins._happen(w, t, 1.0e9)
	var e: Dictionary = ins.log[0]
	check(float(e["paid"]) == 0.0, "nichts bezahlt")
	check_near(float(e["damage"]), float(ins.cfg["max_damage"]), 0.01, "Schaden gedeckelt")
	check_near(m - w.money, float(e["damage"]), 0.01, "ganzer Schaden")


func test_accidents_are_rare_start_late_and_deterministic() -> void:
	var a := _insured_world()
	var b := _insured_world()
	for i in 60:   # first minute: grace time, nothing happens
		a.capital.step(a, 1.0)
		a.time += 1.0
	check(a.capital.insurance.log.is_empty(), "ruhiger Start")
	for w: WorldSim in [a, b]:
		w.time = 2000.0
		for i in 6000:
			w.capital.step(w, 1.0)
			w.time += 1.0
	check(a.capital.insurance.log.size() > 0, "über Stunden passiert etwas")
	check(a.capital.insurance.log.size() == b.capital.insurance.log.size(), "gleicher Seed, gleiche Unfälle")
	for e: Dictionary in a.capital.insurance.log:
		check(float(e["damage"]) <= float(a.capital.insurance.cfg["max_damage"]), "Schaden gedeckelt")


func test_save_roundtrip_keeps_ipo_takeover_and_policies() -> void:
	var w := _insured_world()
	w.capital.sell_own_shares(w, 1500)
	w.capital.buy_stock(w, "agrar", 1000)
	w.capital.take_over(w, "agrar")
	w.capital.insurance.subscribe(w, "feuer")
	w.capital.insurance._happen(w, w.capital.insurance.type_by_id("feuer"), 100000.0)
	var d := JSON.parse_string(JSON.stringify(w.capital.to_dict())) as Dictionary
	var c2 := CapitalMarket.new(w.capital.cfg)
	c2.from_dict(d)
	check(c2.own_outside == 1500, "Aktionäre")
	check_near(c2.own_raised, w.capital.own_raised, 0.01, "eingenommen")
	check(bool(c2.stock_by_id("agrar")["acquired"]), "Tochter")
	check(c2.insurance.is_insured("feuer"), "Police")
	check(c2.insurance.log.size() == 1, "Schadensliste")
	check_near(c2.insurance.total_damage, w.capital.insurance.total_damage, 0.01, "Schäden gesamt")
