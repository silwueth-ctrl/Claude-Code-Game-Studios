## Tests für DataRegistry.
extends RefCounted


func test_real_files_load() -> String:
	var r := DataRegistry.new()
	if not r.load_default():
		return "data/products.json oder data/buildings.json lädt nicht"
	if not r.buildings.has("dock_in") or not r.buildings.has("dock_out"):
		return "Docks fehlen in buildings.json"
	var product: String = str(r.buildings["dock_in"].get("product", ""))
	return "" if r.products.has(product) else "Eingangs-Dock liefert unbekanntes Produkt '%s'" % product


func test_building_size_is_vector() -> String:
	var r := DataRegistry.new()
	r.load_buildings_text('{"buildings":[{"id":"x","size":[3,2]}]}')
	return "" if r.buildings["x"]["size"] == Vector2i(3, 2) else "size nicht gelesen"


func test_furnace_recipe() -> String:
	var r := DataRegistry.new()
	r.load_default()
	var rec: Dictionary = r.buildings.get("hochofen", {}).get("recipe", {})
	if rec.is_empty():
		return "Hochofen ohne Rezept"
	for id: String in rec["in"].keys() + rec["out"].keys():
		if not r.products.has(id):
			return "Rezept nutzt unbekanntes Produkt '%s'" % id
	return ""


func test_coal_dock_and_furnace_needs_coal() -> String:
	var r := DataRegistry.new()
	r.load_default()
	if str(r.buildings.get("dock_in_kohle", {}).get("product", "")) != "palette_kohle":
		return "Kohle-Spawner fehlt oder liefert keine Kohle-Paletten"
	var rec: Dictionary = r.buildings["hochofen"]["recipe"]
	return "" if int(rec["in"].get("kohle", 0)) > 0 else "Hochofen braucht keine Kohle"


func test_steel_mill_uses_iron_and_coal() -> String:
	var r := DataRegistry.new()
	r.load_default()
	var rec: Dictionary = r.buildings.get("stahlwerk", {}).get("recipe", {})
	if rec.is_empty():
		return "Stahlwerk fehlt"
	if not (rec["in"].has("eisen") and rec["in"].has("kohle") and rec["out"].has("stahl")):
		return "Stahlwerk-Rezept sollte Eisen + Kohle -> Stahl sein"
	return "" if r.products.has("stahl") else "Produkt Stahl fehlt"


func test_pallets_are_read() -> String:
	var r := DataRegistry.new()
	r.load_default()
	if not r.is_pallet("palette_eisenerz") or r.is_pallet("eisenerz"):
		return "Erz-Palette sollte Palette sein, Eisenerz nicht"
	var c: Dictionary = r.pallet_contents().get("palette_eisenerz", {})
	if str(c.get("of", "")) != "eisenerz" or int(c.get("count", 0)) != 10:
		return "Erz-Palette sollte 10 Eisenerz enthalten, war %s" % c
	var t: Dictionary = r.pallet_targets().get("stahl", {})
	if str(t.get("pallet", "")) != "palette_stahl":
		return "Stahl sollte sich zur Stahl-Palette packen lassen"
	for id: String in ["entpacker", "palettierer"]:
		if not r.buildings.has(id):
			return "%s fehlt in buildings.json" % id
	return ""


func test_all_reference_products_are_buildable() -> String:
	var r := DataRegistry.new()
	r.load_default()
	for p: String in ["elektroauto", "auto", "smartphone", "pc", "windkraftanlage", "flugzeug", "frachtschiff"]:
		if not r.products.has(p):
			return "Endprodukt fehlt: %s" % p
		var miss: Array[String] = r.missing_sources(p)
		if not miss.is_empty():
			return "%s nicht baubar, es fehlt: %s" % [p, miss]
	return ""
