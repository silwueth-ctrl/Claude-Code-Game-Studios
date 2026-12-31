## Gesamtprüfung Phase 0: Alle sieben Referenz-Endprodukte lassen sich aus den Spawnern
## herstellen. Prüft die Kette in den Daten und lässt sie mit echten Simulations-Maschinen
## laufen (ohne Bänder: Ware wird direkt weitergereicht), bis das Endprodukt fertig ist.
extends RefCounted

const ENDS: Array[String] = ["elektroauto", "auto", "smartphone", "pc", "windkraftanlage", "flugzeug", "frachtschiff"]


func _data() -> DataRegistry:
	var d := DataRegistry.new()
	d.load_default()
	return d


func test_every_end_product_has_a_complete_chain() -> String:
	var d := _data()
	for e: String in ENDS:
		if not d.products.has(e):
			return "Endprodukt fehlt in products.json: %s" % e
		var p: Dictionary = ChainPlanner.plan(d, e, 1.0)
		if not p["ok"]:
			return "%s: keine Quelle für %s" % [e, p["missing"]]
		if (p["raw"] as Dictionary).is_empty():
			return "%s braucht keine Rohstoffe?" % e
	return ""


## Eine Maschine pro Art, Rohstoffe unbegrenzt. Jede Ware geht an die Maschine, die sie braucht.
func test_every_end_product_is_produced_by_the_simulation() -> String:
	var d := _data()
	for e: String in ENDS:
		var p: Dictionary = ChainPlanner.plan(d, e, 1.0)
		var machines: Dictionary = {}  # Gebäude-id -> SimMachine
		for id: String in p["machines"]:
			var b: Dictionary = d.buildings[id]
			var r: Dictionary = b["recipe"]
			machines[id] = SimMachine.new(r["in"], r["out"], float(r["seconds"]), int(b.get("buffer", 10)))
		var made: int = 0
		for step in 200000:
			for id: String in machines:
				var m: SimMachine = machines[id]
				for k: String in m.recipe_in:
					if (p["raw"] as Dictionary).has(k):
						m.accept(k)
				m.tick(0.5)
				for k: String in m.recipe_out:
					while int(m.out_buffer[k]) > 0:
						if k == e:
							m.take_output(k)
							made += 1
							continue
						var moved: bool = false
						for other: String in machines:
							var o: SimMachine = machines[other]
							if o.in_buffer.has(k) and o.accept(k):
								m.take_output(k)
								moved = true
								break
						if not moved:
							break
			if made > 0:
				break
		if made == 0:
			return "%s wird in der Simulation nie fertig" % e
	return ""
