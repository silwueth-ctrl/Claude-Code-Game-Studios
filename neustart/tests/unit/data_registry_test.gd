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
	if str(r.buildings.get("dock_in_kohle", {}).get("product", "")) != "kohle":
		return "Kohle-Dock fehlt oder liefert keine Kohle"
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
