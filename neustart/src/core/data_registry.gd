## Lädt Produkte und Gebäude aus data/*.json. Alles Spielrelevante steht dort, nicht im Code.
class_name DataRegistry
extends RefCounted

## id -> {"id", "name", "color": Color, "price": Verkauf, "buy": Einkauf,
##        "pallet_of": Inhalt einer Palette ("" = keine Palette), "pallet_count": Stück pro Palette,
##        "model": 3D-Modell (GLB) für Band und Maschinen, "" = Grey-Box-Würfel}
var products: Dictionary = {}
## id -> {"id", "name", "kind", "size": Vector2i, "edge": bool, ...weitere Felder aus der Datei}
var buildings: Dictionary = {}


## Lädt beide Standard-Dateien. Gibt false zurück, wenn eine fehlt oder ungültig ist.
func load_default() -> bool:
	var ok_p: bool = load_products_text(FileAccess.get_file_as_string("res://data/products.json"))
	var ok_b: bool = load_buildings_text(FileAccess.get_file_as_string("res://data/buildings.json"))
	return ok_p and ok_b


## Liest Produkte aus JSON-Text.
func load_products_text(text: String) -> bool:
	var list: Variant = _list(text, "products")
	if list == null:
		return false
	products.clear()
	for e: Variant in list:
		if e is Dictionary and e.has("id"):
			products[str(e["id"])] = {"id": str(e["id"]), "name": str(e.get("name", e["id"])),
					"color": Color.from_string(str(e.get("color", "#cccccc")), Color.GRAY),
					"price": float(e.get("price", 0.0)), "buy": float(e.get("buy", 0.0)),
					"pallet_of": "", "pallet_count": 0, "model": str(e.get("model", "")),
					"liquid": bool(e.get("liquid", false))}
			var pal: Variant = e.get("pallet")
			if pal is Dictionary and pal.has("of"):
				products[str(e["id"])]["pallet_of"] = str(pal["of"])
				products[str(e["id"])]["pallet_count"] = maxi(int(pal.get("count", 1)), 1)
	return not products.is_empty()


## Liest Gebäude aus JSON-Text.
func load_buildings_text(text: String) -> bool:
	var list: Variant = _list(text, "buildings")
	if list == null:
		return false
	buildings.clear()
	for e: Variant in list:
		if e is Dictionary and e.has("id") and e.get("size") is Array and (e["size"] as Array).size() == 2:
			var b: Dictionary = (e as Dictionary).duplicate()
			b["id"] = str(e["id"])
			b["name"] = str(e.get("name", e["id"]))
			b["kind"] = str(e.get("kind", ""))
			b["size"] = Vector2i(int(e["size"][0]), int(e["size"][1]))
			b["edge"] = bool(e.get("edge", false))
			b["cost"] = float(e.get("cost", 0.0))
			b["upkeep_per_min"] = float(e.get("upkeep_per_min", 0.0))
			var recipe: Variant = e.get("recipe")
			if recipe is Dictionary:
				b["recipe"] = {"in": _counts(recipe.get("in", {})), "out": _counts(recipe.get("out", {})),
						"seconds": float(recipe.get("seconds", 1.0))}
			buildings[b["id"]] = b
	return not buildings.is_empty()


## Ist diese Ware eine Palette?
func is_pallet(id: String) -> bool:
	return not str(products.get(id, {}).get("pallet_of", "")).is_empty()


## Ist diese Ware eine Flüssigkeit (läuft durch Rohre)?
func is_liquid(id: String) -> bool:
	return bool(products.get(id, {}).get("liquid", false))


## Paletten-id -> {"of": Inhalt, "count": Stück} für alle Paletten (für den Entpacker).
## liquid: -1 alle, 0 nur feste Ware, 1 nur Flüssigkeits-Paletten.
func pallet_contents(liquid: int = -1) -> Dictionary:
	var out: Dictionary = {}
	for id: String in products:
		if is_pallet(id) and (liquid < 0 or is_liquid(products[id]["pallet_of"]) == (liquid == 1)):
			out[id] = {"of": products[id]["pallet_of"], "count": products[id]["pallet_count"]}
	return out


## Ware -> {"pallet": Paletten-id, "count": Stück} für alles, was sich palettieren lässt (für den Palettierer).
## liquid wie bei pallet_contents.
func pallet_targets(liquid: int = -1) -> Dictionary:
	var out: Dictionary = {}
	for id: String in products:
		if is_pallet(id) and (liquid < 0 or is_liquid(products[id]["pallet_of"]) == (liquid == 1)):
			out[products[id]["pallet_of"]] = {"pallet": id, "count": products[id]["pallet_count"]}
	return out


## Waren, die sich mit den Gebäuden aus den Daten nicht herstellen lassen, obwohl man sie für
## product_id braucht (leer = die ganze Kette ist baubar). Rohstoffe kommen aus Spawnern
## (Palette entpacken), alles andere aus einer Maschine mit passendem Rezept.
func missing_sources(product_id: String) -> Array[String]:
	var made_by: Dictionary = {}  # Ware -> Rezept-Eingänge
	for id: String in buildings:
		var b: Dictionary = buildings[id]
		if b.has("recipe"):
			for out: String in b["recipe"]["out"]:
				if not made_by.has(out):
					made_by[out] = (b["recipe"]["in"] as Dictionary).keys()
		elif b.has("product"):
			var pal: String = str(b["product"])
			made_by[pal] = []
			if is_pallet(pal):
				made_by[str(products[pal]["pallet_of"])] = [pal]
	var missing: Array[String] = []
	var seen: Dictionary = {}
	var todo: Array[String] = [product_id]
	while not todo.is_empty():
		var p: String = todo.pop_back()
		if seen.has(p):
			continue
		seen[p] = true
		if not made_by.has(p):
			missing.append(p)
			continue
		for i: Variant in made_by[p]:
			todo.append(str(i))
	return missing


## Anzeigename eines Produkts (oder die id, wenn unbekannt).
func product_name(id: String) -> String:
	return str(products.get(id, {}).get("name", id))


func _counts(v: Variant) -> Dictionary:
	var out: Dictionary = {}
	if v is Dictionary:
		for k: Variant in v:
			out[str(k)] = int(v[k])
	return out


func _list(text: String, key: String) -> Variant:
	var parsed: Variant = JSON.parse_string(text) if not text.is_empty() else null
	if not parsed is Dictionary or not (parsed as Dictionary).get(key) is Array:
		push_error("DataRegistry: '%s' fehlt oder Datei ungültig" % key)
		return null
	return (parsed as Dictionary)[key]
