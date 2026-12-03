extends Control
## Strumenti di analisi: bilanciamento, curve del motore, banco a rulli, statistiche.

const BL = preload("res://scripts/build_logic.gd")
const Catalog = preload("res://scripts/catalog.gd")

signal bench_finished

var build: Dictionary
var mode := "balance"
var info := {}
var circuit := {}
var bench_t := -1.0
const BENCH_LEN := 6.0


func setup(p_build: Dictionary) -> void:
	build = p_build
	refresh()


func refresh() -> void:
	if build.is_empty() or BL.chassis(build).is_empty():
		info = {}
	else:
		circuit = BL.check_circuit(build)
		info = BL.compute(build, circuit)
	queue_redraw()


var bench_running := false


func start_bench() -> void:
	bench_t = 0.0
	bench_running = true


func _process(delta: float) -> void:
	if bench_running:
		bench_t += delta
		if bench_t >= BENCH_LEN:
			bench_t = BENCH_LEN
			bench_running = false
			bench_finished.emit()
		queue_redraw()


func _font() -> Font:
	return ThemeDB.fallback_font


func _text(pos: Vector2, s: String, fs := 15, col := Color("1f2d3d"), w := -1.0, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	draw_string(_font(), pos, Game.it(s), align, w, fs, col)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("f6f8fb"))
	if info.is_empty():
		_text(Vector2(0, size.y * 0.5), "Monta almeno il telaio per vedere l'analisi", 20, Color(0.12, 0.18, 0.24, 0.6), size.x, HORIZONTAL_ALIGNMENT_CENTER)
		return
	match mode:
		"balance":
			_draw_balance()
		"motor":
			_draw_motor()
		"bench":
			_draw_bench()
		"stats":
			_draw_stats()


# ---------------------------------------------------------------- bilanciamento

func _draw_balance() -> void:
	var ch := BL.chassis(build)
	var md: Dictionary = ch["mounts"]
	var L := float(ch["length"])
	var top_c := Vector2(size.x * 0.5, size.y * 0.30)
	var sc := minf(size.x * 0.75 / L, size.y * 0.32 / 1.1)
	var cog: Vector3 = info["cog"]
	_text(Vector2(16, 26), "VISTA DALL'ALTO", 14, Color("2a6fb0"))
	var poly := PackedVector2Array()
	for p in ch["outline"]:
		poly.append(top_c + Vector2(p[1], p[0]) * sc)
	poly.append(poly[0])
	draw_polyline(poly, Color(0.12, 0.18, 0.24, 0.4), 2.0)
	# pezzi come cerchi proporzionali al peso
	for m in build["mounts"]:
		if m == "chassis":
			continue
		var p := BL.part(build["mounts"][m])
		var pos: Array = md[m]["pos"]
		var c := top_c + Vector2(pos[2], pos[0]) * sc
		var rr := sqrt(float(p.get("weight", 1))) * 2.2
		draw_circle(c, rr, Color(p.get("color", "778899")).lightened(0.2))
	# assi delle ruote
	var fz: float = md["wheel_fl"]["pos"][2]
	var rz: float = md["wheel_rl"]["pos"][2]
	for z in [fz, rz]:
		draw_line(top_c + Vector2(z, -0.5) * sc, top_c + Vector2(z, 0.5) * sc, Color(0.12, 0.18, 0.24, 0.25), 2.0)
	# baricentro
	var cg := top_c + Vector2(cog.z, cog.x) * sc
	_cross(cg, Color("e07b00"))
	# vista laterale
	var side_c := Vector2(size.x * 0.5, size.y * 0.72)
	_text(Vector2(16, size.y * 0.53), "VISTA DI LATO", 14, Color("2a6fb0"))
	draw_line(side_c + Vector2(-L * 0.6, 0) * sc, side_c + Vector2(L * 0.6, 0) * sc, Color(0.12, 0.18, 0.24, 0.5), 2.0)
	for z in [fz, rz]:
		var wr := BL.tire_radius(build, "wheel_fl" if z < 0 else "wheel_rl")
		draw_arc(side_c + Vector2(z, -wr) * sc, wr * sc, 0, TAU, 24, Color(0.12, 0.18, 0.24, 0.5), 2.0)
	var deck := BL.deck_y(build)
	draw_line(side_c + Vector2(-L * 0.5, -deck) * sc, side_c + Vector2(L * 0.5, -deck) * sc, Color(ch["color"]).lightened(0.4), 4.0)
	var cs := side_c + Vector2(cog.z, -cog.y) * sc
	_cross(cs, Color("e07b00"))
	# numeri
	var rear: float = info["rear_frac"]
	var x0 := 16.0
	var y0 := size.y - 70
	_text(Vector2(x0, y0), "Peso: %d g / limite %d g" % [int(info["weight"]), int(Catalog.WEIGHT_LIMIT)], 16, Color("d43c3c") if float(info["weight"]) > Catalog.WEIGHT_LIMIT else Color("1f2d3d"))
	_text(Vector2(x0, y0 + 22), "Peso: %d%% davanti, %d%% dietro  ·  baricentro alto %d mm  ·  spostato di %d mm %s" % [
		roundi((1.0 - rear) * 100), roundi(rear * 100), roundi(cog.y * 100), roundi(absf(cog.x) * 100), "a destra" if cog.x > 0 else "a sinistra"], 15)
	var advice := "Bilanciamento buono."
	if rear < 0.45:
		advice = "Troppo peso davanti: le ruote posteriori slittano. Sposta la batteria indietro."
	elif rear > 0.65:
		advice = "Troppo peso dietro: sui salti si impenna. Sposta la batteria in avanti o aggiungi smorzatori."
	elif absf(cog.x) > 0.02:
		advice = "Peso sbilanciato di lato: in una direzione di curva tiene meno."
	elif cog.y > 0.17:
		advice = "Baricentro alto: gomme più piccole o telaio basso aiutano la stabilità."
	_text(Vector2(x0, y0 + 46), advice, 15, Color("1f9d4a"))


