extends Node2D
## Gara: 3 giri contro 3 bot. Comandi touch multipli e tastiera.

const Track = preload("res://scripts/track.gd")
const Skills = preload("res://scripts/skills.gd")
const SkillPicker = preload("res://scripts/skill_picker.gd")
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
const BOT_BONUS := 10.0   # punti in più alle statistiche degli avversari (Torneo senza grado)
const Hud = preload("res://scripts/race_hud.gd")
const UI = preload("res://scripts/ui_kit.gd")
const Overlay = preload("res://scripts/tutorial_overlay.gd")

const LAPS := 3
const REWARDS := [150, 75, 40, 0]   # crediti: si guadagnano vincendo (nel torneo si vincono trofei)

var track: Track
var cars: Array = []
var player: RaceCar
var view: View3D
var builds: Array = []
var t := 0.0
var phase := 0   # 0 conto alla rovescia, 1 gara, 2 finita
var countdown := 4.6          # semafori: si accendono 5 luci, poi si spengono ed è il VIA
var lights_out := 0.0         # quanto resta acceso il verde dopo il via
var finish_order: Array = []
var end_timer := -1.0
var autoplay := false
var msg_timer := 0.0
var track_def: Dictionary = {}
var music: Node
var risk_s := 0.0
var fake_risk := -1.0  # solo per le foto di prova: -- --fake-risk=0.9
var mode_msg := ""
var xp_info := {}            # esperienza guadagnata (per la schermata finale)
var records: Array = []      # record battuti in questa gara ("race", "lap")
var laps := LAPS
var tut_hold := false        # pista di prova: il via aspetta la spiegazione dei comandi
const TUT_GIFT := 250        # crediti regalati alla fine della pista di prova

# effetti a schermo: bordo giallo/rosso di pericolo e linee di velocità
var fx_rect: ColorRect
var warn_label: Label
var heat_label: Label
var track_label: Label

# HUD
var hud: CanvasLayer
var lap_box: Hud.LapBox
var dash: Hud.Dash
var top_kmh := 20.0        # velocità massima vera della macchina (come sul rullo)
var lap_seen := 0
var _lit_shown := 0
var lap_t0 := 0.0
var msg_label: Label
var minimap: Hud.Minimap
var btn_boost: Hud.HudButton
var btn_brake: Hud.HudButton
var btn_special: Hud.HudButton
var sign_label: Label
var wind_gauge: Hud.WindGauge
var _snd_air := false
var _snd_walls := 0
var _snd_state := 0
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
	if OS.get_cmdline_user_args().has("--tutorial"):     # prove
		Game.mode = "tutorial"
	if Game.mode == "tutorial":
		# pista di prova: la più facile, 2 giri, avversari tranquilli
		tid = "prato"
		laps = 2
		Game.mode_data = {"bot_bonus": -18.0}
	if tid == "":
		tid = Tracks.pick(Game.track_choice)
	Game.race_track = tid
	track_def = Tracks.get_track(tid)
	track = Track.new()
	track.build(track_def)
	# varchi nel muro: pochi e in posti diversi a ogni gara (-- --seed=N per le prove)
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seed="):
			rng.seed = int(a.substr(7))
	track.make_gaps(rng, 2 + rng.randi() % 2)
	add_child(track)
	_spawn_cars()
	# solo per le prove: -- --skill=ID dà a tutti quella mossa al livello 5, già carica
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--skill="):
			for c in cars:
				c.set_skill(a.substr(8), 5)
				c.gauge = 1.0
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
	view.set_weather(track_def.get("weather", {}))
	if not autoplay:
		music = Music.new()
		add_child(music)
		music.play_music()
	_build_hud()
	get_viewport().size_changed.connect(_layout_hud)
	_layout_hud()
	if Game.mode == "tutorial" and not autoplay:
		_start_tutorial()
	elif not autoplay or OS.get_cmdline_user_args().has("--pick"):
		_open_picker()


## Prima del via si sceglie la mossa (e la si migliora con i crediti): il semaforo aspetta.
func _open_picker() -> void:
	tut_hold = true
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	var pk := SkillPicker.new()
	layer.add_child(pk)
	pk.tree_exited.connect(layer.queue_free)
	pk.done.connect(func(id: String) -> void:
		player.set_skill(id, Skills.lv(id))
		btn_special.kind = id
		btn_special.col = player.special_color()
		tut_hold = false)


var _player_stats := {}


