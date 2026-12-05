extends Node2D
## Una macchina in gara: fisica (motore, pendenze, ponti, giro della morte), comandi con ritardo,
## cambio corsia con lo scorrimento del dito e cervello dei bot.

const Track = preload("res://scripts/track.gd")
const Skills = preload("res://scripts/skills.gd")

enum State { RUN, OUT, FINISHED, BROKEN }

const BRAKE_DECEL := 750.0   # frenata di riferimento (statistica Frenata 55)
const COAST_DECEL := 140.0
const CRUISE := 0.6         # senza TURBO il motore va al minimo: la macchina scende a questa frazione della velocità
const SAND_K := 0.7          # sulla sabbia la macchina va più piano
const ARROWS_K := 1.3        # sulle frecce turbo va più forte
const ICE_K := 0.6           # sul ghiaccio le curve tengono molto meno
const PARA_K := 1.35         # nella parabolica si può curvare più forte
const GRAV := 520.0          # gravità del gioco (px/s²): rallenta in salita, spinge in discesa
const MOTOR_K := 1.5
const LOOP_MOTOR := 0.2
const BRIDGE_MOTOR := 0.35
const LOOP_GRAV := 0.5      # nel giro della morte la gravità conta in proporzione alla macchina
const CLIMB_HELP := 0.7      # quanto il motore aiuta in salita (per le previsioni)
const REF_LEN := 4700.0      # lunghezza delle piste vecchie: la batteria si adatta alla pista
const CAR_LEN := 46.0
const AIR_G := 800.0         # gravità in volo (px/s²)
const AIR_THRUST := 560.0    # TURBO tenuto in volo: le ruote che girano a vuoto la tengono su
const KICK_V0 := 330.0       # sotto questa velocità la rampa di lancio si passa senza volare
const KICK_LIFT := 0.95
const CANYON_LIFT := 0.6
const CANYON_SOFT := 0.6     # la rampa dopo il canyon attutisce l'atterraggio
const CANYON_KICK := 120.0   # la rampa del canyon è ripida: spinta in alto in più
const AIR_STEER := 120.0     # quanto sposta di lato uno scorrimento del dito in volo (px/s)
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
var brake_decel := BRAKE_DECEL   # frenata vera: freno montato, gomme e peso
var mass := 150.0             # grammi
var mass_k := 1.0             # peso rispetto a una macchina media (150 g)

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
# Mossa speciale scelta prima della gara (skills.gd)
var skill := "ricarica"
var skill_lv := 1
var sk := {}               # valori della mossa al suo livello
var tow = null             # argano: macchina a cui si è agganciati
var varco_t := 0.0         # varco sicuro: tempo per usare i passaggi
var varco_uses := 0
var ali_armed := 0.0       # ali di vetro: pronte per il prossimo salto
var ali_jump := false      # questo salto è con le ali
var start_ready_t := 0.0   # partenza lampo: finestra al via e dopo ogni uscita
var full_t := 0.0           # da quanto la mossa è carica (cervello dei bot)
var fx_shots: Array = []   # effetti da disegnare una volta: [tipo, macchina bersaglio]
var out_timer := 0.0
var out_total := 1.0
var out_dir := Vector2.ZERO
var out_from := Vector2.ZERO
var out_y := 0.0
var out_respawn := -1.0
var out_count := 0
var finish_time := -1.0
var last_msg := ""
var cross_cd := 0.0
var boosting := false     # per la grafica: turbo acceso
var braking := false      # per la grafica: luci di stop
var accel_now := 0.0      # accelerazione dell'ultimo passo (px/s²), per l'assetto
var _last_i := 0
var stall_t := 0.0
var sw_start := -1.0      # smistatore: progresso all'inizio (-1 = non ci sei)
var sw_len := 1.0
var sw_from := 0
var sw_to := 0
var sw_over := false     # vero se passi sopra il ponticello
var sw_h := 0.0          # altezza sul ponticello (px)
var brain_want := 1
var air_h := 0.0          # in volo: altezza vera (px)
var air_vz := 0.0         # in volo: velocità verso l'alto
var air_lat := 0.0        # in volo: spostamento di lato (vento e scorrimenti del dito)
var air_lat_v := 0.0
var air_steers := 0
var on_high := false      # sulla pista in alto
var weather := {}         # meteo della pista: vento, raffiche, quanto si riesce a correggere
var wind_t := 0.0
var brain_steer_cd := 0.0
var ghost_t := 0.0        # dopo lo schianto in un varco: trasparente, le altre macchine passano attraverso
var out_dist := 150.0     # quanto vola via quando esce (nello schianto contro il varco poco)
var brain_gap_done := -1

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
	set_skill(str(info.get("skill", "ricarica")), int(info.get("skill_lv", 1)))
	draw_mult = info["draw"]
	vmax = 250.0 + 4.0 * stats["top"]
	acc = 170.0 + 4.5 * stats["accel"]
	grip_k = 520.0 + 8.5 * stats["grip"]
	stab_v = 300.0 + 3.8 * stats["stab"]
	# una carica dura una gara intera; le batterie migliori arrivano con più margine
	capacity = (55.0 + 1.1 * stats["autonomy"]) * maxf(1.0, track.length / REF_LEN)
	delay = 0.42 - 0.0034 * stats["react"]
	wob_k = clampf(1.15 - 0.006 * float(stats["stab"]), 0.5, 1.2)
	brake_decel = 420.0 + 6.0 * float(stats.get("brake", 55.0))
	mass = float(info.get("weight", 150.0))
	mass_k = clampf(mass / 150.0, 0.75, 1.35)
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