func _cross(c: Vector2, col: Color) -> void:
	draw_circle(c, 10, Color(col, 0.3))
	draw_line(c - Vector2(14, 0), c + Vector2(14, 0), col, 3.0)
	draw_line(c - Vector2(0, 14), c + Vector2(0, 14), col, 3.0)
	_text(c + Vector2(14, -10), "baricentro", 13, col)


# ---------------------------------------------------------------- motore

func _chart_frame(r: Rect2, xlab: String, ylab: String) -> void:
	draw_rect(r, Color(1, 1, 1, 1))
	for i in 5:
		var y := r.position.y + r.size.y * i / 4.0
		draw_line(Vector2(r.position.x, y), Vector2(r.end.x, y), Color(0.12, 0.18, 0.24, 0.08))
	draw_line(r.position + Vector2(0, r.size.y), r.end, Color(0.12, 0.18, 0.24, 0.5), 2.0)
	draw_line(r.position, r.position + Vector2(0, r.size.y), Color(0.12, 0.18, 0.24, 0.5), 2.0)
	_text(Vector2(r.end.x - 200, r.end.y + 20), xlab, 13, Color(0.12, 0.18, 0.24, 0.6), 200, HORIZONTAL_ALIGNMENT_RIGHT)
	_text(r.position + Vector2(6, -6), ylab, 13, Color(0.12, 0.18, 0.24, 0.6))


func _draw_motor() -> void:
	var V: float = info["volt"]
	var cur: String = build["mounts"].get("motor", "")
	var r := Rect2(60, 40, size.x * 0.58, size.y - 120)
	var max_rpm := 0.0
	var max_t := 0.0
	for p in BL.parts_in("motore"):
		max_rpm = maxf(max_rpm, float(p["kv"]) * V)
		max_t = maxf(max_t, float(p["kt"]) * V)
	max_rpm *= 1.05
	max_t *= 1.1
	_chart_frame(r, "giri al minuto (a %.1f V)" % V, "coppia mN·m")
	for i in 5:
		var rv := max_rpm * i / 4.0
		_text(Vector2(r.position.x + r.size.x * i / 4.0 - 20, r.end.y + 16), "%dk" % roundi(rv / 1000.0), 12, Color(0.12, 0.18, 0.24, 0.5))
	var ly := 40.0
	for p in BL.parts_in("motore"):
		var rpm0 := float(p["kv"]) * V
		var t0 := float(p["kt"]) * V
		var a := r.position + Vector2(0, r.size.y * (1.0 - t0 / max_t))
		var b := r.position + Vector2(r.size.x * rpm0 / max_rpm, r.size.y)
		var sel: bool = p["id"] == cur
		var col := Color(p["color"])
		draw_line(a, b, col if sel else Color(col, 0.35), 4.0 if sel else 2.0, true)
		if sel:
			# curva di potenza (tratteggiata)
			var pts := PackedVector2Array()
			for i in 21:
				var u := i / 20.0
				var pw := u * (1.0 - u) * 4.0
				pts.append(r.position + Vector2(r.size.x * rpm0 / max_rpm * u, r.size.y * (1.0 - pw * 0.6)))
			draw_polyline(pts, Color(col, 0.7), 2.0, true)
		_text(Vector2(r.end.x + 20, ly), ("● " if sel else "○ ") + p["name"], 14, col if sel else Color(0.12, 0.18, 0.24, 0.6))
		ly += 22
	if cur == "":
		_text(Vector2(r.end.x + 20, ly + 20), "Monta un motore per i dettagli", 14, Color("e07b00"))
		return
	var M := BL.part(cur)
	var rpm0 := float(M["kv"]) * V
	var t0 := float(M["kt"]) * V
	var pmax := rpm0 * TAU / 60.0 * t0 * 0.001 / 4.0
	ly += 16
	for line in [
		"Con questa batteria (%.1f V):" % V,
		"Giri a vuoto: %d giri/min" % roundi(rpm0),
		"Coppia di stallo: %.2f mN·m" % t0,
		"Potenza massima: %.2f W" % pmax,
		"Corrente di stallo: %.1f A" % (float(M["ka"]) * V),
		"Tensione max motore: %.1f V" % float(M["vmax"]),
		"Velocità stimata: %.1f km/h" % (float(info["v_top"]) * 3.6),
	]:
		_text(Vector2(r.end.x + 20, ly), line, 14)
		ly += 20
	# velocità con ogni rapporto
	ly += 10
	_text(Vector2(r.end.x + 20, ly), "Velocità con ogni rapporto:", 14, Color("2a6fb0"))
	ly += 8
	var rw: float = info["r_wheel"]
	for g in BL.parts_in("ingranaggi"):
		var v := rpm0 / 60.0 / float(g["ratio"]) * TAU * rw * 0.75 * 3.6
		ly += 20
		var sel: bool = build["mounts"].get("gear", "") == g["id"]
		draw_rect(Rect2(r.end.x + 100, ly - 12, v * 4.0, 12), Color(g["color"]) if sel else Color(g["color"], 0.4))
		_text(Vector2(r.end.x + 20, ly), "%s" % str(g["ratio"]).replace(".", ","), 13)
		_text(Vector2(r.end.x + 106 + v * 4.0, ly), "%.1f km/h" % v, 12, Color(0.12, 0.18, 0.24, 0.7))


