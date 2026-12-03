extends RefCounted
## Profilo del giocatore: nome, icona, livello ed esperienza (XP).
## I primi livelli si fanno con una gara l'uno, poi ne servono sempre di più.

const NAME_MIN := 3
const NAME_MAX := 14

## Sblocchi legati al livello.
const UNLOCKS := [
	{"level": 1, "what": "Storia e Garage", "short": "Storia"},
	{"level": 5, "what": "Partite amichevoli (con amici o bot)", "short": "Partite amichevoli"},
	{"level": 10, "what": "Torneo con classifica e trofei", "short": "Torneo"},
]
const LV_FRIENDLY := 5
const LV_TOURNEY := 10

## XP per posizione d'arrivo: anche l'ultimo prende almeno una gara di livello all'inizio.
const XP_PLACE := [180, 140, 120, 100]

## Icone del profilo: casco con il colore scelto.
const AVATARS := ["ff8a1f", "e53935", "ffd23f", "2ecc71", "1e88e5", "8e44ad", "00bcd4", "f5f5f5"]


## XP che servono per passare dal livello lv al successivo.
static func need(lv: int) -> int:
	if lv <= 3:
		return 100
	var k := lv - 3
	return 100 + k * 50 + k * k * 15


## Livello raggiunto con questa esperienza totale.
static func level_of(xp: int) -> int:
	var lv := 1
	var left := xp
	while left >= need(lv):
		left -= need(lv)
		lv += 1
	return lv


## [xp dentro al livello, xp del livello]
static func progress(xp: int) -> Array:
	var lv := 1
	var left := xp
	while left >= need(lv):
		left -= need(lv)
		lv += 1
	return [left, need(lv)]


static func xp_for_place(place: int) -> int:
	return XP_PLACE[clampi(place - 1, 0, XP_PLACE.size() - 1)]


## Controlla il nome: "" se va bene, altrimenti il motivo.
static func check_name(raw: String) -> String:
	var n := raw.strip_edges()
	if n.length() < NAME_MIN:
		return "Il nome deve avere almeno %d caratteri" % NAME_MIN
	if n.length() > NAME_MAX:
		return "Il nome può avere al massimo %d caratteri" % NAME_MAX
	var re := RegEx.new()
	re.compile("^[A-Za-z0-9À-ÖØ-öø-ÿ_ ]+$")
	if re.search(n) == null:
		return "Usa solo lettere, numeri, spazio e _"
	if n.contains("  "):
		return "Niente spazi doppi"
	if n.to_lower() == "tu":
		return "Questo nome non si può usare"
	var Ranked = load("res://scripts/ranked.gd")
	if Ranked.name_taken(n):
		return "Il nome \"%s\" esiste già: scegline un altro" % n
	return ""


## Disegna il casco del profilo centrato in c, raggio r.
static func draw_avatar(ci: CanvasItem, c: Vector2, r: float, idx: int) -> void:
	var col := Color(AVATARS[posmod(idx, AVATARS.size())])
	ci.draw_circle(c + Vector2(0, r * 0.08), r, Color(0, 0, 0, 0.35))
	ci.draw_circle(c, r, Color("1c2733"))
	ci.draw_arc(c, r - 1.5, 0, TAU, 40, col.lightened(0.3), 3.0, true)
	var s := r * 0.6
	var o := c + Vector2(-s * 0.05, s * 0.05)
	# calotta tonda, tagliata sotto
	ci.draw_circle(o, s, col)
	ci.draw_rect(Rect2(o + Vector2(-s * 1.05, s * 0.42), Vector2(s * 2.1, s * 0.7)), Color("1c2733"))
	# mentoniera
	ci.draw_colored_polygon(PackedVector2Array([o + Vector2(0.1, 0.3) * s, o + Vector2(0.98, 0.18) * s,
		o + Vector2(0.86, 0.62) * s, o + Vector2(0.2, 0.62) * s]), col.darkened(0.25))
	# visiera scura con il riflesso
	var vis := PackedVector2Array([o + Vector2(0.02, -0.38) * s, o + Vector2(0.9, -0.42) * s,
		o + Vector2(1.04, -0.05) * s, o + Vector2(0.92, 0.2) * s, o + Vector2(0.06, 0.24) * s])
	ci.draw_colored_polygon(vis, Color("10161f"))
	ci.draw_line(o + Vector2(0.15, -0.28) * s, o + Vector2(0.8, -0.3) * s, Color(1, 1, 1, 0.55), maxf(1.5, s * 0.08))
	# striscia sulla calotta
	ci.draw_arc(o, s * 0.72, PI * 1.05, PI * 1.55, 12, col.lightened(0.35), maxf(2.0, s * 0.16))
