extends Control
## Scelta della pista: una delle 5 piste oppure una a caso.

const Track = preload("res://scripts/track.gd")
const Tracks = preload("res://scripts/tracks.gd")
const BL = preload("res://scripts/build_logic.gd")

const MUTED := Color("6b7a8c")

var cards := {}
var go_btn: Button
var car_label: Label


func _ready() -> void:
	theme = Game.get_light_theme()
	var bg := ColorRect.new()
	bg.color = Color("eef1f5")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	add_child(margin)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	margin.add_child(root)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 14)
	root.add_child(top)
	var back := Button.new()
	back.text = "◄ Menu"
	back.theme_type_variation = "CatButton"
	back.custom_minimum_size = Vector2(110, 48)
	back.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))
	top.add_child(back)
	var title := Label.new()
	title.text = "SCEGLI LA PISTA"
	title.add_theme_font_size_override("font_size", 30)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	car_label = Label.new()
	car_label.add_theme_color_override("font_color", MUTED)
	top.add_child(car_label)
	var garage := Button.new()
	garage.text = "Cambia macchina"
	garage.theme_type_variation = "CatButton"
	garage.custom_minimum_size = Vector2(0, 48)
	garage.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/garage.tscn"))
	top.add_child(garage)
	go_btn = Button.new()
	go_btn.text = "VIA!"
	go_btn.custom_minimum_size = Vector2(160, 48)
	go_btn.add_theme_font_size_override("font_size", 24)
	go_btn.pressed.connect(_start)
	top.add_child(go_btn)

	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(grid)
	for def in Tracks.TRACKS:
		_card(grid, def)
	_card(grid, {"id": "random", "name": "Pista a sorpresa", "desc": "Una delle 5 piste scelta a caso: prepara una macchina che vada bene ovunque."})
	_refresh()


func _card(parent: Control, def: Dictionary) -> void:
	var b := Button.new()
	b.toggle_mode = true
	b.theme_type_variation = "CatButton"
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_vertical = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, 250)
	parent.add_child(b)
	var id: String = def["id"]
	b.pressed.connect(func():
		Game.track_choice = id
		Game.save_game()
		_refresh())
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 10
	v.offset_right = -10
	v.offset_top = 8
	v.offset_bottom = -8
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 4)
	b.add_child(v)
	var prev := TrackPreview.new()
	prev.size_flags_vertical = Control.SIZE_EXPAND_FILL
	prev.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prev.setup(def)
	v.add_child(prev)
	var name_l := Label.new()
	name_l.text = def["name"]
	name_l.add_theme_font_size_override("font_size", 20)
	name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(name_l)
	var d := Label.new()
	d.text = def["desc"]
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.add_theme_font_size_override("font_size", 14)
	d.add_theme_color_override("font_color", MUTED)
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(d)
	cards[id] = {"button": b, "name": name_l, "desc": d}


func _refresh() -> void:
	for id in cards:
		var c: Dictionary = cards[id]
		var on: bool = id == Game.track_choice
		(c["button"] as Button).set_pressed_no_signal(on)
		var col := Color.WHITE if on else Color("1f2d3d")
		(c["name"] as Label).add_theme_color_override("font_color", col)
		(c["desc"] as Label).add_theme_color_override("font_color", Color(1, 1, 1, 0.9) if on else MUTED)
	var ready := Game.car_ready()
	car_label.text = "Macchina %d %s" % [Game.active_slot + 1, "pronta" if ready else "non pronta"]
	go_btn.disabled = not ready


func _start() -> void:
	if not Game.car_ready():
		get_tree().change_scene_to_file("res://scenes/garage.tscn")
		return
	Game.mode = "free"
	Game.mode_data = {}
	Game.race_track = Tracks.pick(Game.track_choice)
	get_tree().change_scene_to_file("res://scenes/race.tscn")


## Disegno dall'alto della pista con i colori della sua ambientazione.
class TrackPreview extends Control:
	var pts := PackedVector2Array()
	var marks: Array = []    # [punto, colore]
	var ground := Color("38732b")
	var random := false
	var split_lines: Array = []   # strade dei bivi

	func setup(def: Dictionary) -> void:
		if def["id"] == "random":
			random = true
			return
		var th := Tracks.theme_of(def)
		ground = th["ground"][1]
		var t := Track.new()
		t.build(def)
		for k in range(0, t.n, 3):
			pts.append(t.center[k])
		for k in range(0, t.n, 6):
			match t.zones[k]:
				Track.Zone.JUMP:
					marks.append([t.center[k], Color("ffd23f")])
				Track.Zone.CHANGER:
					marks.append([t.center[k], Color("ff8a1f")])
				Track.Zone.UP:
					marks.append([t.center[k], Color("7fd4ff")])
				Track.Zone.BRIDGE:
					marks.append([t.center[k], Color("f2f2f2")])
				Track.Zone.LOOP:
					marks.append([t.center[k], Color("ff3b30")])
				Track.Zone.SWITCH:
					marks.append([t.center[k], Color("2f6fd0")])
		for sp in t.splits:
			var line := PackedVector2Array()
			var L: int = sp["lane"]
			for m in range(0, posmod(sp["end"] - sp["start"], t.n) + 1, 3):
				line.append(t.lanes[L][posmod(sp["start"] + m, t.n)])
			split_lines.append(line)
		marks.append([t.center[0], Color.WHITE])
		t.free()

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		var sb := StyleBoxFlat.new()
		sb.bg_color = ground if not random else Color("2b3550")
		sb.set_corner_radius_all(10)
		draw_style_box(sb, r)
		if random:
			var f := ThemeDB.fallback_font
			draw_string(f, Vector2(0, size.y * 0.5 + 30), "?", HORIZONTAL_ALIGNMENT_CENTER, size.x, 90, Color("ffd23f"))
			return
		var mn := Vector2(1e9, 1e9)
		var mx := Vector2(-1e9, -1e9)
		for p in pts:
			mn = mn.min(p)
			mx = mx.max(p)
		var pad := 16.0
		var sc := minf((size.x - pad * 2) / maxf(mx.x - mn.x, 1.0), (size.y - pad * 2) / maxf(mx.y - mn.y, 1.0))
		var off := (size - (mx - mn) * sc) * 0.5 - mn * sc
		var line := PackedVector2Array()
		for p in pts:
			line.append(p * sc + off)
		line.append(line[0])
		draw_polyline(line, Color(1, 1, 1, 0.95), 9.0, true)
		draw_polyline(line, Color("3d4a5a"), 5.0, true)
		for sl in split_lines:
			var l2 := PackedVector2Array()
			for p in sl:
				l2.append(p * sc + off)
			draw_polyline(l2, Color("ffd23f"), 3.0, true)
		for m in marks:
			draw_circle((m[0] as Vector2) * sc + off, 3.5, m[1])
