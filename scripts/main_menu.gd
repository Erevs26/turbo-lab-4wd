extends Control
## Menu principale a "cubotti": Storia, Garage, Torneo, Partite amichevoli.
## Sullo sfondo, in uno showroom, la macchina scelta arriva in diagonale e si ferma sulla pedana,
## dove gira su se stessa (e si può far girare col dito). Le frecce ai lati della pedana cambiano macchina.

const PM = preload("res://scripts/part_models.gd")
const BL = preload("res://scripts/build_logic.gd")
const Catalog = preload("res://scripts/catalog.gd")
const Look = preload("res://scripts/look.gd")
const CarFx = preload("res://scripts/car_fx.gd")
const MK = preload("res://scripts/mesh_kit.gd")
const UI = preload("res://scripts/ui_kit.gd")
const GData = preload("res://scripts/garage_data.gd")
const Profile = preload("res://scripts/profile.gd")
const Overlay = preload("res://scripts/tutorial_overlay.gd")
const Ranked = preload("res://scripts/ranked.gd")
const Challenges = preload("res://scripts/challenges.gd")
const CoinBadge = preload("res://scripts/coin_badge.gd")
const News = preload("res://scripts/news.gd")
const FlameTitle = preload("res://scripts/flame_title.gd")
const VERSION := "Versione " + News.VERSION
const SPIN_SPEED := 0.35       # giri automatici sulla pedana (radianti al secondo)
const PAD_R := 1.5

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
var prof_chip: Control
var toast_l: Label
var toast_t := 0.0
# arrivo e giro sulla pedana
var arr_t := 0.0
var arr_dur := ARRIVE_T
var yaw := 0.0
var yaw_vel := 0.0
var drag := false
var drag_idle := 99.0
var ring_mat: StandardMaterial3D
# selettore di macchina
var arrow_l: Control
var arrow_r: Control
var plate: Control
var plate_name: Label
var plate_state: Label
var plate_ban: Control
var dots: Array = []
var race_blocks: Array = []


func _ready() -> void:
	theme = Game.get_theme()
	if Game.player_name == "":
		# primo avvio: prima si sceglie il nome
		set_process(false)
		Game.go.call_deferred("res://scenes/welcome.tscn")
		return
	if Game.mode == "tutorial" or Game.mode == "event":
		Game.mode = "free"
		Game.mode_data = {}
	_build_world()
	_build_ui()
	if Game.tut_step == "menu":
		_menu_tutorial()
	elif Game.tut_step == "done" and not Game.season_prize.is_empty():
		_season_popup()
	elif Game.tut_step != "done":
		# tutorial lasciato a metà: si riprende dal garage
		Game.go.call_deferred("res://scenes/garage.tscn")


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
	_make_car()
	_pose_car()


## Costruisce sulla pedana la macchina in uso.
func _make_car() -> void:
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
	# anello della pedana: arancione se la macchina può correre, rosso se no
	if ring_mat:
		var c := Color("ff8a1f") if Game.car_ready() else Color("e53935")
		ring_mat.albedo_color = c
		ring_mat.emission = c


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
	ring_mat = StandardMaterial3D.new()
	ring_mat.albedo_color = Color("ff8a1f")
	ring_mat.emission_enabled = true
	ring_mat.emission = Color("ff8a1f")
	ring_mat.emission_energy_multiplier = 3.0
	ring.material_override = ring_mat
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


## Posizione della macchina: arriva col turbo, frena sulla pedana e poi gira su se stessa.
func _pose_car() -> void:
	var u := clampf(arr_t / arr_dur, 0.0, 1.0)
	var s := 1.0 - pow(1.0 - u, 3.0)
	car_holder.position = SPOT - DIR * TRAVEL * (1.0 - s)
	# all'arrivo ruota un po' verso la telecamera
	var face := DIR.lerp(Vector3(-0.8, 0, 0.6).normalized(), smoothstep(0.7, 1.0, u)).normalized()
	car_holder.basis = Basis(Vector3.UP, yaw) * Basis.looking_at(face, Vector3.UP)


func _arrived() -> bool:
	return arr_t >= arr_dur


func _process(delta: float) -> void:
	t += delta
	arr_t += delta
	_place_cam(t)
	toast_t -= delta
	if toast_l:
		toast_l.modulate.a = clampf(toast_t, 0.0, 1.0)
	var u := clampf(arr_t / arr_dur, 0.0, 1.0)
	# giro sulla pedana: da solo, oppure trascinato (con un po' di slancio quando si lascia)
	if _arrived() and not drag:
		drag_idle += delta
		var auto := SPIN_SPEED if drag_idle > 2.5 else 0.0
		yaw_vel = lerpf(yaw_vel, auto, 1.0 - exp(-(1.2 if drag_idle > 2.5 else 3.0) * delta))
		yaw = wrapf(yaw + yaw_vel * delta, -PI, PI)
	var prev := car_holder.position
	_pose_car()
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
	_place_selector()


