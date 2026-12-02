extends Node2D
## Una macchina in gara: fisica (motore, pendenze, ponti, giro della morte), comandi con ritardo,
## cambio corsia con lo scorrimento del dito e cervello dei bot.

const Track = preload("res://scripts/track.gd")

enum State { RUN, OUT, FINISHED, BROKEN }

const BRAKE_DECEL := 750.0
const COAST_DECEL := 220.0
const GRAV := 520.0          # gravità del gioco (px/s²): rallenta in salita, spinge in discesa
const MOTOR_K := 1.5
const LOOP_MOTOR := 0.2
const BRIDGE_MOTOR := 0.35
const LOOP_GRAV := 0.5      # nel giro della morte la gravità conta in proporzione alla macchina
const CLIMB_HELP := 0.7      # quanto il motore aiuta in salita (per le previsioni)
const REF_LEN := 4700.0      # lunghezza delle piste vecchie: la batteria si adatta alla pista
const CAR_LEN := 46.0
const CAR_W := 30.0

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
var wob_k := 1.0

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
var wobble := 0.0         # quanto traballa (cambi di corsia, botte): a 1 esce di pista
var nudge := 0.0          # spinta laterale contro il muro (solo grafica)
var hop := 0.0            # altezza del balzo della mossa "Salto del falco" (px)
var airborne := false
var gauge := 0.0
var special_t := 0.0
var special_len := 1.0
var out_timer := 0.0
var out_total := 1.0
var out_dir := Vector2.ZERO
var out_from := Vector2.ZERO
var out_y := 0.0
var out_respawn := -1.0
var out_count := 0
var finish_time := -1.0
var last_msg := ""
var cheer_cd := 0.0
var cheer_count := 0
var cross_cd := 0.0
var boosting := false     # per la grafica: turbo acceso
var braking := false      # per la grafica: luci di stop
var accel_now := 0.0      # accelerazione dell'ultimo passo (px/s²), per l'assetto
var _last_i := 0
var stall_t := 0.0

# Guasti ed effetti elettrici (dai consigli del meccanico)
var fx: Dictionary = {}
var heat := 0.0          # temperatura della scheda motore, 1 = protezione
var heat_cut := false
var motor_wear := 0.0
var esc_wear := 0.0
var glitch_t := 0.0
var glitch_cd := 6.0
var alert := ""          # messaggio da mostrare subito (guasti, botte)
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
	capacity = (55.0 + 1.1 * stats["autonomy"]) * maxf(1.0, track.length / REF_LEN)
	delay = 0.42 - 0.0034 * stats["react"]
	wob_k = clampf(1.15 - 0.006 * float(stats["stab"]), 0.5, 1.2)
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


func lateral() -> float:
	return track.lane_offset(lane)


# ---------------------------------------------------------------- limiti di ponti e giro della morte

func _special(st: String) -> bool:
	return special_t > 0.0 and style == st


## Sotto questa velocità in cima al ponte la macchina non ce la fa e cade.
func bridge_lo() -> float:
	return (60.0 + 0.25 * vmax) * (0.6 if _special("montagna") else 1.0)


## Sopra questa velocità in cima al ponte la macchina decolla e vola giù.
func bridge_hi() -> float:
	return (110.0 + 0.55 * stab_v) * (1.5 if _special("montagna") else 1.0)


## Velocità minima in cima al giro della morte.
func loop_need() -> float:
	return 0.45 * vmax * (0.6 if _special("montagna") else 1.0)


## Quanto pesa la gravità nel giro della morte: così ogni macchina deve entrarci a circa
## l'80% della sua velocità massima, che sia lenta o veloce.
func _loop_g() -> float:
	return LOOP_GRAV * pow(vmax / 450.0, 2.0)


## Velocità con cui entrare nel giro della morte per arrivare in cima abbastanza veloci.
func loop_entry() -> float:
	return sqrt(loop_need() * loop_need() + 4.0 * GRAV * _loop_g() * Track.LOOP_R)


