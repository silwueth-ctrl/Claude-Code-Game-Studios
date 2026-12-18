class_name Inspect
extends RefCounted
## What the "Verlauf" and "Technik" pages of an info panel show for any
## clickable object (concept "Mehrseitige Infopanels": same structure for
## every object, object-specific content). Display only: reads the world,
## never changes it.
##
## A context describes the object:
##   factory objects: {"kind": "machine"|"dock"|"converter"|"pipe"|"rack"|
##     "forklift"|"belt"|"crossing"|"track", "plot": id, "floor": i, "id"/"cell"}
##   {"kind": "plot", "plot": id}
##   map: {"kind": "mine", "parcel": Vector2i}, {"kind": "truck", "id"},
##     {"kind": "route", "id"}, {"kind": "city", "id": town id}


## Charts of the Verlauf page: [{"title", "fmt", "series": [{"key", "label"}]}].
static func charts(ctx: Dictionary, w: WorldSim) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var kind := String(ctx.get("kind", ""))
	var o := "o%d:%d:" % [int(ctx.get("plot", 0)), int(ctx.get("floor", 0))]
	match kind:
		"machine":
			var k := o + "m%d" % int(ctx["id"])
			out.append({"title": "Ausstoss pro min", "fmt": "/min", "series": [{"key": k + ":rate", "label": "Ist"}]})
			out.append({"title": "Auslastung", "fmt": "percent", "series": [{"key": k + ":busy", "label": "Auslastung"}]})
		"dock":
			var k := o + "d%d" % int(ctx["id"])
			out.append({"title": "Umschlag pro min", "fmt": "/min", "series": [{"key": k + ":rate", "label": "Umschlag"}]})
			out.append({"title": "Warteschlange", "fmt": " Stk", "series": [{"key": k + ":warten", "label": "wartet"}]})
		"converter":
			out.append({"title": "Ausstoss pro min", "fmt": "/min", "series": [{"key": o + "c%d:rate" % int(ctx["id"]), "label": "Ausstoss"}]})
		"pipe":
			var f := _floor(ctx, w)
			if f != null and f.net_of.has(ctx["cell"]):
				var n: SimPipeNet = f.net_of[ctx["cell"]]
				out.append({"title": "Durchfluss", "fmt": " L/min", "series": [{"key": o + "n%d:flow" % n.id, "label": "Durchfluss"}]})
				out.append({"title": "Füllstand", "fmt": "percent", "series": [{"key": o + "n%d:fill" % n.id, "label": "Füllstand"}]})
		"rack":
			out.append({"title": "Belegte Plätze", "fmt": " Pal.", "series": [{"key": o + "r%d:belegt" % int(ctx["id"]), "label": "belegt"}]})
		"forklift":
			var k := o + "k%d" % int(ctx["id"])
			out.append({"title": "Auslastung", "fmt": "percent", "series": [{"key": k + ":busy", "label": "Auslastung"}]})
			out.append({"title": "Fahrten pro min", "fmt": "/min", "series": [{"key": k + ":fahrten", "label": "Fahrten"}]})
		"belt", "crossing":
			var c: Vector2i = ctx["cell"]
			out.append({"title": "Durchsatz an dieser Stelle", "fmt": "/min", "series": [{"key": o + "b%d_%d:rate" % [c.x, c.y], "label": "Stück"}]})
		"track":
			out.append({"title": "Stapler gerade unterwegs", "fmt": "", "series": [{"key": o + "strecke:aktiv", "label": "unterwegs"}]})
		"plot":
			var fk := "f%d" % int(ctx["plot"])
			out.append({"title": "Durchsatz und Produktion pro min", "fmt": "/min", "series": [{"key": fk + ":durchsatz", "label": "raus über Docks"}, {"key": fk + ":produktion", "label": "alle Maschinen"}]})
			out.append({"title": "Auslastung", "fmt": "percent", "series": [{"key": fk + ":auslastung", "label": "Auslastung"}]})
			if w.economy != null:
				out.append({"title": "Geld pro min", "fmt": "money", "series": [{"key": fk + ":einnahmen", "label": "Einnahmen", "color": UiTheme.OK}, {"key": fk + ":kosten", "label": "Kosten", "color": UiTheme.BAD}]})
		"mine":
			var p: Vector2i = ctx["parcel"]
			var k := "mine:%d_%d" % [p.x, p.y]
			out.append({"title": "Haufen (wartet auf Lkw)", "fmt": "", "series": [{"key": k + ":lager", "label": "Lager"}]})
			out.append({"title": "Förderung pro min", "fmt": "/min", "series": [{"key": k + ":rate", "label": "Förderung"}]})
		"truck":
			out.append({"title": "Ladung", "fmt": " Pal.", "series": [{"key": "truck:%d:ladung" % int(ctx["id"]), "label": "Paletten"}]})
			var r := w.fleet.route_of_truck(int(ctx["id"])) if w.fleet else {}
			if not r.is_empty():
				out.append({"title": "Transport der Route", "fmt": " Pal./min", "series": [{"key": "route:%d:transport" % int(r["id"]), "label": "Route"}]})
		"route":
			out.append({"title": "Transport", "fmt": " Pal./min", "series": [{"key": "route:%d:transport" % int(ctx["id"]), "label": "Transport"}]})
		"city":
			var ck := "stadt%d" % int(ctx.get("id", 0))
			out.append({"title": "Umsatz in den Städten pro min (alle)", "fmt": "money", "series": [{"key": "stadt:umsatz", "label": "Umsatz"}]})
			out.append({"title": "Bedarf gedeckt (Durchschnitt)", "fmt": "percent", "series": [{"key": ck + ":deckung", "label": "gedeckt"}]})
			out.append({"title": "Einwohner", "fmt": "", "series": [{"key": ck + ":einwohner", "label": "Einwohner"}]})
	return out


