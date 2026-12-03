extends Control
## Mastro Volt a figura intera, disegnato e animato: respira, sbatte gli occhi, parla nel fumetto,
## gesticola e cambia posa secondo l'umore (ok, happy, warn, bad, think, point).

signal finished_talking

const Mech3D = preload("res://scripts/mechanic3d.gd")

const SKIN := Color("f1c9a0")
const SKIN_D := Color("d9a87c")
const OVERALL := Color("1e5aa8")
const OVERALL_D := Color("174a8b")
const SHIRT := Color("ff8a1f")
const HAIR := Color("8a8f98")
const MUST := Color("6b4a2e")
const INK := Color("1f2d3d")
const BOOT := Color("3b2a20")

var mood := "ok"            # ok | happy | warn | bad | think | point
var text := ""              # testo del fumetto
var show_bubble := true
var bubble_w := 280.0       # larghezza massima del fumetto
var bubble_left := true     # fumetto a destra del personaggio (false = sopra)
var char_h := 200.0         # altezza del personaggio in pixel
var font_size := 17
var flip := false           # guarda a sinistra

var t := 0.0
var _chars := 0.0
var _blink := 0.0
var _next_blink := 2.0
var _jump := 0.0
var _arms := [0.25, 0.25, 0.2, 0.35]   # spalla dx, gomito dx, spalla sx, gomito sx (animati)
var _talking := false
# versione 3D (se c'è il modello): il personaggio è disegnato in una vista a parte
var _vp: SubViewport
var _m3: Mech3D
var _cam3: Camera3D


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if Mech3D.available():
		_setup_3d()


func _setup_3d() -> void:
	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.transparent_bg = true
	_vp.msaa_3d = Viewport.MSAA_4X
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_vp)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_CLEAR_COLOR
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("dfe8f5")
	e.ambient_light_energy = 0.55
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	_vp.add_child(env)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-35, 30, 0)
	key.light_energy = 1.25
	key.light_color = Color("fff3e4")
	_vp.add_child(key)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-20, 200, 0)
	rim.light_energy = 0.7
	rim.light_color = Color("9fd0ff")
	_vp.add_child(rim)
	_m3 = Mech3D.new()
	_vp.add_child(_m3)
	_cam3 = Camera3D.new()
	_cam3.fov = 24
	_cam3.position = Vector3(0, 0.98, 4.6)
	_vp.add_child(_cam3)
	_cam3.look_at(Vector3(0, 0.9, 0))
	_cam3.current = true


## Riquadro dove si disegna il personaggio 3D (piedi in basso, come quello disegnato).
func _rect3d() -> Rect2:
	var w := char_h * 0.78
	var h := char_h * 1.08
	var cx := 60.0 * char_h / 220.0 if bubble_left else size.x * 0.5
	return Rect2(Vector2(cx - w * 0.5, size.y - h), Vector2(w, h))


func _anim3d() -> String:
	if _talking:
		match mood:
			"happy":
				return "thumbs"
			"bad":
				return "sad"
			"point":
				return "point"
			"think", "warn":
				return "think"
		return "talk"
	match mood:
		"happy":
			return "happy" if _jump > 0.0 else "thumbs"
		"bad":
			return "sad"
		"warn", "think":
			return "think"
		"point":
			return "point"
	return "idle"


## Fa dire una frase a Mastro Volt (con effetto macchina da scrivere).
func say(p_text: String, p_mood := "") -> void:
	if p_mood != "":
		set_mood(p_mood)
	if p_text == text:
		return
	text = p_text
	_chars = 0.0
	_talking = text != ""


func set_mood(m: String) -> void:
	if m != mood and (m == "happy" or m == "bad"):
		_jump = 1.0
	mood = m


## Saltello di contentezza (o sobbalzo di spavento).
func hop() -> void:
	_jump = 1.0


func is_talking() -> bool:
	return _talking


func char_rect() -> Rect2:
	var s := char_h / 220.0
	var cx := 60.0 * s
	if not bubble_left:
		cx = size.x * 0.5
	return Rect2(position + Vector2(cx - 55 * s, size.y - char_h), Vector2(110 * s, char_h))