func jump_limit() -> float:
	return stab_v * (1.6 if _special("montagna") else 1.0)


## Velocità prevista in cima a una salita alta climb px (il motore aiuta un po').
static func predict(v0: float, climb: float) -> float:
	return sqrt(maxf(0.0, v0 * v0 - 2.0 * GRAV * maxf(climb, 0.0) * CLIMB_HELP))


static func entry_for(v_top: float, climb: float) -> float:
	return sqrt(v_top * v_top + 2.0 * GRAV * maxf(climb, 0.0) * CLIMB_HELP)


func special_color() -> Color:
	match style:
		"freccia":
			return Color("6fd3ff")
		"artiglio":
			return Color("ff5a3c")
		"montagna":
			return Color("7dff8a")
	return Color("ffd23f")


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


## Cambio corsia (dito che scorre a destra o sinistra). Si può chiedere sempre,
## ma dove ci sono i muri la macchina ci sbatte contro e traballa.
func request_lane(dir: int) -> void:
	lane_req = dir


## Tifo: ogni tocco carica la mossa speciale. Vero se il tocco è stato contato.
func cheer() -> bool:
	if cheer_cd <= 0.0 and state == State.RUN and gauge < 1.0:
		gauge = minf(1.0, gauge + 0.07)
		cheer_cd = 0.18
		cheer_count += 1
		return true
	return false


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
			special_t = 4.0
		"maratona":
			battery = minf(1.0, battery + 0.25)
			special_t = 4.0
	special_len = special_t
	last_msg = Game.STYLES[style]["special"] + "!"
	events["special"] = int(events.get("special", 0)) + 1
	return true


# ---------------------------------------------------------------- simulazione

