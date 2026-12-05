extends Control
## Garage visto dall'alto: la macchina in uso entra dal portone e si ferma sul ponte.
## Si trascina per guardarsi intorno e si tocca per interagire:
##   - la macchina (o il banco dei componenti) apre l'officina dei componenti;
##   - la cabina di verniciatura: colore, finitura e adesivi (si apre con il capitolo 1 della Storia);
##   - il gommista: le gomme comprate al PC, montate con cric e avvitatore;
##   - il PC: catalogo per migliorare l'officina e comprare ricambi, arredi e skin;
##   - i parcheggi: fino a 4 macchine, da portare sul ponte o da ricominciare.
## In alto lo stato della macchina è un simbolo (visto verde, punto esclamativo arancione, divieto rosso).

const PM = preload("res://scripts/part_models.gd")
const BL = preload("res://scripts/build_logic.gd")
const Catalog = preload("res://scripts/catalog.gd")
const Look = preload("res://scripts/look.gd")
const CarFx = preload("res://scripts/car_fx.gd")
const GP = preload("res://scripts/garage_props.gd")
const MK = preload("res://scripts/mesh_kit.gd")
const Sfx = preload("res://scripts/sfx.gd")
const CoinBadge = preload("res://scripts/coin_badge.gd")
const UI = preload("res://scripts/ui_kit.gd")
const Shop = preload("res://scripts/shop_items.gd")
const GD = preload("res://scripts/garage_data.gd")
const Icons = preload("res://scripts/garage_icons.gd")
const PCScreen = preload("res://scripts/garage_pc.gd")
const GarageTut = preload("res://scripts/garage_tutorial.gd")

signal pc_opened(screen: Control)
signal pc_closed

const DRIVE_SPEED := 3.6
const STICKER_COLORS := ["ffffff", "111111", "ffd23f", "ff8a1f", "e53935", "1e88e5", "2ecc71", "8e44ad", "00e5ff", "c0c0c0"]
const TIRE_TIPS := {
	"ti_med": "Va bene su tutte le piste",
	"ti_soft": "Per le curve strette: Passo Innevato, Prato Verde",
	"ti_hard": "Per i rettilinei: Canyon del Deserto",
	"ti_big": "Per correre forte: Città di Notte",
	"ti_sponge": "Per i salti: Spiaggia al Tramonto",
	"ti_low": "Per tenere la strada: Passo Innevato",
}

var vp: SubViewport
var svc: SubViewportContainer
var cam: Camera3D
var world: Node3D
var props := {}
var sfx: Sfx

# macchine: una per posto (null se vuoto) {holder, inner, fx, segs, seg_t, spot, heading}
var cars: Array = [null, null, null, null]
var props_root: Node3D
var pc: Control
var _tick_t := 0.0
var _anim_t := 0.0
var mode := "overview"        # overview, moving, paint, tires
# tutorial: la telecamera segue il giro di Mastro Volt
var tut: Node
var tour_on := false
var tour_look := Vector3.ZERO
var tour_off := Vector3(0, 7.5, 4.5)
var pending_mode := ""
var _entering := false         # la macchina sta entrando dal portone: un tocco la fa arrivare subito

# telecamera
var cam_target := Vector3(-0.3, 0, 0.3)
var cam_h := 9.4
var orbit_yaw := 0.6
var orbit_pitch := 0.5
var orbit_dist := 3.3
var cam_pos_s := Vector3.ZERO
var cam_look_s := Vector3.ZERO
var _cam_init := false

# input
var _press := false
var _press_pos := Vector2.ZERO
var _dragging := false
var _drag_sticker := false
var _touches := {}
var _pinch_d := 0.0
var hover_zone := ""

# vernice e livrea
var sticker_tool := ""
var sticker_col := "ffffff"
var sticker_size := 0.26
var sticker_rot := 0.0
var sel_sticker := -1
var sel_ring: MeshInstance3D

# gommista
var tire_axle := "all"
var tire_pick := "ti_med"
var tire_busy := false

# interfaccia
var coins: Control
var hint: Label
var hint_t := 8.0
var bottom_bar: HBoxContainer
var top_bar: Control
var status_chip: StatusChip
var weight_chip: WeightChip
var slot_pills: Array = []
var work_chip: WorkChip
var dock := {}
var paint_panel: PanelContainer
var tire_panel: PanelContainer
var popup: PanelContainer
var toast_l: Label
var toast_t := 0.0
var confirm: ConfirmationDialog
var pending_reset := -1
var paint_tabs := {}
var paint_pages := {}
var finish_btns := {}
var paint_cans: Array = []
var paint_picker: ColorPickerButton
var sticker_btns := {}
var size_slider: HSlider
var rot_slider: HSlider
var tire_btns := {}
var axle_btns := {}
var tire_now: Label
var tire_go: Button


func _ready() -> void:
	theme = Game.get_theme()
	if Game.mode == "tutorial":
		Game.mode = "free"
	sfx = Sfx.new()
	add_child(sfx)
	_demo_args()
	_build_world()
	_build_ui()
	_spawn_cars()
	_refresh_ui()
	# avvio diretto in una zona (per le foto di prova): -- --station=paint|tires [--page=livery] [--demo-livery]
	var st := _arg("--station=")
	if st != "":
		if _arg("--demo-livery") != "" or OS.get_cmdline_user_args().has("--demo-livery"):
			Game.livery = [
				{"id": "fiamme", "p": [0.3, 0.2, -0.2], "n": [0.3, 1, 0], "rot": 1.57, "size": 0.45, "col": "ff8a1f"},
				{"id": "numero", "p": [0, 0.3, 0.1], "n": [0, 1, 0], "rot": 0.0, "size": 0.3, "col": "ffffff"},
				{"id": "stella", "p": [-0.45, 0.12, 0.3], "n": [-1, 0.2, 0], "rot": 0.0, "size": 0.22, "col": "ffd23f"},
			]
			_refresh_livery()
		_enter_station(st)
		if _arg("--page=") != "":
			_show_paint_page.call_deferred(_arg("--page="))
	elif Game.tut_step in ["garage", "pc", "build", "race"]:
		tut = GarageTut.new()
		tut.g = self
		add_child(tut)


## Foto di prova dell'officina (non salvano niente): -- --demo-lv=5 [--demo-skin=notte] [--demo-work=ponte]
## [--demo-decor] [--demo-open] [--pc=gomme] [--demo-credits=9000]
func _demo_args() -> void:
	var lv := _arg("--demo-lv=")
	var sk := _arg("--demo-skin=")
	var wk := _arg("--demo-work=")
	var pcat := _arg("--pc=")
	var demo := lv != "" or sk != "" or wk != "" or _arg("--demo-decor") != "" or _arg("--demo-open") != "" or _arg("--demo-credits=") != ""
	if not demo and pcat == "":
		return
	if demo:
		Game.set_meta("no_save", true)
	if lv != "":
		for id in GD.ORDER:
			Game.garage["lv"][id] = clampi(int(lv), 1, 5)
	if sk != "":
		Game.garage["skin"] = sk
	if wk != "":
		Game.garage["job"] = {"id": wk, "to": GD.lv(wk) + 1, "end": GD.now() + 600, "dur": 900}
	if _arg("--demo-decor") != "":
		Game.garage["decor"] = []
		for d in GD.DECOR:
			Game.garage["decor"].append(d["id"])
		Game.garage["sign"] = "OFFICINA TURBO"
	if _arg("--demo-open") != "":
		Game.story_done = maxi(Game.story_done, 1)
		Game.garage["slot3"] = true
		Game.garage["slot4"] = true
	if _arg("--demo-credits=") != "":
		Game.credits = int(_arg("--demo-credits="))
	if pcat != "":
		_open_pc.call_deferred(pcat)


