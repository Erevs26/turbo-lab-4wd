extends Node2D
## Una macchina in gara: fisica semplificata, comandi con ritardo, cervello dei bot.

const Track = preload("res://scripts/track.gd")

enum State { RUN, OUT, FINISHED, BROKEN }

const BRAKE_DECEL := 750.0
const COAST_DECEL := 220.0

var track: Track
var car_name := ""
var color := Color.WHITE
var is_player := false
var use_brain := false
var personality := "tecnico"
var stats := {}
var style := "freccia"
var eq := {}

# Parametri ricavati dalle statistiche
var vmax := 400.0
var acc := 300.0
var grip_k := 800.0
var stab_v := 400.0
var capacity := 40.0
var draw_mult := 1.0
var delay := 0.25
var out_penalty := 1.6
var wheel_scale := 1.0
var wing := "a_none"

# Stato
var state := State.RUN
var lane := 1.0
var lane_target := 1
var lane_from := 1.0
var lane_change_start := -1.0
var lane_req := 0
var idx := 0.0
var lap := 0
var v := 0.0
var battery := 1.0
var slip := 0.0
var airborne := false
var gauge := 0.0
var special_t := 0.0
var out_timer := 0.0
var out_total := 1.0
var out_dir := Vector2.ZERO
var out_from := Vector2.ZERO
var out_count := 0
var finish_time := -1.0
var last_msg := ""
var cheer_cd := 0.0
var boosting := false     # per la grafica: turbo acceso
var braking := false      # per la grafica: luci di stop
var accel_now := 0.0      # accelerazione dell'ultimo passo (px/s²), per l'assetto

# Guasti ed effetti elettrici (dai consigli del meccanico)
var fx: Dictionary = {}
var heat := 0.0          # temperatura della scheda motore, 1 = protezione
var heat_cut := false
var motor_wear := 0.0
var esc_wear := 0.0
var glitch_t := 0.0
var glitch_cd := 6.0
var alert := ""          # messaggio da mostrare subito (guasti)
var events := {}         # cosa è successo, per il commento del meccanico

var history: Array = []
var brain_boost := false
var brain_brake := false
var brain_lane_done := -1
var jitter := 0.0
var jitter_t := 0.0


func setup(p_track: Track, p_eq: Dictionary, info: Dictionary) -> void:
	track = p_track
	eq = p_eq
	stats = info["stats"]
	style = info["style"]
	draw_mult = info["draw"]
	vmax = 250.0 + 4.0 * stats["top"]
	acc = 170.0 + 4.5 * stats["accel"]
	grip_k = 520.0 + 8.5 * stats["grip"]
	stab_v = 300.0 + 3.8 * stats["stab"]
	# una carica dura una gara intera; le batterie migliori arrivano con più margine
	capacity = 55.0 + 1.1 * stats["autonomy"]
	delay = 0.42 - 0.0034 * stats["react"]
	fx = info.get("effects", {})
	if float(fx.get("chip_glitch", 0.0)) > 0.0:
		delay += 0.1 * float(fx["chip_glitch"])
	if float(fx.get("sag", 0.0)) > 1.0:
		draw_mult *= 1.0 + (float(fx["sag"]) - 1.0) * 0.6
	out_penalty = 2.0 - 0.01 * stats["rob"]
	wing = eq.get("alettone", "a_none")
	match eq.get("gomme", "w_std"):
		"w_big":
			wheel_scale = 1.25
		"w_hard":
			wheel_scale = 0.85
		_:
			wheel_scale = 1.0


func progress() -> float:
	return lap * track.n + idx


func lane_int() -> int:
	return clampi(roundi(lane), 0, 2)


# ---------------------------------------------------------------- comandi

func push_input(now: float, boost: bool, brake: bool) -> void:
	history.append([now, boost, brake])
	while history.size() > 2 and float(history[1][0]) < now - delay - 0.05:
		history.pop_front()


func _delayed_cmd(now: float) -> Array:
	var t := now - delay
	var res := [false, false]
	for e in history:
		if float(e[0]) <= t:
			res = [e[1], e[2]]
		else:
			break
	return res


func request_lane(dir: int) -> void:
	lane_req = dir