func _process(delta: float) -> void:
	t += delta
	_jump = maxf(0.0, _jump - delta * 2.2)
	_blink = maxf(0.0, _blink - delta)
	_next_blink -= delta
	if _next_blink <= 0.0:
		_blink = 0.14
		_next_blink = randf_range(2.0, 4.5)
	if _talking:
		_chars += delta * 38.0
		if _chars >= text.length():
			_chars = text.length()
			_talking = false
			finished_talking.emit()
	var target := _pose()
	for i in 4:
		_arms[i] = lerpf(_arms[i], target[i], minf(1.0, delta * 9.0))
	queue_redraw()


func _pose() -> Array:
	var sw := sin(t * 2.0) * 0.06
	match mood:
		"happy":
			return [2.5, 1.3, 2.75 + sin(t * 6.0) * 0.12, 0.25]     # pollice su + chiave alzata
		"warn":
			return [2.55, 2.05, 0.3 + sw, 0.4]                       # si gratta la testa
		"bad":
			return [2.6, 2.1, 2.6, 2.1]                              # mani nei capelli
		"think":
			return [1.2, 2.4, 0.3 + sw, 0.4]                         # mano sul mento
		"point":
			return [1.55, 0.1, 0.3 + sw, 0.4]                        # indica
	if _talking:
		return [0.9 + sin(t * 7.0) * 0.35, 0.9 + sin(t * 5.0) * 0.3, 0.25 + sw, 0.35]
	return [0.22 + sw, 0.25, 0.22 - sw, 0.35]


# ================================================================ disegno

