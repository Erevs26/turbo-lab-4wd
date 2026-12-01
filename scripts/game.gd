extends Node
## Stato globale: macchina costruita, livello di difficoltà, salvataggio, tema e comandi.

const BL = preload("res://scripts/build_logic.gd")

const SAVE_PATH := "user://save_v2.json"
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
const STYLES := {
	"freccia": {"name": "Freccia", "special": "SILURO", "desc": "Velocità pura sui rettilinei"},
	"artiglio": {"name": "Artiglio", "special": "PRESA", "desc": "Re delle curve"},
	"montagna": {"name": "Montagna", "special": "VOLO", "desc": "Stabile su salti e salite"},
	"maratona": {"name": "Maratona", "special": "SECONDA CARICA", "desc": "Non si scarica mai"},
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

var body_colors: Array[Color] = [
	Color("ff8a1f"), Color("ffd23f"), Color("e53935"), Color("8e44ad"),
	Color("1e88e5"), Color("2ecc71"), Color("f5f5f5"), Color("263238"),
]
var _theme: Theme
var _light_theme: Theme


func _ready() -> void:
	_setup_input()
	load_game()


func load_game() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return
	var data = JSON.parse_string(f.get_as_text())
	if typeof(data) != TYPE_DICTIONARY:
		return
	var b = data.get("build", {})
	if typeof(b) == TYPE_DICTIONARY and b.has("mounts"):
		build = {"mounts": b["mounts"], "wires": b.get("wires", [])}
	body_color = Color.html(str(data.get("color", "ff8a1f")))
	level = str(data.get("level", "apprendista"))
	tutorial_done = bool(data.get("tutorial_done", false))
	bench_done = bool(data.get("bench_done", false))
	skipped_steps = data.get("skipped", [])
	credits = int(data.get("credits", 0))


func save_game() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({
		"build": build, "color": body_color.to_html(false), "level": level,
		"tutorial_done": tutorial_done, "bench_done": bench_done,
		"skipped": skipped_steps, "credits": credits,
	}))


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
