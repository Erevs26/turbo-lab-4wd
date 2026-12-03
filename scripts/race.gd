extends Node2D
## Gara: 3 giri contro 3 bot. Comandi touch multipli e tastiera.

const Track = preload("res://scripts/track.gd")
const RaceCar = preload("res://scripts/race_car.gd")
const BL = preload("res://scripts/build_logic.gd")
const Catalog = preload("res://scripts/catalog.gd")
const View3D = preload("res://scripts/race_view3d.gd")
const Tracks = preload("res://scripts/tracks.gd")
const Music = preload("res://scripts/music.gd")
const Mechanic = preload("res://scripts/mechanic.gd")
const MechBuddy = preload("res://scripts/mech_buddy.gd")
const Modes = preload("res://scripts/modes.gd")
const Sfx = preload("res://scripts/sfx.gd")
const BOT_BONUS := 10.0   # punti in più alle statistiche degli avversari

const LAPS := 3
const REWARDS := [300, 200, 120, 60]

var track: Track
var cars: Array = []
var player: RaceCar
var view: View3D
var builds: Array = []
var t := 0.0
var phase := 0   # 0 conto alla rovescia, 1 gara, 2 finita
var countdown := 3.5
var finish_order: Array = []
var end_timer := -1.0
var autoplay := false
var msg_timer := 0.0
var track_def: Dictionary = {}
var music: Node
var risk_s := 0.0
var fake_risk := -1.0  # solo per le foto di prova: -- --fake-risk=0.9
var mode_msg := ""

# effetti a schermo: bordo giallo/rosso di pericolo e linee di velocità
var fx_rect: ColorRect
var risk_bar: Control
var warn_label: Label
var heat_label: Label
var track_label: Label
var music_btn: Button
var panels: Array = []

# HUD
var hud: CanvasLayer
var pos_label: Label
var lap_label: Label
var time_label: Label
var msg_label: Label
var batt_bar: ProgressBar
var speed_bar: ProgressBar
var minimap: Minimap
var btn_boost: HudButton
var btn_brake: HudButton
var btn_cheer: HudButton
var btn_special: HudButton
var sign_label: Label
var sfx: Node
var pops: Array = []
var touches := {}


func _ready() -> void:
	autoplay = OS.get_cmdline_user_args().has("--autoplay")
	var tid := Game.race_track
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--fake-risk="):
			fake_risk = float(a.substr(12))
		if a.begins_with("--track="):
			tid = a.substr(8)
	if tid == "":
		tid = Tracks.pick(Game.track_choice)
	Game.race_track = tid
	track_def = Tracks.get_track(tid)
	track = Track.new()
	track.build(track_def)
	add_child(track)
	_spawn_cars()
	# solo per le foto di prova: -- --start-at=campione (sposta tutte le macchine avanti)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--start-at="):
			for c in cars:
				c.idx = fposmod(c.idx + float(a.substr(11)), track.n)
				c._last_i = floori(c.idx)
	# La simulazione usa la pista 2D; si vede la versione 3D
	track.visible = false
	for c in cars:
		c.visible = false
	view = View3D.new()
	add_child(view)
	view.setup(track, cars, builds, Tracks.theme_of(track_def))
	if not autoplay:
		music = Music.new()
		add_child(music)
		music.play_music()
	_build_hud()
	get_viewport().size_changed.connect(_layout_hud)
	_layout_hud()


func _spawn_cars() -> void:
	var grid := [[1, 0.0, 0], [0, 0.0, 0], [2, 0.0, 0], [1, -9.0, -1]]
	var entries := [{"player": true}]
	for b in Catalog.BOT_BUILDS:
		entries.append(b)
	var bot_circuit := {"errors": [], "warnings": [], "sensors": [], "power_scale": 1.0, "overvolt": false}
	for k in entries.size():
		var e: Dictionary = entries[k]
		var c := RaceCar.new()
		var b: Dictionary
		var info: Dictionary
		if e.has("player"):
			b = Game.build
			if BL.ready_info(b)["ready"]:
				info = BL.compute(b)
			else:
				# Macchina non pronta (es. test automatico): usa una macchina di riserva
				b = {"mounts": Catalog.BOT_BUILDS[2]["mounts"], "wires": []}
				info = BL.compute(b, bot_circuit)
			c.car_name = "Tu"
			c.color = Game.body_color
			c.is_player = true
			c.use_brain = autoplay
			c.personality = "tecnico"
			player = c
		else:
			b = {"mounts": e["mounts"], "wires": []}
			info = BL.compute(b, bot_circuit)
			info = _stronger(info)
			c.car_name = e["name"]
			c.color = Color.html(e["color"])
			c.personality = e["personality"]
			c.use_brain = true
		c.setup(track, BL.race_visual(b), info)
		builds.append(b)
		var g: Array = grid[k]
		c.lane = float(g[0])
		c.lane_target = g[0]
		c.idx = fposmod(float(g[1]), track.n)
		c.lap = g[2]
		add_child(c)
		c.update_visual()
		cars.append(c)
	# Il giocatore disegnato sopra gli altri
	move_child(player, -1)


