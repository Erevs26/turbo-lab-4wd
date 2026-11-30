extends Node
## Stato globale del gioco: catalogo pezzi, salvataggio, calcolo statistiche.

const SAVE_PATH := "user://save.json"
const WEIGHT_LIMIT := 140.0
const START_CREDITS := 500
const STAT_KEYS := ["top", "accel", "grip", "stab", "autonomy", "react", "rob"]
const STAT_NAMES := {
	"top": "Velocità max",
	"accel": "Accelerazione",
	"grip": "Tenuta in curva",
	"stab": "Stabilità",
	"autonomy": "Autonomia",
	"react": "Reattività",
	"rob": "Robustezza",
}

const CATEGORIES := [
	{"id": "telaio", "name": "Telaio"},
	{"id": "motore", "name": "Motore"},
	{"id": "ingranaggi", "name": "Ingranaggi"},
	{"id": "gomme", "name": "Gomme"},
	{"id": "rullini", "name": "Rullini"},
	{"id": "smorzatori", "name": "Smorzatori"},
	{"id": "batteria", "name": "Batteria"},
	{"id": "elettronica", "name": "Elettronica"},
	{"id": "alettone", "name": "Aerodinamica"},
]

const STYLES := {
	"freccia": {"name": "Freccia", "special": "SILURO", "desc": "Velocità pura sui rettilinei"},
	"artiglio": {"name": "Artiglio", "special": "PRESA", "desc": "Re delle curve"},
	"montagna": {"name": "Montagna", "special": "VOLO", "desc": "Stabile su salti e salite"},
	"maratona": {"name": "Maratona", "special": "SECONDA CARICA", "desc": "Non si scarica mai"},
}

