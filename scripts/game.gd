extends Node
## Stato globale: macchina costruita, livello di difficoltà, salvataggio, tema e comandi.

const BL = preload("res://scripts/build_logic.gd")

const SAVE_PATH := "user://save_v2.json"
const SLOT_COUNT := 3
const STAT_KEYS := ["top", "accel", "grip", "stab", "autonomy", "react", "rob", "brake"]
const STAT_NAMES := {
	"top": "Velocità",
	"accel": "Scatto",
	"grip": "Curve",
	"stab": "Stabilità",
	"autonomy": "Batteria",
	"react": "Riflessi",
	"rob": "Robustezza",
	"brake": "Frenata",
}
const STYLES := {
	"freccia": {"name": "Freccia", "short": "FULMINE", "special": "SCIA FULMINE", "desc": "Velocità pura sui rettilinei",
		"move": "Scatto lampo: velocissima per 3 secondi"},
	"artiglio": {"name": "Artiglio", "short": "MORSA", "special": "MORSA", "desc": "Re delle curve",
		"move": "Le gomme si aggrappano: curve a tutta per 4 secondi"},
	"montagna": {"name": "Montagna", "short": "FALCO", "special": "SALTO DEL FALCO", "desc": "Stabile su salti, ponti e salite",
		"move": "Balzo sopra le altre macchine, poi ponti e giri sicuri"},
	"maratona": {"name": "Maratona", "short": "RICARICA", "special": "SECONDA CARICA", "desc": "Non si scarica mai",
		"move": "Batteria ricaricata e niente consumo per 4 secondi"},
}
const LEVELS := {
	"apprendista": {"name": "Apprendista", "desc": "Manuale guidato passo per passo"},
	"tecnico": {"name": "Tecnico", "desc": "Montaggio libero con controlli"},
	"ingegnere": {"name": "Ingegnere", "desc": "Nessun aiuto: scopri gli errori al banco"},
}

var build: Dictionary = BL.new_build()
var body_color := Color("ff8a1f")
var level := "apprendista"
var tutorial_done := false
var bench_done := false
var skipped_steps: Array = []
var credits := 0
var slots: Array = []        # 3 macchine: {"build", "color", "finish", "livery"}
var body_finish := "lucido"
var body_gfx := true         # grafica di serie stampata sulla scocca
var livery: Array = []       # adesivi della macchina in uso (vedi look.gd)
var story_done := 0          # capitoli della Storia completati
var mode := "free"           # "free" amichevole, "story", "cup" torneo
var mode_data := {}          # stato della modalità (capitolo, gare del torneo, punti)
var active_slot := 0
var track_choice := "random"  # id della pista o "random"
var race_track := ""          # pista della gara in corso
var music_on := true
var sfx_on := true
var music_vol := 0.8         # 0..1
var sfx_vol := 0.8

var body_colors: Array[Color] = [
	Color("ff8a1f"), Color("ffd23f"), Color("e53935"), Color("8e44ad"),
	Color("1e88e5"), Color("2ecc71"), Color("f5f5f5"), Color("263238"),
]
var _theme: Theme
var _light_theme: Theme


func _ready() -> void:
	_setup_input()
	load_game()
	apply_audio()
	_build_cover()
	# Foto di prova: -- --shot=C:/percorso/foto.png [--shot-delay=3]
	var shot := ""
	var delay := 2.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot = a.substr(7)
		elif a.begins_with("--shot-delay="):
			delay = float(a.substr(13))
	if shot != "":
		_take_shot.call_deferred(shot, delay)


## Canali audio separati per musica ed effetti, regolati dalle impostazioni del menu.
func apply_audio() -> void:
	for q in [["Musica", music_on, music_vol], ["Effetti", sfx_on, sfx_vol]]:
		var i := AudioServer.get_bus_index(q[0])
		if i < 0:
			AudioServer.add_bus()
			i = AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, q[0])
		AudioServer.set_bus_mute(i, not q[1] or q[2] <= 0.0)
		AudioServer.set_bus_volume_db(i, linear_to_db(maxf(q[2], 0.001) / 0.8))


