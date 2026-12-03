extends Control
## Menu principale a "cubotti": Storia, Garage, Torneo, Partite amichevoli.
## Sullo sfondo, in uno showroom, la macchina scelta arriva in diagonale e si ferma sul lato destro.

const PM = preload("res://scripts/part_models.gd")
const BL = preload("res://scripts/build_logic.gd")
const Catalog = preload("res://scripts/catalog.gd")
const Look = preload("res://scripts/look.gd")
const CarFx = preload("res://scripts/car_fx.gd")
const MK = preload("res://scripts/mesh_kit.gd")

const ARRIVE_T := 2.8
const TRAVEL := 13.0
const SPOT := Vector3(1.55, 0.0, 0.55)
const DIR := Vector3(0.5, 0.0, 0.866)   # da dietro a sinistra verso davanti a destra

var vp: SubViewport
var cam: Camera3D
var car_holder: Node3D
var car_inner: Node3D
var fx
var t := 0.0
var rev_t := 4.5
var cam_base := Vector3(0.1, 1.05, 4.5)
var blocks: Array = []
var status_l: Label
var toast_l: Label
var toast_t := 0.0


func _ready() -> void:
	theme = Game.get_theme()
	_build_world()
	_build_ui()


# ================================================================ showroom 3D

func _build_world() -> void:
	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.set_anchors_preset(Control.PRESET_FULL_RECT)
	svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(svc)
	vp = SubViewport.new()
	vp.msaa_3d = Viewport.MSAA_4X
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	svc.add_child(vp)
	var world := Node3D.new()
	vp.add_child(world)
	var env_node := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("07090d")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("8fa3c2")
	e.ambient_light_energy = 0.35
	Look.polish_env(e, 0.6)
	Look.studio(e, 0.8)
	e.ssr_enabled = true
	e.ssr_max_steps = 48
	e.ssr_fade_in = 0.2
	e.ssr_fade_out = 1.5
	e.fog_enabled = true
	e.fog_light_color = Color("121826")
	e.fog_density = 0.035
	e.fog_sky_affect = 0.0
	env_node.environment = e
	world.add_child(env_node)
	_floor(world)
	_walls(world)
	# luci: principale dall'alto sul posto, controluce blu, riempimento caldo
	var key := SpotLight3D.new()
	key.position = SPOT + Vector3(-1.4, 4.6, -0.6)
	key.light_energy = 9.0
	key.spot_range = 10.0
	key.spot_angle = 40.0
	key.spot_angle_attenuation = 0.6
	key.shadow_enabled = true
	key.light_color = Color("fff4e6")
	world.add_child(key)
	key.look_at(SPOT, Vector3.UP)
	var rim := SpotLight3D.new()
	rim.position = SPOT + Vector3(1.5, 3.2, -3.5)
	rim.light_energy = 7.0
	rim.spot_range = 9.0
	rim.spot_angle = 30.0
	rim.light_color = Color("5aa8ff")
	world.add_child(rim)
	rim.look_at(SPOT + Vector3(0, 0.2, 0), Vector3.UP)
	var fill := OmniLight3D.new()
	fill.position = Vector3(-2.5, 2.0, 3.0)
	fill.light_energy = 1.2
	fill.omni_range = 8.0
	fill.light_color = Color("ffb36b")
	world.add_child(fill)
	cam = Camera3D.new()
	cam.fov = 38
	world.add_child(cam)
	cam.current = true
	_place_cam(0.0)
	# la macchina scelta
	car_holder = Node3D.new()
	world.add_child(car_holder)
	car_inner = Node3D.new()
	car_holder.add_child(car_inner)
	var b: Dictionary = Game.build
	var col: Color = Game.body_color
	var look := Game.car_look()
	if not Game.car_ready() and BL.mounted(b, "body").is_empty():
		# macchina ancora da finire: in vetrina una macchina d'esempio col colore scelto
		b = {"mounts": Catalog.BOT_BUILDS[2]["mounts"], "wires": []}
		look = {"finish": Game.body_finish}
	look["lights"] = true
	PM.build_car(car_inner, b, col, true, 1.0, look)
	fx = CarFx.attach(car_inner, b, true, true)
	_pose_car(0.0)


