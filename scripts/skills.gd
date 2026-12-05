extends RefCounted
## Mosse speciali (tasto MOSSA in gara). Si sceglie la mossa prima della gara; ogni mossa
## parte dal livello 1 e si migliora fino al 5 pagando crediti.
## In gara la barra della mossa si riempie da sola; quando è piena la mossa si può usare.

const MAX_LV := 5
## Crediti per salire AL livello i (indice = livello di arrivo).
const UP_COST := [0, 0, 400, 1000, 2200, 4500]
## Posti mossa: per ora 1 (il secondo arriverà più avanti).
const SLOTS := 1

const ORDER := ["razzo", "argano", "partenza", "artiglio", "ali", "fantasma", "varco", "onda", "corto", "ricarica"]

## "lv" dice cosa migliora salendo di livello (testo per le schede).
const SKILLS := {
	"razzo": {"name": "Razzo", "col": "ff7a2f",
		"desc": "Spinta fortissima: la macchina vola sul rettilineo.",
		"lv": "Dura di più e spinge di più"},
	"argano": {"name": "Argano", "col": "ffd23f",
		"desc": "Spara un cavo alla macchina davanti e ti tiri vicino: lei ti traina e tu non consumi batteria.",
		"lv": "Cavo più lungo e traino più lungo"},
	"partenza": {"name": "Partenza lampo", "col": "fff27a",
		"desc": "Pronta al via e dopo ogni uscita di pista: accelerazione bruciante per qualche secondo.",
		"lv": "Più forte e più lunga"},
	"artiglio": {"name": "Artiglio", "col": "ff5a3c",
		"desc": "Le gomme si aggrappano: curve che andrebbero frenate prese a tutta.",
		"lv": "Dura di più e tiene curve più strette"},
	"ali": {"name": "Ali di vetro", "col": "9fe3ff",
		"desc": "Il prossimo salto va più lungo e il vento ti sposta meno.",
		"lv": "Salto ancora più lungo, atterraggio morbido"},
	"fantasma": {"name": "Fantasma", "col": "c9b8ff",
		"desc": "Diventi trasparente e passi attraverso le altre macchine.",
		"lv": "Dura di più"},
	"varco": {"name": "Varco sicuro", "col": "8a5cff",
		"desc": "Si apre un buco nero nel muro: scorri il dito e passi nell'altra corsia.",
		"lv": "Più passaggi e più tempo per usarli"},
	"onda": {"name": "Onda d'urto", "col": "5ce1ff",
		"desc": "Un'onda fa traballare e rallentare le macchine vicine.",
		"lv": "Arriva più lontano e colpisce più forte"},
	"corto": {"name": "Corto circuito", "col": "b6ff3a",
		"desc": "Un fulmine scarica la batteria degli avversari più vicini.",
		"lv": "Toglie più batteria e colpisce più macchine"},
	"ricarica": {"name": "Ricarica", "col": "ffd23f",
		"desc": "Batteria ricaricata e niente consumo per qualche secondo.",
		"lv": "Ricarica di più e dura di più"},
}


## Valori della mossa al livello L (1..5): durata, potenza e simili.
static func val(id: String, lv: int) -> Dictionary:
	var L := float(clampi(lv, 1, MAX_LV))
	match id:
		"razzo":
			return {"t": 1.8 + 0.4 * L, "k": 1.18 + 0.05 * L}
		"argano":
			return {"range": 120.0 + 40.0 * L, "t": 2.5 + 0.6 * L}
		"partenza":
			return {"t": 1.6 + 0.35 * L, "k": 1.8 + 0.3 * L, "window": 3.5}
		"artiglio":
			return {"t": 2.2 + 0.5 * L, "k": 1.45 + 0.3 * L}
		"ali":
			return {"t": 12.0, "g": 0.78 - 0.07 * L, "wind": 0.6 - 0.1 * L}
		"fantasma":
			return {"t": 1.8 + 0.6 * L}
		"varco":
			return {"t": 3.0 + 0.6 * L, "uses": 1 + int((L - 1.0) / 2.0)}
		"onda":
			return {"r": 90.0 + 25.0 * L, "wob": 0.28 + 0.07 * L, "slow": 0.92 - 0.02 * L}
		"corto":
			return {"r": 320.0 + 60.0 * L, "drain": 0.05 + 0.025 * L, "n": 1 + int((L - 1.0) / 2.0)}
		"ricarica":
			return {"t": 2.5 + 0.5 * L, "add": 0.12 + 0.04 * L}
	return {"t": 3.0}


