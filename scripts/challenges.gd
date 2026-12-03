extends RefCounted
## Sfide giornaliere e settimanali e obiettivi (achievement): danno crediti quando si riscuotono.
## Contano gli eventi delle gare: "race", "win", "podium", "ranked", "story", "friendly".

const DAILY_POOL := [
	{"id": "d_race3", "ev": "race", "n": 3, "text": "Corri 3 gare", "reward": 60},
	{"id": "d_win1", "ev": "win", "n": 1, "text": "Vinci una gara", "reward": 80},
	{"id": "d_pod2", "ev": "podium", "n": 2, "text": "Arriva sul podio 2 volte", "reward": 70},
	{"id": "d_rank1", "ev": "ranked", "n": 1, "text": "Partecipa a un torneo", "reward": 70},
	{"id": "d_story1", "ev": "story", "n": 1, "text": "Corri un capitolo della Storia", "reward": 50},
	{"id": "d_race5", "ev": "race", "n": 5, "text": "Corri 5 gare", "reward": 90},
]
const WEEKLY_POOL := [
	{"id": "w_race15", "ev": "race", "n": 15, "text": "Corri 15 gare", "reward": 300},
	{"id": "w_win5", "ev": "win", "n": 5, "text": "Vinci 5 gare", "reward": 400},
	{"id": "w_pod8", "ev": "podium", "n": 8, "text": "Arriva sul podio 8 volte", "reward": 350},
	{"id": "w_rank5", "ev": "ranked", "n": 5, "text": "Partecipa a 5 tornei", "reward": 400},
	{"id": "w_friend5", "ev": "friendly", "n": 5, "text": "Corri 5 partite amichevoli", "reward": 250},
]
## Obiettivi: "stat" conta dalle statistiche totali, "level" e "tier" dal profilo.
const ACHIEVEMENTS := [
	{"id": "a_first", "stat": "race", "n": 1, "text": "Prima gara", "reward": 50},
	{"id": "a_win1", "stat": "win", "n": 1, "text": "Prima vittoria", "reward": 100},
	{"id": "a_win10", "stat": "win", "n": 10, "text": "10 vittorie", "reward": 300},
	{"id": "a_win50", "stat": "win", "n": 50, "text": "50 vittorie", "reward": 1000},
	{"id": "a_race50", "stat": "race", "n": 50, "text": "50 gare corse", "reward": 500},
	{"id": "a_story", "stat": "story_done", "n": 5, "text": "Finisci la Storia", "reward": 600},
	{"id": "a_lv5", "stat": "level", "n": 5, "text": "Raggiungi il livello 5", "reward": 200},
	{"id": "a_lv10", "stat": "level", "n": 10, "text": "Raggiungi il livello 10", "reward": 400},
	{"id": "a_lv20", "stat": "level", "n": 20, "text": "Raggiungi il livello 20", "reward": 1000},
	{"id": "a_bronzo", "stat": "tier", "n": 1, "text": "Sali a Bronzo", "reward": 200},
	{"id": "a_argento", "stat": "tier", "n": 2, "text": "Sali ad Argento", "reward": 300},
	{"id": "a_oro", "stat": "tier", "n": 3, "text": "Sali a Oro", "reward": 500},
	{"id": "a_platino", "stat": "tier", "n": 4, "text": "Sali a Platino", "reward": 700},
	{"id": "a_diamante", "stat": "tier", "n": 5, "text": "Sali a Diamante", "reward": 900},
	{"id": "a_master", "stat": "tier", "n": 6, "text": "Diventa MASTER", "reward": 1200},
	{"id": "a_pro", "stat": "tier", "n": 7, "text": "Diventa PRO", "reward": 1500},
	{"id": "a_campione", "stat": "tier", "n": 8, "text": "CAMPIONE: tra i primi 10 al mondo", "reward": 3000},
]


