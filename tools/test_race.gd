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
	print("Risultato gara: %d falliti" % fails)
	track.free()
	quit()


func _check(ok: bool, what: String) -> void:
	print(("OK   " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _car(stab := 50.0, top := 50.0) -> RaceCar:
	var c := RaceCar.new()
	var st := {"top": top, "accel": 50.0, "grip": 50.0, "stab": stab, "autonomy": 50.0, "react": 50.0, "rob": 50.0}
	c.setup(track, {}, {"stats": st, "style": "freccia", "draw": 1.0})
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
