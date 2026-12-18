extends TestBase
## Phase 2: capital market (loans, bonds, shares).


func _world() -> WorldSim:
	var w := WorldSim.new(real_registry())
	w.start_region()
	return w


func test_exists_only_in_region() -> void:
	var w := _world()
	check(w.capital != null, "Kapitalmarkt in der Region")
	check(w.capital.stocks.size() == 6, "sechs Firmen")


func test_loan_is_limited_by_assets_and_adds_cash() -> void:
	var w := _world()
	var cap := w.capital
	var before := w.money
	check(cap.take_loan(w, 50000.0) == "", "Kredit klappt")
	check_near(w.money, before + 50000.0, 0.01, "Geld kommt")
	check_near(cap.loan_total(), 50000.0, 0.01, "Schuld")
	check(cap.take_loan(w, 5000000.0) != "", "über dem Rahmen abgelehnt")
	check(cap.take_loan(w, 0.0) != "", "0 abgelehnt")


func test_loan_rate_rises_with_use() -> void:
	var w := _world()
	var gross := w.net_worth()
	check(w.capital.loan_rate(100000.0, gross) > w.capital.loan_rate(10000.0, gross), "mehr Rahmen genutzt = teurer")


func test_interest_and_instalments_run_with_time() -> void:
	var w := _world()
	w.capital.take_loan(w, 60000.0)
	var l: Dictionary = w.capital.loans[0]
	var rate := float(l["rate"])
	var money := w.money
	w.capital.step(w, 60.0)
	var inst := 60000.0 / float(w.capital.cfg["loans"]["term_min"])
	check_near(float(l["remaining"]), 60000.0 - inst, 0.01, "Rate getilgt")
	check_near(w.money, money - inst - 60000.0 * rate, 0.5, "Zins plus Rate abgebucht")
	check_near(float(w.economy.totals.get("kreditzins", 0.0)), -60000.0 * rate, 0.5, "Zins gebucht")


func test_repay_early_and_fully() -> void:
	var w := _world()
	w.capital.take_loan(w, 40000.0)
	var id := int(w.capital.loans[0]["id"])
	check(w.capital.repay_loan(w, id, 10000.0) == "", "Teil tilgen")
	check_near(w.capital.loan_total(), 30000.0, 0.01, "Rest")
	check(w.capital.repay_loan(w, id) == "", "Rest tilgen")
	check(w.capital.loans.is_empty(), "Kredit weg")
	w.set_money(5.0)
	w.capital.take_loan(w, 1000.0)
	w.set_money(5.0)
	check(w.capital.repay_loan(w, int(w.capital.loans[0]["id"])) != "", "ohne Geld keine Tilgung")


func test_bonds_pay_a_steady_yield_and_sell_at_par() -> void:
	var w := _world()
	var m := w.money
	check(w.capital.buy_bond(w, 100000.0) == "", "kaufen")
	check_near(w.money, m - 100000.0, 0.01, "Geld weg")
	w.capital.step(w, 60.0)
	check_near(w.money - (m - 100000.0), 100000.0 * 0.0002, 0.5, "Ertrag pro Minute")
	check(w.capital.sell_bond(w, 100000.0) == "", "verkaufen")
	check(w.capital.sell_bond(w, 1.0) != "", "nichts mehr da")
	check(w.capital.buy_bond(w, w.money + 1.0) != "", "zu wenig Geld")


func test_stock_trade_has_fee_and_cap() -> void:
	var w := _world()
	var s: Dictionary = w.capital.stocks[0]
	var price := float(s["price"])
	var m := w.money
	check(w.capital.buy_stock(w, s["id"], 100) == "", "kaufen")
	check_near(w.money, m - 100.0 * price * 1.01, 0.01, "Preis plus 1 % Gebühr")
	check(int(s["owned"]) == 100, "100 gehalten")
	check(w.capital.buy_stock(w, s["id"], w.capital.max_owned(s)) != "", "Obergrenze")
	check(w.capital.sell_stock(w, s["id"], 101) != "", "mehr als gehalten")
	check(w.capital.sell_stock(w, s["id"], 100) == "", "verkaufen")
	check(w.money < m, "Hin und zurück kostet Gebühren")
	check(int(s["owned"]) == 0 and float(s["cost"]) < 0.01, "Bestand leer")


func test_prices_move_deterministically_and_stay_positive() -> void:
	var a := _world()
	var b := _world()
	for i in 600:
		a.capital.step(a, 6.0)
		b.capital.step(b, 6.0)
	var moved := false
	for i in a.capital.stocks.size():
		var pa := float(a.capital.stocks[i]["price"])
		check_near(pa, float(b.capital.stocks[i]["price"]), 0.0001, "gleicher Seed, gleicher Kurs")
		check(pa >= 1.0, "Kurs positiv")
		if absf(pa - float(a.capital.stocks[i]["base"])) > 0.5:
			moved = true
	check(moved, "Kurse bewegen sich")
	check((a.capital.stocks[0]["history"] as PackedFloat32Array).size() > 5, "Verlauf wächst")


func test_dividends_are_paid_on_held_shares_only() -> void:
	var w := _world()
	var s: Dictionary = w.capital.stocks[0]
	w.capital.buy_stock(w, s["id"], 200)
	var m := w.money
	w.capital.step(w, 10.0 * 60.0)
	check(float(s["dividends"]) > 0.0, "Dividende gezahlt")
	check(w.money > m, "Geld gestiegen")
	check(float((w.capital.stocks[1] as Dictionary)["dividends"]) == 0.0, "keine Aktie, keine Dividende")


func test_net_worth_counts_securities_and_loans() -> void:
	var w := _world()
	var nw := w.net_worth()
	w.capital.buy_bond(w, 50000.0)
	check_near(w.net_worth(), nw, 0.01, "Anleihe tauscht Geld gegen Wert")
	w.capital.take_loan(w, 80000.0)
	check_near(w.net_worth(), nw, 0.01, "Kredit: Geld rauf, Schuld rauf")
	var a := w.asset_values()
	check_near(float(a["anleihen"]), 50000.0, 0.01, "Anleihen im Vermögen")


func test_save_roundtrip_keeps_everything() -> void:
	var w := _world()
	w.capital.take_loan(w, 30000.0)
	w.capital.buy_bond(w, 20000.0)
	w.capital.buy_stock(w, "agrar", 50)
	w.capital.step(w, 300.0)
	var d := JSON.parse_string(JSON.stringify(w.capital.to_dict())) as Dictionary
	var c2 := CapitalMarket.new(w.capital.cfg)
	c2.from_dict(d)
	check_near(c2.loan_total(), w.capital.loan_total(), 0.01, "Schuld")
	check_near(c2.bonds, 20000.0, 0.01, "Anleihen")
	check(int(c2.stock_by_id("agrar")["owned"]) == 50, "Aktien")
	check_near(float(c2.stock_by_id("agrar")["price"]), float(w.capital.stock_by_id("agrar")["price"]), 0.001, "Kurs")
	w.capital.step(w, 120.0)
	c2.step(w, 0.0)
	var again := CapitalMarket.new(w.capital.cfg)
	again.from_dict(d)
	check(again.stock_by_id("agrar")["history"].size() == c2.stock_by_id("agrar")["history"].size(), "Verlauf geladen")