func _arg(prefix: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(prefix):
			return a.substr(prefix.length()) if a.length() > prefix.length() else "1"
	return ""


# ================================================================ mondo 3D

func _build_world() -> void:
	svc = SubViewportContainer.new()
	svc.stretch = true
	svc.set_anchors_preset(Control.PRESET_FULL_RECT)
	svc.mouse_filter = Control.MOUSE_FILTER_STOP
	svc.gui_input.connect(_view_input)
	add_child(svc)
	vp = SubViewport.new()
	vp.msaa_3d = Viewport.MSAA_4X
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	svc.add_child(vp)
	world = Node3D.new()
	vp.add_child(world)
	var env_node := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("1a120c")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("c9d4e6")
	e.ambient_light_energy = 0.4
	Look.polish_env(e, 0.3)
	Look.studio(e, 0.9)
	e.ssr_enabled = true
	e.ssr_max_steps = 40
	env_node.environment = e
	world.add_child(env_node)
	var s := Look.sun(world, Vector3(-58, 32, 0), 0.45, Color("fff1de"), 12.0)
	s.shadow_opacity = 0.6
	_build_props()
	cam = Camera3D.new()
	cam.fov = 40
	cam.far = 200
	world.add_child(cam)
	cam.current = true
	sel_ring = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.46
	tm.outer_radius = 0.5
	tm.rings = 32
	tm.ring_segments = 4
	sel_ring.mesh = tm
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.albedo_color = Color("ff8a1f")
	rm.no_depth_test = true
	sel_ring.material_override = rm
	sel_ring.visible = false
	world.add_child(sel_ring)


## Attrezzature, pareti, arredi: si rifanno da capo quando l'officina cambia (miglioria finita, skin, arredi).
func _build_props() -> void:
	if props_root:
		world.remove_child(props_root)
		props_root.free()
	props_root = Node3D.new()
	world.add_child(props_root)
	props = GP.build(props_root, GD.look())
	hover_zone = ""


func _spawn_cars() -> void:
	for i in Game.SLOT_COUNT:
		if not GD.slot_open(i) or BL.chassis(Game.slot_build(i)).is_empty():
			continue
		var c := _make_car(i)
		cars[i] = c
		if i == Game.active_slot:
			# entra dal portone e si ferma sul ponte
			c["holder"].position = Vector3(0, 0, GP.DOOR_Z + 2.5)
			c["heading"] = Vector3(0, 0, -1)
			if _arg("--station=") != "":
				c["holder"].position = GP.LIFT
			else:
				_drive(c, GP.route_enter(), "overview", 0.7)
				_open_door()
				_entering = true
		else:
			c["holder"].position = GP.BAYS[i]
			c["heading"] = Vector3(0, 0, -1)
	_apply_headings(0.0, true)


func _make_car(i: int) -> Dictionary:
	var holder := Node3D.new()
	world.add_child(holder)
	var inner := Node3D.new()
	holder.add_child(inner)
	var c := {"slot": i, "holder": holder, "inner": inner, "segs": [], "seg_t": 0.0, "delay": 0.0,
		"heading": Vector3(0, 0, -1), "speed": 0.0, "fx": null}
	_rebuild_car(c)
	return c


func _rebuild_car(c: Dictionary) -> void:
	var i: int = c["slot"]
	var look := Game.slot_look(i)
	look["lights"] = true
	PM.build_car(c["inner"], Game.slot_build(i), Game.slot_color(i), true, 1.0, look)
	c["fx"] = CarFx.attach(c["inner"], Game.slot_build(i), false, false)


func _open_door() -> void:
	var slats: Node3D = props["door"]
	if slats.has_meta("tw"):
		(slats.get_meta("tw") as Tween).kill()
	var tw := create_tween()
	tw.tween_property(slats, "position:y", 1.1, 0.9).set_trans(Tween.TRANS_SINE)
	tw.tween_interval(2.6)
	tw.tween_property(slats, "position:y", 0.0, 1.2).set_trans(Tween.TRANS_SINE)
	slats.set_meta("tw", tw)


## Fa seguire alla macchina un tragitto di garage_props. A fine corsa si passa alla modalità "then".
func _drive(c: Dictionary, route: Array, then: String, delay := 0.0) -> void:
	var list := []
	for sg in route:
		var curve := GP.curve_of(sg)
		var length := curve.get_baked_length()
		list.append({"curve": curve, "len": length, "dur": length / DRIVE_SPEED + 0.2, "rev": sg["rev"]})
	c["segs"] = list
	c["seg_t"] = 0.0
	c["delay"] = delay
	mode = "moving"
	pending_mode = then
	_refresh_ui()


func _route_time(route: Array) -> float:
	var t := 0.0
	for sg in route:
		t += GP.curve_of(sg).get_baked_length() / DRIVE_SPEED + 0.2
	return t


func _process(delta: float) -> void:
	toast_t -= delta
	toast_l.modulate.a = clampf(toast_t, 0.0, 1.0)
	hint_t -= delta
	hint.modulate.a = clampf(hint_t, 0.0, 1.0)
	_animate_props(delta)
	# lavori dell'officina: si controlla una volta al secondo
	_tick_t -= delta
	if _tick_t <= 0.0:
		_tick_t = 1.0
		work_chip.refresh()
		var done := GD.tick()
		if done != "":
			sfx.play("ok")
			_toast("%s migliorato al livello %d: %s!" % [GD.STATIONS[done]["name"], GD.lv(done), GD.LV_NAMES[GD.lv(done)]])
			_world_changed()
	var any_moving := false
	for c in cars:
		if c == null:
			continue
		if not (c["segs"] as Array).is_empty():
			any_moving = true
			_step_car(c, delta)
		else:
			c["fx"].update(delta, 0.0, 0.0, 0.0, false, false, false, false, false)
	_apply_headings(delta, false)
	if mode == "moving" and not any_moving:
		_entering = false
		mode = pending_mode
		_on_arrived()
	_update_camera(delta)


## Luci che sfarfallano (officina rovinata), anelli olografici, lampeggianti del cantiere, drone.
func _animate_props(delta: float) -> void:
	_anim_t += delta
	for l in props.get("flicker", []):
		var on := sin(_anim_t * 23.0) * sin(_anim_t * 3.7 + float(l.get_instance_id() % 7)) > -0.55
		(l as Light3D).visible = on
	for sp in props.get("spin", []):
		var n: Node3D = sp["node"]
		if sp.get("swing", false):
			n.rotation.y = sin(_anim_t * float(sp["speed"])) * 1.2
		else:
			n.rotation.y += delta * float(sp["speed"])
	for b in props.get("beacons", []):
		(b as Node3D).rotation.y += delta * 5.0
	var dr = props.get("drone", null)
	if dr:
		(dr as Node3D).position = GP.LIFT + Vector3(sin(_anim_t * 0.4) * 0.8, 1.3 + sin(_anim_t * 1.7) * 0.05, cos(_anim_t * 0.4) * 0.6 - 0.3)
		(dr as Node3D).rotation.y = -_anim_t * 0.4


## L'officina è cambiata: si rifà il mondo (se non c'è nulla in movimento) e l'interfaccia.
func _world_changed() -> void:
	if mode == "overview" and not tire_busy:
		_build_props()
	_refresh_ui()


func _step_car(c: Dictionary, delta: float) -> void:
	if c["delay"] > 0.0:
		c["delay"] -= delta
		c["fx"].update(delta, 0.0, 0.0, 0.0, false, false, false, false, false)
		return
	var sg: Dictionary = c["segs"][0]
	c["seg_t"] += delta
	var u := clampf(c["seg_t"] / sg["dur"], 0.0, 1.0)
	var e := u * u * (3.0 - 2.0 * u)
	var holder: Node3D = c["holder"]
	var prev := holder.position
	var ps := GP.pose(sg["curve"], e * float(sg["len"]), sg["rev"])
	var p: Vector3 = ps[0]
	holder.position = Vector3(p.x, holder.position.y, p.z)
	var mv := holder.position - prev
	mv.y = 0
	var spd := mv.length() / maxf(delta, 0.0001)
	c["heading"] = ps[1]
	var braking := u > 0.6
	var signed := -spd if sg["rev"] else spd
	c["fx"].update(delta, signed, (-0.05 if braking else 0.04) * (-1.0 if sg["rev"] else 1.0), 0.0,
		not sg["rev"] and u < 0.35 and spd > 1.0, braking or sg["rev"], false, false, false)
	if u >= 1.0:
		(c["segs"] as Array).pop_front()
		c["seg_t"] = 0.0
		if (c["segs"] as Array).is_empty():
			# fine corsa: posizione e direzione esatte, nessun residuo che la lasci storta
			var end := GP.pose(sg["curve"], float(sg["len"]), sg["rev"])
			holder.position = Vector3(end[0].x, holder.position.y, end[0].z)
			c["heading"] = end[1]


func _apply_headings(delta: float, snap: bool) -> void:
	for c in cars:
		if c == null:
			continue
		var holder: Node3D = c["holder"]
		var want := Basis.looking_at(c["heading"], Vector3.UP)
		if snap:
			holder.basis = want
		else:
			# la direzione viene dal percorso, che è già morbido: nessun ritardo che lasci la macchina storta
			var k := 1.0 - exp(-40.0 * delta)
			holder.basis = Basis(holder.basis.get_rotation_quaternion().slerp(want.get_rotation_quaternion(), k))


func _active() -> Dictionary:
	var c = cars[Game.active_slot]
	return c if c != null else {}


func _car_pos(c: Dictionary) -> Vector3:
	return (c["holder"] as Node3D).position


## Non si aspetta l'entrata della macchina: al primo tocco (su un pulsante o sul garage) è già sul ponte.
func _input(ev: InputEvent) -> void:
	if _entering and ev is InputEventMouseButton and ev.pressed:
		_finish_entry()


func _finish_entry() -> void:
	_entering = false
	for c in cars:
		if c == null or (c["segs"] as Array).is_empty():
			continue
		var last: Dictionary = (c["segs"] as Array).back()
		var end := GP.pose(last["curve"], float(last["len"]), last["rev"])
		var holder: Node3D = c["holder"]
		holder.position = Vector3(end[0].x, holder.position.y, end[0].z)
		c["heading"] = end[1]
		c["segs"] = []
		c["seg_t"] = 0.0
		c["delay"] = 0.0
	_apply_headings(0.0, true)
	if mode == "moving":
		mode = pending_mode
		_on_arrived()


func _on_arrived() -> void:
	match mode:
		"paint":
			orbit_yaw = 0.5
			orbit_pitch = 0.8
			orbit_dist = 3.3
			_refresh_ui()
			_show_paint_page("color")
			# prova automatica: -- --demo-click=x,y mette una stella dove si clicca
			var dc := _arg("--demo-click=")
			if dc != "":
				_show_paint_page("livery")
				_pick_tool("fulmine")
				sticker_col = "ffd23f"
				var xy := dc.split(",")
				print("adesivo messo: ", _sticker_press(Vector2(float(xy[0]), float(xy[1]))), " totale ", Game.livery.size())
		"tires":
			orbit_yaw = -0.9
			orbit_pitch = 0.45
			orbit_dist = 3.1
			_refresh_ui()
		_:
			_refresh_ui()


# ================================================================ telecamera

func _update_camera(delta: float) -> void:
	var pos: Vector3
	var look: Vector3
	# mentre la macchina si sposta la telecamera resta in alto: scende solo quando è ferma al posto
	var focus := mode == "paint" or mode == "tires"
	var ac := _active()
	if tour_on:
		look = tour_look
		pos = tour_look + tour_off
	elif focus and not ac.is_empty():
		var t := _car_pos(ac) + Vector3(0, 0.15, 0)
		var dir := Vector3(sin(orbit_yaw) * cos(orbit_pitch), sin(orbit_pitch), cos(orbit_yaw) * cos(orbit_pitch))
		# con il pannello a destra la macchina si sposta un po' a sinistra
		var right := Vector3(cos(orbit_yaw), 0, -sin(orbit_yaw))
		pos = t + dir * orbit_dist + right * orbit_dist * 0.22
		look = t + right * orbit_dist * 0.22
	elif mode == "moving" and not ac.is_empty() and pending_mode != "overview":
		# la segue dall'alto, senza passare fra muri e portone
		look = cam_target.lerp(_car_pos(ac), 0.55)
		pos = look + Vector3(0, cam_h * 0.85, cam_h * 0.42)
	elif mode == "moving":
		# scambio di macchine: si allarga per tenere in vista anche la corsia di manovra
		look = Vector3(cam_target.x * 0.4, 0, 1.15)
		pos = look + Vector3(0, maxf(cam_h, 10.2), maxf(cam_h, 10.2) * 0.4)
	else:
		cam_target.x = clampf(cam_target.x, GP.ROOM.position.x + 0.8, GP.ROOM.end.x - 0.8)
		cam_target.z = clampf(cam_target.z, GP.ROOM.position.y + 0.4, GP.ROOM.end.y + 0.8)
		pos = cam_target + Vector3(0, cam_h, cam_h * 0.45)
		look = cam_target
	var k := 1.0 - exp(-5.0 * delta)
	if not _cam_init:
		cam_pos_s = pos
		cam_look_s = look
		_cam_init = true
	cam_pos_s = cam_pos_s.lerp(pos, k)
	cam_look_s = cam_look_s.lerp(look, k)
	cam.position = cam_pos_s
	cam.look_at(cam_look_s, Vector3.UP)
	_hide_occluders(focus)


## Vero se un oggetto (centro e raggio) sta nel cono di vista fra l'occhio e la macchina.
func _blocks(eye: Vector3, tgt: Vector3, c: Vector3, r: float) -> bool:
	var dist := eye.distance_to(tgt)
	var dir := (tgt - eye) / maxf(dist, 0.01)
	var along := (c - eye).dot(dir)
	if along < -r or along > dist - 0.35:
		return false
	return (c - eye - dir * along).length() < r + 0.9 * clampf(along / dist, 0.0, 1.0)


## In primo piano: spariscono muri, portone e attrezzi fra telecamera e macchina, e i muri di fondo
## si alzano fino a chiudere la visuale, così di lato si vede una stanza e non il prato.
func _hide_occluders(focus: bool) -> void:
	var tgt := _car_pos(_active()) + Vector3(0, 0.12, 0) if focus and not _active().is_empty() else Vector3.ZERO
	var eye := cam.position
	for w in props["walls"]:
		var d: float = (eye - (w["at"] as Vector3)).dot(w["out"])
		var nd: Node3D = w["node"]
		nd.visible = not (focus and d > -0.35) and (focus or not w.get("near_only", false))
		if w.get("tall", false):
			var h := 3.4 if focus else 1.0
			nd.scale.y = h
			nd.position.y = GP.WALL_H * 0.5 * h
	for s in props["booth_sides"]:
		var d2: float = (eye - (s["at"] as Vector3)).dot(s["out"])
		(s["node"] as Node3D).visible = not (mode == "paint" and d2 > -0.7) and not (mode == "tires")
	(props["wide_floor"] as Node3D).visible = focus
	for o in props["movable"]:
		(o["node"] as Node3D).visible = not (focus and _blocks(eye, tgt, o["at"], o["r"]))
	for i in cars.size():
		if cars[i] != null:
			(cars[i]["holder"] as Node3D).visible = i == Game.active_slot or not (focus and _blocks(eye, tgt, _car_pos(cars[i]), 0.95))
	for i in props.get("bay_locks", {}):
		(props["bay_locks"][i] as Node3D).visible = not focus


# ================================================================ input

func _view_input(ev: InputEvent) -> void:
	if ev is InputEventScreenTouch:
		if ev.pressed:
			_touches[ev.index] = ev.position
		else:
			_touches.erase(ev.index)
		_pinch_d = _pinch_dist()
		return
	if ev is InputEventScreenDrag:
		_touches[ev.index] = ev.position
		if _touches.size() >= 2:
			var d := _pinch_dist()
			if _pinch_d > 0.0 and d > 0.0:
				_zoom(_pinch_d / d)
			_pinch_d = d
			_dragging = true
		return
	if ev is InputEventMagnifyGesture:
		_zoom(1.0 / ev.factor)
		return
	if ev is InputEventMouseButton:
		if ev.button_index == MOUSE_BUTTON_WHEEL_UP and ev.pressed:
			_zoom(0.9)
		elif ev.button_index == MOUSE_BUTTON_WHEEL_DOWN and ev.pressed:
			_zoom(1.1)
		elif ev.button_index == MOUSE_BUTTON_LEFT:
			if ev.pressed:
				_press = true
				_press_pos = ev.position
				_dragging = false
				_drag_sticker = mode == "paint" and _sticker_press(ev.position)
			else:
				if _press and not _dragging and not _drag_sticker and _touches.size() < 2:
					_tap(ev.position)
				_press = false
				_drag_sticker = false
		return
	if ev is InputEventMouseMotion:
		if _press and _touches.size() < 2:
			if _drag_sticker:
				_move_sticker(ev.position)
				return
			if not _dragging and ev.position.distance_to(_press_pos) > 8.0:
				_dragging = true
			if _dragging:
				if mode == "paint" or mode == "tires":
					orbit_yaw -= ev.relative.x * 0.008
					orbit_pitch = clampf(orbit_pitch + ev.relative.y * 0.006, 0.18, 1.35)
				elif mode == "overview" or mode == "moving":
					var s := cam_h / 600.0
					cam_target -= Vector3(ev.relative.x * s, 0, ev.relative.y * s)
		elif mode == "overview":
			_hover(ev.position)


func _pinch_dist() -> float:
	if _touches.size() < 2:
		return 0.0
	var v := _touches.values()
	return (v[0] as Vector2).distance_to(v[1])


func _zoom(f: float) -> void:
	if mode == "paint" or mode == "tires":
		orbit_dist = clampf(orbit_dist * f, 1.6, 6.0)
	else:
		cam_h = clampf(cam_h * f, 2.5, 11.0)


func _ground(pos: Vector2) -> Vector3:
	var o := cam.project_ray_origin(pos)
	var d := cam.project_ray_normal(pos)
	if absf(d.y) < 0.0001:
		return Vector3(1e6, 0, 1e6)
	var t := -o.y / d.y
	return o + d * t


func _zone_at(p: Vector3) -> String:
	for id in GP.ZONES:
		var z: Array = GP.ZONES[id]
		var c: Vector3 = z[0]
		if absf(p.x - c.x) <= float(z[1]) and absf(p.z - c.z) <= float(z[2]):
			return id
	return ""


func _car_at(p: Vector3) -> int:
	for i in cars.size():
		var c = cars[i]
		if c != null and Vector2(p.x, p.z).distance_to(Vector2(_car_pos(c).x, _car_pos(c).z)) < 0.75:
			return i
	return -1


func _bay_at(p: Vector3) -> int:
	for i in GP.BAYS.size():
		var b: Vector3 = GP.BAYS[i]
		if absf(p.x - b.x) < 0.62 and absf(p.z - b.z) < 0.9:
			return i
	return -1


func _hover(pos: Vector2) -> void:
	var p := _ground(pos)
	var z := _zone_at(p)
	var over_car := _car_at(p) >= 0 or _bay_at(p) >= 0
	svc.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if z != "" or over_car else Control.CURSOR_ARROW
	if z == hover_zone:
		return
	hover_zone = z
	var zones: Dictionary = props["zones"]
	for id in zones:
		for m in zones[id]["mats"]:
			(m as StandardMaterial3D).emission_energy_multiplier = 4.0 if id == z else float(zones[id]["base"])


func _tap(pos: Vector2) -> void:
	if mode == "tires" or mode == "paint" or (mode == "moving" and not _entering):
		return
	_close_popup()
	var p := _ground(pos)
	var ci := _car_at(p)
	if ci == Game.active_slot:
		sfx.play("tap")
		_go_components()
		return
	if ci >= 0:
		sfx.play("tap")
		_car_popup(ci)
		return
	var bi := _bay_at(p)
	if bi >= 0 and bi != Game.active_slot:
		sfx.play("tap")
		_car_popup(bi)
		return
	match _zone_at(p):
		"paint":
			_enter_station("paint")
		"tires":
			_enter_station("tires")
		"bench":
			sfx.play("tap")
			_go_components()
		"pc":
			if GD.look()["pc"]:
				_open_pc()


## Rettangolo sullo schermo di una zona del garage (centro, mezza larghezza, mezza profondità, altezza).
func screen_rect(c: Vector3, hw: float, hd: float, h := 0.5) -> Rect2:
	var r := Rect2()
	var first := true
	for x in [-hw, hw]:
		for z in [-hd, hd]:
			for y in [0.0, h]:
				var p := c + Vector3(x, y, z)
				if cam.is_position_behind(p):
					continue
				var sp := cam.unproject_position(p)
				if first:
					r = Rect2(sp, Vector2.ZERO)
					first = false
				else:
					r = r.expand(sp)
	return r


func screen_point(p: Vector3) -> Vector2:
	return cam.unproject_position(p)


# ================================================================ azioni

func _go_components() -> void:
	Game.go("res://scenes/workshop.tscn")


func _enter_station(which: String) -> void:
	if mode != "overview":
		return
	var c := _active()
	if which == "paint" and not GD.paint_open():
		_toast("Cabina chiusa: si apre finendo il capitolo %d della Storia" % GD.PAINT_CHAPTER)
		sfx.play("bad")
		return
	var st := "vernice" if which == "paint" else "gommista"
	if GD.busy(st):
		_toast("%s in lavori: pronto tra %s" % [GD.STATIONS[st]["name"], GD.fmt_time(GD.time_left())])
		sfx.play("bad")
		return
	if c.is_empty():
		_toast("Prima costruisci il telaio: tocca il banco dei componenti")
		sfx.play("bad")
		return
	sfx.play("tap")
	var spot: Vector3 = GP.PAINT if which == "paint" else GP.TIRES
	_drive(c, GP.route_station(spot), which)


func _leave_station() -> void:
	var c := _active()
	if c.is_empty():
		mode = "overview"
		_refresh_ui()
		return
	Game.save_game()
	sel_sticker = -1
	sel_ring.visible = false
	sticker_tool = ""
	_drive(c, GP.back(GP.route_station(GP.PAINT if mode == "paint" else GP.TIRES)), "overview")


## Porta sul ponte la macchina del posto i: quella in uso scende dal ponte e va avanti nel suo posto,
## poi l'altra esce in retromarcia dal suo posto e sale sul ponte. Una manovra a testa.
func _bring_to_lift(i: int) -> void:
	_close_popup()
	if mode != "overview" or i == Game.active_slot or not GD.slot_open(i):
		return
	var old := _active()
	var old_i := Game.active_slot
	Game.select_slot(i)
	var c = cars[i]
	if c == null:
		_go_components()
		return
	# una alla volta: la seconda parte solo quando la prima è ferma nel suo posto
	var wait := 0.0
	if not old.is_empty():
		var away := GP.route_bay(old_i)
		_drive(old, away, "overview")
		wait = _route_time(away) + 0.25
	_drive(c, GP.back(GP.route_bay(i)), "overview", wait)
	sfx.play("ok")


func _ask_reset(i: int) -> void:
	_close_popup()
	pending_reset = i
	confirm.dialog_text = "La Macchina %d verrà smontata del tutto: tolti tutti i pezzi e i cavi.\nNon si può annullare." % (i + 1)
	confirm.popup_centered()


func _do_reset() -> void:
	if pending_reset < 0:
		return
	var i := pending_reset
	pending_reset = -1
	Game.reset_slot(i)
	var c = cars[i]
	if c != null:
		(c["holder"] as Node3D).queue_free()
		cars[i] = null
	_refresh_ui()
	_toast("Macchina %d smontata" % (i + 1))


func _toast(msg: String) -> void:
	toast_l.text = msg
	toast_t = 2.6


# ================================================================ interfaccia

func _build_ui() -> void:
	# in alto a sinistra, come nelle altre schermate: casa e titolo grande; sotto i posti auto e lo stato
	top_bar = VBoxContainer.new()
	top_bar.position = Vector2(24, 18)
	top_bar.add_theme_constant_override("separation", 8)
	add_child(top_bar)
	var th := HBoxContainer.new()
	th.add_theme_constant_override("separation", 16)
	top_bar.add_child(th)
	var back := UI.home_button(58, true)
	back.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	th.add_child(back)
	var title := Label.new()
	title.text = "GARAGE"
	title.add_theme_font_size_override("font_size", 40)
	title.add_theme_constant_override("outline_size", 8)
	title.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.55))
	th.add_child(title)
	var chips := HBoxContainer.new()
	chips.add_theme_constant_override("separation", 8)
	top_bar.add_child(chips)
	for i in Game.SLOT_COUNT:
		var sp := SlotPill.new()
		sp.slot = i
		sp.tooltip_text = "Posto auto %d" % (i + 1)
		var idx := i
		sp.pressed.connect(func(): _slot_pressed(idx))
		chips.add_child(sp)
		slot_pills.append(sp)
	var sep := Control.new()
	sep.custom_minimum_size = Vector2(6, 0)
	chips.add_child(sep)
	status_chip = StatusChip.new()
	status_chip.pressed.connect(func():
		_toast(GD.status_text(Game.slot_build(Game.active_slot))))
	chips.add_child(status_chip)
	weight_chip = WeightChip.new()
	weight_chip.pressed.connect(func():
		_toast("Peso della macchina: massimo %d g" % int(BL.weight_limit())))
	chips.add_child(weight_chip)

	# in alto a destra: cantiere in corso e crediti
	var tr := HBoxContainer.new()
	tr.add_theme_constant_override("separation", 12)
	add_child(tr)
	work_chip = WorkChip.new()
	work_chip.pressed.connect(func(): _open_pc("migliorie"))
	tr.add_child(work_chip)
	coins = CoinBadge.new()
	coins.amount = Game.credits
	coins.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tr.add_child(coins)
	tr.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 22)
	tr.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	top_bar.set_meta("right", tr)

	hint = Label.new()
	hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint.position = Vector2(-330, -150)
	hint.size = Vector2(660, 30)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 16)
	hint.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	hint.add_theme_constant_override("outline_size", 6)
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hint)

	# in basso: una fila di pulsanti tondi con il disegno di cosa fanno, e CORRI a destra
	bottom_bar = HBoxContainer.new()
	bottom_bar.add_theme_constant_override("separation", 18)
	bottom_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(bottom_bar)
	for d in [["parts", "wrench", "Componenti", Color("ff8a1f"), _go_components],
			["paint", "spray", "Vernice", Color("4fc3f7"), func(): _enter_station("paint")],
			["tires", "tire", "Gomme", Color("ffca28"), func(): _enter_station("tires")],
			["pc", "pc", "PC", Color("00e5ff"), func(): _open_pc()]]:
		var b := DockButton.new()
		b.kind = d[1]
		b.caption = d[2]
		b.accent = d[3]
		b.tooltip_text = d[2]
		b.pressed.connect(d[4])
		bottom_bar.add_child(b)
		dock[d[0]] = b
	var go := RaceButton.new()
	go.tooltip_text = "Vai a correre"
	go.pressed.connect(_go_race)
	bottom_bar.add_child(go)
	dock["race"] = go
	bottom_bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 18)
	bottom_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bottom_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN

	paint_panel = _side_panel("VERNICIATURA", "vernice")
	_fill_paint(paint_panel.get_child(0))
	tire_panel = _side_panel("GOMMISTA", "gommista")
	_fill_tires(tire_panel.get_child(0))

	popup = PanelContainer.new()
	popup.visible = false
	popup.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	popup.position = Vector2(-230, -330)
	popup.custom_minimum_size = Vector2(460, 0)
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(0.07, 0.09, 0.13, 0.95)
	psb.set_corner_radius_all(18)
	psb.border_color = Color(1, 1, 1, 0.1)
	psb.set_border_width_all(1)
	psb.set_content_margin_all(16)
	psb.shadow_color = Color(0, 0, 0, 0.4)
	psb.shadow_size = 14
	popup.add_theme_stylebox_override("panel", psb)
	add_child(popup)

	toast_l = Label.new()
	toast_l.set_anchors_preset(Control.PRESET_CENTER)
	toast_l.position = Vector2(-340, -20)
	toast_l.size = Vector2(680, 40)
	toast_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	toast_l.add_theme_font_size_override("font_size", 22)
	toast_l.add_theme_color_override("font_color", Color("ffd23f"))
	toast_l.add_theme_color_override("font_outline_color", Color.BLACK)
	toast_l.add_theme_constant_override("outline_size", 7)
	toast_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_l.modulate.a = 0.0
	add_child(toast_l)

	confirm = ConfirmationDialog.new()
	confirm.title = "Ricominciare da capo?"
	confirm.ok_button_text = "Sì, ricomincia"
	confirm.cancel_button_text = "Annulla"
	confirm.confirmed.connect(_do_reset)
	add_child(confirm)


