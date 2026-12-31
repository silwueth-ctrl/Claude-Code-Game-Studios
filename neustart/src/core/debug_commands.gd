## Befehle der Debug-Konsole (Konzept "Debug- & Testing-Commands"). Reine Logik: führt eine
## Zeile aus und gibt die Antwort als Text zurück. Was die Welt verändert (Test-Quelle setzen,
## Fabrik leeren, Anzeigen umschalten), läuft über Callables, die main.gd setzt.
class_name DebugCommands
extends RefCounted

var economy: Economy
var sim: Simulation
var data: DataRegistry
## func(product_id: String, rate_per_min: float) -> String  (Antworttext)
var spawnbox: Callable
## func() -> String
var clear_factory: Callable
## func(on: bool) -> void
var set_debug_stats: Callable
var set_bottlenecks: Callable
var debug_stats: bool = false
var bottlenecks: bool = false

const HELP: Array[String] = [
	"/spawnbox <ware> <rate|infinite>  Test-Quelle an der Maus (Ware pro Minute)",
	"/money <betrag|infinite>  Kontostand setzen oder Geld abschalten",
	"/freebuild  Baukosten aus/ein",
	"/clearfactory  Grundstück unter der Maus leeren",
	"/unlockall  alles freischalten",
	"/speed <1|2|4>  Geschwindigkeit",
	"/pause  /resume  Zeit anhalten / weiterlaufen",
	"/debugstats  Puffer und Durchgänge an allen Maschinen",
	"/showbottlenecks  Engpässe rot markieren",
	"/god  unbegrenzt Geld, gratis bauen, alles frei",
	"/kette <ware> [pro Min]  ganze Lieferkette: Maschinen und Rohstoffe",
	"/help  diese Liste",
]


## Führt eine Zeile aus. Gibt die Antwort zurück (mehrere Zeilen mit \n).
func execute(line: String) -> String:
	var parts: PackedStringArray = line.strip_edges().split(" ", false)
	if parts.is_empty():
		return ""
	var cmd: String = parts[0].to_lower().trim_prefix("/")
	var args: PackedStringArray = parts.slice(1)
	match cmd:
		"help":
			return "\n".join(HELP)
		"kette":
			if args.is_empty():
				return "Aufruf: /kette <ware> [pro Min], z.B. /kette auto 1"
			var rate: float = float(args[1]) if args.size() > 1 and args[1].is_valid_float() else 1.0
			var pid: String = find_product(args[0])
			return ChainPlanner.describe(data, pid if not pid.is_empty() else args[0], rate)
		"money":
			if args.is_empty():
				return "Aufruf: /money <betrag> oder /money infinite"
			if args[0].to_lower() == "infinite":
				economy.infinite = not economy.infinite
				return "Geld unbegrenzt: %s" % _on(economy.infinite)
			if not args[0].is_valid_float():
				return "Kein Betrag: %s" % args[0]
			economy.infinite = false
			economy.set_balance(float(args[0]))
			return "Kontostand: %s" % economy.format(economy.balance)
		"freebuild":
			economy.free_build = not economy.free_build
			return "Gratis bauen: %s" % _on(economy.free_build)
		"unlockall":
			return "Alles ist frei (in Phase 0 gibt es noch keine Sperren)."
		"god":
			economy.infinite = true
			economy.free_build = true
			return "God-Modus: Geld unbegrenzt, gratis bauen, alles frei."
		"speed":
			if args.is_empty() or not args[0].is_valid_int() or not sim.set_speed(int(args[0])):
				return "Aufruf: /speed 1, /speed 2 oder /speed 4"
			return "Geschwindigkeit %dx" % sim.speed
		"pause":
			sim.set_paused(true)
			return "Pause"
		"resume":
			sim.set_paused(false)
			return "Läuft weiter (%dx)" % sim.speed
		"debugstats":
			debug_stats = not debug_stats
			if set_debug_stats.is_valid():
				set_debug_stats.call(debug_stats)
			return "Debug-Zahlen: %s" % _on(debug_stats)
		"showbottlenecks":
			bottlenecks = not bottlenecks
			if set_bottlenecks.is_valid():
				set_bottlenecks.call(bottlenecks)
			return "Engpässe markieren: %s" % _on(bottlenecks)
		"clearfactory":
			return clear_factory.call() if clear_factory.is_valid() else "Geht hier nicht."
		"spawnbox":
			return _spawnbox(args)
	return "Unbekannter Befehl: /%s  (/help zeigt alle)" % cmd


func _spawnbox(args: PackedStringArray) -> String:
	if args.is_empty():
		return "Aufruf: /spawnbox <ware> <rate|infinite>"
	var pid: String = find_product(args[0])
	if pid.is_empty():
		return "Unbekannte Ware: %s" % args[0]
	var rate: float = 60.0
	if args.size() > 1:
		if args[1].to_lower() == "infinite":
			rate = INFINITE_RATE
		elif args[1].is_valid_float() and float(args[1]) > 0.0:
			rate = float(args[1])
		else:
			return "Keine Rate: %s" % args[1]
	return spawnbox.call(pid, rate) if spawnbox.is_valid() else "Geht hier nicht."


## Maximale Rate für "infinite" (Stück pro Minute). Mehr schafft kein Band.
const INFINITE_RATE: float = 6000.0


## Findet eine Ware per id oder Name (ohne Gross/Klein, Umlaute als ae/oe/ue erlaubt).
func find_product(text: String) -> String:
	var q: String = _norm(text)
	for id: String in data.products:
		if _norm(id) == q or _norm(str(data.products[id]["name"])) == q:
			return id
	return ""


static func _norm(s: String) -> String:
	return s.to_lower().replace("ä", "ae").replace("ö", "oe").replace("ü", "ue").replace("-", "_") \
			.replace(" ", "_").replace("/", "_")


static func _on(v: bool) -> String:
	return "an" if v else "aus"
