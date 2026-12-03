extends Control
## Garage visto dall'alto: la macchina in uso entra dal portone e si ferma sul ponte.
## Si trascina per guardarsi intorno e si tocca per interagire:
##   - la macchina (o il banco COMPONENTI) apre l'officina dei componenti;
##   - la cabina VERNICE E LIVREA: colore, finitura e adesivi messi dove si vuole sulla scocca;
##   - il GOMMISTA: mescola delle gomme, montate con cric e avvitatore;
##   - i parcheggi: le altre due macchine, da portare sul ponte o da ricominciare.

const PM = preload("res://scripts/part_models.gd")
const BL = preload("res://scripts/build_logic.gd")
const Catalog = preload("res://scripts/catalog.gd")
const Look = preload("res://scripts/look.gd")
const CarFx = preload("res://scripts/car_fx.gd")
const GP = preload("res://scripts/garage_props.gd")
const MK = preload("res://scripts/mesh_kit.gd")
const Sfx = preload("res://scripts/sfx.gd")

const DRIVE_SPEED := 2.3
const PAINT_COLORS := ["ff8a1f", "ffd23f", "e53935", "c2185b", "8e44ad", "3949ab", "1e88e5", "00acc1",
	"2ecc71", "558b2f", "f5f5f5", "9e9e9e", "263238", "6d4c41", "ff7043", "b2ff59"]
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
var cars: Array = [null, null, null]
var mode := "overview"        # overview, moving, paint, tires
var pending_mode := ""

# telecamera
var cam_target := Vector3(0, 0, 0.75)
var cam_h := 8.4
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
var tire_pick := "ti_soft"
var tire_busy := false

# interfaccia
var top_info: Label
var reset_btn: Button
var hint: Label
var bottom_bar: HBoxContainer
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
var sticker_btns := {}
var size_slider: HSlider
var rot_slider: HSlider
var tire_btns := {}
var axle_btns := {}
var tire_now: Label
var tire_go: Button


func _ready() -> void:
	theme = Game.get_theme()
	sfx = Sfx.new()
	add_child(sfx)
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
	e.background_color = Color("10141a")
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
	props = GP.build(world)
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


func _spawn_cars() -> void:
	for i in Game.SLOT_COUNT:
		if BL.chassis(Game.slot_build(i)).is_empty():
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
	var tw := create_tween()
	tw.tween_property(slats, "position:y", 1.1, 0.9).set_trans(Tween.TRANS_SINE)
	tw.tween_interval(2.6)
	tw.tween_property(slats, "position:y", 0.0, 1.2).set_trans(Tween.TRANS_SINE)


## Fa seguire alla macchina un tragitto di garage_props. A fine corsa si passa alla modalità "then".
func _drive(c: Dictionary, route: Array, then: String, delay := 0.0) -> void:
	var list := []
	for sg in route:
		var curve := GP.curve_of(sg)
		var length := curve.get_baked_length()
		list.append({"curve": curve, "len": length, "dur": length / DRIVE_SPEED + 0.5, "rev": sg["rev"]})
	c["segs"] = list
	c["seg_t"] = 0.0
	c["delay"] = delay
	mode = "moving"
	pending_mode = then
	_refresh_ui()


func _route_time(route: Array) -> float:
	var t := 0.0
	for sg in route:
		t += GP.curve_of(sg).get_baked_length() / DRIVE_SPEED + 0.5
	return t


func _process(delta: float) -> void:
	toast_t -= delta
	toast_l.modulate.a = clampf(toast_t, 0.0, 1.0)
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
		mode = pending_mode
		_on_arrived()
	_update_camera(delta)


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
	if focus and not ac.is_empty():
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
	for id in props["zones"]:
		(props["zones"][id]["label"] as Node3D).visible = not focus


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
			(m as StandardMaterial3D).emission_energy_multiplier = 4.0 if id == z else 1.0