func set_skill(id: String, lv: int) -> void:
	skill = id if Skills.SKILLS.has(id) else "ricarica"
	skill_lv = clampi(lv, 1, Skills.MAX_LV)
	sk = Skills.val(skill, skill_lv)
	start_ready_t = float(sk.get("window", 0.0)) if skill == "partenza" else 0.0


func progress() -> float:
	return lap * track.n + idx


func lane_int() -> int:
	return clampi(roundi(lane), 0, 2)


func lateral() -> float:
	return track.lane_offset(lane, idx) + (air_lat if airborne else 0.0)


## Strato su cui si trova: le macchine in volo o sulla pista in alto non urtano quelle sulla strada.
func layer() -> int:
	return 2 if airborne else (1 if on_high else 0)


# ---------------------------------------------------------------- limiti di ponti e giro della morte

func _special(st: String) -> bool:
	return special_t > 0.0 and skill == st


## Sotto questa velocità in cima al ponte la macchina non ce la fa e cade.
func bridge_lo() -> float:
	return (60.0 + 0.25 * vmax) * (0.9 + 0.1 * mass_k)


## Sul ghiaccio gli avversari tengono più margine (scivolare lì costa caro).
func _ice_care(j: int) -> float:
	return 0.9 if track.surf_at(lane, j) == Track.Surf.ICE else 1.0


## Sopra questa velocità in cima al ponte la macchina decolla e vola giù.
func bridge_hi() -> float:
	return (110.0 + 0.55 * stab_v)


## Velocità minima in cima al giro della morte.
func loop_need() -> float:
	return 0.45 * vmax * (0.9 + 0.1 * mass_k)


## Quanto pesa la gravità nel giro della morte: così ogni macchina deve entrarci a circa
## l'80% della sua velocità massima, che sia lenta o veloce.
func _loop_g() -> float:
	return LOOP_GRAV * pow(vmax / 450.0, 2.0)


## Velocità con cui entrare nel giro della morte per arrivare in cima abbastanza veloci.
func loop_entry() -> float:
	return sqrt(loop_need() * loop_need() + 4.0 * GRAV * _loop_g() * Track.LOOP_R)


## Quanto tiene la curva nel campione j: ghiaccio peggio, parabolica meglio.
func curve_k(j: int) -> float:
	var k := 1.0
	if track.surf_at(lane, j) == Track.Surf.ICE:
		k *= ICE_K
	if track.banked[posmod(j, track.n)] == 1:
		k *= PARA_K
	return k


## Sopra questa velocità i dossi fanno traballare.
func bump_limit() -> float:
	return stab_v * 0.85


func jump_limit() -> float:
	return stab_v


## Velocità prevista in cima a una salita alta climb px (il motore aiuta un po').
static func predict(v0: float, climb: float) -> float:
	return sqrt(maxf(0.0, v0 * v0 - 2.0 * GRAV * maxf(climb, 0.0) * CLIMB_HELP))


static func entry_for(v_top: float, climb: float) -> float:
	return sqrt(v_top * v_top + 2.0 * GRAV * maxf(climb, 0.0) * CLIMB_HELP)


func special_color() -> Color:
	return Skills.color_of(skill)


## La mossa si può usare adesso? (la partenza lampo solo al via e dopo un'uscita)
func special_ready() -> bool:
	if state != State.RUN:
		return false
	if skill == "partenza":
		return start_ready_t > 0.0 and special_t <= 0.0
	return gauge >= 1.0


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


func use_special(cars: Array = []) -> bool:
	if not special_ready():
		return false
	var t: float = float(sk.get("t", 3.0))
	match skill:
		"argano":
			var best = null
			var best_gap := 1e9
			for c in cars:
				if c == self or c.state != State.RUN or c.layer() != layer():
					continue
				var gap: float = fposmod(c.progress() - progress(), track.n)
				var px := gap * Track.STEP
				if gap > 6.0 and px < float(sk["range"]) and px < best_gap:
					best_gap = px
					best = c
			if best == null:
				last_msg = "Nessuno davanti da agganciare"
				return false
			tow = best
			fx_shots.append(["argano", best])
		"partenza":
			start_ready_t = 0.0
		"ali":
			ali_armed = t
		"fantasma":
			ghost_t = t
		"varco":
			varco_t = t
			varco_uses = int(sk["uses"])
		"onda":
			for c in cars:
				if c == self or c.state != State.RUN or c.ghost_t > 0.0:
					continue
				var gap: float = absf(fposmod(c.progress() - progress() + track.n * 0.5, track.n) - track.n * 0.5)
				if gap * Track.STEP < float(sk["r"]):
					c.wobble = minf(c.wobble + float(sk["wob"]) * c.wob_k, 0.9)   # da sola non butta fuori
					c.v *= float(sk["slow"])
					c.events["hit_onda"] = int(c.events.get("hit_onda", 0)) + 1
					if c.is_player:
						c.alert = "Onda d'urto di " + car_name + "!"
			fx_shots.append(["onda", null])
		"corto":
			var near := []
			for c in cars:
				if c == self or c.state != State.RUN:
					continue
				var gap: float = absf(fposmod(c.progress() - progress() + track.n * 0.5, track.n) - track.n * 0.5)
				if gap * Track.STEP < float(sk["r"]):
					near.append([gap, c])
			if near.is_empty():
				last_msg = "Nessuno abbastanza vicino"
				return false
			near.sort_custom(func(a, b): return a[0] < b[0])
			for k in mini(int(sk["n"]), near.size()):
				var c = near[k][1]
				c.battery = maxf(0.0, c.battery - float(sk["drain"]))
				if c.is_player:
					c.alert = "Corto circuito di " + car_name + ": batteria giù!"
				fx_shots.append(["corto", c])
		"ricarica":
			battery = minf(1.0, battery + float(sk["add"]))
	if skill != "partenza":
		gauge = 0.0
	special_t = t
	special_len = special_t
	last_msg = Skills.name_of(skill) + "!"
	events["special"] = int(events.get("special", 0)) + 1
	return true


