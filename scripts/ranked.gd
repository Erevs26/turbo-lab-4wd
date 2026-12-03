extends RefCounted
## Torneo a gradi: ogni grado ha la sua classifica mondiale (per ora fatta di bot).
## Si sale di grado entrando nei primi N della classifica del proprio grado.
## I trofei sono unici e crescono di grado in grado: chi entra in un grado nuovo parte dal fondo.

const TIERS := [
	{"id": "legno", "name": "Legno", "col": "a0714f", "size": 1500, "promote": 800, "cut": 150},
	{"id": "bronzo", "name": "Bronzo", "col": "cd7f32", "size": 1200, "promote": 500, "cut": 220},
	{"id": "argento", "name": "Argento", "col": "c0c8d2", "size": 900, "promote": 300, "cut": 280},
	{"id": "oro", "name": "Oro", "col": "f4c430", "size": 600, "promote": 100, "cut": 340},
	{"id": "platino", "name": "Platino", "col": "4fd1c5", "size": 400, "promote": 100, "cut": 400},
	{"id": "diamante", "name": "Diamante", "col": "6ec6ff", "size": 300, "promote": 50, "cut": 460},
	{"id": "master", "name": "MASTER", "col": "b05cff", "size": 200, "promote": 30, "cut": 520},
	{"id": "pro", "name": "PRO", "col": "ff5252", "size": 100, "promote": 10, "cut": 580},
	{"id": "campione", "name": "CAMPIONE", "col": "ffd23f", "size": 10, "promote": 0, "cut": 0},
]

## Trofei per posizione d'arrivo in un torneo.
const DELTA := [25, 14, 4, -10]

const SYL_A := ["Ra", "Lu", "Ki", "Mo", "Te", "Zi", "Ga", "Vi", "Ro", "Ne", "Sa", "Fu", "Bri", "Do", "Pe", "Mar", "Ale", "Gio", "Fede", "Lo"]
const SYL_B := ["zo", "ca", "no", "ra", "li", "to", "do", "ma", "rio", "sa", "ri", "ne", "lo", "ti", "co", "ro"]
const TAGS := ["", "", "", "_4wd", "Turbo", "Max", "Racer", "Pro", "GT", "Zip", "Volt", "Gear"]

static var _boards := {}
static var _names := {}


static func tier(i: int) -> Dictionary:
	return TIERS[clampi(i, 0, TIERS.size() - 1)]


static func color(i: int) -> Color:
	return Color(tier(i)["col"])


## Trofei con cui si entra nel grado i.
static func base(i: int) -> int:
	var b := 0
	for k in clampi(i, 0, TIERS.size() - 1):
		b += int(TIERS[k]["cut"])
	return b


static func _hash(a: int, b: int) -> float:
	var h := (a * 73856093) ^ (b * 19349663)
	h = (h ^ (h >> 13)) * 1274126177
	return float(h & 0xffff) / 65535.0


static func _bot_name(i: int, r: int) -> String:
	var a := int(_hash(i * 7 + 1, r) * SYL_A.size()) % SYL_A.size()
	var b := int(_hash(i * 7 + 2, r) * SYL_B.size()) % SYL_B.size()
	var t := int(_hash(i * 7 + 3, r) * TAGS.size()) % TAGS.size()
	var n := int(_hash(i * 7 + 4, r) * 99)
	var s: String = SYL_A[a] + SYL_B[b]
	if TAGS[t] != "":
		s += ("" if str(TAGS[t]).begins_with("_") else " ") + TAGS[t]
	if _hash(i * 7 + 5, r) > 0.55:
		s += str(n)
	return s


## Classifica dei bot del grado i: [[nome, trofei], ...] dal primo all'ultimo.
static func board(i: int) -> Array:
	if _boards.has(i):
		return _boards[i]
	var t := tier(i)
	var size: int = t["size"]
	var b0 := base(i)
	var out := []
	if t["id"] == "campione":
		for r in size - 1:
			out.append([_bot_name(i, r), b0 + 260 - r * 22 + int(_hash(i, r) * 10)])
	else:
		var p := float(t["promote"]) / size
		var top := float(t["cut"]) / pow(1.0 - p, 1.6)
		for r in size - 1:
			var u := float(r) / size
			var tr := b0 + int(top * pow(1.0 - u, 1.6) + (_hash(i, r) - 0.5) * 6.0)
			out.append([_bot_name(i, r), maxi(b0, tr)])
	out.sort_custom(func(x, y): return x[1] > y[1])
	_boards[i] = out
	return out


## Posizione del giocatore nella classifica del suo grado (1 = primo).
static func rank_of(i: int, trophies: int) -> int:
	var bd := board(i)
	# ricerca binaria: quanti bot hanno più trofei
	var lo := 0
	var hi := bd.size()
	while lo < hi:
		var mid := (lo + hi) / 2
		if int(bd[mid][1]) > trophies:
			lo = mid + 1
		else:
			hi = mid
	return lo + 1


