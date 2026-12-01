extends RefCounted
## Le piste del gioco: tracciato (tratti dritti e curve) e ambientazione 3D.
## Tratti: "S" dritto, "A" dritto che si allunga o accorcia da solo per chiudere il giro,
## "R"/"L" curva a destra/sinistra [gradi, raggio]. Zone: [tipo, inizio nel tratto, lunghezza].
## Tipi di zona (come Track.Zone): 1 salto, 2 cambio corsia, 3 salita, 4 discesa.

const JUMP := 1
const CHANGER := 2
const UP := 3
const DOWN := 4

const TRACKS := [
	{
		"id": "prato", "name": "Prato Verde", "desc": "Il circuito classico: un salto, una salita e una esse stretta.",
		"theme": "prato",
		"segments": [
			["S", 1000.0, [[JUMP, 560.0, 120.0]]],
			["R", 90.0, 220.0],
			["S", 500.0, [[CHANGER, 140.0, 200.0]]],
			["R", 90.0, 220.0],
			["S", 200.0],
			["R", 90.0, 140.0],
			["L", 180.0, 140.0],
			["R", 90.0, 140.0],
			["S", 239.8],
			["R", 90.0, 220.0],
			["S", 500.0, [[UP, 30.0, 220.0], [DOWN, 260.0, 210.0]]],
			["R", 90.0, 220.0],
		],
	},
	{
		"id": "deserto", "name": "Canyon del Deserto", "desc": "Curve larghe e veloci: conta la velocità massima.",
		"theme": "deserto",
		"segments": [
			["S", 1100.0, [[JUMP, 620.0, 120.0]]],
			["R", 120.0, 300.0],
			["S", 350.0],
			["L", 40.0, 220.0],
			["R", 40.0, 220.0],
			["A", 400.0, [[UP, 20.0, 170.0], [DOWN, 220.0, 160.0]]],
			["R", 120.0, 300.0],
			["A", 800.0, [[CHANGER, 220.0, 220.0]]],
			["R", 120.0, 300.0],
		],
	},
	{
		"id": "neve", "name": "Passo Innevato", "desc": "Tornanti stretti: servono tenuta e freni.",
		"theme": "neve",
		"segments": [
			["A", 900.0, [[CHANGER, 300.0, 220.0]]],
			["R", 90.0, 200.0],
			["A", 600.0, [[JUMP, 220.0, 110.0]]],
			["R", 90.0, 200.0],
			["S", 200.0],
			["R", 90.0, 140.0],
			["S", 300.0],
			["L", 180.0, 140.0],
			["S", 300.0],
			["R", 90.0, 140.0],
			["S", 40.0],
			["R", 90.0, 200.0],
			["S", 600.0, [[UP, 40.0, 200.0], [DOWN, 300.0, 200.0]]],
			["R", 90.0, 200.0],
		],
	},
	{
		"id": "notte", "name": "Città di Notte", "desc": "Rettilinei lunghi tra i palazzi illuminati e due salti.",
		"theme": "notte",
		"segments": [
			["S", 1000.0, [[CHANGER, 160.0, 220.0]]],
			["R", 90.0, 220.0],
			["A", 700.0, [[JUMP, 300.0, 110.0]]],
			["R", 90.0, 220.0],
			["S", 300.0],
			["R", 90.0, 160.0],
			["S", 200.0],
			["L", 90.0, 160.0],
			["A", 400.0, [[JUMP, 210.0, 100.0]]],
			["R", 90.0, 220.0],
			["S", 500.0, [[UP, 30.0, 200.0], [DOWN, 260.0, 200.0]]],
			["R", 90.0, 220.0],
		],
	},
	{
		"id": "spiaggia", "name": "Spiaggia al Tramonto", "desc": "Due curvoni e una esse sul lungomare.",
		"theme": "spiaggia",
		"segments": [
			["A", 1000.0, [[JUMP, 540.0, 120.0]]],
			["R", 180.0, 300.0],
			["S", 200.0],
			["R", 40.0, 200.0],
			["A", 200.0],
			["L", 40.0, 200.0],
			["S", 420.0, [[CHANGER, 60.0, 220.0]]],
			["R", 180.0, 190.0],
		],
	},
]