func _tap(pos: Vector2) -> void:
	if mode == "tires" or mode == "paint" or mode == "moving":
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


# ================================================================ azioni

func _go_components() -> void:
	Game.go("res://scenes/workshop.tscn")


func _enter_station(which: String) -> void:
	var c := _active()
	if c.is_empty():
		_toast("Prima costruisci il telaio: tocca il banco COMPONENTI")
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


## Porta sul ponte la macchina del posto i: quella in uso torna al suo parcheggio.
func _bring_to_lift(i: int) -> void:
	_close_popup()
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
	var top := PanelContainer.new()
	var tsb := StyleBoxFlat.new()
	tsb.bg_color = Color(0.05, 0.07, 0.1, 0.78)
	tsb.set_corner_radius_all(14)
	tsb.content_margin_left = 10
	tsb.content_margin_right = 16
	tsb.content_margin_top = 8
	tsb.content_margin_bottom = 8
	top.add_theme_stylebox_override("panel", tsb)
	top.position = Vector2(14, 14)
	add_child(top)
	var th := HBoxContainer.new()
	th.add_theme_constant_override("separation", 14)
	top.add_child(th)
	var back := Button.new()
	back.text = "◄ Menu"
	back.custom_minimum_size = Vector2(100, 44)
	back.pressed.connect(func():
		Game.save_game()
		Game.go("res://scenes/main_menu.tscn"))
	th.add_child(back)
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", -2)
	th.add_child(tv)
	var title := Label.new()
	title.text = "GARAGE"
	title.add_theme_font_size_override("font_size", 26)
	tv.add_child(title)
	top_info = Label.new()
	top_info.add_theme_font_size_override("font_size", 15)
	tv.add_child(top_info)
	reset_btn = Button.new()
	reset_btn.text = "Ricomincia da capo"
	reset_btn.custom_minimum_size = Vector2(0, 40)
	reset_btn.add_theme_font_size_override("font_size", 14)
	reset_btn.add_theme_stylebox_override("normal", Game._box(Color("6e2626"), 10, 10))
	reset_btn.add_theme_stylebox_override("hover", Game._box(Color("8e2b2b"), 10, 10))
	reset_btn.add_theme_color_override("font_color", Color.WHITE)
	reset_btn.add_theme_color_override("font_hover_color", Color.WHITE)
	reset_btn.pressed.connect(func(): _ask_reset(Game.active_slot))
	th.add_child(reset_btn)

	hint = Label.new()
	hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint.position = Vector2(-330, -116)
	hint.size = Vector2(660, 30)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 16)
	hint.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	hint.add_theme_constant_override("outline_size", 6)
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hint)

	bottom_bar = HBoxContainer.new()
	bottom_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bottom_bar.add_theme_constant_override("separation", 12)
	bottom_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom_bar.position = Vector2(-430, -78)
	bottom_bar.size = Vector2(860, 60)
	add_child(bottom_bar)
	for d in [["COMPONENTI", Color("ff8a1f"), _go_components], ["VERNICE E LIVREA", Color("4fc3f7"), func(): _enter_station("paint")],
			["GOMMISTA", Color("ffca28"), func(): _enter_station("tires")], ["VAI A CORRERE ►", Color("2ecc71"), _go_race]]:
		var b := Button.new()
		b.text = d[0]
		b.custom_minimum_size = Vector2(196, 56)
		b.add_theme_font_size_override("font_size", 18)
		var sb := Game._box(d[1], 12, 12)
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", Game._box((d[1] as Color).lightened(0.15), 12, 12))
		b.add_theme_stylebox_override("pressed", Game._box((d[1] as Color).darkened(0.15), 12, 12))
		b.pressed.connect(d[2])
		bottom_bar.add_child(b)

	paint_panel = _side_panel("VERNICE E LIVREA")
	_fill_paint(paint_panel.get_child(0))
	tire_panel = _side_panel("GOMMISTA")
	_fill_tires(tire_panel.get_child(0))

	popup = PanelContainer.new()
	popup.visible = false
	popup.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	popup.position = Vector2(-220, -250)
	popup.custom_minimum_size = Vector2(440, 0)
	add_child(popup)

	toast_l = Label.new()
	toast_l.set_anchors_preset(Control.PRESET_CENTER)
	toast_l.position = Vector2(-320, -20)
	toast_l.size = Vector2(640, 40)
	toast_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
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


