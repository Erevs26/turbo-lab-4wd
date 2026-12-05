extends RefCounted
## Le piste del gioco: tracciato e ambientazione 3D (il formato dei tratti è spiegato in track.gd).
## Tratti: "S" dritto, "A" dritto che si allunga o accorcia da solo per chiudere il giro,
## "R"/"L" curva a destra/sinistra [gradi, raggio, zone], "O" giro della morte [lato].
## Zone: [tipo, inizio nel tratto, lunghezza, ...]. "cross": tipo di ogni incrocio, in ordine di percorso
## ("over" = il secondo passaggio va sopra con un ponte, "level" = incrocio a raso).
## Ogni pista ha 2-3 cose che solo lei ha; bivi, smistatori e cambi corsia ci sono un po' ovunque.

const JUMP := 1
const CHANGER := 2
const UP := 3
const DOWN := 4
const BRIDGE := 5
const SWITCH := 7      # smistatore [SWITCH, inizio, lunghezza, verso]
const TUNNEL := 20
const ICE := 21        # ghiaccio [ICE, inizio, lunghezza, corsia (-1 = tutte)]
const SAND := 22       # sabbia
const ARROWS := 23     # frecce turbo
const BUMPS := 24      # dossi
const BANKED := 25     # parabolica
const SPLIT := 26      # bivio [SPLIT, inizio, lunghezza, corsia (0 o 2), distanza]
const HIGH := 27       # pista in alto sopra la strada: ci si arriva solo saltando forte dalla rampa
const KICK := 28       # rampa di lancio: se arrivi veloce la macchina vola

const KICK_LEN := 70.0     # lunghezza della rampa di lancio
const DECK_GAP := 250.0    # spazio tra il bordo della rampa e l'inizio della pista in alto

const CH_LEN := 1000.0     # lunghezza delle zone di cambio corsia
const SPLIT_LEN := 1400.0  # bivio: circa 3 secondi a tutta
const SW_LEN := 360.0      # smistatore