func _draw() -> void:
	if _vp:
		var r := _rect3d()
		var px := Vector2i(maxi(8, int(r.size.x * 1.5)), maxi(8, int(r.size.y * 1.5)))
		if _vp.size != px:
			_vp.size = px
		_m3.play(_anim3d())
		_m3.rotation.y = deg_to_rad(-22.0 if flip else 22.0)
		draw_set_transform(Vector2(0, -sin(_jump * PI) * 10.0 * char_h / 220.0))
		draw_texture_rect(_vp.get_texture(), r, false)
		draw_set_transform(Vector2.ZERO)
		if show_bubble and text != "":
			_bubble(Vector2(r.position.x + r.size.x * 0.5, r.position.y + r.size.y * 0.16), char_h / 220.0)
		return
	var s := char_h / 220.0
	var base := Vector2(60.0 * s, size.y) if bubble_left else Vector2(size.x * 0.5, size.y)
	var bob := sin(t * 2.0) * 1.5 * s
	var jy := -sin(_jump * PI) * 22.0 * s
	if mood == "bad":
		jy += sin(t * 30.0) * 1.2 * s * _jump
	var o := base + Vector2(0, jy)
	# ombra
	draw_set_transform(base + Vector2(0, -3 * s), 0.0, Vector2(1.0 - _jump * 0.25, 0.22))
	draw_circle(Vector2.ZERO, 42 * s, Color(0, 0, 0, 0.16))
	draw_set_transform(Vector2.ZERO)
	var fx := -1.0 if flip else 1.0
	# coordinate locali: (0,0) ai piedi, y verso l'alto negativa, unità "base" 220 = altezza
	var P := func(x: float, y: float) -> Vector2: return o + Vector2(x * fx * s, (y - 220.0) * s)
	var breath := sin(t * 2.0) * 1.2
	# gambe e scarponi
	for sx in [-1.0, 1.0]:
		_rbox(P.call(sx * 17 - 11, 148), Vector2(22, 60) * s, OVERALL_D, 6 * s)
		draw_set_transform(P.call(sx * 18 + 4 * sx, 212), 0.0, Vector2(1.0, 0.55))
		draw_circle(Vector2.ZERO, 16 * s, BOOT)
		draw_set_transform(Vector2.ZERO)
	# busto (salopette)
	var top_y := 86.0 - breath + bob / s
	_rbox(P.call(-38, top_y), Vector2(76, 160 - top_y) * s, SHIRT, 18 * s)
	_rbox(P.call(-34, top_y + 22), Vector2(68, 155 - top_y - 22) * s, OVERALL, 12 * s)
	_rbox(P.call(-20, top_y + 18), Vector2(40, 30) * s, OVERALL, 6 * s)
	# bretelle e bottoni
	for sx in [-1.0, 1.0]:
		draw_line(P.call(sx * 16, top_y + 22), P.call(sx * 26, top_y + 2), OVERALL_D, 6 * s)
		draw_circle(P.call(sx * 14, top_y + 24), 3 * s, Color("ffd23f"))
	# fulmine sulla pettorina
	var bolt := PackedVector2Array([P.call(3, top_y + 21), P.call(-6, top_y + 34), P.call(0, top_y + 34),
		P.call(-4, top_y + 45), P.call(7, top_y + 30), P.call(1, top_y + 30), P.call(5, top_y + 21)])
	draw_colored_polygon(bolt, Color("ffd23f"))
	# tasca con cacciavite
	_rbox(P.call(8, top_y + 50), Vector2(18, 16) * s, OVERALL_D, 3 * s)
	draw_line(P.call(14, top_y + 50), P.call(16, top_y + 40), Color("e53935"), 3 * s)
	# braccia
	var sh_y := top_y + 10
	_arm(P, Vector2(-33, sh_y), -1.0, _arms[2], _arms[3], true, s)
	# testa
	var hy := top_y - 34 + (sin(t * 2.0 + 0.6) * 0.8)
	var tilt := 0.0
	if mood == "think":
		tilt = 0.12
	elif mood == "warn":
		tilt = -0.08
	_head(P.call(0, hy), s, tilt * fx)
	_arm(P, Vector2(33, sh_y), 1.0, _arms[0], _arms[1], false, s)
	# effetti dell'umore
	var hc: Vector2 = P.call(0, hy)
	match mood:
		"warn":
			var dy := fmod(t * 0.8, 1.0)
			_drop(hc + Vector2(-34 * fx, -6 + dy * 18) * s, s, 1.0 - dy)
		"bad":
			for i in 3:
				var a := -PI * 0.5 + (i - 1) * 0.55
				var r1 := 46.0 + sin(t * 10.0 + i) * 3.0
				draw_line(hc + Vector2.from_angle(a) * r1 * s, hc + Vector2.from_angle(a) * (r1 + 12) * s, Color("e53935"), 3 * s)
		"happy":
			for i in 3:
				var a2 := t * 2.0 + i * TAU / 3.0
				_star(hc + Vector2(cos(a2) * 50, sin(a2) * 18 - 40) * s, 6 * s, Color("ffd23f"))
		"think":
			for i in 3:
				draw_circle(hc + Vector2((30 + i * 9) * fx, -34 - i * 10) * s, (3 + i * 2) * s, Color(1, 1, 1, 0.9))
	if show_bubble and text != "":
		_bubble(hc, s)


func _rbox(pos: Vector2, sz: Vector2, col: Color, r: float) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(int(r))
	var rect := Rect2(pos, sz)
	if sz.x < 0:
		rect = Rect2(pos + Vector2(sz.x, 0), Vector2(-sz.x, sz.y))
	draw_style_box(sb, rect.abs())


func _arm(P: Callable, sh: Vector2, side: float, a_sh: float, a_el: float, wrench: bool, s: float) -> void:
	var d1 := Vector2(sin(a_sh) * side, cos(a_sh))
	var d2 := Vector2(sin(a_sh + a_el) * side, cos(a_sh + a_el))
	var p0: Vector2 = P.call(sh.x, sh.y)
	var fx := -1.0 if flip else 1.0
	var e := p0 + Vector2(d1.x * fx, d1.y) * 30.0 * s
	var h := e + Vector2(d2.x * fx, d2.y) * 27.0 * s
	draw_line(p0, e, SHIRT, 15 * s)
	draw_circle(p0, 7.5 * s, SHIRT)
	draw_circle(e, 7.5 * s, SHIRT)
	draw_line(e, h, SKIN, 12 * s)
	if wrench:
		# chiave inglese tenuta in mano
		var wd := Vector2(d2.x * fx, d2.y).rotated(-0.5 * side * fx)
		var w_end := h + wd * 34.0 * s
		draw_line(h, w_end, Color("9aa5b1"), 6 * s)
		draw_circle(w_end, 8 * s, Color("9aa5b1"))
		draw_circle(w_end + wd * 5.0 * s, 3.5 * s, Color("6b7682"))
	draw_circle(h, 8.5 * s, Color("ff8a1f").darkened(0.1))   # guanto
	if mood == "happy" and not wrench:
		draw_line(h, h + Vector2(0, -12) * s, Color("ff8a1f").darkened(0.1), 6 * s)  # pollice
	elif mood == "point" and not wrench:
		draw_line(h, h + Vector2(14 * side * fx, 0) * s, Color("ff8a1f").darkened(0.1), 5 * s)


