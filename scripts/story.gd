extends Control
## Modalità Storia: cinque capitoli, uno per pista. Si sblocca il successivo arrivando nei primi posti.
## I capitoli stanno su una strada a curve: la macchinina va al capitolo scelto, sotto c'è la scheda.

const Modes = preload("res://scripts/modes.gd")
const Tracks = preload("res://scripts/tracks.gd")
const TS = preload("res://scripts/track_select.gd")
const UI = preload("res://scripts/ui_kit.gd")

const COLS := ["43a047", "e08a2c", "4f9ad8", "5c6bc0", "ef6c5a"]

var sel := 0
var map: ChapterMap
var card: PanelContainer
var card_sb: StyleBoxFlat
var chip: Label
var detail_title: Label
var detail_text: Label
var goal_pill: Pill
var track_pill: Pill
var preview_box: Control
var preview_frame: PanelContainer
var go_btn: PulseButton
var replay_l: Label


func _ready() -> void:
	theme = Game.get_theme()
	sel = mini(Game.story_done, Modes.STORY.size() - 1)
	Screen.background(self, Color("2a1d4a"))
	var all_done := Game.story_done >= Modes.STORY.size()
	var root := Screen.frame(self, "STORIA",
		"Sei il campione! Rigioca i capitoli quando vuoi" if all_done else "Diventa il campione dei mini 4WD, una pista alla volta")
	var stars := StarRow.new()
	stars.total = Modes.STORY.size()
	stars.filled = mini(Game.story_done, Modes.STORY.size())
	(root.get_child(0) as HBoxContainer).add_child(stars)

	map = ChapterMap.new()
	map.custom_minimum_size = Vector2(0, 230)
	map.done = Game.story_done
	map.sel = sel
	for i in Modes.STORY.size():
		var ch: Dictionary = Modes.STORY[i]
		map.titles.append(str(ch["title"]))
		map.cols.append(Color(COLS[i]))
	map.picked.connect(_pick)
	root.add_child(map)

	card = PanelContainer.new()
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card_sb = StyleBoxFlat.new()
	card_sb.bg_color = Color(0.06, 0.07, 0.11, 0.86)
	card_sb.set_corner_radius_all(22)
	card_sb.set_border_width_all(2)
	card_sb.border_width_left = 8
	card_sb.shadow_color = Color(0, 0, 0, 0.4)
	card_sb.shadow_size = 16
	for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
		card_sb.set_content_margin(side, 20)
	card.add_theme_stylebox_override("panel", card_sb)
	root.add_child(card)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 24)
	card.add_child(h)

	preview_frame = PanelContainer.new()
	preview_frame.custom_minimum_size = Vector2(340, 210)
	var pf := StyleBoxFlat.new()
	pf.bg_color = Color(0, 0, 0, 0.35)
	pf.set_corner_radius_all(16)
	pf.set_border_width_all(2)
	pf.border_color = Color(1, 1, 1, 0.12)
	for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
		pf.set_content_margin(side, 10)
	preview_frame.add_theme_stylebox_override("panel", pf)
	h.add_child(preview_frame)
	preview_box = Control.new()
	preview_frame.add_child(preview_box)

	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 10)
	h.add_child(v)
	chip = Label.new()
	chip.add_theme_font_size_override("font_size", 16)
	v.add_child(chip)
	detail_title = Label.new()
	detail_title.add_theme_font_size_override("font_size", 34)
	detail_title.add_theme_constant_override("outline_size", 6)
	detail_title.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.4))
	v.add_child(detail_title)
	detail_text = Label.new()
	detail_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_text.add_theme_font_size_override("font_size", 19)
	detail_text.add_theme_color_override("font_color", Color("cfd8e6"))
	v.add_child(detail_text)
	var pills := HBoxContainer.new()
	pills.add_theme_constant_override("separation", 10)
	v.add_child(pills)
	goal_pill = Pill.new()
	goal_pill.icon = "flag"
	pills.add_child(goal_pill)
	track_pill = Pill.new()
	track_pill.icon = "road"
	pills.add_child(track_pill)
	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(sp)
	var bh := HBoxContainer.new()
	bh.add_theme_constant_override("separation", 16)
	v.add_child(bh)
	go_btn = PulseButton.new()
	go_btn.caption = "CORRI!"
	go_btn.custom_minimum_size = Vector2(240, 64)
	go_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	go_btn.pressed.connect(_start)
	bh.add_child(go_btn)
	replay_l = Label.new()
	replay_l.add_theme_color_override("font_color", Color("9fe3a8"))
	replay_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bh.add_child(replay_l)
	_refresh(false)