func _spawn_cars() -> void:
	# griglia dietro il portale di partenza: si parte dal giro -1 e il traguardo porta al giro 0
	var grid := [[1, -7.0, -1], [0, -7.0, -1], [2, -7.0, -1], [1, -16.0, -1]]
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
			info["skill"] = Skills.selected()
			info["skill_lv"] = Skills.lv(Skills.selected())
			player = c
			top_kmh = float(info["v_top"]) * 3.6
			_player_stats = info["stats"]
		else:
			b = {"mounts": e["mounts"], "wires": []}
			info = BL.compute(b, bot_circuit)
			info = _stronger(info, k - 1)
			c.car_name = e["name"]
			var opp: Array = Game.mode_data.get("opponents", []) if Game.mode == "ranked" else []
			if k - 1 < opp.size():
				c.car_name = str(opp[k - 1])
			c.color = Color.html(e["color"])
			c.personality = e["personality"]
			c.use_brain = true
			info["skill"] = _bot_skill(k - 1, e)
			info["skill_lv"] = _bot_skill_lv()
		c.setup(track, BL.race_visual(b), info)
		c.weather = track_def.get("weather", {})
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
		if tut_hold:
			msg_label.text = ""
			_update_view(delta)
			return
		countdown -= delta
		# una colonna rossa ogni 0,7 s, poi una breve attesa, poi luci verdi: VIA!
		var lit := clampi(int((4.6 - countdown - 0.3) / 0.7) + 1, 0, 5) if countdown < 4.3 else 0
		view.set_start_lights(lit, false)
		msg_label.text = ""
		if lit > _lit_shown:
			sfx.play("blip", 0.75)
		_lit_shown = lit
		if countdown <= 0.0:
			phase = 1
			view.set_start_lights(0, true)
			lights_out = 1.2
			sfx.play("blip", 1.5)
			var go := GoBurst.new()
			go.set_anchors_preset(Control.PRESET_FULL_RECT)
			hud.add_child(go)
		_update_view(delta)
		return

	t += delta
	if lights_out > 0.0:
		lights_out -= delta
		if lights_out <= 0.0:
			view.set_start_lights(0, false)
	if not player.use_brain:
		player.push_input(t, Input.is_action_pressed("boost"), Input.is_action_pressed("brake"))
		if Input.is_action_just_pressed("lane_left"):
			player.request_lane(-1)
		if Input.is_action_just_pressed("lane_right"):
			player.request_lane(1)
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
		if c.state != RaceCar.State.FINISHED and c.state != RaceCar.State.BROKEN and c.lap >= laps:
			c.state = RaceCar.State.FINISHED
			c.finish_time = t
			finish_order.append(c)
			if c == player:
				_show_msg("TRAGUARDO! %d°" % finish_order.size(), 3.0)
				end_timer = 9.0
	_collisions()
	if autoplay and OS.get_cmdline_user_args().has("--debug-race") and int(t * 60.0) % 300 == 0:
		for c in cars:
			print("t=%.0f %s giro %d idx %.0f v %.0f stato %d uscite %d batt %.2f wob %.2f mossa %s %.2f %s" % [t, c.car_name, c.lap, c.idx, c.v, c.state, c.out_count, c.battery, c.wobble, c.skill, c.gauge, c.last_msg])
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
	for b in [btn_boost, btn_brake, btn_special]:
		if Rect2(b.position - b.size * 0.5, b.size).grow(12).has_point(p):
			return true
	return (hud.get_node("QuitButton") as Control).get_global_rect().grow(8).has_point(p)


## Scritta che salta fuori e sparisce (mossa, scorrimento del dito).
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
	if player.lap > lap_seen:
		if player.lap >= 1 and phase == 1:
			lap_box.last = t - lap_t0
			lap_box.best = lap_box.last if lap_box.best < 0.0 else minf(lap_box.best, lap_box.last)
		lap_t0 = t
		lap_seen = player.lap
	lap_box.place = rank.find(player) + 1
	lap_box.total = cars.size()
	lap_box.lap = clampi(player.lap, 0, laps)
	lap_box.part = clampf(player.idx / track.n, 0.0, 1.0)
	lap_box.time = t
	lap_box.queue_redraw()
	dash.kmh = player.v / maxf(player.vmax, 1.0) * top_kmh
	dash.battery = player.battery
	dash.turbo = player.boosting
	# rischio di uscita: barra, bordo dello schermo giallo/rosso e avviso
	var rk: float = player.risk() if fake_risk < 0.0 else fake_risk
	risk_s = maxf(rk, lerpf(risk_s, rk, 1.0 - exp(-8.0 * _delta)))
	dash.risk = risk_s
	dash.queue_redraw()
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
	track_label.modulate.a = 0.0   # niente nome della pista sopra la partenza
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
	var full: bool = player.special_ready()
	if player.skill == "partenza":
		btn_special.ring = clampf(player.start_ready_t / 3.5, 0.0, 1.0)
		btn_special.text = "VIA!" if full else ""
	else:
		btn_special.ring = player.gauge
		btn_special.text = Skills.name_of(player.skill).to_upper() if full else "%d%%" % int(player.gauge * 100.0)
	btn_special.off = not full
	btn_special.ready_glow = full and player.state == RaceCar.State.RUN
	btn_boost.off = player.battery <= 0.02
	_update_pops(_delta)
	minimap.refresh()