# ---------------------------------------------------------------- banco a rulli

func _draw_bench() -> void:
	var vt: float = info["v_top"] * 3.6
	var a0: float = info["accel"] * 3.6
	var r := Rect2(60, 50, size.x - 120, size.y * 0.5)
	var tmax := BENCH_LEN
	var vmax_axis := maxf(vt * 1.25, 10.0)
	_chart_frame(r, "tempo (s)", "velocità km/h")
	for i in 7:
		_text(Vector2(r.position.x + r.size.x * i / 6.0 - 6, r.end.y + 16), str(i), 12, Color(0.12, 0.18, 0.24, 0.5))
	var tt := clampf(bench_t, 0.0, tmax) if bench_t >= 0.0 else 0.0
	var pts := PackedVector2Array()
	var steps := 60
	var v_now := 0.0
	for i in steps + 1:
		var ts := tmax * i / steps
		if ts > tt:
			break
		var v := vt * (1.0 - exp(-ts * a0 / maxf(vt, 0.1)))
		v_now = v
		pts.append(r.position + Vector2(r.size.x * ts / tmax, r.size.y * (1.0 - v / vmax_axis)))
	if pts.size() > 1:
		draw_polyline(pts, Color("e07b00"), 3.0, true)
	# rulli animati
	var roll_c := Vector2(size.x * 0.5, r.end.y + 70)
	var ang := tt * v_now * 0.5
	for dx in [-60.0, 60.0]:
		draw_circle(roll_c + Vector2(dx, 0), 26, Color("37474f"))
		draw_line(roll_c + Vector2(dx, 0), roll_c + Vector2(dx, 0) + Vector2.from_angle(ang) * 24, Color("1f2d3d"), 3.0)
	if bench_t < 0.0:
		_text(Vector2(0, roll_c.y + 60), "Premi «Avvia prova» per mettere la macchina sui rulli", 16, Color(0.12, 0.18, 0.24, 0.7), size.x, HORIZONTAL_ALIGNMENT_CENTER)
		return
	var t80 := -log(0.2) * vt / maxf(a0, 0.01)
	var lines := [
		"Velocità: %.1f km/h" % v_now,
		"Velocità massima: %.1f km/h" % vt,
		"Da 0 all'80%%: %.2f s" % t80,
		"Corrente media: %.2f A" % float(info["current"]),
		"Durata batteria: %.1f min" % (float(info["run_time"]) / 60.0),
	]
	var y := roll_c.y + 50
	for i in lines.size():
		_text(Vector2(40 + (i % 3) * (size.x - 80) / 3.0, y + (i / 3) * 24), lines[i], 15)
	if not circuit.get("errors", []).is_empty():
		_text(Vector2(0, y + 60), "Attenzione: il circuito ha errori, in pista la macchina non partirebbe.", 15, Color("d43c3c"), size.x, HORIZONTAL_ALIGNMENT_CENTER)


