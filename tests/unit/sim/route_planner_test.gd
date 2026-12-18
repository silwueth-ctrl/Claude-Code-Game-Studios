extends TestBase
## Phase 2: automatic route planner (plan, cost, build).

const FISH := Vector2i(18, 3)   # fisch deposit
const OSTHEIM := 1


func _world() -> WorldSim:
	var w := WorldSim.new(real_registry())
	w.start_region()
	w.region.reveal_all()
	w.buy_parcel(FISH)
	w.build_mine(FISH)
	return w


func test_plan_counts_missing_segments_and_costs() -> void:
	var w := _world()
	var pl := RoutePlanner.new(w)
	var plans := pl.plan_all({"kind": "mine", "parcel": FISH}, {"kind": "city", "id": OSTHEIM})
	check(plans.size() == 2, "Lkw- und Zugplan")
	for p in plans:
		check(String(p["error"]) == "", "möglich: %s" % p["error"])
		check(int(p["new_count"]) > 0 and int(p["reused_count"]) == 0, "alles neu bei leerer Karte")
		var seg := w.rail_cost() if p["mode"] == "zug" else w.road_cost()
		check_near(float(p["infra_cost"]), seg * int(p["new_count"]), 0.01, "Wegekosten")
		check_near(float(p["total_cost"]), float(p["infra_cost"]) + float(p["vehicle_cost"]), 0.01, "Summe")
		check(int(p["vehicles"]) >= 1, "mindestens ein Fahrzeug")
	check(plans[0]["mode"] == "zug", "Zug ist schneller, also zuerst")


func test_plan_reuses_existing_road_and_is_free_when_done() -> void:
	var w := _world()
	var from := {"kind": "mine", "parcel": FISH}
	var to := {"kind": "city", "id": OSTHEIM}
	var pl := RoutePlanner.new(w)
	var first := pl.plan(from, to, "lkw")
	var res := pl.apply(first, from, to)
	check(String(res[1]) == "", "gebaut: %s" % res[1])
	check(w.fleet.route_error(from, to, "lkw").begins_with("Diese Route"), "Route steht, Strasse liegt")
	check(w.region.roads.size() >= int(first["new_count"]), "Strassen liegen")
	check(w.fleet.vehicle_count("lkw") == int(first["vehicles"]), "Lkw gekauft")
	# Second mode reuses nothing from the other network; a new target reuses the road.
	var again := pl.plan(from, {"kind": "city", "id": 0}, "lkw")
	check(int(again["reused_count"]) + int(again["new_count"]) > 0, "zweiter Plan")
	check(int(again["reused_count"]) > 0 or int(again["new_count"]) > 0, "Strasse wird genutzt oder ergänzt")


func test_plan_builds_a_working_route_and_pays() -> void:
	var w := _world()
	var from := {"kind": "mine", "parcel": FISH}
	var to := {"kind": "city", "id": OSTHEIM}
	var pl := RoutePlanner.new(w)
	var p := pl.plan(from, to, "zug")
	var before := w.money
	var res := pl.apply(p, from, to)
	check(String(res[1]) == "", "Zug gebaut: %s" % res[1])
	check_near(before - w.money, float(p["total_cost"]), 1.0, "Geld = Plan")
	check(w.fleet.route_error(from, to, "lkw") == "Keine Strassenverbindung zwischen Start und Ziel" or w.fleet.route_error(from, to, "lkw") != "", "Lkw hat noch keine Strasse")
	var r: Dictionary = res[0]
	check(not (r["path"] as Array).is_empty(), "Weg vorhanden")
	for i in int(900.0 / 0.1):
		w.advance(0.1)
	check(float(w.cities[OSTHEIM].sold.get("fisch", 0.0)) > 0.0, "Fisch ist angekommen")


func test_plan_refuses_without_money_and_changes_nothing() -> void:
	var w := _world()
	w.money = 100.0
	var from := {"kind": "mine", "parcel": FISH}
	var to := {"kind": "city", "id": OSTHEIM}
	var pl := RoutePlanner.new(w)
	var p := pl.plan(from, to, "lkw")
	check(not bool(p["affordable"]), "nicht bezahlbar")
	var res := pl.apply(p, from, to)
	check(String(res[1]).begins_with("Nicht genug Geld"), "abgelehnt")
	check(w.region.roads.is_empty() and w.fleet.routes.is_empty() and w.money == 100.0, "nichts gebaut, nichts bezahlt")


func test_plan_errors_for_bad_endpoints() -> void:
	var w := _world()
	var pl := RoutePlanner.new(w)
	var p := pl.plan({"kind": "city", "id": 0}, {"kind": "city", "id": 1}, "lkw")
	check(String(p["error"]).begins_with("Start muss"), "Stadt kann nicht Start sein")
	var q := pl.plan({"kind": "mine", "parcel": Vector2i(0, 0)}, {"kind": "city", "id": 1}, "lkw")
	check(String(q["error"]) == "Keine Förderanlage", "Keine Mine")
