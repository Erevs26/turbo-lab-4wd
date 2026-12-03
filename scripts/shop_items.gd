extends RefCounted
## Cosa si compra al negozio con i crediti: vernici speciali e cromature, adesivi speciali, skin delle piste.

const ITEMS := [
	{"id": "fin_perla", "kind": "finish", "ref": "perla", "name": "Vernice perlata", "price": 300,
		"desc": "Riflessi che cambiano colore con la luce", "col": "e8d9ff"},
	{"id": "fin_cromo", "kind": "finish", "ref": "cromo", "name": "Cromatura", "price": 600,
		"desc": "Scocca a specchio: brilla in ogni gara", "col": "d9e2ea"},
	{"id": "st_fiamme", "kind": "sticker", "ref": "fiamme", "name": "Adesivo Fiamme", "price": 150,
		"desc": "Lingue di fuoco per la livrea", "col": "ff6a3d"},
	{"id": "st_ala", "kind": "sticker", "ref": "ala", "name": "Adesivo Ali", "price": 200,
		"desc": "Ali spiegate sul cofano", "col": "9fe3ff"},
	{"id": "st_artiglio", "kind": "sticker", "ref": "artiglio", "name": "Adesivo Artiglio", "price": 150,
		"desc": "Tre graffi da belva", "col": "c6ff6a"},
	{"id": "st_numero", "kind": "sticker", "ref": "numero", "name": "Numero di gara", "price": 100,
		"desc": "Il 7 dei campioni, in tondo", "col": "ffd23f"},
	{"id": "sk_tramonto", "kind": "skin", "ref": "tramonto", "name": "Piste al tramonto", "price": 400,
		"desc": "Tutte le piste con il cielo arancione della sera", "col": "ff9a4a"},
	{"id": "sk_notte", "kind": "skin", "ref": "notte", "name": "Piste di notte", "price": 500,
		"desc": "Buio, stelle e lampioni accesi su ogni pista", "col": "4d5fd6"},
	{"id": "sk_aurora", "kind": "skin", "ref": "aurora", "name": "Piste dell'aurora", "price": 700,
		"desc": "Cielo viola e verde, luce magica", "col": "a66cff"},
]

## Le skin delle piste cambiano solo cielo, luce e nebbia: il resto dell'ambientazione resta.
const SKINS := {
	"tramonto": {"sky_top": Color("3b3a8a"), "sky_hor": Color("ff9a52"), "sun": Color("ffc08a"), "sun_energy": 0.9,
		"sun_rot": Vector3(-18, 60, 0), "ambient": 0.55, "fog": Color("f59a62")},
	"notte": {"sky_top": Color("050816"), "sky_hor": Color("1e2752"), "sun": Color("9fb4ff"), "sun_energy": 0.35,
		"sun_rot": Vector3(-55, 40, 0), "ambient": 0.35, "fog": Color("161d3a"), "clouds": 0.0, "lamps": true},
	"aurora": {"sky_top": Color("1a0b3d"), "sky_hor": Color("3fd8a0"), "sun": Color("c7a6ff"), "sun_energy": 0.55,
		"sun_rot": Vector3(-40, -20, 0), "ambient": 0.45, "fog": Color("3a2a6e"), "clouds": 0.3},
}

## Gratis fin dall'inizio: tutto quello che non è in negozio.
static func is_free_finish(id: String) -> bool:
	for it in ITEMS:
		if it["kind"] == "finish" and it["ref"] == id:
			return false
	return true


static func is_free_sticker(id: String) -> bool:
	for it in ITEMS:
		if it["kind"] == "sticker" and it["ref"] == id:
			return false
	return true


static func owns_finish(id: String) -> bool:
	return is_free_finish(id) or Game.owned.has("fin_" + id)


static func owns_sticker(id: String) -> bool:
	return is_free_sticker(id) or Game.owned.has("st_" + id)


static func get_item(id: String) -> Dictionary:
	for it in ITEMS:
		if it["id"] == id:
			return it
	return {}


## Compra un oggetto. "" se è andata, altrimenti il motivo.
static func buy(id: String) -> String:
	var it := get_item(id)
	if it.is_empty():
		return "Oggetto sconosciuto"
	if Game.owned.has(id):
		return "Ce l'hai già"
	if Game.credits < int(it["price"]):
		return "Crediti insufficienti"
	Game.credits -= int(it["price"])
	Game.owned.append(id)
	if it["kind"] == "skin" and Game.track_skin == "":
		Game.track_skin = it["ref"]
	Game.save_game()
	return ""