## Totals line under the charts (BBCode).
static func totals(ctx: Dictionary, w: WorldSim) -> String:
	var kind := String(ctx.get("kind", ""))
	var reg := w.reg
	match kind:
		"machine":
			var m := _machine(ctx, w)
			if m:
				var made := 0.0
				for v in m.history:
					made += v
				return "Ø Ausstoss letzte 30 min: [b]%.1f[/b] pro min · Ø Auslastung [b]%d %%[/b]" % [w.stats.average(_o(ctx) + "m%d:rate" % m.id, 1800.0, w.time), int(w.stats.average(_o(ctx) + "m%d:busy" % m.id, 1800.0, w.time))]
		"dock":
			var d := _dock(ctx, w)
			if d and not d.is_input:
				var t := "Gesamt verladen: "
				var parts: Array[String] = []
				for p: String in d.delivered:
					parts.append("%s %d%s" % [reg.display_name(p), int(d.delivered[p]), reg.unit(p)])
				return t + (", ".join(parts) if not parts.is_empty() else "noch nichts")
		"plot":
			var fk := "f%d" % int(ctx["plot"])
			var t := "Ø Durchsatz 30 min: [b]%.1f[/b] pro min · Ø Auslastung [b]%d %%[/b]" % [w.stats.average(fk + ":durchsatz", 1800.0, w.time), int(w.stats.average(fk + ":auslastung", 1800.0, w.time))]
			if w.economy != null:
				t += "\nEinnahmen gesamt: [b]%s[/b]" % WorldSim.format_money(float(w.site_income.get(fk, 0.0)))
			return t
		"mine":
			var m: SimMine = w.region.mines.get(ctx["parcel"]) if w.region else null
			if m:
				var k := "mine:%d_%d" % [m.parcel.x, m.parcel.y]
				return "Gefördert gesamt: [b]%d%s[/b] · Einnahmen gesamt (direkt an die Stadt): [b]%s[/b]" % [int(m.produced), reg.unit(m.product), WorldSim.format_money(float(w.site_income.get(k, 0.0)))]
		"route":
			var r := w.fleet.route_by_id(int(ctx["id"])) if w.fleet else {}
			if not r.is_empty():
				return "Gesamt geliefert: [b]%d[/b] Stück" % int(float(r["moved"]))
		"truck":
			var r := w.fleet.route_of_truck(int(ctx["id"])) if w.fleet else {}
			if not r.is_empty():
				return "Die Route hat gesamt [b]%d[/b] Stück geliefert" % int(float(r["moved"]))
		"city":
			var tc := w.city_by_id(int(ctx.get("id", 0)))
			if tc:
				return "Einnahmen gesamt aus %s: [b]%s[/b] (davon Bonus aus Sonderaufträgen [b]%s[/b])" % [tc.name, WorldSim.format_money(tc.income), WorldSim.format_money(tc.order_income)]
	return ""


