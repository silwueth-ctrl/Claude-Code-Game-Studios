## Tests für RateMeter.
extends RefCounted

const WINDOW: float = 30.0
const STEP: float = 0.1


func test_discrete_steady_never_exceeds_true_rate() -> String:
	# Ein Stück alle 4 s = 15 pro Minute; die Anzeige darf nie über 15 gehen.
	var m := RateMeter.new(WINDOW, 0.0)
	var count: int = 0
	var t: float = 0.0
	var highest: float = 0.0
	for i in 1800:  # 180 s
		t += STEP
		if fmod(t + 0.0001, 4.0) < STEP:
			count += 1
		m.record(t, float(count))
		if t > WINDOW:
			highest = maxf(highest, m.per_min(t))
	return "" if highest <= 15.0 + 0.01 and highest > 13.0 else "höchster Wert %.2f" % highest


func test_continuous_steady_is_exact() -> String:
	var m := RateMeter.new(WINDOW, 0.0)
	var t: float = 0.0
	for i in 1200:
		t += STEP
		m.record(t, t / 4.0)  # gleichmässig 15 pro Minute
	var r: float = m.per_min(t)
	return "" if absf(r - 15.0) < 0.01 else "erwartet 15, war %.3f" % r


func test_early_average_uses_elapsed_time() -> String:
	var m := RateMeter.new(WINDOW, 0.0)
	m.record(6.0, 2.0)  # 2 Stück in 6 s = 20 pro Minute
	var r: float = m.per_min(6.0)
	return "" if is_equal_approx(r, 20.0) else "erwartet 20, war %.2f" % r


func test_drops_to_zero_after_stop() -> String:
	var m := RateMeter.new(WINDOW, 0.0)
	for i in 10:
		m.record(float(i + 1), float(i + 1))
	m.record(100.0, 10.0)
	return "" if m.per_min(100.0) == 0.0 else "alte Stück werden noch gezählt"