# ---------------------------------------------------------------- statistiche

## Pagella: grafico a ragnatela con la macchina in uso e, tratteggiate, le altre macchine del garage.
func _draw_stats() -> void:
	var s: Dictionary = info["stats"]
	var st: Dictionary = Game.STYLES[info["style"]]
	_text(Vector2(24, 34), "Stile: %s  ·  %s" % [st["name"], st["desc"]], 20, Color("e07b00"))
	var c := Vector2(size.x * 0.36, size.y * 0.55)
	var R := minf(size.x * 0.27, size.y * 0.36)
	var keys: Array = Game.STAT_KEYS
	var n := keys.size()
	# griglia
	for ring in [0.25, 0.5, 0.75, 1.0]:
		var pts := PackedVector2Array()
		for i in n + 1:
			pts.append(c + _axis(i, n) * R * ring)
		draw_polyline(pts, Color(0.12, 0.18, 0.24, 0.12 if ring < 1.0 else 0.3), 1.5, true)
	for i in n:
		draw_line(c, c + _axis(i, n) * R, Color(0.12, 0.18, 0.24, 0.12), 1.5)
		var lp := c + _axis(i, n) * (R + 26)
		_text(lp + Vector2(-60, 6), Game.STAT_NAMES[keys[i]], 15, Color("1f2d3d"), 120, HORIZONTAL_ALIGNMENT_CENTER)
	# le altre macchine del garage
	var legend := []
	for si in Game.SLOT_COUNT:
		if si == Game.active_slot:
			continue
		var b := Game.slot_build(si)
		if not BL.missing(b).is_empty():
			continue
		var ss: Dictionary = BL.compute(b)["stats"]
		var col := Game.slot_color(si)
		var pts2 := PackedVector2Array()
		for i in n + 1:
			pts2.append(c + _axis(i, n) * R * clampf(float(ss[keys[i % n]]) / 100.0, 0.03, 1.0))
		for k in pts2.size() - 1:
			if k % 1 == 0:
				_dash(pts2[k], pts2[k + 1], Color(col, 0.85))
		legend.append(["Macchina %d" % (si + 1), col, true])
	# macchina in uso
	var poly := PackedVector2Array()
	for i in n:
		poly.append(c + _axis(i, n) * R * clampf(float(s[keys[i]]) / 100.0, 0.03, 1.0))
	draw_colored_polygon(poly, Color(1.0, 0.54, 0.12, 0.3))
	var outline := poly.duplicate()
	outline.append(poly[0])
	draw_polyline(outline, Color("ff8a1f"), 3.0, true)
	for p in poly:
		draw_circle(p, 4.5, Color("ff8a1f"))
	legend.push_front(["Questa macchina", Color("ff8a1f"), false])
	# valori e legenda
	var x := size.x * 0.68
	var y := 80.0
	for k in keys:
		_text(Vector2(x, y + 14), Game.STAT_NAMES[k], 16)
		var w := size.x - x - 70
		draw_rect(Rect2(x + 100, y + 2, w - 100, 14), Color("e6ebf0"))
		draw_rect(Rect2(x + 100, y + 2, (w - 100) * float(s[k]) / 100.0, 14), Color("ff8a1f"))
		_text(Vector2(x + w + 8, y + 15), str(roundi(s[k])), 16)
		y += 30
	var wt := float(info["weight"])
	_text(Vector2(x, y + 14), "Peso", 16)
	_text(Vector2(x + 100, y + 15), "%d g su %d" % [int(wt), int(Catalog.WEIGHT_LIMIT)], 16, Color("d43c3c") if wt > Catalog.WEIGHT_LIMIT else Color("1f2d3d"))
	y += 30
	y += 16
	for lg in legend:
		draw_line(Vector2(x, y), Vector2(x + 30, y), lg[1], 3.0)
		_text(Vector2(x + 40, y + 6), lg[0] + (" (tratteggiata)" if lg[2] else ""), 14, Color("1f2d3d"))
		y += 24
	var miss := BL.missing(build)
	if not miss.is_empty():
		_text(Vector2(24, size.y - 20), "Mancano: " + ", ".join(miss) + ". I valori sono provvisori.", 15, Color("d43c3c"), size.x - 48)


func _axis(i: int, n: int) -> Vector2:
	return Vector2.from_angle(-PI * 0.5 + TAU * float(i % n) / float(n))


func _dash(a: Vector2, b: Vector2, col: Color) -> void:
	var L := a.distance_to(b)
	var d := (b - a) / maxf(L, 0.001)
	var u := 0.0
	while u < L:
		draw_line(a + d * u, a + d * minf(u + 8.0, L), col, 2.0)
		u += 14.0
