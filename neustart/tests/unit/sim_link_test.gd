## Tests für gekoppelte Docks (Versand -> Empfang).
extends RefCounted


func test_sender_passes_items_to_partner_until_full() -> String:
	var s := SimLink.new(true, 10)
	var r := SimLink.new(false, 2)
	if s.accept("stahl"):
		return "Ohne Partner darf nichts angenommen werden"
	s.partner = r
	r.partner = s
	var ok: bool = s.accept("stahl") and s.accept("kohle") and not s.accept("eisen")
	if not ok or s.state() != SimLink.STATE_FULL:
		return "Partner-Puffer wird nicht beachtet"
	if r.ready_product() != "stahl" or not r.take_output("stahl") or r.ready_product() != "kohle":
		return "Reihenfolge im Empfang falsch"
	return "" if s.sent == 2 else "Zähler falsch"