## Cosa c'è davanti al giocatore, scritto in modo semplice.
func _sign_text() -> String:
	if phase == 0:
		return "TIENI PREMUTO TURBO PER ANDARE  ·  SCORRI IL DITO ◄ ► PER CAMBIARE CORSIA"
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
	# salti: in volo, pista in alto, rampa in arrivo
	var deck_near := false
	for k in range(0, 90, 6):
		if track.deck[posmod(i + k, track.n)] == 1:
			deck_near = true
	if player.airborne:
		if deck_near and not player.on_high and player.air_vz > -60.0:
			return "TIENI PREMUTO TURBO PER SALIRE SULLA PISTA IN ALTO!"
		if absf(player.wind_accel()) > 40.0:
			return "IN VOLO: SCORRI IL DITO %s CONTRO IL VENTO" % ("◄" if player.wind_accel() > 0.0 else "►")
		return "IN VOLO!"
	if player.on_high:
		return "PISTA IN ALTO: FRECCE TURBO E NIENTE MURI TRA LE CORSIE"
	for kc in track.kicks:
		var dk := posmod(int(kc["start"]) - i, track.n)
		if dk < look + 20:
			for k in range(0, 160, 6):
				if track.deck[posmod(int(kc["lip"]) + k, track.n)] == 1:
					return "RAMPA: VAI FORTE E TIENI TURBO IN VOLO PER LA PISTA IN ALTO"
			return "RAMPA: SE VAI FORTE SI VOLA"
	# varco nel muro accanto alla corsia del giocatore
	for dir in [-1, 1]:
		var g := track.gap_near(i, player.lane_int(), dir)
		if not g.is_empty():
			var side := "DESTRA" if dir > 0 else "SINISTRA"
			if int(g["into"]) < 0:
				return "VARCO A %s: ASPETTA IL VERDE E BIANCO" % side
			if int(g["into"]) + 26 <= Track.GAP_LEN + 2:
				return "VARCO A %s: ADESSO!" % side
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


func _do_special() -> void:
	if player.use_special(cars):
		var nm := Skills.name_of(player.skill).to_upper()
		var hint := ""
		if player.skill == "varco":
			hint = "\nScorri il dito: passi nel buco nero"
		elif player.skill == "ali":
			hint = "\nPronte per il prossimo salto"
		_show_msg(nm + "!" + hint, 1.6)
		_pop(nm + "!", Vector2(get_viewport().get_visible_rect().size.x * 0.5, 230), player.special_color(), 1.6)
		if sfx:
			sfx.play("cheer", 1.2)
	elif player.state == RaceCar.State.RUN:
		var why := "La mossa non è ancora carica:\nsi riempie da sola mentre corri"
		if player.skill == "partenza":
			why = "Partenza lampo: si usa subito dopo il via\no dopo un'uscita di pista"
		elif player.last_msg.begins_with("Nessuno"):
			why = player.last_msg
		_show_msg(why, 1.4)
		if sfx:
			sfx.play("bad")


