extends TestBase
## Hilfs-Tools: time series for the Verlauf pages and dashboards.


func test_fine_level_keeps_every_sample() -> void:
	var h := StatsHistory.new()
	for i in 10:
		h.record("x", float(i), i * 5.0)
	var pts := h.points("x", 0.0, 45.0)
	check(pts.size() == 10, "alle 10 Werte da (%d)" % pts.size())
	check_near(h.latest("x"), 9.0, 0.001, "letzter Wert")


func test_range_cuts_old_samples() -> void:
	var h := StatsHistory.new()
	for i in 20:
		h.record("x", 1.0, i * 5.0)
	var pts := h.points("x", 30.0, 95.0)
	check(pts.size() == 7, "nur die letzten 30 s (65..95) – %d Punkte" % pts.size())


func test_coarse_level_averages_and_is_used_for_long_ranges() -> void:
	var h := StatsHistory.new()
	var cap: int = StatsHistory.LEVELS[0][1]
	var step: float = StatsHistory.LEVELS[0][0]
	var n := cap + 120   # more than the fine level keeps
	for i in n:
		h.record("x", 2.0 if (i / 12) % 2 == 0 else 4.0, i * step)
	var now := (n - 1) * step
	var all := h.points("x", 0.0, now)
	check(all.size() < n, "lange Spanne nimmt die gröbere Stufe (%d Punkte)" % all.size())
	check(all[0].x < now - cap * step, "reicht weiter zurück als die feine Stufe")
	check_near(all[0].y, 2.0, 0.001, "Minuten-Mittel der ersten Minute")
	check_near(all[1].y, 4.0, 0.001, "Minuten-Mittel der zweiten Minute")


func test_save_round_trip_with_prefix() -> void:
	var h := StatsHistory.new()
	h.record("g:geld", 10.0, 0.0)
	h.record("o1:0:m1:rate", 3.0, 0.0)
	var d := h.to_dict(["g:"])
	check(d.has("g:geld") and not d.has("o1:0:m1:rate"), "nur Schlüssel mit Präfix gespeichert")
	var h2 := StatsHistory.new()
	h2.from_dict(JSON.parse_string(JSON.stringify(d)))
	check_near(h2.latest("g:geld"), 10.0, 0.001, "Wert nach Laden")


func test_recorder_samples_world_and_sites() -> void:
	var w := WorldSim.new(real_registry())
	w.start_region()
	w.region.reveal_all()
	var err: Array[String] = []
	w.buy_parcel(Vector2i(6, 2))
	var plot := w.build_factory(Vector2i(6, 2), "mittel", err)
	check(plot != null, "Fabrik gebaut")
	for i in int(12.0 / 0.05):
		w.advance(0.05)
	check(w.stats.has("g:geld"), "Geld wird aufgezeichnet")
	check(w.stats.has("g:vermoegen"), "Vermögen wird aufgezeichnet")
	check(w.stats.has("f%d:durchsatz" % plot.id), "Fabrik-Durchsatz wird aufgezeichnet")
	check(w.stats.points("g:geld", 0.0, w.time).size() == 2, "alle 5 s ein Wert")
	check(w.net_worth() > w.money, "Vermögen = Geld + Land, Halle")
	w.credit_site("f%d" % plot.id, 100.0)
	check_near(w.site_income["f%d" % plot.id], 100.0, 0.001, "Einnahmen pro Standort")


func test_rename_site_changes_factory_and_mine_names() -> void:
	var w := WorldSim.new(real_registry())
	w.start_region()
	w.region.reveal_all()
	w.buy_parcel(Vector2i(4, 1))
	w.build_mine(Vector2i(4, 1))
	check(w.site_name("mine:4_1").begins_with("Förderanlage"), "Förderanlage hat Standardnamen")
	check(w.rename_site("mine:4_1", "Erzgrube Nord").is_empty(), "umbenennen geht")
	check(w.site_name("mine:4_1") == "Erzgrube Nord", "neuer Name")
	check(not w.rename_site("mine:4_1", "  ").is_empty(), "leerer Name abgelehnt")


func test_problems_report_full_mine_without_truck_and_negative_account() -> void:
	var w := WorldSim.new(real_registry())
	w.start_region()
	w.region.reveal_all()
	w.buy_parcel(Vector2i(4, 1))
	w.build_mine(Vector2i(4, 1))
	var m: SimMine = w.region.mines[Vector2i(4, 1)]
	m.stock = m.capacity
	w.set_money(-100.0)
	var pr := Problems.new()
	pr.scan(w, 0.0)
	var kinds := {}
	for e: Dictionary in pr.items:
		kinds[e["kind"]] = true
	check(kinds.has("transport"), "volle Förderanlage ohne Lkw gemeldet")
	check(kinds.has("konto"), "Konto im Minus gemeldet")
	check(pr.items[0]["kind"] == "konto", "schwerstes zuerst")
	check(pr.log.size() == 2, "Historie hat beide Einträge")
	w.set_money(100.0)
	pr.scan(w, 1.0)
	var ended := 0
	for e: Dictionary in pr.log:
		if float(e["end"]) >= 0.0:
			ended += 1
	check(ended == 1, "behobenes Problem bekommt ein Ende in der Historie")
