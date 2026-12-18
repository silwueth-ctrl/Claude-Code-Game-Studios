extends TestBase
## Phase 1: power network on the map (concept "Strom & Energieversorgung"):
## lines on parcel borders, feed point with import/export, power plants,
## factories without a line stand still, networks without import throttle.

const FAB := Vector2i(6, 2)


func _world() -> WorldSim:
	var w := WorldSim.new(real_registry())
	w.start_region()
	return w


## Factory at FAB with one blast furnace that works right now.
func _factory(w: WorldSim) -> FactoryPlot:
	w.buy_parcel(FAB)
	var err: Array[String] = []
	var plot := w.build_factory(FAB, "mittel", err)
	check(w.build(plot, "hochofen", Vector2i(5, 5), 0).is_empty(), "Hochofen bauen")
	plot.edit_mode = false
	for m: SimMachine in plot.ground().machines.values():
		m.crafting = true
	return plot


## Line from the feed point along the top border of the factory parcel.
func _line_to_feed(w: WorldSim) -> void:
	var f := w.grid.feed_node
	check(String(w.build_power_line(f, Vector2i(f.x, 2))[1]).is_empty(), "Leitung hoch")
	check(String(w.build_power_line(Vector2i(f.x, 2), Vector2i(6, 2))[1]).is_empty(), "Leitung zur Fabrik")


func test_factory_without_line_gets_no_power() -> void:
	var w := _world()
	var plot := _factory(w)
	w.grid.update(w)
	check_near(w.grid.factor_of(plot.id), 0.0, 0.001, "ohne Leitung kein Strom")
	check_near(plot.ground().power_factor, 0.0, 0.001, "Maschinen stehen still")
	var m: SimMachine = plot.ground().machines.values()[0]
	var before := m.progress
	plot.ground().step(1.0)
	check_near(m.progress, before, 0.0001, "kein Fortschritt ohne Strom")


func test_line_to_feed_point_imports_and_costs_money() -> void:
	var w := _world()
	var plot := _factory(w)
	var money := w.money
	_line_to_feed(w)
	var segs := w.region.power_lines.size()
	check(segs > 0, "Leitung gebaut")
	check_near(money - w.money, segs * w.grid.line_cost(), 0.1, "Preis pro Abschnitt")
	w.grid.update(w)
	check_near(w.grid.factor_of(plot.id), 1.0, 0.001, "am Einspeisepunkt voller Strom")
	var kw := w.plot_power_kw(plot).y
	check(kw > 0.0, "Hochofen zieht Strom")
	check_near(w.grid.import_kw, kw, 0.01, "alles wird zugekauft")
	var rc := w.running_costs()
	check_near(float(rc["strom"]), kw / 60.0 * w.grid.import_price_kwh(), 0.001, "Zukauf kW × h × Preis pro Minute")


func test_plant_without_feed_throttles_or_covers() -> void:
	var w := _world()
	var plot := _factory(w)
	var wp := Vector2i(6, 1)
	w.buy_parcel(wp)
	check(w.build_plant(wp, "windpark").is_empty(), "Windpark bauen")
	check(not w.region.sell_error(wp).is_empty(), "Land mit Kraftwerk nicht verkaufen")
	# Line on the border between the windpark (6,1) and the factory (6,2).
	check(String(w.build_power_line(Vector2i(6, 2), Vector2i(7, 2))[1]).is_empty(), "Leitung zwischen beiden")
	w.grid.update(w)
	var kw := w.plot_power_kw(plot).y
	var plant_kw := float(w.grid.plant_def("windpark")["kw"])
	var expect := minf(1.0, plant_kw / kw)
	check_near(w.grid.factor_of(plot.id), expect, 0.001, "Windpark allein: Anteil Leistung/Bedarf")
	check_near(w.grid.import_kw, 0.0, 0.001, "ohne Einspeisepunkt kein Zukauf")
	check_near(w.grid.export_kw, 0.0, 0.001, "ohne Einspeisepunkt kein Verkauf")


func test_surplus_is_sold_at_the_feed_point() -> void:
	var w := _world()
	var wp := Vector2i(9, 7)   # below the city, next to the feed corner (10, 7)
	w.buy_parcel(wp)
	check(w.build_plant(wp, "windpark").is_empty(), "Windpark bauen")
	check(String(w.build_power_line(Vector2i(9, 7), w.grid.feed_node)[1]).is_empty(), "Leitung zum Einspeisepunkt")
	var money := w.money
	for i in int(60.0 / 0.05):
		w.advance(0.05)
	var plant_kw := float(w.grid.plant_def("windpark")["kw"])
	check_near(w.grid.export_kw, plant_kw, 0.01, "ganze Leistung wird eingespeist")
	check(float(w.economy.totals.get("strom_verkauf", 0.0)) > 0.0, "Stromverkauf gebucht")
	var expect: float = w.grid.export_income_per_min(plant_kw) - float(w.running_costs()["summe"])
	check_near(w.money - money, expect, 1.0, "eine Minute: Verkauf minus laufende Kosten")


func test_power_survives_save_and_load() -> void:
	var w := _world()
	var wp := Vector2i(9, 7)
	w.buy_parcel(wp)
	w.build_plant(wp, "windpark")
	w.rename_site("kw:9_7", "Wind Süd")
	w.build_power_line(Vector2i(9, 7), w.grid.feed_node)
	var data := SaveGame.capture(w)
	var w2 := WorldSim.new(w.reg)
	check(SaveGame.apply(w2, JSON.parse_string(JSON.stringify(data))).is_empty(), "laden")
	check(w2.region.power_lines.size() == w.region.power_lines.size(), "Leitungen geladen")
	check(w2.region.plants.has(wp), "Windpark geladen")
	check(w2.site_name("kw:9_7") == "Wind Süd", "Name geladen")
