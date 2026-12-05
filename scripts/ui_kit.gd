extends RefCounted
## Piccoli controlli disegnati a mano per i menu: interruttore ON/OFF, pulsanti a icona,
## cartello di divieto e stile degli slider.

const ORANGE := Color("ff8a1f")
const GREEN := Color("2ecc71")
const RED := Color("e53935")


## Cartello di divieto: cerchio rosso con la barra obliqua.
static func draw_ban(ci: CanvasItem, c: Vector2, r: float) -> void:
	ci.draw_circle(c, r, Color.WHITE)
	ci.draw_arc(c, r * 0.84, 0, TAU, 48, RED, r * 0.24, true)
	var d := Vector2(cos(PI * 0.25), sin(PI * 0.25)) * r * 0.72
	ci.draw_line(c - d, c + d, RED, r * 0.24, true)


static var _knob: Texture2D
static var _knob_hi: Texture2D


static func _circle_tex(d: int, col: Color, ring: Color) -> Texture2D:
	var img := Image.create(d, d, false, Image.FORMAT_RGBA8)
	var c := (d - 1) * 0.5
	for y in d:
		for x in d:
			var dist := Vector2(x - c, y - c).length()
			var a := clampf(c - dist + 0.5, 0.0, 1.0)
			var px := col if dist < c - 3.0 else ring
			img.set_pixel(x, y, Color(px, px.a * a))
	return ImageTexture.create_from_image(img)


## Slider grosso e morbido: binario scuro, parte piena colorata, pomello bianco.
static func style_slider(sl: HSlider, col := ORANGE) -> void:
	if _knob == null:
		_knob = _circle_tex(30, Color.WHITE, col.darkened(0.1))
		_knob_hi = _circle_tex(34, Color.WHITE, col.lightened(0.2))
	var track := StyleBoxFlat.new()
	track.bg_color = Color("0c131c")
	track.set_corner_radius_all(6)
	track.content_margin_top = 6
	track.content_margin_bottom = 6
	track.border_color = Color(1, 1, 1, 0.06)
	track.set_border_width_all(1)
	var fill := StyleBoxFlat.new()
	fill.bg_color = col
	fill.set_corner_radius_all(6)
	fill.content_margin_top = 6
	fill.content_margin_bottom = 6
	var fill_hi := fill.duplicate()
	fill_hi.bg_color = col.lightened(0.15)
	sl.add_theme_stylebox_override("slider", track)
	sl.add_theme_stylebox_override("grabber_area", fill)
	sl.add_theme_stylebox_override("grabber_area_highlight", fill_hi)
	sl.add_theme_icon_override("grabber", _knob)
	sl.add_theme_icon_override("grabber_highlight", _knob_hi)
	sl.add_theme_icon_override("grabber_disabled", _knob)


## Interruttore a pillola con scritta ON / OFF e pomello che scorre.
class Switch extends Button:
	var k := 0.0

	func _init() -> void:
		toggle_mode = true
		flat = true
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(96, 42)
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _ready() -> void:
		k = 1.0 if button_pressed else 0.0

	func _process(delta: float) -> void:
		var to := 1.0 if button_pressed else 0.0
		if absf(k - to) > 0.001:
			k = move_toward(k, to, delta * 7.0)
			queue_redraw()

	func _draw() -> void:
		var h := minf(size.y, 42.0)
		var r := Rect2(Vector2(0, (size.y - h) * 0.5), Vector2(size.x, h))
		var e := k * k * (3.0 - 2.0 * k)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color("2a3746").lerp(GREEN, e)
		sb.set_corner_radius_all(int(h * 0.5))
		sb.border_color = Color(0, 0, 0, 0.35)
		sb.set_border_width_all(2)
		draw_style_box(sb, r)
		var font := ThemeDB.fallback_font
		var fs := 15
		var ty := r.position.y + h * 0.5 + fs * 0.36
		draw_string(font, Vector2(r.position.x + 14, ty), "ON", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, e))
		draw_string(font, Vector2(r.end.x - 46, ty), "OFF", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.55 * (1.0 - e)))
		var kr := h * 0.5 - 5.0
		var kx := lerpf(r.position.x + h * 0.5, r.end.x - h * 0.5, e)
		var kc := Vector2(kx, r.position.y + h * 0.5)
		draw_circle(kc + Vector2(0, 2), kr, Color(0, 0, 0, 0.3))
		draw_circle(kc, kr, Color.WHITE)


## Tasto "casa" che riporta al menu principale (prima salva, se serve).
static func home_button(d := 56.0, save_first := false) -> IconButton:
	var b := IconButton.new("home", d)
	b.tooltip_text = "Menu principale"
	b.pressed.connect(func():
		if save_first:
			Game.save_game()
		Game.go("res://scenes/main_menu.tscn"))
	return b