# ---------------------------------------------------------------- simulazione

func sim(dt: float, now: float, cars: Array) -> void:
	cross_cd -= dt
	special_t = maxf(0.0, special_t - dt)
	ghost_t = maxf(0.0, ghost_t - dt)
	nudge = move_toward(nudge, 0.0, dt * 6.0)
	wobble = maxf(0.0, wobble - dt * 0.5)
	varco_t = maxf(0.0, varco_t - dt)
	ali_armed = maxf(0.0, ali_armed - dt)
	if state == State.RUN:
		start_ready_t = maxf(0.0, start_ready_t - dt)
	if tow != null and (special_t <= 0.0 or tow.state != State.RUN or state != State.RUN or tow.layer() != layer()):
		tow = null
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

	gauge = minf(1.0, gauge + dt * 0.022)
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
	var target := vmax * bf * (1.17 if boost else CRUISE)
	var sprint := _special("razzo") or _special("partenza")
	if _special("razzo"):
		target *= float(sk["k"])
	elif _special("partenza"):
		target *= 1.1
	if _special("ricarica"):
		target *= 1.1
	if _in_slipstream(cars):
		target *= 1.06
	var sf := track.surf_at(lane, i)
	if sf == Track.Surf.SAND:
		target *= SAND_K
	elif sf == Track.Surf.ARROWS:
		target *= ARROWS_K
	if on_high:
		target *= ARROWS_K   # la pista in alto è tutta frecce turbo
	target = maxf(target, 1.0)

	if airborne:
		v = move_toward(v, 0.0, 30.0 * dt)
	elif brake:
		v = maxf(60.0 if sl < 0.05 else 0.0, v - brake_decel * dt)
	else:
		# motore elettrico: spinge tanto da fermo e sempre meno avvicinandosi alla sua velocità
		var a := acc * MOTOR_K * (1.3 if boost else 1.0) * (1.6 if sprint else 1.0)
		if _special("partenza"):
			a *= float(sk["k"])
		if sf == Track.Surf.ARROWS or on_high:
			a *= 1.6
		if zone == Track.Zone.LOOP:
			a *= LOOP_MOTOR   # in verticale le ruote spingono meno
		elif zone == Track.Zone.BRIDGE and sl > 0.0:
			a *= BRIDGE_MOTOR   # rampa del ponte: serve lo slancio
		v += maxf(a * (1.0 - v / target), -COAST_DECEL) * dt
	# argano: il cavo ti tira vicino alla macchina davanti e poi ti traina alla sua velocità
	if tow != null:
		var tgap: float = fposmod(tow.progress() - progress(), track.n)
		var follow := 11.0
		if tgap > follow:
			v = maxf(v, tow.v + minf(260.0, (tgap - follow) * Track.STEP * 2.2))
		else:
			v = tow.v
		if lane_change_start < 0.0 and sw_start < 0.0 and tow.lane_int() != lane_int() and tgap < 30.0:
			lane = move_toward(lane, tow.lane, dt * 3.0)
			if absf(lane - tow.lane) < 0.05:
				lane = float(tow.lane_int())
				lane_target = tow.lane_int()
	# pendenza: in salita la gravità frena, in discesa spinge
	if not airborne:
		v -= GRAV * sl * dt * (_loop_g() if zone == Track.Zone.LOOP else 1.0)
	v = maxf(v, 0.0)

	boosting = (boost or sprint) and not airborne
	braking = brake
	accel_now = lerpf(accel_now, (v - v_before) / maxf(dt, 0.0001), 0.2)

	# Batteria
	if not _special("ricarica") and tow == null:
		var use := draw_mult * (1.5 if boost else 0.6) * (0.35 + 0.65 * v / vmax)
		battery = maxf(0.0, battery - dt * use / capacity)

	# In salita troppo piano: la macchina si ferma e torna giù
	stall_t = stall_t + dt if (v < 6.0 and sl > 0.08 and not airborne and not brake) else 0.0
	if stall_t > 0.7:
		_course_out("Troppo piano: non ce l'hai fatta a salire!", "out_slow", _feature_end(i))
		return

	# Curve: oltre il limite la macchina slitta e può volare fuori
	if not airborne and tow == null:
		var r := track.radius_at(lane, i)
		var lim := sqrt(grip_k * r) * curve_k(i) * (1.0 - 0.25 * minf(wobble, 1.0))
		if _special("artiglio"):
			lim *= float(sk["k"])
		var ex := v / lim - 1.0
		if ex > 0.0:
			slip += ex * dt * 16.0
			v -= v * ex * dt * 1.2
			if slip >= 1.0:
				_course_out("Troppo veloce in curva!", "out_curve")
				return
		else:
			slip = maxf(0.0, slip - dt * 2.0)

	# Salti: rampe di lancio, canyon e pista in alto (con il vento)
	if _air_step(i, dt, boost):
		return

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
			elif cr == 3 and v > bump_limit():
				# dosso preso troppo forte: la macchina saltella e traballa
				wobble += 0.14 * wob_k
				events["bump"] = int(events.get("bump", 0)) + 1
				_bump_msg("Dossi: troppo veloce!")
	_last_i = i

	# Smistatore: ti porta in un'altra corsia da solo (la corsia di un lato passa sopra le altre)
	if sw_start < 0.0 and zone == Track.Zone.SWITCH:
		var sw := track.switch_at(i)
		var into := posmod(i - int(sw.get("start", i)), track.n)
		if not sw.is_empty() and into < 6:
			lane_change_start = -1.0
			lane_req = 0
			var L := lane_int()
			var dir: int = sw["dir"]
			sw_from = L
			if dir > 0:
				sw_over = L == 0
				sw_to = 2 if L == 0 else L - 1
			else:
				sw_over = L == 2
				sw_to = 0 if L == 2 else L + 1
			sw_start = progress() - into
			sw_len = float(posmod(sw["end"] - sw["start"], track.n) + 1)
	if sw_start >= 0.0:
		var sp := clampf((progress() - sw_start) / sw_len, 0.0, 1.0)
		lane = Track.switch_lane(float(sw_from), float(sw_to), sp, sw_over)
		sw_h = Track.switch_height(sp) if sw_over else 0.0
		if sp >= 1.0:
			lane = float(sw_to)
			lane_target = sw_to
			sw_start = -1.0
			sw_h = 0.0

	# Cambio corsia
	if lane_req != 0 and airborne:
		# in volo lo scorrimento del dito sposta la macchina di lato (contro il vento)
		var sdir := lane_req
		lane_req = 0
		if air_steers < 4:
			air_steers += 1
			air_lat_v += float(sdir) * AIR_STEER * float(weather.get("steer", 1.0))
	if lane_req != 0 and on_high and lane_change_start < 0.0:
		# sulla pista in alto non ci sono muri tra le corsie
		var tl2 := lane_int() + lane_req
		lane_req = 0
		if tl2 >= 0 and tl2 <= 2:
			lane_from = lane
			lane_target = tl2
			lane_change_start = progress()
	if lane_req != 0:
		var dir := lane_req
		lane_req = 0
		var tl := lane_int() + dir
		if lane_change_start >= 0.0 and sw_start < 0.0:
			# cambiare di nuovo mentre si sta già cambiando fa traballare tanto
			wobble += 0.35 * wob_k
			_bump_msg("Troppi cambi di corsia!")
		elif varco_t > 0.0 and varco_uses > 0 and tl >= 0 and tl <= 2 and hop <= 0.0:
			# varco sicuro: il buco nero si apre nel muro e la macchina passa dall'altra parte
			lane_from = lane
			lane_target = tl
			lane_change_start = progress()
			varco_uses -= 1
			if varco_uses <= 0:
				varco_t = 0.0
			fx_shots.append(["varco", null])
			events["varco"] = int(events.get("varco", 0)) + 1
		elif zone == Track.Zone.CHANGER and track.has_walls(i) == false and tl >= 0 and tl <= 2 and hop <= 0.0:
			lane_from = lane
			lane_target = tl
			lane_change_start = progress()
			wobble += 0.28 * wob_k * (0.3 if _special("artiglio") else 1.0)
		elif hop <= 0.0 and not track.gap_near(i, lane_int(), dir).is_empty():
			var g := track.gap_near(i, lane_int(), dir)
			var into: int = g["into"]
			if into >= 0 and into + 26 <= Track.GAP_LEN + 2:
				# dentro il varco al momento giusto: si passa nell'altra corsia
				lane_from = lane
				lane_target = tl
				lane_change_start = progress()
				wobble += 0.2 * wob_k * (0.3 if _special("artiglio") else 1.0)
				events["gap_ok"] = int(events.get("gap_ok", 0)) + 1
			else:
				_gap_crash(into < 0)
				return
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
	if hop <= 0.0 and sw_h < 8.0 and ghost_t <= 0.0:
		for c in cars:
			if c == self or c.state == State.OUT or c.hop > 0.0 or c.sw_h >= 8.0 or c.ghost_t > 0.0 or c.layer() != layer():
				continue
			if absf(c.lateral() - lateral()) < CAR_W:
				var gap: float = fposmod(c.progress() - progress() + track.n * 0.5, track.n) - track.n * 0.5
				if gap > 0.0 and gap < 9.5 and v > c.v:
					v = lerpf(v, c.v * 0.97, 0.5)

	_advance(v * dt)