func sim(dt: float, now: float, cars: Array) -> void:
	cheer_cd -= dt
	cross_cd -= dt
	special_t = maxf(0.0, special_t - dt)
	nudge = move_toward(nudge, 0.0, dt * 6.0)
	wobble = maxf(0.0, wobble - dt * 0.5)
	# balzo del falco: nel primo secondo della mossa
	var since := special_len - special_t
	hop = 60.0 * sin(PI * since / 1.0) if _special("montagna") and since < 1.0 else 0.0
	if state != State.RUN:
		boosting = false
		braking = state == State.BROKEN
		accel_now = 0.0
		hop = 0.0
	if state == State.OUT:
		out_timer -= dt
		if out_timer <= 0.0:
			_respawn(cars)
		return
	if state == State.BROKEN:
		v = move_toward(v, 0.0, 260.0 * dt)
		_advance(v * dt)
		return
	if state == State.FINISHED:
		v = move_toward(v, 120.0, 300.0 * dt)
		_advance(v * dt)
		return

	gauge = minf(1.0, gauge + dt * (0.012 if is_player and not use_brain else 0.022))
	var cmd := _delayed_cmd(now)
	var boost: bool = cmd[0] and battery > 0.02
	var brake: bool = cmd[1]
	var v_before := v
	var i := floori(idx) % track.n
	var zone := track.zone_at(i)
	var sl := track.slope_at(i)

	# Velocità a cui il motore vuole arrivare
	var sag_lvl := 0.5 if float(fx.get("sag", 0.0)) > 1.0 else 0.3
	var bf := 0.68 + 0.32 * clampf(battery / sag_lvl, 0.0, 1.0)
	bf *= _faults(dt, boost)
	var target := vmax * bf
	if boost:
		target *= 1.17
	var sprint := _special("freccia")
	if sprint:
		target *= 1.25
	if _special("maratona"):
		target *= 1.1
	if _in_slipstream(cars):
		target *= 1.06
	target = maxf(target, 1.0)

	if airborne:
		v = move_toward(v, 0.0, 30.0 * dt)
	elif brake:
		v = maxf(60.0 if sl < 0.05 else 0.0, v - BRAKE_DECEL * dt)
	else:
		# motore elettrico: spinge tanto da fermo e sempre meno avvicinandosi alla sua velocità
		var a := acc * MOTOR_K * (1.3 if boost else 1.0) * (1.6 if sprint else 1.0)
		if zone == Track.Zone.LOOP:
			a *= LOOP_MOTOR   # in verticale le ruote spingono meno
		elif zone == Track.Zone.BRIDGE and sl > 0.0:
			a *= BRIDGE_MOTOR   # rampa del ponte: serve lo slancio
		v += maxf(a * (1.0 - v / target), -COAST_DECEL) * dt
	# pendenza: in salita la gravità frena, in discesa spinge
	if not airborne:
		v -= GRAV * sl * dt * (_loop_g() if zone == Track.Zone.LOOP else 1.0)
	v = maxf(v, 0.0)

	boosting = (boost or sprint) and not airborne
	braking = brake
	accel_now = lerpf(accel_now, (v - v_before) / maxf(dt, 0.0001), 0.2)

	# Batteria
	if not _special("maratona"):
		var use := draw_mult * (1.8 if boost else 1.0) * (0.35 + 0.65 * v / vmax)
		battery = maxf(0.0, battery - dt * use / capacity)

	# In salita troppo piano: la macchina si ferma e torna giù
	stall_t = stall_t + dt if (v < 6.0 and sl > 0.08 and not airborne and not brake) else 0.0
	if stall_t > 0.7:
		_course_out("Troppo piano: non ce l'hai fatta a salire!", "out_slow", _feature_end(i))
		return

	# Curve: oltre il limite la macchina slitta e può volare fuori
	if not airborne:
		var r := track.radius_at(lane, i)
		var lim := sqrt(grip_k * r) * (1.0 - 0.25 * minf(wobble, 1.0))
		if _special("artiglio"):
			lim *= 1.6
		var ex := v / lim - 1.0
		if ex > 0.0:
			slip += ex * dt * 16.0
			v -= v * ex * dt * 1.2
			if slip >= 1.0:
				_course_out("Troppo veloce in curva!", "out_curve")
				return
		else:
			slip = maxf(0.0, slip - dt * 2.0)

	# Salti
	if zone == Track.Zone.JUMP and not airborne:
		airborne = true
	elif zone != Track.Zone.JUMP and airborne:
		airborne = false
		var limit := jump_limit()
		if v > limit:
			_course_out("Atterraggio sbagliato!", "out_jump")
			return
		if v > limit * 0.85:
			wobble += 0.25 * wob_k

	# Cime di ponti e giri della morte: si controlla la velocità quando ci si passa sopra
	var crossed := posmod(i - _last_i, track.n)
	if crossed < 40:
		for m in range(1, crossed + 1):
			var j := posmod(_last_i + m, track.n)
			var cr := track.crest[j]
			if cr == 1:
				if v < bridge_lo():
					_course_out("Troppo piano sul ponte: sei caduto giù!", "out_bridge_slow", _feature_end(j))
					return
				if v > bridge_hi():
					_course_out("Troppo forte sul ponte: sei volato via!", "out_bridge_fast", _feature_end(j))
					return
			elif cr == 2:
				if v < loop_need():
					_course_out("Troppo piano nel giro della morte: sei caduto!", "out_loop", _feature_end(j))
					return
	_last_i = i

	# Cambio corsia
	if lane_req != 0:
		var dir := lane_req
		lane_req = 0
		var tl := lane_int() + dir
		if lane_change_start >= 0.0:
			# cambiare di nuovo mentre si sta già cambiando fa traballare tanto
			wobble += 0.35 * wob_k
			_bump_msg("Troppi cambi di corsia!")
		elif zone == Track.Zone.CHANGER and track.has_walls(i) == false and tl >= 0 and tl <= 2 and hop <= 0.0:
			lane_from = lane
			lane_target = tl
			lane_change_start = progress()
			wobble += 0.28 * wob_k * (0.3 if _special("artiglio") else 1.0)
		elif hop <= 0.0:
			# c'è il muro: botta, rallenta e traballa
			v *= 0.88
			wobble += 0.5 * wob_k * (0.3 if _special("artiglio") else 1.0)
			nudge = float(dir)
			events["wall"] = int(events.get("wall", 0)) + 1
			_bump_msg("Hai sbattuto contro il muro!")
	if lane_change_start >= 0.0:
		var p := clampf((progress() - lane_change_start) / 26.0, 0.0, 1.0)
		lane = lerpf(lane_from, float(lane_target), p)
		if p >= 1.0:
			lane = lane_target
			lane_change_start = -1.0

	# Troppo traballante: esce di pista
	if wobble >= 1.0:
		_course_out("Hai perso la stabilità!", "out_wobble")
		return

	# Macchina davanti nella stessa corsia: si resta dietro (la mossa del falco ci salta sopra)
	if hop <= 0.0:
		for c in cars:
			if c == self or c.state == State.OUT or c.hop > 0.0:
				continue
			if absf(c.lateral() - lateral()) < CAR_W:
				var gap: float = fposmod(c.progress() - progress() + track.n * 0.5, track.n) - track.n * 0.5
				if gap > 0.0 and gap < 9.5 and v > c.v:
					v = lerpf(v, c.v * 0.97, 0.5)

	_advance(v * dt)