## Le macchine non si possono sovrapporre: chi tampona rallenta, chi cambia corsia addosso a un'altra torna indietro.
## All'incrocio a raso due macchine che arrivano insieme si scontrano.
func _collisions() -> void:
	var n := track.n
	for a in cars.size():
		var ca = cars[a]
		if ca.state == RaceCar.State.OUT or ca.hop > 0.0 or ca.sw_h >= 8.0 or ca.ghost_t > 0.0 or ca.airborne:
			continue
		for b in range(a + 1, cars.size()):
			var cb = cars[b]
			if cb.state == RaceCar.State.OUT or cb.hop > 0.0 or cb.sw_h >= 8.0 or cb.ghost_t > 0.0 or cb.airborne or cb.on_high != ca.on_high:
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
					# chi pesa di più spinge di più e rallenta di meno
					var share: float = back.mass / maxf(back.mass + front.mass, 1.0)
					front.v += dv * 0.7 * share
					back.v -= dv * 1.4 * (1.0 - share)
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
	var reward: int = 0 if Game.mode == "ranked" else REWARDS[place]
	if Game.mode == "tutorial":
		reward = TUT_GIFT
		if Game.tut_step == "race":
			Game.tut_step = "menu"
	if not autoplay:
		var race_mode := Game.mode
		Game.add_credits(reward)
		mode_msg = Modes.record(rank.map(func(c): return c.car_name), place + 1)
		if Game.mode == "event":
			mode_msg = load("res://scripts/events.gd").record(place + 1)
		var full: bool = player.finish_time > 0.0 and Game.mode != "tutorial"
		records = Game.record_times(Game.race_track, player.finish_time if full else -1.0, lap_box.best)
		xp_info = Game.record_race(place + 1, race_mode)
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
	fx_rect = ColorRect.new()
	fx_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fm := ShaderMaterial.new()
	fm.shader = _fx_shader()
	fx_rect.material = fm
	hud.add_child(fx_rect)
	lap_box = Hud.LapBox.new()
	lap_box.size = Vector2(250, 140)
	lap_box.laps = laps
	dash = Hud.Dash.new()
	dash.size = Vector2(460, 148)
	dash.kmh_max = ceilf(top_kmh * 1.45 / 5.0) * 5.0
	for c in [lap_box, dash]:
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hud.add_child(c)
	msg_label = _label(64)
	msg_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	msg_label.add_theme_color_override("font_color", Color("ffd23f"))

	heat_label = _label(16)
	heat_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	warn_label = _label(40)
	warn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	track_label = _label(34)
	track_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	track_label.text = track_def.get("name", "")
	track_label.add_theme_color_override("font_color", Color("9fe3ff"))
	minimap = Hud.Minimap.new()
	minimap.size = Vector2(270, 190)
	hud.add_child(minimap)
	minimap.setup(self, Tracks.theme_of(track_def))

	btn_brake = _hud_button("FRENO", "freno", "brake", 150, Color("ff4a3d"))
	btn_boost = _hud_button("TURBO", "turbo", "boost", 160, Color("2fd36b"))
	btn_special = _hud_button("", player.skill, "special", 122, player.special_color())
	var w: Dictionary = track_def.get("weather", {})
	var strength: float = float(w.get("wind", 0.0)) + float(w.get("gust", 0.0))
	wind_gauge = Hud.WindGauge.new()
	wind_gauge.title = str(w.get("name", "NIENTE VENTO"))
	wind_gauge.dir = 1.0 if int(w.get("dir", 1)) > 0 else -1.0
	wind_gauge.level = 0 if strength <= 0.0 else (1 if strength < 150.0 else (2 if strength < 280.0 else 3))
	wind_gauge.source = func() -> float: return player.wind_accel()
	hud.add_child(wind_gauge)
	sign_label = _label(21)
	sign_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sign_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	sign_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sfx = Sfx.new()
	add_child(sfx)
	sfx.start_motor()

	var quit := UI.IconButton.new("home", 54)
	quit.tooltip_text = "Esci al menu principale"
	quit.name = "QuitButton"
	quit.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))
	hud.add_child(quit)


func _hud_button(text: String, kind: String, action: String, d: float, col: Color) -> Hud.HudButton:
	var b := Hud.HudButton.new()
	b.setup(text, kind, action, d, col)
	hud.add_child(b)
	return b