func _side_panel(title: String) -> PanelContainer:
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
	p.visible = false
	add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	p.add_child(v)
	var h := HBoxContainer.new()
	v.add_child(h)
	var t := Label.new()
	t.text = title
	t.add_theme_font_size_override("font_size", 24)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(t)
	var done := Button.new()
	done.text = "FATTO ✓"
	done.custom_minimum_size = Vector2(110, 42)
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
	# --- colore
	var pc := VBoxContainer.new()
	pc.add_theme_constant_override("separation", 10)
	v.add_child(pc)
	paint_pages["color"] = pc
	_section(pc, "Colore della carrozzeria")
	var grid := GridContainer.new()
	grid.columns = 8
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	pc.add_child(grid)
	var group := ButtonGroup.new()
	for hx in PAINT_COLORS:
		var b := _swatch(Color(hx))
		b.button_group = group
		var col := Color(hx)
		b.pressed.connect(func(): _set_paint(col))
		grid.add_child(b)
	var cpb := ColorPickerButton.new()
	cpb.text = "Altro colore…"
	cpb.custom_minimum_size = Vector2(0, 40)
	cpb.edit_alpha = false
	cpb.color = Game.body_color
	cpb.color_changed.connect(func(c: Color): _set_paint(c))
	pc.add_child(cpb)
	var gx := CheckButton.new()
	gx.text = "Grafica di serie"
	gx.button_pressed = Game.body_gfx
	gx.toggled.connect(func(on: bool):
		Game.body_gfx = on
		_rebuild_active())
	pc.add_child(gx)
	_section(pc, "Finitura")
	var fg := GridContainer.new()
	fg.columns = 3
	fg.add_theme_constant_override("h_separation", 8)
	fg.add_theme_constant_override("v_separation", 8)
	pc.add_child(fg)
	for id in Look.FINISHES:
		var b := Button.new()
		b.text = Look.FINISHES[id]["name"]
		b.toggle_mode = true
		b.theme_type_variation = "CatButton"
		b.custom_minimum_size = Vector2(110, 40)
		var fid: String = id
		b.pressed.connect(func(): _set_finish(fid))
		fg.add_child(b)
		finish_btns[id] = b
	var tip := Label.new()
	tip.text = "Trascina per girare intorno alla macchina, rotella o pizzico per avvicinarti."
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.add_theme_color_override("font_color", Color("7f93a8"))
	tip.add_theme_font_size_override("font_size", 14)
	pc.add_child(tip)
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
	for f in finish_btns:
		(finish_btns[f] as Button).set_pressed_no_signal(f == Game.body_finish)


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
		b.custom_minimum_size = Vector2(0, 62)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var grip := clampi(int(round((float(p["mu"]) - 0.7) / 0.55 * 5.0)), 1, 5)
		b.text = "%s\nPresa %s  ·  Ø %d mm  ·  %d g\n%s" % [p["name"], "●".repeat(grip) + "○".repeat(5 - grip),
			int(p["dia"]), int(p["weight"]), TIRE_TIPS.get(p["id"], "")]
		b.add_theme_font_size_override("font_size", 13)
		var pid: String = p["id"]
		b.pressed.connect(func():
			tire_pick = pid
			_refresh_tires())
		list.add_child(b)
		tire_btns[pid] = b
	tire_go = Button.new()
	tire_go.text = "MONTA LE GOMME"
	tire_go.custom_minimum_size = Vector2(0, 54)
	tire_go.add_theme_font_size_override("font_size", 20)
	tire_go.pressed.connect(_change_tires)
	v.add_child(tire_go)