## Trascinando sullo showroom si fa girare la macchina sulla pedana, da tutti i lati.
func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		drag = ev.pressed and _arrived()
		drag_idle = 0.0
		if drag:
			yaw_vel = 0.0
	elif ev is InputEventMouseMotion and drag:
		var step: float = ev.relative.x * 0.012
		yaw = wrapf(yaw + step, -PI, PI)
		yaw_vel = clampf(step / maxf(get_process_delta_time(), 0.001), -8.0, 8.0)
		drag_idle = 0.0


func _unhandled_key_input(ev: InputEvent) -> void:
	if ev.pressed and not ev.echo:
		if ev.physical_keycode in [KEY_LEFT, KEY_A]:
			_change_car(-1)
		elif ev.physical_keycode in [KEY_RIGHT, KEY_D]:
			_change_car(1)


## Passa alla macchina precedente o successiva: arriva di corsa sulla pedana.
func _change_car(step: int) -> void:
	var GD = load("res://scripts/garage_data.gd")
	var i := Game.active_slot
	for k in Game.SLOT_COUNT:
		i = posmod(i + step, Game.SLOT_COUNT)
		if GD.slot_open(i):
			break
	_select_car(i)


func _select_car(i: int) -> void:
	if i == Game.active_slot:
		return
	Game.select_slot(i)
	_make_car()
	arr_t = 0.0
	arr_dur = 1.2
	yaw = 0.0
	yaw_vel = 0.0
	drag_idle = 99.0
	_refresh_car_info()


func _refresh_car_info() -> void:
	var ok := Game.car_ready()
	var empty := BL.chassis(Game.build).is_empty()
	plate_name.text = "MACCHINA %d" % (Game.active_slot + 1)
	if ok:
		plate_state.text = "Conforme: pronta per gareggiare"
	elif empty:
		plate_state.text = "Posto vuoto: costruiscila in Garage"
	else:
		plate_state.text = "Non conforme: da completare in Garage"
	plate_state.add_theme_color_override("font_color", Color("6ee07a") if ok else Color("ff7a70"))
	plate_ban.visible = not ok
	for i in dots.size():
		(dots[i] as Control).queue_redraw()
	for b in race_blocks:
		b.locked = not ok


