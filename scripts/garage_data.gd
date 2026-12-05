extends RefCounted
## L'officina del giocatore: livelli delle postazioni, lavori di miglioria a tempo, boost,
## arredi, skin del garage, insegna sul muro, posti auto e ricambi comprati al PC.
## Tutto sta in Game.garage (salvato con il resto) e si legge con le funzioni qui sotto.

const BL = preload("res://scripts/build_logic.gd")
const Catalog = preload("res://scripts/catalog.gd")

const MAX_LV := 5
## Postazioni migliorabili. Nessuna può superare il livello del capannone.
const STATIONS := {
	"struttura": {"name": "Capannone", "desc": "Pareti, pavimento e luci: decide fin dove arrivano le altre postazioni"},
	"ponte": {"name": "Ponte sollevatore", "desc": "Dove si ferma la macchina in uso"},
	"banco": {"name": "Banco componenti", "desc": "Più è alto il livello, più ricambi trovi nel catalogo"},
	"gommista": {"name": "Gommista", "desc": "Sblocca nel catalogo le mescole più spinte"},
	"vernice": {"name": "Cabina di verniciatura", "desc": "Colori, finiture e adesivi: Lv 2 più colori, Lv 3 metallizzato, Lv 4 opaco e perlato, Lv 5 cromato, colori speciali e colore libero"},
}
const ORDER := ["struttura", "ponte", "banco", "gommista", "vernice"]
## Costo e durata per arrivare al livello i (indice = livello di arrivo).
const UP_COST := [0, 0, 300, 900, 2500, 6000]
const UP_TIME := [0, 0, 120, 900, 3600, 14400]
const LV_NAMES := ["", "Da sistemare", "In ordine", "Moderna", "Hi-tech", "Futuristica"]
## Boost: secondi tolti al lavoro in corso. Per ora si prendono gratis al Negozio.
const BOOSTS := [[60, "1 min"], [300, "5 min"], [600, "10 min"], [1800, "30 min"], [3600, "1 ora"], [10800, "3 ore"]]

## Sblocchi
const PAINT_CHAPTER := 1     # capitoli della Storia finiti per aprire la cabina di verniciatura
## Bombolette della cabina di verniciatura: [colore, livello della cabina che serve, nome].
const PAINT_SPRAYS := [
	["ff8a1f", 1, "Arancio"], ["ffd23f", 1, "Giallo"], ["e53935", 1, "Rosso"], ["1e88e5", 1, "Blu"],
	["2ecc71", 1, "Verde"], ["f5f5f5", 1, "Bianco"], ["263238", 1, "Nero"], ["9e9e9e", 1, "Grigio"],
	["c2185b", 2, "Fucsia"], ["8e44ad", 2, "Viola"], ["3949ab", 2, "Indaco"], ["00acc1", 2, "Turchese"],
	["558b2f", 2, "Verde bosco"], ["6d4c41", 2, "Marrone"], ["ff7043", 2, "Corallo"], ["b2ff59", 2, "Lime"],
	["ff2bd6", 5, "Rosa neon"], ["39ff14", 5, "Verde fluo"], ["d4af37", 5, "Oro"], ["c9ccd1", 5, "Argento"],
	["8b0012", 5, "Rosso rubino"], ["0b1f4d", 5, "Blu notte"],
]
## Livello della cabina di verniciatura che serve per ogni finitura (Perlato e Cromato si comprano anche al Negozio).
const FINISH_LV := {"lucido": 1, "metal": 3, "opaco": 4, "perla": 4, "cromo": 5}
## Colore libero (qualsiasi tinta) dalla cabina a questo livello.
const PAINT_PICKER_LV := 5
const SLOT2_CHAPTER := 1     # ... e il secondo posto auto
const SLOT3_TIER := 1        # grado del Torneo (1 = Bronzo) per il terzo posto, che resta per sempre
const SLOT4_PRICE := 5000    # il quarto posto si compra