func _refresh_tires() -> void:
	for id in axle_btns:
		(axle_btns[id] as Button).set_pressed_no_signal(id == tire_axle)
	for id in tire_btns:
		(tire_btns[id] as Button).set_pressed_no_signal(id == tire_pick)
	var b: Dictionary = Game.build
	var fr := BL.mounted(b, "wheel_fl")
	var rr := BL.mounted(b, "wheel_rl")
	tire_now.text = "Ora: davanti %s · dietro %s" % [fr.get("name", "nessuna"), rr.get("name", "nessuna")]
	tire_go.disabled = tire_busy


func _refresh_ui() -> void:
	var ready := Game.car_ready()
	var ac := _active()
	top_info.text = "Macchina %d · %s · Crediti %d" % [Game.active_slot + 1, "pronta per la gara" if ready else ("da completare" if not ac.is_empty() else "posto vuoto"), Game.credits]
	var bw := Game.slot_build(Game.active_slot)
	if not BL.chassis(bw).is_empty():
		top_info.text += " · Peso %d g" % int(BL.compute(bw)["weight"])
	top_info.add_theme_color_override("font_color", Color("6ee07a") if ready else Color("ffd23f"))
	var overview := mode == "overview"
	bottom_bar.visible = overview
	reset_btn.visible = overview and not ac.is_empty()
	paint_panel.visible = mode == "paint"
	tire_panel.visible = mode == "tires"
	if mode == "tires":
		_refresh_tires()
	match mode:
		"overview":
			hint.text = ("Tocca la macchina per cambiare i componenti · trascina per guardarti intorno" if not ac.is_empty()
				else "Posto vuoto: tocca il banco COMPONENTI per costruire la macchina")
		"moving":
			hint.text = ""
		"paint":
			hint.text = ""
		"tires":
			hint.text = ""


func _go_race() -> void:
	if not Game.car_ready():
		_toast("La macchina non è ancora pronta: finiscila nei COMPONENTI")
		sfx.play("bad")
		return
	Game.save_game()
	Game.go("res://scenes/track_select.tscn")


func _close_popup() -> void:
	popup.visible = false
	for ch in popup.get_children():
		ch.queue_free()


func _car_popup(i: int) -> void:
	_close_popup()
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	popup.add_child(v)
	var b := Game.slot_build(i)
	var empty := BL.chassis(b).is_empty()
	var t := Label.new()
	t.text = "MACCHINA %d" % (i + 1)
	t.add_theme_font_size_override("font_size", 24)
	v.add_child(t)
	var st := Label.new()
	var r := BL.ready_info(b)
	st.text = "Posto vuoto: costruiscila da zero" if empty else ("Pronta per la gara" if r["ready"] else "Da completare")
	st.add_theme_color_override("font_color", Color("6ee07a") if r["ready"] else Color("ffd23f"))
	v.add_child(st)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	v.add_child(h)
	var go := Button.new()
	go.text = "Costruiscila" if empty else "Portala sul ponte"
	go.custom_minimum_size = Vector2(0, 48)
	go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	go.pressed.connect(func():
		if empty:
			Game.select_slot(i)
			_go_components()
		else:
			_bring_to_lift(i))
	h.add_child(go)
	if not empty:
		var rs := Button.new()
		rs.text = "Ricomincia"
		rs.custom_minimum_size = Vector2(0, 48)
		rs.add_theme_stylebox_override("normal", Game._box(Color("8e2b2b"), 10, 12))
		rs.add_theme_color_override("font_color", Color.WHITE)
		rs.pressed.connect(func(): _ask_reset(i))
		h.add_child(rs)
	var x := Button.new()
	x.text = "✕"
	x.custom_minimum_size = Vector2(48, 48)
	x.pressed.connect(_close_popup)
	h.add_child(x)
	popup.visible = true