## Frecce ai lati della pedana e targhetta sotto: seguono la pedana sullo schermo.
func _place_selector() -> void:
	if plate == null:
		return
	var right := cam.global_basis.x
	right.y = 0.0
	right = right.normalized()
	var lp := cam.unproject_position(SPOT - right * (PAD_R + 0.45) + Vector3(0, 0.15, 0))
	var rp := cam.unproject_position(SPOT + right * (PAD_R + 0.45) + Vector3(0, 0.15, 0))
	var front := cam.unproject_position(SPOT + Vector3(0, 0, PAD_R))
	var view := size
	lp.x = clampf(lp.x, view.x * 0.5, view.x - 60.0)
	rp.x = clampf(rp.x, lp.x + 120.0, view.x - 40.0)
	arrow_l.position = lp - arrow_l.size * 0.5
	arrow_r.position = rp - arrow_r.size * 0.5
	var cx := clampf(cam.unproject_position(SPOT).x, plate.size.x * 0.5 + 10.0, view.x - plate.size.x * 0.5 - 10.0)
	plate.position = Vector2(cx - plate.size.x * 0.5, minf(front.y + 6.0, view.y - plate.size.y - 14.0))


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

	var title := FlameTitle.new()
	col.add_child(title)
	var sp := Control.new()
	sp.custom_minimum_size.y = 4
	col.add_child(sp)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 18)
	col.add_child(grid)
	var lvl := Game.level_num()
	var defs := [
		["STORIA", "Diventa campione, capitolo dopo capitolo", Color("7e57c2"), "story", 0, func(): _go("res://scenes/story.tscn", true)],
		["GARAGE", "Officina, vernice e gommista", Color("ff8a1f"), "garage", 0, func(): _go("res://scenes/garage.tscn", false)],
		["TORNEO", "Sali di grado: da Legno a Campione", Color("f4b400"), "cup", Profile.LV_TOURNEY, func(): _go("res://scenes/cup.tscn", true)],
		["PARTITE AMICHEVOLI", "Con gli amici o con i bot, sulla pista che vuoi", Color("1e88e5"), "friendly", Profile.LV_FRIENDLY, func():
			Game.mode = "free"
			_go("res://scenes/track_select.tscn", false)],
	]
	for i in defs.size():
		var d: Array = defs[i]
		var b := MenuBlock.new()
		var need: int = d[4]
		var cb: Callable = d[5]
		if lvl < need:
			cb = func():
				toast_l.text = "Si sblocca al livello %d: corri e fai esperienza!" % need
				toast_t = 2.5
		b.setup(d[0], d[1], d[2], d[3], cb)
		b.lock_level = need if lvl < need else 0
		b.custom_minimum_size = Vector2(270, 140)
		b.appear_delay = 0.15 + i * 0.09
		grid.add_child(b)
		blocks.append(b)
		if d[3] in ["story", "cup"]:
			race_blocks.append(b)
	# negozio ed eventi: grandi come gli altri cubotti, uno accanto all'altro
	var shop := MenuBlock.new()
	shop.setup("NEGOZIO", "Livree, cromature, skin e sfide", Color("e0457b"), "shop", func(): Game.go("res://scenes/shop.tscn"))
	shop.badge = Challenges.ready_count()
	shop.custom_minimum_size = Vector2(270, 140)
	shop.appear_delay = 0.15 + defs.size() * 0.09
	grid.add_child(shop)
	blocks.append(shop)
	var ev := MenuBlock.new()
	var ev_cb := func(): _go("res://scenes/events.tscn", false)
	if lvl < Profile.LV_FRIENDLY:
		ev_cb = func():
			toast_l.text = "Si sblocca al livello %d: corri e fai esperienza!" % Profile.LV_FRIENDLY
			toast_t = 2.5
	ev.setup("EVENTI", "Gare con regole speciali", Color("17a589"), "events", ev_cb)
	ev.lock_level = Profile.LV_FRIENDLY if lvl < Profile.LV_FRIENDLY else 0
	ev.custom_minimum_size = Vector2(270, 140)
	ev.appear_delay = 0.15 + (defs.size() + 1) * 0.09
	grid.add_child(ev)
	blocks.append(ev)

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
	toast_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(toast_l)

	_build_selector()

	# in alto a destra: profilo, crediti e impostazioni
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 14)
	add_child(bar)
	var chip := ProfileChip.new()
	chip.pressed.connect(func(): Game.go("res://scenes/profile.tscn"))
	bar.add_child(chip)
	prof_chip = chip
	var coins := CoinBadge.new()
	coins.amount = Game.credits
	coins.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_child(coins)
	var nb := UI.IconButton.new("news", 58)
	nb.tooltip_text = "Novità e correzioni"
	nb.badge = News.unread()
	nb.pressed.connect(func():
		nb.badge = false
		_open_news())
	bar.add_child(nb)
	var st := UI.IconButton.new("gear", 58)
	st.tooltip_text = "Impostazioni"
	st.pressed.connect(_open_settings)
	bar.add_child(st)
	bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 22)
	bar.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	if OS.get_cmdline_user_args().has("--settings"):
		_open_settings.call_deferred()
	if OS.get_cmdline_user_args().has("--news"):
		_open_news.call_deferred()
	# foto di prova di un'altra macchina: -- --car=2
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--car="):
			var ci := clampi(int(a.substr(6)) - 1, 0, Game.SLOT_COUNT - 1)
			if load("res://scripts/garage_data.gd").slot_open(ci):
				_select_car(ci)
	_refresh_car_info()


## Frecce per cambiare macchina ai lati della pedana, targhetta con nome, stato e pallini sotto.
func _build_selector() -> void:
	arrow_l = UI.IconButton.new("left", 54)
	arrow_l.tooltip_text = "Macchina precedente"
	arrow_l.pressed.connect(func(): _change_car(-1))
	add_child(arrow_l)
	arrow_r = UI.IconButton.new("right", 54)
	arrow_r.tooltip_text = "Macchina successiva"
	arrow_r.pressed.connect(func(): _change_car(1))
	add_child(arrow_r)

	plate = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.04, 0.06, 0.82)
	sb.set_corner_radius_all(14)
	sb.border_color = Color(1, 1, 1, 0.1)
	sb.set_border_width_all(1)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	plate.add_theme_stylebox_override("panel", sb)
	plate.custom_minimum_size.x = 330
	plate.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(plate)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	plate.add_child(v)
	var top := HBoxContainer.new()
	top.alignment = BoxContainer.ALIGNMENT_CENTER
	top.add_theme_constant_override("separation", 10)
	v.add_child(top)
	plate_ban = BanIcon.new()
	plate_ban.custom_minimum_size = Vector2(26, 26)
	plate_ban.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(plate_ban)
	plate_name = Label.new()
	plate_name.add_theme_font_size_override("font_size", 24)
	top.add_child(plate_name)
	plate_state = Label.new()
	plate_state.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	plate_state.add_theme_font_size_override("font_size", 15)
	v.add_child(plate_state)
	var dh := HBoxContainer.new()
	dh.alignment = BoxContainer.ALIGNMENT_CENTER
	dh.add_theme_constant_override("separation", 6)
	v.add_child(dh)
	var GDm = load("res://scripts/garage_data.gd")
	for i in Game.SLOT_COUNT:
		if not GDm.slot_open(i):
			continue
		var d := SlotDot.new()
		d.slot = i
		d.custom_minimum_size = Vector2(26, 22)
		d.tooltip_text = "Macchina %d" % (i + 1)
		d.pressed.connect(func(): _select_car(i))
		dh.add_child(d)
		dots.append(d)


