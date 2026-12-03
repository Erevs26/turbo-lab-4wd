extends RefCounted
## Modalità di gioco: Storia (capitoli in fila) e Torneo (coppe di 3 gare a punti).

const STORY := [
	{"title": "Il primo giro", "track": "prato", "need": 3,
		"text": "Mastro Volt ti porta al circuito del paese. Fatti notare: arriva tra i primi 3!"},
	{"title": "Sabbia e velocità", "track": "deserto", "need": 3,
		"text": "Nel canyon le curve sono larghe: serve una macchina che spinga. Sali sul podio."},
	{"title": "Il passo gelato", "track": "neve", "need": 2,
		"text": "Tornanti stretti e neve: Mia è fortissima qui. Arriva almeno secondo."},
	{"title": "Le luci della città", "track": "notte", "need": 2,
		"text": "Gara di notte tra i palazzi: due salti e rettilinei lunghi. Almeno secondo!"},
	{"title": "La finale al tramonto", "track": "spiaggia", "need": 1,
		"text": "L'ultima sfida sul lungomare. Solo la vittoria ti fa campione!"},
]

const CUPS := [
	{"id": "bronzo", "name": "Coppa Bronzo", "color": "c98a4b", "tracks": ["prato", "deserto", "spiaggia"], "reward": 400},
	{"id": "argento", "name": "Coppa Argento", "color": "b8c4d0", "tracks": ["neve", "notte", "deserto"], "reward": 700},
	{"id": "oro", "name": "Coppa Oro", "color": "f4c430", "tracks": ["notte", "neve", "spiaggia"], "reward": 1200},
]

const POINTS := [10, 6, 4, 2]


static func cup_def(id: String) -> Dictionary:
	for c in CUPS:
		if c["id"] == id:
			return c
	return CUPS[0]


## Avvia una gara della Storia.
static func start_story(chapter: int) -> void:
	Game.mode = "story"
	Game.mode_data = {"chapter": chapter}
	Game.race_track = STORY[chapter]["track"]


## Avvia una coppa dalla prima gara.
static func start_cup(id: String) -> void:
	Game.mode = "cup"
	Game.mode_data = {"cup": id, "race": 0, "points": {}}
	Game.race_track = cup_def(id)["tracks"][0]


static func next_cup_race() -> void:
	var d: Dictionary = Game.mode_data
	Game.race_track = cup_def(d["cup"])["tracks"][int(d["race"])]


static func cup_over() -> bool:
	return Game.mode == "cup" and int(Game.mode_data.get("race", 0)) >= 3


## Classifica della coppa: [[nome, punti], ...] dal primo all'ultimo.
static func cup_standings() -> Array:
	var pts: Dictionary = Game.mode_data.get("points", {})
	var out := []
	for k in pts:
		out.append([k, int(pts[k])])
	out.sort_custom(func(a, b): return a[1] > b[1])
	return out


## Avvia un torneo a gradi sulla pista estratta dalla ruota.
static func start_ranked(track: String, opponents: Array, bonus: float) -> void:
	Game.mode = "ranked"
	Game.mode_data = {"opponents": opponents, "bot_bonus": bonus}
	Game.race_track = track


## Registra l'arrivo di una gara. names = nomi in ordine d'arrivo. Restituisce un messaggio.
static func record(names: Array, player_place: int) -> String:
	match Game.mode:
		"story":
			var ch := int(Game.mode_data.get("chapter", 0))
			var need := int(STORY[ch]["need"])
			if player_place <= need:
				if Game.story_done < ch + 1:
					Game.story_done = ch + 1
					Game.save_game()
				if ch + 1 >= STORY.size():
					return "SEI IL CAMPIONE! Hai finito la Storia."
				return "Capitolo superato! Si apre: %s" % STORY[ch + 1]["title"]
			return "Serviva arrivare entro il %d° posto. Riprova!" % need
		"ranked":
			var Ranked = load("res://scripts/ranked.gd")
			load("res://scripts/seasons.gd").count_race()
			var r: Dictionary = Ranked.apply(player_place)
			Game.save_game()
			var d0 := int(r["delta"])
			var msg0 := "Trofei: %s%d" % ["+" if d0 >= 0 else "", d0]
			if r["promoted"]:
				msg0 += "  ·  PROMOSSO A %s!" % str(Ranked.tier(int(r["tier"]))["name"]).to_upper()
			else:
				msg0 += "  ·  Posizione %d° in %s" % [int(r["rank"]), Ranked.tier(int(r["tier"]))["name"]]
			return msg0
		"cup":
			var d: Dictionary = Game.mode_data
			var pts: Dictionary = d["points"]
			for i in names.size():
				pts[names[i]] = int(pts.get(names[i], 0)) + int(POINTS[mini(i, POINTS.size() - 1)])
			d["race"] = int(d["race"]) + 1
			var msg := "Punti coppa: +%d" % POINTS[mini(player_place - 1, POINTS.size() - 1)]
			if cup_over():
				var st := cup_standings()
				if st[0][0] == "Tu":
					var rw := int(cup_def(d["cup"])["reward"])
					Game.add_credits(rw)
					msg += "  ·  HAI VINTO LA %s! +%d crediti" % [cup_def(d["cup"])["name"].to_upper(), rw]
				else:
					msg += "  ·  Coppa finita"
			return msg
	return ""