func _bump_msg(m: String) -> void:
	if is_player:
		alert = m


## Dove riprendere dopo una caduta da un ponte o dal giro della morte: subito dopo.
func _feature_end(j: int) -> float:
	for ft in track.features:
		var s: int = ft["start"]
		var e: int = ft["end"]
		var inside := posmod(j - s, track.n) <= posmod(e - s, track.n)
		if inside:
			return float(posmod(e + 6, track.n))
	return -1.0


## Rischio di uscire di pista (0 = tranquillo, 1 = sta per volare fuori).
## Conta lo slittamento, quanto traballa e le curve, i salti e i ponti davanti affrontati troppo veloci
## rispetto a quanto si riesce ancora a frenare (compreso il ritardo dei comandi).
func risk() -> float:
	if state != State.RUN:
		return 0.0
	var r := maxf(clampf(slip, 0.0, 1.0), clampf(wobble, 0.0, 1.0) * 0.95)
	if airborne:
		return maxf(r, clampf((v / jump_limit() - 0.85) / 0.25, 0.0, 1.0))
	var i := floori(idx)
	var react := v * delay
	var look := int((v * v / (2.0 * BRAKE_DECEL) + react + 60.0) / Track.STEP)
	var dist := -react
	for k in range(0, look + 1):
		var j := i + k
		if k > 0:
			dist += track.seg_len(lane, j - 1)
		if k % 2 == 1:
			continue
		var dd := maxf(dist, 0.0)
		var rad := track.radius_at(lane, j)
		if rad < 3000.0:
			var lim := sqrt(grip_k * rad) * (1.0 - 0.25 * minf(wobble, 1.0))
			if _special("artiglio"):
				lim *= 1.6
			var reach := sqrt(lim * lim + 2.0 * BRAKE_DECEL * dd)
			r = maxf(r, clampf((v / reach - 0.85) / 0.25, 0.0, 1.0))
		if track.zone_at(j) == Track.Zone.JUMP:
			var sv := jump_limit()
			var reach_j := sqrt(sv * sv + 2.0 * BRAKE_DECEL * dd)
			r = maxf(r, clampf((v / reach_j - 0.85) / 0.25, 0.0, 1.0))
			break
	var ft := track.next_feature(i, 140)
	if not ft.is_empty() and ft["type"] == Track.Zone.BRIDGE:
		var dd := maxf(track.dist_px(i, ft["dist"], lane) - react, 0.0)
		var vmax_in := entry_for(bridge_hi(), ft["climb"])
		var reach_b := sqrt(vmax_in * vmax_in + 2.0 * BRAKE_DECEL * dd)
		r = maxf(r, clampf((v / reach_b - 0.85) / 0.25, 0.0, 1.0))
	return r