func _unhandled_input(ev: InputEvent) -> void:
	if ev.is_action_pressed("ui_left"):
		_pick(sel - 1)
	elif ev.is_action_pressed("ui_right"):
		_pick(sel + 1)
	elif ev.is_action_pressed("ui_accept"):
		_start()
	else:
		return
	get_viewport().set_input_as_handled()


func _pick(i: int) -> void:
	if i < 0 or i >= Modes.STORY.size() or i > Game.story_done or i == sel:
		return
	sel = i
	map.sel = i
	_refresh(true)


func _start() -> void:
	Modes.start_story(sel)
	Game.go("res://scenes/race.tscn")


func _refresh(animate: bool) -> void:
	var ch: Dictionary = Modes.STORY[sel]
	var tdef := Tracks.get_track(ch["track"])
	var col := Color(COLS[sel])
	chip.text = "CAPITOLO %d DI %d" % [sel + 1, Modes.STORY.size()]
	chip.add_theme_color_override("font_color", col.lightened(0.35))
	detail_title.text = str(ch["title"])
	detail_text.text = str(ch["text"])
	var need := int(ch["need"])
	goal_pill.text = "Obiettivo: vincere!" if need == 1 else "Obiettivo: tra i primi %d" % need
	goal_pill.col = Color("ffd23f")
	track_pill.text = "Pista: " + str(tdef.get("name", ""))
	track_pill.col = col.lightened(0.25)
	card_sb.border_color = col
	go_btn.col = col if sel >= Game.story_done else Color("2e9e52")
	go_btn.caption = "CORRI!" if sel >= Game.story_done else "RIGIOCA"
	replay_l.text = "Capitolo superato ✓" if sel < Game.story_done else ""
	for c in preview_box.get_children():
		c.queue_free()
	var p = TS.TrackPreview.new()
	p.set_anchors_preset(Control.PRESET_FULL_RECT)
	p.setup(tdef)
	preview_box.add_child(p)
	(preview_frame.get_theme_stylebox("panel") as StyleBoxFlat).border_color = Color(col, 0.6)
	card.pivot_offset = card.size * 0.5
	var tw := create_tween().set_parallel().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if animate:
		card.modulate.a = 0.3
		card.scale = Vector2(0.97, 0.97)
		tw.tween_property(card, "modulate:a", 1.0, 0.25)
		tw.tween_property(card, "scale", Vector2.ONE, 0.35)
	else:
		card.modulate.a = 0.0
		tw.tween_property(card, "modulate:a", 1.0, 0.5).set_delay(0.35)