## Vento laterale della pista (px/s²): costante più raffiche. Chi pesa di più si sposta meno.
func wind_accel() -> float:
	var w: float = weather.get("wind", 0.0)
	var gu: float = weather.get("gust", 0.0)
	var raff := 0.6 * sin(wind_t * 1.3) + 0.4 * sin(wind_t * 3.7 + 1.0)
	return (w + gu * raff) * float(weather.get("dir", 1)) / mass_k


## Velocità minima per superare il canyon (si vola per 2·vz/g secondi).
func canyon_min(j: int) -> float:
	var len := 0.0
	for run in track.jump_runs:
		var a: int = run[0]
		if posmod(j - a, track.n) < 200 or posmod(a - j, track.n) < 200:
			len = track.dist_px(a, posmod(run[1] - a, track.n) + 2)
	# in volo per 2·(0.6·v + spinta)/g secondi a 0.8·v: serve 0.8·v·tempo >= lunghezza
	var a2 := 1.6 * CANYON_LIFT
	var b2 := 1.6 * CANYON_KICK
	var c2 := -maxf(len, 1.0) * AIR_G
	return (-b2 + sqrt(b2 * b2 - 4.0 * a2 * c2)) / (2.0 * a2) * 1.03


## Atterraggio troppo duro: velocità verso il basso massima.
func land_limit() -> float:
	return jump_limit()