func _floor(world: Node3D) -> void:
	var fl := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(60, 60)
	fl.mesh = pm
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vn(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y);
}
void fragment() {
	vec2 g = abs(fract(wp.xz / 2.0) - 0.5);
	float seam = 1.0 - smoothstep(0.0, 0.012, 0.5 - max(g.x, g.y));
	float n = vn(wp.xz * 2.0) * 0.5 + vn(wp.xz * 9.0) * 0.5;
	vec3 c = vec3(0.075, 0.08, 0.09) * (0.85 + 0.3 * n);
	c = mix(c, vec3(0.02), seam * 0.8);
	ALBEDO = c;
	ROUGHNESS = 0.1 + 0.18 * n + seam * 0.5;
	METALLIC = 0.15;
	SPECULAR = 0.6;
}
"""
	sm.shader = sh
	fl.material_override = sm
	world.add_child(fl)
	# pedana circolare con anello luminoso sul posto della macchina
	var disc := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.45
	cm.bottom_radius = 1.5
	cm.height = 0.04
	cm.radial_segments = 64
	disc.mesh = cm
	disc.material_override = MK.mat(Color("15181d"), 0.6, 0.18)
	disc.position = SPOT + Vector3(0, 0.0, 0)
	world.add_child(disc)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 1.47
	tm.outer_radius = 1.5
	tm.rings = 64
	ring.mesh = tm
	var rm := StandardMaterial3D.new()
	rm.albedo_color = Color("ff8a1f")
	rm.emission_enabled = true
	rm.emission = Color("ff8a1f")
	rm.emission_energy_multiplier = 3.0
	ring.material_override = rm
	ring.position = SPOT + Vector3(0, 0.03, 0)
	world.add_child(ring)


func _walls(world: Node3D) -> void:
	# fondale scuro con strisce luminose verticali (vetrina)
	var neon := StandardMaterial3D.new()
	neon.albedo_color = Color.WHITE
	neon.emission_enabled = true
	neon.emission = Color("cfe6ff")
	neon.emission_energy_multiplier = 2.2
	for i in 9:
		var x := -9.0 + i * 2.6
		var bar := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.08, 3.5, 0.08)
		bar.mesh = bm
		bar.material_override = neon
		bar.position = Vector3(x, 1.9, -7.5)
		world.add_child(bar)
	var wall := MK.box(world, Vector3(40, 8, 0.2), Vector3(0, 4, -7.8), Color("0d1016"), 0.2)
	wall.material_override = MK.mat(Color("0d1016"), 0.1, 0.6)
	# striscia arancione sul pavimento lungo la diagonale di arrivo
	var lane := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(0.06, TRAVEL + 4.0)
	lane.mesh = pm
	var lm := StandardMaterial3D.new()
	lm.albedo_color = Color("ff8a1f")
	lm.emission_enabled = true
	lm.emission = Color("ff8a1f")
	lm.emission_energy_multiplier = 1.2
	lane.material_override = lm
	for sx in [-1.0, 1.0]:
		var l2: MeshInstance3D = lane.duplicate()
		var side: Vector3 = Vector3(DIR.z, 0, -DIR.x) * sx * 0.75
		l2.position = SPOT - DIR * (TRAVEL * 0.5) + side + Vector3(0, 0.004, 0)
		l2.basis = Basis.looking_at(DIR, Vector3.UP)
		world.add_child(l2)
	lane.free()


func _place_cam(time: float) -> void:
	var drift := Vector3(sin(time * 0.12) * 0.25, sin(time * 0.17) * 0.06, 0)
	cam.position = cam_base + drift
	cam.look_at(Vector3(0.55, 0.3, 0.2) + drift * 0.3, Vector3.UP)


## Posizione della macchina in arrivo: corre col turbo, poi frena e si ferma sulla pedana.
func _pose_car(time: float) -> void:
	var u := clampf(time / ARRIVE_T, 0.0, 1.0)
	var s := 1.0 - pow(1.0 - u, 3.0)
	car_holder.position = SPOT - DIR * TRAVEL * (1.0 - s)
	# all'arrivo ruota un po' verso la telecamera
	var face := DIR.lerp(Vector3(-0.8, 0, 0.6).normalized(), smoothstep(0.7, 1.0, u)).normalized()
	car_holder.basis = Basis.looking_at(face, Vector3.UP)


func _process(delta: float) -> void:
	t += delta
	_place_cam(t)
	toast_t -= delta
	if toast_l:
		toast_l.modulate.a = clampf(toast_t, 0.0, 1.0)
	var u := clampf(t / ARRIVE_T, 0.0, 1.0)
	var prev := car_holder.position
	_pose_car(t)
	var speed := (car_holder.position - prev).length() / maxf(delta, 0.0001)
	if u < 1.0:
		var braking := u > 0.55
		fx.update(delta, speed, -0.06 if braking else 0.05, 0.0, u < 0.5, braking, braking and speed > 1.5, false, u < 0.45)
	else:
		# al minimo: ogni tanto una sgasata con le fiamme del turbo
		rev_t -= delta
		var rev := rev_t < 0.0 and rev_t > -0.5
		if rev_t < -0.5:
			rev_t = randf_range(4.0, 7.0)
		fx.update(delta, 0.0, 0.03 if rev else 0.0, 0.0, rev, false, false, false, false)


# ================================================================ cubotti

func _build_ui() -> void:
	# velatura scura a sinistra per leggere bene i cubotti
	var shade := ColorRect.new()
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
void fragment() {
	float a = smoothstep(0.62, 0.0, UV.x) * 0.75 + smoothstep(0.7, 1.0, UV.y) * 0.35;
	COLOR = vec4(0.02, 0.03, 0.05, clamp(a, 0.0, 0.85));
}
"""
	sm.shader = sh
	shade.material = sm
	add_child(shade)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 40 if side == "left" else 28)
	add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(col)

	var title := Label.new()
	title.text = "TURBO LAB 4WD"
	title.add_theme_font_size_override("font_size", 54)
	title.add_theme_color_override("font_color", Color.WHITE)
	title.add_theme_color_override("font_shadow_color", Color(1.0, 0.45, 0.05, 0.6))
	title.add_theme_constant_override("shadow_offset_y", 3)
	col.add_child(title)
	var sub := Label.new()
	sub.text = "Costruisci. Programma. Gareggia."
	sub.add_theme_font_size_override("font_size", 20)
	sub.add_theme_color_override("font_color", Color("9fc3e8"))
	col.add_child(sub)
	var sp := Control.new()
	sp.custom_minimum_size.y = 18
	col.add_child(sp)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 18)
	col.add_child(grid)
	var ready := Game.car_ready()
	var defs := [
		["STORIA", "Diventa campione, capitolo dopo capitolo", Color("7e57c2"), "story", func(): _go("res://scenes/story.tscn", true)],
		["GARAGE", "Officina, vernice e gommista", Color("ff8a1f"), "garage", func(): _go("res://scenes/garage.tscn", false)],
		["TORNEO", "Tre gare, una coppa: vince chi fa più punti", Color("f4b400"), "cup", func(): _go("res://scenes/cup.tscn", true)],
		["PARTITE AMICHEVOLI", "Una gara veloce sulla pista che vuoi", Color("1e88e5"), "friendly", func():
			Game.mode = "free"
			_go("res://scenes/track_select.tscn", true)],
	]
	for i in defs.size():
		var d: Array = defs[i]
		var b := MenuBlock.new()
		b.setup(d[0], d[1], d[2], d[3], d[4])
		b.custom_minimum_size = Vector2(270, 168)
		b.appear_delay = 0.15 + i * 0.09
		grid.add_child(b)
		blocks.append(b)

	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(fill)
	status_l = Label.new()
	status_l.text = ("Macchina %d pronta per la gara" % (Game.active_slot + 1)) if ready else ("Macchina %d da completare: vai nel Garage" % (Game.active_slot + 1))
	status_l.add_theme_color_override("font_color", Color("6ee07a") if ready else Color("ffd23f"))
	status_l.add_theme_font_size_override("font_size", 18)
	col.add_child(status_l)
	var cr := Label.new()
	cr.text = "Crediti: %d" % Game.credits
	cr.add_theme_color_override("font_color", Color(1, 1, 1, 0.6))
	cr.add_theme_font_size_override("font_size", 15)
	col.add_child(cr)

	toast_l = Label.new()
	toast_l.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	toast_l.position = Vector2(-300, -90)
	toast_l.size = Vector2(600, 40)
	toast_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_l.add_theme_font_size_override("font_size", 22)
	toast_l.add_theme_color_override("font_color", Color("ffd23f"))
	toast_l.add_theme_color_override("font_outline_color", Color.BLACK)
	toast_l.add_theme_constant_override("outline_size", 6)
	toast_l.modulate.a = 0.0
	add_child(toast_l)

	var version := Label.new()
	version.text = "Prototipo 0.10"
	version.add_theme_font_size_override("font_size", 14)
	version.add_theme_color_override("font_color", Color(1, 1, 1, 0.35))
	version.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	version.position -= Vector2(130, 30)
	add_child(version)
	var desktop := OS.get_name() != "Android" and OS.get_name() != "iOS"
	var st := Button.new()
	st.text = "Impostazioni"
	st.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	st.position = Vector2(-260 if desktop else -170, 20)
	st.custom_minimum_size = Vector2(146, 46)
	st.theme_type_variation = "CatButton"
	st.pressed.connect(_open_settings)
	add_child(st)
	if OS.get_cmdline_user_args().has("--settings"):
		_open_settings.call_deferred()
	if desktop:
		var q := Button.new()
		q.text = "Esci"
		q.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		q.position = Vector2(-100, 20)
		q.custom_minimum_size = Vector2(80, 40)
		q.pressed.connect(func(): get_tree().quit())
		add_child(q)


