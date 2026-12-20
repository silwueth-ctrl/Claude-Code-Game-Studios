## Lädt Produkte und Gebäude aus data/*.json. Alles Spielrelevante steht dort, nicht im Code.
class_name DataRegistry
extends RefCounted

## id -> {"id", "name", "color": Color, "price": Verkauf, "buy": Einkauf}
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
					"price": float(e.get("price", 0.0)), "buy": float(e.get("buy", 0.0))}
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