func _take_off(h: float, vz: float) -> void:
	ali_jump = ali_armed > 0.0
	if ali_jump:
		ali_armed = 0.0
		fx_shots.append(["ali", null])
	airborne = true
	air_h = h
	air_vz = vz
	air_lat = 0.0
	air_lat_v = 0.0
	air_steers = 0
	lane_change_start = -1.0
	lane = lane_int()
	events["air"] = int(events.get("air", 0)) + 1


## Decollo, volo e atterraggio. Restituisce true se la macchina è uscita.
func _air_step(i: int, dt: float, boost: bool) -> bool:
	var n := track.n
	wind_t += dt
	if not airborne:
		var crossed := posmod(i - _last_i, n)
		if crossed < 40 and hop <= 0.0 and sw_start < 0.0:
			for m in range(1, crossed + 1):
				var j := posmod(_last_i + m, n)
				var lp := track.lip[j]
				var base := float(track.hgt[j]) + (Track.DECK_H if on_high else 0.0)
				if lp == 1 and not on_high:
					var vz := (v - KICK_V0) * KICK_LIFT
					if vz > 40.0:
						_take_off(base, vz)
						break
				elif lp == 2:
					_take_off(base, v * CANYON_LIFT + CANYON_KICK)
					v *= 0.8
					break
		# fine della pista in alto: si vola giù sulla strada
		if on_high and track.deck[i] == 0:
			on_high = false
			_take_off(float(track.hgt[i]) + Track.DECK_H, 0.0)
		return false
	# in volo: il TURBO tenuto fa girare le ruote e la tiene su un po' di più
	var g := AIR_G * (float(Skills.val("ali", skill_lv)["g"]) if ali_jump else 1.0)
	if boost and battery > 0.02 and air_vz > -60.0:
		g -= AIR_THRUST
		battery = maxf(0.0, battery - dt * 0.015)
	var was := air_h
	air_vz -= g * dt
	air_h += air_vz * dt
	air_lat_v += wind_accel() * dt * (float(Skills.val("ali", skill_lv)["wind"]) if ali_jump else 1.0)
	air_lat += air_lat_v * dt
	var ground := float(track.hgt[i])
	# pista in alto: ci si atterra sopra, oppure si passa sotto, oppure si sbatte contro il bordo
	if track.deck[i] == 1:
		var top := ground + Track.DECK_H
		var entering := track.deck[posmod(i - 2, n)] == 0
		if air_h >= top - 3.0 and air_vz <= 0.0:
			on_high = true
			events["high"] = int(events.get("high", 0)) + 1
			return _land()
		if entering and air_h > top - 18.0 and air_h < top - 3.0:
			var after := 0
			for d in track.decks:
				if posmod(i - int(d["start"]), n) < 40:
					after = posmod(int(d["end"]) + 10, n)
			_course_out("Hai sbattuto contro la pista in alto!", "out_deck", float(after))
			return true
	if track.zones[i] == Track.Zone.JUMP:
		if air_h < ground - 60.0:
			_course_out("Troppo piano: sei caduto nel canyon!", "out_canyon", _jump_end(i))
			return true
		return false
	if air_h <= ground:
		# arrivato basso dopo il canyon: sbatte contro il bordo
		if track.zones[posmod(i - 3, n)] == Track.Zone.JUMP and was < ground - 12.0:
			_course_out("Troppo piano: sei caduto nel canyon!", "out_canyon", _jump_end(i))
			return true
		return _land()
	return false


func _jump_end(i: int) -> float:
	for run in track.jump_runs:
		if posmod(i - int(run[0]), track.n) < posmod(int(run[1]) - int(run[0]), track.n) + 70:
			return float(posmod(int(run[1]) + 8, track.n))
	return -1.0


## Velocità massima al bordo del canyon per non atterrare troppo duri (la rampa dopo attutisce).
func canyon_max() -> float:
	return (land_limit() * 0.8 / CANYON_SOFT - CANYON_KICK) / CANYON_LIFT


