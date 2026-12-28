## Reine Logik für das Geld: Kontostand, Baukosten, Verkauf und Einkauf.
## Bauen geht nur mit genug Geld. Ein negativer Kontostand ist erlaubt (Einkauf läuft weiter),
## dann kann man nur nichts Neues bauen (Konzept: kein harter Bankrott).
class_name Economy
extends RefCounted

signal changed(balance: float)
## Ein Bau wurde bezahlt (auch kostenlos mit /freebuild): für Töne.
signal built(cost: float)
## Etwas wurde abgerissen und zurückerstattet: für Töne.
signal refunded(cost: float)

## Debug (/freebuild): Bauen kostet nichts, Abreissen gibt nichts zurück.
var free_build: bool = false
## Debug (/money infinite): Geld spielt keine Rolle, Anzeige "unbegrenzt".
var infinite: bool = false

var currency: String = "Fr."
var start_money: float = 10000.0
var refund_ratio: float = 1.0
var plot_cost_per_cell: float = 2.0
var belt_cost: float = 10.0
var splitter_cost: float = 50.0
## Preis pro Zelle einer Bandbrücke.
var bridge_cost: float = 30.0
var belt_upkeep_per_min: float = 0.1
var profit_window_s: float = 60.0
## Gewinnanzeige: so oft neu berechnen und auf diesen Schritt runden (ruhige Anzeige).
var profit_display_s: float = 5.0
var profit_display_step: float = 5.0
## Externer Händler zahlt diesen Anteil vom Verkaufspreis (Konzept: Notausgang bei vollem Lager).
var trader_ratio: float = 0.7
var balance: float = 0.0
## Summe aus Verkäufen minus Einkäufen und Unterhalt seit Spielbeginn (für "Gewinn pro Minute").
var operating_total: float = 0.0
## Produkt-id -> Verkaufspreis bzw. Einkaufspreis
var sell_prices: Dictionary = {}
var buy_prices: Dictionary = {}


## Liest data/economy.json und die Preise aus der DataRegistry. Setzt den Kontostand auf Start.
func setup(text: String, data: DataRegistry) -> void:
	var d: Variant = JSON.parse_string(text) if not text.is_empty() else null
	if d is Dictionary:
		currency = str(d.get("currency", currency))
		start_money = float(d.get("start_money", start_money))
		refund_ratio = clampf(float(d.get("refund_ratio", refund_ratio)), 0.0, 1.0)
		plot_cost_per_cell = float(d.get("plot_cost_per_cell", plot_cost_per_cell))
		belt_cost = float(d.get("belt_cost", belt_cost))
		splitter_cost = float(d.get("splitter_cost", splitter_cost))
		bridge_cost = float(d.get("bridge_cost", bridge_cost))
		belt_upkeep_per_min = maxf(float(d.get("belt_upkeep_per_min", belt_upkeep_per_min)), 0.0)
		profit_window_s = maxf(float(d.get("profit_window_seconds", profit_window_s)), 1.0)
		profit_display_s = maxf(float(d.get("profit_display_seconds", profit_display_s)), 0.0)
		profit_display_step = maxf(float(d.get("profit_display_step", profit_display_step)), 1.0)
		trader_ratio = clampf(float(d.get("trader_ratio", trader_ratio)), 0.0, 1.0)
	else:
		push_error("Economy: data/economy.json fehlt oder ungültig")
	if data != null:
		for id: String in data.products:
			sell_prices[id] = float(data.products[id].get("price", 0.0))
			buy_prices[id] = float(data.products[id].get("buy", 0.0))
	reset()


## Neue Karte: Startgeld.
func reset() -> void:
	set_balance(start_money)


func set_balance(value: float) -> void:
	balance = value
	changed.emit(balance)


## Baupreis eines Grundstücks.
func plot_cost(rect: Rect2i) -> float:
	return plot_cost_per_cell * rect.size.x * rect.size.y


func can_afford(cost: float) -> bool:
	return cost <= 0.0 or free_build or infinite or balance >= cost


## Bezahlt einen Bau. Gibt false zurück (und bucht nichts), wenn das Geld nicht reicht.
func pay_build(cost: float) -> bool:
	if not can_afford(cost):
		return false
	if not (free_build or infinite):
		set_balance(balance - cost)
	built.emit(cost)
	return true


## Abreissen: gibt refund_ratio der Baukosten zurück.
func refund_build(cost: float) -> void:
	if cost > 0.0 and not (free_build or infinite):
		set_balance(balance + cost * refund_ratio)
	refunded.emit(cost)


## Laufende Kosten (Unterhalt) für einen Zeitabschnitt. Zählt im Gewinn mit.
func pay_upkeep(amount: float) -> void:
	if amount <= 0.0:
		return
	operating_total -= amount
	set_balance(balance - amount)


## Ein Stück wurde am Ausgang angenommen.
func sell(product_id: String) -> void:
	var p: float = float(sell_prices.get(product_id, 0.0))
	operating_total += p
	set_balance(balance + p)


## Erlös beim Händler (ohne zu buchen).
func trader_price(product_id: String) -> float:
	return float(sell_prices.get(product_id, 0.0)) * trader_ratio


## Verkauf an einen externen Händler direkt aus dem Lager.
func sell_to_trader(product_id: String) -> void:
	var p: float = trader_price(product_id)
	operating_total += p
	set_balance(balance + p)


## Ein Eingangs-Dock hat ein Stück geliefert.
func buy(product_id: String) -> void:
	var p: float = float(buy_prices.get(product_id, 0.0))
	operating_total -= p
	set_balance(balance - p)


## Gewinn für die Anzeige auf profit_display_step gerundet.
func round_profit(value: float) -> float:
	return roundf(value / profit_display_step) * profit_display_step


## Betrag lesbar mit Tausender-Hochkomma, z.B. "12'500 Fr." oder "-300 Fr.".
func format(amount: float) -> String:
	var n: int = roundi(absf(amount))
	var s: String = str(n)
	var out: String = ""
	while s.length() > 3:
		out = "'" + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return "%s%s%s %s" % ["-" if amount < -0.5 else "", s, out, currency]
