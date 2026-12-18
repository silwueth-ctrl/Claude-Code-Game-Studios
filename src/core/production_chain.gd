class_name ProductionChain
extends RefCounted
## The recipe tree of one end product for the Produktionsketten-Überblick:
## every product in the chain once, the machine that makes it, its column
## (0 = raw material, the end product is the last column) and how much of
## it one piece of the end product per minute needs.

var reg: DataRegistry
var product := ""
## product -> {"machine": String ("" = raw), "col": int, "need": float per min, "row": int}
var nodes: Dictionary = {}
var edges: Array = []     ## [input, output]
var columns := 0
var _producer: Dictionary = {}
var _depth: Dictionary = {}   ## product -> longest distance from the end product


func _init(registry: DataRegistry) -> void:
	reg = registry
	for id in reg.machine_order:
		for out: String in reg.machines[id]["recipe"]["outputs"]:
			if not _producer.has(out):
				_producer[out] = id


## Products some machine makes (choices for the view), sorted by name.
func makeable() -> Array[String]:
	var out: Array[String] = []
	for p: String in _producer:
		out.append(p)
	out.sort_custom(func(a: String, b: String) -> bool: return reg.display_name(a) < reg.display_name(b))
	return out


## Machine id that makes [param p] ("" for raw materials).
func producer(p: String) -> String:
	if reg.raw_products().has(p):
		return ""
	return String(_producer.get(p, ""))


## Works out the tree of [param end_product]. Returns false when no machine makes it.
func build(end_product: String) -> bool:
	product = end_product
	nodes.clear()
	edges.clear()
	_depth.clear()
	if producer(end_product).is_empty():
		return false
	_walk(end_product, 0, {})
	var max_d := 0
	for p: String in _depth:
		max_d = maxi(max_d, int(_depth[p]))
	columns = max_d + 1
	var order: Array = _depth.keys()
	order.sort_custom(func(a: String, b: String) -> bool: return int(_depth[a]) < int(_depth[b]))
	var need := {end_product: 1.0}
	for p: String in order:
		var m := producer(p)
		if m.is_empty():
			continue
		var recipe: Dictionary = reg.machines[m]["recipe"]
		var made := float(recipe["outputs"].get(p, 1.0))
		for inp: String in recipe["inputs"]:
			need[inp] = float(need.get(inp, 0.0)) + float(need.get(p, 0.0)) * float(recipe["inputs"][inp]) / made
	var per_col := {}
	for p: String in order:
		var col := max_d - int(_depth[p])
		var row := int(per_col.get(col, 0))
		per_col[col] = row + 1
		nodes[p] = {"machine": producer(p), "col": col, "need": float(need.get(p, 0.0)), "row": row}
	return true


func _walk(p: String, depth: int, path: Dictionary) -> void:
	if path.has(p):
		return
	if int(_depth.get(p, -1)) >= depth:
		return
	_depth[p] = depth
	var m := producer(p)
	if m.is_empty():
		return
	var inner := path.duplicate()
	inner[p] = true
	for inp: String in reg.machines[m]["recipe"]["inputs"]:
		if not edges.has([inp, p]):
			edges.append([inp, p])
		_walk(inp, depth + 1, inner)


## Rows in the fullest column.
func rows() -> int:
	var n := 0
	for p: String in nodes:
		n = maxi(n, int(nodes[p]["row"]) + 1)
	return n