## Ora locale in secondi: le sfide cambiano a mezzanotte del telefono, non a quella di Greenwich.
static func now_local() -> float:
	return Time.get_unix_time_from_system() + int(Time.get_time_zone_from_system().get("bias", 0)) * 60.0


static func day_key() -> int:
	return int(now_local() / 86400.0)


static func week_key() -> int:
	# settimane da lunedì (1/1/1970 era giovedì)
	return int((day_key() + 3) / 7.0)


static func _pick(pool: Array, key: int, n: int) -> Array:
	var idx := []
	for i in pool.size():
		idx.append(i)
	var rng := RandomNumberGenerator.new()
	rng.seed = key * 7919 + pool.size()
	for i in range(idx.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = idx[i]
		idx[i] = idx[j]
		idx[j] = tmp
	var out := []
	for i in mini(n, idx.size()):
		out.append(pool[idx[i]])
	return out


## Rinnova i contatori se è cambiato il giorno o la settimana.
static func refresh() -> void:
	var dk := day_key()
	if int(_game().daily.get("key", -1)) != dk:
		_game().daily = {"key": dk, "prog": {}, "claimed": []}
	var wk := week_key()
	if int(_game().weekly.get("key", -1)) != wk:
		_game().weekly = {"key": wk, "prog": {}, "claimed": []}


static func daily_list() -> Array:
	refresh()
	return _pick(DAILY_POOL, int(_game().daily["key"]), 3)


static func weekly_list() -> Array:
	refresh()
	return _pick(WEEKLY_POOL, int(_game().weekly["key"]), 3)


## Un evento di gara: fa avanzare sfide e statistiche.
static func count(ev: String, n := 1) -> void:
	refresh()
	_game().stats[ev] = int(_game().stats.get(ev, 0)) + n
	for box in [_game().daily, _game().weekly]:
		var prog: Dictionary = box["prog"]
		prog[ev] = int(prog.get(ev, 0)) + n


## [fatto, totale, riscosso] di una sfida o di un obiettivo.
static func state(c: Dictionary, weekly := false) -> Array:
	if c.has("ev"):
		var box: Dictionary = _game().weekly if weekly else _game().daily
		var have := int((box["prog"] as Dictionary).get(c["ev"], 0))
		return [mini(have, int(c["n"])), int(c["n"]), (box["claimed"] as Array).has(c["id"])]
	var v := 0
	match str(c["stat"]):
		"level":
			v = _game().level_num()
		"tier":
			v = _game().tier
		"story_done":
			v = _game().story_done
		_:
			v = int(_game().stats.get(c["stat"], 0))
	return [mini(v, int(c["n"])), int(c["n"]), _game().ach_claimed.has(c["id"])]


## Riscuote i crediti di una sfida completata. Restituisce i crediti dati (0 se non si può).
static func claim(c: Dictionary, weekly := false) -> int:
	var st := state(c, weekly)
	if st[2] or st[0] < st[1]:
		return 0
	if c.has("ev"):
		var box: Dictionary = _game().weekly if weekly else _game().daily
		(box["claimed"] as Array).append(c["id"])
	else:
		_game().ach_claimed.append(c["id"])
	_game().add_credits(int(c["reward"]))
	return int(c["reward"])


## Quante ricompense sono pronte da riscuotere (per il pallino sul negozio).
static func ready_count() -> int:
	var n := 0
	for c in daily_list():
		var s := state(c, false)
		if s[0] >= s[1] and not s[2]:
			n += 1
	for c in weekly_list():
		var s := state(c, true)
		if s[0] >= s[1] and not s[2]:
			n += 1
	for c in ACHIEVEMENTS:
		var s := state(c)
		if s[0] >= s[1] and not s[2]:
			n += 1
	return n


## Il nodo Game (cercato a mano: nei test automatici senza scena il nome Game non esiste).
static func _game() -> Node:
	return (Engine.get_main_loop() as SceneTree).root.get_node("Game")