# Ogni pezzo: peso in grammi, costo in crediti, variazioni delle statistiche.
# "draw" = consumo di energia del motore (1.0 = normale).
const PARTS := [
	# Telaio
	{"id": "t_std", "cat": "telaio", "name": "Telaio Standard", "desc": "Plastica rinforzata, il punto di partenza.", "cost": 0, "weight": 30, "stats": {"stab": 10, "rob": 10, "grip": 5}},
	{"id": "t_lite", "cat": "telaio", "name": "Telaio in Fibra", "desc": "Leggerissimo: scatta fuori dalle curve, ma soffre i salti.", "cost": 400, "weight": 18, "stats": {"accel": 8, "rob": 2}},
	{"id": "t_low", "cat": "telaio", "name": "Telaio Basso", "desc": "Baricentro basso e pesante: incollato alla pista.", "cost": 500, "weight": 38, "stats": {"stab": 25, "grip": 12, "rob": 18}},
	# Motore
	{"id": "m_base", "cat": "motore", "name": "Motore Base", "desc": "Affidabile e parco nei consumi.", "cost": 0, "weight": 20, "draw": 1.0, "stats": {"top": 15, "accel": 15}},
	{"id": "m_torque", "cat": "motore", "name": "Motore Coppia", "desc": "Tanta spinta in ripartenza e in salita.", "cost": 450, "weight": 22, "draw": 1.15, "stats": {"top": 15, "accel": 35}},
	{"id": "m_rev", "cat": "motore", "name": "Motore Alti Giri", "desc": "Velocissimo in rettilineo, ma beve batteria.", "cost": 600, "weight": 20, "draw": 1.35, "stats": {"top": 40, "accel": 10}},
	{"id": "m_sprint", "cat": "motore", "name": "Motore Sprint", "desc": "Il più potente. Serve una batteria all'altezza.", "cost": 900, "weight": 22, "draw": 1.6, "stats": {"top": 50, "accel": 25}},
	# Ingranaggi
	{"id": "g_mid", "cat": "ingranaggi", "name": "Rapporto 4:1", "desc": "Equilibrato tra spunto e velocità.", "cost": 0, "weight": 5, "stats": {"top": 5, "accel": 5}},
	{"id": "g_short", "cat": "ingranaggi", "name": "Rapporto Corto 5:1", "desc": "Accelera forte, ma tocca prima il limite.", "cost": 150, "weight": 5, "stats": {"accel": 16, "top": -5}},
	{"id": "g_long", "cat": "ingranaggi", "name": "Rapporto Lungo 3,5:1", "desc": "Allunga in rettilineo, lento a partire.", "cost": 150, "weight": 5, "stats": {"top": 15, "accel": -8}},
	# Gomme
	{"id": "w_std", "cat": "gomme", "name": "Gomme Standard", "desc": "Gomma media, va bene ovunque.", "cost": 0, "weight": 12, "stats": {"grip": 10}},
	{"id": "w_soft", "cat": "gomme", "name": "Gomme Morbide", "desc": "Aderenza da record in curva.", "cost": 250, "weight": 13, "stats": {"grip": 25, "top": -3}},
	{"id": "w_hard", "cat": "gomme", "name": "Gomme Dure Piccole", "desc": "Poco attrito: scorrono veloci.", "cost": 250, "weight": 11, "stats": {"top": 8, "grip": 2, "accel": 5}},
	{"id": "w_big", "cat": "gomme", "name": "Gomme Grandi", "desc": "Diametro maggiorato: più velocità, baricentro alto.", "cost": 350, "weight": 15, "stats": {"top": 15, "grip": 5, "stab": -10, "accel": -5}},
	{"id": "w_sponge", "cat": "gomme", "name": "Gomme Spugna", "desc": "Assorbono i colpi e tengono bene.", "cost": 400, "weight": 10, "stats": {"grip": 20, "stab": 10, "top": -5}},
	# Rullini
	{"id": "r_plastic", "cat": "rullini", "name": "Rullini in Plastica", "desc": "Strisciano sulle pareti.", "cost": 0, "weight": 4, "stats": {"grip": 5}},
	{"id": "r_bearing", "cat": "rullini", "name": "Rullini a Cuscinetto", "desc": "Girano liberi: curve più veloci.", "cost": 300, "weight": 7, "stats": {"grip": 15, "top": 3}},
	{"id": "r_double", "cat": "rullini", "name": "Rullini Doppi", "desc": "Due file per lato: guida solidissima.", "cost": 450, "weight": 12, "stats": {"grip": 22, "stab": 8}},
	# Smorzatori
	{"id": "d_none", "cat": "smorzatori", "name": "Nessuno smorzatore", "desc": "Più leggera, ma rimbalza.", "cost": 0, "weight": 0, "stats": {}},
	{"id": "d_light", "cat": "smorzatori", "name": "Smorzatori Leggeri", "desc": "Masse oscillanti che calmano gli atterraggi.", "cost": 250, "weight": 6, "stats": {"stab": 15, "accel": -2}},
	{"id": "d_heavy", "cat": "smorzatori", "name": "Smorzatori Pesanti", "desc": "Atterra ovunque, ma pesa.", "cost": 400, "weight": 12, "stats": {"stab": 30, "accel": -5}},
	# Batteria
	{"id": "b_alk", "cat": "batteria", "name": "Pile Alcaline", "desc": "Economiche, durata nella media.", "cost": 0, "weight": 24, "stats": {"autonomy": 20}},
	{"id": "b_nimh", "cat": "batteria", "name": "Pile Ricaricabili", "desc": "Durano di più e danno più spunto.", "cost": 300, "weight": 26, "stats": {"autonomy": 35, "accel": 5}},
	{"id": "b_li", "cat": "batteria", "name": "Pacco Ioni di Litio", "desc": "Leggero, potente, lunga durata.", "cost": 700, "weight": 20, "stats": {"autonomy": 45, "accel": 10, "top": 5}},
	# Elettronica
	{"id": "e_base", "cat": "elettronica", "name": "Chip Base 8 bit", "desc": "Esegue i comandi con un po' di ritardo.", "cost": 0, "weight": 6, "stats": {"react": 20}},
	{"id": "e_fast", "cat": "elettronica", "name": "Chip Veloce 32 bit", "desc": "Risponde quasi subito ai comandi.", "cost": 500, "weight": 6, "stats": {"react": 45}},
	{"id": "e_radio", "cat": "elettronica", "name": "Chip 32 bit + Radio", "desc": "Comandi istantanei, consuma un po' di più.", "cost": 900, "weight": 8, "stats": {"react": 70, "autonomy": -5}},
	# Aerodinamica
	{"id": "a_none", "cat": "alettone", "name": "Carrozzeria Liscia", "desc": "Nessun alettone.", "cost": 0, "weight": 0, "stats": {}},
	{"id": "a_small", "cat": "alettone", "name": "Alettone Piccolo", "desc": "Un po' di carico in curva.", "cost": 200, "weight": 4, "stats": {"grip": 8, "top": -2}},
	{"id": "a_big", "cat": "alettone", "name": "Alettone Grande", "desc": "Tanto carico: curve sicure, rettilineo più lento.", "cost": 400, "weight": 7, "stats": {"grip": 18, "stab": 5, "top": -7}},
	{"id": "a_low", "cat": "alettone", "name": "Profilo Basso", "desc": "Muso affilato: buca l'aria.", "cost": 400, "weight": 5, "stats": {"top": 10, "grip": -2}},
]

