extends SceneTree
## Prove delle mosse speciali (skills.gd): ogni mossa fa quello che promette e sale di livello.
## Uso: godot --headless -s res://tools/test_skills.gd

const Track = preload("res://scripts/track.gd")
const Tracks = preload("res://scripts/tracks.gd")
const RaceCar = preload("res://scripts/race_car.gd")
const Skills = preload("res://scripts/skills.gd")

var fails := 0
var track: Track
var straight := 0


func _init() -> void:
	track = Track.new()
	track.build(Tracks.get_track("prato"))
	straight = _find(300, func(j): return _flat_straight(j, 140))
	_test_levels()
	_test_razzo()
	_test_argano()
	_test_partenza()
	_test_artiglio()
	_test_ali()
	_test_fantasma()
	_test_varco()
	_test_onda_corto()
	_test_ricarica()
	print("Risultato mosse: %d falliti" % fails)
	track.free()
	quit()


func _check(ok: bool, what: String) -> void:
	print(("OK   " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _flat_straight(j: int, n: int) -> bool:
	for k in n:
		var q := (j + k) % track.n
		if track.zone_at(q) != Track.Zone.NONE or track.radius_at(1.0, q) < 50000.0 or track.cross[q] != 0 or track.lip[q] != 0 or track.deck[q] != 0 or track.crest[q] != 0:
			return false
	return true


func _find(from: int, cond: Callable) -> int:
	for k in track.n:
		var j := (from + k) % track.n
		if cond.call(j):
			return j
	return -1


func _car(skill := "ricarica", lv := 1, at := -1, v := 300.0) -> RaceCar:
	var c := RaceCar.new()
	var st := {"top": 50.0, "accel": 50.0, "grip": 50.0, "stab": 60.0, "autonomy": 50.0, "react": 50.0, "rob": 50.0, "brake": 55.0}
	c.setup(track, {}, {"stats": st, "style": "freccia", "draw": 1.0, "weight": 150.0, "skill": skill, "skill_lv": lv})
	c.use_brain = false
	c.weather = {}
	var k := straight if at < 0 else at
	c.idx = k
	c._last_i = k
	c.v = v
	c.start_ready_t = 0.0
	return c


func _run(cars: Array, secs: float, boost := true) -> void:
	var t := 0.0
	while t < secs:
		for c in cars:
			if c.state == RaceCar.State.RUN:
				c.push_input(t, boost, false)
			c.sim(1.0 / 60.0, t, cars)
		t += 1.0 / 60.0


func _test_levels() -> void:
	for id in Skills.ORDER:
		_check(Skills.SKILLS.has(id) and Skills.stats_text(id, 1) != "" and Skills.stats_text(id, 1) != Skills.stats_text(id, 5), "%s: 5 livelli con numeri che crescono (%s → %s)" % [id, Skills.stats_text(id, 1), Skills.stats_text(id, 5)])
	var d := Skills.ensure({})
	_check(d["sel"] == ["ricarica"] and int(d["lv"]["razzo"]) == 1, "salvataggio nuovo: mosse al livello 1, scelta Ricarica")


func _test_razzo() -> void:
	var a := _car("razzo", 1)
	var b := _car("razzo", 5)
	var n := _car("ricarica", 1)
	for c in [a, b]:
		c.gauge = 1.0
		_check(c.use_special([c]), "razzo livello %d: si usa con la barra piena" % c.skill_lv)
	_run([a], 2.0)
	_run([b], 2.0)
	_run([n], 2.0)
	_check(a.v > n.v + 15.0 and b.v > a.v, "razzo: più veloce senza (%.0f) < liv 1 (%.0f) < liv 5 (%.0f)" % [n.v, a.v, b.v])
	var e := _car("razzo")
	e.gauge = 0.4
	_check(not e.use_special([e]), "razzo: con la barra non piena non parte")
	for c in [a, b, n, e]:
		c.free()


func _test_argano() -> void:
	var lead := _car("ricarica", 1, straight + 30, 300.0)
	var me := _car("argano", 3, straight, 300.0)
	me.gauge = 1.0
	_check(me.use_special([me, lead]), "argano: aggancia la macchina davanti")
	var b0 := me.battery
	var t := 0.0
	while t < 1.6:
		lead.push_input(t, true, false)
		me.push_input(t, false, false)
		lead.sim(1.0 / 60.0, t, [me, lead])
		me.sim(1.0 / 60.0, t, [me, lead])
		t += 1.0 / 60.0
	var gap := fposmod(lead.progress() - me.progress(), track.n)
	_check(gap < 14.0 and gap > 8.0, "argano: tirato vicino alla macchina davanti (distanza %.1f campioni)" % gap)
	_check(absf(me.v - lead.v) < 25.0, "argano: va alla stessa velocità di chi traina (%.0f / %.0f)" % [me.v, lead.v])
	_check(me.battery >= b0 - 0.0001, "argano: trainato non consuma batteria")
	var lone := _car("argano", 1)
	lone.gauge = 1.0
	_check(not lone.use_special([lone]) and lone.gauge >= 1.0, "argano: senza nessuno davanti non parte e la barra resta piena")
	for c in [lead, me, lone]:
		c.free()


func _test_partenza() -> void:
	var c := _car("partenza", 3, -1, 0.0)
	c.set_skill("partenza", 3)
	_check(c.special_ready(), "partenza lampo: pronta al via senza barra")
	var n := _car("ricarica", 1, -1, 0.0)
	c.use_special([c])
	_run([c], 1.5)
	_run([n], 1.5)
	_check(c.v > n.v + 40.0, "partenza lampo: scatta molto di più (%.0f contro %.0f)" % [c.v, n.v])
	var late := _car("partenza", 3, -1, 0.0)
	late.set_skill("partenza", 3)
	_run([late], 4.0)
	_check(not late.special_ready(), "partenza lampo: dopo qualche secondo non si può più usare")
	for x in [c, n, late]:
		x.free()


func _test_artiglio() -> void:
	# curva stretta presa troppo forte
	var k := _find(0, func(j): return track.radius_at(1.0, j) < 400.0 and track.zone_at(j) == Track.Zone.NONE)
	var res := []
	for use in [false, true]:
		var c := _car("artiglio", 5, k - 20, 0.0)
		var lim := sqrt(c.grip_k * track.radius_at(1.0, k)) * c.curve_k(k)
		c.v = lim * 1.5
		if use:
			c.gauge = 1.0
			c.use_special([c])
		_run([c], 0.8)
		res.append(c.state == RaceCar.State.RUN)
		c.free()
	_check(not res[0] and res[1], "artiglio: curva da frenare presa a tutta, senza esce (%s), con resta in pista (%s)" % [not res[0], res[1]])


func _test_ali() -> void:
	if track.kicks.is_empty():
		_check(false, "il Prato ha una rampa")
		return
	var st: int = int(track.kicks[0]["start"]) - 30
	var dist := []
	for use in [false, true]:
		var c := _car("ali", 5, st, 520.0)
		if use:
			c.gauge = 1.0
			c.use_special([c])
		var t := 0.0
		var take := -1.0
		var land := -1.0
		while t < 3.0 and c.state == RaceCar.State.RUN:
			c.push_input(t, false, false)
			c.sim(1.0 / 60.0, t, [c])
			if c.airborne and take < 0.0:
				take = c.progress()
			if take >= 0.0 and not c.airborne and land < 0.0:
				land = c.progress()
			t += 1.0 / 60.0
		dist.append(land - take)
		c.free()
	_check(dist[1] > dist[0] * 1.2, "ali di vetro: salto più lungo (%.0f contro %.0f campioni)" % [dist[1], dist[0]])


func _test_fantasma() -> void:
	var c := _car("fantasma", 2)
	c.gauge = 1.0
	c.use_special([c])
	_check(c.ghost_t > 2.5, "fantasma: trasparente per %.1f s" % c.ghost_t)
	c.free()


func _test_varco() -> void:
	var c := _car("varco", 3)
	_check(track.has_walls(straight), "prova varco: qui ci sono i muri tra le corsie")
	c.gauge = 1.0
	c.use_special([c])
	c.request_lane(1)
	_run([c], 0.6)
	_check(c.lane_int() == 2 and not c.events.has("wall"), "varco sicuro: passa nella corsia accanto attraverso il muro")
	c.request_lane(-1)
	_run([c], 0.6)
	_check(c.lane_int() == 1, "varco sicuro liv 3: secondo passaggio")
	c.request_lane(-1)
	_run([c], 0.6)
	_check(c.lane_int() == 1 and c.events.has("wall"), "varco sicuro: finiti i passaggi si torna a sbattere")
	c.free()


func _test_onda_corto() -> void:
	var me := _car("onda", 4, straight)
	var near := _car("ricarica", 1, straight + 8)
	var far := _car("ricarica", 1, straight + 120)
	me.gauge = 1.0
	me.use_special([me, near, far])
	_check(near.wobble > 0.3 and far.wobble == 0.0, "onda d'urto: fa traballare chi è vicino (%.2f), non chi è lontano" % near.wobble)
	var z := _car("corto", 5, straight)
	var a := _car("ricarica", 1, straight + 10)
	var b := _car("ricarica", 1, straight - 12)
	var c := _car("ricarica", 1, straight + 30)
	z.gauge = 1.0
	z.use_special([z, a, b, c])
	_check(a.battery < 0.85 and b.battery < 0.85 and c.battery < 0.85, "corto circuito liv 5: scarica 3 avversari (%.2f %.2f %.2f)" % [a.battery, b.battery, c.battery])
	var z1 := _car("corto", 1, straight)
	var d := _car("ricarica", 1, straight + 10)
	var e := _car("ricarica", 1, straight + 30)
	z1.gauge = 1.0
	z1.use_special([z1, d, e])
	_check(d.battery < 1.0 and e.battery >= 1.0, "corto circuito liv 1: solo il più vicino")
	for x in [me, near, far, z, a, b, c, z1, d, e]:
		x.free()


func _test_ricarica() -> void:
	var c := _car("ricarica", 5)
	c.battery = 0.4
	c.gauge = 1.0
	c.use_special([c])
	_check(c.battery > 0.7, "ricarica liv 5: batteria su (%.2f)" % c.battery)
	var b0 := c.battery
	_run([c], 2.0)
	_check(c.battery >= b0 - 0.001, "ricarica: niente consumo mentre dura")
	c.free()