func cheer() -> void:
	if cheer_cd <= 0.0 and state == State.RUN:
		gauge = minf(1.0, gauge + 0.06)
		cheer_cd = 0.12


func use_special() -> bool:
	if gauge < 1.0 or state != State.RUN:
		return false
	gauge = 0.0
	match style:
		"freccia":
			special_t = 3.0
		"artiglio":
			special_t = 4.0
		"montagna":
			special_t = 5.0
		"maratona":
			battery = minf(1.0, battery + 0.25)
			special_t = 1.2
	last_msg = Game.STYLES[style]["special"] + "!"
	return true


# ---------------------------------------------------------------- simulazione

func sim(dt: float, now: float, cars: Array) -> void:
	cheer_cd -= dt
	special_t = maxf(0.0, special_t - dt)
	if state != State.RUN:
		boosting = false
		braking = state == State.BROKEN
		accel_now = 0.0
	if state == State.OUT:
		out_timer -= dt
		if out_timer <= 0.0:
			state = State.RUN
			v = 0.0
			slip = 0.0
			airborne = false
		return
	if state == State.BROKEN:
		v = move_toward(v, 0.0, 260.0 * dt)
		_advance(v * dt)
		return
	if state == State.FINISHED:
		v = move_toward(v, 120.0, 300.0 * dt)
		_advance(v * dt)
		return

	gauge = minf(1.0, gauge + dt * (0.025 if is_player and not use_brain else 0.05))
	var cmd := _delayed_cmd(now)
	var boost: bool = cmd[0] and battery > 0.02
	var brake: bool = cmd[1]
	var v_before := v
	var i := floori(idx) % track.n
	var zone := track.zone_at(i)

	# Velocità obiettivo
	var sag_lvl := 0.5 if float(fx.get("sag", 0.0)) > 1.0 else 0.3
	var bf := 0.68 + 0.32 * clampf(battery / sag_lvl, 0.0, 1.0)
	bf *= _faults(dt, boost)
	var target := vmax * bf
	if boost:
		target *= 1.17
	var sprint := special_t > 0.0 and style == "freccia"
	if sprint:
		target *= 1.25
	if zone == Track.Zone.UP:
		target *= 0.62 + 0.004 * float(stats["accel"])
	elif zone == Track.Zone.DOWN:
		target *= 1.12
	if _in_slipstream(cars):
		target *= 1.06

	if airborne:
		v = move_toward(v, 0.0, 30.0 * dt)
	elif brake:
		v = maxf(60.0, v - BRAKE_DECEL * dt)
	elif v < target:
		var a := acc * (1.3 if boost else 1.0) * (1.6 if sprint else 1.0)
		a *= 1.0 - 0.6 * clampf(v / target, 0.0, 1.0)
		v = minf(target, v + a * dt)
	else:
		v = move_toward(v, target, COAST_DECEL * dt)

	boosting = (boost or sprint) and not airborne
	braking = brake
	accel_now = lerpf(accel_now, (v - v_before) / maxf(dt, 0.0001), 0.2)

	# Batteria
	var use := draw_mult * (1.8 if boost else 1.0) * (0.35 + 0.65 * v / vmax)
	battery = maxf(0.0, battery - dt * use / capacity)

	# Curve: oltre il limite la macchina slitta e può volare fuori
	if not airborne:
		var r := track.radius_at(lane, i)
		var lim := sqrt(grip_k * r)
		if special_t > 0.0 and style == "artiglio":
			lim *= 1.6
		var ex := v / lim - 1.0
		if ex > 0.0:
			slip += ex * dt * 16.0
			v -= v * ex * dt * 1.2
			if slip >= 1.0:
				_course_out("Troppo veloce in curva!")
				return
		else:
			slip = maxf(0.0, slip - dt * 2.0)

	# Salti
	if zone == Track.Zone.JUMP and not airborne:
		airborne = true
	elif zone != Track.Zone.JUMP and airborne:
		airborne = false
		var limit := stab_v * (1.6 if special_t > 0.0 and style == "montagna" else 1.0)
		if v > limit:
			_course_out("Atterraggio sbagliato!")
			return

	# Cambio corsia
	if zone == Track.Zone.CHANGER and lane_change_start < 0.0 and lane_req != 0:
		var tl := clampi(lane_int() + lane_req, 0, 2)
		if tl != lane_int():
			lane_from = lane
			lane_target = tl
			lane_change_start = progress()
		lane_req = 0
	if lane_change_start >= 0.0:
		var p := clampf((progress() - lane_change_start) / 26.0, 0.0, 1.0)
		lane = lerpf(lane_from, float(lane_target), p)
		if p >= 1.0:
			lane = lane_target
			lane_change_start = -1.0
	if zone == Track.Zone.NONE and track.zone_at(i - 1) == Track.Zone.CHANGER:
		lane_req = 0

	# Macchina davanti nella stessa corsia: si resta dietro
	for c in cars:
		if c == self or c.state != State.RUN:
			continue
		if absf(c.lane - lane) < 0.7:
			var gap: float = fposmod(c.progress() - progress() + track.n * 0.5, track.n) - track.n * 0.5
			if gap > 0.0 and gap < 9.5 and v > c.v:
				v = c.v * 0.97

	_advance(v * dt)