# ---------------------------------------------------------------- cambio di schermata

var _cover: ColorRect
var _going := false


## Velo scuro sopra tutto: copre il caricamento e i primi fotogrammi delle viste 3D, che
## nascono nere (una SubViewport si disegna solo dal fotogramma dopo).
func _build_cover() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	_cover = ColorRect.new()
	_cover.color = Color("0b0e13")
	_cover.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_cover)
	_uncover()


func _uncover() -> void:
	for i in 4:
		await get_tree().process_frame
	var tw := create_tween()
	tw.tween_property(_cover, "modulate:a", 0.0, 0.22)
	await tw.finished
	_cover.visible = false
	_going = false


## Passa a un'altra schermata con una breve dissolvenza. Da usare al posto di change_scene_to_file.
func go(path: String) -> void:
	if _going:
		return
	_going = true
	_cover.visible = true
	_cover.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(_cover, "modulate:a", 1.0, 0.14)
	await tw.finished
	get_tree().change_scene_to_file(path)
	_uncover()


func _take_shot(path: String, delay: float) -> void:
	await get_tree().create_timer(delay).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("foto salvata: ", path)
	get_tree().quit()


func load_game() -> void:
	_init_slots()
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return
	var data = JSON.parse_string(f.get_as_text())
	if typeof(data) != TYPE_DICTIONARY:
		return
	var sl = data.get("slots", null)
	if typeof(sl) == TYPE_ARRAY:
		for i in mini(sl.size(), SLOT_COUNT):
			var s = sl[i]
			if typeof(s) != TYPE_DICTIONARY:
				continue
			var b = s.get("build", {})
			if typeof(b) == TYPE_DICTIONARY and b.has("mounts"):
				slots[i]["build"] = {"mounts": b["mounts"], "wires": b.get("wires", [])}
			slots[i]["color"] = str(s.get("color", slots[i]["color"]))
			slots[i]["finish"] = str(s.get("finish", "lucido"))
			slots[i]["gfx"] = bool(s.get("gfx", true))
			var lv = s.get("livery", [])
			slots[i]["livery"] = lv if typeof(lv) == TYPE_ARRAY else []
		active_slot = clampi(int(data.get("active_slot", 0)), 0, SLOT_COUNT - 1)
	else:
		# salvataggio vecchio con una sola macchina: diventa la macchina 1
		var b = data.get("build", {})
		if typeof(b) == TYPE_DICTIONARY and b.has("mounts"):
			slots[0]["build"] = {"mounts": b["mounts"], "wires": b.get("wires", [])}
		slots[0]["color"] = str(data.get("color", "ff8a1f"))
		active_slot = 0
	for s2 in slots:
		BL.auto_wire(s2["build"])
	_load_active()
	level = str(data.get("level", "apprendista"))
	story_done = int(data.get("story_done", 0))
	tutorial_done = bool(data.get("tutorial_done", false))
	bench_done = bool(data.get("bench_done", false))
	skipped_steps = data.get("skipped", [])
	credits = int(data.get("credits", 0))
	track_choice = str(data.get("track", "random"))
	music_on = bool(data.get("music", true))
	sfx_on = bool(data.get("sfx", true))
	music_vol = clampf(float(data.get("music_vol", 0.8)), 0.0, 1.0)
	sfx_vol = clampf(float(data.get("sfx_vol", 0.8)), 0.0, 1.0)


func _init_slots() -> void:
	slots.clear()
	var defaults := ["ff8a1f", "1e88e5", "2ecc71"]
	for i in SLOT_COUNT:
		slots.append({"build": BL.new_build(), "color": defaults[i], "finish": "lucido", "livery": [], "gfx": true})
	active_slot = 0
	_load_active()


func _load_active() -> void:
	var s: Dictionary = slots[active_slot]
	build = s["build"]
	body_color = Color.html(s["color"])
	body_finish = str(s.get("finish", "lucido"))
	livery = s.get("livery", [])
	body_gfx = bool(s.get("gfx", true))