## Novità (megafono): ogni versione con cosa è nuovo, migliorato, corretto o tolto.
func _open_news() -> void:
	Game.news_seen = News.VERSION
	Game.save_game()
	var veil := ColorRect.new()
	veil.color = Color(0, 0, 0, 0.65)
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(veil)
	var mid := CenterContainer.new()
	mid.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.add_child(mid)
	var p := PanelContainer.new()
	var psb := Game._box(Color("141d28"), 20, 30)
	psb.border_color = Color(1, 1, 1, 0.08)
	psb.set_border_width_all(1)
	psb.content_margin_top = 22
	psb.content_margin_bottom = 20
	p.add_theme_stylebox_override("panel", psb)
	mid.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	p.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	v.add_child(head)
	var ic := UI.IconButton.new("news", 46)
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(ic)
	var t1 := Label.new()
	t1.text = "NOVITÀ"
	t1.add_theme_font_size_override("font_size", 30)
	t1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t1)
	var close := UI.IconButton.new("close", 46)
	close.tooltip_text = "Chiudi"
	close.pressed.connect(veil.queue_free)
	head.add_child(close)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var vs := get_viewport_rect().size
	sc.custom_minimum_size = Vector2(minf(820.0, vs.x - 120.0), minf(520.0, vs.y - 170.0))
	v.add_child(sc)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 18)
	sc.add_child(list)
	for ver in News.NEWS:
		var card := PanelContainer.new()
		var csb := Game._box(Color("1b2735"), 14, 18)
		csb.content_margin_top = 12
		csb.content_margin_bottom = 14
		if ver["v"] == News.VERSION:
			csb.border_color = Color("ff8a1f")
			csb.set_border_width_all(2)
		card.add_theme_stylebox_override("panel", csb)
		list.add_child(card)
		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 8)
		card.add_child(cv)
		var vh := HBoxContainer.new()
		cv.add_child(vh)
		var vl := Label.new()
		vl.text = "Versione " + str(ver["v"]) + ("   ·   ULTIMA" if ver["v"] == News.VERSION else "")
		vl.add_theme_font_size_override("font_size", 22)
		vl.add_theme_color_override("font_color", Color("ffd23f") if ver["v"] == News.VERSION else Color.WHITE)
		vl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vh.add_child(vl)
		var dl := Label.new()
		dl.text = str(ver["date"])
		dl.add_theme_font_size_override("font_size", 15)
		dl.add_theme_color_override("font_color", Color(1, 1, 1, 0.5))
		vh.add_child(dl)
		for it in ver["items"]:
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 12)
			cv.add_child(row)
			var k: Array = News.KINDS.get(it[0], News.KINDS["nuovo"])
			var tag := Label.new()
			tag.text = k[0]
			tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			tag.custom_minimum_size = Vector2(118, 0)
			tag.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			tag.add_theme_font_size_override("font_size", 13)
			tag.add_theme_color_override("font_color", Color.WHITE)
			var tsb := Game._box(k[1], 8, 4)
			tsb.content_margin_top = 3
			tsb.content_margin_bottom = 3
			tag.add_theme_stylebox_override("normal", tsb)
			row.add_child(tag)
			var tl := Label.new()
			tl.text = it[1]
			tl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			tl.add_theme_font_size_override("font_size", 17)
			tl.add_theme_color_override("font_color", Color(1, 1, 1, 0.88))
			row.add_child(tl)


