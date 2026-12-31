## Gemeinsamer GUI-Stil (Konzept "GUI-Design"): dunkles Glas mit runden Ecken und feinem hellem
## Rand, Akzent Petrol-/Stahlblau.
class_name UiStyle
extends RefCounted

const BG: Color = Color(0.11, 0.13, 0.16, 0.82)
const BORDER: Color = Color(1, 1, 1, 0.14)
const ACCENT: Color = Color(0.24, 0.47, 0.58)


## Glaskarte für Panels.
static func glass() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = BG
	s.border_color = BORDER
	s.set_border_width_all(1)
	s.set_corner_radius_all(12)
	s.set_content_margin_all(10)
	s.shadow_color = Color(0, 0, 0, 0.35)
	s.shadow_size = 6
	return s


## Kachel im Baumenü: links ein dünner Streifen in der Kategorie-Farbe.
static func tile(category: Color, active: bool, hover: bool = false) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = ACCENT if active else (Color(0.2, 0.23, 0.27, 0.9) if hover else Color(0.15, 0.17, 0.2, 0.9))
	s.border_color = category
	s.border_width_left = 4
	s.set_corner_radius_all(8)
	s.content_margin_left = 10
	s.content_margin_right = 6
	s.content_margin_top = 4
	s.content_margin_bottom = 4
	return s