## Pulsante tondo con un'icona disegnata: "gear", "left", "right", "home", "news" (megafono).
class IconButton extends Button:
	var kind := "gear"
	var badge := false        # pallino rosso (c'è qualcosa di nuovo)
	var hot := 0.0
	var tint := Color("1c2733")
	var spin := 0.0

	func _init(p_kind := "gear", d := 56.0) -> void:
		kind = p_kind
		flat = true
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(d, d)
		size = custom_minimum_size
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _process(delta: float) -> void:
		var to := 1.0 if is_hovered() else 0.0
		hot = move_toward(hot, to, delta * 6.0)
		if kind == "gear" or kind == "home" or kind == "news":
			spin += delta * (hot * 2.0 if kind == "gear" else 1.0)
		queue_redraw()

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.5 - 2.0
		if button_pressed or (is_hovered() and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)):
			c.y += 2.0
		draw_circle(c + Vector2(0, 3), r, Color(0, 0, 0, 0.4))
		draw_circle(c, r, tint.lerp(ORANGE, hot * 0.85))
		draw_arc(c, r - 1.0, 0, TAU, 40, Color(1, 1, 1, 0.18 + hot * 0.3), 2.0, true)
		var w := Color.WHITE
		match kind:
			"gear":
				var pts := PackedVector2Array()
				var teeth := 8
				for i in teeth * 4:
					var a := spin + i * TAU / (teeth * 4) - TAU / (teeth * 8)
					var out := (i % 4) < 2
					pts.append(c + Vector2(cos(a), sin(a)) * r * (0.62 if out else 0.47))
				draw_colored_polygon(pts, w)
				draw_circle(c, r * 0.2, tint.lerp(ORANGE, hot * 0.85))
			"close":
				var q := r * 0.32
				draw_line(c + Vector2(-q, -q), c + Vector2(q, q), w, r * 0.16, true)
				draw_line(c + Vector2(q, -q), c + Vector2(-q, q), w, r * 0.16, true)
			"left", "right":
				var s := -1.0 if kind == "left" else 1.0
				var p := PackedVector2Array([c + Vector2(-0.18 * s, -0.42) * r, c + Vector2(0.3 * s, 0.0) * r,
					c + Vector2(-0.18 * s, 0.42) * r])
				draw_polyline(p, w, r * 0.2, true)
			"news":
				# megafono: campana, impugnatura e onde che escono (più vivaci con le novità)
				var wig := sin(spin * 7.0) * 0.06 * (1.0 if badge else hot)
				var o := c + Vector2(-0.08, 0.02) * r
				var ax := Vector2.from_angle(-0.32 + wig)
				var up := ax.orthogonal()
				var bell := PackedVector2Array([o - ax * r * 0.42 + up * r * 0.13, o + ax * r * 0.28 + up * r * 0.4,
					o + ax * r * 0.28 - up * r * 0.4, o - ax * r * 0.42 - up * r * 0.13])
				draw_colored_polygon(bell, w)
				draw_line(o - ax * r * 0.42, o - ax * r * 0.58, w, r * 0.26, true)
				draw_line(o - ax * r * 0.18 - up * r * 0.12, o - ax * r * 0.26 - up * r * 0.42, w, r * 0.13, true)
				for i in 2:
					var ph := fmod(spin * 0.9 + i * 0.5, 1.0)
					var rr := r * (0.36 + ph * 0.3)
					var al := (0.9 if badge or hot > 0.1 else 0.55) * (1.0 - ph)
					draw_arc(o + ax * r * 0.2, rr, ax.angle() - 0.55, ax.angle() + 0.55, 12, Color(1, 1, 1, al), r * 0.08, true)
			"home":
				# casetta: tetto a punta, muri, porta; sul passaggio del mouse il camino fuma
				var bob := sin(spin * 3.0) * hot * r * 0.04
				var o := c + Vector2(0, r * 0.05 + bob)
				var roof := PackedVector2Array([o + Vector2(-0.62, -0.02) * r, o + Vector2(0.0, -0.58) * r,
					o + Vector2(0.62, -0.02) * r])
				draw_rect(Rect2(o + Vector2(0.24, -0.5) * r, Vector2(0.14, 0.3) * r), w)
				draw_rect(Rect2(o + Vector2(-0.42, -0.08) * r, Vector2(0.84, 0.54) * r), w)
				draw_polyline(roof, w, r * 0.13, true)
				draw_colored_polygon(roof, w)
				var bg := tint.lerp(ORANGE, hot * 0.85)
				draw_rect(Rect2(o + Vector2(-0.11, 0.12) * r, Vector2(0.22, 0.34) * r), bg)
				for i in 3:
					var ph := fmod(spin * 0.8 + i / 3.0, 1.0)
					var sp := o + Vector2(0.31 + ph * 0.12, -0.6 - ph * 0.42) * r
					draw_circle(sp, r * (0.05 + ph * 0.07), Color(1, 1, 1, hot * 0.6 * (1.0 - ph)))
		if badge:
			var bc := c + Vector2(r * 0.72, -r * 0.72)
			draw_circle(bc, r * 0.26 + sin(spin * 5.0) * 1.0, Color("e53935"))
			draw_arc(bc, r * 0.26, 0, TAU, 20, Color.WHITE, 2.0, true)
