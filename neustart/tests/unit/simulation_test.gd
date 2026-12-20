## Durchlauf-Test: Eingangs-Dock -> Band -> Hochofen -> Band -> Ausgangs-Dock.
extends RefCounted


func test_chain_delivers_iron() -> String:
	var bg := BuildingGrid.new()
	var belts := BeltSystem.new()
	var sim := Simulation.new()
	sim.buildings = bg
	sim.belts = belts
	var plot := Rect2i(0, 0, 20, 6)
	# Eingangs-Dock am Westrand, Ware fliesst nach Osten
	var din: int = bg.add("dock_in", Rect2i(0, 2, 2, 2), 1, Vector2i(1, 0))
	sim.objects[din] = SimDock.new(true, "eisenerz", 30.0, 10)
	# Hochofen 3x3, Ausgang nach Osten
	var oven: int = bg.add("hochofen", Rect2i(6, 2, 3, 3), 1, Vector2i(1, 0))
	sim.objects[oven] = SimMachine.new({"eisenerz": 2}, {"eisen": 1}, 4.0, 10)
	# Ausgangs-Dock am Ostrand (innen = Westen)
	var dout: int = bg.add("dock_out", Rect2i(18, 2, 2, 2), 1, Vector2i(-1, 0))
	sim.objects[dout] = SimDock.new(false, "", 0.0, 10)
	for x in range(2, 6):
		belts.set_belt(Vector2i(x, 2), Vector2i(1, 0))
	for x in range(9, 18):
		belts.set_belt(Vector2i(x, 2), Vector2i(1, 0))
	for i in 1200:  # 120 s
		sim.step(0.1)
	var delivered: int = (sim.objects[dout] as SimDock).delivered
	var ist: float = sim.rate_per_min(oven)
	var soll: float = sim.target_per_min(oven)
	sim.free()
	if not is_equal_approx(soll, 15.0):
		return "Soll sollte 15 sein, war %.1f" % soll
	if absf(ist - soll) > 2.5:
		return "Ist sollte nahe am Soll sein (Dock liefert genau genug), war %.1f" % ist
	# Soll 15 Eisen/min; nach Anlaufzeit sollten in 2 min deutlich über 20 ankommen.
	return "" if delivered >= 20 else "nur %d Eisen geliefert" % delivered


func test_starved_furnace_shows_low_rate() -> String:
	var bg := BuildingGrid.new()
	var sim := Simulation.new()
	sim.buildings = bg
	sim.belts = BeltSystem.new()
	var din: int = bg.add("dock_in", Rect2i(0, 2, 2, 2), 1, Vector2i(1, 0))
	sim.objects[din] = SimDock.new(true, "eisenerz", 10.0, 10)  # nur 10 Erz/min statt 30
	var oven: int = bg.add("hochofen", Rect2i(3, 2, 3, 3), 1, Vector2i(1, 0))
	sim.objects[oven] = SimMachine.new({"eisenerz": 2}, {"eisen": 1}, 4.0, 10)
	sim.belts.set_belt(Vector2i(2, 2), Vector2i(1, 0))
	for i in 1200:
		sim.step(0.1)
	var ratio: float = sim.rate_per_min(oven) / sim.target_per_min(oven)
	sim.free()
	return "" if ratio < 0.5 else "Auslastung sollte bei zu wenig Erz niedrig sein, war %.2f" % ratio


func test_furnace_rate_never_above_target() -> String:
	var bg := BuildingGrid.new()
	var sim := Simulation.new()
	sim.buildings = bg
	sim.belts = BeltSystem.new()
	var din: int = bg.add("dock_in", Rect2i(0, 2, 2, 2), 1, Vector2i(1, 0))
	sim.objects[din] = SimDock.new(true, "eisenerz", 60.0, 10)  # mehr Erz als nötig
	var oven: int = bg.add("hochofen", Rect2i(3, 2, 3, 3), 1, Vector2i(1, 0))
	sim.objects[oven] = SimMachine.new({"eisenerz": 2}, {"eisen": 1}, 4.0, 10)
	var dout: int = bg.add("dock_out", Rect2i(7, 2, 2, 2), 1, Vector2i(-1, 0))
	sim.objects[dout] = SimDock.new(false, "", 0.0, 10)
	sim.belts.set_belt(Vector2i(2, 2), Vector2i(1, 0))
	sim.belts.set_belt(Vector2i(6, 2), Vector2i(1, 0))
	var highest_oven: float = 0.0
	var highest_dock: float = 0.0
	for i in 3000:  # 300 s, ab 40 s prüfen (Anlauf und volles Messfenster)
		sim.step(0.1)
		if sim.time > 40.0:
			highest_oven = maxf(highest_oven, sim.rate_per_min(oven))
			highest_dock = maxf(highest_dock, sim.rate_per_min(dout))
	sim.free()
	if highest_oven > 15.01:
		return "Hochofen zeigte %.2f pro Min, mehr als möglich" % highest_oven
	return "" if highest_dock <= 15.01 else "Ausgangs-Dock zeigte %.2f pro Min" % highest_dock