func _head(c: Vector2, s: float, tilt: float) -> void:
	draw_set_transform(c, tilt, Vector2.ONE)
	var r := 34.0 * s
	# orecchie e capelli ai lati
	for sx in [-1.0, 1.0]:
		draw_circle(Vector2(sx * r * 0.98, r * 0.1), r * 0.22, SKIN_D)
		draw_circle(Vector2(sx * r * 0.82, -r * 0.18), r * 0.25, HAIR)
	draw_circle(Vector2.ZERO, r, SKIN)
	# guance
	for sx in [-1.0, 1.0]:
		draw_circle(Vector2(sx * r * 0.52, r * 0.3), r * 0.15, Color(1.0, 0.55, 0.5, 0.35))
	# occhi
	var eye_y := -r * 0.05
	for sx in [-1.0, 1.0]:
		var ep := Vector2(sx * r * 0.36, eye_y)
		if _blink > 0.0 or mood == "happy":
			draw_arc(ep + Vector2(0, r * 0.05), r * 0.12, PI + 0.3, TAU - 0.3, 8, INK, 2.5 * s)
		elif mood == "bad":
			draw_circle(ep, r * 0.16, Color.WHITE)
			draw_circle(ep, r * 0.08, INK)
		else:
			draw_circle(ep, r * 0.13, Color.WHITE)
			var look := Vector2(r * 0.03, 0) if mood != "think" else Vector2(r * 0.04, -r * 0.05)
			draw_circle(ep + look, r * 0.08, INK)
		# sopracciglia
		var by := eye_y - r * 0.26
		var inner := by
		var outer := by
		match mood:
			"bad":
				inner = by - r * 0.08
				outer = by + r * 0.04
			"warn":
				inner = by - r * 0.1
			"think":
				if sx > 0:
					outer = by - r * 0.1
					inner = by - r * 0.08
		draw_line(Vector2(sx * r * 0.18, inner), Vector2(sx * r * 0.56, outer), HAIR.darkened(0.3), 3.5 * s)
	# naso
	draw_circle(Vector2(0, r * 0.18), r * 0.15, SKIN_D)
	# bocca (si muove quando parla)
	var my := r * 0.55
	var open := 0.0
	if _talking:
		open = absf(sin(t * 18.0)) * r * 0.16
	if mood == "bad":
		draw_circle(Vector2(0, my), r * 0.12 + open * 0.3, Color("7a3b2a"))
	elif open > 0.5:
		draw_set_transform(c + Vector2(0, my).rotated(tilt), tilt, Vector2(1.0, open / (r * 0.16) + 0.2))
		draw_circle(Vector2.ZERO, r * 0.14, Color("7a3b2a"))
		draw_set_transform(c, tilt, Vector2.ONE)
	elif mood == "warn":
		draw_line(Vector2(-r * 0.15, my), Vector2(r * 0.15, my - r * 0.04), Color("7a3b2a"), 2.5 * s)
	else:
		draw_arc(Vector2(0, my - r * 0.12), r * 0.22, 0.4, PI - 0.4, 10, Color("7a3b2a"), 2.5 * s)
	# baffoni
	for sx in [-1.0, 1.0]:
		var pts := PackedVector2Array([Vector2(0, r * 0.3), Vector2(sx * r * 0.2, r * 0.26), Vector2(sx * r * 0.5, r * 0.36),
			Vector2(sx * r * 0.58, r * 0.5), Vector2(sx * r * 0.36, r * 0.46), Vector2(0, r * 0.42)])
		draw_colored_polygon(pts, MUST)
	# berretto con visiera e fulmine
	var cap := PackedVector2Array()
	for i in 13:
		var a := PI + PI * i / 12.0
		cap.append(Vector2(cos(a) * r * 1.02, sin(a) * r * 0.9 - r * 0.46))
	draw_colored_polygon(cap, OVERALL)
	draw_rect(Rect2(Vector2(-r * 1.04, -r * 0.54), Vector2(r * 2.08, r * 0.15)), OVERALL_D)
	draw_set_transform(c + Vector2(r * 0.6, -r * 0.47).rotated(tilt), tilt + 0.06, Vector2(1.0, 0.24))
	draw_circle(Vector2.ZERO, r * 0.62, OVERALL_D)
	draw_set_transform(c, tilt, Vector2.ONE)
	draw_circle(Vector2(0, -r * 1.3), r * 0.1, Color("ffd23f"))
	var b := PackedVector2Array([Vector2(r * 0.06, -r * 1.0), Vector2(-r * 0.12, -r * 0.77), Vector2(0, -r * 0.77),
		Vector2(-r * 0.08, -r * 0.6), Vector2(r * 0.14, -r * 0.84), Vector2(r * 0.02, -r * 0.84), Vector2(r * 0.1, -r * 1.0)])
	draw_colored_polygon(b, Color("ffd23f"))
	draw_set_transform(Vector2.ZERO)


