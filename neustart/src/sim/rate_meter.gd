## Misst einen Durchsatz in Stück pro Minute aus einer laufend wachsenden Menge
## (z. B. "insgesamt hergestellt"), gemittelt über ein gleitendes Zeitfenster.
##
## Warum nicht einfach Stück im Fenster zählen: Bei einem Stück alle 4 s liegen in 30 s
## mal 7, mal 8 Stück, die Anzeige springt dann zwischen 14 und 16. Hier wird die Menge
## zwischen zwei Messpunkten linear verbunden; so kann die Anzeige bei gleichmässiger
## Produktion nie über den echten Wert springen.
class_name RateMeter
extends RefCounted

## true: die Menge darf auch sinken (z.B. Gewinn mit Verlust), sonst zählt nur Zuwachs.
var allow_negative: bool = false
var window_s: float
var _samples: Array[Vector2] = []  # (Zeit, Menge), Zeit aufsteigend
var _start: float


func _init(window_seconds: float, start_time: float, start_value: float = 0.0) -> void:
	window_s = maxf(window_seconds, 1.0)
	_start = start_time
	_samples.append(Vector2(start_time, start_value))


## Meldet die aktuelle Gesamtmenge. Unveränderte Werte werden nicht gespeichert.
func record(now: float, value: float) -> void:
	if _samples[_samples.size() - 1].y != value:
		_samples.append(Vector2(now, value))
	# Alte Punkte weg, aber einen vor dem Fensterbeginn behalten (für die Interpolation).
	while _samples.size() > 2 and _samples[1].x <= now - window_s:
		_samples.pop_front()


## Stück pro Minute zum Zeitpunkt now.
func per_min(now: float) -> float:
	var from: float = maxf(now - window_s, _start)
	var span: float = now - from
	if span < 1.0:
		return 0.0
	var latest: float = _samples[_samples.size() - 1].y
	var diff: float = latest - _value_at(from)
	return (diff if allow_negative else maxf(diff, 0.0)) * 60.0 / span


## Menge zu einem Zeitpunkt, linear zwischen den Messpunkten.
func _value_at(t: float) -> float:
	if t <= _samples[0].x:
		return _samples[0].y
	for i in range(1, _samples.size()):
		var b: Vector2 = _samples[i]
		if t <= b.x:
			var a: Vector2 = _samples[i - 1]
			return lerpf(a.y, b.y, (t - a.x) / maxf(b.x - a.x, 0.0001))
	return _samples[_samples.size() - 1].y