## Quanto si è troppo lenti per il prossimo ponte o giro della morte (0 = va bene, 1 = cadrai).
func slow_warning() -> float:
	if state != State.RUN or airborne:
		return 0.0
	var i := floori(idx)
	var ft := track.next_feature(i, 120)
	if ft.is_empty():
		return 0.0
	var need := bridge_lo()
	var pv := predict(v, ft["climb"])
	if ft["type"] == Track.Zone.LOOP:
		need = loop_need()
		pv = sqrt(maxf(0.0, v * v - 2.0 * GRAV * _loop_g() * maxf(ft["climb"], 0.0)))
	return clampf((need * 1.15 - pv) / (need * 0.4), 0.0, 1.0)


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
		motor_wear += dt * mb * 0.08 * load * (2.0 if boost else 1.0) * REF_LEN / maxf(track.length, REF_LEN)
		if motor_wear >= 1.0:
			_break("motor", "MOTORE BRUCIATO!")
			return 0.0
	var eb: float = fx.get("esc_burn", 0.0)
	if eb > 0.0:
		esc_wear += dt * eb * 0.13 * load * (2.0 if boost else 1.0) * REF_LEN / maxf(track.length, REF_LEN)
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
		if absf(c.lateral() - lateral()) < CAR_W:
			var gap: float = fposmod(c.progress() - progress(), track.n)
			if gap > 9.5 and gap < 18.0:
				return true
	return false


func _course_out(msg: String, ev: String, respawn := -1.0) -> void:
	state = State.OUT
	out_count += 1
	out_total = 1.0
	out_timer = out_penalty
	last_msg = msg
	events[ev] = int(events.get(ev, 0)) + 1
	var i := floori(idx) % track.n
	var fwd := Vector2.from_angle(track.angle_at(idx))
	var side := -track.normals[i] * track.curv_sign[i]
	if track.curv_sign[i] == 0.0:
		side = track.normals[i] * (1.0 if randf() > 0.5 else -1.0)
	out_dir = (fwd * 0.8 + side * 0.9).normalized()
	out_from = track.pos_at(lane, idx)
	out_y = track.pos3_at(idx, lateral()).y
	out_respawn = respawn
	slip = 0.0
	wobble = 0.0
	airborne = false
	lane_change_start = -1.0
	lane = lane_int()


