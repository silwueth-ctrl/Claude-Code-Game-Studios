class_name SkillTree
extends RefCounted
## Skilltree (concept "Skilltree: Maschinen verbessern"): one big connected
## tree. The centre leads to one node per machine category, each category to
## its machines (branching by production stage), and every machine node has a
## few small circles around it (speed, buffer, power, price) that are bought in
## ranks. Category circles act on all machines of the category, machine circles
## on that machine only. Vehicles and forklifts hang on a "Transport" node.
## A node can be unlocked next to an unlocked node; points come from the level
## (total revenue). Numbers: skills.json. The simulation asks [method mult].

signal changed

const ROOT := "root"

var cfg: Dictionary = {}
var ranks: Dictionary = {}          ## "node/stat" -> bought ranks
var unlocked: Dictionary = {ROOT: true}  ## node id -> true
var spent_total := 0                ## points spent so far (unlocks and ranks)
var bonus_points := 0               ## extra points from milestones / the console
var nodes: Dictionary = {}          ## id -> {id, name, kind, template, parent, children, depth, pos, category}
var order: Array[String] = []       ## node ids, parents before children
var _machines: Dictionary = {}
var _mult_cache: Dictionary = {}


## Takes the data of skills.json and the machine definitions, builds the tree.
func setup(skill_cfg: Dictionary, machines: Dictionary) -> void:
	cfg = skill_cfg
	_machines = machines
	_mult_cache.clear()
	nodes.clear()
	order.clear()
	unlocked = {ROOT: true}
	ranks.clear()
	spent_total = 0
	if cfg.is_empty():
		return
	_build()


func enabled() -> bool:
	return not cfg.is_empty()


func max_rank() -> int:
	return int(cfg.get("ranks", 3))


func _add(id: String, nm: String, kind: String, template: String, parent: String, category: String = "") -> void:
	nodes[id] = {"id": id, "name": nm, "kind": kind, "template": template, "parent": parent, "children": [] as Array[String], "depth": 0, "pos": Vector2.ZERO, "category": category}
	order.append(id)
	if not parent.is_empty():
		(nodes[parent]["children"] as Array[String]).append(id)
		nodes[id]["depth"] = int(nodes[parent]["depth"]) + 1


func _stage_of(def: Dictionary) -> int:
	var s := String(def.get("stage", "1"))
	return 9 if s == "final" else int(s)


func _build() -> void:
	_add(ROOT, "Start", "root", "", "")
	for h: Dictionary in cfg.get("hubs", []):
		var cat := String(h["id"])
		var hub := "hub:" + cat
		_add(hub, String(h["name"]), "hub", "hub", ROOT, cat)
		var ids: Array = []
		for mid: String in _machines:
			if String(_machines[mid].get("category", "")) == cat:
				ids.append(mid)
		ids.sort_custom(func(a: String, b: String) -> bool:
			var sa := _stage_of(_machines[a])
			var sb := _stage_of(_machines[b])
			return sa < sb or (sa == sb and (float(_machines[a].get("cost", 0)) < float(_machines[b].get("cost", 0)) or (float(_machines[a].get("cost", 0)) == float(_machines[b].get("cost", 0)) and a < b))))
		var placed: Array[String] = []
		for mid: String in ids:
			_add("m:" + mid, String(_machines[mid].get("name", mid)), "machine", "machine", _pick_parent(mid, placed, hub), cat)
			placed.append(mid)
	var tr: Dictionary = cfg.get("transport", {})
	if not tr.is_empty():
		_add("hub:transport", String(tr.get("name", "Transport")), "hub", "", ROOT, "transport")
		for n: Dictionary in tr.get("nodes", []):
			_add(String(n["id"]), String(n["name"]), "vehicle", String(n["template"]), "hub:transport", "transport")
	_layout()


## Parent of machine [param mid]: a placed machine of a lower stage whose
## output it uses, else the placed lower-stage machine with the fewest
## children, else the category node.
func _pick_parent(mid: String, placed: Array[String], hub: String) -> String:
	var st := _stage_of(_machines[mid])
	var inputs: Array = []
	for slot: String in _machines[mid].get("recipe", {}).get("inputs", {}):
		inputs.append_array(slot.split("|"))
	var best := ""
	var best_children := 1 << 30
	for p: String in placed:
		if _stage_of(_machines[p]) >= st:
			continue
		var outs: Dictionary = _machines[p].get("recipe", {}).get("outputs", {})
		for o: String in outs:
			if o in inputs:
				return "m:" + p
		var kids := (nodes["m:" + p]["children"] as Array).size()
		if kids < best_children:
			best_children = kids
			best = "m:" + p
	return best if not best.is_empty() else hub