func _physics_process(delta: float) -> void:
	msg_timer -= delta
	_update_sound()
	if msg_timer <= 0.0 and phase == 1:
		msg_label.text = ""
	if phase == 0:
		countdown -= delta
		var n := ceili(countdown)
		msg_label.text = str(n) if n <= 3 and n > 0 else ""
		if countdown <= 0.0:
			phase = 1
			_show_msg("VIA!", 1.0)
		_update_view(delta)
		return

	t += delta
	if not player.use_brain:
		player.push_input(t, Input.is_action_pressed("boost"), Input.is_action_pressed("brake"))
		if Input.is_action_just_pressed("lane_left"):
			player.request_lane(-1)
		if Input.is_action_just_pressed("lane_right"):
			player.request_lane(1)
		if Input.is_action_just_pressed("cheer"):
			_do_cheer()
		if Input.is_action_just_pressed("special"):
			_do_special()
	for c in cars:
		if c.use_brain:
			c.think(t, cars)
	for c in cars:
		var was_out: bool = c.state == RaceCar.State.OUT
		c.sim(delta, t, cars)
		if c == player:
			if c.alert != "":
				var long_msg: bool = c.state == RaceCar.State.BROKEN or c.alert.contains("\n")
				_show_msg(c.alert, 2.2 if long_msg else 1.1)
				c.alert = ""
				if c.state == RaceCar.State.BROKEN and end_timer < 0.0:
					end_timer = 4.0
			if not was_out and c.state == RaceCar.State.OUT:
				_show_msg("FUORI PISTA!\n" + c.last_msg, 1.8)
		if c.state != RaceCar.State.FINISHED and c.state != RaceCar.State.BROKEN and c.lap >= LAPS:
			c.state = RaceCar.State.FINISHED
			c.finish_time = t
			finish_order.append(c)
			if c == player:
				_show_msg("TRAGUARDO! %d°" % finish_order.size(), 3.0)
				end_timer = 9.0
	_collisions()
	if autoplay and OS.get_cmdline_user_args().has("--debug-race") and int(t * 60.0) % 300 == 0:
		for c in cars:
			print("t=%.0f %s giro %d idx %.0f v %.0f stato %d uscite %d batt %.2f wob %.2f %s" % [t, c.car_name, c.lap, c.idx, c.v, c.state, c.out_count, c.battery, c.wobble, c.last_msg])
	if autoplay and t > 400.0 and end_timer < 0.0:
		end_timer = 0.01
	if end_timer > 0.0:
		end_timer -= delta
		if end_timer <= 0.0 or finish_order.size() == cars.size():
			_end_race()
	_update_view(delta)


func _show_msg(text: String, dur: float) -> void:
	msg_label.text = text
	msg_timer = dur


## Cambio corsia: si fa scorrere il dito a destra o a sinistra (in qualsiasi punto libero dello schermo).
func _input(event: InputEvent) -> void:
	if phase == 2 or player == null or player.use_brain:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			if not _on_button(event.position):
				touches[event.index] = {"start": event.position, "done": false}
		else:
			touches.erase(event.index)
	elif event is InputEventScreenDrag and touches.has(event.index):
		var st: Dictionary = touches[event.index]
		if st["done"]:
			return
		var d: Vector2 = event.position - st["start"]
		if absf(d.x) > 60.0 and absf(d.x) > absf(d.y) * 1.3:
			st["done"] = true
			var dir := 1 if d.x > 0.0 else -1
			if phase == 1:
				player.request_lane(dir)
				_pop("►►" if dir > 0 else "◄◄", st["start"], Color("d6b3ff"))
				if sfx:
					sfx.play("tap", 1.3)


func _on_button(p: Vector2) -> bool:
	for b in [btn_boost, btn_brake, btn_cheer, btn_special]:
		if Rect2(b.position - b.size * 0.5, b.size).grow(12).has_point(p):
			return true
	for ctl in [music_btn, hud.get_node("QuitButton")]:
		if (ctl as Control).get_global_rect().grow(8).has_point(p):
			return true
	return false


## Scritta che salta fuori e sparisce (tifo, mossa, scorrimento del dito).
func _pop(text: String, at: Vector2, col: Color, big := 1.0) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", int(30 * big))
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 7)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.size = Vector2(320, 50)
	l.position = at - Vector2(160, 25) + Vector2(randf_range(-30, 30), 0)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(l)
	pops.append({"l": l, "t": 0.0})


