## Balance-Bericht für die Region (Phase 1): was bringt die Stadt pro Minute,
## und was kostet die ganze Kette dafür (Maschinen, Förderanlagen, Lkw)?
## Aufruf: godot --headless -s tools/balance/region_report.gd
extends SceneTree

var reg: DataRegistry
var region: Dictionary
var eco: Dictionary
var deposit_rate := {}

func _init() -> void:
	reg = DataRegistry.new()
	reg.load_from_dir()
	region = JSON.parse_string(FileAccess.get_file_as_string("res://assets/data/region.json"))
	eco = region["economy"]
	for d: Dictionary in region["deposits"]:
		deposit_rate[d["product"]] = maxf(float(deposit_rate.get(d["product"], 0.0)), float(d["rate_per_min"]))
	var city: Dictionary = region["city"]
	var pop := float(city["population"]) / 1000.0
	var pf := float(city["price_factor"])
	var total_rev := 0.0
	var total_cost := 0.0
	print("%-22s %8s %8s %9s %9s %9s  %s" % ["Produkt", "Bedarf", "Preis", "Umsatz", "Kosten", "Gewinn", "Kette"])
	for p: String in city["needs"]:
		var rate := float(city["needs"][p]) * pop
		var price := reg.price(p) * pf
		var rev := rate * price
		var acc := {"machines": {}, "raw": {}}
		_walk(p, rate, acc, {})
		var cost := 0.0
		var parts := []
		for mid: String in acc["machines"]:
			var n := ceilf(float(acc["machines"][mid]) - 0.001)
			var def := reg.get_def(mid)
			var w := _workers(def)
			cost += n * (w * float(eco["wage_per_worker_min"]) + float(def.get("cost", 0.0)) * float(eco["upkeep_rate_per_min"]))
			parts.append("%s×%d" % [mid, int(n)])
		for r: String in acc["raw"]:
			var need := float(acc["raw"][r])
			var mines := ceilf(need / float(deposit_rate.get(r, 60.0)) - 0.001)
			cost += mines * (float(region["mine"]["upkeep_per_min"]) + float(region["mine"]["workers"]) * float(eco["wage_per_worker_min"]))
			parts.append("%s %.0f/min (%d Anl.)" % [r, need, int(mines)])
		cost += float(region["factory"]["mittel"]["upkeep_per_min"])
		var invest := float(region["factory"]["mittel"]["cost"]) + float(region["land"]["base_price"]) * 1.5
		for mid: String in acc["machines"]:
			invest += ceilf(float(acc["machines"][mid]) - 0.001) * float(reg.get_def(mid).get("cost", 0.0))
		var n_mines := 0
		for r: String in acc["raw"]:
			n_mines += int(ceilf(float(acc["raw"][r]) / float(deposit_rate.get(r, 60.0)) - 0.001))
		invest += n_mines * (float(region["mine"]["cost"]) + float(region["land"]["base_price"]) * 1.5)
		var trucks := n_mines + 1
		invest += trucks * float(region["truck"]["cost"]) + 6 * float(region["road"]["cost_per_segment"])
		cost += trucks * (float(region["truck"]["upkeep_per_min"]) + float(eco["wage_per_worker_min"]))
		parts.push_front("Invest %.0fk, Amortisation %s" % [invest / 1000.0, ("%.0f min" % (invest / (rev - cost))) if rev > cost else "nie"])
		total_rev += rev
		total_cost += cost
		print("%-22s %8.1f %8.1f %9.0f %9.0f %9.0f  %s" % [p, rate, price, rev, cost, rev - cost, ", ".join(parts)])
	print("SUMME Umsatz %.0f/min, Kosten %.0f/min, Gewinn %.0f/min" % [total_rev, total_cost, total_rev - total_cost])
	quit()

func _workers(def: Dictionary) -> float:
	if def.has("workers"):
		return float(def["workers"])
	var s: Array = def.get("size", [1, 1])
	return maxf(float(eco["workers_min"]), roundf(float(int(s[0]) * int(s[1])) * float(eco["workers_per_cell"])))

func _producer(p: String) -> String:
	var best := ""
	var best_cost := INF
	for mid: String in reg.machine_order:
		var rc: Dictionary = reg.machines[mid].get("recipe", {})
		if not rc.get("outputs", {}).has(p):
			continue
		var c := 0.0
		for slot: String in rc.get("inputs", {}):
			c += reg.price(slot.split("|")[0]) * float(rc["inputs"][slot])
		if c < best_cost:
			best_cost = c
			best = mid
	return best

func _walk(p: String, rate: float, acc: Dictionary, seen: Dictionary) -> void:
	if deposit_rate.has(p) or seen.has(p):
		acc["raw"][p] = float(acc["raw"].get(p, 0.0)) + rate
		return
	var mid := _producer(p)
	if mid == "":
		acc["raw"][p] = float(acc["raw"].get(p, 0.0)) + rate
		return
	var rc: Dictionary = reg.machines[mid]["recipe"]
	var out := float(rc["outputs"][p])
	var crafts := rate / out
	acc["machines"][mid] = float(acc["machines"].get(mid, 0.0)) + crafts * float(rc.get("craft_time", 1.0)) / 60.0
	var s2 := seen.duplicate()
	s2[p] = true
	for slot: String in rc.get("inputs", {}):
		_walk(slot.split("|")[0], crafts * float(rc["inputs"][slot]), acc, s2)
