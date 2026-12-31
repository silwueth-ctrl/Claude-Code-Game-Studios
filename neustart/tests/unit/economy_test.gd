## Tests für Economy und das Geld in der Simulation.
extends RefCounted


func _eco(start: float) -> Economy:
	var e := Economy.new()
	e.setup('{"start_money": %d, "refund_ratio": 1.0, "plot_cost_per_cell": 2, "belt_cost": 10}' % int(start), null)
	e.sell_prices = {"eisen": 10.0, "eisenerz": 1.0}
	e.buy_prices = {"eisenerz": 2.0, "kohle": 1.0}
	return e


func test_cannot_build_without_money() -> String:
	var e := _eco(100.0)
	if e.pay_build(150.0):
		return "Bau ohne genug Geld wurde bezahlt"
	if not e.pay_build(100.0) or e.balance != 0.0:
		return "Bau mit genau genug Geld ging nicht"
	return ""


func test_refund_and_negative_balance() -> String:
	var e := _eco(100.0)
	e.pay_build(80.0)
	e.refund_build(80.0)
	if e.balance != 100.0:
		return "Abreissen sollte alles zurückgeben, Konto %.0f" % e.balance
	for i in 60:
		e.buy("eisenerz")  # 120 Ausgaben
	if e.balance >= 0.0:
		return "Einkauf sollte ins Minus gehen dürfen"
	return "" if not e.can_afford(1.0) else "im Minus darf man nicht bauen"


func test_format_with_apostrophe() -> String:
	var e := _eco(0.0)
	if e.format(12500.0) != "12'500 Fr.":
		return "Format falsch: %s" % e.format(12500.0)
	return "" if e.format(-300.0) == "-300 Fr." and e.format(1234567.0) == "1'234'567 Fr." else "Format falsch"


func test_plot_cost_from_size() -> String:
	return "" if _eco(0.0).plot_cost(Rect2i(0, 0, 10, 6)) == 120.0 else "Landpreis falsch"


func test_chain_earns_money() -> String:
	var bg := BuildingGrid.new()
	var sim := Simulation.new()
	sim.buildings = bg
	sim.belts = BeltSystem.new()
	var e := _eco(1000.0)
	sim.economy = e
	var east := Vector2i(1, 0)
	sim.objects[bg.add("dock_in", Rect2i(0, 2, 2, 2), 1, east)] = SimDock.new(true, "eisenerz", 30.0, 10)
	sim.objects[bg.add("dock_in_kohle", Rect2i(0, 4, 2, 2), 1, east)] = SimDock.new(true, "kohle", 30.0, 10)
	sim.objects[bg.add("hochofen", Rect2i(6, 2, 3, 3), 1, east)] = SimMachine.new({"eisenerz": 2, "kohle": 1}, {"eisen": 1}, 4.0, 10)
	var dout: int = bg.add("dock_out", Rect2i(18, 2, 2, 2), 1, Vector2i(-1, 0))
	sim.objects[dout] = SimDock.new(false, "", 0.0, 10)
	for x in range(2, 6):
		sim.belts.set_belt(Vector2i(x, 2), east)
		sim.belts.set_belt(Vector2i(x, 4), east)
	for x in range(9, 18):
		sim.belts.set_belt(Vector2i(x, 2), east)
	for i in 3000:  # 300 s
		sim.step(0.1)
	var profit: float = sim.profit_per_min()
	var delivered: int = (sim.objects[dout] as SimDock).delivered
	var bal: float = e.balance
	sim.free()
	# 15 Eisen/min * 10 = 150 Verkauf; Einkauf 30 Erz * 2 + 15..30 Kohle * 1 -> Gewinn 60 bis 75 pro Min
	if profit < 55.0 or profit > 80.0:
		return "Gewinn pro Min sollte etwa 60-75 sein, war %.1f" % profit
	if delivered < 50:
		return "zu wenig geliefert: %d" % delivered
	return "" if bal > 1000.0 else "Konto sollte gewachsen sein, ist %.0f" % bal


func test_profit_display_is_rounded() -> String:
	var e := _eco(0.0)
	e.profit_display_step = 5.0
	if e.round_profit(283.0) != 285.0 or e.round_profit(281.0) != 280.0:
		return "Rundung falsch: %.0f / %.0f" % [e.round_profit(283.0), e.round_profit(281.0)]
	return ""


func test_upkeep_costs_money_even_when_idle() -> String:
	var bg := BuildingGrid.new()
	var sim := Simulation.new()
	sim.buildings = bg
	sim.belts = BeltSystem.new()
	var e := _eco(1000.0)
	e.belt_upkeep_per_min = 1.0
	sim.economy = e
	sim.upkeep_per_min = {"hochofen": 30.0}
	sim.objects[bg.add("hochofen", Rect2i(0, 0, 3, 3), 1, Vector2i(1, 0))] = SimMachine.new({"eisenerz": 2}, {"eisen": 1}, 4.0, 10)
	sim.belts.set_belt(Vector2i(5, 5), Vector2i(1, 0))
	sim.belts.set_belt(Vector2i(6, 5), Vector2i(1, 0))
	if not is_equal_approx(sim.upkeep_total_per_min(), 32.0):
		return "Unterhalt sollte 32 pro Min sein, war %.1f" % sim.upkeep_total_per_min()
	for i in 600:  # 60 s, Ofen wartet die ganze Zeit
		sim.step(0.1)
	var bal: float = e.balance
	var profit: float = sim.profit_per_min()
	sim.free()
	if absf(bal - 968.0) > 0.5:
		return "nach 1 Min sollte das Konto 968 sein, ist %.1f" % bal
	return "" if absf(profit + 32.0) < 1.0 else "Gewinn sollte -32 pro Min sein, war %.1f" % profit


func test_free_build_costs_nothing_and_refunds_nothing() -> String:
	var e := Economy.new()
	e.set_balance(100.0)
	e.free_build = true
	if not e.pay_build(5000.0) or e.balance != 100.0:
		return "Gratis bauen hat Geld abgezogen oder verweigert"
	e.refund_build(5000.0)
	return "" if e.balance == 100.0 else "Abreissen hat im Gratis-Modus Geld gegeben"