func _update_pops(delta: float) -> void:
	for p in pops.duplicate():
		p["t"] += delta
		var l: Label = p["l"]
		l.position.y -= delta * 90.0
		l.modulate.a = clampf(1.4 - p["t"] * 1.4, 0.0, 1.0)
		l.scale = Vector2.ONE * (1.0 + 0.3 * minf(p["t"] * 6.0, 1.0))
		if p["t"] > 1.0:
			l.queue_free()
			pops.erase(p)


func _ranking() -> Array:
	var rest := cars.filter(func(c): return not finish_order.has(c))
	rest.sort_custom(func(a, b): return a.progress() > b.progress())
	return finish_order + rest


func _update_view(_delta: float) -> void:
	for c in cars:
		c.update_visual()
	view.update_view(cars, player, _delta)
	# HUD
	var rank := _ranking()
	pos_label.text = "%d° / %d" % [rank.find(player) + 1, cars.size()]
	lap_label.text = "Giro %d / %d" % [clampi(player.lap + 1, 1, LAPS), LAPS]
	time_label.text = "%.1f s" % t
	batt_bar.value = player.battery * 100.0
	speed_bar.value = player.v / (player.vmax * 1.45) * 100.0
	# rischio di uscita: barra, bordo dello schermo giallo/rosso e avviso
	var rk: float = player.risk() if fake_risk < 0.0 else fake_risk
	risk_s = maxf(rk, lerpf(risk_s, rk, 1.0 - exp(-8.0 * _delta)))
	risk_bar.set_meta("value", risk_s)
	risk_bar.queue_redraw()
	var sp: float = clampf((player.v / maxf(player.vmax, 1.0) - 0.8) / 0.4, 0.0, 1.0) if player.state == RaceCar.State.RUN else 0.0
	var mat := fx_rect.material as ShaderMaterial
	mat.set_shader_parameter("risk", risk_s)
	mat.set_shader_parameter("speed", sp)
	if risk_s > 0.8:
		warn_label.text = "FRENA!"
	elif risk_s > 0.55:
		warn_label.text = "ATTENZIONE"
	else:
		warn_label.text = ""
	warn_label.add_theme_color_override("font_color", Color("ff3b30") if risk_s > 0.8 else Color("ffd23f"))
	warn_label.modulate.a = 1.0 if risk_s <= 0.8 else 0.6 + 0.4 * sin(t * 18.0)
	track_label.modulate.a = clampf(countdown, 0.0, 1.0) if phase == 0 else maxf(0.0, track_label.modulate.a - _delta)
	# temperatura della scheda motore (solo se scalda)
	if float(player.fx.get("esc_heat", 0.0)) > 1.0:
		var bars := int(round(player.heat * 8.0))
		heat_label.text = ("TEMP. SCHEDA " + "▮".repeat(bars) + "▯".repeat(8 - bars)) if not player.heat_cut else "SCHEDA IN PROTEZIONE"
		heat_label.add_theme_color_override("font_color", Color("ff5a3c") if player.heat > 0.75 or player.heat_cut else Color("ffd23f"))
	else:
		heat_label.text = ""
	# troppo piano per il prossimo ponte o giro della morte
	var slow: float = player.slow_warning()
	if slow > 0.5 and risk_s <= 0.55:
		warn_label.text = "PIÙ VELOCE!"
		warn_label.add_theme_color_override("font_color", Color("4fd8ff"))
		warn_label.modulate.a = 0.6 + 0.4 * sin(t * 14.0)
	# cartello di cosa arriva: ponte, giro della morte, incrocio, cambio corsia
	sign_label.text = _sign_text()
	sign_label.modulate.a = 0.75 + 0.25 * sin(t * 6.0)
	btn_special.fill = player.gauge
	btn_special.text = Game.STYLES[player.style]["special"] if player.gauge >= 1.0 else "MOSSA %d%%" % int(player.gauge * 100.0)
	btn_special.ready_glow = player.gauge >= 1.0 and player.state == RaceCar.State.RUN
	btn_cheer.text = "TIFO!"
	_update_pops(_delta)
	minimap.queue_redraw()