## Rischio di uscire di pista (0 = tranquillo, 1 = sta per volare fuori).
## Conta lo slittamento in corso e le curve o i salti davanti affrontati troppo veloci
## rispetto a quanto si riesce ancora a frenare (compreso il ritardo dei comandi).
func risk() -> float:
	if state != State.RUN:
		return 0.0
	var r := clampf(slip, 0.0, 1.0)
	if airborne:
		var limit := stab_v * (1.6 if special_t > 0.0 and style == "montagna" else 1.0)
		return maxf(r, clampf((v / limit - 0.85) / 0.25, 0.0, 1.0))
	var i := floori(idx)
	var react := v * delay
	var look := int((v * v / (2.0 * BRAKE_DECEL) + react + 60.0) / Track.STEP)
	for k in range(0, look + 1, 2):
		var j := i + k
		var dist := maxf(k * Track.STEP - react, 0.0)
		var rad := track.radius_at(lane, j)
		if rad < 3000.0:
			var lim := sqrt(grip_k * rad)
			if special_t > 0.0 and style == "artiglio":
				lim *= 1.6
			var reach := sqrt(lim * lim + 2.0 * BRAKE_DECEL * dist)
			r = maxf(r, clampf((v / reach - 0.85) / 0.25, 0.0, 1.0))
		if track.zone_at(j) == Track.Zone.JUMP:
			var sv := stab_v * (1.6 if special_t > 0.0 and style == "montagna" else 1.0)
			var reach_j := sqrt(sv * sv + 2.0 * BRAKE_DECEL * dist)
			r = maxf(r, clampf((v / reach_j - 0.85) / 0.25, 0.0, 1.0))
			break
	return r


## Guasti elettrici: restituisce quanta potenza arriva al motore (1 = tutta).
func _faults(dt: float, boost: bool) -> float:
	if fx.is_empty():
		return 1.0
	var pf := 1.0
	var load := clampf(v / maxf(vmax, 1.0), 0.0, 1.3) * (1.4 if boost else 1.0)
	# scheda che scalda: arrivata al massimo va in protezione e taglia la potenza
	var h: float = fx.get("esc_heat", 0.0)
	if h > 1.0:
		if heat_cut:
			heat -= dt * 0.12
			pf *= 0.55
			if heat < 0.55:
				heat_cut = false
		else:
			heat = clampf(heat + dt * (load * (h - 1.0) * 0.35 - 0.04), 0.0, 1.0)
			if heat >= 1.0:
				heat_cut = true
				events["overheat"] = int(events.get("overheat", 0)) + 1
				alert = "SCHEDA ROVENTE!\nPotenza ridotta"
	# troppa tensione: motore o scheda si consumano e possono bruciarsi
	var mb: float = fx.get("motor_burn", 0.0)
	if mb > 0.0:
		motor_wear += dt * mb * 0.08 * load * (2.0 if boost else 1.0)
		if motor_wear >= 1.0:
			_break("motor", "MOTORE BRUCIATO!")
			return 0.0
	var eb: float = fx.get("esc_burn", 0.0)
	if eb > 0.0:
		esc_wear += dt * eb * 0.13 * load * (2.0 if boost else 1.0)
		if esc_wear >= 1.0:
			_break("esc", "SCHEDA BRUCIATA!")
			return 0.0
	# chip alimentato male: ogni tanto si blocca per un attimo
	var g: float = fx.get("chip_glitch", 0.0)
	if g > 0.0:
		if glitch_t > 0.0:
			glitch_t -= dt
			return 0.0
		glitch_cd -= dt
		if glitch_cd <= 0.0:
			glitch_cd = randf_range(6.0, 10.0) / g
			glitch_t = 0.45
			events["glitch"] = int(events.get("glitch", 0)) + 1
			alert = "CHIP BLOCCATO!"
	return pf


