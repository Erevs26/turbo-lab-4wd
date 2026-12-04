extends Control
## Scelta della pista: una delle 5 piste oppure una a caso.

const Track = preload("res://scripts/track.gd")
const Tracks = preload("res://scripts/tracks.gd")
const BL = preload("res://scripts/build_logic.gd")
const UI = preload("res://scripts/ui_kit.gd")
const Menu = preload("res://scripts/main_menu.gd")

const MUTED := Color("6b7a8c")

var cards := {}
var go_btn: Button
var veil: Control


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
	top.add_child(UI.home_button(52))
	var title := Label.new()
	title.text = "SCEGLI LA PISTA"
	title.add_theme_font_size_override("font_size", 30)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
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
	_card(grid, {"id": "random", "name": "Pista a sorpresa", "desc": "Una delle piste che hai già aperto, scelta a caso: prepara una macchina che vada bene ovunque."})
	if not Tracks.unlocked(Game.track_choice):
		Game.track_choice = "random"
	_refresh()


func _toast(msg: String) -> void:
	var l := Label.new()
	l.text = msg
	l.add_theme_font_size_override("font_size", 20)
	l.add_theme_color_override("font_color", Color.WHITE)
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.1, 0.12, 0.16, 0.92)
	sb.set_corner_radius_all(14)
	sb.set_content_margin_all(14)
	p.add_theme_stylebox_override("panel", sb)
	p.add_child(l)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(p)
	await get_tree().process_frame
	p.position = Vector2((size.x - p.size.x) * 0.5, size.y - p.size.y - 30)
	var tw := create_tween()
	tw.tween_interval(2.0)
	tw.tween_property(p, "modulate:a", 0.0, 0.3)
	tw.tween_callback(p.queue_free)


func _card(parent: Control, def: Dictionary) -> void:
	var b := Button.new()
	b.toggle_mode = true
	b.theme_type_variation = "CatButton"
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_vertical = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, 250)
	parent.add_child(b)
	var id: String = def["id"]
	var open: bool = Tracks.unlocked(id)
	b.pressed.connect(func():
		if not open:
			b.set_pressed_no_signal(false)
			_toast("Questa pista si apre andando avanti nella Storia")
			return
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
	if not open:
		prev.modulate = Color(0.45, 0.45, 0.5)
		d.text = "Bloccata: si apre nella Storia, al capitolo di questa pista."
		var lock := LockBadge.new()
		lock.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lock.set_anchors_preset(Control.PRESET_FULL_RECT)
		b.add_child(lock)
	cards[id] = {"button": b, "name": name_l, "desc": d}


func _refresh() -> void:
	for id in cards:
		var c: Dictionary = cards[id]
		var on: bool = id == Game.track_choice
		(c["button"] as Button).set_pressed_no_signal(on)
		var col := Color.WHITE if on else Color("1f2d3d")
		(c["name"] as Label).add_theme_color_override("font_color", col)
		(c["desc"] as Label).add_theme_color_override("font_color", Color(1, 1, 1, 0.9) if on else MUTED)


## Dopo la pista: con chi giocare (amici o bot), poi quale macchina.
func _start() -> void:
	Game.save_game()
	_step_who()


func _overlay(title: String, sub: String) -> VBoxContainer:
	if veil:
		veil.queue_free()
	veil = Control.new()
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(veil)
	var dark := ColorRect.new()
	dark.color = Color(0.03, 0.05, 0.08, 0.82)
	dark.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.add_child(dark)
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.add_child(cc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 18)
	v.theme = Game.get_theme()
	cc.add_child(v)
	var t := Label.new()
	t.text = title
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_font_size_override("font_size", 36)
	t.add_theme_constant_override("outline_size", 8)
	t.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.45))
	v.add_child(t)
	var s := Label.new()
	s.text = sub
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	s.add_theme_color_override("font_color", Color("9fc3e8"))
	v.add_child(s)
	veil.modulate.a = 0.0
	create_tween().tween_property(veil, "modulate:a", 1.0, 0.2)
	return v


func _step_who() -> void:
	var tname: String = "una pista a sorpresa" if Game.track_choice == "random" else str(Tracks.get_track(Game.track_choice)["name"])
	var v := _overlay("CON CHI GIOCHI?", "Si corre su " + tname)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	v.add_child(row)
	var bots = Menu.MenuBlock.new()
	bots.setup("CON I BOT", "Tre avversari del computer, subito", Color("1e88e5"), "friendly", _step_car)
	bots.custom_minimum_size = Vector2(320, 170)
	bots.appear_delay = 0.05
	row.add_child(bots)
	var friends = Menu.MenuBlock.new()
	friends.setup("CON GLI AMICI", "In arrivo: sfide online con i tuoi amici", Color("8e44ad"), "story", func(): pass)
	friends.custom_minimum_size = Vector2(320, 170)
	friends.appear_delay = 0.15
	friends.locked = true
	row.add_child(friends)
	v.add_child(_back_btn(func():
		veil.queue_free()
		veil = null))


func _step_car() -> void:
	var v := _overlay("SCEGLI LA MACCHINA", "Corre la macchina che scegli")
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	v.add_child(row)
	var any := false
	var GDt = load("res://scripts/garage_data.gd")
	for i in Game.SLOT_COUNT:
		if not GDt.slot_open(i):
			continue
		var ok: bool = BL.ready_info(Game.slot_build(i))["ready"]
		any = any or ok
		var empty: bool = BL.chassis(Game.slot_build(i)).is_empty()
		var b = Menu.MenuBlock.new()
		var sub := "Pronta per gareggiare" if ok else ("Posto vuoto" if empty else "Non conforme: da finire in Garage")
		var idx := i
		b.setup("MACCHINA %d" % (i + 1), sub, Game.slot_color(i).darkened(0.15), "garage", func():
			if not ok:
				return
			Game.select_slot(idx)
			Game.mode = "free"
			Game.mode_data = {}
			Game.race_track = Tracks.pick(Game.track_choice)
			Game.go("res://scenes/race.tscn"))
		b.custom_minimum_size = Vector2(240, 160)
		b.appear_delay = 0.05 + i * 0.08
		b.locked = not ok
		row.add_child(b)
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 14)
	v.add_child(h)
	h.add_child(_back_btn(_step_who))
	if not any:
		var g := Button.new()
		g.text = "Nessuna macchina pronta: vai in Garage"
		g.custom_minimum_size = Vector2(0, 52)
		g.pressed.connect(func(): Game.go("res://scenes/garage.tscn"))
		h.add_child(g)


func _back_btn(cb: Callable) -> Button:
	var b := Button.new()
	b.text = "Indietro"
	b.custom_minimum_size = Vector2(160, 52)
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.pressed.connect(cb)
	return b


## Lucchetto sopra una pista ancora chiusa.
class LockBadge extends Control:
	func _draw() -> void:
		var c := Vector2(size.x * 0.5, size.y * 0.36)
		draw_circle(c, 34, Color(0, 0, 0, 0.55))
		draw_arc(c + Vector2(0, -8), 11, PI, TAU, 16, Color.WHITE, 5, true)
		draw_rect(Rect2(c + Vector2(-16, -8), Vector2(32, 24)), Color("ffd23f"))
		draw_circle(c + Vector2(0, 3), 3.5, Color("1f2d3d"))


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