## La strada dei capitoli: medaglioni sulle curve, macchinina che corre a quello scelto.
class ChapterMap extends Control:
	signal picked(i: int)

	var titles: Array = []
	var cols: Array = []
	var done := 0
	var sel := 0
	var t := 0.0
	var hover := -1
	var curve := Curve2D.new()
	var baked := PackedVector2Array()
	var node_off: Array = []
	var car_off := -1.0
	var grow: Array = []

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		resized.connect(_layout)
		for i in titles.size():
			grow.append(0.0)
		_layout()

	func _node_pos(i: int) -> Vector2:
		var n := maxi(1, titles.size() - 1)
		var x := lerpf(70.0, size.x - 70.0, float(i) / n)
		var y := size.y * 0.42 + sin(i * 2.1 + 0.4) * size.y * 0.17
		return Vector2(x, y)

	func _layout() -> void:
		curve.clear_points()
		curve.bake_interval = 6.0
		var n := titles.size()
		var dx := (size.x - 140.0) / maxf(1.0, n - 1)
		curve.add_point(_node_pos(0) - Vector2(56, -6), Vector2.ZERO, Vector2(20, 0))
		for i in n:
			var hnd := Vector2(dx * 0.45, 0)
			curve.add_point(_node_pos(i), -hnd, hnd)
		curve.add_point(_node_pos(n - 1) + Vector2(56, 6), Vector2(-20, 0), Vector2.ZERO)
		baked = curve.get_baked_points()
		node_off.clear()
		for i in n:
			node_off.append(curve.get_closest_offset(_node_pos(i)))
		if not node_off.is_empty():
			car_off = node_off[sel]
		queue_redraw()

	func _hit(p: Vector2) -> int:
		for i in titles.size():
			if p.distance_to(_node_pos(i)) < 44.0:
				return i
		return -1

	func _gui_input(ev: InputEvent) -> void:
		if ev is InputEventMouseMotion:
			var h := _hit(ev.position)
			hover = h if h >= 0 and h <= done else -1
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if hover >= 0 else Control.CURSOR_ARROW
		elif ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			var h := _hit(ev.position)
			if h >= 0 and h <= done:
				picked.emit(h)
				accept_event()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_EXIT:
			hover = -1

	func _process(delta: float) -> void:
		t += delta
		if not node_off.is_empty():
			var to: float = node_off[sel]
			car_off = lerpf(car_off, to, 1.0 - exp(-5.0 * delta))
		for i in grow.size():
			var g := 1.0 if i == sel else (0.45 if i == hover else 0.0)
			grow[i] = lerpf(grow[i], g, 1.0 - exp(-12.0 * delta))
		queue_redraw()

	func _appear(i: int) -> float:
		var k := clampf((t - 0.15 - i * 0.12) / 0.45, 0.0, 1.0)
		# piccolo rimbalzo alla fine
		var c1 := 1.70158
		var c3 := c1 + 1.0
		return 1.0 + c3 * pow(k - 1.0, 3.0) + c1 * pow(k - 1.0, 2.0)

	func _draw() -> void:
		if baked.size() < 2:
			return
		var font := get_theme_default_font()
		var reach: float = node_off[mini(done, node_off.size() - 1)] if done < node_off.size() else curve.get_baked_length()
		var reveal := clampf(t / 0.9, 0.0, 1.0) * curve.get_baked_length()
		var road := _part(0.0, reveal)
		# ombra, cordoli, asfalto
		var sh := PackedVector2Array()
		for p in road:
			sh.append(p + Vector2(0, 7))
		if road.size() >= 2:
			draw_polyline(sh, Color(0, 0, 0, 0.35), 46.0, true)
			draw_polyline(road, Color("e9edf2"), 44.0, true)
			_dashes(road, 44.0, 16.0, Color("e53935"), 0.0)
			draw_polyline(road, Color("2b2f3a"), 34.0, true)
			# mezzeria: scorre sulla parte già fatta, ferma e spenta su quella da fare
			var a := _part(0.0, minf(reach, reveal))
			if a.size() >= 2:
				draw_polyline(a, Color("ffd23f", 0.16), 12.0, true)
				_dashes(a, 3.0, 14.0, Color("ffd23f"), -t * 40.0)
			var b := _part(reach, reveal)
			if b.size() >= 2:
				_dashes(b, 3.0, 14.0, Color(1, 1, 1, 0.18), 0.0)
		# medaglioni
		for i in titles.size():
			var e := _appear(i)
			if e <= 0.001:
				continue
			_medal(i, _node_pos(i), e, font)
		# macchinina sopra il capitolo scelto
		if t > 0.6:
			var a := clampf((t - 0.6) / 0.3, 0.0, 1.0)
			var p := curve.sample_baked(car_off)
			var p2 := curve.sample_baked(minf(car_off + 8.0, curve.get_baked_length()))
			var moving := absf(car_off - float(node_off[sel]))
			var bob := sin(t * 6.0) * 2.0 + (sin(t * 30.0) * 1.5 if moving > 4.0 else 0.0)
			var lift := 30.0 + 22.0 * float(grow[sel])
			var ang := clampf((p2 - p).angle(), -0.5, 0.5) * 0.5
			_car(p + Vector2(0, -lift + bob), ang, Color(1, 1, 1, a), moving > 4.0)

	func _part(from: float, to: float) -> PackedVector2Array:
		var out := PackedVector2Array()
		if to <= from:
			return out
		var step := 6.0
		var o := from
		while o < to:
			out.append(curve.sample_baked(o))
			o += step
		out.append(curve.sample_baked(to))
		return out

	func _dashes(pts: PackedVector2Array, width: float, seg: float, col: Color, shift: float) -> void:
		var acc := fposmod(shift, seg * 2.0)
		for k in range(1, pts.size()):
			var a := pts[k - 1]
			var b := pts[k]
			var l := a.distance_to(b)
			var mid := acc + l * 0.5
			if fposmod(mid, seg * 2.0) < seg:
				draw_line(a, b, col, width)
			acc += l

	func _medal(i: int, c: Vector2, e: float, font: Font) -> void:
		var unlocked := i <= done
		var is_done := i < done
		var col: Color = cols[i] if unlocked else Color("4a4f5a")
		var g: float = grow[i]
		var r := (30.0 + 8.0 * g) * e
		if unlocked and not is_done:
			# capitolo da giocare: onde che si allargano
			for k in 2:
				var ph := fmod(t * 0.8 + k * 0.5, 1.0)
				draw_arc(c, r + 4.0 + ph * 26.0, 0, TAU, 48, Color(col.lightened(0.3), 0.55 * (1.0 - ph)), 3.0, true)
		if i == sel:
			draw_circle(c, r + 12.0, Color(col, 0.18))
			var rot := t * 1.2
			for k in 12:
				var a := rot + k * TAU / 12.0
				draw_arc(c, r + 8.0, a, a + TAU / 24.0, 6, Color(1, 1, 1, 0.7), 3.0, true)
		draw_circle(c + Vector2(0, 5), r, Color(0, 0, 0, 0.4))
		draw_circle(c, r, col.darkened(0.3))
		draw_circle(c + Vector2(0, -2), r - 3.0, col)
		draw_arc(c + Vector2(0, -2), r - 8.0, PI * 1.1, PI * 1.7, 16, Color(1, 1, 1, 0.35), 4.0, true)
		draw_arc(c, r, 0, TAU, 48, Color(1, 1, 1, 0.85 if unlocked else 0.25), 3.0, true)
		if unlocked:
			var num := str(i + 1)
			var fs := int(30 + 6 * g)
			var w := font.get_string_size(num, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var pos := c + Vector2(-w * 0.5, fs * 0.34 - 2)
			draw_string_outline(font, pos, num, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 6, Color(0, 0, 0, 0.35))
			draw_string(font, pos, num, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
		else:
			_padlock(c, r * 0.45)
		if is_done:
			# stellina d'oro: capitolo superato
			var sc := c + Vector2(r * 0.72, -r * 0.72)
			var tw := 1.0 + 0.12 * sin(t * 4.0 + i)
			draw_circle(sc, 13.0 * tw, Color("8a5a00"))
			_star(sc, 10.0 * tw, Color("ffd23f"))
		# nome del capitolo sotto
		var fs2 := 15
		var title: String = titles[i]
		var tw2 := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2).x
		var tp := c + Vector2(-tw2 * 0.5, r + 30.0)
		var tc := Color.WHITE if unlocked else Color(1, 1, 1, 0.4)
		draw_string_outline(font, tp, title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2, 5, Color(0, 0, 0, 0.6 * e))
		draw_string(font, tp, title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2, Color(tc, tc.a * e))

	func _padlock(c: Vector2, s: float) -> void:
		var w := Color(1, 1, 1, 0.75)
		draw_arc(c + Vector2(0, -s * 0.25), s * 0.55, PI, TAU, 16, w, s * 0.22, true)
		draw_rect(Rect2(c + Vector2(-s * 0.8, -s * 0.25), Vector2(s * 1.6, s * 1.2)), w)
		draw_circle(c + Vector2(0, s * 0.25), s * 0.2, Color("4a4f5a"))

	func _star(c: Vector2, s: float, col: Color) -> void:
		var pts := PackedVector2Array()
		for k in 10:
			var a := -PI * 0.5 + k * PI / 5.0
			pts.append(c + Vector2(cos(a), sin(a)) * (s if k % 2 == 0 else s * 0.45))
		draw_colored_polygon(pts, col)

	func _car(o: Vector2, ang: float, mod: Color, moving: bool) -> void:
		draw_set_transform(o, ang, Vector2.ONE)
		var s := 22.0
		var body := Color("ff8a1f") * mod
		var ink := Color("1a1d24") * mod
		if moving:
			for k in 3:
				draw_line(Vector2(-s * 1.3 - k * 6, -s * 0.1 + k * 5 - 5), Vector2(-s * 1.9 - k * 6, -s * 0.1 + k * 5 - 5), Color(1, 1, 1, 0.5 * mod.a), 2.0)
		draw_circle(Vector2(0, s * 0.55), s * 0.9, Color(0, 0, 0, 0.2 * mod.a))
		var pts := PackedVector2Array([Vector2(-1.0, 0.15) * s, Vector2(-0.95, -0.2) * s, Vector2(-0.55, -0.25) * s,
			Vector2(-0.3, -0.58) * s, Vector2(0.25, -0.58) * s, Vector2(0.55, -0.22) * s,
			Vector2(1.0, -0.12) * s, Vector2(1.02, 0.15) * s])
		draw_colored_polygon(pts, body)
		draw_colored_polygon(PackedVector2Array([Vector2(-0.22, -0.48) * s, Vector2(0.2, -0.48) * s,
			Vector2(0.4, -0.24) * s, Vector2(-0.38, -0.24) * s]), Color("9fe3ff") * mod)
		draw_line(Vector2(-0.95, -0.2) * s, Vector2(-1.05, -0.48) * s, ink, 3.0)
		draw_line(Vector2(-1.2, -0.48) * s, Vector2(-0.8, -0.48) * s, ink, 3.0)
		for wx in [-0.58, 0.6]:
			var wc := Vector2(wx, 0.18) * s
			draw_circle(wc, s * 0.27, ink)
			draw_circle(wc, s * 0.11, Color("c0c6d0") * mod)
			var sp := t * 14.0
			draw_line(wc - Vector2(cos(sp), sin(sp)) * s * 0.2, wc + Vector2(cos(sp), sin(sp)) * s * 0.2, Color("c0c6d0") * mod, 1.5)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Stelline dei capitoli superati, in alto a destra.
class StarRow extends Control:
	var total := 5
	var filled := 0
	var t := 0.0

	func _init() -> void:
		custom_minimum_size = Vector2(5 * 34 + 24, 48)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(delta: float) -> void:
		t += delta
		queue_redraw()

	func _ready() -> void:
		custom_minimum_size.x = total * 34 + 24

	func _draw() -> void:
		var pill := StyleBoxFlat.new()
		pill.bg_color = Color(0, 0, 0, 0.35)
		pill.border_color = Color("ffd23f", 0.35)
		pill.set_border_width_all(1)
		pill.set_corner_radius_all(24)
		draw_style_box(pill, Rect2(Vector2.ZERO, size))
		for i in total:
			var c := Vector2(12 + 17 + i * 34, size.y * 0.5)
			var on := i < filled
			var pop := clampf((t - 0.4 - i * 0.12) / 0.3, 0.0, 1.0)
			var s := 13.0 * (1.0 + 0.4 * sin(pop * PI)) if on else 13.0
			if on:
				s *= 1.0 + 0.06 * sin(t * 3.0 + i)
			var pts := PackedVector2Array()
			for k in 10:
				var a := -PI * 0.5 + k * PI / 5.0
				pts.append(c + Vector2(cos(a), sin(a)) * (s if k % 2 == 0 else s * 0.45))
			draw_colored_polygon(pts, Color("ffd23f") if on and pop > 0.0 else Color(1, 1, 1, 0.15))


## Etichetta a pillola con una piccola icona: "flag" (traguardo) o "road" (pista).
class Pill extends Control:
	var text := "":
		set(v):
			text = v
			_fit()
	var col := Color.WHITE:
		set(v):
			col = v
			queue_redraw()
	var icon := "flag"

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _fit() -> void:
		var w := get_theme_default_font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
		custom_minimum_size = Vector2(w + 58, 38)
		queue_redraw()

	func _draw() -> void:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(col, 0.14)
		sb.border_color = Color(col, 0.6)
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(19)
		draw_style_box(sb, Rect2(Vector2.ZERO, size))
		var c := Vector2(22, size.y * 0.5)
		if icon == "flag":
			draw_line(c + Vector2(-6, 9), c + Vector2(-6, -10), col, 2.0)
			for yy in 2:
				for xx in 3:
					if (xx + yy) % 2 == 0:
						draw_rect(Rect2(c + Vector2(-5 + xx * 4, -10 + yy * 4), Vector2(4, 4)), col)
			draw_rect(Rect2(c + Vector2(-5, -10), Vector2(12, 8)), col, false, 1.0)
		else:
			draw_line(c + Vector2(-8, 9), c + Vector2(-3, -9), col, 2.0)
			draw_line(c + Vector2(8, 9), c + Vector2(3, -9), col, 2.0)
			draw_line(c + Vector2(0, 6), c + Vector2(0, 2), col, 2.0)
			draw_line(c + Vector2(0, -2), c + Vector2(0, -6), col, 2.0)
		var font := get_theme_default_font()
		draw_string(font, Vector2(40, size.y * 0.5 + 17 * 0.36), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color.WHITE)


## Pulsante grande che "respira" e luccica: per partire.
class PulseButton extends Button:
	var caption := ""
	var col := Color("43a047")
	var t := 0.0
	var hot := 0.0

	func _init() -> void:
		flat = true
		focus_mode = Control.FOCUS_NONE
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _process(delta: float) -> void:
		t += delta
		hot = move_toward(hot, 1.0 if is_hovered() else 0.0, delta * 6.0)
		pivot_offset = size * 0.5
		var s := 1.0 + 0.03 * sin(t * 4.0) + 0.04 * hot
		if is_hovered() and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			s = 0.96
		scale = Vector2(s, s)
		queue_redraw()

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size - Vector2(0, 6))
		var side := StyleBoxFlat.new()
		side.bg_color = col.darkened(0.45)
		side.set_corner_radius_all(18)
		draw_style_box(side, Rect2(r.position + Vector2(0, 6), r.size))
		var top := StyleBoxFlat.new()
		top.bg_color = col.lightened(0.12 * hot)
		top.set_corner_radius_all(18)
		top.border_color = col.lightened(0.4)
		top.border_width_top = 3
		top.shadow_color = Color(col, 0.45 + 0.3 * hot)
		top.shadow_size = int(10 + 10 * hot)
		draw_style_box(top, r)
		# riflesso che passa ogni tanto
		var ph := fmod(t * 0.45, 1.0)
		if ph < 0.35:
			var x := r.position.x - 40.0 + (r.size.x + 80.0) * (ph / 0.35)
			draw_colored_polygon(PackedVector2Array([Vector2(x, r.position.y + 4), Vector2(x + 26, r.position.y + 4),
				Vector2(x + 6, r.end.y - 4), Vector2(x - 20, r.end.y - 4)]), Color(1, 1, 1, 0.22))
		var font := get_theme_default_font()
		var fs := 28
		var tw := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var x0 := (r.size.x - tw - 34.0) * 0.5
		var y := r.size.y * 0.5 + fs * 0.36
		draw_string_outline(font, Vector2(x0, y), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 6, Color(0, 0, 0, 0.3))
		draw_string(font, Vector2(x0, y), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
		# freccia che spinge in avanti
		var ax := x0 + tw + 26.0 + 3.0 * sin(t * 6.0)
		var ay := r.size.y * 0.5
		draw_colored_polygon(PackedVector2Array([Vector2(ax - 8, ay - 11), Vector2(ax + 8, ay), Vector2(ax - 8, ay + 11)]), Color.WHITE)


## Sfondo e cornice comuni alle schermate di Storia e Torneo.
class Screen:
	static func background(parent: Control, tint: Color) -> void:
		var bg := ColorRect.new()
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sm := ShaderMaterial.new()
		var sh := Shader.new()
		sh.code = """
shader_type canvas_item;
uniform vec3 tint;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
void fragment() {
	vec2 uv = UV;
	vec2 c = uv - vec2(0.75 + sin(TIME * 0.15) * 0.06, 0.2 + cos(TIME * 0.11) * 0.04);
	float g = 1.0 - clamp(length(c) * 1.2, 0.0, 1.0);
	vec3 col = mix(vec3(0.03, 0.04, 0.06), tint, g * 0.85);
	col += step(0.5, fract((uv.x + uv.y) * 18.0 - TIME * 0.2)) * 0.016;
	// luci sfocate che salgono piano
	vec2 p = uv * vec2(1.78, 1.0) * 7.0;
	p.y += TIME * 0.18;
	vec2 cell = floor(p);
	vec2 f = fract(p) - 0.5;
	float h = hash(cell);
	vec2 off = vec2(hash(cell + 3.1), hash(cell + 7.7)) - 0.5;
	float rad = 0.06 + h * 0.12;
	float d = length(f - off * 0.5);
	float b = smoothstep(rad, rad * 0.3, d) * step(0.6, h) * (0.55 + 0.45 * sin(TIME * (1.0 + h * 2.0) + h * 30.0));
	col += (tint * 0.6 + vec3(0.08)) * b * 0.55;
	col *= 1.0 - 0.4 * pow(length(uv - 0.5) * 1.25, 2.0);
	COLOR = vec4(col, 1.0);
}
"""
		sm.shader = sh
		sm.set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))
		bg.material = sm
		parent.add_child(bg)

	static func frame(parent: Control, title: String, sub: String) -> VBoxContainer:
		var margin := MarginContainer.new()
		margin.set_anchors_preset(Control.PRESET_FULL_RECT)
		for side in ["left", "right", "top", "bottom"]:
			margin.add_theme_constant_override("margin_" + side, 24)
		parent.add_child(margin)
		var root := VBoxContainer.new()
		root.add_theme_constant_override("separation", 18)
		margin.add_child(root)
		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 16)
		root.add_child(top)
		top.add_child(UI.home_button(58))
		var tv := VBoxContainer.new()
		tv.add_theme_constant_override("separation", 0)
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top.add_child(tv)
		var t := Label.new()
		t.text = title
		t.add_theme_font_size_override("font_size", 40)
		t.add_theme_constant_override("outline_size", 8)
		t.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.45))
		tv.add_child(t)
		var s := Label.new()
		s.text = sub
		s.add_theme_color_override("font_color", Color("9fc3e8"))
		tv.add_child(s)
		# il titolo entra in dissolvenza
		tv.modulate.a = 0.0
		var tw := tv.create_tween()
		tw.tween_property(tv, "modulate:a", 1.0, 0.4).set_delay(0.1)
		return root