func _break(what: String, msg: String) -> void:
	state = State.BROKEN
	events[what + "_burned"] = true
	alert = msg + "\nGara finita"
	slip = 0.0


func _advance(d: float) -> void:
	while d > 0.0:
		var i := floori(idx)
		var sl := track.seg_len(lane, i)
		var frac := idx - i
		var remain := (1.0 - frac) * sl
		if d < remain:
			idx += d / sl
			d = 0.0
		else:
			d -= remain
			idx = float(i + 1)
			if idx >= track.n:
				idx -= track.n
				lap += 1


func _in_slipstream(cars: Array) -> bool:
	for c in cars:
		if c == self or c.state != State.RUN:
			continue
		if absf(c.lane - lane) < 0.5:
			var gap: float = fposmod(c.progress() - progress(), track.n)
			if gap > 9.5 and gap < 18.0:
				return true
	return false


func _course_out(msg: String) -> void:
	state = State.OUT
	out_count += 1
	out_total = 1.0
	out_timer = out_penalty
	last_msg = msg
	var ek := "out_jump" if msg.begins_with("Atterraggio") else "out_curve"
	events[ek] = int(events.get(ek, 0)) + 1
	var i := floori(idx) % track.n
	var fwd := Vector2.from_angle(track.angle_at(idx))
	var side := -track.normals[i] * track.curv_sign[i]
	if track.curv_sign[i] == 0.0:
		side = track.normals[i] * (1.0 if randf() > 0.5 else -1.0)
	out_dir = (fwd * 0.8 + side * 0.9).normalized()
	out_from = track.pos_at(lane, idx)
	slip = 0.0
	airborne = false
	lane_change_start = -1.0
	lane = lane_int()


# ---------------------------------------------------------------- cervello (bot e pilota automatico)

func think(now: float, cars: Array) -> void:
	if state != State.RUN:
		push_input(now, false, false)
		return
	jitter_t -= 1.0 / 60.0
	if jitter_t <= 0.0:
		jitter_t = 0.8
		jitter = randf_range(-0.04, 0.04) if personality == "aggressivo" else randf_range(-0.02, 0.02)
	var margin: float = {"aggressivo": 0.97, "prudente": 0.86, "tecnico": 0.94}[personality] + jitter
	var i := floori(idx)
	var reaction := v * (delay + 0.05)
	var look := int((v * v / (2.0 * BRAKE_DECEL) + reaction + 80.0) / Track.STEP)
	var want_brake := false
	var curve_soon := false
	for k in range(1, look + 1, 2):
		var j := i + k
		var dist := k * Track.STEP - reaction
		var r := track.radius_at(lane, j)
		if r < 3000.0:
			var lim := sqrt(grip_k * r) * margin
			if style == "artiglio" and special_t > 0.5:
				lim *= 1.5
			if lim < vmax * 1.2:
				curve_soon = true
			if v > lim and (v * v - lim * lim) / (2.0 * BRAKE_DECEL) >= dist:
				want_brake = true
				break
		if track.zone_at(j) == Track.Zone.JUMP and not airborne:
			var sv := stab_v * margin * (1.5 if style == "montagna" and special_t > 0.5 else 1.0)
			curve_soon = true  # niente spinta prima di un salto
			if v > sv and (v * v - sv * sv) / (2.0 * BRAKE_DECEL) >= dist:
				want_brake = true
			break
	# In curva ora e oltre il limite: frena
	var r_now := track.radius_at(lane, i)
	if v > sqrt(grip_k * r_now) * margin * 1.02:
		want_brake = true
	var reserve: float = {"aggressivo": 0.08, "prudente": 0.45, "tecnico": 0.25}[personality]
	var boost := not want_brake and not curve_soon and battery > reserve and not airborne
	if personality == "prudente" and slip > 0.0:
		boost = false
	push_input(now, boost, want_brake)

	# Cambio corsia: una scelta per giro
	var to_changer := track.next_zone(i, Track.Zone.CHANGER, 60)
	if to_changer >= 0 and brain_lane_done != lap:
		brain_lane_done = lap
		var want := lane_int()
		match personality:
			"tecnico":
				want = 2  # interna: strada più corta
			"aggressivo":
				want = 0  # esterna: curva più veloce
			"prudente":
				want = 1
		if want != lane_int():
			request_lane(signi(want - lane_int()))

	# Mossa speciale
	if gauge >= 1.0:
		var use := false
		match style:
			"freccia":
				use = not curve_soon and not want_brake
			"artiglio":
				use = curve_soon
			"montagna":
				var tj := track.next_zone(i, Track.Zone.JUMP, 70)
				use = tj >= 0 and tj < 60
			"maratona":
				use = battery < 0.45
		if use:
			use_special()