func _side_panel(title: String, station := "") -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.09, 0.13, 0.92)
	sb.set_corner_radius_all(16)
	sb.border_color = Color(1, 1, 1, 0.08)
	sb.set_border_width_all(1)
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	p.add_theme_stylebox_override("panel", sb)
	p.anchor_left = 1.0
	p.anchor_right = 1.0
	p.anchor_top = 0.0
	p.anchor_bottom = 1.0
	p.offset_left = -400
	p.offset_right = -14
	p.offset_top = 14
	p.offset_bottom = -14
	p.clip_contents = true
	p.visible = false
	add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	p.add_child(v)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	v.add_child(h)
	# nome della postazione e il suo livello (si migliora al PC)
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 0)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(tv)
	var t := Label.new()
	t.text = title
	t.add_theme_font_size_override("font_size", 20 if title.length() > 14 else 24)
	t.clip_text = true
	tv.add_child(t)
	if station != "":
		var lvb := LevelBadge.new()
		lvb.station = station
		tv.add_child(lvb)
		p.set_meta("badge", lvb)
	var done := Button.new()
	done.text = "FATTO ✓"
	done.custom_minimum_size = Vector2(110, 42)
	done.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	done.pressed.connect(_leave_station)
	h.add_child(done)
	return p


func _section(parent: Control, text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 15)
	l.add_theme_color_override("font_color", Color("9fb3c8"))
	parent.add_child(l)