func _sync_active() -> void:
	if slots.is_empty():
		_init_slots()
	slots[active_slot]["build"] = build
	slots[active_slot]["color"] = body_color.to_html(false)
	slots[active_slot]["finish"] = body_finish
	slots[active_slot]["livery"] = livery
	slots[active_slot]["gfx"] = body_gfx


func save_game() -> void:
	_sync_active()
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({
		"slots": slots, "active_slot": active_slot, "level": level,
		"tutorial_done": tutorial_done, "bench_done": bench_done,
		"skipped": skipped_steps, "credits": credits, "track": track_choice, "music": music_on,
		"sfx": sfx_on, "music_vol": music_vol, "sfx_vol": sfx_vol,
		"story_done": story_done,
	}))


## Macchina in uso: quella che si modifica in officina e che corre in gara.
func select_slot(i: int) -> void:
	_sync_active()
	active_slot = clampi(i, 0, SLOT_COUNT - 1)
	for s2 in slots:
		BL.auto_wire(s2["build"])
	_load_active()
	save_game()


## Ricomincia una macchina da capo: telaio vuoto, nessun pezzo e nessun cavo.
func reset_slot(i: int) -> void:
	_sync_active()
	slots[i]["build"] = BL.new_build()
	if i == active_slot:
		build = slots[i]["build"]
	save_game()


func slot_build(i: int) -> Dictionary:
	_sync_active()
	return slots[i]["build"]


## Aspetto della macchina in uso (finitura e adesivi) per PM.build_car.
func car_look() -> Dictionary:
	return {"finish": body_finish, "livery": livery, "gfx": body_gfx}


func slot_look(i: int) -> Dictionary:
	_sync_active()
	return {"finish": str(slots[i].get("finish", "lucido")), "livery": slots[i].get("livery", []), "gfx": bool(slots[i].get("gfx", true))}


func slot_color(i: int) -> Color:
	_sync_active()
	return Color.html(slots[i]["color"])


func add_credits(n: int) -> void:
	credits += n
	save_game()


func car_ready() -> bool:
	return BL.ready_info(build)["ready"]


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
	t.default_font_size = 18
	t.set_stylebox("normal", "Button", _box(Color("ff8a1f")))
	t.set_stylebox("hover", "Button", _box(Color("ffa04d")))
	t.set_stylebox("pressed", "Button", _box(Color("e06f05")))
	t.set_stylebox("disabled", "Button", _box(Color("4a5868")))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		t.set_color(c, "Button", Color("1a1a1a"))
	t.set_color("font_disabled_color", "Button", Color("9aa7b5"))
	t.set_type_variation("CatButton", "Button")
	t.set_stylebox("normal", "CatButton", _box(Color("22344a"), 8, 8))
	t.set_stylebox("hover", "CatButton", _box(Color("2c4560"), 8, 8))
	t.set_stylebox("pressed", "CatButton", _box(Color("ff8a1f"), 8, 8))
	t.set_stylebox("hover_pressed", "CatButton", _box(Color("ffa04d"), 8, 8))
	t.set_stylebox("disabled", "CatButton", _box(Color("1a2533"), 8, 8))
	for c in ["font_color", "font_hover_color", "font_focus_color"]:
		t.set_color(c, "CatButton", Color("e8eef5"))
	t.set_color("font_pressed_color", "CatButton", Color("1a1a1a"))
	t.set_color("font_hover_pressed_color", "CatButton", Color("1a1a1a"))
	t.set_color("font_disabled_color", "CatButton", Color("5d6d7e"))
	t.set_stylebox("panel", "PanelContainer", _box(Color("1d2b3a"), 10, 12))
	t.set_color("font_color", "Label", Color("e8eef5"))
	t.set_stylebox("background", "ProgressBar", _box(Color("0f1822"), 6, 0))
	t.set_stylebox("fill", "ProgressBar", _box(Color("ff8a1f"), 6, 0))
	t.set_color("default_color", "RichTextLabel", Color("e8eef5"))
	_theme = t
	return t