## Impostazioni: musica ed effetti, acceso/spento e volume.
func _open_settings() -> void:
	var veil := ColorRect.new()
	veil.color = Color(0, 0, 0, 0.6)
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(veil)
	var mid := CenterContainer.new()
	mid.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.add_child(mid)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", Game._box(Color("18222f"), 18, 28))
	mid.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	p.add_child(v)
	var t1 := Label.new()
	t1.text = "IMPOSTAZIONI"
	t1.add_theme_font_size_override("font_size", 30)
	v.add_child(t1)
	for q in [["Musica", "music_on", "music_vol"], ["Effetti sonori", "sfx_on", "sfx_vol"]]:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 18)
		v.add_child(h)
		var l := Label.new()
		l.text = q[0]
		l.custom_minimum_size.x = 150
		l.add_theme_font_size_override("font_size", 20)
		h.add_child(l)
		var on := CheckButton.new()
		on.button_pressed = Game.get(q[1])
		on.theme_type_variation = "CatButton"
		on.custom_minimum_size = Vector2(90, 48)
		h.add_child(on)
		var sl := HSlider.new()
		sl.custom_minimum_size = Vector2(260, 48)
		sl.max_value = 1.0
		sl.step = 0.05
		sl.value = Game.get(q[2])
		sl.editable = on.button_pressed
		h.add_child(sl)
		on.toggled.connect(func(x: bool):
			Game.set(q[1], x)
			sl.editable = x
			Game.apply_audio())
		sl.value_changed.connect(func(x: float):
			Game.set(q[2], x)
			Game.apply_audio())
	var ok := Button.new()
	ok.text = "FATTO"
	ok.custom_minimum_size = Vector2(0, 54)
	ok.pressed.connect(func():
		Game.save_game()
		veil.queue_free())
	v.add_child(ok)