func _layout_hud() -> void:
	var vs := get_viewport().get_visible_rect().size
	lap_box.position = Vector2(14, 12)
	dash.position = Vector2((vs.x - dash.size.x) * 0.5, 2)
	msg_label.position = Vector2(0, vs.y * 0.28)
	msg_label.size = Vector2(vs.x, 160)
	warn_label.position = Vector2(0, 176)
	heat_label.position = Vector2(vs.x * 0.5 - 124, 150)
	heat_label.size = Vector2(248, 24)
	warn_label.size = Vector2(vs.x, 50)
	track_label.position = Vector2(0, vs.y * 0.28 - 50)
	track_label.size = Vector2(vs.x, 50)
	fx_rect.position = Vector2.ZERO
	fx_rect.size = vs
	(fx_rect.material as ShaderMaterial).set_shader_parameter("aspect", vs.x / maxf(vs.y, 1.0))
	minimap.position = Vector2(vs.x - minimap.size.x - 14, 12)
	hud.get_node("QuitButton").position = Vector2(14, 162)
	btn_brake.position = Vector2(104, vs.y - 100)
	btn_boost.position = Vector2(vs.x - 108, vs.y - 104)
	btn_special.position = Vector2(vs.x - 264, vs.y - 82)
	wind_gauge.position = Vector2(14, 222)
	sign_label.position = Vector2(330, vs.y - 96)   # tra i pulsanti, senza coprirli
	sign_label.size = Vector2(vs.x - 660, 84)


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
	if not xp_info.is_empty():
		var xb := XpLine.new()
		xb.info = xp_info
		xb.custom_minimum_size = Vector2(560, 52)
		v.add_child(xb)
	var rw := Label.new()
	rw.text = ("Regalo di Mastro Volt: +%d crediti per il tuo garage!" % reward) if Game.mode == "tutorial" else ("+%d crediti  (totale %d)" % [reward, Game.credits]) if reward > 0 else ("Nel torneo si vincono trofei" if Game.mode == "ranked" else "Vinci o sali sul podio per guadagnare crediti")

	rw.add_theme_color_override("font_color", Color("6ee07a"))
	rw.add_theme_font_size_override("font_size", 26 if reward > 0 else 18)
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
	if not records.is_empty():
		var rec := Label.new()
		var parts := []
		if records.has("race"):
			parts.append("gara %s" % fmt_time(player.finish_time))
		if records.has("lap"):
			parts.append("giro %s" % fmt_time(lap_box.best))
		rec.text = "NUOVO RECORD SU %s!  %s" % [str(track_def.get("name", "")).to_upper(), "  ·  ".join(parts)]
		rec.add_theme_font_size_override("font_size", 22)
		rec.add_theme_color_override("font_color", Color("ff9f43"))
		rec.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(rec)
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
		"ranked":
			choices = [["GARAGE", "res://scenes/garage.tscn"], ["MENU", "res://scenes/main_menu.tscn"], ["TORNEO ►", "res://scenes/cup.tscn"]]
		"event":
			choices = [["GARAGE", "res://scenes/garage.tscn"], ["EVENTI", "res://scenes/events.tscn"], ["RIGIOCA", "res://scenes/race.tscn"]]
		"tutorial":
			choices = [["RIPROVA", "res://scenes/race.tscn"], ["CONTINUA ►", "res://scenes/main_menu.tscn"]]
			if Game.tut_step == "menu":
				choices = [["CONTINUA ►", "res://scenes/main_menu.tscn"]]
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
	for b in [btn_boost, btn_brake, btn_special]:
		b.visible = false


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


## Rumore del motore della propria macchina (sale con la velocità, urla col TURBO) e stridio dei freni.
func _update_sound() -> void:
	if sfx == null or player == null:
		return
	var running: bool = player.state == RaceCar.State.RUN or player.state == RaceCar.State.FINISHED
	sfx.motor_speed = clampf(player.v / maxf(player.vmax * 1.17, 1.0), 0.0, 1.0) if running else 0.0
	sfx.motor_boost = 1.0 if (player.boosting and phase == 1) else 0.0
	sfx.brake = 1.0 if (player.braking and player.v > 40.0 and player.state == RaceCar.State.RUN) else 0.0
	sfx.motor_rough = 0.6 if player.state == RaceCar.State.BROKEN else 0.0
	sfx.motor_load = clampf(player.accel_now / 400.0, 0.0, 1.0)
	sfx.air = 1.0 if player.airborne else 0.0
	var sf: int = track.surf_at(player.lane, floori(player.idx))
	sfx.surface = 1 if sf == Track.Surf.SAND else (2 if sf == Track.Surf.ICE else 0)
	var near := 0.0
	for c in cars:
		if c == player or c.state != RaceCar.State.RUN:
			continue
		var gap: float = absf(fposmod(c.progress() - player.progress() + track.n * 0.5, track.n) - track.n * 0.5)
		near = maxf(near, clampf(1.0 - gap / 45.0, 0.0, 1.0))
	sfx.others = near
	var from_start := minf(fposmod(player.idx, track.n), track.n - fposmod(player.idx, track.n))
	sfx.crowd = clampf(1.0 - from_start / 160.0, 0.0, 1.0) * 0.6 if phase >= 1 else 0.3
	# botte, decolli, atterraggi e schianti
	if player.airborne and not _snd_air:
		sfx.play("whoosh", 1.0)
	elif not player.airborne and _snd_air and player.state == RaceCar.State.RUN:
		sfx.play("thud", 1.0)
	_snd_air = player.airborne
	var walls := int(player.events.get("wall", 0)) + int(player.events.get("crash", 0))
	if walls > _snd_walls:
		sfx.play("hit", randf_range(0.9, 1.1))
	_snd_walls = walls
	if player.state == RaceCar.State.OUT and _snd_state != RaceCar.State.OUT:
		sfx.play("crash", 1.0)
	_snd_state = player.state


