extends RefCounted
## Stagioni del Torneo: una al mese. Alla fine della stagione chi ha corso almeno un torneo
## riceve il trofeo del grado raggiunto (Legno, Bronzo, Argento...), che resta per sempre
## nella bacheca del profilo. Poi i trofei del torneo scendono a metà strada dall'inizio del grado
## (il grado resta).
##
## Dati in Game: season ("AAAA-MM" in corso), season_races (tornei corsi in questa stagione),
## cups ({id del grado: quante volte}), season_log ([{"season", "tier", "rank"}], la più recente in fondo).

const Ranked = preload("res://scripts/ranked.gd")
const MONTHS := ["gennaio", "febbraio", "marzo", "aprile", "maggio", "giugno", "luglio", "agosto",
	"settembre", "ottobre", "novembre", "dicembre"]


static func current_id() -> String:
	var d := Time.get_date_dict_from_system()
	return "%04d-%02d" % [int(d["year"]), int(d["month"])]


## "novembre 2026"
static func label(id: String) -> String:
	var p := id.split("-")
	if p.size() != 2:
		return id
	return "%s %s" % [MONTHS[clampi(int(p[1]) - 1, 0, 11)], p[0]]


## Giorni che mancano alla fine della stagione in corso.
static func days_left() -> int:
	var d := Time.get_date_dict_from_system()
	var y := int(d["year"])
	var m := int(d["month"])
	var nm := {"year": y + (1 if m == 12 else 0), "month": 1 if m == 12 else m + 1, "day": 1, "hour": 0, "minute": 0, "second": 0}
	var now := Time.get_unix_time_from_system()
	return maxi(0, ceili((Time.get_unix_time_from_datetime_dict(nm) - now) / 86400.0))


## Da chiamare all'avvio: chiude la stagione passata. Restituisce il premio appena dato
## ({"season", "tier", "rank"}) oppure {} se non è cambiato niente.
static func check() -> Dictionary:
	var now := current_id()
	if Game.season == "":
		Game.season = now
		return {}
	if Game.season == now:
		return {}
	var prize := {}
	if Game.season_races > 0:
		prize = {"season": Game.season, "tier": Ranked.tier(Game.tier)["id"], "rank": Ranked.rank_of(Game.tier, Game.trophies)}
		Game.cups[prize["tier"]] = int(Game.cups.get(prize["tier"], 0)) + 1
		Game.season_log.append(prize)
		# i trofei tornano a metà strada dall'inizio del grado
		var b := Ranked.base(Game.tier)
		Game.trophies = b + (Game.trophies - b) / 2
	Game.season = now
	Game.season_races = 0
	Game.save_game()
	return prize


## Un torneo corso in questa stagione (serve per avere il trofeo alla fine).
static func count_race() -> void:
	if Game.season != current_id():
		check()
	Game.season_races += 1


## Coppa del grado i, disegnata (per la bacheca).
static func draw_cup(ci: CanvasItem, c: Vector2, r: float, i: int, dim := false) -> void:
	var col := Ranked.color(i)
	if dim:
		col = Color(0.35, 0.38, 0.44)
	var dark := col.darkened(0.4)
	var light := col.lightened(0.35)
	# base e stelo
	ci.draw_rect(Rect2(c + Vector2(-0.55, 0.78) * r, Vector2(1.1, 0.22) * r), dark)
	ci.draw_rect(Rect2(c + Vector2(-0.38, 0.6) * r, Vector2(0.76, 0.2) * r), col.darkened(0.2))
	ci.draw_rect(Rect2(c + Vector2(-0.1, 0.2) * r, Vector2(0.2, 0.42) * r), col.darkened(0.1))
	# manici
	for s in [-1.0, 1.0]:
		ci.draw_arc(c + Vector2(s * 0.62, -0.42) * r, r * 0.26, -PI * 0.5 if s > 0 else PI * 0.5, PI * 0.5 if s > 0 else PI * 1.5, 12, dark, r * 0.12, true)
	# coppa
	var cup := PackedVector2Array([c + Vector2(-0.7, -0.8) * r, c + Vector2(0.7, -0.8) * r, c + Vector2(0.62, -0.25) * r,
		c + Vector2(0.38, 0.12) * r, c + Vector2(0, 0.25) * r, c + Vector2(-0.38, 0.12) * r, c + Vector2(-0.62, -0.25) * r])
	ci.draw_colored_polygon(cup, col)
	ci.draw_colored_polygon(PackedVector2Array([cup[0], c + Vector2(-0.38, -0.8) * r, c + Vector2(-0.3, 0.05) * r, cup[6]]), Color(light, 0.5))
	ci.draw_rect(Rect2(c + Vector2(-0.74, -0.9) * r, Vector2(1.48, 0.12) * r), col.lightened(0.15))
	if not dim:
		# stellina
		var sc := c + Vector2(0, -0.36) * r
		var pts := PackedVector2Array()
		for q in 10:
			var a := -PI * 0.5 + q * PI / 5.0
			pts.append(sc + Vector2(cos(a), sin(a)) * r * (0.2 if q % 2 == 0 else 0.09))
		ci.draw_colored_polygon(pts, Color(1, 1, 1, 0.9))
