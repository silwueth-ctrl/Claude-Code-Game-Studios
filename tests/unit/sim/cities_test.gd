extends TestBase
## Phase 2: several towns, growth and special orders.


func _world() -> WorldSim:
	var w := WorldSim.new(real_registry())
	w.start_region()
	return w


## Gives town [param c] a full cover of every need for [param seconds].
func _feed(w: WorldSim, c: SimCity, seconds: float) -> void:
	var t := 0.0
	while t < seconds:
		w.time += 1.0
		for p: String in c.needs:
			c.deliver(p, float(c.needs[p]) / 60.0 + 1.0, w.time)
		c.step(1.0, w.time)
		t += 1.0


func test_towns_are_found_from_the_map() -> void:
	var w := _world()
	check(w.region.cities.size() == 3, "drei Städte")
	check(w.region.city_at(Vector2i(8, 5)) == 0, "Talstadt bei 8·5")
	check(w.region.city_at(Vector2i(26, 4)) == 1, "Ostheim bei 26·4")
	check(w.region.city_at(Vector2i(7, 18)) == 2, "Bergheim bei 7·18")
	check(w.region.city_at(Vector2i(0, 0)) == -1, "Berg ist keine Stadt")
	check(w.region.city_name(1) == "Ostheim", "Name aus den Daten")
	check(w.region.city_site(1)[1] == 2, "Ostheim ist 2×2")


func test_towns_have_own_needs_and_prices() -> void:
	var w := _world()
	check(w.cities[0].wants("stahl") and w.cities[2].wants("stahl"), "Talstadt und Bergheim wollen Stahl")
	check(not w.cities[1].wants("stahl"), "Ostheim will keinen Stahl")
	check(w.cities[1].wants("fisch") and float(w.cities[1].needs["fisch"]) > float(w.cities[0].needs["fisch"]) * 0.5, "Ostheim will viel Fisch")
	check(w.cities[2].unit_price("stahl") > w.cities[0].unit_price("stahl"), "Bergheim zahlt mehr")


func test_land_price_follows_the_nearest_town() -> void:
	var w := _world()
	var near_east := Vector2i(24, 4)
	var far := Vector2i(14, 8)
	check(w.region.price(near_east) > w.region.price(far), "Land bei Ostheim teurer als in der Wildnis")


func test_town_grows_when_needs_are_met_and_stops_at_the_cap() -> void:
	var w := _world()
	var c := w.cities[1]
	var start := c.population
	_feed(w, c, 600.0)
	check(c.population > start, "Stadt wächst bei gedecktem Bedarf (%d → %d)" % [start, c.population])
	check_near(float(c.needs["fisch"]), 4.0 * c.population / 1000.0, 0.01, "Bedarf wächst mit")
	_feed(w, c, 60.0 * 600.0)
	check(c.population == c.max_population(), "Wachstum stoppt bei der Obergrenze")


func test_town_does_not_grow_without_deliveries() -> void:
	var w := _world()
	var c := w.cities[0]
	for i in 600:
		w.time += 1.0
		c.step(1.0, w.time)
	check(c.population == c.start_population, "ohne Lieferung keine Zunahme")


func test_special_order_pays_a_bonus_and_expires() -> void:
	var w := _world()
	var c := w.cities[0]
	check(c.order.is_empty(), "am Anfang kein Auftrag")
	for i in int(60.0 * 40.0):
		c.step(1.0, float(i))
		if not c.order.is_empty():
			break
	check(not c.order.is_empty(), "nach einiger Zeit kommt ein Sonderauftrag")
	var p := String(c.order["p"])
	var want := float(c.order["n"])
	var res: Array = c.deliver(p, want, 0.0)
	check_near(float(res[0]), want, 0.01, "Auftrag wird ganz abgenommen")
	var open_before := float(c.open[p])
	check(float(res[1]) >= want * c.unit_price(p) * 1.4, "Bonus auf den Preis")
	check(c.orders_done == 1 and c.order.is_empty(), "Auftrag erledigt")
	check_near(float(c.open[p]), open_before, 0.01, "offener Normalbedarf bleibt unberührt")
	# The next one runs out of time.
	for i in int(60.0 * 60.0):
		c.step(1.0, float(i))
		if not c.order.is_empty():
			break
	check(not c.order.is_empty(), "zweiter Auftrag")
	c.step(60.0 * 31.0, 0.0)
	check(c.order.is_empty() and c.orders_missed == 1, "verpasster Auftrag verschwindet")


func test_towns_survive_save_and_load() -> void:
	var w := _world()
	_feed(w, w.cities[1], 300.0)
	w.cities[2].deliver("stahl", 3.0, 0.0)
	var pop := w.cities[1].population
	var data := SaveGame.capture(w)
	var w2 := WorldSim.new(w.reg)
	check(SaveGame.apply(w2, JSON.parse_string(JSON.stringify(data))).is_empty(), "laden")
	check(w2.cities.size() == 3, "drei Städte geladen")
	check(w2.cities[1].population == pop, "Einwohner geladen")
	check_near(float(w2.cities[2].sold.get("stahl", 0.0)), 3.0, 0.01, "Verkäufe von Bergheim geladen")


func test_truck_delivers_to_the_chosen_town() -> void:
	var w := _world()
	check(w.fleet.endpoint_name({"kind": "city", "id": 1}) == "Ostheim", "Endpunkt-Name")
	check(w.fleet.endpoint_site({"kind": "city", "id": 2})[0] == w.region.city_site(2)[0], "Standort von Bergheim")
	check(TruckFleet.site_key({"kind": "city", "id": 2}) == "stadt2", "Statistikschlüssel")
	check(w.site_name("stadt2") == "Bergheim", "Name aus dem Schlüssel")