## Avversari su misura: le loro statistiche si avvicinano a quelle della tua macchina
## (tengono un po' del loro carattere), poi ricevono un margine che cresce col tuo livello,
## col capitolo della Storia o col grado del Torneo. Uno dei tre è un po' più debole e uno un po' più forte.
## Mossa degli avversari: secondo il carattere (e un po' di varietà tra un bot e l'altro).
func _bot_skill(bot_i: int, e: Dictionary) -> String:
	if e.has("skill"):
		return str(e["skill"])
	var by := {"aggressivo": ["onda", "razzo", "argano"], "prudente": ["ricarica", "fantasma", "ali"], "tecnico": ["artiglio", "corto", "varco"]}
	var opts: Array = by.get(str(e.get("personality", "tecnico")), ["razzo"])
	return str(opts[(bot_i + int(Game.story_done)) % opts.size()])


## Livello delle mosse degli avversari: sale con la Storia e il tuo livello.
func _bot_skill_lv() -> int:
	if Game.mode == "tutorial":
		return 1
	return clampi(1 + int(Game.story_done) / 2 + Game.level_num() / 12, 1, Skills.MAX_LV)


func _stronger(info: Dictionary, bot_i: int) -> Dictionary:
	var out := info.duplicate(true)
	var st: Dictionary = out["stats"]
	var lv := Game.level_num()
	var edge := 0.0
	var follow := 0.75          # quanto copiano la tua macchina (0 = pezzi loro, 1 = uguali alla tua)
	match Game.mode:
		"tutorial":
			edge = float(Game.mode_data.get("bot_bonus", -18.0))
			follow = 0.9
		"ranked":
			edge = float(Game.mode_data.get("bot_bonus", BOT_BONUS)) - 4.0
		"story":
			edge = -7.0 + 3.0 * int(Game.mode_data.get("chapter", 0))
		_:
			edge = -3.0
	if Game.mode != "tutorial":
		edge += clampf((lv - 1) * 0.6, 0.0, 9.0)
	edge += [-4.0, 0.0, 3.0][clampi(bot_i, 0, 2)]
	for k in ["top", "accel", "grip", "stab", "react", "brake"]:
		var mine := float(_player_stats.get(k, st.get(k, 50.0)))
		var theirs := float(st.get(k, 50.0))
		st[k] = clampf(lerpf(theirs, mine, follow) + edge, 5.0, 100.0)
	# la batteria non deve lasciarli a piedi: almeno quanto la tua
	st["autonomy"] = maxf(float(st.get("autonomy", 50.0)), float(_player_stats.get("autonomy", 50.0)))
	return out


## Barra dell'esperienza nella schermata finale: si riempie e annuncia il nuovo livello.
class XpLine extends Control:
	const Profile = preload("res://scripts/profile.gd")
	var info := {}
	var t := 0.0

	func _process(delta: float) -> void:
		t += delta
		queue_redraw()

	func _draw() -> void:
		var font := get_theme_default_font()
		var gain := int(info.get("xp", 0))
		var lv := int(info.get("level", 1))
		var up := lv > int(info.get("level_before", lv))
		var pr: Array = Profile.progress(Game.xp)
		var k := clampf((t - 0.3) / 1.0, 0.0, 1.0)
		var e := 1.0 - pow(1.0 - k, 3.0)
		# prima del guadagno la barra era più indietro (se non si è saliti di livello)
		var from := 0.0 if up else float(int(pr[0]) - gain) / float(pr[1])
		var to := float(pr[0]) / float(pr[1])
		var f := lerpf(from, to, e)
		draw_string(font, Vector2(0, 20), "LIV. %d" % lv, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color("9fe3ff"))
		var r := Rect2(Vector2(80, 6), Vector2(size.x - 200, 18))
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color(0, 0, 0, 0.45)
		bg.set_corner_radius_all(9)
		draw_style_box(bg, r)
		if f > 0.0:
			var fg := StyleBoxFlat.new()
			fg.bg_color = Color("3aa0ff")
			fg.set_corner_radius_all(9)
			draw_style_box(fg, Rect2(r.position, Vector2(maxf(r.size.x * f, 18.0), r.size.y)))
		draw_string(font, Vector2(r.end.x + 12, 21), "+%d XP" % gain, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color("6ee07a"))
		if up and k >= 1.0:
			var a := clampf((t - 1.3) * 3.0, 0.0, 1.0)
			var txt := "LIVELLO %d!" % lv
			for u in Profile.UNLOCKS:
				if int(u["level"]) == lv:
					txt += "  Sbloccato: " + str(u["what"])
			draw_string(font, Vector2(80, 48), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 19, Color(1.0, 0.82, 0.25, a))