func _land() -> bool:
	var impact := -air_vz
	if _jump_end(floori(idx)) >= 0.0:
		impact *= CANYON_SOFT
	if ali_jump:
		impact *= 0.6
		ali_jump = false
	var pos := track.lane_offset(lane, idx) + air_lat
	airborne = false
	air_lat = 0.0
	air_lat_v = 0.0
	air_vz = 0.0
	if absf(pos) > Track.EDGE - 4.0:
		_course_out("Il vento ti ha portato fuori pista!", "out_wind")
		return true
	var best := lane_int()
	for L in 3:
		if absf(track.lane_offset(float(L), idx) - pos) < absf(track.lane_offset(float(best), idx) - pos):
			best = L
	lane = float(best)
	lane_target = best
	if impact > land_limit():
		_course_out("Atterraggio troppo duro!", "out_jump")
		return true
	if impact > land_limit() * 0.8:
		wobble += 0.25 * wob_k
	return false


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
	var look := int((v * v / (2.0 * brake_decel) + react + 60.0) / Track.STEP)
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
			var lim := sqrt(grip_k * rad) * curve_k(j) * (1.0 - 0.25 * minf(wobble, 1.0))
			if _special("artiglio"):
				lim *= float(sk["k"])
			var reach := sqrt(lim * lim + 2.0 * brake_decel * dd)
			r = maxf(r, clampf((v / reach - 0.85) / 0.25, 0.0, 1.0))
		if track.zone_at(j) == Track.Zone.JUMP:
			var sv := canyon_max()
			var reach_j := sqrt(sv * sv + 2.0 * brake_decel * dd)
			r = maxf(r, clampf((v / reach_j - 0.85) / 0.25, 0.0, 1.0))
			break
	var ft := track.next_feature(i, 140)
	if not ft.is_empty() and ft["type"] == Track.Zone.BRIDGE:
		var dd := maxf(track.dist_px(i, ft["dist"], lane) - react, 0.0)
		var vmax_in := entry_for(bridge_hi(), ft["climb"])
		var reach_b := sqrt(vmax_in * vmax_in + 2.0 * brake_decel * dd)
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
	tow = null
	ali_jump = false
	out_count += 1
	out_timer = out_penalty
	out_total = out_penalty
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
	on_high = false
	air_lat = 0.0
	air_lat_v = 0.0
	air_vz = 0.0
	lane_change_start = -1.0
	lane = lane_int()
	sw_start = -1.0
	sw_h = 0.0


## Varco sbagliato (troppo presto o troppo tardi): la macchina sbatte contro lo spigolo del muro,
## torna un po' indietro nella sua corsia e per mezzo secondo è trasparente.
func _gap_crash(early: bool) -> void:
	var back := float(posmod(floori(idx) - 22, track.n))
	_course_out("Troppo presto per il varco!" if early else "Troppo tardi: il varco era finito!", "out_gap")
	out_timer = 0.6
	out_total = 0.6
	out_dist = 22.0
	out_respawn = back
	ghost_t = 0.0


## Rientra in pista dopo un'uscita, in un posto libero (o aspetta un attimo).
func _respawn(cars: Array) -> void:
	var gap_back := out_dist < 100.0
	if out_respawn >= 0.0:
		var old := idx
		idx = out_respawn
		var d := fposmod(idx - old + track.n * 0.5, track.n) - track.n * 0.5
		if d > 0.0 and idx < old:
			lap += 1
		elif d < 0.0 and idx > old:
			lap -= 1
		out_respawn = -1.0
	if gap_back:
		# dopo lo schianto nel varco si rientra subito, trasparenti: nessuno da evitare
		out_dist = 150.0
		_last_i = floori(idx) % track.n
		state = State.RUN
		v = minf(v, 120.0)
		slip = 0.0
		airborne = false
		ghost_t = 0.5
		return
	_last_i = floori(idx) % track.n
	var order := [lane_int(), 1, 0, 2]
	for L in order:
		var free := true
		for c in cars:
			if c == self or c.state == State.OUT:
				continue
			if absf(c.lateral() - track.lane_offset(float(L), idx)) < CAR_W:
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
			if skill == "partenza":
				start_ready_t = float(sk["window"])
			return
	out_timer = 0.25


# ---------------------------------------------------------------- cervello (bot e pilota automatico)