## The "Technik" page: capacity, speed, upgrades, building and running costs (BBCode).
static func tech(ctx: Dictionary, w: WorldSim) -> String:
	var reg := w.reg
	var kind := String(ctx.get("kind", ""))
	var t := ""
	var eco := w.economy
	var rate := float(eco.cfg.get("upkeep_rate_per_min", 0.002)) if eco else 0.0
	match kind:
		"machine":
			var m := _machine(ctx, w)
			if m == null:
				return ""
			var def := reg.get_def(m.def_id)
			var recipe: Dictionary = def.get("recipe", {})
			var tiers := reg.tiers_of(m.def_id)
			t += _row("Grösse", "%d × %d Felder" % [m.size.x, m.size.y])
			t += _row("Stufe", "%s (Tempo × %.2f)" % [tiers[m.tier]["name"], reg.tier_speed(m.def_id, m.tier)])
			var sk_speed := reg.skills.machine_mult(m.def_id, "speed")
			t += _row("Takt", "%.1f s pro Durchgang" % (float(recipe.get("craft_time", 1.0)) / (reg.tier_speed(m.def_id, m.tier) * sk_speed)))
			var tr := reg.machine_target_rates(m.def_id, m.tier)
			for p: String in tr:
				t += _row("Kapazität " + reg.display_name(p), "%.1f%s pro min" % [float(tr[p]), reg.unit(p)])
			for p: String in recipe.get("inputs", {}):
				var per_min := 60.0 / float(recipe.get("craft_time", 1.0)) * reg.tier_speed(m.def_id, m.tier) * sk_speed * float(recipe["inputs"][p])
				t += _row("Braucht " + reg.display_name(p), "%.1f%s pro min" % [per_min, reg.unit(p)])
			var sk_cap := reg.skills.machine_mult(m.def_id, "capacity")
			t += _row("Puffer", "Eingang %d · Ausgang %d" % [roundi(float(def.get("buffer", {}).get("input", 8)) * sk_cap), roundi(float(def.get("buffer", {}).get("output", 6)) * sk_cap)])
			t += _row("Strom", "%.0f kW beim Arbeiten" % reg.machine_power_kw(m.def_id, m.tier))
			if m.tier + 1 < tiers.size():
				t += _row("Nächste Stufe", "%s für %s (Tempo × %.2f)" % [tiers[m.tier + 1]["name"], WorldSim.format_money(reg.upgrade_cost(m.def_id, m.tier)), reg.tier_speed(m.def_id, m.tier + 1)])
			else:
				t += _row("Nächste Stufe", "höchste Stufe")
			t += _row("Baukosten", WorldSim.format_money(w.invested(m)))
			if eco:
				t += _row("Arbeiter", "%d · Lohn %s pro min" % [eco.machine_workers(m.def_id), WorldSim.format_money(eco.machine_workers(m.def_id) * float(eco.cfg.get("wage_per_worker_min", 6.0)))])
				t += _row("Unterhalt", "%s pro min" % WorldSim.format_money(w.invested(m) * rate))
			t += _skill_note(reg, [reg.skills.hub_of_machine(m.def_id), "m:" + m.def_id])
		"dock":
			var d := _dock(ctx, w)
			if d == null:
				return ""
			t += _row("Art", "Eingang" if d.is_input else "Ausgang")
			t += _row("Stück pro min", "max. %.0f" % d.rate_per_min)
			t += _row("Paletten pro min", "max. %.0f" % d.pallet_rate_per_min)
			if w.is_region():
				t += _row("Lkw-Puffer", "%d Stück" % int(w.fleet.cfg.get("dock_buffer_items", 200)) if w.fleet else "-")
			t += _row("Baukosten", WorldSim.format_money(w.cost_of(d.def_id)))
			if eco:
				t += _row("Unterhalt", "%s pro min" % WorldSim.format_money(w.cost_of(d.def_id) * rate))
		"converter":
			var f := _floor(ctx, w)
			var cv: SimConverter = f.converters.get(int(ctx["id"])) if f else null
			if cv == null:
				return ""
			var def := reg.get_def(cv.def_id)
			t += _row("Art", "Palettierer" if cv.is_palletizer() else "Entpacker")
			t += _row("Tempo", "%.1f s pro Palette" % float(def.get("pack_time_s", 2.0)))
			t += _row("Baukosten", WorldSim.format_money(w.cost_of(cv.def_id)))
			if eco:
				t += _row("Unterhalt", "%s pro min" % WorldSim.format_money(w.cost_of(cv.def_id) * rate))
		"pipe":
			var f := _floor(ctx, w)
			if f == null or not f.net_of.has(ctx["cell"]):
				return ""
			var n: SimPipeNet = f.net_of[ctx["cell"]]
			t += _row("Netz", "%d Rohre" % n.cells.size())
			t += _row("Inhalt max.", "%.0f L" % n.capacity)
			t += _row("Durchfluss max.", "%.0f L pro min" % n.max_flow)
			t += _row("Flüssigkeit", reg.display_name(n.fluid) if not n.fluid.is_empty() else "noch keine")
			t += _row("Baukosten", "%s pro Rohr" % WorldSim.format_money(w.cost_of("rohrleitung")))
		"rack":
			var f := _floor(ctx, w)
			var r: SimRack = f.racks.get(int(ctx["id"])) if f else null
			if r == null:
				return ""
			t += _row("Plätze", "%d Paletten" % r.slots)
			t += _row("Grösse", "%d × %d Felder" % [r.size.x, r.size.y])
			t += _row("Baukosten", WorldSim.format_money(w.cost_of(r.def_id)))
			if eco:
				t += _row("Unterhalt", "%s pro min" % WorldSim.format_money(w.cost_of(r.def_id) * rate))
		"forklift":
			var fl: Dictionary = reg.logistics.get("stapler", {})
			t += _row("Tragkraft", "1 Palette")
			t += _row("Tempo", "%.1f Felder pro s" % (float(fl.get("speed_cells_per_s", 1.5)) * reg.skills.mult("v:stapler", "speed")))
			t += _row("Aufnehmen / Abstellen", "%.1f s" % (float(fl.get("handle_time_s", 1.5)) * reg.skills.mult("v:stapler", "load")))
			if fl.has("cost"):
				t += _row("Preis", WorldSim.format_money(float(fl["cost"])))
			t += _skill_note(reg, ["v:stapler"])
		"belt", "crossing":
			var bal_speed := float(reg.bal("belt", "speed_cells_per_s", 0.5))
			t += _row("Tempo", "%.1f Felder pro s" % bal_speed)
			t += _row("Max. Durchsatz", "%.0f Stück pro min" % (bal_speed / maxf(0.01, float(reg.bal("belt", "item_spacing", 0.5))) * 60.0))
			if kind == "crossing":
				t += _row("Kreuzung", "beide Richtungen langsamer (%d %%)" % int(float(reg.bal("belt", "crossing_speed_factor", 0.7)) * 100.0))
			var def_id := "bandkreuzung" if kind == "crossing" else "foerderband"
			t += _row("Baukosten", WorldSim.format_money(w.cost_of(def_id)))
		"track":
			var f := _floor(ctx, w)
			if f:
				t += _row("Strecke", "%d Felder" % f.tracks.size())
				t += _row("Stapler", "%d" % f.warehouse.forklifts.size())
			t += _row("Baukosten", "%s pro Feld" % WorldSim.format_money(w.cost_of("staplerweg")))
		"plot":
			var p := w.plot_by_id(int(ctx["plot"]))
			if p == null:
				return ""
			var ps: Dictionary = reg.plot_sizes.get(p.size_id, {})
			t += _row("Halle", "%s · %d × %d Felder" % [ps.get("name", p.size_id), p.ground().size.x, p.ground().size.y])
			t += _row("Stockwerke", "%d" % p.floors.size())
			var pw := Vector2.ZERO
			var machines := 0
			for f: FactorySim in p.floors:
				pw += f.power_kw()
				machines += f.machines.size()
			t += _row("Maschinen", "%d" % machines)
			t += _row("Strom", "%.0f kW wenn alle arbeiten" % pw.x)
			if eco:
				t += _row("Arbeiter", "%d" % eco.plot_workers(p))
				t += _row("Wert Halle", WorldSim.format_money(eco.hall_cost(p.size_id)))
				t += _row("Wert Einbauten", WorldSim.format_money(eco.plot_value(p)))
				t += _row("Löhne", "%s pro min" % WorldSim.format_money(eco.plot_wages(p)))
				t += _row("Unterhalt", "%s pro min" % WorldSim.format_money(eco.plot_upkeep(p)))
				t += "[color={DIM}]Kosten laufen nur, wenn die Fabrik läuft (Live).[/color]\n"
		"mine":
			var m: SimMine = w.region.mines.get(ctx["parcel"]) if w.region else null
			if m == null:
				return ""
			var mc: Dictionary = w.region.cfg.get("mine", {})
			t += _row("Rohstoff", reg.display_name(m.product))
			t += _row("Förderung", "%.0f%s pro min (fest)" % [m.rate_per_min, reg.unit(m.product)])
			t += _row("Haufen max.", "%d%s (%d Paletten)" % [int(m.capacity), reg.unit(m.product), int(mc.get("stock_pallets", 12))])
			t += _row("Arbeiter", "%d" % int(mc.get("workers", 6)))
			t += _row("Baukosten", WorldSim.format_money(float(mc.get("cost", 15000))))
			if eco:
				t += _row("Laufende Kosten", "%s pro min" % WorldSim.format_money(w.site_costs_per_min("mine:%d_%d" % [m.parcel.x, m.parcel.y])))
		"truck", "route":
			if w.fleet == null:
				return ""
			var r: Dictionary = w.fleet.route_by_id(int(ctx["id"])) if kind == "route" else w.fleet.route_of_truck(int(ctx["id"]))
			var c := w.fleet.vcfg(r)
			var vn := w.fleet.vehicle_name(r)
			t += _row("Ladung", "%d Paletten" % int(c.get("pallets", 4)))
			t += _row("Tempo", "%d km/h" % int(c.get("speed_kmh", 50)))
			t += _row("Laden / Abladen", "%d s / %d s" % [int(c.get("load_s", 8)), int(c.get("unload_s", 8))])
			t += _row("Wartet höchstens", "%d s auf Ladung" % int(c.get("max_wait_s", 20)))
			t += _row("Preis", "%s pro %s" % [WorldSim.format_money(w.fleet.truck_cost(r)), vn])
			if eco:
				t += _row("Laufende Kosten", "%s pro %s und min (Personal + Unterhalt)" % [WorldSim.format_money(float(c.get("workers", 1)) * float(eco.cfg.get("wage_per_worker_min", 6.0)) + float(c.get("upkeep_per_min", 4.0))), vn])
			if not r.is_empty():
				t += _row("Weg", "%d m · Umlauf %d s" % [int(float(r["length_m"])), int(w.fleet.cycle_s(r))])
				t += _row("Kapazität Route", "%.1f Paletten pro min" % w.fleet.capacity_per_min(r))
			t += _skill_note(reg, ["v:lkw", "v:zug"])
		"city":
			var tc := w.city_by_id(int(ctx.get("id", 0)))
			if tc == null:
				return ""
			t += _row("Einwohner", "%d (höchstens %d)" % [tc.population, tc.max_population()])
			t += _row("Preise", "fest, Händlerpreis × %.1f" % tc.price_factor())
			t += _row("Vorrat", "kauft bis %d min Bedarf" % int(tc.stock_minutes()))
			t += _row("Wachstum", "wächst, wenn mindestens die Hälfte der Waren zur Hälfte gedeckt ist")
	return t