func _swatch(col: Color, size := 34.0) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(size, size)
	b.toggle_mode = true
	for st in ["normal", "hover", "pressed", "hover_pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = col
		sb.set_corner_radius_all(int(size * 0.5))
		if st.begins_with("pressed") or st == "hover_pressed":
			sb.border_color = Color.WHITE
			sb.set_border_width_all(3)
		elif st == "hover":
			sb.border_color = Color(1, 1, 1, 0.5)
			sb.set_border_width_all(2)
		b.add_theme_stylebox_override(st, sb)
	return b


func _fill_paint(v: VBoxContainer) -> void:
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	v.add_child(tabs)
	for pair in [["color", "Colore"], ["livery", "Livrea e adesivi"]]:
		var b := Button.new()
		b.text = pair[1]
		b.toggle_mode = true
		b.theme_type_variation = "CatButton"
		b.custom_minimum_size = Vector2(0, 40)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var id: String = pair[0]
		b.pressed.connect(func(): _show_paint_page(id))
		tabs.add_child(b)
		paint_tabs[id] = b
	# --- colore: bombolette spray; finiture e colori speciali si sbloccano migliorando la cabina
	var pscroll := ScrollContainer.new()
	pscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(pscroll)
	var pc := VBoxContainer.new()
	pc.add_theme_constant_override("separation", 10)
	pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pscroll.add_child(pc)
	paint_pages["color"] = pscroll
	_section(pc, "Colore della carrozzeria")
	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	pc.add_child(grid)
	for pc_def in GD.PAINT_SPRAYS:
		var can := SprayCan.new()
		can.col = Color(pc_def[0])
		can.need = int(pc_def[1])
		can.tooltip_text = str(pc_def[2]) + ("" if can.need <= GD.lv("vernice") else " · cabina al livello %d" % can.need)
		var col := Color(pc_def[0])
		var need := int(pc_def[1])
		can.pressed.connect(func():
			if need > GD.lv("vernice"):
				_toast("Colore speciale: migliora la cabina di verniciatura al livello %d (al PC)" % need)
				sfx.play("bad")
				return
			_set_paint(col))
		grid.add_child(can)
		paint_cans.append(can)
	var cpb := ColorPickerButton.new()
	cpb.text = "Altro colore…"
	cpb.custom_minimum_size = Vector2(0, 40)
	cpb.edit_alpha = false
	cpb.color = Game.body_color
	cpb.color_changed.connect(func(c: Color): _set_paint(c))
	pc.add_child(cpb)
	paint_picker = cpb
	var pl_lock := Label.new()
	pl_lock.add_theme_font_size_override("font_size", 13)
	pl_lock.add_theme_color_override("font_color", Color("7f93a8"))
	pl_lock.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pc.add_child(pl_lock)
	paint_picker.set_meta("lock", pl_lock)
	var gx := CheckButton.new()
	gx.text = "Grafica di serie"
	# stile proprio: senza, prendeva quello dei pulsanti arancioni e al passaggio del mouse il testo spariva
	var gsb := StyleBoxFlat.new()
	gsb.bg_color = Color(1, 1, 1, 0.06)
	gsb.set_corner_radius_all(10)
	gsb.content_margin_left = 12
	gsb.content_margin_right = 8
	gsb.content_margin_top = 8
	gsb.content_margin_bottom = 8
	var ghb := gsb.duplicate() as StyleBoxFlat
	ghb.bg_color = Color(1, 1, 1, 0.12)
	for st in ["normal", "pressed", "focus", "disabled"]:
		gx.add_theme_stylebox_override(st, gsb if st != "focus" else StyleBoxEmpty.new())
	gx.add_theme_stylebox_override("hover", ghb)
	gx.add_theme_stylebox_override("hover_pressed", ghb)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		gx.add_theme_color_override(c, Color("e8eef5"))
	gx.add_theme_font_size_override("font_size", 16)
	gx.button_pressed = Game.body_gfx
	gx.toggled.connect(func(on: bool):
		Game.body_gfx = on
		_rebuild_active())
	pc.add_child(gx)
	_section(pc, "Finitura")
	var fg := GridContainer.new()
	fg.columns = 3
	fg.add_theme_constant_override("h_separation", 6)
	fg.add_theme_constant_override("v_separation", 6)
	pc.add_child(fg)
	for id in Look.FINISHES:
		var b := Button.new()
		b.toggle_mode = true
		b.theme_type_variation = "CatButton"
		b.custom_minimum_size = Vector2(112, 52)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 14)
		var fid: String = id
		b.pressed.connect(func(): _set_finish(fid))
		fg.add_child(b)
		finish_btns[id] = b
	var tip := Label.new()
	tip.text = "Trascina per girare intorno alla macchina, rotella o pizzico per avvicinarti. Migliora la cabina al PC per avere finiture e colori speciali."
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.add_theme_color_override("font_color", Color("7f93a8"))
	tip.add_theme_font_size_override("font_size", 13)
	pc.add_child(tip)
	_refresh_paint_locks()
	# --- livrea
	var pl := VBoxContainer.new()
	pl.add_theme_constant_override("separation", 10)
	v.add_child(pl)
	paint_pages["livery"] = pl
	var li := Label.new()
	li.text = "Scegli un adesivo e tocca la carrozzeria dove vuoi metterlo. Tocca un adesivo per sceglierlo, trascinalo per spostarlo."
	li.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	li.add_theme_font_size_override("font_size", 14)
	li.add_theme_color_override("font_color", Color("cfd8e6"))
	pl.add_child(li)
	var sg := GridContainer.new()
	sg.columns = 6
	sg.add_theme_constant_override("h_separation", 6)
	sg.add_theme_constant_override("v_separation", 6)
	pl.add_child(sg)
	for id in Look.STICKERS:
		var b := Button.new()
		b.toggle_mode = true
		b.theme_type_variation = "CatButton"
		b.custom_minimum_size = Vector2(52, 52)
		b.tooltip_text = Look.STICKERS[id]["name"]
		if not Shop.owns_sticker(id):
			b.disabled = true
			b.tooltip_text += " (si compra al Negozio)"
		b.icon = Look.sticker_texture(id)
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var sid: String = id
		b.pressed.connect(func(): _pick_tool(sid))
		sg.add_child(b)
		sticker_btns[id] = b
	_section(pl, "Colore dell'adesivo")
	var cg := GridContainer.new()
	cg.columns = 10
	cg.add_theme_constant_override("h_separation", 5)
	pl.add_child(cg)
	var g2 := ButtonGroup.new()
	for hx in STICKER_COLORS:
		var b := _swatch(Color(hx), 28.0)
		b.button_group = g2
		var hcol: String = hx
		b.pressed.connect(func(): _set_sticker_color(hcol))
		cg.add_child(b)
	_section(pl, "Grandezza")
	size_slider = HSlider.new()
	size_slider.min_value = 0.08
	size_slider.max_value = 0.7
	size_slider.step = 0.01
	size_slider.value = sticker_size
	size_slider.value_changed.connect(func(x: float):
		sticker_size = x
		_edit_sel({"size": x}))
	pl.add_child(size_slider)
	_section(pl, "Rotazione")
	rot_slider = HSlider.new()
	rot_slider.min_value = -180
	rot_slider.max_value = 180
	rot_slider.step = 1
	rot_slider.value = 0
	rot_slider.value_changed.connect(func(x: float):
		sticker_rot = deg_to_rad(x)
		_edit_sel({"rot": sticker_rot}))
	pl.add_child(rot_slider)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	pl.add_child(row)
	var del := Button.new()
	del.text = "Togli adesivo"
	del.theme_type_variation = "CatButton"
	del.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	del.custom_minimum_size = Vector2(0, 40)
	del.pressed.connect(_delete_sel)
	row.add_child(del)
	var clr := Button.new()
	clr.text = "Togli tutti"
	clr.theme_type_variation = "CatButton"
	clr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clr.custom_minimum_size = Vector2(0, 40)
	clr.pressed.connect(func():
		Game.livery = []
		sel_sticker = -1
		_refresh_livery())
	row.add_child(clr)