func think(now: float, cars: Array) -> void:
	if state != State.RUN:
		push_input(now, false, false)
		return
	if airborne:
		_think_air(now)
		return
	jitter_t -= 1.0 / 60.0
	if jitter_t <= 0.0:
		jitter_t = 0.8
		jitter = randf_range(-0.04, 0.04) if personality == "aggressivo" else randf_range(-0.02, 0.02)
	var margin: float = {"aggressivo": 0.97, "prudente": 0.86, "tecnico": 0.94}[personality] + jitter
	var i := floori(idx)
	var reaction := v * (delay + 0.05)
	var look := int((v * v / (2.0 * brake_decel) + reaction + 80.0) / Track.STEP)
	var want_brake := false
	var canyon_need := false
	var curve_soon := false
	var dist := -reaction
	var v_eff := maxf(v + accel_now * (delay + 0.05), 0.0)   # velocità quando il comando arriva
	for k in range(1, look + 1):
		var j := i + k
		dist += track.seg_len(lane, j - 1)
		if k % 2 == 0:
			continue
		var r := track.radius_at(lane, j)
		if r < 3000.0:
			var lim := sqrt(grip_k * r) * curve_k(j) * _ice_care(j) * margin * (1.0 - 0.25 * minf(wobble, 1.0))
			if _special("artiglio"):
				lim *= float(sk["k"]) * 0.95
			if v > lim * 0.92 or (lim < vmax * CRUISE * 1.1 and k < 40):
				curve_soon = true
			if v_eff > lim and (v_eff * v_eff - lim * lim) / (2.0 * brake_decel) >= dist:
				want_brake = true
				break
		if track.crest[posmod(j, track.n)] == 3:
			var bv := bump_limit() * margin
			if v > bv * 0.95:
				curve_soon = true
			if v > bv and (v * v - bv * bv) / (2.0 * brake_decel) >= dist:
				want_brake = true
		if track.zone_at(j) == Track.Zone.JUMP and not airborne:
			var sv := canyon_max() * margin
			if v > sv * 0.95:
				curve_soon = true  # niente spinta prima di un salto preso troppo forte
			if v > sv and (v * v - sv * sv) / (2.0 * brake_decel) >= dist:
				want_brake = true
			if v < canyon_min(j) * 1.08:
				canyon_need = true
			break
	# In curva ora e oltre il limite: frena
	var r_now := track.radius_at(lane, i)
	# (si guarda la velocità che avrà quando il comando arriva davvero alle ruote)
	var vp := v + accel_now * (delay + 0.05)
	if vp > sqrt(grip_k * r_now) * curve_k(i) * _ice_care(i) * margin * 1.0:
		want_brake = true
	# in curva vicino al limite: niente spinta (i comandi arrivano con un po' di ritardo)
	var lim_now := sqrt(grip_k * r_now) * curve_k(i) * _ice_care(i) * margin
	var vb := v + maxf(accel_now, 0.0) * (delay + 0.05)
	if vb > sqrt(grip_k * r_now) * curve_k(i) * _ice_care(i) * margin * 0.85 or lim_now < vmax * CRUISE * 1.1:
		curve_soon = true
	# Ponti e giri della morte: né troppo piano né troppo forte
	var need_speed := canyon_need
	var ft := track.next_feature(i, 150)
	if not ft.is_empty():
		var climb: float = ft["climb"]
		var dd := track.dist_px(i, ft["dist"], lane) - reaction
		if ft["type"] == Track.Zone.BRIDGE:
			var v_in_max := entry_for(bridge_hi() * (margin - 0.06), climb)
			var v_in_min := entry_for(bridge_lo() * 1.2, climb)
			if v > v_in_max and (v * v - v_in_max * v_in_max) / (2.0 * brake_decel) >= dd:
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
	# il TURBO è l'acceleratore: si lascia solo per frenare, prima delle curve o per risparmiare batteria
	var reserve: float = {"aggressivo": 0.0, "prudente": 0.25, "tecnico": 0.12}[personality]
	var boost := not want_brake and not curve_soon and not airborne
	if battery < reserve and v > vmax * 0.9:
		boost = false
	if need_speed and battery > 0.03 and not airborne:
		boost = true
	if personality == "prudente" and slip > 0.0 and not need_speed:
		boost = false
	push_input(now, boost, want_brake)

	# Cambio corsia: dove non ci sono i muri si sceglie la corsia (e prima di un bivio la strada)
	if track.zone_at(i) == Track.Zone.CHANGER:
		var cs := i
		while track.zone_at(cs - 1) == Track.Zone.CHANGER and posmod(i - cs, track.n) < 400:
			cs -= 1
		var key := lap * 100000 + posmod(cs, track.n)
		if brain_lane_done != key:
			brain_lane_done = key
			brain_want = _wanted_lane(i)
		if brain_want != lane_int() and lane_change_start < 0.0 and wobble < 0.35:
			var dir := signi(brain_want - lane_int())
			if not _lane_busy(lane_int() + dir, cars):
				request_lane(dir)

	_think_gap(i, cars)

	# Mossa speciale (dopo un po' che è carica la si usa comunque, su un rettilineo)
	if special_ready():
		full_t += 1.0 / 60.0
		var late := full_t > 9.0 and not curve_soon and not want_brake
		var use := false
		match skill:
			"razzo":
				use = not curve_soon and not want_brake
			"artiglio":
				use = curve_soon
			"ricarica":
				use = battery < 0.6 or late
			"partenza":
				use = true
			"fantasma", "varco":
				use = _blocked(cars) or late
			"argano":
				use = _car_ahead(cars, float(sk["range"])) and not want_brake
			"onda":
				use = _near_count(cars, float(sk["r"]) / Track.STEP * 0.8) > 0
			"corto":
				use = _near_count(cars, float(sk["r"]) / Track.STEP * 0.8) > 0
			"ali":
				use = track.next_zone(i, Track.Zone.JUMP, 80) >= 0 or _kick_ahead(i, 80)
		if use:
			use_special(cars)
	else:
		full_t = 0.0
	# varco sicuro aperto: si passa dove c'è posto
	if varco_t > 0.0 and varco_uses > 0 and lane_change_start < 0.0:
		for dir in [-1, 1]:
			var L: int = lane_int() + dir
			if L >= 0 and L <= 2 and not _lane_busy(L, cars):
				request_lane(dir)
				break