const TRACKS := [
	{
		# solo qui: il grande otto con il sovrappasso, la parabolica, il giro della morte
		"id": "prato", "name": "Prato Verde", "theme": "prato",
		"desc": "Un grande otto che passa sopra se stesso, la parabolica e il giro della morte.",
		"cross": ["over"],
		"weather": {"kind": "brezza", "name": "BREZZA", "wind": 70.0, "gust": 50.0, "dir": 1, "steer": 1.0},
		"segments": [
			["A", 1500.0, [[CHANGER, 950.0, CH_LEN], [SPLIT, 2000.0, SPLIT_LEN, 2, 120.0]]],
			["R", 90.0, 300.0],
			["S", 1600.0],
			["R", 60.0, 240.0],
			["L", 60.0, 240.0],
			["S", 600.0, [[SWITCH, 100.0, SW_LEN, 1]]],
			["R", 90.0, 260.0],
			["S", 1100.0, [[UP, 80.0, 300.0], [DOWN, 600.0, 300.0]]],
			["R", 90.0, 300.0, [[BANKED, 0.0, 480.0]]],
			["A", 2200.0, [[KICK, 250.0, KICK_LEN], [HIGH, 250.0 + KICK_LEN + DECK_GAP, 1000.0]]],
			["L", 90.0, 300.0],
			["S", 900.0, [[TUNNEL, 200.0, 700.0]]],
			["L", 90.0, 260.0, [[TUNNEL, 0.0, 200.0]]],
			["S", 500.0],
			["O", -1.0],
			["S", 600.0],
			["L", 90.0, 300.0],
			["S", 300.0],
		],
	},
	{
		# solo qui: l'incrocio a raso, il salto lungo sul canyon, la sabbia
		"id": "deserto", "name": "Canyon del Deserto", "theme": "deserto",
		"desc": "Il salto lungo sul canyon, un incrocio a raso e la sabbia che frena: al bivio la strada lunga evita la sabbia.",
		"cross": ["level"],
		"weather": {"kind": "sabbia", "name": "TEMPESTA DI SABBIA", "wind": 150.0, "gust": 130.0, "dir": -1, "steer": 0.85},
		"segments": [
			["A", 1800.0, [[JUMP, 1000.0, 260.0]]],
			["R", 120.0, 380.0],
			["S", 900.0, [[BRIDGE, 130.0, 640.0]]],
			["R", 60.0, 380.0],
			["S", 800.0, [[TUNNEL, 100.0, 600.0]]],
			["R", 90.0, 340.0],
			["A", 2200.0, [[SWITCH, 400.0, SW_LEN, -1], [KICK, 1250.0, KICK_LEN], [HIGH, 1250.0 + KICK_LEN + DECK_GAP, 550.0]]],
			["L", 90.0, 340.0],
			["S", 1100.0, [[CHANGER, 50.0, CH_LEN]]],
			["L", 120.0, 380.0],
			["S", 1700.0, [[SPLIT, 100.0, SPLIT_LEN, 2, 220.0], [SAND, 400.0, 800.0, 0], [SAND, 400.0, 800.0, 1]]],
			["S", 500.0],
			["L", 60.0, 380.0],
		],
	},
	{
		# solo qui: i tornanti, il ghiaccio, la galleria lunga con le curve dentro
		"id": "neve", "name": "Passo Innevato", "theme": "neve",
		"desc": "Tornanti stretti, un tornante ghiacciato e una lunga galleria con le curve dentro.",
		"cross": ["over"],
		"weather": {"kind": "bufera", "name": "BUFERA", "wind": 190.0, "gust": 170.0, "dir": 1, "steer": 0.65},
		"segments": [
			["A", 2000.0, [[CHANGER, 800.0, CH_LEN]]],
			["R", 90.0, 260.0],
			["S", 1600.0, [[KICK, 600.0, KICK_LEN]]],
			["R", 180.0, 160.0],
			["S", 400.0],
			["L", 180.0, 160.0, [[ICE, 0.0, 510.0]]],
			["S", 900.0, [[ICE, 0.0, 200.0], [SWITCH, 350.0, SW_LEN, 1]]],
			["R", 90.0, 240.0],
			["S", 500.0, [[TUNNEL, 0.0, 500.0]]],
			["R", 90.0, 240.0, [[TUNNEL, 0.0, 380.0]]],
			["A", 2600.0, [[TUNNEL, 0.0, 300.0], [CHANGER, 600.0, CH_LEN], [SPLIT, 2950.0, 1900.0, 0, 100.0]]],
			["L", 90.0, 240.0],
			["S", 700.0],
			["L", 90.0, 240.0],
			["S", 800.0],
			["L", 90.0, 240.0],
			["S", 500.0, [[UP, 50.0, 200.0], [DOWN, 300.0, 180.0]]],
		],
	},
	{
		# solo qui: il ricciolo che passa sopra se stesso, la sopraelevata lunga, le frecce turbo
		"id": "notte", "name": "Città di Notte", "theme": "notte",
		"desc": "La sopraelevata tra i palazzi, il ricciolo che ti fa passare sopra te stesso e le frecce turbo al bivio.",
		"cross": ["level", "over"],
		"weather": {"kind": "calma", "name": "NIENTE VENTO", "wind": 0.0, "gust": 0.0, "dir": 1, "steer": 1.0},
		"segments": [
			["A", 2000.0, [[KICK, 300.0, KICK_LEN], [HIGH, 300.0 + KICK_LEN + DECK_GAP, 900.0]]],
			["R", 90.0, 280.0],
			["S", 2700.0, [[CHANGER, 100.0, CH_LEN], [SPLIT, 1150.0, SPLIT_LEN, 0, 220.0], [ARROWS, 1350.0, 1100.0, 0]]],
			["R", 90.0, 200.0],
			["S", 500.0],
			["R", 270.0, 200.0],
			["S", 500.0],
			["R", 90.0, 200.0],
			["S", 900.0, [[TUNNEL, 100.0, 600.0]]],
			["R", 90.0, 280.0],
			["A", 2800.0, [[BRIDGE, 150.0, 1300.0]]],
			["L", 90.0, 280.0],
			["S", 600.0, [[SWITCH, 120.0, SW_LEN, 1]]],
			["L", 90.0, 280.0],
			["S", 800.0],
			["L", 90.0, 280.0],
			["S", 400.0, [[UP, 30.0, 150.0], [DOWN, 220.0, 150.0]]],
		],
	},
	{
		# solo qui: il doppio giro della morte, i dossi sul lungomare
		"id": "spiaggia", "name": "Spiaggia al Tramonto", "theme": "spiaggia",
		"desc": "I dossi sul lungomare, il doppio giro della morte e un bivio che finisce nella sabbia.",
		"weather": {"kind": "mare", "name": "VENTO DAL MARE", "wind": 170.0, "gust": 50.0, "dir": -1, "steer": 0.9},
		"segments": [
			["S", 700.0],
			["A", 2400.0, [[BUMPS, 700.0, 700.0], [KICK, 1700.0, KICK_LEN]]],
			["R", 90.0, 360.0],
			["A", 1200.0, [[TUNNEL, 150.0, 750.0]]],
			["R", 90.0, 360.0],
			["S", 1600.0, [[BRIDGE, 400.0, 640.0]]],
			["L", 40.0, 260.0],
			["R", 40.0, 260.0],
			["S", 2700.0, [[CHANGER, 100.0, CH_LEN], [SPLIT, 1200.0, SPLIT_LEN, 0, 220.0], [SAND, 1450.0, 900.0, 0]]],
			["R", 90.0, 320.0],
			["S", 600.0, [[SWITCH, 80.0, SW_LEN, -1]]],
			["O", 1.0],
			["S", 150.0],
			["O", -1.0],
			["S", 300.0],
			["R", 90.0, 320.0],
		],
	},
]

