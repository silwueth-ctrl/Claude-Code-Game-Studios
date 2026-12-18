class_name StatsHistory
extends RefCounted
## Time series of every number the game shows over time (concept
## "Hilfs-Tools": Verlauf/Statistik pages, dashboards). Each series keeps
## three resolutions so short and long time ranges both stay cheap:
## fine samples (every few seconds), one per minute and one per ten
## minutes. Coarser levels store the average of the finer samples.
##
## Keys are plain strings, e.g. "g:geld", "f3:durchsatz", "mine:4_1:lager".

## [step seconds, kept samples] per level, finest first.
const LEVELS := [[5.0, 360], [60.0, 240], [600.0, 1500]]

## key -> Array of 3 level dicts {"t": PackedFloat32Array, "v": PackedFloat32Array,
## "bucket": int, "acc": float, "n": int}
var series: Dictionary = {}


## Adds a sample [param value] of [param key] taken at game time [param t].
func record(key: String, value: float, t: float) -> void:
	if not series.has(key):
		var lv: Array = []
		for i in LEVELS.size():
			lv.append({"t": PackedFloat32Array(), "v": PackedFloat32Array(), "bucket": -1, "acc": 0.0, "n": 0})
		series[key] = lv
	var levels: Array = series[key]
	_push(levels[0], t, value, int(LEVELS[0][1]))
	for i in range(1, LEVELS.size()):
		var L: Dictionary = levels[i]
		var step := float(LEVELS[i][0])
		var b := int(floor(t / step))
		if int(L["bucket"]) != b:
			if int(L["n"]) > 0:
				_push(L, (float(L["bucket"]) + 1.0) * step, float(L["acc"]) / float(L["n"]), int(LEVELS[i][1]))
			L["bucket"] = b
			L["acc"] = 0.0
			L["n"] = 0
		L["acc"] = float(L["acc"]) + value
		L["n"] = int(L["n"]) + 1


func _push(L: Dictionary, t: float, v: float, cap: int) -> void:
	var ts: PackedFloat32Array = L["t"]
	var vs: PackedFloat32Array = L["v"]
	ts.append(t)
	vs.append(v)
	if ts.size() > cap:
		ts = ts.slice(ts.size() - cap)
		vs = vs.slice(vs.size() - cap)
	L["t"] = ts
	L["v"] = vs


func has(key: String) -> bool:
	return series.has(key)


## Latest sample of [param key] (0 when there is none).
func latest(key: String) -> float:
	if not series.has(key):
		return 0.0
	var vs: PackedFloat32Array = series[key][0]["v"]
	return vs[vs.size() - 1] if not vs.is_empty() else 0.0


## Points (x = game seconds, y = value) of [param key] for the last
## [param range_s] seconds before [param now]; range_s <= 0 means all.
## Uses the finest level that still reaches back far enough.
func points(key: String, range_s: float, now: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	if not series.has(key):
		return out
	var levels: Array = series[key]
	var from := now - range_s if range_s > 0.0 else -1.0
	var pick := -1
	var last := 0
	for i in levels.size():
		var lts: PackedFloat32Array = levels[i]["t"]
		if lts.is_empty():
			continue
		last = i
		# A level that is not full still holds everything since the start.
		if lts.size() < int(LEVELS[i][1]) or lts[0] <= maxf(from, 0.0):
			pick = i
			break
	if pick < 0:
		pick = last
	var ts: PackedFloat32Array = levels[pick]["t"]
	var vs: PackedFloat32Array = levels[pick]["v"]
	for i in ts.size():
		if ts[i] >= from:
			out.append(Vector2(ts[i], vs[i]))
	return out


## Values only (for sparklines).
func values(key: String, range_s: float, now: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for p in points(key, range_s, now):
		out.append(p.y)
	return out


## Average of [param key] over the last [param range_s] seconds.
func average(key: String, range_s: float, now: float) -> float:
	var pts := points(key, range_s, now)
	if pts.is_empty():
		return 0.0
	var s := 0.0
	for p in pts:
		s += p.y
	return s / pts.size()


## Series whose key starts with one of [param prefixes] (all when empty),
## for the save file. Values rounded to keep the file small.
func to_dict(prefixes: Array = []) -> Dictionary:
	var out := {}
	for k: String in series:
		if not prefixes.is_empty():
			var ok := false
			for p: String in prefixes:
				if k.begins_with(p):
					ok = true
					break
			if not ok:
				continue
		var lv: Array = []
		for L: Dictionary in series[k]:
			var ts: Array = []
			var vs: Array = []
			for i in (L["t"] as PackedFloat32Array).size():
				ts.append(snappedf(L["t"][i], 0.1))
				vs.append(snappedf(L["v"][i], 0.01))
			lv.append({"t": ts, "v": vs, "b": L["bucket"], "a": L["acc"], "n": L["n"]})
		out[k] = lv
	return out


func from_dict(d: Dictionary) -> void:
	series.clear()
	for k: String in d:
		var lv: Array = []
		for raw: Dictionary in d[k]:
			lv.append({"t": PackedFloat32Array(raw.get("t", [])), "v": PackedFloat32Array(raw.get("v", [])), "bucket": int(raw.get("b", -1)), "acc": float(raw.get("a", 0.0)), "n": int(raw.get("n", 0))})
		while lv.size() < LEVELS.size():
			lv.append({"t": PackedFloat32Array(), "v": PackedFloat32Array(), "bucket": -1, "acc": 0.0, "n": 0})
		series[k] = lv
