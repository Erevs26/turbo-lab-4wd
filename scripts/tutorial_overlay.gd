extends CanvasLayer
## Tutorial: velo scuro con un buco su quello che Mastro Volt sta spiegando, fumetto con il testo
## e pulsante AVANTI. Nei passi "tap" il buco lascia passare il tocco (es. "tocca il PC") e il passo
## finisce quando la schermata chiama next(). In alto a destra "Salta tutorial".
##
## Passo: {"text": String, "mood": String, "hole": Callable -> Rect2 (vuoto = niente buco),
##         "tap": bool, "enter": Callable, "anchor": Callable -> Vector2 (fumetto attaccato a un punto
##         dello schermo, senza ritratto: per il Mastro Volt 3D che sta nella scena), "dim": float}

signal step_changed(i: int)
signal finished
signal skipped

const Buddy = preload("res://scripts/mech_buddy.gd")

var steps: Array = []
var idx := -1
var root: Control
var veil: Veil
var card: PanelContainer
var text_l: RichTextLabel
var name_l: Label
var next_b: Button
var count_l: Label
var portrait: Buddy
var skip_b: Button
var confirm: ConfirmationDialog
var _chars := 0.0
var _t := 0.0
var _anchor_pos := Vector2.INF


func _init() -> void:
	layer = 60


func _ready() -> void:
	root = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = Game.get_theme()
	add_child(root)
	veil = Veil.new()
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(veil)

	portrait = Buddy.new()
	portrait.show_bubble = false
	portrait.bubble_left = false
	portrait.char_h = 210
	portrait.custom_minimum_size = Vector2(170, 230)
	portrait.size = Vector2(170, 230)
	root.add_child(portrait)

	card = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("fdfbf7")
	sb.set_corner_radius_all(20)
	sb.set_border_width_all(3)
	sb.border_color = Color("ff8a1f")
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 14
	sb.set_content_margin_all(18)
	sb.content_margin_top = 14
	card.add_theme_stylebox_override("panel", sb)
	card.custom_minimum_size = Vector2(520, 0)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	card.add_child(v)
	var top := HBoxContainer.new()
	v.add_child(top)
	name_l = Label.new()
	name_l.text = "MASTRO VOLT"
	name_l.add_theme_font_size_override("font_size", 16)
	name_l.add_theme_color_override("font_color", Color("d9661a"))
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(name_l)
	count_l = Label.new()
	count_l.add_theme_font_size_override("font_size", 14)
	count_l.add_theme_color_override("font_color", Color("8a94a3"))
	top.add_child(count_l)
	text_l = RichTextLabel.new()
	text_l.bbcode_enabled = true
	text_l.fit_content = true
	text_l.scroll_active = false
	text_l.custom_minimum_size = Vector2(484, 0)
	text_l.add_theme_font_size_override("normal_font_size", 21)
	text_l.add_theme_font_size_override("bold_font_size", 21)
	text_l.add_theme_color_override("default_color", Color("1f2d3d"))
	text_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(text_l)
	var bh := HBoxContainer.new()
	bh.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(bh)
	next_b = Button.new()
	next_b.text = "AVANTI ►"
	next_b.custom_minimum_size = Vector2(170, 50)
	next_b.pressed.connect(_on_next)
	bh.add_child(next_b)

	skip_b = Button.new()
	skip_b.text = "Salta tutorial"
	skip_b.theme_type_variation = "CatButton"
	skip_b.custom_minimum_size = Vector2(150, 40)
	skip_b.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	skip_b.position = Vector2(-166, 12)
	skip_b.pressed.connect(func(): confirm.popup_centered())
	root.add_child(skip_b)
	confirm = ConfirmationDialog.new()
	confirm.title = "Saltare il tutorial?"
	confirm.dialog_text = "Mastro Volt non ti spiegherà più il gioco.\nPotrai comunque chiedergli aiuto in officina."
	confirm.ok_button_text = "Salta"
	confirm.cancel_button_text = "Continua"
	confirm.confirmed.connect(func():
		hide_all()
		skipped.emit())
	root.add_child(confirm)
	card.visible = false
	portrait.visible = false


## Fa partire una serie di passi.
func run(p_steps: Array) -> void:
	steps = p_steps
	idx = -1
	# prove: -- --tut-at=N parte dal passo N (solo la prima serie)
	var start := 0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--tut-at=") and not has_meta("jumped"):
			set_meta("jumped", true)
			start = clampi(int(a.substr(9)), 0, steps.size() - 1)
			for k in start:
				if steps[k].has("enter"):
					(steps[k]["enter"] as Callable).call()
	_go(start)


func next() -> void:
	_go(idx + 1)


func current() -> Dictionary:
	return steps[idx] if idx >= 0 and idx < steps.size() else {}


func hide_all() -> void:
	card.visible = false
	portrait.visible = false
	veil.visible = false
	skip_b.visible = false
	set_process(false)


func _go(i: int) -> void:
	if i >= steps.size():
		idx = steps.size()
		hide_all()
		finished.emit()
		return
	idx = i
	var st: Dictionary = steps[i]
	veil.visible = true
	card.visible = true
	skip_b.visible = true
	set_process(true)
	var txt := str(st.get("text", "")).replace("{name}", Game.player_name)
	text_l.text = txt
	text_l.visible_characters = 0
	_chars = 0.0
	count_l.text = str(st.get("count", ""))
	next_b.visible = not bool(st.get("tap", false))
	next_b.text = str(st.get("button", "AVANTI ►"))
	var anchored: bool = st.has("anchor")
	portrait.visible = not anchored and not bool(st.get("no_portrait", false))
	portrait.say(txt.substr(0, 1), str(st.get("mood", "ok")))
	portrait.set_mood(str(st.get("mood", "ok")))
	portrait._talking = true
	veil.dim = float(st.get("dim", 0.55))
	veil.tap = bool(st.get("tap", false))
	if st.has("enter"):
		(st["enter"] as Callable).call()
	step_changed.emit(i)
	_layout()