## Skin del garage: colori di pareti e pavimento. "price" si compra, "story" capitoli finiti, "stat" un traguardo.
const SKINS := {
	"base": {"name": "Officina classica", "desc": "Cemento, arancione e grigio", "wall": Color("d6d4cc"), "band": Color("f27314"),
		"base": Color("474c54"), "floor": Color("595c60"), "floor2": Color("74777a"), "light": Color("f2f6ff")},
	"pista": {"name": "Box di gara", "desc": "Rosso corsa e scacchi bianchi e neri", "story": 3, "wall": Color("f2f2f2"), "band": Color("e53935"),
		"base": Color("1d1d1f"), "floor": Color("4a4d52"), "floor2": Color("5c6066"), "light": Color("fff4ea"), "checker": true},
	"carbonio": {"name": "Carbonio", "desc": "Fibra di carbonio e giallo", "stat": ["win", 10, "Vinci 10 gare"], "wall": Color("2b2e33"),
		"band": Color("ffd23f"), "base": Color("151618"), "floor": Color("2a2c30"), "floor2": Color("3a3d42"), "light": Color("f8f6ee")},
	"notte": {"name": "Neon notturno", "desc": "Viola scuro e strisce al neon", "price": 1500, "wall": Color("2a2140"), "band": Color("ff3df0"),
		"base": Color("15101f"), "floor": Color("221c30"), "floor2": Color("332a48"), "light": Color("d9c8ff"), "neon": true},
	"artico": {"name": "Laboratorio artico", "desc": "Bianco ghiaccio e azzurro", "price": 2500, "wall": Color("eef4fa"), "band": Color("29b6f6"),
		"base": Color("9fb4c8"), "floor": Color("c9d6e2"), "floor2": Color("dfe8f0"), "light": Color("eaf6ff")},
	"campione": {"name": "Oro del campione", "desc": "Per chi ha finito la Storia", "story": 5, "wall": Color("1c1a16"), "band": Color("f4c430"),
		"base": Color("0f0e0b"), "floor": Color("2b2720"), "floor2": Color("3d372c"), "light": Color("fff0c8")},
}
const SKIN_ORDER := ["base", "pista", "carbonio", "notte", "artico", "campione"]

## Arredi: si comprano quando il capannone ha il livello giusto.
const DECOR := [
	{"id": "pianta", "name": "Pianta in vaso", "lv": 1, "price": 150, "desc": "Un po' di verde vicino al portone", "col": "4caf50"},
	{"id": "caffe", "name": "Macchina del caffè", "lv": 2, "price": 300, "desc": "Per le notti in officina", "col": "8d6e63"},
	{"id": "divano", "name": "Divanetto", "lv": 2, "price": 450, "desc": "Si aspetta la fine dei lavori comodi", "col": "e53935"},
	{"id": "trofei", "name": "Bacheca dei trofei", "lv": 3, "price": 800, "desc": "Coppe in fila sul muro di fondo", "col": "f4c430"},
	{"id": "neon", "name": "Insegna al neon", "lv": 3, "price": 700, "desc": "La tua insegna si accende di luce", "col": "ff3df0"},
	{"id": "arcade", "name": "Cabinato arcade", "lv": 4, "price": 1500, "desc": "Un videogioco anni '80 tutto per te", "col": "7e57c2"},
	{"id": "robot", "name": "Braccio robotico", "lv": 4, "price": 2000, "desc": "Lavora da solo vicino agli scaffali", "col": "ff8a1f"},
	{"id": "ologramma", "name": "Tavolo olografico", "lv": 5, "price": 4000, "desc": "La pista gira in 3D sopra il tavolo", "col": "00e5ff"},
	{"id": "drone", "name": "Drone di servizio", "lv": 5, "price": 3500, "desc": "Vola sopra il ponte e fa luce", "col": "b0bec5"},
]


static func now() -> int:
	return int(Time.get_unix_time_from_system())


