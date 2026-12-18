extends TestBase
## Phase 2: scouts find the hidden deposits.

const ORE := Vector2i(4, 1)      # eisenerz, far from Talstadt (start help does not reach it)
const COAL := Vector2i(5, 3)     # kohle, close to Talstadt (known from the start)


func _world() -> WorldSim:
	var w := WorldSim.new(real_registry())
	w.start_region()
	return w


func _fly(w: WorldSim, seconds: float) -> void:
	for i in int(seconds / 0.05):
		w.advance(0.05)


func test_far_deposits_start_hidden() -> void:
	var w := _world()
	check(w.region.is_known(COAL), "Kohle nahe der Stadt ist von Anfang an bekannt")
	check(not w.region.is_known(ORE), "Eisenerz ist unbekannt")
	w.region.owned[ORE] = true
	check(w.build_mine(ORE) == "Hier gibt es kein Vorkommen", "unbekanntes Vorkommen verrät sich nicht")
	var plain := WorldSim.new(real_registry())
	plain.start_region()
	var before := plain.region.price(ORE)
	plain.region.reveal_all()
	check(plain.region.price(ORE) > before, "Aufschlag erst nach dem Fund")


func test_scout_costs_and_needs_money() -> void:
	var w := _world()
	check(w.scouts.send(ORE) == "Erst einen Scout kaufen", "ohne Scout kein Einsatz")
	var m := w.money
	check(w.scouts.buy() == "" and w.scouts.count() == 1, "Scout kaufen")
	check_near(m - w.money, w.scouts.cost(), 0.01, "kostet den Preis")
	m = w.money
	check(w.scouts.send(ORE) == "", "losschicken")
	check_near(m - w.money, w.scouts.mission_cost(), 0.01, "Einsatz kostet")
	check(w.scouts.send(COAL) == "Alle Scouts sind unterwegs", "ein Scout, ein Einsatz")
	w.set_money(10.0)
	var w2 := _world()
	w2.scouts.buy()
	w2.set_money(10.0)
	check(w2.scouts.send(ORE).begins_with("Nicht genug Geld"), "zu wenig Geld")


func test_scout_finds_deposits_on_the_way_and_returns() -> void:
	var w := _world()
	var found: Array[Vector2i] = []
	w.deposit_found.connect(func(q: Vector2i) -> void: found.append(q))
	w.scouts.buy()
	w.scouts.send(ORE)
	var sc: Dictionary = w.scouts.scouts[0]
	check(String(sc["state"]) == "hin", "fliegt hin")
	_fly(w, 120.0)
	check(w.region.is_known(ORE), "Eisenerz gefunden")
	check(found.has(ORE), "Meldung kam")
	check(int(sc["found"]) >= 1, "Scout zählt Funde")
	check(String(sc["state"]) == "bereit", "zurück in der Stadt")
	check(not w.region.is_known(Vector2i(16, 10)), "weit entfernte Vorkommen bleiben verborgen")
	w.region.owned[ORE] = true
	check(w.build_mine(ORE) == "", "gefundenes Vorkommen lässt sich bebauen")


func test_scouts_cost_wages_and_upkeep_and_save_roundtrip() -> void:
	var w := _world()
	var base := w.running_costs()
	w.scouts.buy()
	w.scouts.send(ORE)
	_fly(w, 1.0)
	var rc := w.running_costs()
	check(float(rc["lohn"]) > float(base["lohn"]) and float(rc["unterhalt"]) > float(base["unterhalt"]), "Lohn und Unterhalt")
	var data := SaveGame.capture(w)
	var w2 := WorldSim.new(real_registry())
	check(SaveGame.apply(w2, JSON.parse_string(JSON.stringify(data))) == "", "Laden")
	check(w2.scouts.count() == 1 and String(w2.scouts.scouts[0]["state"]) == "hin", "Scout im Flug gespeichert")
	check(w2.region.known.size() == w.region.known.size(), "bekannte Vorkommen gespeichert")


func test_old_save_without_scouts_knows_everything() -> void:
	var w := _world()
	var data: Dictionary = JSON.parse_string(JSON.stringify(SaveGame.capture(w)))
	(data["region"] as Dictionary).erase("known")
	(data["region"] as Dictionary).erase("scouts")
	var w2 := WorldSim.new(real_registry())
	check(SaveGame.apply(w2, data) == "", "Laden")
	check(w2.region.known.size() == w2.region.deposits.size(), "alte Spielstände: alles bekannt")