## Impostazioni: audio (acceso/spento e volume), grafica e versione del gioco.
func _open_settings() -> void:
	var veil := ColorRect.new()
	veil.color = Color(0, 0, 0, 0.65)
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(veil)
	var mid := CenterContainer.new()
	mid.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.add_child(mid)
	var p := PanelContainer.new()
	var psb := Game._box(Color("141d28"), 20, 30)
	psb.border_color = Color(1, 1, 1, 0.08)
	psb.set_border_width_all(1)
	psb.content_margin_top = 22
	psb.content_margin_bottom = 20
	p.add_theme_stylebox_override("panel", psb)
	mid.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	p.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var t1 := Label.new()
	t1.text = "IMPOSTAZIONI"
	t1.add_theme_font_size_override("font_size", 30)
	t1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t1)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 26)
	v.add_child(cols)

	# ---- audio
	var a := _settings_card(cols, "AUDIO")
	for q in [["Musica", "music_on", "music_vol"], ["Effetti sonori", "sfx_on", "sfx_vol"]]:
		var row := VBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		a.add_child(row)
		var h := HBoxContainer.new()
		row.add_child(h)
		var l := Label.new()
		l.text = q[0]
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.add_theme_font_size_override("font_size", 20)
		h.add_child(l)
		var on := UI.Switch.new()
		on.button_pressed = Game.get(q[1])
		h.add_child(on)
		var vh := HBoxContainer.new()
		vh.add_theme_constant_override("separation", 10)
		row.add_child(vh)
		var vl := Label.new()
		vl.text = "Volume"
		vl.add_theme_font_size_override("font_size", 15)
		vl.add_theme_color_override("font_color", Color("8fa3b8"))
		vh.add_child(vl)
		var sl := HSlider.new()
		sl.custom_minimum_size = Vector2(220, 34)
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		sl.max_value = 1.0
		sl.step = 0.05
		sl.value = Game.get(q[2])
		UI.style_slider(sl)
		vh.add_child(sl)
		var pct := Label.new()
		pct.custom_minimum_size.x = 52
		pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		pct.text = "%d%%" % roundi(sl.value * 100)
		pct.add_theme_font_size_override("font_size", 16)
		vh.add_child(pct)
		var dim := func(x: bool):
			sl.editable = x
			vh.modulate.a = 1.0 if x else 0.4
		dim.call(on.button_pressed)
		on.toggled.connect(func(x: bool):
			Game.set(q[1], x)
			dim.call(x)
			Game.apply_audio())
		sl.value_changed.connect(func(x: float):
			Game.set(q[2], x)
			pct.text = "%d%%" % roundi(x * 100)
			Game.apply_audio())

	# ---- notifiche (sul telefono, solo se il giocatore le accende)
	var nt := Label.new()
	nt.text = "NOTIFICHE"
	nt.add_theme_font_size_override("font_size", 16)
	nt.add_theme_color_override("font_color", Color("ff8a1f"))
	a.add_child(nt)
	var nh := HBoxContainer.new()
	a.add_child(nh)
	var nl := Label.new()
	nl.text = "Lavori in officina finiti"
	nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nl.add_theme_font_size_override("font_size", 20)
	nh.add_child(nl)
	var non := UI.Switch.new()
	non.button_pressed = Game.notify_on
	nh.add_child(non)
	var nd := Label.new()
	nd.text = "Un avviso sul telefono quando una miglioria del garage è pronta."
	nd.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nd.custom_minimum_size.x = 340
	nd.add_theme_font_size_override("font_size", 14)
	nd.add_theme_color_override("font_color", Color("8fa3b8"))
	a.add_child(nd)
	non.toggled.connect(func(x: bool):
		Game.notify_on = x
		var n := GData.notifier()
		if x and n != null:
			n.call("askPermission")   # Android 13+: chiede il permesso la prima volta
		GData.notify_sync())


	# ---- grafica
	var g := _settings_card(cols, "GRAFICA")
	var ph := HBoxContainer.new()
	ph.add_theme_constant_override("separation", 6)
	g.add_child(ph)
	var preset_btns := {}
	var switches := {}
	var scale_sl := HSlider.new()
	var scale_l := Label.new()
	var refresh := func():
		for id in preset_btns:
			preset_btns[id].set_pressed_no_signal(Game.gfx_preset == id)
		for k in switches:
			switches[k].set_pressed_no_signal(bool(Game.gfx[k]))
		scale_sl.set_value_no_signal(float(Game.gfx["scale"]))
		scale_l.text = "%d%%" % roundi(float(Game.gfx["scale"]) * 100)
	for pr in [["alta", "Alta"], ["media", "Media"], ["bassa", "Leggera"]]:
		var b := Button.new()
		b.text = pr[1]
		b.toggle_mode = true
		b.theme_type_variation = "CatButton"
		b.custom_minimum_size = Vector2(0, 40)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func():
			Game.set_gfx_preset(pr[0])
			refresh.call())
		ph.add_child(b)
		preset_btns[pr[0]] = b
	var hint := Label.new()
	hint.text = "Leggera: per telefoni e computer poco potenti"
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", Color("8fa3b8"))
	g.add_child(hint)
	for k in ["shadows", "reflections", "ssao", "glow", "aa"]:
		var h := HBoxContainer.new()
		g.add_child(h)
		var tv := VBoxContainer.new()
		tv.add_theme_constant_override("separation", -4)
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(tv)
		var l := Label.new()
		l.text = Game.GFX_NAMES[k][0]
		l.add_theme_font_size_override("font_size", 18)
		tv.add_child(l)
		var d := Label.new()
		d.text = Game.GFX_NAMES[k][1]
		d.add_theme_font_size_override("font_size", 12)
		d.add_theme_color_override("font_color", Color("8fa3b8"))
		tv.add_child(d)
		var sw := UI.Switch.new()
		sw.custom_minimum_size = Vector2(88, 36)
		sw.toggled.connect(func(x: bool):
			Game.set_gfx(k, x)
			refresh.call())
		h.add_child(sw)
		switches[k] = sw
	var sh := HBoxContainer.new()
	sh.add_theme_constant_override("separation", 10)
	g.add_child(sh)
	var sl2 := Label.new()
	sl2.text = "Risoluzione 3D"
	sl2.add_theme_font_size_override("font_size", 18)
	sh.add_child(sl2)
	scale_sl.min_value = 0.5
	scale_sl.max_value = 1.0
	scale_sl.step = 0.05
	scale_sl.custom_minimum_size = Vector2(150, 34)
	scale_sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scale_sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UI.style_slider(scale_sl)
	scale_sl.value_changed.connect(func(x: float):
		Game.set_gfx("scale", x)
		scale_l.text = "%d%%" % roundi(x * 100))
	sh.add_child(scale_sl)
	scale_l.custom_minimum_size.x = 52
	scale_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	scale_l.add_theme_font_size_override("font_size", 16)
	sh.add_child(scale_l)
	refresh.call()

	# ---- piede: versione e chiusura
	var foot := HBoxContainer.new()
	v.add_child(foot)
	var ver := Label.new()
	ver.text = VERSION
	ver.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ver.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ver.add_theme_font_size_override("font_size", 14)
	ver.add_theme_color_override("font_color", Color(1, 1, 1, 0.4))
	foot.add_child(ver)
	var ok := Button.new()
	ok.text = "FATTO"
	ok.custom_minimum_size = Vector2(180, 52)
	ok.pressed.connect(func():
		Game.save_game()
		veil.queue_free())
	foot.add_child(ok)