# --- layout (radial tree) ---------------------------------------------------

func _leaves(id: String) -> int:
	var ch: Array = nodes[id]["children"]
	if ch.is_empty():
		return 1
	var n := 0
	for c: String in ch:
		n += _leaves(c)
	return n


func _layout() -> void:
	var lc: Dictionary = cfg.get("layout", {})
	var spacing := float(lc.get("leaf_spacing", 120.0))
	var hub_r := float(lc.get("hub_radius", 300.0))
	var step := float(lc.get("ring_step", 220.0))
	var span: Dictionary = {}   # id -> [a0, a1]
	var maxd := 0
	for id: String in nodes:
		maxd = maxi(maxd, int(nodes[id]["depth"]))
	span[ROOT] = [0.0, TAU]
	var need: Dictionary = {}   # depth -> radius needed
	for id: String in order:
		var a: Array = span[id]
		var ch: Array = nodes[id]["children"]
		var total := 0
		for c: String in ch:
			total += _leaves(c)
		var at: float = a[0]
		for c: String in ch:
			var w: float = (a[1] - a[0]) * float(_leaves(c)) / float(maxi(total, 1))
			span[c] = [at, at + w]
			at += w
		var d := int(nodes[id]["depth"])
		if d > 0:
			var arc: float = a[1] - a[0]
			need[d] = maxf(float(need.get(d, 0.0)), spacing * float(_leaves(id)) / maxf(arc, 0.01))
	var radius: Dictionary = {0: 0.0}
	for d in range(1, maxd + 1):
		var prev: float = radius[d - 1]
		var base := hub_r if d == 1 else prev + step
		radius[d] = maxf(base, minf(float(need.get(d, 0.0)), prev + step * 3.0))
	for id: String in nodes:
		var d := int(nodes[id]["depth"])
		var a: Array = span[id]
		var ang: float = (a[0] + a[1]) * 0.5 - PI * 0.5
		nodes[id]["pos"] = Vector2.from_angle(ang) * float(radius[d])


## Largest distance of a node from the centre (for fitting the view).
func extent() -> float:
	var m := 0.0
	for id: String in nodes:
		m = maxf(m, (nodes[id]["pos"] as Vector2).length())
	return m


# --- nodes, stats, ranks ------------------------------------------------------

func node(id: String) -> Dictionary:
	return nodes.get(id, {})


## Stat definitions {stat -> {name, per_rank, sign, text}} of node [param id].
func stat_defs(id: String) -> Dictionary:
	var n: Dictionary = nodes.get(id, {})
	if n.is_empty():
		return {}
	return cfg.get("templates", {}).get(String(n["template"]), {})


func stats_of(id: String) -> Array[String]:
	var out: Array[String] = []
	for k: String in stat_defs(id):
		out.append(k)
	return out


func rank(id: String, stat: String) -> int:
	return int(ranks.get(id + "/" + stat, 0))


func is_unlocked(id: String) -> bool:
	return unlocked.has(id)


## Ranks bought on node [param id] (all stats).
func node_ranks(id: String) -> int:
	var n := 0
	for s: String in stat_defs(id):
		n += rank(id, s)
	return n


## Factor the simulation multiplies with: 1 + sign * per_rank * rank. 1.0 for unknown things.
func mult(id: String, stat: String) -> float:
	var key := id + "/" + stat
	if _mult_cache.has(key):
		return _mult_cache[key]
	var d: Dictionary = stat_defs(id).get(stat, {})
	var v := 1.0
	if not d.is_empty():
		v = 1.0 + float(d.get("sign", 1)) * float(d.get("per_rank", 0.0)) * rank(id, stat)
	_mult_cache[key] = v
	return v


## Category node id of a machine ("" if unknown).
func hub_of_machine(machine_id: String) -> String:
	var cat := String(_machines.get(machine_id, {}).get("category", ""))
	return "hub:" + cat if not cat.is_empty() else ""


## Factor for a machine's [param stat]: category circles times the machine's own (1.0 without skills).
func machine_mult(machine_id: String, stat: String) -> float:
	if nodes.is_empty():
		return 1.0
	return mult(hub_of_machine(machine_id), stat) * mult("m:" + machine_id, stat)