func _show_paint_page(id: String) -> void:
	for k in paint_pages:
		(paint_pages[k] as Control).visible = k == id
		(paint_tabs[k] as Button).set_pressed_no_signal(k == id)
	if id != "livery":
		_pick_tool("")
	_refresh_paint_locks()
	for pn in [paint_panel, tire_panel]:
		if pn and pn.has_meta("badge"):
			(pn.get_meta("badge") as Control).queue_redraw()


func _fill_tires(v: VBoxContainer) -> void:
	var l := Label.new()
	l.text = "Scegli la mescola e dove montarla: cric e avvitatore fanno il resto."
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_color_override("font_color", Color("cfd8e6"))
	l.add_theme_font_size_override("font_size", 14)
	v.add_child(l)
	tire_now = Label.new()
	tire_now.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tire_now.add_theme_font_size_override("font_size", 14)
	tire_now.add_theme_color_override("font_color", Color("ffd23f"))
	v.add_child(tire_now)
	var ax := HBoxContainer.new()
	ax.add_theme_constant_override("separation", 6)
	v.add_child(ax)
	for pair in [["all", "Tutte e 4"], ["front", "Anteriori"], ["rear", "Posteriori"]]:
		var b := Button.new()
		b.text = pair[1]
		b.toggle_mode = true
		b.theme_type_variation = "CatButton"
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 38)
		var id: String = pair[0]
		b.pressed.connect(func():
			tire_axle = id
			_refresh_tires())
		ax.add_child(b)
		axle_btns[id] = b
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 6)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(list)
	for p in BL.parts_in("gomme"):
		var b := Button.new()
		b.toggle_mode = true
		b.theme_type_variation = "CatButton"
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true   # testo lungo: non deve allargare il pannello fuori dallo schermo
		b.custom_minimum_size = Vector2(0, 62)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var grip := clampi(int(round((float(p["mu"]) - 0.7) / 0.55 * 5.0)), 1, 5)
		b.text = "%s\nPresa %s  ·  Ø %d mm  ·  %d g\n%s" % [p["name"], "●".repeat(grip) + "○".repeat(5 - grip),
			int(p["dia"]), int(p["weight"]), TIRE_TIPS.get(p["id"], "") if GD.owns_part(p["id"]) else "🔒 Da comprare al PC"]
		b.add_theme_font_size_override("font_size", 13)
		b.icon = load("res://scripts/bench_ui.gd").part_tex(p["id"])
		b.add_theme_constant_override("icon_max_width", 52)
		var pid: String = p["id"]
		b.pressed.connect(func():
			tire_pick = pid
			_refresh_tires())
		list.add_child(b)
		tire_btns[pid] = b
	var more := Button.new()
	more.text = "Altre gomme al PC"
	more.theme_type_variation = "CatButton"
	more.custom_minimum_size = Vector2(0, 40)
	more.pressed.connect(func(): _open_pc("gomme"))
	v.add_child(more)
	tire_go = Button.new()
	tire_go.text = "MONTA LE GOMME"
	tire_go.custom_minimum_size = Vector2(0, 54)
	tire_go.add_theme_font_size_override("font_size", 20)
	tire_go.pressed.connect(_change_tires)
	v.add_child(tire_go)


func _refresh_tires() -> void:
	for id in axle_btns:
		(axle_btns[id] as Button).set_pressed_no_signal(id == tire_axle)
	if not GD.owns_part(tire_pick):
		tire_pick = "ti_med"
	for id in tire_btns:
		var b := tire_btns[id] as Button
		var own := GD.owns_part(id)
		b.disabled = not own
		b.set_pressed_no_signal(id == tire_pick and own)
	var bd: Dictionary = Game.build
	var fr := BL.mounted(bd, "wheel_fl")
	var rr := BL.mounted(bd, "wheel_rl")
	tire_now.text = "Ora: davanti %s · dietro %s" % [fr.get("name", "nessuna"), rr.get("name", "nessuna")]
	tire_go.disabled = tire_busy


func _refresh_ui() -> void:
	var b := Game.slot_build(Game.active_slot)
	var st := GD.car_status(b)
	coins.amount = Game.credits
	status_chip.status = st
	status_chip.tooltip_text = GD.status_text(b)
	status_chip.queue_redraw()
	var empty := BL.chassis(b).is_empty()
	weight_chip.visible = not empty
	if not empty:
		weight_chip.grams = int(BL.compute(b)["weight"])
		weight_chip.queue_redraw()
	for sp in slot_pills:
		(sp as SlotPill).queue_redraw()
	work_chip.refresh()
	var overview := mode == "overview" or _entering
	bottom_bar.visible = overview
	top_bar.visible = mode != "paint" and mode != "tires"
	paint_panel.visible = mode == "paint"
	tire_panel.visible = mode == "tires"
	(top_bar.get_meta("right") as Control).visible = not paint_panel.visible and not tire_panel.visible
	(dock["paint"] as DockButton).locked = not GD.paint_open()
	(dock["paint"] as DockButton).busy = GD.busy("vernice")
	(dock["tires"] as DockButton).busy = GD.busy("gommista")
	(dock["parts"] as DockButton).warn = st == "bad" or st == "empty"
	(dock["race"] as RaceButton).can_go = st == "ok" or st == "warn"
	(dock["pc"] as Control).visible = Game.tut_step != "garage"
	for k in dock:
		(dock[k] as Control).queue_redraw()
	if mode == "tires":
		_refresh_tires()
	match mode:
		"overview":
			hint.text = ("Tocca la macchina per cambiare i componenti · trascina per guardarti intorno" if not _active().is_empty()
				else "Posto vuoto: tocca la chiave inglese per costruire la macchina")
		_:
			hint.text = ""


func _go_race() -> void:
	if Game.tut_step == "race" and Game.car_ready():
		Game.mode = "tutorial"
		Game.save_game()
		Game.go("res://scenes/race.tscn")
		return
	if not Game.car_ready():
		_toast("La macchina non può scendere in pista: finiscila nei componenti")
		sfx.play("bad")
		return
	Game.save_game()
	Game.go(Game.race_scene())