## Rientra in pista dopo un'uscita, in un posto libero (o aspetta un attimo).
func _respawn(cars: Array) -> void:
	if out_respawn >= 0.0:
		var old := idx
		idx = out_respawn
		if idx < old:
			lap += 1
		out_respawn = -1.0
	_last_i = floori(idx) % track.n
	var order := [lane_int(), 1, 0, 2]
	for L in order:
		var free := true
		for c in cars:
			if c == self or c.state == State.OUT:
				continue
			if absf(c.lateral() - track.lane_offset(float(L))) < CAR_W:
				var gap: float = fposmod(c.progress() - progress() + track.n * 0.5, track.n) - track.n * 0.5
				if absf(gap) < 14.0:
					free = false
					break
		if free:
			lane = float(L)
			lane_target = L
			state = State.RUN
			v = 0.0
			slip = 0.0
			airborne = false
			return
	out_timer = 0.25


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
	var dist := -reaction
	for k in range(1, look + 1):
		var j := i + k
		dist += track.seg_len(lane, j - 1)
		if k % 2 == 0:
			continue
		var r := track.radius_at(lane, j)
		if r < 3000.0:
			var lim := sqrt(grip_k * r) * margin * (1.0 - 0.25 * minf(wobble, 1.0))
			if _special("artiglio"):
				lim *= 1.5
			if lim < vmax * 1.2:
				curve_soon = true
			if v > lim and (v * v - lim * lim) / (2.0 * BRAKE_DECEL) >= dist:
				want_brake = true
				break
		if track.zone_at(j) == Track.Zone.JUMP and not airborne:
			var sv := jump_limit() * margin
			curve_soon = true  # niente spinta prima di un salto
			if v > sv and (v * v - sv * sv) / (2.0 * BRAKE_DECEL) >= dist:
				want_brake = true
			break
	# In curva ora e oltre il limite: frena
	var r_now := track.radius_at(lane, i)
	if v > sqrt(grip_k * r_now) * margin * 1.02:
		want_brake = true
	# Ponti e giri della morte: né troppo piano né troppo forte
	var need_speed := false
	var ft := track.next_feature(i, 150)
	if not ft.is_empty():
		var climb: float = ft["climb"]
		var dd := track.dist_px(i, ft["dist"], lane) - reaction
		if ft["type"] == Track.Zone.BRIDGE:
			var v_in_max := entry_for(bridge_hi() * (margin - 0.06), climb)
			var v_in_min := entry_for(bridge_lo() * 1.2, climb)
			if v > v_in_max and (v * v - v_in_max * v_in_max) / (2.0 * BRAKE_DECEL) >= dd:
				want_brake = true
			if v < v_in_min:
				need_speed = true
				want_brake = false
			curve_soon = curve_soon or v > v_in_max * 0.97
		else:
			var v_top := loop_need() * 1.2
			var v_in_min := sqrt(v_top * v_top + 2.0 * GRAV * _loop_g() * maxf(climb, 0.0))
			if v < v_in_min * 1.05:
				need_speed = true
			want_brake = false
	var reserve: float = {"aggressivo": 0.08, "prudente": 0.45, "tecnico": 0.25}[personality]
	var boost := not want_brake and not curve_soon and battery > reserve and not airborne
	if need_speed and battery > 0.03 and not airborne:
		boost = true
	if personality == "prudente" and slip > 0.0 and not need_speed:
		boost = false
	push_input(now, boost, want_brake)

	# Cambio corsia: una scelta per giro, solo dove non ci sono i muri
	if track.zone_at(i) == Track.Zone.CHANGER and brain_lane_done != lap and lane_change_start < 0.0 and wobble < 0.4:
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
			var dir := signi(want - lane_int())
			if _lane_busy(lane_int() + dir, cars):
				brain_lane_done = -1   # occupata: riprova tra poco
			else:
				request_lane(dir)

	# Mossa speciale
	if gauge >= 1.0:
		var use := false
		match style:
			"freccia":
				use = not curve_soon and not want_brake
			"artiglio":
				use = curve_soon
			"montagna":
				use = not ft.is_empty() and ft["dist"] < 60
			"maratona":
				use = battery < 0.45
		if use:
			use_special()


# ---------------------------------------------------------------- disegno (vista dall'alto, usata solo per le uscite)

func update_visual() -> void:
	if state == State.OUT:
		var p := 1.0 - clampf(out_timer / out_penalty, 0.0, 1.0)
		var fly := minf(p * 2.5, 1.0)
		position = out_from + out_dir * 150.0 * (1.0 - pow(1.0 - fly, 2.0))
		rotation += 0.35
	else:
		position = track.pos_at(lane, idx)
		rotation = track.angle_at(idx)


## Vero se nella corsia L, accanto alla macchina, ce n'è già un'altra.
func _lane_busy(L: int, cars: Array) -> bool:
	for c in cars:
		if c == self or c.state == State.OUT:
			continue
		if absf(c.lateral() - track.lane_offset(float(L))) < CAR_W:
			var gap: float = fposmod(c.progress() - progress() + track.n * 0.5, track.n) - track.n * 0.5
			if absf(gap) < 12.0:
				return true
	return false