func _settings_card(parent: Control, title: String) -> VBoxContainer:
	var c := PanelContainer.new()
	var sb := Game._box(Color("1b2735"), 14, 20)
	sb.content_margin_top = 14
	sb.content_margin_bottom = 16
	c.add_theme_stylebox_override("panel", sb)
	c.custom_minimum_size.x = 400
	c.size_flags_vertical = Control.SIZE_FILL
	parent.add_child(c)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	c.add_child(v)
	var l := Label.new()
	l.text = title
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_color", Color("ff8a1f"))
	v.add_child(l)
	return v


## Le gare servono una macchina pronta: altrimenti si va in garage.
func _go(path: String, needs_ready: bool) -> void:
	if needs_ready and not Game.car_ready():
		toast_l.text = "Macchina non conforme: prima finiscila in Garage!"
		toast_t = 2.5
		return
	Game.go(path)


## Cartello di divieto (macchina non conforme).
class BanIcon extends Control:
	func _draw() -> void:
		UI.draw_ban(self, size * 0.5, minf(size.x, size.y) * 0.5)


## Pallino di una macchina nel selettore: pieno se è quella in uso, rosso se non può correre.
class SlotDot extends Button:
	var slot := 0

	func _init() -> void:
		flat = true
		focus_mode = Control.FOCUS_NONE
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _draw() -> void:
		var c := size * 0.5
		var ok: bool = BL.ready_info(Game.slot_build(slot))["ready"]
		var col := Color("6ee07a") if ok else Color("ff6a5f")
		if slot == Game.active_slot:
			draw_circle(c, 7.0, col)
			draw_arc(c, 9.5, 0, TAU, 24, Color(1, 1, 1, 0.8), 1.5, true)
		else:
			draw_circle(c, 5.0, Color(col, 0.45))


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
	var lock_level := 0     # livello che serve per aprirlo (0 = aperto)
	var badge := 0          # pallino con un numero (ricompense da riscuotere)
	var locked := false:
		set(v):
			locked = v
			queue_redraw()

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
		if locked:
			# macchina non conforme: cubotto spento con il cartello di divieto
			var veil := StyleBoxFlat.new()
			veil.bg_color = Color(0.05, 0.06, 0.08, 0.55)
			veil.set_corner_radius_all(18)
			draw_style_box(veil, r)
			UI.draw_ban(self, r.position + Vector2(r.size.x - 58, 50), 22.0)
		var font := ThemeDB.fallback_font
		if lock_level > 0:
			# bloccato dal livello: velo, lucchetto e livello richiesto
			var veil2 := StyleBoxFlat.new()
			veil2.bg_color = Color(0.04, 0.05, 0.07, 0.62)
			veil2.set_corner_radius_all(18)
			draw_style_box(veil2, r)
			var lc := r.position + Vector2(r.size.x - 58, 46)
			draw_circle(lc, 26.0, Color(0, 0, 0, 0.45))
			draw_arc(lc + Vector2(0, -5), 9.0, PI, TAU, 14, Color.WHITE, 4.0, true)
			draw_rect(Rect2(lc + Vector2(-13, -5), Vector2(26, 20)), Color.WHITE)
			draw_circle(lc + Vector2(0, 4), 3.5, Color("20252e"))
			var lt := "LIV. %d" % lock_level
			var lw := font.get_string_size(lt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
			var pill := StyleBoxFlat.new()
			pill.bg_color = Color("ffd23f")
			pill.set_corner_radius_all(11)
			draw_style_box(pill, Rect2(lc + Vector2(-lw - 56, -11), Vector2(lw + 20, 22)))
			draw_string(font, lc + Vector2(-lw - 46, 5), lt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color("2a2000"))
		if badge > 0:
			var bc := r.position + Vector2(r.size.x - 14, 10)
			var pul := 1.0 + 0.1 * sin(Time.get_ticks_msec() * 0.008)
			draw_circle(bc, 15.0 * pul, Color("e53935"))
			draw_arc(bc, 15.0 * pul, 0, TAU, 24, Color.WHITE, 2.0, true)
			var bt := str(badge)
			var bw := font.get_string_size(bt, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
			draw_string(font, bc + Vector2(-bw * 0.5, 6), bt, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color.WHITE)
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
			"shop":
				# borsa della spesa con la stella
				var bag := Rect2(c + Vector2(-s * 0.75, -s * 0.35), Vector2(s * 1.5, s * 1.2))
				draw_arc(c + Vector2(0, -s * 0.35), s * 0.42, PI, TAU, 16, w, 4.0, true)
				draw_rect(bag, w)
				_star(c + Vector2(0, s * 0.25), s * 0.35, d)
			"events":
				# calendario con la stella
				var cr := Rect2(c + Vector2(-s * 0.85, -s * 0.7), Vector2(s * 1.7, s * 1.55))
				draw_rect(cr, w)
				draw_rect(Rect2(cr.position, Vector2(cr.size.x, s * 0.42)), d)
				for kx in [-0.45, 0.45]:
					draw_line(c + Vector2(s * kx, -s * 0.95), c + Vector2(s * kx, -s * 0.5), w, 5.0)
				_star(c + Vector2(0, s * 0.32), s * 0.42, d)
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


## Profilo in alto nel menu: casco, nome, livello e barra dell'esperienza. Si tocca per aprirlo.
class ProfileChip extends Button:
	var t := 0.0
	var hot := 0.0

	func _init() -> void:
		flat = true
		focus_mode = Control.FOCUS_NONE
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		tooltip_text = "Il tuo profilo"

	func _ready() -> void:
		var w := ThemeDB.fallback_font.get_string_size(Game.player_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
		custom_minimum_size = Vector2(maxf(w, 120.0) + 96, 62)

	func _process(delta: float) -> void:
		t += delta
		hot = move_toward(hot, 1.0 if is_hovered() else 0.0, delta * 6.0)
		queue_redraw()

	func _draw() -> void:
		var r := Rect2(Vector2(22, 6), size - Vector2(22, 12))
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0, 0, 0, 0.45 + 0.15 * hot)
		sb.border_color = Color(0.23, 0.63, 1.0, 0.35 + 0.5 * hot)
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(int(r.size.y * 0.5))
		draw_style_box(sb, r)
		var c := Vector2(31, size.y * 0.5)
		Profile.draw_avatar(self, c, 27.0, Game.avatar)
		# livello nel tondino
		var bc := c + Vector2(20, 18)
		draw_circle(bc, 12.0, Color("0b1a2b"))
		draw_circle(bc, 10.0, Color("3aa0ff"))
		var font := ThemeDB.fallback_font
		var lv := str(Game.level_num())
		var lw := font.get_string_size(lv, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		draw_string(font, bc + Vector2(-lw * 0.5, 5), lv, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.WHITE)
		draw_string(font, Vector2(70, 30), Game.player_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color.WHITE)
		# barra XP sotto il nome
		var pr: Array = Profile.progress(Game.xp)
		var br := Rect2(Vector2(70, 38), Vector2(size.x - 90, 8))
		draw_rect(br, Color(1, 1, 1, 0.12))
		var f := float(pr[0]) / float(pr[1])
		draw_rect(Rect2(br.position, Vector2(br.size.x * f, br.size.y)), Color("3aa0ff"))
		var sh := fmod(t * 0.4, 1.0)
		if f > 0.05:
			draw_rect(Rect2(br.position + Vector2(br.size.x * f * sh, 0), Vector2(6, br.size.y)), Color(1, 1, 1, 0.35))


# ================================================================ tutorial: ultime cose

## Ultimo pezzo del tutorial: i pulsanti del menu, Torneo e amici (con i livelli per sbloccarli) e il profilo.
func _menu_tutorial() -> void:
	var ov := Overlay.new()
	add_child(ov)
	var blk := func(i: int) -> Callable:
		return func() -> Rect2: return (blocks[i] as Control).get_global_rect().grow(4) if i < blocks.size() else Rect2()
	ov.run([
		{"text": "Che gara, {name}! Questo è il menu principale: da qui parte tutto. Ti spiego le ultime cose e poi la pista è tua.", "mood": "happy", "count": "1/8"},
		{"text": "[b]STORIA[/b]: 5 capitoli per diventare campione. Ogni capitolo superato apre qualcosa di nuovo: il primo apre la cabina di verniciatura!", "mood": "point", "hole": blk.call(0), "count": "2/8"},
		{"text": "[b]GARAGE[/b]: il tuo garage, da rimettere a nuovo con i crediti che vinci. Ricordati del PC!", "mood": "point", "hole": blk.call(1), "count": "3/8"},
		{"text": "[b]TORNEO[/b]: gare a gradi, da Legno a Campione, con la classifica di tutto il mondo. Ogni mese finisce la stagione e ricevi il trofeo del grado che hai raggiunto. [color=#d9661a]Si sblocca al livello %d.[/color]" % Profile.LV_TOURNEY, "mood": "point", "hole": blk.call(2), "count": "4/8"},
		{"text": "[b]PARTITE AMICHEVOLI[/b]: sfida i tuoi amici o i bot sulla pista che vuoi. [color=#d9661a]Si sblocca al livello %d.[/color]" % Profile.LV_FRIENDLY, "mood": "point", "hole": blk.call(3), "count": "5/8"},
		{"text": "Il tuo [b]profilo[/b]: livello, esperienza, vittorie e trofei di stagione. Ogni gara ti dà esperienza, anche se arrivi ultimo: corri e sali di livello!", "mood": "happy",
			"hole": func() -> Rect2: return prof_chip.get_global_rect().grow(4) if prof_chip else Rect2(), "count": "6/8"},
		{"text": "[b]NEGOZIO[/b]: livree, cromature, skin delle piste e le sfide del giorno e della settimana.", "mood": "point", "hole": blk.call(4), "count": "7/8"},
		{"text": "Il resto lo scopri correndo. Io sto sempre in officina, se ti serve una mano. Buona fortuna, {name}!", "mood": "happy", "button": "FINE ✓", "count": "8/8"},
	])
	var done := func():
		Game.tut_step = "done"
		Game.save_game()
		ov.queue_free()
	ov.finished.connect(done)
	ov.skipped.connect(done)


## Fine stagione: il trofeo del grado raggiunto va nella bacheca del profilo.
func _season_popup() -> void:
	var Seasons = load("res://scripts/seasons.gd")
	var Ranked = load("res://scripts/ranked.gd")
	var pz: Dictionary = Game.season_prize
	Game.season_prize = {}
	var ti := 0
	for k in Ranked.TIERS.size():
		if Ranked.TIERS[k]["id"] == str(pz.get("tier", "")):
			ti = k
	var veil := ColorRect.new()
	veil.color = Color(0, 0, 0, 0.6)
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(veil)
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	veil.add_child(cc)
	var card := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.07, 0.11, 0.96)
	sb.set_corner_radius_all(24)
	sb.set_border_width_all(2)
	sb.border_width_top = 6
	sb.border_color = Ranked.color(ti)
	sb.set_content_margin_all(28)
	card.add_theme_stylebox_override("panel", sb)
	card.custom_minimum_size = Vector2(520, 0)
	cc.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	card.add_child(v)
	var t := Label.new()
	t.text = "STAGIONE FINITA!"
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_font_size_override("font_size", 34)
	v.add_child(t)
	var cup := CupView.new()
	cup.tier = ti
	cup.custom_minimum_size = Vector2(0, 150)
	v.add_child(cup)
	var l := Label.new()
	l.text = "Stagione di %s: hai chiuso in %s, %d° in classifica.
Il trofeo %s è nella bacheca del tuo profilo!" % [
		Seasons.label(str(pz.get("season", ""))), Ranked.tier(ti)["name"], int(pz.get("rank", 0)), Ranked.tier(ti)["name"]]
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(l)
	var ok := Button.new()
	ok.text = "EVVIVA!"
	ok.custom_minimum_size = Vector2(200, 54)
	ok.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	ok.pressed.connect(veil.queue_free)
	v.add_child(ok)


class CupView extends Control:
	var tier := 0
	var t := 0.0

	func _process(delta: float) -> void:
		t += delta
		queue_redraw()

	func _draw() -> void:
		var Seasons = load("res://scripts/seasons.gd")
		var c := size * 0.5 + Vector2(0, sin(t * 2.0) * 4.0)
		for k in 8:
			var a := t * 0.6 + k * TAU / 8.0
			draw_line(c, c + Vector2.from_angle(a) * 90.0, Color(1, 0.85, 0.3, 0.12), 10.0)
		Seasons.draw_cup(self, c, 52.0, tier)