func _drop(p: Vector2, s: float, a: float) -> void:
	var col := Color(0.45, 0.75, 1.0, a)
	draw_circle(p, 4.5 * s, col)
	draw_colored_polygon(PackedVector2Array([p + Vector2(-4.2, 0) * s, p + Vector2(0, -10) * s, p + Vector2(4.2, 0) * s]), col)


func _star(p: Vector2, r: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 10:
		var rr := r if i % 2 == 0 else r * 0.45
		pts.append(p + Vector2.from_angle(-PI * 0.5 + i * PI / 5.0) * rr)
	draw_colored_polygon(pts, col)


func _bubble(head: Vector2, s: float) -> void:
	var f := ThemeDB.fallback_font
	var shown := text.substr(0, int(_chars))
	var inner_w := bubble_w - 28.0
	var full := f.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, inner_w, font_size)
	var bw := minf(bubble_w, full.x + 28.0)
	var bh := full.y + 22.0
	var pos: Vector2
	var tail_a: Vector2
	var tail_b: Vector2
	if bubble_left:
		pos = Vector2(head.x + 52 * s, maxf(4.0, head.y - bh * 0.5 - 30 * s))
		if pos.y + bh > size.y - 4:
			pos.y = size.y - 4 - bh
		tail_a = Vector2(pos.x + 2, clampf(head.y - 10 * s, pos.y + 12, pos.y + bh - 26))
		tail_b = tail_a + Vector2(0, 16)
	else:
		pos = Vector2(clampf(head.x - bw * 0.5, 4.0, size.x - bw - 4.0), maxf(2.0, head.y - 46 * s - bh))
		tail_a = Vector2(head.x - 10, pos.y + bh - 2)
		tail_b = tail_a + Vector2(18, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color.WHITE
	sb.set_corner_radius_all(16)
	sb.border_color = Color("cfd8e3")
	sb.set_border_width_all(2)
	sb.shadow_color = Color(0, 0, 0, 0.12)
	sb.shadow_size = 6
	draw_style_box(sb, Rect2(pos, Vector2(bw, bh)))
	var tip := head + (Vector2(30, -8) if bubble_left else Vector2(4, -40)) * s
	draw_colored_polygon(PackedVector2Array([tail_a, tail_b, tip]), Color.WHITE)
	draw_line(tail_a, tip, Color("cfd8e3"), 2.0)
	draw_line(tail_b, tip, Color("cfd8e3"), 2.0)
	f.draw_multiline_string(get_canvas_item(), pos + Vector2(14, 12 + f.get_ascent(font_size)), shown,
		HORIZONTAL_ALIGNMENT_LEFT, inner_w, font_size, -1, INK)