static func _row(label: String, value: String) -> String:
	return "[color={DIM}]%s[/color]  %s\n" % [label, value]


## Skilltree row for the nodes [param ids]: the bonuses that act now, or a hint.
static func _skill_note(reg: DataRegistry, ids: Array) -> String:
	var parts: Array[String] = []
	for id: String in ids:
		var t := reg.skills.summary(id)
		if not t.is_empty():
			parts.append(("%s: " % reg.skills.node(id).get("name", "")) + t if ids.size() > 1 else t)
	if parts.is_empty():
		return "[color={DIM}]Skilltree-Boni: noch keine (Taste O).[/color]\n"
	return _row("Skilltree", " · ".join(parts))


static func _o(ctx: Dictionary) -> String:
	return "o%d:%d:" % [int(ctx.get("plot", 0)), int(ctx.get("floor", 0))]


static func _floor(ctx: Dictionary, w: WorldSim) -> FactorySim:
	var p := w.plot_by_id(int(ctx.get("plot", -1)))
	if p == null:
		return null
	return p.floors[clampi(int(ctx.get("floor", 0)), 0, p.floors.size() - 1)]


static func _machine(ctx: Dictionary, w: WorldSim) -> SimMachine:
	var f := _floor(ctx, w)
	return f.machines.get(int(ctx.get("id", -1))) if f else null


static func _dock(ctx: Dictionary, w: WorldSim) -> SimDock:
	var f := _floor(ctx, w)
	return f.docks.get(int(ctx.get("id", -1))) if f else null
