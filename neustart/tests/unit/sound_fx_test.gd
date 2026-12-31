## Tests für die Alarm-Logik der Soundeffekte (ohne Ton).
extends RefCounted


func test_negative_balance_raises_alarm_once_per_cooldown() -> String:
	var fx := SoundFx.new()
	var eco := Economy.new()
	eco.set_balance(100.0)
	fx.economy = eco
	fx.alarm_cooldown_s = 45.0
	if not fx.check(1.0).is_empty():
		return "Ohne Grund darf kein Alarm kommen"
	eco.set_balance(-5.0)
	var r: String = fx.check(1.0)
	fx.free()
	if r.find("Minus") < 0:
		return "Kein Alarm beim Fall ins Minus: '%s'" % r
	return ""


func test_alarm_respects_cooldown() -> String:
	var fx := SoundFx.new()
	var eco := Economy.new()
	fx.economy = eco
	eco.set_balance(-1.0)
	fx.check(1.0)
	eco.set_balance(10.0)
	fx.check(1.0)
	eco.set_balance(-1.0)
	var again: String = fx.check(1.0)
	fx.free()
	return "" if again.is_empty() else "Zweiter Alarm kam trotz Mindestabstand"