## In volo: TURBO tenuto per arrivare alla pista in alto (i prudenti no) e scorrimenti contro il vento.
func _think_air(now: float) -> void:
	brain_steer_cd -= 1.0 / 60.0
	var i := floori(idx)
	var deck_ahead := false
	for k in range(0, 70, 5):
		if track.deck[posmod(i + k, track.n)] == 1:
			deck_ahead = true
	var want_deck := deck_ahead and not on_high and personality != "prudente"
	push_input(now, want_deck and air_vz > -60.0, false)
	var ground := float(track.hgt[posmod(i, track.n)])
	var dh := maxf(air_h - ground, 0.0)
	var t := (air_vz + sqrt(maxf(0.0, air_vz * air_vz + 2.0 * AIR_G * dh))) / AIR_G
	var pred := track.lane_offset(lane, idx) + air_lat + air_lat_v * t + 0.5 * wind_accel() * t * t
	var safe := Track.EDGE - 16.0
	if brain_steer_cd <= 0.0 and absf(pred) > safe:
		request_lane(-signi(roundi(pred)))
		brain_steer_cd = 0.35 if personality == "aggressivo" else 0.2


## Varchi: si usano per superare chi va piano davanti o per andare nella corsia voluta.
## Ogni tanto si sbaglia il momento (gli aggressivi più spesso) e si sbatte.
var brain_gap_roll := -1

func _think_gap(i: int, cars: Array) -> void:
	if lane_change_start >= 0.0 or wobble > 0.3 or sw_start >= 0.0 or hop > 0.0:
		return
	for dir in [-1, 1]:
		var g := track.gap_near(i, lane_int(), dir)
		if g.is_empty():
			continue
		var key: int = lap * 100000 + int(g["start"]) * 2 + (1 if dir > 0 else 0)
		if brain_gap_done == key:
			continue
		if brain_want != lane_int() + dir and not _blocked(cars):
			continue
		var into: int = g["into"]
		if into >= -12 and into < -4 and brain_gap_roll != key:
			brain_gap_roll = key
			var miss: float = {"aggressivo": 0.2, "prudente": 0.07}.get(personality, 0.05)
			if not is_player and randf() < miss:
				brain_gap_done = key
				request_lane(dir)
				return
		elif into >= 1 and into <= 8:
			brain_gap_done = key
			if not _lane_busy(lane_int() + dir, cars):
				request_lane(dir)
			return


## Vero se davanti, nella stessa corsia, c'è una macchina più lenta.
func _blocked(cars: Array) -> bool:
	for c in cars:
		if c == self or c.state == State.OUT or c.ghost_t > 0.0:
			continue
		if absf(c.lateral() - lateral()) < CAR_W:
			var gap: float = fposmod(c.progress() - progress() + track.n * 0.5, track.n) - track.n * 0.5
			if gap > 8.0 and gap < 70.0 and c.v < v * 0.97:
				return true
	return false


## Corsia che un avversario vuole: prima di un bivio sceglie la strada (i più bravi quella migliore).
func _wanted_lane(i: int) -> int:
	var sp := track.next_split(i, 500)
	if not sp.is_empty():
		var split_lane: int = sp["lane"]
		var main_lane := 1
		var good := split_lane if sp["best"] == "split" else main_lane
		var bad := main_lane if good == split_lane else split_lane
		match personality:
			"tecnico":
				return good
			"aggressivo":
				return good if (lap + car_name.length()) % 3 != 0 else bad
			_:
				return good if lap % 2 == 0 else main_lane
	match personality:
		"tecnico":
			return 2  # interna: strada più corta
		"aggressivo":
			return 0  # esterna: curva più veloce
	return 1

# ---------------------------------------------------------------- disegno (vista dall'alto, usata solo per le uscite)

func update_visual() -> void:
	if state == State.OUT:
		var p := 1.0 - clampf(out_timer / out_total, 0.0, 1.0)
		var fly := minf(p * 2.5, 1.0)
		position = out_from + out_dir * out_dist * (1.0 - pow(1.0 - fly, 2.0))
		rotation += 0.35
	else:
		position = track.pos_at(lane, idx)
		rotation = track.angle_at(idx)


## Vero se nella corsia L, accanto alla macchina, ce n'è già un'altra.
func _lane_busy(L: int, cars: Array) -> bool:
	for c in cars:
		if c == self or c.state == State.OUT:
			continue
		if absf(c.lateral() - track.lane_offset(float(L), idx)) < CAR_W:
			var gap: float = fposmod(c.progress() - progress() + track.n * 0.5, track.n) - track.n * 0.5
			if absf(gap) < 12.0:
				return true
	return false


## Macchine entro n campioni (avanti o dietro) sullo stesso strato.
func _near_count(cars: Array, n: float) -> int:
	var k := 0
	for c in cars:
		if c == self or c.state != State.RUN or c.layer() != layer():
			continue
		var gap: float = absf(fposmod(c.progress() - progress() + track.n * 0.5, track.n) - track.n * 0.5)
		if gap < n:
			k += 1
	return k


func _kick_ahead(i: int, n: int) -> bool:
	for kc in track.kicks:
		var d := posmod(int(kc["start"]) - i, track.n)
		if d < n:
			return true
	return false


func _car_ahead(cars: Array, px: float) -> bool:
	for c in cars:
		if c == self or c.state != State.RUN or c.layer() != layer():
			continue
		var gap: float = fposmod(c.progress() - progress(), track.n)
		if gap > 6.0 and gap * Track.STEP < px:
			return true
	return false