## Riempie i dati che mancano (primo avvio o salvataggio vecchio).
static func ensure(g: Dictionary) -> Dictionary:
	var lv = g.get("lv", {})
	if typeof(lv) != TYPE_DICTIONARY:
		lv = {}
	for id in ORDER:
		lv[id] = clampi(int(lv.get(id, 1)), 1, MAX_LV)
	g["lv"] = lv
	if typeof(g.get("job")) != TYPE_DICTIONARY:
		g["job"] = {}
	var bo = g.get("boosts", {})
	if typeof(bo) != TYPE_DICTIONARY:
		bo = {}
	for b in BOOSTS:
		bo[str(b[0])] = maxi(0, int(bo.get(str(b[0]), 0)))
	g["boosts"] = bo
	for k in ["parts", "decor", "skins"]:
		if typeof(g.get(k)) != TYPE_ARRAY:
			g[k] = []
	if not g["skins"].has("base"):
		g["skins"].append("base")
	g["skin"] = str(g.get("skin", "base")) if SKINS.has(str(g.get("skin", "base"))) else "base"
	g["sign"] = str(g.get("sign", ""))
	g["slot3"] = bool(g.get("slot3", false))
	g["slot4"] = bool(g.get("slot4", false))
	if typeof(g.get("grand")) != TYPE_ARRAY:
		g["grand"] = []
	return g


static func G() -> Dictionary:
	return _game().garage


static func lv(id: String) -> int:
	return int(G()["lv"].get(id, 1))


static func max_lv(id: String) -> int:
	return MAX_LV if id == "struttura" else lv("struttura")


# ---------------------------------------------------------------- lavori a tempo

static func job() -> Dictionary:
	return G()["job"]


static func busy(id := "") -> bool:
	var j := job()
	return not j.is_empty() and (id == "" or str(j.get("id", "")) == id)


static func time_left() -> int:
	var j := job()
	if j.is_empty():
		return 0
	return maxi(0, int(j["end"]) - now())


static func job_progress() -> float:
	var j := job()
	if j.is_empty():
		return 0.0
	var dur := maxf(1.0, float(j.get("dur", 1)))
	return clampf(1.0 - time_left() / dur, 0.0, 1.0)


## "" se si può migliorare, altrimenti il motivo.
static func can_upgrade(id: String) -> String:
	var l := lv(id)
	if l >= MAX_LV:
		return "Livello massimo"
	if l >= max_lv(id):
		return "Prima migliora il Capannone"
	if busy():
		return "Il cantiere è già occupato"
	if _game().credits < UP_COST[l + 1]:
		return "Crediti insufficienti"
	return ""


static func start_upgrade(id: String) -> String:
	var why := can_upgrade(id)
	if why != "":
		return why
	var to := lv(id) + 1
	_game().credits -= UP_COST[to]
	G()["job"] = {"id": id, "to": to, "end": now() + UP_TIME[to], "dur": UP_TIME[to]}
	_game().save_game()
	notify_sync()
	return ""


## Chiude il lavoro se il tempo è finito: restituisce l'id della postazione migliorata, o "".
static func tick() -> String:
	var j := job()
	if j.is_empty() or time_left() > 0:
		return ""
	var id := str(j["id"])
	G()["lv"][id] = clampi(int(j.get("to", lv(id) + 1)), 1, MAX_LV)
	G()["job"] = {}
	_game().save_game()
	notify_sync()
	return id


static func boosts(sec: int) -> int:
	return int(G()["boosts"].get(str(sec), 0))


static func add_boost(sec: int, n := 1) -> void:
	G()["boosts"][str(sec)] = boosts(sec) + n
	_game().save_game()


## Usa un boost sul lavoro in corso.
static func use_boost(sec: int) -> bool:
	if not busy() or boosts(sec) <= 0:
		return false
	G()["boosts"][str(sec)] = boosts(sec) - 1
	G()["job"]["end"] = int(G()["job"]["end"]) - sec
	_game().save_game()
	notify_sync()
	return true


## Notifica sul telefono a fine lavori (solo Android, solo se il giocatore le ha accese).
## Usa il plugin TurboNotify (addons/turbo_notify): senza plugin non fa nulla.
const NOTIFY_ID := 1

static func notifier() -> Object:
	return Engine.get_singleton("TurboNotify") if Engine.has_singleton("TurboNotify") else null