## Le gare servono una macchina pronta: altrimenti si va in garage.
func _go(path: String, needs_ready: bool) -> void:
	if needs_ready and not Game.car_ready():
		toast_l.text = "Prima finisci la macchina in Garage!"
		toast_t = 2.5
		return
	Game.go(path)


## Cubotto del menu: blocco in rilievo con icona, si alza al passaggio e si schiaccia al tocco.
class MenuBlock extends Control:
	var title := ""
	var sub := ""
	var col := Color.WHITE
	var icon := ""
	var cb: Callable
	var lift := 0.0
	var lift_to := 0.0
	var press := false
	var appear_delay := 0.0
	var appear := 0.0

	func setup(p_title: String, p_sub: String, p_col: Color, p_icon: String, p_cb: Callable) -> void:
		title = p_title
		sub = p_sub
		col = p_col
		icon = p_icon
		cb = p_cb
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		mouse_entered.connect(func(): lift_to = 1.0)
		mouse_exited.connect(func():
			lift_to = 0.0
			press = false)

	func _gui_input(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
			if ev.pressed:
				press = true
			elif press:
				press = false
				cb.call()
			accept_event()

	func _process(delta: float) -> void:
		appear_delay -= delta
		if appear_delay < 0.0:
			appear = minf(1.0, appear + delta * 3.5)
		lift = lerpf(lift, -0.6 if press else lift_to, 1.0 - exp(-14.0 * delta))
		modulate.a = 1.0 - pow(1.0 - appear, 3.0)
		queue_redraw()

	func _draw() -> void:
		var e := 1.0 - pow(1.0 - appear, 3.0)
		var off := Vector2(-60.0 * (1.0 - e), 0)
		var depth := 12.0 - lift * 4.0
		var r := Rect2(Vector2(0, 0), size - Vector2(0, 12))
		r.position += off + Vector2(0, 12.0 - depth - lift * 3.0)
		# ombra
		var sh := StyleBoxFlat.new()
		sh.bg_color = Color(0, 0, 0, 0.45)
		sh.set_corner_radius_all(18)
		sh.shadow_color = Color(0, 0, 0, 0.35)
		sh.shadow_size = int(10 + lift * 8)
		draw_style_box(sh, Rect2(r.position + Vector2(0, depth + 2), r.size))
		# fianco del cubotto
		var side := StyleBoxFlat.new()
		side.bg_color = col.darkened(0.45)
		side.set_corner_radius_all(18)
		draw_style_box(side, Rect2(r.position + Vector2(0, depth), r.size))
		# faccia superiore
		var top := StyleBoxFlat.new()
		top.bg_color = col.lightened(0.08 * lift)
		top.set_corner_radius_all(18)
		top.border_color = col.lightened(0.35)
		top.border_width_top = 3
		top.border_width_left = 1
		top.border_width_right = 1
		draw_style_box(top, r)
		# riflesso in alto e motivo a righe oblique
		draw_rect(Rect2(r.position + Vector2(10, 6), Vector2(r.size.x - 20, r.size.y * 0.32)), Color(1, 1, 1, 0.08))
		for i in 6:
			var x0 := r.position.x + r.size.x * 0.55 + i * 22.0
			draw_line(Vector2(x0, r.end.y - 6), Vector2(x0 + 40, r.position.y + 6), Color(1, 1, 1, 0.05), 8.0)
		_icon(r.position + Vector2(r.size.x - 58, 50), 30.0)
		var font := ThemeDB.fallback_font
		var fs := 26 if title.length() < 12 else (21 if title.length() < 21 else 17)
		draw_string_outline(font, r.position + Vector2(18, r.size.y - 44), title, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 30, fs, 5, Color(0, 0, 0, 0.35))
		draw_string(font, r.position + Vector2(18, r.size.y - 44), title, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 30, fs, Color.WHITE)
		draw_multiline_string(font, r.position + Vector2(18, r.size.y - 22), sub, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 30, 13, 2, Color(1, 1, 1, 0.85))

	func _icon(c: Vector2, s: float) -> void:
		var w := Color(1, 1, 1, 0.95)
		var d := col.darkened(0.35)
		draw_circle(c, s * 1.25, Color(0, 0, 0, 0.18))
		match icon:
			"story":
				# libro aperto con stella
				draw_colored_polygon(PackedVector2Array([c + Vector2(-s, -s * 0.6), c + Vector2(-2, -s * 0.45), c + Vector2(-2, s * 0.7), c + Vector2(-s, s * 0.55)]), w)
				draw_colored_polygon(PackedVector2Array([c + Vector2(s, -s * 0.6), c + Vector2(2, -s * 0.45), c + Vector2(2, s * 0.7), c + Vector2(s, s * 0.55)]), w)
				for k in 3:
					draw_line(c + Vector2(-s * 0.8, -s * 0.25 + k * 9), c + Vector2(-s * 0.2, -s * 0.15 + k * 9), d, 2.0)
				_star(c + Vector2(s * 0.5, s * 0.05), s * 0.3, d)
			"garage":
				# chiave inglese
				var a := c + Vector2(-s * 0.7, s * 0.7)
				var b := c + Vector2(s * 0.45, -s * 0.45)
				draw_line(a, b, w, s * 0.32)
				draw_circle(b, s * 0.42, w)
				draw_circle(b + Vector2(s * 0.12, -s * 0.12), s * 0.2, col)
				draw_circle(a, s * 0.2, w)
			"cup":
				# coppa
				draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 0.75, -s * 0.8), c + Vector2(s * 0.75, -s * 0.8), c + Vector2(s * 0.5, s * 0.1), c + Vector2(-s * 0.5, s * 0.1)]), w)
				draw_arc(c + Vector2(-s * 0.75, -s * 0.4), s * 0.32, PI * 0.5, PI * 1.5, 12, w, 4.0)
				draw_arc(c + Vector2(s * 0.75, -s * 0.4), s * 0.32, -PI * 0.5, PI * 0.5, 12, w, 4.0)
				draw_rect(Rect2(c + Vector2(-s * 0.1, s * 0.1), Vector2(s * 0.2, s * 0.45)), w)
				draw_rect(Rect2(c + Vector2(-s * 0.5, s * 0.55), Vector2(s, s * 0.25)), w)
				_star(c + Vector2(0, -s * 0.38), s * 0.25, d)
			"friendly":
				# bandiera a scacchi
				draw_line(c + Vector2(-s * 0.8, s), c + Vector2(-s * 0.8, -s), w, 4.0)
				for i in 4:
					for j in 3:
						var cc := w if (i + j) % 2 == 0 else Color(0.1, 0.1, 0.1, 0.9)
						draw_rect(Rect2(c + Vector2(-s * 0.8 + i * s * 0.42, -s + j * s * 0.4 + sin(i * 0.9) * 3.0), Vector2(s * 0.42, s * 0.4)), cc)

	func _star(c: Vector2, r: float, cc: Color) -> void:
		var pts := PackedVector2Array()
		for i in 10:
			var a := -PI * 0.5 + i * PI / 5.0
			pts.append(c + Vector2(cos(a), sin(a)) * (r if i % 2 == 0 else r * 0.45))
		draw_colored_polygon(pts, cc)
