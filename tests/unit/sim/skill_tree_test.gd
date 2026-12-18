extends TestBase
## Skilltree: one connected tree of nodes, points from the level, unlocking
## next to unlocked nodes, ranks on the circles around a node and the bonuses
## reaching the simulation (speed, buffers, power, price, vehicles).


func _world() -> WorldSim:
	var w := WorldSim.new(real_registry())
	w.freebuild = true
	return w


## Gives [param n] bonus points so buying does not depend on revenue.
func _points(w: WorldSim, n: int) -> void:
	w.reg.skills.add_bonus_points(n)


func test_level_and_points_follow_revenue() -> void:
	var w := _world()
	var sk := w.reg.skills
	check(sk.enabled(), "skills.json geladen")
	check(sk.level_for(0.0) == 1, "Level 1 ohne Umsatz")
	check(sk.level_for(sk.revenue_for_level(2)) == 2, "Level 2 an der Schwelle")
	check(sk.level_for(sk.revenue_for_level(2) - 1.0) == 1, "knapp darunter noch Level 1")
	check(sk.points_total(sk.revenue_for_level(4)) == 3, "ein Punkt pro Level-Aufstieg")
	check(sk.level_for(1e30) == int(sk.cfg["levels"]["max"]), "Level ist gedeckelt")
	w.trader_income = sk.revenue_for_level(3)
	check(w.skill_level() == 3, "Testareal: Umsatz = Händlererlös")


func test_tree_is_one_connected_tree_with_every_machine() -> void:
	var w := _world()
	var sk := w.reg.skills
	for mid: String in w.reg.machines:
		check(sk.nodes.has("m:" + mid), "Knoten für Maschine " + mid)
	for id: String in sk.nodes:
		var cur := id
		var steps := 0
		while cur != SkillTree.ROOT and steps < 50:
			cur = String(sk.nodes[cur]["parent"])
			steps += 1
		check(cur == SkillTree.ROOT, "%s führt zur Mitte" % id)
	# no two nodes on top of each other
	var ids: Array = sk.nodes.keys()
	var min_d := 1e9
	for i in ids.size():
		for j in range(i + 1, ids.size()):
			min_d = minf(min_d, ((sk.nodes[ids[i]]["pos"] as Vector2) - (sk.nodes[ids[j]]["pos"] as Vector2)).length())
	check(min_d > 60.0, "Knoten überlappen nicht (kleinster Abstand %.0f)" % min_d)


func test_unlock_only_next_to_unlocked_and_costs_points() -> void:
	var w := _world()
	var sk := w.reg.skills
	check(w.unlock_skill("hub:Metall").contains("Skillpunkt"), "ohne Punkt kein Freischalten")
	_points(w, 10)
	check(not w.unlock_skill("m:hochofen").is_empty(), "Maschine erst nach ihrem Kategorie-Knoten")
	check(w.unlock_skill("hub:Metall").is_empty(), "Kategorie-Knoten neben der Mitte")
	check(sk.is_unlocked("hub:Metall"), "freigeschaltet")
	var first: String = (sk.nodes["hub:Metall"]["children"] as Array)[0]
	check(w.unlock_skill(first).is_empty(), "Kind des freigeschalteten Knotens")
	check(sk.spent_total == 2 and sk.points_free(w.skill_revenue()) == 8, "Punkte stimmen")
	check(not w.unlock_skill(first).is_empty(), "doppelt geht nicht")


func test_ranks_need_unlocked_node_and_stop_at_max() -> void:
	var w := _world()
	var sk := w.reg.skills
	_points(w, 20)
	check(w.buy_skill("hub:Metall", "speed").contains("freischalten"), "Kreise erst nach dem Freischalten")
	w.unlock_skill("hub:Metall")
	for i in sk.max_rank():
		check(w.buy_skill("hub:Metall", "speed").is_empty(), "Stufe %d" % (i + 1))
	check(w.buy_skill("hub:Metall", "speed").contains("höchster"), "darüber kein Kauf")
	check(sk.rank("hub:Metall", "speed") == sk.max_rank(), "Leiter endet")


func test_machine_speed_buffers_power_and_price() -> void:
	var w := _world()
	var base_power := w.reg.machine_power_kw("hochofen", 0)
	var base_cost := w.cost_of("hochofen")
	var base_rate := float(w.reg.machine_target_rates("hochofen", 0)["eisen"])
	var other_rate := float(w.reg.machine_target_rates("kupferschmelze", 0).values()[0])
	_points(w, 40)
	w.unlock_skill("hub:Metall")
	w.unlock_skill("m:hochofen")
	for i in 3:
		w.buy_skill("m:hochofen", "speed")
	w.buy_skill("hub:Metall", "speed")
	w.buy_skill("m:hochofen", "cost")
	w.buy_skill("m:hochofen", "efficiency")
	var sp := w.reg.skills.mult("m:hochofen", "speed") * w.reg.skills.mult("hub:Metall", "speed")
	check_near(w.reg.machine_target_rates("hochofen", 0)["eisen"], base_rate * sp, 0.001, "Maschine plus Kategorie wirken zusammen")
	check(sp > 1.27, "Geschwindigkeit III + Kategorie I")
	check(w.cost_of("hochofen") < base_cost, "Baukosten sinken")
	check(w.reg.machine_power_kw("hochofen", 0) < base_power, "Strom sinkt")
	check_near(w.reg.machine_target_rates("kupferschmelze", 0).values()[0], other_rate * w.reg.skills.mult("hub:Metall", "speed"), 0.001, "Schwester-Maschine nur mit Kategorie-Bonus")
	check_near(w.cost_of("dock_eingang"), float(w.reg.get_def("dock_eingang").get("cost", 0.0)), 0.001, "andere Dinge unberührt")