## Apre il PC dell'officina (catalogo) su una categoria.
func _open_pc(cat_id := "migliorie") -> void:
	if pc != null and is_instance_valid(pc):
		return
	if mode == "paint":
		return
	_close_popup()
	sfx.play("tap")
	pc = PCScreen.new()
	pc.cat = cat_id
	pc.changed.connect(func(what: String):
		if what == "world":
			_world_changed()
		else:
			_refresh_ui()
		if mode == "tires":
			_refresh_tires())
	pc.closed.connect(func():
		pc = null
		_refresh_ui()
		pc_closed.emit())
	add_child(pc)
	pc_opened.emit(pc)


func _slot_pressed(i: int) -> void:
	sfx.play("tap")
	if mode != "overview":
		return
	_car_popup(i)


func _close_popup() -> void:
	popup.visible = false
	for ch in popup.get_children():
		ch.queue_free()


func _popup_btn(h: Container, text: String, col: Color, cb: Callable, fg := Color("1a1a1a")) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 48)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_stylebox_override("normal", Game._box(col, 12, 12))
	b.add_theme_stylebox_override("hover", Game._box(col.lightened(0.12), 12, 12))
	b.add_theme_stylebox_override("pressed", Game._box(col.darkened(0.12), 12, 12))
	for k in ["font_color", "font_hover_color", "font_pressed_color"]:
		b.add_theme_color_override(k, fg)
	b.pressed.connect(cb)
	h.add_child(b)
	return b


func _car_popup(i: int) -> void:
	_close_popup()
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	popup.add_child(v)
	var hh := HBoxContainer.new()
	hh.add_theme_constant_override("separation", 12)
	v.add_child(hh)
	var open := GD.slot_open(i)
	var b := Game.slot_build(i)
	var empty := BL.chassis(b).is_empty()
	var ic := StatusChip.new()
	ic.status = GD.car_status(b) if open else "locked"
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hh.add_child(ic)
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 0)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hh.add_child(tv)
	var t := Label.new()
	t.text = "POSTO AUTO %d" % (i + 1)
	t.add_theme_font_size_override("font_size", 24)
	tv.add_child(t)
	var stl := Label.new()
	stl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stl.add_theme_font_size_override("font_size", 15)
	stl.add_theme_color_override("font_color", Color("9fc3e8"))
	stl.text = GD.status_text(b) if open else GD.slot_lock_text(i)
	if i == Game.active_slot and open:
		stl.text += " · sul ponte"
	tv.add_child(stl)
	var x := UI.IconButton.new("close", 44)
	x.pressed.connect(_close_popup)
	hh.add_child(x)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	v.add_child(h)
	if not open:
		if i == 3:
			_popup_btn(h, "Compralo al PC", Color("00e5ff"), func(): _open_pc("posti"))
		elif i == 1:
			_popup_btn(h, "Vai alla Storia", Color("7e57c2"), func():
				Game.save_game()
				Game.go("res://scenes/story.tscn"), Color.WHITE)
		else:
			_popup_btn(h, "Ok", Color("4a5868"), _close_popup, Color.WHITE)
	elif i == Game.active_slot:
		_popup_btn(h, "Componenti" if not empty else "Costruiscila", Color("ff8a1f"), _go_components)
	else:
		_popup_btn(h, "Costruiscila" if empty else "Portala sul ponte", Color("2ecc71"), func():
			if empty:
				Game.select_slot(i)
				_go_components()
			else:
				_bring_to_lift(i))
	if open and not empty:
		_popup_btn(h, "Ricomincia", Color("8e2b2b"), func(): _ask_reset(i), Color.WHITE).size_flags_horizontal = Control.SIZE_FILL
	popup.visible = true


# ================================================================ vernice e livrea

func _set_paint(c: Color) -> void:
	Game.body_color = c
	sfx.play("blip")
	_rebuild_active()


func _set_finish(id: String) -> void:
	var why := _finish_lock(id)
	if why != "":
		_toast(why)
		sfx.play("bad")
		for f in finish_btns:
			(finish_btns[f] as Button).set_pressed_no_signal(f == Game.body_finish)
		return
	Game.body_finish = id
	for f in finish_btns:
		(finish_btns[f] as Button).set_pressed_no_signal(f == id)
	sfx.play("blip")
	_rebuild_active()


## Perché una finitura non si può usare ancora ("" se si può).
func _finish_lock(id: String) -> String:
	var need := int(GD.FINISH_LV.get(id, 1))
	if GD.lv("vernice") < need:
		return "%s: migliora la cabina di verniciatura al livello %d (al PC)" % [Look.FINISHES[id]["name"], need]
	if not Shop.owns_finish(id):
		return "%s: si compra al Negozio" % Look.FINISHES[id]["name"]
	return ""


## Bombolette, finiture e colore libero secondo il livello della cabina.
func _refresh_paint_locks() -> void:
	var plv := GD.lv("vernice")
	for can in paint_cans:
		(can as SprayCan).locked = can.need > plv
		can.queue_redraw()
	for id in finish_btns:
		var b := finish_btns[id] as Button
		var need := int(GD.FINISH_LV.get(id, 1))
		var nm: String = Look.FINISHES[id]["name"]
		if plv < need:
			b.text = "%s
🔒 Livello %d" % [nm, need]
			b.tooltip_text = "Cabina di verniciatura al livello %d" % need
		elif not Shop.owns_finish(id):
			b.text = "%s
🔒 Negozio" % nm
			b.tooltip_text = "Si compra al Negozio"
		else:
			b.text = nm
			b.tooltip_text = nm
		b.set_pressed_no_signal(id == Game.body_finish)
	if paint_picker:
		var open := plv >= GD.PAINT_PICKER_LV
		paint_picker.visible = open
		(paint_picker.get_meta("lock") as Label).visible = not open
		(paint_picker.get_meta("lock") as Label).text = "🔒 Colore libero (qualsiasi tinta): cabina al livello %d" % GD.PAINT_PICKER_LV


func _rebuild_active() -> void:
	var c := _active()
	if c.is_empty():
		return
	Game._sync_active()
	_rebuild_car(c)
	_update_ring()


func _refresh_livery() -> void:
	var c := _active()
	if c.is_empty():
		return
	Look.apply_livery(c["inner"], Game.livery)
	_update_ring()


func _pick_tool(id: String) -> void:
	sticker_tool = "" if id == sticker_tool else id
	for k in sticker_btns:
		(sticker_btns[k] as Button).set_pressed_no_signal(k == sticker_tool)


func _set_sticker_color(hx: String) -> void:
	sticker_col = hx
	_edit_sel({"col": hx})


func _edit_sel(changes: Dictionary) -> void:
	if sel_sticker < 0 or sel_sticker >= Game.livery.size():
		return
	var s: Dictionary = Game.livery[sel_sticker]
	for k in changes:
		s[k] = changes[k]
	_refresh_livery()


func _delete_sel() -> void:
	if sel_sticker < 0 or sel_sticker >= Game.livery.size():
		return
	Game.livery.remove_at(sel_sticker)
	sel_sticker = -1
	sfx.play("pop")
	_refresh_livery()


## Punto della scocca sotto il dito: {p, n} nel sistema della macchina, oppure {}.
func _car_hit(pos: Vector2) -> Dictionary:
	var c := _active()
	if c.is_empty():
		return {}
	var shell := (c["inner"] as Node3D).find_child("shell", true, false) as MeshInstance3D
	if shell == null:
		return {}
	if not shell.has_meta("tri"):
		shell.set_meta("tri", shell.mesh.generate_triangle_mesh())
	var tri: TriangleMesh = shell.get_meta("tri")
	var inv := shell.global_transform.affine_inverse()
	var o := inv * cam.project_ray_origin(pos)
	var d := (inv.basis * cam.project_ray_normal(pos)).normalized()
	var res := tri.intersect_ray(o, d)
	if res.is_empty():
		return {}
	var to_car := (c["inner"] as Node3D).global_transform.affine_inverse() * shell.global_transform
	var p: Vector3 = to_car * (res["position"] as Vector3)
	var n: Vector3 = (to_car.basis * (res["normal"] as Vector3)).normalized()
	# la normale deve guardare verso la telecamera
	var view := (to_car.basis * (inv.basis * -cam.project_ray_normal(pos)))
	if n.dot(view) < 0.0:
		n = -n
	return {"p": p, "n": n}


func _sticker_press(pos: Vector2) -> bool:
	if not paint_pages["livery"].visible:
		return false
	var hit := _car_hit(pos)
	if hit.is_empty():
		return false
	# vicino a un adesivo già messo: lo si sceglie e si può trascinare
	var best := -1
	var best_d := 1e9
	for i in Game.livery.size():
		var s: Dictionary = Game.livery[i]
		var sp: Array = s["p"]
		var dd := Vector3(sp[0], sp[1], sp[2]).distance_to(hit["p"])
		if dd < float(s.get("size", 0.25)) * 0.55 and dd < best_d:
			best = i
			best_d = dd
	if best >= 0:
		_select_sticker(best)
		return true
	if sticker_tool == "":
		return false
	var p: Vector3 = hit["p"]
	var n: Vector3 = hit["n"]
	Game.livery.append({"id": sticker_tool, "p": [p.x, p.y, p.z], "n": [n.x, n.y, n.z],
		"rot": sticker_rot, "size": sticker_size, "col": sticker_col})
	sfx.play("pop")
	_refresh_livery()
	_select_sticker(Game.livery.size() - 1)
	return true


func _select_sticker(i: int) -> void:
	sel_sticker = i
	var s: Dictionary = Game.livery[i]
	size_slider.set_value_no_signal(float(s.get("size", 0.25)))
	rot_slider.set_value_no_signal(rad_to_deg(float(s.get("rot", 0.0))))
	sticker_size = float(s.get("size", 0.25))
	sticker_rot = float(s.get("rot", 0.0))
	_update_ring()


func _move_sticker(pos: Vector2) -> void:
	if sel_sticker < 0:
		return
	var hit := _car_hit(pos)
	if hit.is_empty():
		return
	var p: Vector3 = hit["p"]
	var n: Vector3 = hit["n"]
	_edit_sel({"p": [p.x, p.y, p.z], "n": [n.x, n.y, n.z]})