## Ambientazioni: colori di terreno e cielo, luce, tipo di alberi.
const THEMES := {
	"prato": {
		"ground": [Color("306626"), Color("38732b")], "sky_top": Color("4a8fe0"), "sky_hor": Color("cfe4f7"),
		"sun": Color("ffffff"), "sun_energy": 1.0, "sun_rot": Vector3(-50, -30, 0), "ambient": 0.55,
		"fog": Color("cfe4f7"), "tree": "round", "leaf": [Color("3f7f34"), Color("5c9a3c")],
		"hill": [Color("4d7f3b"), Color("6c9a4b")], "mount": [Color("8ea3b8"), Color("a9bccd")],
		"bush": [Color("2f6b2a"), Color("4f8f3a")], "clouds": 0.92, "lamps": false, "pit": Color("2f5e2f"),
	},
	"deserto": {
		"ground": [Color("c99a5b"), Color("d1a466")], "sky_top": Color("3f86d6"), "sky_hor": Color("f3dcb5"),
		"sun": Color("fff1d6"), "sun_energy": 1.15, "sun_rot": Vector3(-60, 20, 0), "ambient": 0.6,
		"fog": Color("f0d9b0"), "tree": "cactus", "leaf": [Color("4f8a3c"), Color("6aa04a")],
		"hill": [Color("b5653a"), Color("cf8450")], "mount": [Color("a8603c"), Color("c27a52")],
		"bush": [Color("8c7a4a"), Color("a89058")], "clouds": 0.5, "lamps": false, "pit": Color("8a6a3e"),
	},
	"neve": {
		"ground": [Color("e9eef4"), Color("f4f7fa")], "sky_top": Color("7fa6cf"), "sky_hor": Color("e6eef6"),
		"sun": Color("f2f6ff"), "sun_energy": 0.95, "sun_rot": Vector3(-35, -60, 0), "ambient": 0.7,
		"fog": Color("e6eef6"), "tree": "pine", "leaf": [Color("234d34"), Color("2f6043")],
		"hill": [Color("f2f5f9"), Color("dfe7ef")], "mount": [Color("c9d6e4"), Color("eef3f8")],
		"bush": [Color("2a5a3c"), Color("3b6e4c")], "clouds": 0.95, "lamps": false, "pit": Color("b9c7d6"),
	},
	"notte": {
		"ground": [Color("1d2a1f"), Color("223024")], "sky_top": Color("070b1d"), "sky_hor": Color("27315a"),
		"sun": Color("9fb4ff"), "sun_energy": 0.35, "sun_rot": Vector3(-55, 40, 0), "ambient": 0.35,
		"fog": Color("1a2142"), "tree": "city", "leaf": [Color("1f3b2a"), Color("29503a")],
		"hill": [Color("1b2338"), Color("232d46")], "mount": [Color("141a2c"), Color("1c2440")],
		"bush": [Color("1d3626"), Color("27462f")], "clouds": 0.0, "lamps": true, "pit": Color("101814"),
	},
	"spiaggia": {
		"ground": [Color("eedcb4"), Color("f2e2be")], "sky_top": Color("5a4f9e"), "sky_hor": Color("ffc08a"),
		"sun": Color("ffdcb8"), "sun_energy": 1.0, "sun_rot": Vector3(-28, 70, 0), "ambient": 0.65,
		"fog": Color("ffbf86"), "tree": "palm", "leaf": [Color("3f8a3a"), Color("5aa045")],
		"hill": [Color("d9b77e"), Color("c9a46a")], "mount": [Color("7a5f8f"), Color("9a7aa8")],
		"bush": [Color("6f8f45"), Color("88a552")], "clouds": 0.8, "lamps": false, "pit": Color("caa66c"),
		"sea": true,
	},
}


static func get_track(id: String) -> Dictionary:
	for t in TRACKS:
		if t["id"] == id:
			return t
	return TRACKS[0]


static func theme_of(track_def: Dictionary) -> Dictionary:
	return THEMES.get(track_def.get("theme", "prato"), THEMES["prato"])


## Pista scelta: quella selezionata oppure una a caso.
static func pick(choice: String) -> String:
	if choice == "random" or choice == "":
		return TRACKS[randi() % TRACKS.size()]["id"]
	return get_track(choice)["id"]


## Cosa serve alla macchina su ogni pista: [statistica, minimo, perché, come migliorarla].
const NEEDS := {
	"prato": [["grip", 35, "c'è una esse stretta", "gomme morbide o rullini più grandi"],
		["stab", 30, "c'è un salto", "smorzatori o pezzi pesanti più in basso"]],
	"deserto": [["top", 40, "le curve sono larghe e veloci", "un motore con più giri o un rapporto più lungo"]],
	"neve": [["grip", 55, "ci sono tornanti stretti", "gomme morbide, rullini grandi o un alettone"]],
	"notte": [["top", 35, "i rettilinei sono lunghissimi", "un motore veloce o una carrozzeria che buca l'aria"],
		["stab", 35, "ci sono due salti", "smorzatori o rullini doppi"]],
	"spiaggia": [["grip", 40, "ci sono due curvoni", "gomme con più presa"],
		["top", 30, "il lungomare è veloce", "un motore con più giri"]],
	"random": [["top", 30, "potrebbe toccarti una pista veloce", "un motore con più giri"],
		["grip", 35, "potrebbe toccarti una pista con curve strette", "gomme morbide"],
		["stab", 30, "quasi tutte le piste hanno salti", "smorzatori"],
		["autonomy", 25, "nessuna pista ti aspetta se resti a secco", "una batteria con più mAh"]],
}


static func track_name(choice: String) -> String:
	if choice == "random" or choice == "":
		return "Pista a sorpresa"
	return get_track(choice)["name"]
