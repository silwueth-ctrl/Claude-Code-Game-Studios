## Rechnet die ganze Lieferkette einer Ware aus den Daten aus: welche Maschinen wie oft laufen
## müssen und wie viel Rohstoff die Spawner liefern müssen, für eine Wunschmenge pro Minute.
## Reine Logik, für die Konsole (/kette) und für Tests.
class_name ChainPlanner
extends RefCounted

const MAX_DEPTH: int = 24


## Ergebnis: {"ok": bool, "machines": {Gebäude-id: Anzahl (Kommazahl)},
## "raw": {Ware: pro Minute}, "spawners": {Gebäude-id: Anzahl}, "missing": [Ware ohne Quelle]}.
static func plan(data: DataRegistry, product: String, per_min: float) -> Dictionary:
	var out: Dictionary = {"ok": true, "machines": {}, "raw": {}, "spawners": {}, "missing": []}
	_need(data, product, per_min, out, 0)
	out["ok"] = (out["missing"] as Array).is_empty()
	return out


## Maschine, die eine Ware herstellt, oder "".
static func producer(data: DataRegistry, product: String) -> String:
	for id: String in data.buildings:
		var r: Variant = data.buildings[id].get("recipe")
		if r is Dictionary and (r["out"] as Dictionary).has(product):
			return id
	return ""


## Spawner, der Paletten mit dieser Ware liefert, oder "".
static func spawner_for(data: DataRegistry, product: String) -> String:
	for id: String in data.buildings:
		var b: Dictionary = data.buildings[id]
		if b["kind"] == "dock_in" and not bool(b.get("debug", false)):
			var p: String = str(b.get("product", ""))
			if p == product or str(data.products.get(p, {}).get("pallet_of", "")) == product:
				return id
	return ""


static func _need(data: DataRegistry, product: String, per_min: float, out: Dictionary, depth: int) -> void:
	if depth > MAX_DEPTH:
		(out["missing"] as Array).append(product)
		return
	var m: String = producer(data, product)
	if not m.is_empty():
		var r: Dictionary = data.buildings[m]["recipe"]
		var runs_per_min: float = per_min / float(r["out"][product])
		out["machines"][m] = float(out["machines"].get(m, 0.0)) + runs_per_min * float(r["seconds"]) / 60.0
		for k: String in r["in"]:
			_need(data, k, runs_per_min * float(r["in"][k]), out, depth + 1)
		return
	var s: String = spawner_for(data, product)
	if s.is_empty():
		if not (out["missing"] as Array).has(product):
			(out["missing"] as Array).append(product)
		return
	out["raw"][product] = float(out["raw"].get(product, 0.0)) + per_min
	var b: Dictionary = data.buildings[s]
	var pallet: String = str(b.get("product", ""))
	var per_pallet: float = float(data.products.get(pallet, {}).get("pallet_count", 1))
	out["spawners"][s] = float(out["spawners"].get(s, 0.0)) + per_min / (float(b.get("rate_per_min", 1.0)) * maxf(per_pallet, 1.0))


## Text für die Konsole: Maschinen (aufgerundet) und Rohstoffe.
static func describe(data: DataRegistry, product: String, per_min: float) -> String:
	if not data.products.has(product):
		return "Unbekannte Ware: %s" % product
	var p: Dictionary = plan(data, product, per_min)
	var lines: PackedStringArray = ["Kette für %s, %s pro Min:" % [data.product_name(product), str(per_min)]]
	var total: int = 0
	for m: String in p["machines"]:
		var n: int = ceili(float(p["machines"][m]) - 0.0001)
		total += n
		lines.append("  %d × %s (%.2f ausgelastet)" % [n, data.buildings[m]["name"], float(p["machines"][m])])
	lines.append("Rohstoffe:")
	for k: String in p["raw"]:
		lines.append("  %s %.1f pro Min" % [data.product_name(k), float(p["raw"][k])])
	lines.append("%d Maschinen, %d Arten." % [total, (p["machines"] as Dictionary).size()])
	if not p["ok"]:
		lines.append("Ohne Quelle: %s" % ", ".join(p["missing"]))
	return "\n".join(lines)