# ---------------------------------------------------------------- pista di prova (tutorial)

func _start_tutorial() -> void:
	tut_hold = true
	var ov := Overlay.new()
	add_child(ov)
	var btn := func(b) -> Callable:
		return func() -> Rect2: return Rect2(b.position - b.size * 0.5, b.size).grow(6)
	var ctl := func(c: Control) -> Callable:
		return func() -> Rect2: return c.get_global_rect().grow(4)
	var mid := func() -> Rect2:
		var vs := get_viewport().get_visible_rect().size
		return Rect2(vs.x * 0.3, vs.y * 0.36, vs.x * 0.4, vs.y * 0.3)
	ov.run([
		{"text": "Benvenuto sulla pista di prova! Qui nessuno ti giudica: proviamo insieme i comandi, poi si corre per davvero. Sono solo 2 giri.", "mood": "happy", "count": "1/8"},
		{"text": "[b]TURBO[/b]: tienilo premuto per accelerare. Se lo lasci, la macchina rallenta fino alla velocità di crociera. (Tastiera: D o freccia destra)", "mood": "point", "hole": btn.call(btn_boost), "count": "2/8"},
		{"text": "[b]FRENO[/b]: rallenta prima delle curve strette, dei ponti e dei giri della morte. Se arrivi troppo forte voli fuori pista! (A o freccia sinistra)", "mood": "warn", "hole": btn.call(btn_brake), "count": "3/8"},
		{"text": "[b]Cambio corsia[/b]: fai scorrere il dito a destra o a sinistra nelle zone di cambio e nei varchi del muro, quelli a strisce verdi e bianche. (Q ed E)", "mood": "point", "hole": mid, "count": "4/8"},
		{"text": "La [b]mossa speciale[/b] dipende dallo stile della tua macchina: si carica da sola mentre corri e quando il pulsante si accende è pronta. Usala nel momento giusto! (Invio)", "mood": "point", "hole": btn.call(btn_special), "count": "5/8"},
		{"text": "Il cruscotto: la velocità in km/h, il turbo e la batteria. Se la batteria finisce, la macchina si ferma!", "mood": "think", "hole": ctl.call(dash), "count": "6/8"},
		{"text": "Qui vedi il giro e la tua posizione. A destra la mappa: avversari, bivi e smistatori.", "mood": "point", "hole": ctl.call(lap_box), "count": "7/8"},
		{"text": "Tutto chiaro? Al via tieni premuto TURBO e frena prima delle curve. Forza, {name}!", "mood": "happy", "button": "VIA! ►", "count": "8/8"},
	])
	ov.finished.connect(func():
		tut_hold = false
		ov.queue_free())
	ov.skipped.connect(func():
		Game.tut_step = "done"
		Game.save_game()
		tut_hold = false
		ov.queue_free())


## 72.53 -> "1:12.53"
static func fmt_time(sec: float) -> String:
	if sec <= 0.0:
		return "--"
	return "%d:%05.2f" % [int(sec) / 60, fmod(sec, 60.0)]