## Short text of what [param rank_n] ranks of a stat give, e.g. "Durchsatz +16%".
func effect_text(id: String, stat: String, rank_n: int) -> String:
	var d: Dictionary = stat_defs(id).get(stat, {})
	if d.is_empty():
		return ""
	return String(d.get("text", "%d")) % roundi(float(d.get("per_rank", 0.0)) * rank_n * 100.0)


## Bonuses bought on [param id] as one line ("" if none).
func summary(id: String) -> String:
	var parts: Array[String] = []
	for stat: String in stats_of(id):
		var r := rank(id, stat)
		if r > 0:
			parts.append(effect_text(id, stat, r))
	return ", ".join(parts)


# --- level and points ---------------------------------------------------------

## Revenue needed to reach level [param lvl] (level 1 needs nothing).
func revenue_for_level(lvl: int) -> float:
	if lvl <= 1:
		return 0.0
	var lc: Dictionary = cfg.get("levels", {})
	return float(lc.get("first_revenue", 20000.0)) * pow(float(lc.get("growth", 1.5)), lvl - 2)


## Level for a total revenue (1 .. levels.max).
func level_for(revenue: float) -> int:
	var maxl := int(cfg.get("levels", {}).get("max", 30))
	var lvl := 1
	while lvl < maxl and revenue >= revenue_for_level(lvl + 1):
		lvl += 1
	return lvl


## Points earned in total at [param revenue]: level-ups plus bonus points.
func points_total(revenue: float) -> int:
	return (level_for(revenue) - 1) * int(cfg.get("levels", {}).get("points_per_level", 1)) + bonus_points


func points_free(revenue: float) -> int:
	return points_total(revenue) - spent_total


## "" if node [param id] can be unlocked now, else the reason.
func can_unlock(id: String, revenue: float) -> String:
	if not nodes.has(id):
		return "Unbekannter Knoten"
	if is_unlocked(id):
		return "Schon freigeschaltet"
	if not is_unlocked(String(nodes[id]["parent"])):
		return "Erst den Knoten davor freischalten"
	if points_free(revenue) < 1:
		return "Kein freier Skillpunkt"
	return ""


func unlock(id: String, revenue: float) -> String:
	var err := can_unlock(id, revenue)
	if not err.is_empty():
		return err
	unlocked[id] = true
	spent_total += 1
	changed.emit()
	return ""


## "" if the next rank of a stat can be bought now, else the reason.
func can_buy(id: String, stat: String, revenue: float) -> String:
	if stat_defs(id).get(stat, {}).is_empty():
		return "Unbekannter Skill"
	if not is_unlocked(id):
		return "Erst freischalten"
	if rank(id, stat) >= max_rank():
		return "Schon auf höchster Stufe"
	if points_free(revenue) < 1:
		return "Kein freier Skillpunkt"
	return ""


## Buys the next rank. Returns "" or the reason it failed.
func buy(id: String, stat: String, revenue: float) -> String:
	var err := can_buy(id, stat, revenue)
	if not err.is_empty():
		return err
	ranks[id + "/" + stat] = rank(id, stat) + 1
	spent_total += 1
	_mult_cache.clear()
	changed.emit()
	return ""


## Resets every node and rank and gives the points back. Returns the points returned.
func respec() -> int:
	var n := spent_total
	ranks.clear()
	unlocked = {ROOT: true}
	spent_total = 0
	_mult_cache.clear()
	changed.emit()
	return n


## Price of a respec in money.
func respec_cost() -> float:
	return float(spent_total) * float(cfg.get("respec_cost_per_point", 2000.0))


func add_bonus_points(n: int) -> void:
	bonus_points = maxi(0, bonus_points + n)
	changed.emit()


func to_dict() -> Dictionary:
	return {"ranks": ranks.duplicate(), "unlocked": unlocked.keys(), "bonus": bonus_points}


func from_dict(d: Dictionary) -> void:
	ranks.clear()
	unlocked = {ROOT: true}
	spent_total = 0
	for id: String in d.get("unlocked", []):
		if nodes.has(id) and not unlocked.has(id):
			unlocked[id] = true
			spent_total += 1
	for k: String in d.get("ranks", {}):
		var id := k.get_slice("/", 0)
		var stat := k.get_slice("/", 1)
		if unlocked.has(id) and stat_defs(id).has(stat):
			var r := clampi(int(d["ranks"][k]), 0, max_rank())
			ranks[k] = r
			spent_total += r
	bonus_points = int(d.get("bonus", 0))
	_mult_cache.clear()
	changed.emit()
