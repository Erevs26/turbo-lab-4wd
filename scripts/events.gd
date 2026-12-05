extends RefCounted
## Eventi: gare con una regola speciale che cambia il modo di costruire la macchina.
## Ogni evento: id, nome, regola in breve, spiegazione, regole (es. weight_limit), pista
## ("random" = una delle piste aperte) e premio (si vince una volta sola, arrivando primo).

const Tracks = preload("res://scripts/tracks.gd")

const EVENTS := [
	{
		"id": "super_peso", "name": "SUPER PESO", "color": "8d5524", "icon": "weight",
		"rule": "Peso massimo 500 g (di solito 200 g)",
		"desc": "Per questo evento il regolamento cambia: la macchina può pesare fino a 500 grammi. Più pesa e più spinge gli altri negli urti, ma parte piano e frena lunga. Trova il giusto equilibrio!",
		"rules": {"weight_limit": 500.0}, "track": "random", "reward": 600,
	},
]


static func get_event(id: String) -> Dictionary:
	for e in EVENTS:
		if e["id"] == id:
			return e
	return {}


## Evento in corso (in Game.mode "event"), oppure vuoto.
static func current() -> Dictionary:
	if Game.mode != "event":
		return {}
	return get_event(str(Game.mode_data.get("event", "")))


## Entra nelle regole dell'evento (per prepararsi in garage o per correre).
static func enter(id: String) -> void:
	var e := get_event(id)
	Game.mode = "event"
	Game.mode_data = {"event": id}
	for k in e.get("rules", {}):
		Game.mode_data[k] = e["rules"][k]


## Parte la gara dell'evento.
static func start(id: String) -> void:
	enter(id)
	var e := get_event(id)
	Game.race_track = Tracks.pick(str(e.get("track", "random")))
	Game.go("res://scenes/race.tscn")


## Arrivo di una gara dell'evento: il premio speciale va a chi arriva primo, una volta sola.
static func record(place: int) -> String:
	var e := current()
	if e.is_empty():
		return ""
	if place != 1:
		return "Evento %s: arriva primo per vincere il premio!" % e["name"]
	if Game.events_won.has(e["id"]):
		return "Hai vinto di nuovo l'evento %s!" % e["name"]
	Game.events_won.append(e["id"])
	Game.add_credits(int(e["reward"]))
	Game.save_game()
	return "EVENTO %s VINTO! Premio speciale: +%d crediti" % [e["name"], int(e["reward"])]