## Cosa c'è davanti al giocatore, scritto in modo semplice.
func _sign_text() -> String:
	if phase == 0:
		return "TIENI PREMUTO SPINTA PER ANDARE  ·  SCORRI IL DITO ◄ ► PER CAMBIARE CORSIA"
	if player.state != RaceCar.State.RUN or phase != 1:
		return ""
	var i := floori(player.idx)
	var look := int(player.v * 2.2 / Track.STEP) + 20
	var sp: Dictionary = track.next_split(i, look * 3)
	var split_txt := ""
	if not sp.is_empty():
		split_txt = "BIVIO: LA CORSIA %s FA UN'ALTRA STRADA" % ("DI DESTRA" if int(sp["lane"]) == 2 else "DI SINISTRA")
	if track.zone_at(i) == Track.Zone.CHANGER:
		return ("CAMBIO CORSIA ◄ ►  ·  " + split_txt) if split_txt != "" else "CAMBIO CORSIA: SCORRI IL DITO ◄ ►"
	if track.zone_at(i) == Track.Zone.SWITCH:
		return "SMISTATORE: TI CAMBIA CORSIA DA SOLO"
	var ft: Dictionary = track.next_feature(i, look)
	if not ft.is_empty():
		if ft["type"] == Track.Zone.LOOP:
			return "GIRO DELLA MORTE: ARRIVA VELOCE!"
		return "PONTE: NÉ TROPPO PIANO, NÉ TROPPO FORTE"
	for k in range(0, look, 3):
		var j := posmod(i + k, track.n)
		if track.cross[j] == 1:
			return "INCROCIO: ATTENTO ALLE ALTRE MACCHINE"
		if track.zones[j] == Track.Zone.SWITCH:
			return "SMISTATORE IN ARRIVO"
		match track.surf_at(player.lane, j):
			Track.Surf.ICE:
				return "GHIACCIO: CURVE CON CALMA!"
			Track.Surf.SAND:
				return "SABBIA: SI RALLENTA"
			Track.Surf.ARROWS:
				return "FRECCE TURBO!"
		if track.bumpy[j] == 1:
			return "DOSSI: NON TROPPO FORTE"
		if track.banked[j] == 1:
			return "PARABOLICA: QUI SI CURVA FORTE"
	if split_txt != "":
		return split_txt
	var ch := track.next_zone(i, Track.Zone.CHANGER, look)
	if ch >= 0:
		return "CAMBIO CORSIA IN ARRIVO"
	return ""


func _do_cheer() -> void:
	if player.cheer():
		_pop(["VAI!", "FORZA!", "DAI DAI!", "SEI GRANDE!", "TUTTA!"][player.cheer_count % 5], btn_cheer.position + Vector2(0, -80), Color("8fd3ff"))
		if sfx:
			sfx.play("blip", 0.9 + player.gauge * 0.8)
		if player.gauge >= 1.0:
			_show_msg("MOSSA CARICA!\nPremi " + Game.STYLES[player.style]["special"], 1.4)
			if sfx:
				sfx.play("cheer")


func _do_special() -> void:
	if player.use_special():
		_show_msg(Game.STYLES[player.style]["special"] + "!\n" + Game.STYLES[player.style]["move"], 1.8)
		_pop(Game.STYLES[player.style]["special"] + "!", Vector2(get_viewport().get_visible_rect().size.x * 0.5, 230), player.special_color(), 1.6)
		if sfx:
			sfx.play("cheer", 1.2)
	elif player.state == RaceCar.State.RUN:
		_show_msg("La mossa non è ancora carica:\npremi TIFO! tante volte", 1.4)
		if sfx:
			sfx.play("bad")


## Le macchine non si possono sovrapporre: chi tampona rallenta, chi cambia corsia addosso a un'altra torna indietro.
## All'incrocio a raso due macchine che arrivano insieme si scontrano.
func _collisions() -> void:
	var n := track.n
	for a in cars.size():
		var ca = cars[a]
		if ca.state == RaceCar.State.OUT or ca.hop > 0.0 or ca.sw_h >= 8.0:
			continue
		for b in range(a + 1, cars.size()):
			var cb = cars[b]
			if cb.state == RaceCar.State.OUT or cb.hop > 0.0 or cb.sw_h >= 8.0:
				continue
			var gap: float = fposmod(cb.progress() - ca.progress() + n * 0.5, n) - n * 0.5
			var lat: float = absf(ca.lateral() - cb.lateral())
			if absf(gap) < 30.0 and lat < RaceCar.CAR_W:
				var front = cb if gap > 0.0 else ca
				var back = ca if gap > 0.0 else cb
				var len_s: float = RaceCar.CAR_LEN / maxf(track.seg_len(back.lane, floori(back.idx)), 0.5)
				if absf(gap) >= len_s:
					continue
				# chi stava cambiando corsia torna nella sua
				var changer = null
				if ca.lane_change_start >= 0.0:
					changer = ca
				elif cb.lane_change_start >= 0.0:
					changer = cb
				if changer != null and absf(gap) < len_s * 0.8:
					changer.lane_target = clampi(roundi(changer.lane_from), 0, 2)
					changer.lane_from = changer.lane
					changer.lane_change_start = changer.progress()
					changer.wobble += 0.2 * changer.wob_k
					if changer == player:
						_show_msg("Corsia occupata!", 1.0)
					continue
				# tamponamento: quello dietro resta dietro
				var push: float = len_s - absf(gap)
				back.idx -= push
				if back.idx < 0.0:
					back.idx += n
					back.lap -= 1
				var dv: float = back.v - front.v
				if dv > 0.0:
					front.v += dv * 0.35
					back.v -= dv * 0.7
					if dv > 180.0:
						back.wobble += 0.12 * back.wob_k
						front.wobble += 0.08 * front.wob_k
						if back == player or front == player:
							_show_msg("Botta!", 0.8)
			# incrocio a raso: rami diversi della pista nello stesso punto
			elif absf(gap) > 60.0 and track.cross[posmod(floori(ca.idx), n)] == 1 and track.cross[posmod(floori(cb.idx), n)] == 1:
				if ca.cross_cd <= 0.0 and cb.cross_cd <= 0.0 and ca.position.distance_to(cb.position) < 40.0:
					for c in [ca, cb]:
						c.v *= 0.45
						c.wobble += 0.45 * c.wob_k
						c.cross_cd = 2.0
						c.events["crash"] = int(c.events.get("crash", 0)) + 1
					if ca == player or cb == player:
						_show_msg("Scontro all'incrocio!", 1.2)
						if sfx:
							sfx.play("bad")