const DEFAULT_EQUIPPED := {
	"telaio": "t_std", "motore": "m_base", "ingranaggi": "g_mid", "gomme": "w_std",
	"rullini": "r_plastic", "smorzatori": "d_none", "batteria": "b_alk",
	"elettronica": "e_base", "alettone": "a_none",
}

const BOTS := [
	{"name": "Rocco", "personality": "aggressivo", "color": "e53935",
		"parts": {"motore": "m_rev", "ingranaggi": "g_long", "gomme": "w_hard"}},
	{"name": "Mia", "personality": "prudente", "color": "43a047",
		"parts": {"motore": "m_torque", "gomme": "w_soft", "rullini": "r_bearing", "alettone": "a_small"}},
	{"name": "Teo", "personality": "tecnico", "color": "1e88e5",
		"parts": {"motore": "m_torque", "rullini": "r_bearing", "smorzatori": "d_light", "batteria": "b_nimh"}},
]

var body_colors: Array[Color] = [
	Color("ff8a1f"), Color("ffd23f"), Color("e53935"), Color("8e44ad"),
	Color("1e88e5"), Color("2ecc71"), Color("f5f5f5"), Color("263238"),
]

var parts_by_id := {}
var credits: int = START_CREDITS
var owned: Array = []
var equipped := {}
var body_color := Color("ff8a1f")
var _theme: Theme


func _ready() -> void:
	for p in PARTS:
		parts_by_id[p["id"]] = p
	_setup_input()
	load_game()


# ---------------------------------------------------------------- salvataggio

func load_game() -> void:
	equipped = DEFAULT_EQUIPPED.duplicate()
	owned = []
	for p in PARTS:
		if int(p["cost"]) == 0:
			owned.append(p["id"])
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return
	var data = JSON.parse_string(f.get_as_text())
	if typeof(data) != TYPE_DICTIONARY:
		return
	credits = int(data.get("credits", START_CREDITS))
	for id in data.get("owned", []):
		if parts_by_id.has(id) and not owned.has(id):
			owned.append(id)
	var eq: Dictionary = data.get("equipped", {})
	for cat in eq:
		if parts_by_id.has(eq[cat]) and owned.has(eq[cat]):
			equipped[cat] = eq[cat]
	body_color = Color.html(str(data.get("color", "ff8a1f")))


func save_game() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({
		"credits": credits, "owned": owned, "equipped": equipped,
		"color": body_color.to_html(false),
	}))


func buy(part_id: String) -> bool:
	var p: Dictionary = parts_by_id[part_id]
	if owned.has(part_id) or credits < int(p["cost"]):
		return false
	credits -= int(p["cost"])
	owned.append(part_id)
	save_game()
	return true


func equip(part_id: String) -> void:
	if not owned.has(part_id):
		return
	var p: Dictionary = parts_by_id[part_id]
	equipped[p["cat"]] = part_id
	save_game()


func add_credits(n: int) -> void:
	credits += n
	save_game()