# ---------------------------------------------------------------- disegno

func update_visual() -> void:
	if state == State.OUT:
		var p := 1.0 - clampf(out_timer / out_penalty, 0.0, 1.0)
		var fly := minf(p * 2.5, 1.0)
		position = out_from + out_dir * 150.0 * (1.0 - pow(1.0 - fly, 2.0))
		rotation += 0.35
		scale = Vector2.ONE * (1.0 + sin(fly * PI) * 0.6)
		modulate.a = 1.0 if p < 0.7 else 0.4 + 0.6 * sin(p * 40.0)
	else:
		position = track.pos_at(lane, idx)
		rotation = track.angle_at(idx)
		scale = Vector2.ONE * (1.35 if airborne else 1.0)
		modulate.a = 1.0
	queue_redraw()


func _draw() -> void:
	var lift := 10.0 if airborne else 3.0
	# Ombra
	draw_rect(Rect2(-21 + lift * 0.3, -12 + lift, 42, 24), Color(0, 0, 0, 0.3))
	# Aura della mossa speciale
	if special_t > 0.0:
		draw_circle(Vector2.ZERO, 30, Color(1, 0.85, 0.2, 0.25))
	# Ruote
	var wl := 11.0 * wheel_scale
	var ww := 6.0 * wheel_scale
	for x in [-12.0, 12.0]:
		for y in [-12.0, 12.0]:
			draw_rect(Rect2(x - wl * 0.5, y - ww * 0.5 + signf(y) * 1.5, wl, ww), Color("151515"))
	# Rullini
	for x in [-22.0, 21.0]:
		for y in [-13.0, 13.0]:
			draw_circle(Vector2(x, y), 2.5, Color("dddddd"))
	# Carrozzeria
	var body := PackedVector2Array([
		Vector2(24, 0), Vector2(16, -8), Vector2(-14, -10), Vector2(-20, -8),
		Vector2(-20, 8), Vector2(-14, 10), Vector2(16, 8)])
	draw_colored_polygon(body, color)
	draw_polyline(body + PackedVector2Array([body[0]]), color.darkened(0.4), 1.5)
	draw_rect(Rect2(-6, -5, 12, 10), Color("101820"))
	# Alettone
	match wing:
		"a_small":
			draw_rect(Rect2(-22, -9, 5, 18), color.darkened(0.45))
		"a_big":
			draw_rect(Rect2(-24, -12, 7, 24), color.darkened(0.45))
		"a_low":
			draw_rect(Rect2(-19, -7, 4, 14), color.darkened(0.3))
	# Scintille quando slitta
	if slip > 0.25 and state == State.RUN:
		for k in 3:
			draw_circle(Vector2(randf_range(-18, 18), randf_range(-14, 14)), 2.0, Color(1, 0.6, 0.1, 0.9))
	if is_player:
		draw_arc(Vector2.ZERO, 28, 0, TAU, 24, Color(1, 1, 1, 0.5), 2.0)