func _end_race() -> void:
	if phase == 2:
		return
	phase = 2
	var rank := _ranking()
	var place := rank.find(player)
	var reward: int = REWARDS[place]
	if not autoplay:
		Game.add_credits(reward)
		mode_msg = Modes.record(rank.map(func(c): return c.car_name), place + 1)
	if autoplay:
		for k in rank.size():
			var c = rank[k]
			print("%d. %s  tempo=%.1f  uscite=%d  batteria=%.2f" % [k + 1, c.car_name, c.finish_time, c.out_count, c.battery])
			if OS.get_cmdline_user_args().has("--debug-race"):
				print("   eventi ", c.events)
		print("Meccanico: ", Mechanic.debrief(player, rank.find(player) + 1, rank.size()).replace(char(10), " | "))
		get_tree().quit()
		return
	_show_results(rank, reward)


# ---------------------------------------------------------------- HUD

func _label(size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	hud.add_child(l)
	return l


func _build_hud() -> void:
	hud = CanvasLayer.new()
	add_child(hud)
	var th := Game.get_theme()
	fx_rect = ColorRect.new()
	fx_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fm := ShaderMaterial.new()
	fm.shader = _fx_shader()
	fx_rect.material = fm
	hud.add_child(fx_rect)
	# pannelli scuri semitrasparenti dietro le scritte
	for i in 2:
		var p := Panel.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.05, 0.07, 0.12, 0.55)
		sb.set_corner_radius_all(14)
		sb.border_color = Color(1, 1, 1, 0.12)
		sb.set_border_width_all(1)
		p.add_theme_stylebox_override("panel", sb)
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hud.add_child(p)
		panels.append(p)
	pos_label = _label(44)
	lap_label = _label(24)
	time_label = _label(20)
	msg_label = _label(64)
	msg_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	msg_label.add_theme_color_override("font_color", Color("ffd23f"))

	batt_bar = ProgressBar.new()
	batt_bar.theme = th
	batt_bar.show_percentage = false
	batt_bar.size = Vector2(220, 16)
	var fill := Game._box(Color("6ee07a"), 6, 0)
	batt_bar.add_theme_stylebox_override("fill", fill)
	hud.add_child(batt_bar)
	speed_bar = ProgressBar.new()
	speed_bar.theme = th
	speed_bar.show_percentage = false
	speed_bar.size = Vector2(220, 16)
	hud.add_child(speed_bar)
	var bl := _label(14)
	bl.text = "BATTERIA"
	bl.name = "BattLabel"
	var sl := _label(14)
	sl.text = "VELOCITÀ"
	sl.name = "SpeedLabel"
	var rl := _label(14)
	rl.text = "RISCHIO USCITA"
	rl.name = "RiskLabel"
	risk_bar = Control.new()
	risk_bar.size = Vector2(220, 18)
	risk_bar.set_meta("value", 0.0)
	risk_bar.draw.connect(_draw_risk)
	hud.add_child(risk_bar)
	heat_label = _label(16)
	heat_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	warn_label = _label(40)
	warn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	track_label = _label(34)
	track_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	track_label.text = track_def.get("name", "")
	track_label.add_theme_color_override("font_color", Color("9fe3ff"))
	music_btn = Button.new()
	music_btn.theme = th
	music_btn.name = "MusicButton"
	music_btn.toggle_mode = true
	music_btn.button_pressed = Game.music_on
	music_btn.text = "♪ ON" if Game.music_on else "♪ OFF"
	music_btn.toggled.connect(func(on: bool):
		Game.music_on = on
		Game.save_game()
		music_btn.text = "♪ ON" if on else "♪ OFF"
		if music:
			music.set_enabled(on))
	hud.add_child(music_btn)

	minimap = Minimap.new()
	minimap.race = self
	hud.add_child(minimap)

	btn_brake = _hud_button("FRENA", "brake", Vector2(190, 150), Color("e53935"))
	btn_boost = _hud_button("SPINTA", "boost", Vector2(190, 150), Color("2ecc71"))
	btn_cheer = _hud_button("TIFO!", "cheer", Vector2(130, 110), Color("1e88e5"))
	btn_special = _hud_button("MOSSA", "special", Vector2(150, 110), Color("ff8a1f"))
	sign_label = _label(24)
	sign_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sfx = Sfx.new()
	add_child(sfx)
	sfx.start_motor()

	var quit := Button.new()
	quit.theme = th
	quit.text = "Esci"
	quit.name = "QuitButton"
	quit.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))
	hud.add_child(quit)