## Scritta GO! del via: entra di colpo da grande con un rimbalzo, onda d'urto, linee di velocità
## e scintille, trema un attimo, poi vola verso lo schermo e sparisce. Si toglie da sola.
class GoBurst extends Control:
	const DUR := 1.5
	var t := 0.0
	var rays: Array = []
	var sparks: Array = []

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		for i in 28:
			rays.append([rng.randf() * TAU, rng.randf_range(0.6, 1.2), rng.randf_range(2.0, 5.0)])
		for i in 26:
			var a := rng.randf() * TAU
			sparks.append([Vector2.from_angle(a) * rng.randf_range(260.0, 620.0), rng.randf_range(3.0, 7.0),
				Color("ffd23f") if i % 3 else Color("ffffff")])

	func _process(delta: float) -> void:
		t += delta
		if t >= DUR:
			queue_free()
			return
		queue_redraw()

	static func _back_out(x: float) -> float:
		var c1 := 2.2
		var c3 := c1 + 1.0
		return 1.0 + c3 * pow(x - 1.0, 3.0) + c1 * pow(x - 1.0, 2.0)

	func _draw() -> void:
		var c := Vector2(size.x * 0.5, size.y * 0.42)
		var u := t / DUR
		# lampo bianco iniziale
		if t < 0.12:
			draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, 0.35 * (1.0 - t / 0.12)))
		# linee di velocità che partono dal centro
		if t < 0.7:
			var k := t / 0.7
			for r in rays:
				var d := Vector2.from_angle(r[0])
				var r0: float = 120.0 + k * 700.0 * float(r[1])
				var r1: float = r0 + 140.0 * float(r[1]) * (1.0 - k)
				draw_line(c + d * r0, c + d * r1, Color(1, 0.95, 0.75, 0.7 * (1.0 - k)), r[2])
		# onde d'urto
		for w in 2:
			var tw := t - w * 0.12
			if tw > 0.0 and tw < 0.6:
				var k := tw / 0.6
				draw_arc(c, 60.0 + k * 520.0, 0, TAU, 64, Color(1.0, 0.82, 0.25, 0.8 * (1.0 - k)), 14.0 * (1.0 - k) + 2.0, true)
		# scintille
		if t < 1.0:
			var k := t / 1.0
			var e := 1.0 - pow(1.0 - k, 2.0)
			for sp in sparks:
				var pos: Vector2 = c + (sp[0] as Vector2) * e + Vector2(0, 160.0 * k * k)
				draw_circle(pos, sp[1] * (1.0 - k), Color(sp[2], 1.0 - k))
		# scritta: entra con un rimbalzo, trema, poi vola verso lo schermo
		var sc := 1.0
		var a := 1.0
		var rot := 0.0
		if t < 0.32:
			var k := t / 0.32
			sc = 3.2 - (3.2 - 1.0) * _back_out(k)
			rot = deg_to_rad(-10.0) * (1.0 - k)
			a = clampf(k * 3.0, 0.0, 1.0)
		elif t > 1.0:
			var k := (t - 1.0) / (DUR - 1.0)
			sc = 1.0 + k * k * 2.4
			a = 1.0 - k
		var shake := Vector2.ZERO
		if t > 0.32 and t < 0.55:
			var f := (0.55 - t) / 0.23
			shake = Vector2(sin(t * 90.0), cos(t * 70.0)) * 7.0 * f
		# respiro mentre resta in scena
		if t >= 0.32 and t <= 1.0:
			sc *= 1.0 + 0.04 * sin((t - 0.32) * 14.0)
		var font := ThemeDB.fallback_font
		var fs := 170
		var txt := "GO!"
		var tw2 := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var base := Vector2(-tw2 * 0.5, fs * 0.36)
		# corsivo da gara: un po' inclinato in avanti
		draw_set_transform_matrix(Transform2D(rot, Vector2(sc, sc), -0.22, c + shake))
		# alone
		if t < 1.0:
			draw_circle(Vector2(0, -fs * 0.05), tw2 * 0.62, Color(1.0, 0.55, 0.1, 0.18 * a))
		# mentre vola via resta solo la scritta, sempre più trasparente
		if t > 1.0:
			a *= a
		# ombra in profondità (strati)
		for i in range(6, 0, -1):
			draw_string(font, base + Vector2(i * 1.6, i * 2.2), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.55, 0.12, 0.0, a))
		draw_string_outline(font, base, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 22, Color(0.08, 0.04, 0.02, a))
		# riempimento: arancione sotto, giallo sopra, riflesso bianco in cima
		draw_string(font, base, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1.0, 0.55, 0.08, a))
		draw_string(font, base + Vector2(0, -6), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1.0, 0.84, 0.2, a))
		draw_string_outline(font, base + Vector2(0, -6), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(1, 1, 1, 0.55 * a))
		# lampo che attraversa la scritta
		if t > 0.3 and t < 0.75:
			var k := (t - 0.3) / 0.45
			var x := lerpf(-tw2 * 0.7, tw2 * 0.7, k)
			draw_colored_polygon(PackedVector2Array([Vector2(x - 30, -fs * 0.7), Vector2(x + 10, -fs * 0.7), Vector2(x - 10, fs * 0.35), Vector2(x - 50, fs * 0.35)]), Color(1, 1, 1, 0.45 * a * sin(k * PI)))
		draw_set_transform_matrix(Transform2D.IDENTITY)