func test_machine_runs_faster() -> void:
	var slow := _world()
	var fast := _world()
	_points(fast, 10)
	fast.unlock_skill("hub:Metall")
	fast.unlock_skill("m:hochofen")
	for i in 3:
		fast.buy_skill("m:hochofen", "speed")
	var made: Array[int] = []
	for w: WorldSim in [slow, fast]:
		var p := w.add_plot("klein")
		w.build(p, "dock_eingang", Vector2i(0, 5), 0)
		w.build(p, "dock_eingang", Vector2i(0, 7), 0)
		p.sim.set_dock_product(p.sim.dock_at(Vector2i(0, 5)).id, "eisenerz")
		p.sim.set_dock_product(p.sim.dock_at(Vector2i(0, 7)).id, "kohle")
		for x in range(1, 4):
			w.build(p, "foerderband", Vector2i(x, 5), 0)
			w.build(p, "foerderband", Vector2i(x, 7), 0)
		check(w.build(p, "hochofen", Vector2i(4, 5), 0).is_empty(), "Hochofen gebaut")
		p.edit_mode = false
		for i in 1200:
			w.advance(0.05)
		var m: SimMachine = p.sim.machine_at(Vector2i(4, 5))
		made.append(int(m.out_meter.total(p.sim.time)) if m != null else 0)
	check(made[1] >= made[0], "schnellere Maschine macht nicht weniger (%d gegen %d)" % [made[1], made[0]])


func test_vehicle_and_forklift_nodes() -> void:
	var w := _world()
	w.start_region()
	_points(w, 30)
	var cap := w.fleet.pallets_per_truck()
	var mps := w.fleet.speed_mps()
	var price := w.fleet.truck_cost()
	var train_mps := w.fleet.speed_mps({"mode": TruckFleet.MODE_TRAIN})
	w.unlock_skill("hub:transport")
	w.unlock_skill("v:lkw")
	for i in 2:
		w.buy_skill("v:lkw", "speed")
		w.buy_skill("v:lkw", "capacity")
	w.buy_skill("v:lkw", "cost")
	check(w.fleet.pallets_per_truck() > cap, "mehr Paletten pro Lkw")
	check(w.fleet.speed_mps() > mps, "Lkw schneller")
	check(w.fleet.truck_cost() < price, "Lkw billiger")
	check_near(w.fleet.speed_mps({"mode": TruckFleet.MODE_TRAIN}), train_mps, 0.0001, "Zug hat seinen eigenen Knoten")
	w.unlock_skill("v:stapler")
	w.buy_skill("v:stapler", "speed")
	check(w.reg.skills.mult("v:stapler", "speed") > 1.0, "Staplertempo")


func test_respec_and_save_roundtrip() -> void:
	var w := _world()
	_points(w, 8)
	w.unlock_skill("hub:Metall")
	w.unlock_skill("m:hochofen")
	w.buy_skill("m:hochofen", "speed")
	w.buy_skill("m:hochofen", "speed")
	w.unlock_skill("hub:transport")
	w.unlock_skill("v:stapler")
	var text := JSON.stringify(SaveGame.capture(w))
	var w2 := WorldSim.new(real_registry())
	var err := SaveGame.apply(w2, JSON.parse_string(text))
	check(err.is_empty(), "Laden ohne Fehler: " + err)
	check(w2.reg.skills.is_unlocked("m:hochofen") and w2.reg.skills.is_unlocked("v:stapler"), "Knoten kommen aus dem Spielstand")
	check(w2.reg.skills.rank("m:hochofen", "speed") == 2, "Stufen kommen aus dem Spielstand")
	check(w2.reg.skills.spent_total == 6, "ausgegebene Punkte stimmen")
	check(w2.skill_points_free() == 2, "freie Punkte stimmen")
	w.money = 0.0
	w.freebuild = false
	check(not w.respec_skills().is_empty(), "Zurücksetzen kostet Geld")
	w.set_money(1e6)
	check(w.respec_skills().is_empty(), "Zurücksetzen mit Geld")
	check(w.reg.skills.spent_total == 0 and w.skill_points_free() == 8, "Punkte zurück")
	check(not w.reg.skills.is_unlocked("hub:Metall") and w.reg.skills.mult("m:hochofen", "speed") == 1.0, "Bonus und Knoten weg")