func _lbox(col: Color, radius := 10, margin := 12, border := Color(0, 0, 0, 0)) -> StyleBoxFlat:
	var sb := _box(col, radius, margin)
	if border.a > 0.0:
		sb.border_color = border
		sb.set_border_width_all(1)
	return sb


## Tema chiaro e pulito per l'officina.
func get_light_theme() -> Theme:
	if _light_theme:
		return _light_theme
	var ink := Color("1f2d3d")
	var t := Theme.new()
	t.default_font_size = 18
	# pulsante principale: arancione pieno, testo bianco
	t.set_stylebox("normal", "Button", _lbox(Color("ff8a1f")))
	t.set_stylebox("hover", "Button", _lbox(Color("ff9d45")))
	t.set_stylebox("pressed", "Button", _lbox(Color("e8770c")))
	t.set_stylebox("disabled", "Button", _lbox(Color("e3e8ee")))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		t.set_color(c, "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color("a3afbc"))
	# pulsanti secondari e schede: grigio chiarissimo, selezionati in arancione
	t.set_type_variation("CatButton", "Button")
	t.set_stylebox("normal", "CatButton", _lbox(Color("f2f5f8"), 10, 10, Color("e1e6ec")))
	t.set_stylebox("hover", "CatButton", _lbox(Color("e8edf2"), 10, 10, Color("d5dce4")))
	t.set_stylebox("pressed", "CatButton", _lbox(Color("ff8a1f"), 10, 10))
	t.set_stylebox("hover_pressed", "CatButton", _lbox(Color("ff9d45"), 10, 10))
	t.set_stylebox("disabled", "CatButton", _lbox(Color("f7f9fb"), 10, 10, Color("eef1f4")))
	for c in ["font_color", "font_hover_color", "font_focus_color"]:
		t.set_color(c, "CatButton", ink)
	t.set_color("font_pressed_color", "CatButton", Color.WHITE)
	t.set_color("font_hover_pressed_color", "CatButton", Color.WHITE)
	t.set_color("font_disabled_color", "CatButton", Color("b8c2cc"))
	# pulsante per togliere
	t.set_type_variation("DangerButton", "Button")
	t.set_stylebox("normal", "DangerButton", _lbox(Color("fdecec"), 10, 8, Color("f5c9c9")))
	t.set_stylebox("hover", "DangerButton", _lbox(Color("fbd9d9"), 10, 8, Color("f0b0b0")))
	t.set_stylebox("pressed", "DangerButton", _lbox(Color("e53935"), 10, 8))
	for c in ["font_color", "font_hover_color", "font_focus_color"]:
		t.set_color(c, "DangerButton", Color("d32f2f"))
	t.set_color("font_pressed_color", "DangerButton", Color.WHITE)
	t.set_stylebox("panel", "PanelContainer", _lbox(Color.WHITE, 14, 14, Color("e3e8ee")))
	t.set_color("font_color", "Label", ink)
	t.set_color("default_color", "RichTextLabel", ink)
	t.set_stylebox("background", "ProgressBar", _lbox(Color("eef1f4"), 6, 0))
	t.set_stylebox("fill", "ProgressBar", _lbox(Color("ff8a1f"), 6, 0))
	var sg := StyleBoxFlat.new()
	sg.bg_color = Color("cfd6de")
	sg.set_corner_radius_all(4)
	sg.content_margin_left = 4
	t.set_stylebox("grabber", "VScrollBar", sg)
	t.set_stylebox("grabber_highlight", "VScrollBar", sg)
	t.set_stylebox("grabber_pressed", "VScrollBar", sg)
	var sbg := StyleBoxFlat.new()
	sbg.bg_color = Color(0, 0, 0, 0)
	sbg.content_margin_left = 6
	t.set_stylebox("scroll", "VScrollBar", sbg)
	_light_theme = t
	return t


## Numeri all'italiana: "7.4 V" diventa "7,4 V" (solo tra due cifre).
static var _dec_re: RegEx

static func it(s: String) -> String:
	if _dec_re == null:
		_dec_re = RegEx.new()
		_dec_re.compile("([0-9])[.]([0-9])")
	return _dec_re.sub(s, "$1,$2", true)
