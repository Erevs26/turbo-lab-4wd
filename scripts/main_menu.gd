extends Control

const MechBuddy = preload("res://scripts/mech_buddy.gd")
## Menu principale con sfondo in stile disegno tecnico.

func _ready() -> void:
	theme = Game.get_theme()
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	box.add_theme_constant_override("separation", 16)
	add_child(box)

	var title := Label.new()
	title.text = "TURBO LAB 4WD"
	title.add_theme_font_size_override("font_size", 64)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var sub := Label.new()
	sub.text = "Costruisci. Programma. Gareggia."
	sub.add_theme_font_size_override("font_size", 24)
	sub.add_theme_color_override("font_color", Color("9fc3e8"))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(sub)

	var spacer := Control.new()
	spacer.custom_minimum_size.y = 24
	box.add_child(spacer)

	_add_button(box, "GARAGE", func(): get_tree().change_scene_to_file("res://scenes/garage.tscn"))
	var ready := Game.car_ready()
	_add_button(box, "GARA", func():
		get_tree().change_scene_to_file("res://scenes/track_select.tscn" if ready else "res://scenes/garage.tscn"))
	if OS.get_name() != "Android" and OS.get_name() != "iOS":
		_add_button(box, "ESCI", func(): get_tree().quit())

	var status := Label.new()
	status.text = ("Macchina %d pronta per la gara" % (Game.active_slot + 1)) if ready else ("Macchina %d da completare: vai nel Garage" % (Game.active_slot + 1))
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.add_theme_color_override("font_color", Color("6ee07a") if ready else Color("ffd23f"))
	status.add_theme_font_size_override("font_size", 20)
	box.add_child(status)

	var version := Label.new()
	version.text = "Prototipo 0.9"
	version.add_theme_font_size_override("font_size", 14)
	version.add_theme_color_override("font_color", Color(1, 1, 1, 0.4))
	version.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	version.position -= Vector2(130, 30)
	add_child(version)


	# Mastro Volt saluta in basso a sinistra
	var buddy = MechBuddy.new()
	buddy.anchor_top = 1.0
	buddy.anchor_bottom = 1.0
	buddy.offset_left = 20
	buddy.offset_right = 440
	buddy.offset_top = -250
	buddy.offset_bottom = -10
	buddy.char_h = 200
	buddy.bubble_w = 260
	add_child(buddy)
	if ready:
		buddy.say("Ciao pilota! La macchina è pronta: andiamo a correre?", "happy")
	else:
		buddy.say("Ciao pilota! Io sono Mastro Volt. Vieni in officina a costruire la tua macchina!", "ok")


func _add_button(parent: Control, text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(320, 64)
	b.add_theme_font_size_override("font_size", 28)
	b.pressed.connect(cb)
	parent.add_child(b)


func _draw() -> void:
	var r := get_rect()
	draw_rect(Rect2(Vector2.ZERO, r.size), Color("1b4f8a"))
	var fine := Color(1, 1, 1, 0.06)
	var bold := Color(1, 1, 1, 0.14)
	var x := 0.0
	var i := 0
	while x < r.size.x:
		draw_line(Vector2(x, 0), Vector2(x, r.size.y), bold if i % 5 == 0 else fine, 1.0)
		x += 32.0
		i += 1
	var y := 0.0
	i = 0
	while y < r.size.y:
		draw_line(Vector2(0, y), Vector2(r.size.x, y), bold if i % 5 == 0 else fine, 1.0)
		y += 32.0
		i += 1
	# Sagoma tecnica della macchina sullo sfondo
	var c := r.size * Vector2(0.5, 0.82)
	var line := Color(1, 1, 1, 0.25)
	var body := PackedVector2Array([c + Vector2(-260, 30), c + Vector2(-230, -20), c + Vector2(120, -30), c + Vector2(260, 0), c + Vector2(260, 30), c + Vector2(-260, 30)])
	draw_polyline(body, line, 2.0)
	draw_arc(c + Vector2(-150, 34), 34, 0, TAU, 32, line, 2.0)
	draw_arc(c + Vector2(160, 34), 34, 0, TAU, 32, line, 2.0)
	draw_line(c + Vector2(-260, 90), c + Vector2(260, 90), line, 1.0)
	draw_string(ThemeDB.fallback_font, c + Vector2(-20, 110), "520 mm", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, line)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()
