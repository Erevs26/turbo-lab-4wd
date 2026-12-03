extends RefCounted
## Spiegazioni semplici dei pezzi: pallini da 1 a 5 al posto dei numeri tecnici,
## confrontati con gli altri pezzi della stessa categoria.

const G = preload("res://scripts/game.gd")
const BL = preload("res://scripts/build_logic.gd")

const CHASSIS_R := {
	"ch_t1": [["Agilità", 5], ["Stabilità", 2], ["Leggerezza", 5]],
	"ch_t2": [["Agilità", 3], ["Stabilità", 3], ["Leggerezza", 4]],
	"ch_t3": [["Agilità", 2], ["Stabilità", 5], ["Leggerezza", 2]],
}


## [[nome, valore 1..5]]
static func ratings(p: Dictionary) -> Array:
	match p["cat"]:
		"telaio":
			return CHASSIS_R.get(p["id"], [])
		"motore":
			return [["Velocità", _rank(p, func(q): return float(q["kv"]) * float(q["vnom"]))],
				["Forza", _rank(p, func(q): return float(q["kt"]) * sqrt(float(q["vnom"]) / 3.0))],
				["Consumo", _rank(p, func(q): return float(q["ka"]) * float(q["vnom"]))]]
		"ingranaggi":
			return [["Spinta", _rank(p, func(q): return float(q["ratio"]))],
				["Velocità", _rank(p, func(q): return -float(q["ratio"]))]]
		"gomme":
			return [["Presa", _rank(p, func(q): return float(q["mu"]))],
				["Velocità", _rank(p, func(q): return float(q["dia"]))]]
		"rullini":
			return [["Curve", _rank(p, func(q): return float(q["grip"]))],
				["Stabilità", _rank(p, func(q): return float(q["stab"]))]]
		"batteria":
			return [["Durata", _rank(p, func(q): return float(q["mah"]))],
				["Forza", _rank(p, func(q): return float(q["imax"]))],
				["Leggerezza", _rank(p, func(q): return -float(q["weight"]))]]
		"interruttore":
			return [["Robustezza", _rank(p, func(q): return float(q["imax"]))]]
		"scheda":
			return [["Forza", _rank(p, func(q): return float(q["imax"]))],
				["Regge volt", _rank(p, func(q): return float(q["vmax"]))]]
		"chip":
			return [["Riflessi", _rank(p, func(q): return float(q["react"]))]]
		"smorzatore":
			return [["Stabilità", _rank(p, func(q): return float(q["stab"]))]]
		"freno":
			return [["Frenata", _rank(p, func(q): return float(q["power"]))],
				["Leggerezza", _rank(p, func(q): return -float(q["weight"]))]]
		"carrozzeria":
			return [["Velocità", _rank(p, func(q): return -float(q["cd"]))],
				["Curve", _rank(p, func(q): return float(q["df"]))],
				["Robustezza", _rank(p, func(q): return float(q["rob"]))]]
		"alettone":
			return [["Curve", _rank(p, func(q): return float(q["df"]))],
				["Velocità", _rank(p, func(q): return -float(q["cd"]))]]
	return []


## Etichetta breve e importante (es. i volt di motori e batterie).
static func tag(p: Dictionary) -> String:
	match p["cat"]:
		"motore":
			return "motore da %s V" % _n(float(p["vnom"]))
		"batteria":
			return "%s V" % _n(float(p["volt"]))
		"scheda":
			return "con uscita 5 V" if p["reg5"] else "senza uscita 5 V"
		"sensore":
			var b: Dictionary = p["bonus"]
			for k in b:
				return "+%d %s" % [int(b[k]), G.STAT_NAMES[k]]
		"chip":
			return "fino a %s V" % _n(float(p["vmax"]))
	return ""


static func dots(n: int) -> String:
	return "●".repeat(n) + "○".repeat(5 - n)


## Riga compatta per il pulsante del vassoio.
static func line(p: Dictionary) -> String:
	var parts := []
	for r in ratings(p):
		parts.append("%s %s" % [r[0], dots(r[1])])
	var tg := tag(p)
	if tg != "":
		parts.push_front(tg)
	return "  ".join(parts)


static func bbcode_ratings(p: Dictionary) -> String:
	var s := ""
	for r in ratings(p):
		s += "%s  [color=#ff8a1f]%s[/color]\n" % [r[0], dots(r[1])]
	return s


static func _rank(p: Dictionary, f: Callable) -> int:
	var lo := INF
	var hi := -INF
	for q in BL.parts_in(p["cat"]):
		var v: float = f.call(q)
		lo = minf(lo, v)
		hi = maxf(hi, v)
	if hi - lo < 0.0001:
		return 3
	return 1 + roundi((float(f.call(p)) - lo) / (hi - lo) * 4.0)


static func _n(x: float) -> String:
	if is_equal_approx(x, roundf(x)):
		return str(int(x))
	return ("%.1f" % x).replace(".", ",")