func _hud_button(text: String, action: String, size: Vector2, col: Color) -> HudButton:
	var b := HudButton.new()
	b.setup(text, action, size, col)
	hud.add_child(b)
	return b


func _layout_hud() -> void:
	var vs := get_viewport().get_visible_rect().size
	pos_label.position = Vector2(24, 12)
	lap_label.position = Vector2(26, 70)
	time_label.position = Vector2(26, 102)
	msg_label.position = Vector2(0, vs.y * 0.28)
	msg_label.size = Vector2(vs.x, 160)
	var cx := vs.x * 0.5 - 110
	hud.get_node("BattLabel").position = Vector2(cx, 8)
	batt_bar.position = Vector2(cx, 28)
	hud.get_node("SpeedLabel").position = Vector2(cx, 46)
	speed_bar.position = Vector2(cx, 66)
	hud.get_node("RiskLabel").position = Vector2(cx, 84)
	risk_bar.position = Vector2(cx, 104)
	panels[0].position = Vector2(12, 8)
	panels[0].size = Vector2(190, 124)
	panels[1].position = Vector2(cx - 14, 4)
	panels[1].size = Vector2(248, 126)
	warn_label.position = Vector2(0, 160)
	heat_label.position = Vector2(cx - 14, 134)
	heat_label.size = Vector2(248, 24)
	warn_label.size = Vector2(vs.x, 50)
	track_label.position = Vector2(0, vs.y * 0.28 - 50)
	track_label.size = Vector2(vs.x, 50)
	fx_rect.position = Vector2.ZERO
	fx_rect.size = vs
	(fx_rect.material as ShaderMaterial).set_shader_parameter("aspect", vs.x / maxf(vs.y, 1.0))
	minimap.position = Vector2(vs.x - 250, 16)
	hud.get_node("QuitButton").position = Vector2(vs.x - 340, 18)
	music_btn.position = Vector2(vs.x - 340, 74)
	btn_brake.position = Vector2(24 + 95, vs.y - 24 - 75)
	btn_cheer.position = Vector2(24 + 190 + 20 + 65, vs.y - 24 - 55)
	btn_boost.position = Vector2(vs.x - 24 - 95, vs.y - 24 - 75)
	btn_special.position = Vector2(vs.x - 24 - 190 - 20 - 75, vs.y - 24 - 55)
	sign_label.position = Vector2(0, vs.y - 64)
	sign_label.size = Vector2(vs.x, 40)


func _show_results(rank: Array, reward: int) -> void:
	var panel := PanelContainer.new()
	panel.theme = Game.get_theme()
	hud.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)
	var title := Label.new()
	title.text = "CLASSIFICA"
	title.add_theme_font_size_override("font_size", 36)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	for k in rank.size():
		var c = rank[k]
		var row := Label.new()
		var tm: String = ("%.1f s" % c.finish_time) if c.finish_time > 0.0 else ("guasto" if c.state == RaceCar.State.BROKEN else "non arrivato")
		row.text = "%d°  %s   %s   uscite di pista: %d" % [k + 1, c.car_name, tm, c.out_count]
		row.add_theme_font_size_override("font_size", 24)
		if c == player:
			row.add_theme_color_override("font_color", Color("ffd23f"))
		v.add_child(row)
	var rw := Label.new()
	rw.text = "+%d crediti  (totale %d)" % [reward, Game.credits]
	rw.add_theme_color_override("font_color", Color("6ee07a"))
	rw.add_theme_font_size_override("font_size", 26)
	rw.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(rw)
	# commento di Mastro Volt
	var mh := HBoxContainer.new()
	mh.add_theme_constant_override("separation", 10)
	v.add_child(mh)
	var face = MechBuddy.new()
	face.custom_minimum_size = Vector2(100, 130)
	face.show_bubble = false
	face.bubble_left = false
	face.char_h = 124
	face.set_mood("bad" if player.state == RaceCar.State.BROKEN else ("happy" if rank.find(player) == 0 else "ok"))
	mh.add_child(face)
	var ml := Label.new()
	ml.text = Mechanic.NAME + ": " + Mechanic.debrief(player, rank.find(player) + 1, rank.size())
	ml.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ml.custom_minimum_size = Vector2(560, 0)
	ml.add_theme_font_size_override("font_size", 18)
	ml.add_theme_color_override("font_color", Color("cfe3ff"))
	mh.add_child(ml)
	if mode_msg != "":
		var mm := Label.new()
		mm.text = mode_msg
		mm.add_theme_font_size_override("font_size", 24)
		mm.add_theme_color_override("font_color", Color("ffd23f"))
		mm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(mm)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(h)
	var choices := [["GARAGE", "res://scenes/garage.tscn"], ["ALTRA PISTA", "res://scenes/track_select.tscn"], ["RIGIOCA", "res://scenes/race.tscn"]]
	match Game.mode:
		"story":
			choices = [["GARAGE", "res://scenes/garage.tscn"], ["RIPROVA", "res://scenes/race.tscn"], ["STORIA ►", "res://scenes/story.tscn"]]
		"cup":
			choices = [["CLASSIFICA COPPA ►", "res://scenes/cup.tscn"]]
	for pair in choices:
		var b := Button.new()
		b.text = pair[0]
		b.custom_minimum_size = Vector2(190, 56)
		var path: String = pair[1]
		b.pressed.connect(func(): get_tree().change_scene_to_file(path))
		h.add_child(b)
	await get_tree().process_frame
	var vs := get_viewport().get_visible_rect().size
	panel.position = (vs - panel.size) * 0.5
	for b in [btn_boost, btn_brake, btn_cheer, btn_special]:
		b.visible = false


