extends Control
## Primo avvio: il giocatore sceglie nome e icona, poi parte il tutorial (montaggio guidato in officina).

const Story = preload("res://scripts/story.gd")
const Profile = preload("res://scripts/profile.gd")

var name_in: LineEdit
var err_l: Label
var go_btn: Button
var picks: Array = []
var avatar := 0


func _ready() -> void:
	theme = Game.get_theme()
	avatar = randi() % Profile.AVATARS.size()
	Story.Screen.background(self, Color("153a5c"))
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(cc)
	var card := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.07, 0.11, 0.9)
	sb.set_corner_radius_all(26)
	sb.set_border_width_all(2)
	sb.border_width_top = 6
	sb.border_color = Color("ff8a1f")
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 20
	for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
		sb.set_content_margin(side, 34)
	card.add_theme_stylebox_override("panel", sb)
	card.custom_minimum_size = Vector2(640, 0)
	cc.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	card.add_child(v)

	var big := BigAvatar.new()
	big.custom_minimum_size = Vector2(0, 110)
	big.owner_screen = self
	v.add_child(big)
	var t := Label.new()
	t.text = "BENVENUTO, PILOTA!"
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_font_size_override("font_size", 36)
	t.add_theme_constant_override("outline_size", 8)
	t.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.45))
	v.add_child(t)
	var s := Label.new()
	s.text = "Come ti chiami? Il tuo nome comparirà nelle classifiche."
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	s.add_theme_color_override("font_color", Color("9fc3e8"))
	v.add_child(s)

	name_in = LineEdit.new()
	name_in.placeholder_text = "Il tuo nome da pilota"
	name_in.max_length = Profile.NAME_MAX
	name_in.alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_in.custom_minimum_size = Vector2(0, 60)
	name_in.add_theme_font_size_override("font_size", 28)
	var ns := StyleBoxFlat.new()
	ns.bg_color = Color("0c131c")
	ns.set_corner_radius_all(16)
	ns.set_border_width_all(2)
	ns.border_color = Color(1, 1, 1, 0.15)
	ns.content_margin_left = 16
	ns.content_margin_right = 16
	name_in.add_theme_stylebox_override("normal", ns)
	var nf := ns.duplicate()
	nf.border_color = Color("ff8a1f")
	name_in.add_theme_stylebox_override("focus", nf)
	name_in.text_changed.connect(func(_x): _validate(false))
	name_in.text_submitted.connect(func(_x): _confirm())
	v.add_child(name_in)
	err_l = Label.new()
	err_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	err_l.add_theme_font_size_override("font_size", 17)
	err_l.custom_minimum_size.y = 26
	v.add_child(err_l)

	var al := Label.new()
	al.text = "Scegli la tua icona"
	al.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	al.add_theme_color_override("font_color", Color("cfd8e6"))
	v.add_child(al)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	for i in Profile.AVATARS.size():
		var b := AvatarPick.new()
		b.idx = i
		b.screen = self
		b.pressed.connect(func():
			avatar = i
			for p in picks:
				p.queue_redraw())
		row.add_child(b)
		picks.append(b)

	var bh := HBoxContainer.new()
	bh.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(bh)
	go_btn = Story.PulseButton.new()
	go_btn.caption = "INIZIA"
	go_btn.col = Color("ff8a1f")
	go_btn.custom_minimum_size = Vector2(260, 64)
	go_btn.pressed.connect(_confirm)
	bh.add_child(go_btn)
	name_in.grab_focus.call_deferred()
	_validate(false)


func _validate(show_empty: bool) -> bool:
	var raw := name_in.text
	if raw.strip_edges() == "" and not show_empty:
		err_l.text = ""
		go_btn.modulate.a = 0.5
		return false
	var why := Profile.check_name(raw)
	if why == "":
		err_l.text = "Nome disponibile ✓"
		err_l.add_theme_color_override("font_color", Color("6ee07a"))
		go_btn.modulate.a = 1.0
		return true
	err_l.text = why
	err_l.add_theme_color_override("font_color", Color("ff7a70"))
	go_btn.modulate.a = 0.5
	return false


func _confirm() -> void:
	if not _validate(true):
		return
	Game.player_name = name_in.text.strip_edges()
	Game.avatar = avatar
	if Game.is_admin():
		# account per le prove: tutto sbloccato, niente tutorial
		Game.apply_admin()
	Game.save_game()
	# dopo il nome parte il tutorial: Mastro Volt aspetta nel garage
	if not Game.tutorial_done:
		Game.tut_step = "garage"
		Game.save_game()
	Game.go("res://scenes/main_menu.tscn" if Game.tut_step == "done" else "res://scenes/garage.tscn")


## Casco grande in alto: quello scelto, che dondola.
class BigAvatar extends Control:
	var owner_screen
	var t := 0.0

	func _process(delta: float) -> void:
		t += delta
		queue_redraw()

	func _draw() -> void:
		var c := Vector2(size.x * 0.5, size.y * 0.5 + sin(t * 2.0) * 4.0)
		for k in 3:
			var ph := fmod(t * 0.6 + k / 3.0, 1.0)
			draw_arc(c, 46.0 + ph * 30.0, 0, TAU, 48, Color(1, 0.55, 0.12, 0.4 * (1.0 - ph)), 3.0, true)
		Profile.draw_avatar(self, c, 46.0, owner_screen.avatar)


## Casco piccolo da scegliere.
class AvatarPick extends Button:
	var idx := 0
	var screen

	func _init() -> void:
		flat = true
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(56, 56)
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _process(_d: float) -> void:
		queue_redraw()

	func _draw() -> void:
		var on: bool = screen.avatar == idx
		var c := size * 0.5
		if on:
			draw_circle(c, 28.0, Color(1, 0.55, 0.12, 0.35))
		Profile.draw_avatar(self, c, 22.0 if on or is_hovered() else 19.0, idx)