# ================================================================ vernice e livrea

func _set_paint(c: Color) -> void:
	Game.body_color = c
	sfx.play("blip")
	_rebuild_active()


func _set_finish(id: String) -> void:
	Game.body_finish = id
	for f in finish_btns:
		(finish_btns[f] as Button).set_pressed_no_signal(f == id)
	sfx.play("blip")
	_rebuild_active()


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


func _change_tires() -> void:
	var c := _active()
	if c.is_empty() or tire_busy:
		return
	tire_busy = true
	_refresh_tires()
	var holder: Node3D = c["holder"]
	var inner: Node3D = c["inner"]
	var jack: Node3D = props["jack"]
	var wrench: Node3D = props["wrench"]
	var jack_home := jack.position
	var wrench_home := wrench.position
	var mounts := _wheel_mounts()
	var tw := create_tween()
	# il cric va sotto la macchina e la solleva
	tw.tween_property(jack, "position", holder.position + holder.basis * Vector3(0, 0, 0.9), 0.5).set_trans(Tween.TRANS_SINE)
	tw.tween_property(holder, "position:y", 0.14, 0.4).set_trans(Tween.TRANS_SINE)
	# per ogni ruota: avvitatore, la ruota vecchia esce
	for m in mounts:
		var wn := inner.get_node_or_null(m) as Node3D
		if wn == null:
			continue
		var side := signf(wn.position.x)
		var wpos := holder.global_transform * (wn.position + Vector3(side * 0.35, 0, 0))
		tw.tween_property(wrench, "global_position", wpos + Vector3(0, 0.02, 0), 0.3).set_trans(Tween.TRANS_SINE)
		tw.tween_callback(func(): sfx.play("drill"))
		tw.parallel().tween_property(wrench, "rotation:z", wrench.rotation.z + TAU * 2.0, 0.35)
		tw.tween_property(wn, "position:x", wn.position.x + side * 0.7, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
		tw.parallel().tween_property(wn, "scale", Vector3.ONE * 0.6, 0.25)
	# montaggio delle gomme nuove
	tw.tween_callback(func():
		for m2 in mounts:
			BL.do_mount(Game.build, m2, tire_pick)
		Game.save_game()
		_rebuild_car(c)
		for m3 in mounts:
			var nw := inner.get_node_or_null(m3) as Node3D
			if nw:
				var s2 := signf(nw.position.x)
				nw.set_meta("home_x", nw.position.x)
				nw.position.x += s2 * 0.7
				nw.scale = Vector3.ONE * 0.6)
	for m in mounts:
		tw.tween_callback(func():
			var nw2 := inner.get_node_or_null(m) as Node3D
			if nw2 == null:
				return
			sfx.play("drill")
			var t2 := create_tween()
			t2.tween_property(nw2, "position:x", float(nw2.get_meta("home_x", nw2.position.x)), 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			t2.parallel().tween_property(nw2, "scale", Vector3.ONE, 0.28)
			var hp := holder.global_transform * Vector3(float(nw2.get_meta("home_x", 0.0)) + signf(float(nw2.get_meta("home_x", 0.0))) * 0.35, nw2.position.y, nw2.position.z)
			var t3 := create_tween()
			t3.tween_property(wrench, "global_position", hp, 0.2)
			t3.parallel().tween_property(wrench, "rotation:z", wrench.rotation.z - TAU * 2.0, 0.3))
		tw.tween_interval(0.4)
	# giù dal cric, attrezzi a posto
	tw.tween_property(holder, "position:y", 0.0, 0.35).set_trans(Tween.TRANS_SINE)
	tw.tween_property(wrench, "position", wrench_home, 0.4).set_trans(Tween.TRANS_SINE)
	tw.parallel().tween_property(jack, "position", jack_home, 0.5).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(func():
		tire_busy = false
		sfx.play("ok")
		_toast("Gomme montate!")
		_refresh_ui())