## Ambientazioni: colori di terreno e cielo, luce, tipo di alberi.
## "ground" serve a mappe e menu; nella vista 3D il terreno usa "terrain" (erba/sabbia/neve, chiazze secche)
## e "verge" (terra battuta o ghiaino lungo la pista), colori presi dal vero e poco saturi.
const THEMES := {
	"prato": {
		"ground": [Color("306626"), Color("38732b")], "sky_top": Color("4a8fe0"), "sky_hor": Color("cfe4f7"),
		"sun": Color("ffffff"), "sun_energy": 1.0, "sun_rot": Vector3(-50, -30, 0), "ambient": 0.55,
		"fog": Color("cfe4f7"), "tree": "round", "leaf": [Color("3f7f34"), Color("5c9a3c")],
		"hill": [Color("4d7f3b"), Color("6c9a4b")], "mount": [Color("8ea3b8"), Color("a9bccd")],
		"bush": [Color("2f6b2a"), Color("4f8f3a")], "clouds": 0.92, "lamps": false, "pit": Color("2f5e2f"),
		"terrain": [Color("4d6a30"), Color("627a38"), Color("8a8352")], "verge": Color("7a6c58"),
	},
	"deserto": {
		"ground": [Color("c99a5b"), Color("d1a466")], "sky_top": Color("3f86d6"), "sky_hor": Color("f3dcb5"),
		"sun": Color("fff1d6"), "sun_energy": 1.15, "sun_rot": Vector3(-60, 20, 0), "ambient": 0.6,
		"fog": Color("f0d9b0"), "tree": "cactus", "leaf": [Color("4f8a3c"), Color("6aa04a")],
		"hill": [Color("b5653a"), Color("cf8450")], "mount": [Color("a8603c"), Color("c27a52")],
		"bush": [Color("8c7a4a"), Color("a89058")], "clouds": 0.5, "lamps": false, "pit": Color("8a6a3e"),
		"terrain": [Color("b08d60"), Color("c2a072"), Color("9e7d55")], "verge": Color("8f7454"),
	},
	"neve": {
		"ground": [Color("e9eef4"), Color("f4f7fa")], "sky_top": Color("7fa6cf"), "sky_hor": Color("e6eef6"),
		"sun": Color("f2f6ff"), "sun_energy": 0.95, "sun_rot": Vector3(-35, -60, 0), "ambient": 0.7,
		"fog": Color("e6eef6"), "tree": "pine", "leaf": [Color("234d34"), Color("2f6043")],
		"hill": [Color("f2f5f9"), Color("dfe7ef")], "mount": [Color("c9d6e4"), Color("eef3f8")],
		"bush": [Color("2a5a3c"), Color("3b6e4c")], "clouds": 0.95, "lamps": false, "pit": Color("b9c7d6"),
		"terrain": [Color("e4e9ee"), Color("f0f3f6"), Color("cfd6de")], "verge": Color("8d939a"),
	},
	"notte": {
		"ground": [Color("1d2a1f"), Color("223024")], "sky_top": Color("070b1d"), "sky_hor": Color("27315a"),
		"sun": Color("9fb4ff"), "sun_energy": 0.35, "sun_rot": Vector3(-55, 40, 0), "ambient": 0.35,
		"fog": Color("1a2142"), "tree": "city", "leaf": [Color("1f3b2a"), Color("29503a")],
		"hill": [Color("1b2338"), Color("232d46")], "mount": [Color("141a2c"), Color("1c2440")],
		"bush": [Color("1d3626"), Color("27462f")], "clouds": 0.0, "lamps": true, "pit": Color("101814"),
		"terrain": [Color("1e281c"), Color("263222"), Color("2c3026")], "verge": Color("2a2b2d"),
	},
	"spiaggia": {
		"ground": [Color("eedcb4"), Color("f2e2be")], "sky_top": Color("5a4f9e"), "sky_hor": Color("ffc08a"),
		"sun": Color("ffdcb8"), "sun_energy": 1.0, "sun_rot": Vector3(-28, 70, 0), "ambient": 0.65,
		"fog": Color("ffbf86"), "tree": "palm", "leaf": [Color("3f8a3a"), Color("5aa045")],
		"hill": [Color("d9b77e"), Color("c9a46a")], "mount": [Color("7a5f8f"), Color("9a7aa8")],
		"bush": [Color("6f8f45"), Color("88a552")], "clouds": 0.8, "lamps": false, "pit": Color("caa66c"),
		"terrain": [Color("d6c39c"), Color("e2d2ae"), Color("c9b48a")], "verge": Color("b29b76"),
		"sea": true,
	},
}