## Rimette la notifica all'ora giusta: da chiamare ogni volta che il lavoro cambia.
static func notify_sync() -> void:
	var n := notifier()
	if n == null:
		return
	n.call("cancel", NOTIFY_ID)
	var left := time_left()
	if not _game().notify_on or not busy() or left <= 0:
		return
	var j := job()
	var st: String = STATIONS[str(j["id"])]["name"]
	n.call("schedule", NOTIFY_ID, "Lavori finiti!",
		"%s è al livello %d (%s). Vieni a vederlo in officina." % [st, int(j["to"]), LV_NAMES[int(j["to"])]], left)


static func fmt_time(s: int) -> String:
	s = maxi(0, s)
	if s >= 3600:
		return "%d h %02d min" % [s / 3600, (s % 3600) / 60]
	if s >= 60:
		return "%d min %02d s" % [s / 60, s % 60]
	return "%d s" % s


# ---------------------------------------------------------------- sblocchi

static func paint_open() -> bool:
	return _game().story_done >= PAINT_CHAPTER


static func slot_open(i: int) -> bool:
	if G()["grand"].has(i):
		return true
	match i:
		0:
			return true
		1:
			return _game().story_done >= SLOT2_CHAPTER
		2:
			if _game().tier >= SLOT3_TIER and not G()["slot3"]:
				G()["slot3"] = true
			return G()["slot3"]
		3:
			return G()["slot4"]
	return false


static func slot_lock_text(i: int) -> String:
	match i:
		1:
			return "Si sblocca finendo il capitolo %d della Storia" % SLOT2_CHAPTER
		2:
			return "Si sblocca salendo a Bronzo nel Torneo (e resta tuo per sempre)"
		3:
			return "Si compra al PC dell'officina"
	return ""


static func buy_slot4() -> String:
	if G()["slot4"]:
		return "Ce l'hai già"
	if _game().credits < SLOT4_PRICE:
		return "Crediti insufficienti"
	_game().credits -= SLOT4_PRICE
	G()["slot4"] = true
	_game().save_game()
	return ""


# ---------------------------------------------------------------- ricambi

## Posizione del pezzo nella sua categoria: il primo di ogni categoria si ha già.
static func part_index(id: String) -> int:
	var p := BL.part(id)
	if p.is_empty():
		return 0
	var list := BL.parts_in(str(p["cat"]))
	for i in list.size():
		if list[i]["id"] == id:
			return i
	return 0


static func part_price(id: String) -> int:
	var i := part_index(id)
	return 0 if i == 0 else 100 + i * 120 + i * i * 40


## Postazione e livello che servono per trovarlo nel catalogo.
static func part_req(id: String) -> Array:
	var p := BL.part(id)
	var st := "gommista" if not p.is_empty() and p["cat"] == "gomme" else "banco"
	return [st, clampi(1 + part_index(id) / 2, 1, MAX_LV)]


static func owns_part(id: String) -> bool:
	return part_index(id) == 0 or G()["parts"].has(id)


static func buy_part(id: String) -> String:
	if owns_part(id):
		return "Ce l'hai già"
	var rq := part_req(id)
	if lv(rq[0]) < int(rq[1]):
		return "Serve %s al livello %d" % [STATIONS[rq[0]]["name"], rq[1]]
	if _game().credits < part_price(id):
		return "Crediti insufficienti"
	_game().credits -= part_price(id)
	G()["parts"].append(id)
	_game().save_game()
	return ""


## I pezzi già montati sulle macchine (salvataggi di prima del catalogo) restano del giocatore,
## e così i posti auto dove c'è già una macchina.
static func grant_mounted(slots: Array) -> void:
	for i in slots.size():
		if not BL.chassis(slots[i]["build"]).is_empty() and not slot_open(i):
			G()["grand"].append(i)
	for s in slots:
		var b: Dictionary = s.get("build", {})
		for m in b.get("mounts", {}):
			var id := str(b["mounts"][m])
			if not owns_part(id):
				G()["parts"].append(id)


# ---------------------------------------------------------------- arredi e skin