static func name_of(id: String) -> String:
	return SKILLS.get(id, {"name": id})["name"]


static func color_of(id: String) -> Color:
	return Color(SKILLS.get(id, {"col": "ffd23f"})["col"])


## Testo breve con i numeri del livello (per le schede).
static func stats_text(id: String, lv: int) -> String:
	var v := val(id, lv)
	match id:
		"razzo":
			return "%.1f s · +%d%% velocità" % [v["t"], roundi((v["k"] - 1.0) * 100.0)]
		"argano":
			return "cavo %d · traino %.1f s" % [int(v["range"]), v["t"]]
		"partenza":
			return "%.1f s · spinta x%.1f" % [v["t"], v["k"]]
		"artiglio":
			return "%.1f s · curve x%.2f" % [v["t"], v["k"]]
		"ali":
			return "salto +%d%%" % roundi((1.0 / v["g"] - 1.0) * 100.0)
		"fantasma":
			return "%.1f s" % v["t"]
		"varco":
			return "%d passaggi · %.1f s" % [v["uses"], v["t"]]
		"onda":
			return "raggio %d · -%d%% velocità" % [int(v["r"]), roundi((1.0 - v["slow"]) * 100.0)]
		"corto":
			return "-%d%% batteria · %d macchine" % [roundi(v["drain"] * 100.0), v["n"]]
		"ricarica":
			return "+%d%% batteria · %.1f s" % [roundi(v["add"] * 100.0), v["t"]]
	return ""


# ---------------------------------------------------------------- dati del giocatore (Game.skills)

## Riempie i dati che mancano: {"lv": {id: livello}, "sel": [id, ...]}.
static func ensure(d) -> Dictionary:
	var out: Dictionary = d if typeof(d) == TYPE_DICTIONARY else {}
	var lv = out.get("lv", {})
	if typeof(lv) != TYPE_DICTIONARY:
		lv = {}
	for id in ORDER:
		lv[id] = clampi(int(lv.get(id, 1)), 1, MAX_LV)
	out["lv"] = lv
	var sel = out.get("sel", [])
	var clean := []
	if typeof(sel) == TYPE_ARRAY:
		for s in sel:
			if SKILLS.has(str(s)) and not clean.has(str(s)):
				clean.append(str(s))
	if clean.is_empty():
		clean = ["ricarica"]
	out["sel"] = clean.slice(0, slots())
	return out


static func slots() -> int:
	return SLOTS


static func lv(id: String) -> int:
	var g := _game()
	if g == null:
		return 1
	return int(g.skills["lv"].get(id, 1))


static func selected() -> String:
	var g := _game()
	if g == null:
		return "ricarica"
	return str(g.skills["sel"][0])


static func select(id: String) -> void:
	var g := _game()
	if g == null or not SKILLS.has(id):
		return
	g.skills["sel"] = [id]
	g.save_game()


static func next_cost(id: String) -> int:
	var l := lv(id)
	return 0 if l >= MAX_LV else UP_COST[l + 1]


## Migliora la mossa di un livello pagando crediti. "" se è andata, altrimenti il motivo.
static func upgrade(id: String) -> String:
	var g := _game()
	var l := lv(id)
	if l >= MAX_LV:
		return "Già al massimo"
	var c := next_cost(id)
	if g.credits < c:
		return "Crediti insufficienti"
	g.credits -= c
	g.skills["lv"][id] = l + 1
	g.save_game()
	return ""


## Il nodo Game (cercato a mano: nei test automatici senza scena il nome Game non esiste).
static func _game() -> Node:
	var ml := Engine.get_main_loop()
	if not ml is SceneTree:
		return null
	return (ml as SceneTree).root.get_node_or_null("Game")