static func get_track(id: String) -> Dictionary:
	for t in TRACKS:
		if t["id"] == id:
			return t
	return TRACKS[0]


static func theme_of(track_def: Dictionary) -> Dictionary:
	var th: Dictionary = THEMES.get(track_def.get("theme", "prato"), THEMES["prato"])
	# skin delle piste comprata al negozio: cambia cielo, luce e nebbia
	# (Game si cerca a mano: nei test automatici senza scena non esiste)
	var game: Node = (Engine.get_main_loop() as SceneTree).root.get_node_or_null("Game") if Engine.get_main_loop() is SceneTree else null
	var skin: String = str(game.get("track_skin")) if game != null and game.get("track_skin") != null else ""
	if skin != "":
		var Shop = load("res://scripts/shop_items.gd")
		if Shop.SKINS.has(skin):
			th = th.duplicate()
			th.merge(Shop.SKINS[skin], true)
	return th


## Una pista si apre quando arrivi al suo capitolo della Storia (la prima è sempre aperta).
static func unlocked(id: String) -> bool:
	if id == "random":
		return true
	var STORY: Array = load("res://scripts/modes.gd").STORY
	for i in STORY.size():
		if STORY[i]["track"] == id:
			var game: Node = (Engine.get_main_loop() as SceneTree).root.get_node_or_null("Game")
			return game == null or i <= int(game.get("story_done"))
	return true


static func unlocked_ids() -> Array:
	var out := []
	for t in TRACKS:
		if unlocked(t["id"]):
			out.append(t["id"])
	return out


## Pista scelta: quella selezionata oppure una a caso (tra quelle già aperte).
static func pick(choice: String) -> String:
	if choice == "random" or choice == "" or not unlocked(choice):
		var ids := unlocked_ids()
		return ids[randi() % ids.size()] if not ids.is_empty() else TRACKS[0]["id"]
	return get_track(choice)["id"]


## Cosa serve alla macchina su ogni pista: [statistica, minimo, perché, come migliorarla].
const NEEDS := {
	"prato": [["top", 35, "nel giro della morte serve velocità", "un motore con più giri"],
		["grip", 35, "la scorciatoia del bivio ha una curva stretta", "gomme morbide o rullini grandi"]],
	"deserto": [["stab", 35, "il salto lungo sul canyon fa atterrare forte", "smorzatori o pezzi pesanti più in basso"],
		["top", 35, "le curve sono larghe e la sabbia frena", "un motore con più giri o un rapporto più lungo"]],
	"neve": [["grip", 55, "ci sono tornanti stretti e uno è ghiacciato", "gomme morbide, rullini grandi o un alettone"],
		["stab", 30, "c'è il ponte sopra la pista", "smorzatori"],
		["brake", 40, "i tornanti arrivano dopo rettilinei veloci", "un freno a piastra o doppio"]],
	"notte": [["top", 35, "i rettilinei sono lunghissimi", "un motore veloce o una carrozzeria che buca l'aria"],
		["stab", 35, "la sopraelevata e il ricciolo sono alti", "smorzatori o rullini doppi"]],
	"spiaggia": [["top", 40, "c'è il doppio giro della morte", "un motore con più giri"],
		["stab", 40, "i dossi sul lungomare fanno traballare", "smorzatori"]],
	"random": [["top", 30, "due piste hanno il giro della morte", "un motore con più giri"],
		["grip", 35, "potrebbe toccarti una pista con curve strette o ghiaccio", "gomme morbide"],
		["stab", 30, "quasi tutte le piste hanno ponti, salti o dossi", "smorzatori"],
		["autonomy", 25, "le piste sono lunghe: non restare a secco", "una batteria con più mAh"]],
}


static func track_name(choice: String) -> String:
	if choice == "random" or choice == "":
		return "Pista a sorpresa"
	return get_track(choice)["name"]