static func decor_def(id: String) -> Dictionary:
	for d in DECOR:
		if d["id"] == id:
			return d
	return {}


static func has_decor(id: String) -> bool:
	return G()["decor"].has(id)


static func buy_decor(id: String) -> String:
	var d := decor_def(id)
	if d.is_empty():
		return "Oggetto sconosciuto"
	if has_decor(id):
		return "Ce l'hai già"
	if lv("struttura") < int(d["lv"]):
		return "Serve il Capannone al livello %d" % d["lv"]
	if _game().credits < int(d["price"]):
		return "Crediti insufficienti"
	_game().credits -= int(d["price"])
	G()["decor"].append(id)
	_game().save_game()
	return ""


## "" se la skin è sbloccata (o comprabile), altrimenti come si sblocca.
static func skin_lock(id: String) -> String:
	var s: Dictionary = SKINS[id]
	if G()["skins"].has(id) or s.has("price"):
		return ""
	if s.has("story"):
		return "" if _game().story_done >= int(s["story"]) else ("Finisci la Storia" if int(s["story"]) >= 5 else "Finisci il capitolo %d della Storia" % s["story"])
	if s.has("stat"):
		var st: Array = s["stat"]
		return "" if int(_game().stats.get(st[0], 0)) >= int(st[1]) else str(st[2])
	return ""


static func owns_skin(id: String) -> bool:
	if G()["skins"].has(id):
		return true
	var s: Dictionary = SKINS[id]
	if not s.has("price") and skin_lock(id) == "":
		G()["skins"].append(id)
		return true
	return false


## Compra (se serve) e mette la skin. "" se è andata.
static func pick_skin(id: String) -> String:
	if not owns_skin(id):
		var s: Dictionary = SKINS[id]
		if not s.has("price"):
			return skin_lock(id)
		if _game().credits < int(s["price"]):
			return "Crediti insufficienti"
		_game().credits -= int(s["price"])
		G()["skins"].append(id)
	G()["skin"] = id
	_game().save_game()
	return ""


## Aspetto del garage per garage_props.build.
static func look() -> Dictionary:
	var j := job()
	var slots := []
	for i in _game().SLOT_COUNT:
		slots.append(slot_open(i))
	return {"lv": G()["lv"].duplicate(), "skin": G()["skin"], "decor": G()["decor"].duplicate(),
		"sign": G()["sign"], "slots": slots, "work": str(j.get("id", "")), "paint_open": paint_open(),
		"pc": _game().tut_step != "garage"}


# ---------------------------------------------------------------- stato della macchina

## "ok" pronta, "warn" pronta ma qualcosa non convince (peso vicino al limite, avvisi del circuito),
## "bad" non può correre, "empty" posto vuoto.
static func car_status(b: Dictionary) -> String:
	if BL.chassis(b).is_empty():
		return "empty"
	var r := BL.ready_info(b)
	if not r["ready"]:
		return "bad"
	var w := float(r["info"].get("weight", 0.0))
	if w > BL.weight_limit() * 0.92 or not (r["circuit"].get("warnings", []) as Array).is_empty():
		return "warn"
	return "ok"


static func status_text(b: Dictionary) -> String:
	match car_status(b):
		"ok":
			return "Pronta per la gara"
		"warn":
			var r := BL.ready_info(b)
			if float(r["info"].get("weight", 0.0)) > BL.weight_limit() * 0.92:
				return "Pronta, ma il peso è vicino al massimo (%d g)" % int(BL.weight_limit())
			return "Pronta, ma qualcosa non convince: controlla al banco"
		"bad":
			return "Non può scendere in pista: da completare"
	return "Posto vuoto"


## Colori che si possono usare con il livello attuale della cabina di verniciatura.
static func paint_colors_open() -> Array:
	var out := []
	for d in PAINT_SPRAYS:
		if int(d[1]) <= lv("vernice"):
			out.append(Color(d[0]))
	return out


## Il nodo Game (cercato a mano: nei test automatici senza scena il nome Game non esiste).
static func _game() -> Node:
	return (Engine.get_main_loop() as SceneTree).root.get_node("Game")