func parts_in(cat: String) -> Array:
	var out := []
	for p in PARTS:
		if p["cat"] == cat:
			out.append(p)
	return out


# ---------------------------------------------------------------- statistiche

## Calcola statistiche, peso e stile a partire dai pezzi montati.
func compute(eq: Dictionary) -> Dictionary:
	var s := {}
	for k in STAT_KEYS:
		s[k] = 20.0
	var weight := 0.0
	var draw := 1.0
	for cat in eq:
		if not parts_by_id.has(eq[cat]):
			continue
		var p: Dictionary = parts_by_id[eq[cat]]
		weight += float(p["weight"])
		var ps: Dictionary = p["stats"]
		for k in ps:
			s[k] += float(ps[k])
		if p.has("draw"):
			draw = float(p["draw"])
	var extra := weight - 100.0
	s["accel"] -= extra * 0.4
	s["top"] -= extra * 0.1
	s["autonomy"] -= (draw - 1.0) * 40.0
	for k in STAT_KEYS:
		s[k] = clampf(s[k], 0.0, 100.0)
	return {"stats": s, "weight": weight, "draw": draw, "style": style_of(s)}


func style_of(s: Dictionary) -> String:
	var best := "freccia"
	var best_v: float = s["top"]
	for pair in [["artiglio", "grip"], ["montagna", "stab"], ["maratona", "autonomy"]]:
		if float(s[pair[1]]) > best_v:
			best_v = s[pair[1]]
			best = pair[0]
	return best


func bot_equipped(bot: Dictionary) -> Dictionary:
	var eq := DEFAULT_EQUIPPED.duplicate()
	var bp: Dictionary = bot["parts"]
	for cat in bp:
		eq[cat] = bp[cat]
	return eq


# ---------------------------------------------------------------- input e tema

func _setup_input() -> void:
	_add_action("boost", [KEY_RIGHT, KEY_D])
	_add_action("brake", [KEY_LEFT, KEY_A])
	_add_action("lane_left", [KEY_UP, KEY_Q])
	_add_action("lane_right", [KEY_DOWN, KEY_E])
	_add_action("cheer", [KEY_SPACE])
	_add_action("special", [KEY_ENTER, KEY_W])


func _add_action(action: String, keys: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(action, ev)


func _box(col: Color, radius := 10, margin := 12) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = margin
	sb.content_margin_right = margin
	sb.content_margin_top = margin * 0.5
	sb.content_margin_bottom = margin * 0.5
	return sb


func get_theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font_size = 20
	t.set_stylebox("normal", "Button", _box(Color("ff8a1f")))
	t.set_stylebox("hover", "Button", _box(Color("ffa04d")))
	t.set_stylebox("pressed", "Button", _box(Color("e06f05")))
	t.set_stylebox("disabled", "Button", _box(Color("4a5868")))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		t.set_color(c, "Button", Color("1a1a1a"))
	t.set_color("font_disabled_color", "Button", Color("9aa7b5"))
	# Pulsanti delle categorie in officina
	t.set_type_variation("CatButton", "Button")
	t.set_stylebox("normal", "CatButton", _box(Color("22344a")))
	t.set_stylebox("hover", "CatButton", _box(Color("2c4560")))
	t.set_stylebox("pressed", "CatButton", _box(Color("ff8a1f")))
	t.set_stylebox("hover_pressed", "CatButton", _box(Color("ffa04d")))
	for c in ["font_color", "font_hover_color", "font_focus_color"]:
		t.set_color(c, "CatButton", Color("e8eef5"))
	t.set_color("font_pressed_color", "CatButton", Color("1a1a1a"))
	t.set_color("font_hover_pressed_color", "CatButton", Color("1a1a1a"))
	t.set_stylebox("panel", "PanelContainer", _box(Color("1d2b3a"), 10, 12))
	t.set_color("font_color", "Label", Color("e8eef5"))
	var bg := _box(Color("0f1822"), 6, 0)
	var fill := _box(Color("ff8a1f"), 6, 0)
	t.set_stylebox("background", "ProgressBar", bg)
	t.set_stylebox("fill", "ProgressBar", fill)
	_theme = t
	return t