## Barra del rischio: verde, poi gialla, poi rossa che lampeggia.
func _draw_risk() -> void:
	var v: float = risk_bar.get_meta("value", 0.0)
	var sz := risk_bar.size
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.06, 0.09, 0.13, 0.9)
	bg.set_corner_radius_all(6)
	risk_bar.draw_style_box(bg, Rect2(Vector2.ZERO, sz))
	# tacche del gradiente
	var n := 22
	var w := (sz.x - 6.0) / n
	for i in n:
		var f := (i + 0.5) / n
		var col := Color("2ecc71").lerp(Color("ffd23f"), clampf(f / 0.55, 0.0, 1.0))
		if f > 0.55:
			col = Color("ffd23f").lerp(Color("ff3b30"), clampf((f - 0.55) / 0.35, 0.0, 1.0))
		var on := f <= v
		if not on:
			col = Color(col, 0.13)
		elif v > 0.8:
			col = col.lightened(0.25 * (0.5 + 0.5 * sin(t * 18.0)))
		risk_bar.draw_rect(Rect2(3.0 + i * w + 1.0, 3.0, w - 2.0, sz.y - 6.0), col)


func _fx_shader() -> Shader:
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
uniform float risk = 0.0;
uniform float speed = 0.0;
uniform float aspect = 1.78;
float hash(float x) { return fract(sin(x * 91.345) * 47453.5453); }
void fragment() {
	vec2 c = UV - 0.5;
	// bordo di pericolo: giallo, poi rosso che pulsa
	float e = max(abs(c.x) * 2.0, abs(c.y) * 2.0);
	float r = smoothstep(0.3, 1.0, risk);
	float pulse = risk > 0.8 ? 0.7 + 0.3 * sin(TIME * 16.0) : 1.0;
	float edge = smoothstep(0.55, 1.0, e) * r * pulse;
	vec3 wc = mix(vec3(1.0, 0.82, 0.15), vec3(1.0, 0.18, 0.12), smoothstep(0.6, 0.95, risk));
	// linee di velocità che partono dal centro
	vec2 q = vec2(c.x * aspect, c.y);
	float ang = atan(q.y, q.x);
	float d = length(q);
	float lane = floor(ang * 90.0);
	float on = step(0.86, hash(lane));
	float thin = 1.0 - abs(fract(ang * 90.0) - 0.5) * 2.0;
	float streak = fract(d * 1.6 - TIME * 2.4 - hash(lane + 3.0));
	float line = on * smoothstep(0.4, 0.9, thin) * smoothstep(0.8, 1.0, streak) * smoothstep(0.38, 0.8, d) * speed * 0.3;
	float a = clamp(edge * 0.75 + line, 0.0, 0.85);
	COLOR = vec4(edge > line ? wc : vec3(1.0), a);
}
"""
	return sh


# ---------------------------------------------------------------- classi HUD

## Pulsante touch multi-dito (funziona anche con il mouse e la tastiera).
class HudButton extends Node2D:
	var size := Vector2(180, 140)
	var text := ""
	var action := ""
	var col := Color.WHITE
	var fill := 0.0
	var ready_glow := false
	var tsb: TouchScreenButton

	func setup(p_text: String, p_action: String, p_size: Vector2, p_col: Color) -> void:
		text = p_text
		action = p_action
		size = p_size
		col = p_col
		tsb = TouchScreenButton.new()
		var sh := RectangleShape2D.new()
		sh.size = size
		tsb.shape = sh
		tsb.action = action
		tsb.visibility_mode = TouchScreenButton.VISIBILITY_ALWAYS
		add_child(tsb)

	func _process(_d: float) -> void:
		queue_redraw()

	func _draw() -> void:
		var pressed := Input.is_action_pressed(action)
		var r := Rect2(-size * 0.5, size)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(col, 0.55 if pressed else 0.32)
		sb.border_color = Color(col.lightened(0.3), 0.9)
		sb.set_border_width_all(3)
		sb.set_corner_radius_all(18)
		draw_style_box(sb, r)
		if fill > 0.0:
			var fr := Rect2(r.position + Vector2(0, r.size.y * (1.0 - fill)), Vector2(r.size.x, r.size.y * fill))
			draw_rect(fr.grow(-4), Color(1, 0.85, 0.2, 0.55 if fill >= 1.0 else 0.3))
		if ready_glow:
			var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.012)
			var gb := StyleBoxFlat.new()
			gb.bg_color = Color(0, 0, 0, 0)
			gb.border_color = Color(1, 0.9, 0.3, 0.5 + 0.5 * pulse)
			gb.set_border_width_all(4 + int(pulse * 4))
			gb.set_corner_radius_all(22)
			draw_style_box(gb, r.grow(4 + pulse * 6))
		var font := ThemeDB.fallback_font
		var fs := 26 if size.y > 100 else 20
		draw_string_outline(font, Vector2(-size.x * 0.5, fs * 0.35), text, HORIZONTAL_ALIGNMENT_CENTER, size.x, fs, 6, Color.BLACK)
		draw_string(font, Vector2(-size.x * 0.5, fs * 0.35), text, HORIZONTAL_ALIGNMENT_CENTER, size.x, fs, Color.WHITE)


## Mini mappa della pista con la posizione delle macchine.
class Minimap extends Node2D:
	var race
	const W := 230.0
	const H := 160.0

	func _draw() -> void:
		var tr = race.track
		var mn := Vector2(1e9, 1e9)
		var mx := Vector2(-1e9, -1e9)
		for p in tr.center:
			mn = mn.min(p)
			mx = mx.max(p)
		var sc := minf((W - 20) / (mx.x - mn.x), (H - 20) / (mx.y - mn.y))
		var off := Vector2(10, 10) - mn * sc
		draw_rect(Rect2(0, 0, W, H), Color(0, 0, 0, 0.45))
		var pts := PackedVector2Array()
		for k in range(0, tr.n, 4):
			pts.append(tr.center[k] * sc + off)
		pts.append(pts[0])
		draw_polyline(pts, Color(1, 1, 1, 0.8), 3.0)
		for spl in tr.splits:
			var sp_pts := PackedVector2Array()
			var L: int = spl["lane"]
			for m in range(0, posmod(spl["end"] - spl["start"], tr.n) + 1, 4):
				sp_pts.append((tr.lanes[L][posmod(spl["start"] + m, tr.n)] as Vector2) * sc + off)
			if sp_pts.size() > 1:
				draw_polyline(sp_pts, Color(1, 0.85, 0.3, 0.9), 2.0)
		for c in race.cars:
			var p: Vector2 = tr.pos_at(c.lane, c.idx) * sc + off
			draw_circle(p, 7.0 if c.is_player else 5.0, c.color)
			if c.is_player:
				draw_arc(p, 8.0, 0, TAU, 16, Color.WHITE, 2.0)




## Rumore del motore della propria macchina (sale con la velocità, urla con la SPINTA) e stridio dei freni.
func _update_sound() -> void:
	if sfx == null or player == null:
		return
	var running: bool = player.state == RaceCar.State.RUN or player.state == RaceCar.State.FINISHED
	sfx.motor_speed = clampf(player.v / maxf(player.vmax * 1.17, 1.0), 0.0, 1.0) if running else 0.0
	sfx.motor_boost = 1.0 if (player.boosting and phase == 1) else 0.0
	sfx.brake = 1.0 if (player.braking and player.v > 40.0 and player.state == RaceCar.State.RUN) else 0.0
	sfx.motor_rough = 0.6 if player.state == RaceCar.State.BROKEN else 0.0


## Gli avversari sono un po' più forti dei loro pezzi: qualche punto in più di velocità, spunto, tenuta e stabilità.
func _stronger(info: Dictionary) -> Dictionary:
	var out := info.duplicate(true)
	var st: Dictionary = out["stats"]
	for k in ["top", "accel", "grip", "stab", "react"]:
		st[k] = minf(100.0, float(st.get(k, 50.0)) + BOT_BONUS)
	return out
