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
