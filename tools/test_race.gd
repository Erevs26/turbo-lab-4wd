extends SceneTree
## Prove della fisica di gara: muri, cambio corsia, stabilità, giro della morte e ponti.
## Uso: godot --headless -s res://tools/test_race.gd

const Track = preload("res://scripts/track.gd")
const Tracks = preload("res://scripts/tracks.gd")
const RaceCar = preload("res://scripts/race_car.gd")

var fails := 0
var track: Track


func _init() -> void:
	track = Track.new()
	track.build(Tracks.get_track("prato"))
	_test_wall()
	_test_changer()
	_test_loop()
	_test_bridge()
	_test_throttle()
	_test_switch()
	_test_split_and_surfaces()
	_test_brake_weight()
	_test_gap()
	_test_jumps()
	print("Risultato gara: %d falliti" % fails)
	track.free()
	quit()


func _check(ok: bool, what: String) -> void:
	print(("OK   " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _car(stab := 50.0, top := 50.0, brake := 55.0, weight := 150.0) -> RaceCar:
	var c := RaceCar.new()
	var st := {"top": top, "accel": 50.0, "grip": 50.0, "stab": stab, "autonomy": 50.0, "react": 50.0, "rob": 50.0, "brake": brake}
	c.setup(track, {}, {"stats": st, "style": "freccia", "draw": 1.0, "weight": weight})
	c.use_brain = false
	return c


## Primo campione (dopo da) in cui vale cond.
func _find(from: int, cond: Callable) -> int:
	for k in track.n:
		var j := (from + k) % track.n
		if cond.call(j):
			return j
	return -1


func _run(c: RaceCar, secs: float, boost := false) -> void:
	var t := 0.0
	while t < secs and c.state == RaceCar.State.RUN:
		c.push_input(t, boost, false)
		c.sim(1.0 / 60.0, t, [c])
		t += 1.0 / 60.0


func _test_wall() -> void:
	var k := _find(300, func(j): return track.zone_at(j) == Track.Zone.NONE and track.radius_at(1.0, j) > 50000.0 and track.cross[j] == 0)
	var c := _car()
	c.idx = k
	c._last_i = k
	c.v = 300.0
	c.request_lane(1)
	c.sim(1.0 / 60.0, 0.0, [c])
	_check(c.lane == 1.0 and c.v < 270.0, "cambio corsia contro il muro: resta nella corsia e rallenta (v %.0f)" % c.v)
	_check(c.wobble > 0.3, "la botta fa traballare (%.2f)" % c.wobble)
	c.free()
	# tre botte di fila: perde la stabilità ed esce
	var c2 := _car()
	c2.idx = k
	c2._last_i = k
	c2.v = 300.0
	for i in 3:
		c2.request_lane(1 if i % 2 == 0 else -1)
		c2.sim(1.0 / 60.0, i * 0.1, [c2])
	_check(c2.state == RaceCar.State.OUT and c2.events.has("out_wobble"), "tre botte vicine: esce di pista per instabilità")
	c2.free()
	# macchina molto stabile: due botte non bastano
	var c3 := _car(100.0)
	c3.idx = k
	c3._last_i = k
	c3.v = 300.0
	for i in 2:
		c3.request_lane(1)
		c3.sim(1.0 / 60.0, i * 0.1, [c3])
	_check(c3.state == RaceCar.State.RUN, "macchina stabile: due botte, resta in pista (traballa %.2f)" % c3.wobble)
	c3.free()


func _test_changer() -> void:
	var k := _find(0, func(j): return track.zone_at(j) == Track.Zone.CHANGER)
	var c := _car()
	c.idx = k + 2
	c._last_i = k + 2
	c.v = 250.0
	c.request_lane(-1)
	_run(c, 1.0)
	_check(c.lane == 0.0 and c.state == RaceCar.State.RUN, "nella zona senza muri si cambia corsia (corsia %.1f)" % c.lane)
	c.free()


func _test_loop() -> void:
	var lp: Dictionary = {}
	for ft in track.features:
		if ft["type"] == Track.Zone.LOOP:
			lp = ft
	var start: int = lp["start"]
	# lenta: cade
	var c := _car()
	c.idx = start - 2
	c._last_i = start - 2
	c.v = 200.0
	_run(c, 3.0)
	_check(c.state == RaceCar.State.OUT and (c.events.has("out_loop") or c.events.has("out_slow")), "giro della morte troppo piano: cade")
	_check(c.out_respawn >= 0.0, "dopo la caduta riparte dopo il giro della morte")
	c.free()
	# veloce con la spinta: passa
	var c2 := _car()
	c2.idx = start - 40
	c2._last_i = start - 40
	c2.v = c2.vmax
	_run(c2, 2.5, true)
	_check(c2.state == RaceCar.State.RUN and posmod(floori(c2.idx) - start, track.n) > posmod(lp["end"] - start, track.n), "giro della morte a tutta: passa (v in cima ok)")
	c2.free()


func _test_bridge() -> void:
	var br: Dictionary = {}
	for ft in track.features:
		if ft["type"] == Track.Zone.BRIDGE:
			br = ft
	var start: int = br["start"]
	# troppo piano
	var c := _car()
	c.idx = start
	c._last_i = start
	c.v = 150.0
	_run(c, 4.0)
	_check(c.state == RaceCar.State.OUT, "ponte troppo piano: cade (%s)" % c.last_msg)
	c.free()
	# troppo forte (motore potentissimo e spinta, macchina poco stabile)
	var c2 := _car(0.0, 100.0)
	c2.idx = start - 30
	c2._last_i = start - 30
	c2.v = c2.vmax * 1.3
	_run(c2, 3.0, true)
	_check(c2.state == RaceCar.State.OUT and c2.events.has("out_bridge_fast"), "ponte troppo forte: vola via (%s)" % c2.last_msg)
	c2.free()
	# giusta
	var c3 := _car()
	c3.idx = start - 30
	c3._last_i = start - 30
	c3.v = 330.0
	_run(c3, 3.0, true)
	_check(c3.state == RaceCar.State.RUN, "ponte alla velocità giusta: passa")
	c3.free()


func _test_throttle() -> void:
	var k := _find(300, func(j): return track.zone_at(j) == Track.Zone.NONE and track.radius_at(1.0, j) > 50000.0)
	var c := _car()
	c.idx = k
	c._last_i = k
	c.v = c.vmax
	_run(c, 2.0)
	_check(c.v < c.vmax * 0.8, "senza spinta la macchina rallenta (%.0f su %.0f)" % [c.v, c.vmax])
	var c2 := _car()
	c2.idx = k
	c2._last_i = k
	c2.v = c2.vmax * 0.6
	_run(c2, 2.0, true)
	_check(c2.v > c2.vmax * 0.95, "con la spinta torna veloce (%.0f)" % c2.v)
	c.free()
	c2.free()


func _test_switch() -> void:
	var sw: Dictionary = track.switches[0]
	var a: int = sw["start"]
	var res := {}
	for L in 3:
		var c := _car()
		c.idx = a - 3
		c._last_i = a - 3
		c.lane = float(L)
		c.lane_target = L
		c.v = 300.0
		var top := 0.0
		var t := 0.0
		while t < 3.0 and c.state == RaceCar.State.RUN:
			c.push_input(t, true, false)
			c.sim(1.0 / 60.0, t, [c])
			top = maxf(top, c.sw_h)
			t += 1.0 / 60.0
		res[L] = [c.lane, top]
		c.free()
	var d: int = sw["dir"]
	var over := 0 if d > 0 else 2
	_check(roundi(res[over][0]) == 2 - over and res[over][1] > 30.0, "smistatore: la corsia %d passa sopra e finisce nella %d (alto %.0f)" % [over, 2 - over, res[over][1]])
	_check(roundi(res[1][0]) == 1 - d and res[1][1] == 0.0, "smistatore: la corsia di mezzo scala di una (ora %.0f)" % res[1][0])


func _test_split_and_surfaces() -> void:
	var sp: Dictionary = track.splits[0]
	var L: int = sp["lane"]
	var mid := posmod(sp["start"] + posmod(sp["end"] - sp["start"], track.n) / 2, track.n)
	var off := absf(track.lane_offset(L, mid)) - absf(track.lane_offset(L))
	_check(off > float(sp["dist"]) * 0.9, "bivio: a metà la corsia %d è staccata di %.0f px" % [L, off])
	_check(track.has_walls(mid), "bivio: dentro il bivio ci sono i muri (niente cambi)")
	# sabbia e ghiaccio su un'altra pista
	var t2 := Track.new()
	t2.build(Tracks.get_track("deserto"))
	var ks := -1
	for k in t2.n:
		if t2.surf[0][k] == Track.Surf.SAND:
			ks = k
			break
	var c := RaceCar.new()
	var st := {"top": 50.0, "accel": 50.0, "grip": 50.0, "stab": 50.0, "autonomy": 50.0, "react": 50.0, "rob": 50.0}
	c.setup(t2, {}, {"stats": st, "style": "freccia", "draw": 1.0})
	c.use_brain = false
	c.idx = ks
	c._last_i = ks
	c.lane = 0.0
	c.lane_target = 0
	c.v = c.vmax
	var t := 0.0
	while t < 1.5:
		c.push_input(t, true, false)
		c.sim(1.0 / 60.0, t, [c])
		t += 1.0 / 60.0
	_check(c.v < c.vmax * 0.9, "sabbia: anche con la spinta si va più piano (%.0f)" % c.v)
	c.free()
	t2.free()
	var t3 := Track.new()
	t3.build(Tracks.get_track("neve"))
	var ki := -1
	for k in t3.n:
		if t3.surf[1][k] == Track.Surf.ICE and t3.radius_at(1.0, k) < 1000.0:
			ki = k
			break
	var c2 := RaceCar.new()
	c2.setup(t3, {}, {"stats": st, "style": "freccia", "draw": 1.0})
	c2.lane = 1.0
	_check(ki >= 0 and c2.curve_k(ki) < 0.7, "ghiaccio: in curva si tiene molto meno")
	c2.free()
	t3.free()


func _test_brake_weight() -> void:
	var k := _find(300, func(j): return track.zone_at(j) == Track.Zone.NONE and track.radius_at(1.0, j) > 50000.0 and absf(track.slope_at(j)) < 0.01)
	var stop := []
	for b in [15.0, 90.0]:
		var c := _car(50.0, 50.0, b)
		c.idx = k
		c._last_i = k
		c.v = 400.0
		var t := 0.0
		while t < 0.55:   # i comandi arrivano con un po' di ritardo
			c.push_input(t, false, true)
			c.sim(1.0 / 60.0, t, [c])
			t += 1.0 / 60.0
		stop.append(c.v)
		c.free()
	_check(stop[1] < stop[0] - 40.0, "freno forte: rallenta molto di più (%.0f contro %.0f)" % [stop[1], stop[0]])
	var light := _car(50.0, 50.0, 55.0, 120.0)
	var heavy := _car(50.0, 50.0, 55.0, 200.0)
	_check(heavy.loop_need() > light.loop_need() and heavy.bridge_lo() > light.bridge_lo(), "macchina pesante: serve più velocità su ponti e giri della morte")
	light.free()
	heavy.free()


func _test_gap() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	track.make_gaps(rng, 2)
	_check(not track.gaps.is_empty(), "varchi: almeno uno sulla pista (%d)" % track.gaps.size())
	if track.gaps.is_empty():
		return
	var g: Dictionary = track.gaps[0]
	var L: int = g["pair"]
	# al momento giusto: passa nell'altra corsia
	var c := _car()
	c.lane = float(L)
	c.lane_target = L
	c.idx = float(g["start"]) + 2.0
	c._last_i = floori(c.idx)
	c.v = 300.0
	c.request_lane(1)
	_run(c, 0.8)
	_check(c.state == RaceCar.State.RUN and c.lane_int() == L + 1, "varco preso bene: cambia corsia (ora %d)" % c.lane_int())
	c.free()
	# troppo presto: sbatte, torna un po' indietro ed è trasparente
	var c2 := _car()
	c2.lane = float(L)
	c2.lane_target = L
	c2.idx = float(g["start"]) - 10.0
	c2._last_i = floori(c2.idx)
	c2.v = 300.0
	var before := c2.idx
	c2.request_lane(1)
	c2.sim(1.0 / 60.0, 0.0, [c2])
	_check(c2.state == RaceCar.State.OUT and c2.events.has("out_gap"), "varco troppo presto: si schianta")
	var t := 0.0
	while t < 1.0 and c2.state != RaceCar.State.RUN:
		c2.sim(1.0 / 60.0, t, [c2])
		t += 1.0 / 60.0
	var back := before - c2.idx
	_check(c2.state == RaceCar.State.RUN and back > 5.0 and back < 40.0 and c2.lane_int() == L, "dopo lo schianto torna poco indietro nella sua corsia (%.0f campioni)" % back)
	_check(c2.ghost_t > 0.3, "e per mezzo secondo è trasparente (%.2f)" % c2.ghost_t)
	c2.free()
	track.gaps.clear()
	track.gap_pair.fill(-1)


func _test_jumps() -> void:
	if track.kicks.is_empty() or track.decks.is_empty():
		_check(false, "il Prato ha una rampa e una pista in alto")
		return
	var kc: Dictionary = track.kicks[0]
	var st: int = int(kc["start"]) - 40
	# piano: niente volo
	var c := _car()
	c.weather = {}
	c.idx = st
	c._last_i = st
	c.v = 250.0
	var flew := false
	var t := 0.0
	while t < 0.6:
		c.push_input(t, false, false)
		c.sim(1.0 / 60.0, t, [c])
		flew = flew or c.airborne
		t += 1.0 / 60.0
	_check(not flew, "rampa presa piano: non si vola")
	c.free()
	# veloce senza TURBO: vola ma non arriva in alto
	var c2 := _car(60.0, 60.0)
	c2.weather = {}
	c2.idx = st
	c2._last_i = st
	c2.v = 560.0
	var flew2 := false
	t = 0.0
	while t < 1.6 and c2.state == RaceCar.State.RUN:
		c2.push_input(t, false, false)
		c2.sim(1.0 / 60.0, t, [c2])
		flew2 = flew2 or c2.airborne
		t += 1.0 / 60.0
	_check(flew2 and not c2.on_high and c2.state == RaceCar.State.RUN, "rampa veloce: vola e atterra sulla strada")
	c2.free()
	# veloce con il TURBO tenuto: arriva sulla pista in alto
	var c3 := _car(60.0, 60.0)
	c3.weather = {}
	c3.idx = st
	c3._last_i = st
	c3.v = 560.0
	var high := false
	t = 0.0
	while t < 1.6 and c3.state == RaceCar.State.RUN:
		c3.push_input(t, true, false)
		c3.sim(1.0 / 60.0, t, [c3])
		high = high or c3.on_high
		t += 1.0 / 60.0
	_check(high, "rampa veloce con TURBO tenuto in volo: atterra sulla pista in alto (%s)" % c3.last_msg)
	c3.free()
	# vento forte senza correggere: fuori; correggendo: resta in pista
	for steer in [false, true]:
		var c4 := _car(60.0, 60.0)
		c4.weather = {"wind": 420.0, "gust": 0.0, "dir": 1, "steer": 1.0}
		c4.lane = 2.0
		c4.lane_target = 2
		c4.idx = st
		c4._last_i = st
		c4.v = 560.0
		t = 0.0
		var swiped := 0
		while t < 1.6 and c4.state == RaceCar.State.RUN:
			if steer and c4.airborne and swiped < 3 and fmod(t, 0.12) < 0.02:
				c4.request_lane(-1)
				swiped += 1
			c4.push_input(t, false, false)
			c4.sim(1.0 / 60.0, t, [c4])
			t += 1.0 / 60.0
		if steer:
			_check(c4.state == RaceCar.State.RUN, "vento forte: scorrendo il dito contro il vento resta in pista (corsia %d)" % c4.lane_int())
		else:
			_check(c4.state == RaceCar.State.OUT and c4.events.has("out_wind"), "vento forte senza correggere: vola fuori (%s)" % c4.last_msg)
		c4.free()