func _update_ring() -> void:
	var c := _active()
	if c.is_empty() or sel_sticker < 0 or sel_sticker >= Game.livery.size() or mode != "paint":
		sel_ring.visible = false
		return
	var s: Dictionary = Game.livery[sel_sticker]
	var p: Array = s["p"]
	var n: Array = s["n"]
	var nv := Vector3(n[0], n[1], n[2])
	var local := Transform3D(Look.sticker_basis(nv, 0.0).scaled(Vector3.ONE * float(s.get("size", 0.25)) * 1.1), Vector3(p[0], p[1], p[2]) + nv * 0.01)
	sel_ring.global_transform = (c["inner"] as Node3D).global_transform * local
	sel_ring.visible = true


# ================================================================ gommista

func _wheel_mounts() -> Array:
	match tire_axle:
		"front":
			return ["wheel_fl", "wheel_fr"]
		"rear":
			return ["wheel_rl", "wheel_rr"]
	return ["wheel_fl", "wheel_fr", "wheel_rl", "wheel_rr"]


const GUN_TIP := Vector3(0, 0.057, -0.08)   # punta della bussola dell'avvitatore (il modello guarda verso -Z)


## Cambio gomme come in un'officina vera: il cric alza la macchina, per ogni ruota l'avvitatore
## si appoggia al mozzo lungo l'asse e svita (il corpo scalcia al contrario della bussola),
## la ruota scorre fuori sul suo asse; poi le nuove entrano una alla volta e vengono avvitate.
func _change_tires() -> void:
	var c := _active()
	if c.is_empty() or tire_busy:
		return
	tire_busy = true
	_refresh_tires()
	var holder: Node3D = c["holder"]
	var inner: Node3D = c["inner"]
	var jack: Node3D = props["jack"]
	var gun: Node3D = props["wrench"]
	var jack_home := jack.position
	var gun_home := gun.transform
	var mounts := _wheel_mounts()
	var tw := create_tween()
	# il cric va sotto il muso e la solleva quanto basta perché le ruote non tocchino terra
	tw.tween_property(jack, "position", holder.position + holder.basis * Vector3(0, 0, -0.9), 0.5).set_trans(Tween.TRANS_SINE)
	tw.tween_property(holder, "position:y", 0.1, 0.45).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	await tw.finished
	# smontaggio, una ruota alla volta
	for m in mounts:
		var wn := inner.get_node_or_null(m) as Node3D
		if wn == null:
			continue
		await _gun_job(gun, inner, wn, false)
		var side := signf(wn.position.x)
		var off := create_tween()
		off.tween_property(wn, "position:x", wn.position.x + side * 0.28, 0.35).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		off.tween_callback(wn.hide)
		await off.finished
	# le gomme nuove: montate sul modello, nascoste e pronte fuori dal loro asse
	for m2 in mounts:
		BL.do_mount(Game.build, m2, tire_pick)
	Game.save_game()
	_rebuild_car(c)
	for m3 in mounts:
		var nw := inner.get_node_or_null(m3) as Node3D
		if nw:
			nw.set_meta("home_x", nw.position.x)
			nw.position.x += signf(nw.position.x) * 0.28
			nw.hide()
	for m4 in mounts:
		var nw2 := inner.get_node_or_null(m4) as Node3D
		if nw2 == null:
			continue
		nw2.show()
		var on := create_tween()
		on.tween_property(nw2, "position:x", float(nw2.get_meta("home_x")), 0.35).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		await on.finished
		await _gun_job(gun, inner, nw2, true)
	# giù dal cric, attrezzi a posto
	var end := create_tween()
	end.tween_property(gun, "transform", gun_home, 0.45).set_trans(Tween.TRANS_SINE)
	end.parallel().tween_property(holder, "position:y", 0.0, 0.4).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	end.tween_property(jack, "position", jack_home, 0.5).set_trans(Tween.TRANS_SINE)
	await end.finished
	tire_busy = false
	sfx.play("ok")
	_toast("Gomme montate!")
	_refresh_ui()


## Posa dell'avvitatore puntato sul mozzo della ruota, con la punta a "gap" dalla faccia esterna.
func _gun_pose(gun: Node3D, inner: Node3D, wn: Node3D, gap: float, kick := 0.0) -> Transform3D:
	var side := signf(wn.position.x)
	var outward := (inner.global_basis.x * side).normalized()
	var face := wn.global_position + outward * 0.045
	var b := Basis.looking_at(-outward, Vector3.UP)          # la bussola entra nel mozzo
	b = Basis(outward, kick) * b                             # contraccolpo attorno all'asse della ruota
	var tip := face + outward * gap
	var g := Transform3D(b, tip - b * GUN_TIP)
	return (gun.get_parent() as Node3D).global_transform.affine_inverse() * g


## L'avvitatore arriva di fianco alla ruota, si appoggia, lavora qualche colpo e si stacca.
## Svitando il corpo scalcia in un verso, avvitando nell'altro.
func _gun_job(gun: Node3D, inner: Node3D, wn: Node3D, tighten: bool) -> void:
	var tw := create_tween()
	var near := _gun_pose(gun, inner, wn, 0.16)
	if gun.transform.origin.distance_to(near.origin) > 0.4:
		# da lontano passa sopra la macchina, non attraverso
		var over := near
		over.origin += Vector3(0, 0.55, 0)
		tw.tween_property(gun, "transform", over, 0.4).set_trans(Tween.TRANS_SINE)
	tw.tween_property(gun, "transform", near, 0.32).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(gun, "transform", _gun_pose(gun, inner, wn, 0.0), 0.14).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(func(): sfx.play("drill"))
	var dir := -1.0 if tighten else 1.0
	tw.tween_method(func(k: float):
		var hit := absf(sin(k * PI * 9.0)) * 0.09 * (1.0 - k * 0.5)
		gun.transform = _gun_pose(gun, inner, wn, 0.0, dir * hit), 0.0, 1.0, 0.55)
	tw.tween_property(gun, "transform", _gun_pose(gun, inner, wn, 0.16), 0.2).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	await tw.finished


# ================================================================ controlli disegnati

## Posto auto in alto: cerchio col colore della macchina e il numero; lucchetto se è chiuso,
## anello bianco se è quella sul ponte, puntino di stato in basso a destra.
class SlotPill extends Button:
	var slot := 0
	var hot := 0.0

	func _init() -> void:
		flat = true
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(44, 44)
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _process(delta: float) -> void:
		var to := 1.0 if is_hovered() else 0.0
		if absf(hot - to) > 0.01:
			hot = move_toward(hot, to, delta * 6.0)
			queue_redraw()

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.5 - 3.0
		var open: bool = GD.slot_open(slot)
		var active := slot == Game.active_slot
		draw_circle(c + Vector2(0, 2), r, Color(0, 0, 0, 0.35))
		if not open:
			draw_circle(c, r, Color("1c2733").lerp(Color("2c3a4a"), hot))
			Icons.draw_icon(self, "lock", c, r * 0.5, Color("8496a9"), Color("1c2733"))
			return
		var b := Game.slot_build(slot)
		var empty := BL.chassis(b).is_empty()
		var col := Game.slot_color(slot) if not empty else Color("2c3a4a")
		draw_circle(c, r, col.darkened(0.15 - hot * 0.15))
		if active:
			draw_arc(c, r + 1.5, 0, TAU, 40, Color.WHITE, 3.0, true)
		var f := ThemeDB.fallback_font
		var t := str(slot + 1)
		var w := f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
		draw_string_outline(f, Vector2(c.x - w * 0.5, c.y + 7), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, 4, Color(0, 0, 0, 0.5))
		draw_string(f, Vector2(c.x - w * 0.5, c.y + 7), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color.WHITE)
		if not empty:
			var st: String = GD.car_status(b)
			var dc: Color = {"ok": Icons.GREEN, "warn": Icons.ORANGE, "bad": Icons.RED}.get(st, Color.GRAY)
			draw_circle(c + Vector2(r * 0.72, r * 0.72), 6.5, Color("0b0e13"))
			draw_circle(c + Vector2(r * 0.72, r * 0.72), 4.8, dc)


## Stato della macchina come simbolo: visto verde, punto esclamativo arancione, divieto rosso.
class StatusChip extends Button:
	var status := "empty"
	var t := 0.0

	func _init() -> void:
		flat = true
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(44, 44)
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _process(delta: float) -> void:
		if status in ["warn", "bad"]:
			t += delta
			queue_redraw()

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.5 - 3.0
		draw_circle(c + Vector2(0, 2), r, Color(0, 0, 0, 0.35))
		draw_circle(c, r, Color("1c2733"))
		var k := 1.0 + (sin(t * 4.0) * 0.06 if status in ["warn", "bad"] else 0.0)
		match status:
			"locked":
				Icons.draw_icon(self, "lock", c, r * 0.5, Color("8496a9"), Color("1c2733"))
			"empty":
				Icons.draw_icon(self, "empty", c, r * 0.6, Color.WHITE)
			_:
				Icons.draw_icon(self, Icons.status_kind(status), c, r * 0.72 * k, Color.WHITE)


## Peso: kettlebell e grammi; arancione vicino al massimo, rosso oltre.
class WeightChip extends Button:
	var grams := 0

	func _init() -> void:
		flat = true
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(108, 44)
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _draw() -> void:
		var lim := BL.weight_limit()
		var col := Color.WHITE
		if grams > lim:
			col = Icons.RED
		elif grams > lim * 0.92:
			col = Icons.ORANGE
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0, 0, 0, 0.4)
		sb.set_corner_radius_all(int(size.y * 0.5))
		sb.border_color = Color(col, 0.5)
		sb.set_border_width_all(1)
		draw_style_box(sb, Rect2(Vector2(0, 3), size - Vector2(0, 6)))
		Icons.draw_icon(self, "weight", Vector2(22, size.y * 0.5), 11.0, col, Color("1a2330"))
		var f := ThemeDB.fallback_font
		draw_string(f, Vector2(40, size.y * 0.5 + 3), "%d g" % grams, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, col)
		# barretta sotto: quanto manca al massimo
		var u := clampf(grams / lim, 0.0, 1.0)
		draw_rect(Rect2(Vector2(40, size.y - 13), Vector2(size.x - 56, 3)), Color(1, 1, 1, 0.15))
		draw_rect(Rect2(Vector2(40, size.y - 13), Vector2((size.x - 56) * u, 3)), col)


