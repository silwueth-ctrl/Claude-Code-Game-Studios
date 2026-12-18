extends TestBase
## Phase 1, step 1: region map, land purchase, factories on parcels and the
## real account (wages, upkeep, interest).


func _world() -> WorldSim:
	var w := WorldSim.new(real_registry())
	w.start_region()
	return w


## First buildable parcel at least [param min_dist] parcels from the city.
func _free_parcel(w: WorldSim, min_dist := 3.0) -> Vector2i:
	for y in w.region.size.y:
		for x in w.region.size.x:
			var p := Vector2i(x, y)
			if w.region.buildable(p) and w.region.city_distance(p) >= min_dist and w.region.buildable(p + Vector2i(1, 0)) and w.region.buildable(p + Vector2i(0, 1)) and w.region.buildable(p + Vector2i(1, 1)):
				return p
	return Vector2i(-1, -1)


func test_region_loads_from_data() -> void:
	var w := _world()
	check(w.is_region(), "Region aktiv")
	check(w.region.size == Vector2i(30, 20), "Karte 30×20 Parzellen (ist %s)" % w.region.size)
	check(w.region.cities.size() == 3, "drei Städte (ist %d)" % w.region.cities.size())
	check((w.region.cities[0]["parcels"] as Array).size() == 9, "Talstadt 3×3 Parzellen")
	check(w.cities.size() == 3 and w.cities[1].name == "Ostheim", "Städte aus den Daten")
	check_near(w.money, float(w.reg.region["start_money"]), 0.1, "Startgeld der Region")
	check(w.plots.is_empty(), "Region startet ohne Fabrik")


func test_land_price_rises_near_the_city_and_water_is_not_for_sale() -> void:
	var w := _world()
	var near := Vector2i(6, 5)   # next to the city
	var far := Vector2i(12, 13)
	check(w.region.price(near) > w.region.price(far), "Land neben der Stadt teurer (%.0f > %.0f)" % [w.region.price(near), w.region.price(far)])
	check_near(w.region.price(far), 10000.0, 0.1, "weit weg = Grundpreis")
	check(not w.buy_parcel(Vector2i(19, 0)).is_empty(), "See lässt sich nicht kaufen")
	check(not w.buy_parcel(Vector2i(0, 0)).is_empty(), "Berg lässt sich nicht kaufen")
	check(not w.buy_parcel(Vector2i(8, 5)).is_empty(), "Stadt lässt sich nicht kaufen")


func test_buy_and_sell_parcel_moves_money() -> void:
	var w := _world()
	var p := _free_parcel(w)
	var price := w.region.price(p)
	check(w.buy_parcel(p).is_empty(), "Parzelle kaufen")
	check_near(w.money, float(w.reg.region["start_money"]) - price, 0.1, "Kaufpreis abgezogen")
	check(not w.buy_parcel(p).is_empty(), "nicht zweimal kaufen")
	check(w.sell_parcel(p).is_empty(), "leere Parzelle verkaufen")
	check_near(w.money, float(w.reg.region["start_money"]), 0.1, "voller Preis zurück")
	check_near(float(w.economy.totals.get("land", 0.0)), 0.0, 0.1, "Landkauf und Verkauf heben sich auf")


func test_factory_needs_own_land_and_big_one_needs_four_parcels() -> void:
	var w := _world()
	var p := _free_parcel(w)
	var err: Array[String] = []
	check(w.build_factory(p, "mittel", err) == null, "ohne Land keine Fabrik")
	w.buy_parcel(p)
	err.clear()
	check(w.build_factory(p, "gross", err) == null, "Gross braucht 2×2 Parzellen")
	var plot := w.build_factory(p, "mittel", err)
	check(plot != null, "Mittlere Fabrik auf eigener Parzelle: %s" % [err])
	check(w.region.parcel_of_cell(plot.origin) == p, "Fabrik steht auf der Parzelle")
	check(plot.origin == p * 24 + Vector2i(2, 2), "Mittel 20×20 mittig auf 24×24")
	check(not w.sell_parcel(p).is_empty(), "bebautes Land nicht verkaufen")
	check(w.remove_factory(plot).is_empty(), "leere Fabrik abreissen")
	check(w.plots.is_empty() and not w.region.sites.has(p), "Fabrik weg, Parzelle frei")
	var q := p + Vector2i(0, 0)
	for d: Vector2i in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
		w.buy_parcel(q + d)
	err.clear()
	var big := w.build_factory(q, "gross", err)
	check(big != null, "Grosse Fabrik auf 2×2 Parzellen: %s" % [err])
	check(w.region.sites.size() == 4, "belegt 4 Parzellen")


func test_running_costs_only_while_live() -> void:
	var w := _world()
	var p := _free_parcel(w)
	w.buy_parcel(p)
	var err: Array[String] = []
	var plot := w.build_factory(p, "mittel", err)
	check(w.build(plot, "hochofen", Vector2i(5, 5), 0).is_empty(), "Hochofen bauen")
	var before := w.money
	for i in 1200:   # 60 s, still in edit mode
		w.advance(0.05)
	check_near(w.money, before, 0.01, "im Edit-Modus keine laufenden Kosten")
	plot.edit_mode = false
	var rc := w.running_costs()
	check_near(float(rc["lohn"]), 2 * float(w.economy.cfg["wage_per_worker_min"]), 0.01, "Hochofen 2×2 = 2 Arbeiter × Lohn")
	check_near(float(rc["unterhalt"]), 25.0 + 2500.0 * 0.002, 0.01, "Unterhalt Halle + 0.2 % des Hochofens")
	for i in 1200:   # 60 s live
		w.advance(0.05)
	check_near(before - w.money, float(rc["summe"]), 0.5, "eine Minute kostet die angezeigte Summe")
	check(float(w.economy.totals.get("lohn", 0.0)) < 0.0, "Löhne gebucht")


func test_debt_costs_interest_and_blocks_buying() -> void:
	var w := _world()
	w.set_money(-10000.0)
	for i in 1200:
		w.advance(0.05)
	check_near(w.money, -10000.0 - 10000.0 * 0.0005, 0.05, "Zins auf Schulden pro Minute")
	var p := _free_parcel(w)
	check(w.buy_parcel(p).begins_with("Nicht genug Geld"), "mit Schulden kein Landkauf")


func test_region_survives_save_and_load() -> void:
	var w := _world()
	var p := _free_parcel(w)
	w.buy_parcel(p)
	var err: Array[String] = []
	var plot := w.build_factory(p, "mittel", err)
	w.build(plot, "hochofen", Vector2i(5, 5), 0)
	var data := SaveGame.capture(w)
	var w2 := WorldSim.new(w.reg)
	check(SaveGame.apply(w2, JSON.parse_string(JSON.stringify(data))).is_empty(), "laden ohne Fehler")
	check(w2.is_region(), "Region nach dem Laden")
	check(w2.region.owned.has(p) and w2.region.sites.has(p), "Besitz und Fabrik-Parzelle geladen")
	check_near(w2.money, w.money, 0.01, "Kontostand geladen")
	check(w2.plots.size() == 1 and w2.plots[0].origin == plot.origin, "Fabrik an der gleichen Stelle")
	check_near(float(w2.economy.totals.get("bau", 0.0)), float(w.economy.totals.get("bau", 0.0)), 0.01, "Buchungen geladen")