func _on_next() -> void:
	# primo tocco: mostra tutto il testo; secondo tocco: passo dopo
	if text_l.visible_characters >= 0 and text_l.visible_characters < text_l.get_total_character_count():
		text_l.visible_characters = -1
		return
	if not bool(current().get("tap", false)):
		next()


func _process(delta: float) -> void:
	_t += delta
	if text_l.visible_characters >= 0:
		_chars += delta * 42.0
		text_l.visible_characters = int(_chars)
		if _chars >= text_l.get_total_character_count():
			text_l.visible_characters = -1
	portrait._talking = text_l.visible_characters >= 0
	_layout()


func _layout() -> void:
	var st := current()
	if st.is_empty():
		return
	var vs := root.get_viewport_rect().size
	var hole := Rect2()
	if st.has("hole"):
		hole = (st["hole"] as Callable).call()
	veil.hole = hole
	veil.queue_redraw()
	card.reset_size()
	var cs := card.size
	if st.has("anchor"):
		# fumetto sopra la testa del Mastro Volt della scena
		var a: Vector2 = (st["anchor"] as Callable).call()
		var p := Vector2(a.x - cs.x * 0.5, a.y - cs.y - 18)
		p.x = clampf(p.x, 12, vs.x - cs.x - 12)
		p.y = clampf(p.y, 60, vs.y - cs.y - 12)
		if hole.size != Vector2.ZERO and Rect2(p, cs).intersects(hole.grow(10)):
			p.y = hole.end.y + 16 if hole.get_center().y < vs.y * 0.5 else hole.position.y - cs.y - 16
		card.position = p
		veil.tail_to = a
		veil.tail_from = Rect2(card.position, cs)
		return
	veil.tail_to = Vector2.INF
	# fumetto in basso, oppure in alto se il buco è in basso
	var low := hole.size == Vector2.ZERO or hole.get_center().y < vs.y * 0.55
	var total_w := cs.x + (portrait.size.x if portrait.visible else 0.0)
	var x0 := (vs.x - total_w) * 0.5
	if hole.size != Vector2.ZERO:
		# lontano dal buco anche in orizzontale, se c'è posto
		if hole.get_center().x < vs.x * 0.35:
			x0 = vs.x - total_w - 24
		elif hole.get_center().x > vs.x * 0.65:
			x0 = 24
	var y := vs.y - cs.y - 20 if low else 20.0
	if portrait.visible:
		portrait.position = Vector2(x0, (vs.y - portrait.size.y + 6) if low else y - 10)
		card.position = Vector2(x0 + portrait.size.x - 8, y if not low else vs.y - cs.y - 26)
	else:
		card.position = Vector2(x0, y)


## Velo scuro con il buco: dentro al buco il tocco passa (nei passi "tap").
class Veil extends Control:
	var hole := Rect2()
	var dim := 0.55
	var tap := false
	var t := 0.0
	var tail_to := Vector2.INF
	var tail_from := Rect2()

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _process(delta: float) -> void:
		t += delta
		queue_redraw()

	func _has_point(p: Vector2) -> bool:
		if tap and hole.size != Vector2.ZERO and hole.has_point(p):
			return false
		return true

	func _gui_input(ev: InputEvent) -> void:
		accept_event()

	func _draw() -> void:
		var col := Color(0.02, 0.03, 0.06, dim)
		if hole.size == Vector2.ZERO:
			draw_rect(Rect2(Vector2.ZERO, size), col)
		else:
			var h := hole
			draw_rect(Rect2(0, 0, size.x, h.position.y), col)
			draw_rect(Rect2(0, h.end.y, size.x, size.y - h.end.y), col)
			draw_rect(Rect2(0, h.position.y, h.position.x, h.size.y), col)
			draw_rect(Rect2(h.end.x, h.position.y, size.x - h.end.x, h.size.y), col)
			var pulse := 0.5 + 0.5 * sin(t * 5.0)
			var sb := StyleBoxFlat.new()
			sb.draw_center = false
			sb.set_corner_radius_all(14)
			sb.set_border_width_all(3 + int(pulse * 2.0))
			sb.border_color = Color(1.0, 0.6, 0.15, 0.7 + 0.3 * pulse)
			draw_style_box(sb, h.grow(4 + pulse * 4.0))
			if tap:
				# manina che tocca
				var c := h.get_center() + Vector2(h.size.x * 0.25, h.size.y * 0.25)
				var k := absf(sin(t * 3.0))
				var p := c + Vector2(18, 26) * k
				draw_circle(c, 10 + 14 * (1.0 - k), Color(1, 1, 1, 0.25 * (1.0 - k)))
				draw_circle(p, 13, Color(1, 1, 1, 0.95))
				draw_circle(p, 13, Color("ff8a1f"), false, 3.0)
		if tail_to != Vector2.INF:
			var c2 := tail_from.get_center()
			var base := Vector2(clampf(tail_to.x, tail_from.position.x + 30, tail_from.end.x - 30),
				tail_from.end.y - 2 if tail_to.y > tail_from.end.y else tail_from.position.y + 2)
			var tip := tail_to
			if tip.distance_to(base) > 140:
				tip = base + (tip - base).normalized() * 140
			draw_colored_polygon(PackedVector2Array([base + Vector2(-14, 0), base + Vector2(14, 0), tip]), Color("fdfbf7"))
			draw_line(base + Vector2(-14, 0), tip, Color("ff8a1f"), 3.0)
			draw_line(base + Vector2(14, 0), tip, Color("ff8a1f"), 3.0)
			c2 = c2