## Cantiere in corso: casco giallo, tempo che manca e barra; si tocca per aprire le migliorie.
class WorkChip extends Button:
	var t := 0.0

	func _init() -> void:
		flat = true
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(190, 48)
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func refresh() -> void:
		visible = GD.busy()
		tooltip_text = ""
		if visible:
			var j: Dictionary = GD.job()
			tooltip_text = "%s → livello %d" % [GD.STATIONS[j["id"]]["name"], j["to"]]
		queue_redraw()

	func _process(delta: float) -> void:
		t += delta

	func _draw() -> void:
		if not GD.busy():
			return
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0, 0, 0, 0.45)
		sb.set_corner_radius_all(int(size.y * 0.5))
		sb.border_color = Color("ffca28", 0.6)
		sb.set_border_width_all(1)
		draw_style_box(sb, Rect2(Vector2(0, 2), size - Vector2(0, 4)))
		Icons.draw_icon(self, "helmet", Vector2(24, size.y * 0.5 + 2), 13.0, Color("ffca28"))
		var f := ThemeDB.fallback_font
		var left: int = GD.time_left()
		draw_string(f, Vector2(46, size.y * 0.5 + 2), GD.fmt_time(left) if left > 0 else "Finito!", HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color.WHITE)
		var u: float = GD.job_progress()
		draw_rect(Rect2(Vector2(46, size.y - 15), Vector2(size.x - 62, 4)), Color(1, 1, 1, 0.15))
		draw_rect(Rect2(Vector2(46, size.y - 15), Vector2((size.x - 62) * u, 4)), Color("ffca28"))


## Pulsante tondo della barra in basso: disegno, scritta piccola sotto, lucchetto o cantiere.
class DockButton extends Button:
	var kind := "wrench"
	var caption := ""
	var accent := Color.WHITE
	var locked := false
	var busy := false
	var warn := false
	var hot := 0.0
	var t := 0.0

	func _init() -> void:
		flat = true
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(84, 100)
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _process(delta: float) -> void:
		t += delta
		hot = move_toward(hot, 1.0 if is_hovered() else 0.0, delta * 7.0)
		queue_redraw()

	func _draw() -> void:
		var r := 36.0
		var c := Vector2(size.x * 0.5, r + 4 - hot * 3.0)
		if button_pressed or (is_hovered() and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)):
			c.y += 3.0
		var bg := Color("16202b")
		draw_circle(c + Vector2(0, 4), r, Color(0, 0, 0, 0.45))
		draw_circle(c, r, bg.lerp(accent.darkened(0.55), 0.35 + hot * 0.4))
		draw_arc(c, r - 1.5, 0, TAU, 48, Color(accent, 0.5 + hot * 0.5) if not locked else Color(1, 1, 1, 0.15), 3.0, true)
		var ic := Color.WHITE if not locked else Color(1, 1, 1, 0.35)
		Icons.draw_icon(self, kind, c, r * 0.48, ic, bg.lerp(accent.darkened(0.55), 0.35 + hot * 0.4))
		if locked:
			draw_circle(c + Vector2(r * 0.62, -r * 0.62), 14.0, Color("0b0e13"))
			Icons.draw_icon(self, "lock", c + Vector2(r * 0.62, -r * 0.62), 8.0, Color("ffca28"), Color("0b0e13"))
		elif busy:
			draw_circle(c + Vector2(r * 0.62, -r * 0.62), 14.0, Color("0b0e13"))
			Icons.draw_icon(self, "helmet", c + Vector2(r * 0.62, -r * 0.58), 9.0, Color("ffca28"))
		elif warn:
			var pulse := 0.8 + 0.2 * sin(t * 5.0)
			draw_circle(c + Vector2(r * 0.66, -r * 0.66), 9.0 * pulse, Color("e53935"))
		var f := ThemeDB.fallback_font
		var w := f.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		var ty := c.y + r + 22
		draw_string_outline(f, Vector2((size.x - w) * 0.5, ty), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 5, Color(0, 0, 0, 0.7))
		draw_string(f, Vector2((size.x - w) * 0.5, ty), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 1, 1, 0.9 if not locked else 0.5))


## CORRI: pillola verde con la bandiera a scacchi; grigia se la macchina non può correre.
class RaceButton extends Button:
	var can_go := false
	var hot := 0.0
	var t := 0.0

	func _init() -> void:
		flat = true
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(196, 100)
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _process(delta: float) -> void:
		t += delta
		hot = move_toward(hot, 1.0 if is_hovered() else 0.0, delta * 7.0)
		queue_redraw()

	func _draw() -> void:
		var h := 72.0
		var r := Rect2(Vector2(4, 4 - hot * 3.0), Vector2(size.x - 8, h))
		if is_hovered() and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			r.position.y += 3.0
		var col := Color("2ecc71") if can_go else Color("4a5868")
		var sh := StyleBoxFlat.new()
		sh.bg_color = Color(0, 0, 0, 0.45)
		sh.set_corner_radius_all(int(h * 0.5))
		draw_style_box(sh, Rect2(r.position + Vector2(0, 4), r.size))
		var sb := StyleBoxFlat.new()
		sb.bg_color = col.lightened(hot * 0.12)
		sb.set_corner_radius_all(int(h * 0.5))
		sb.border_color = Color(1, 1, 1, 0.35)
		sb.set_border_width_all(2)
		if can_go:
			sb.shadow_color = Color(col, 0.35 + 0.15 * sin(t * 3.0))
			sb.shadow_size = 12
		draw_style_box(sb, r)
		Icons.draw_icon(self, "flag", r.position + Vector2(40, h * 0.5), 18.0, Color.WHITE, col.lightened(hot * 0.12))
		var f := ThemeDB.fallback_font
		draw_string_outline(f, r.position + Vector2(72, h * 0.5 + 10), "CORRI", HORIZONTAL_ALIGNMENT_LEFT, -1, 28, 5, Color(0, 0, 0, 0.25))
		draw_string(f, r.position + Vector2(72, h * 0.5 + 10), "CORRI", HORIZONTAL_ALIGNMENT_LEFT, -1, 28, Color.WHITE)
		if not can_go:
			UI.draw_ban(self, r.position + Vector2(r.size.x - 6, 8), 13.0)


## Bomboletta spray di un colore della cabina: tappo, ugello, etichetta. Bloccata: grigia col lucchetto.
class SprayCan extends Button:
	var col := Color.WHITE
	var need := 1
	var locked := false
	var hot := 0.0

	func _init() -> void:
		flat = true
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(52, 74)
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _process(delta: float) -> void:
		var to := 1.0 if is_hovered() else 0.0
		var on := Game.body_color.is_equal_approx(col)
		if on:
			to = 1.0
		if absf(hot - to) > 0.01:
			hot = move_toward(hot, to, delta * 6.0)
			queue_redraw()

	func _draw() -> void:
		var on := Game.body_color.is_equal_approx(col) and not locked
		var lift := -4.0 * hot
		var w := 30.0
		var x0 := (size.x - w) * 0.5
		var top := 18.0 + lift
		var body := Rect2(x0, top, w, size.y - top - 6.0)
		if on:
			var hl := StyleBoxFlat.new()
			hl.bg_color = Color(1, 1, 1, 0.08)
			hl.set_corner_radius_all(10)
			hl.set_border_width_all(2)
			hl.border_color = Color("ff8a1f")
			draw_style_box(hl, Rect2(Vector2(1, 1), size - Vector2(2, 2)))
		var c := col if not locked else col.lerp(Color("3a4552"), 0.75)
		# ombra
		draw_rect(Rect2(body.position + Vector2(3, 3), body.size), Color(0, 0, 0, 0.3))
		# corpo con riflesso
		var sb := StyleBoxFlat.new()
		sb.bg_color = c
		sb.corner_radius_top_left = 7
		sb.corner_radius_top_right = 7
		sb.corner_radius_bottom_left = 4
		sb.corner_radius_bottom_right = 4
		draw_style_box(sb, body)
		draw_rect(Rect2(body.position.x + 4, body.position.y + 6, 5, body.size.y - 12), Color(1, 1, 1, 0.28))
		draw_rect(Rect2(body.position.x + w - 7, body.position.y + 4, 4, body.size.y - 8), Color(0, 0, 0, 0.18))
		# etichetta
		draw_rect(Rect2(body.position.x, body.position.y + body.size.y * 0.42, w, 11), Color(1, 1, 1, 0.85 if not locked else 0.3))
		draw_rect(Rect2(body.position.x, body.position.y + body.size.y * 0.42 + 4, w, 3), Color(c, 0.9))
		# spalla, tappo e ugello
		var neck := Rect2(x0 + 6, top - 6, w - 12, 7)
		draw_rect(neck, Color("c9d1d9") if not locked else Color("59636e"))
		draw_rect(Rect2(x0 + 10, top - 12, w - 20, 7), Color("2b3138"))
		draw_rect(Rect2(x0 + w - 11, top - 10, 5, 3), Color("2b3138"))
		if on:
			# spruzzo
			for i in 6:
				var a := -0.5 + i * 0.2
				draw_circle(Vector2(x0 + w - 2 + 10 + i * 2.0, top - 9 + sin(a * 3.0) * 4.0), 1.6 + (i % 2), Color(col, 0.55))
		if locked:
			Icons.draw_icon(self, "lock", Vector2(size.x * 0.5, body.position.y + body.size.y * 0.72), 7.0, Color("c8d0d8"), Color("1c2733"))
			var f := ThemeDB.fallback_font
			draw_string(f, Vector2(0, body.position.y + 12), "Lv %d" % need, HORIZONTAL_ALIGNMENT_CENTER, size.x, 11, Color("ffd23f"))


## Livello di una postazione del garage sotto il titolo del pannello: "Livello 2 · In ordine" e 5 tacche.
class LevelBadge extends Control:
	var station := ""

	func _init() -> void:
		custom_minimum_size = Vector2(0, 24)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var f := ThemeDB.fallback_font
		var l := GD.lv(station)
		var txt := "Livello %d · %s" % [l, GD.LV_NAMES[clampi(l, 1, GD.LV_NAMES.size() - 1)]]
		draw_string(f, Vector2(0, 17), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color("ffd23f"))
		var x := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 10
		for i in GD.MAX_LV:
			var r := Rect2(x + i * 14, 8, 10, 10)
			var sb := StyleBoxFlat.new()
			sb.set_corner_radius_all(3)
			sb.bg_color = Color("ffd23f") if i < l else Color(1, 1, 1, 0.14)
			draw_style_box(sb, r)