## Classifica con il giocatore dentro: [[nome, trofei, è_il_giocatore, posizione], ...]
static func rows(i: int, me: String, trophies: int) -> Array:
	var bd := board(i)
	var my := rank_of(i, trophies)
	var out := []
	var shown := {}
	var want := []
	for k in 10:
		want.append(k + 1)
	for k in range(my - 2, my + 3):
		want.append(k)
	for pos in want:
		if pos < 1 or pos > bd.size() + 1 or shown.has(pos):
			continue
		shown[pos] = true
		if pos == my:
			out.append([me, trophies, true, pos])
		else:
			var bi: int = pos - 1 if pos < my else pos - 2
			out.append([bd[bi][0], int(bd[bi][1]), false, pos])
	out.sort_custom(func(x, y): return x[3] < y[3])
	return out


static func name_taken(n: String) -> bool:
	if _names.is_empty():
		for i in TIERS.size():
			for row in board(i):
				_names[str(row[0]).to_lower()] = true
		for b in ["rocco", "mia", "teo", "mastro volt"]:
			_names[b] = true
	return _names.has(n.strip_edges().to_lower())


## Avversari del torneo: tre bot vicini in classifica.
static func opponents(i: int, trophies: int) -> Array:
	var bd := board(i)
	var my := rank_of(i, trophies)
	var out := []
	# vicini in classifica: due davanti e uno dietro, senza ripetere nessuno
	for p in [my - 3, my - 1, my + 1, my - 5, my + 3, my - 8]:
		var k := clampi(p, 0, bd.size() - 1)
		if not out.has(bd[k][0]):
			out.append(bd[k][0])
		if out.size() == 3:
			break
	return out


## Avversari più forti nei gradi alti: punti in più alle loro statistiche.
static func bot_bonus(i: int) -> float:
	return 2.0 + 4.0 * clampi(i, 0, TIERS.size() - 1)


## Applica il risultato di un torneo. Restituisce {delta, promoted, tier, rank}.
static func apply(place: int) -> Dictionary:
	var i: int = Game.tier
	var d: int = DELTA[clampi(place - 1, 0, DELTA.size() - 1)]
	var before: int = Game.trophies
	Game.trophies = maxi(base(i), Game.trophies + d)
	var promoted := false
	var t := tier(i)
	if i < TIERS.size() - 1 and rank_of(i, Game.trophies) <= int(t["promote"]):
		Game.tier = i + 1
		Game.trophies = maxi(Game.trophies, base(i + 1))
		promoted = true
	return {"delta": Game.trophies - before if not promoted else d, "promoted": promoted, "tier": Game.tier,
		"rank": rank_of(Game.tier, Game.trophies)}


## Emblema del grado: scudo colorato con stelle (più gradi = più punte).
static func draw_emblem(ci: CanvasItem, c: Vector2, r: float, i: int, glow := 0.0) -> void:
	var col := color(i)
	var dark := col.darkened(0.45)
	if glow > 0.0:
		for k in 4:
			ci.draw_circle(c, r * (1.25 + k * 0.12), Color(col, 0.07 * glow))
	var shield := PackedVector2Array([c + Vector2(-0.82, -0.78) * r, c + Vector2(0, -1.0) * r, c + Vector2(0.82, -0.78) * r,
		c + Vector2(0.78, 0.1) * r, c + Vector2(0, 1.0) * r, c + Vector2(-0.78, 0.1) * r])
	var sh := PackedVector2Array()
	for p in shield:
		sh.append(p + Vector2(0, r * 0.08))
	ci.draw_colored_polygon(sh, Color(0, 0, 0, 0.35))
	ci.draw_colored_polygon(shield, dark)
	var inner := PackedVector2Array()
	for p in shield:
		inner.append(c + (p - c) * 0.8)
	ci.draw_colored_polygon(inner, col)
	ci.draw_colored_polygon(PackedVector2Array([inner[0], inner[1], inner[1] + Vector2(0, r * 0.9), inner[5]]), Color(1, 1, 1, 0.18))
	# ali per MASTER, PRO e CAMPIONE
	if i >= 6:
		for s in [-1.0, 1.0]:
			for k in 3:
				var a := c + Vector2(s * r * (0.85 + k * 0.16), -r * (0.5 - k * 0.22))
				ci.draw_line(a, a + Vector2(s * r * 0.35, -r * 0.2), col.lightened(0.2), r * 0.1, true)
	# corona per il CAMPIONE
	if i == TIERS.size() - 1:
		var cr := PackedVector2Array([c + Vector2(-0.5, -1.0) * r, c + Vector2(-0.5, -1.4) * r, c + Vector2(-0.25, -1.15) * r,
			c + Vector2(0, -1.5) * r, c + Vector2(0.25, -1.15) * r, c + Vector2(0.5, -1.4) * r, c + Vector2(0.5, -1.0) * r])
		ci.draw_colored_polygon(cr, Color("ffd23f"))
	# stelle: una per grado dentro la sua fascia (1..3)
	var n := (i % 3) + 1
	for k in n:
		var sc := c + Vector2((k - (n - 1) * 0.5) * r * 0.42, -r * 0.05)
		var pts := PackedVector2Array()
		for q in 10:
			var a := -PI * 0.5 + q * PI / 5.0
			pts.append(sc + Vector2(cos(a), sin(a)) * r * (0.2 if q % 2 == 0 else 0.09))
		ci.draw_colored_polygon(pts, Color.WHITE if i < 6 else Color("fff6d0"))
