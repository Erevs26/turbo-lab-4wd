extends Control
## Strumenti di analisi: bilanciamento, curve del motore, banco a rulli, statistiche.

const BL = preload("res://scripts/build_logic.gd")
const Catalog = preload("res://scripts/catalog.gd")
const BU = preload("res://scripts/bench_ui.gd")

const INK := Color("1f2d3d")
const MUTED := Color("6b7a8c")
const BLUE := Color("2a6fb0")
const ORANGE := Color("ff8a1f")
const GOOD := Color("1f9d4a")
const BAD := Color("d43c3c")

signal bench_finished

var build: Dictionary
var mode := "balance"
var info := {}
var circuit := {}
var bench_t := -1.0
var grow := 1.0          # animazione all'apertura (0 -> 1)
var _last_mode := ""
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
	if visible and mode != _last_mode:
		_last_mode = mode
		grow = 0.0
	if not visible:
		_last_mode = ""
	if grow < 1.0:
		grow = minf(1.0, grow + delta * 2.2)
		queue_redraw()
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


## Carta bianca con l'ombra e il titolo in alto: il contenitore di ogni grafico.
func _card(r: Rect2, title := "", accent := BLUE) -> Rect2:
	var sh := StyleBoxFlat.new()
	sh.bg_color = Color.WHITE
	sh.set_corner_radius_all(14)
	sh.shadow_color = Color(0.12, 0.18, 0.24, 0.08)
	sh.shadow_size = 8
	sh.shadow_offset = Vector2(0, 3)
	sh.border_color = Color("e6ebf0")
	sh.set_border_width_all(1)
	draw_style_box(sh, r)
	if title != "":
		draw_rect(Rect2(r.position + Vector2(16, 18), Vector2(4, 16)), accent)
		_text(r.position + Vector2(28, 32), title, 14, accent)
		return Rect2(r.position + Vector2(16, 44), r.size - Vector2(32, 56))
	return r.grow(-16)


## Casella con un numero grande, l'etichetta e un'icona di prestazione.
func _tile(r: Rect2, label: String, value: String, col: Color, icon := "") -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(col, 0.08)
	sb.set_corner_radius_all(10)
	sb.border_width_left = 4
	sb.border_color = col
	draw_style_box(sb, r)
	var x := r.position.x + 14
	if icon != "":
		BU.draw_stat(self, icon, Vector2(x + 8, r.position.y + r.size.y * 0.5), 9.0, col)
		x += 26
	_text(Vector2(x, r.position.y + r.size.y * 0.5 - 2), value, 20, col.darkened(0.15))
	_text(Vector2(x, r.position.y + r.size.y * 0.5 + 16), label, 12, MUTED)


## Riquadro colorato con un consiglio.
func _callout(r: Rect2, txt: String, col: Color) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(col, 0.1)
	sb.set_corner_radius_all(10)
	draw_style_box(sb, r)
	draw_circle(r.position + Vector2(20, r.size.y * 0.5), 9.0, col)
	_text(r.position + Vector2(16.5, r.size.y * 0.5 + 5), "!" if col != GOOD else "✓", 13, Color.WHITE)
	draw_multiline_string(_font(), r.position + Vector2(38, r.size.y * 0.5 - 2), Game.it(txt), HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 46, 14, 2, INK)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("eef1f5"))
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
	var gap := 12.0
	var cw := size.x * 0.62
	var top_r := _card(Rect2(0, 0, cw - gap * 0.5, size.y * 0.52 - gap * 0.5), "VISTA DALL'ALTO")
	var side_r := _card(Rect2(0, size.y * 0.52 + gap * 0.5, cw - gap * 0.5, size.y * 0.48 - gap * 0.5), "VISTA DI LATO")
	var top_c := top_r.get_center()
	var sc := minf(top_r.size.x * 0.8 / L, top_r.size.y * 0.85 / 1.1)
	var cog: Vector3 = info["cog"]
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
	var side_c := side_r.get_center() + Vector2(0, side_r.size.y * 0.12)
	draw_line(side_c + Vector2(-L * 0.6, 0) * sc, side_c + Vector2(L * 0.6, 0) * sc, Color(0.12, 0.18, 0.24, 0.5), 2.0)
	for z in [fz, rz]:
		var wr := BL.tire_radius(build, "wheel_fl" if z < 0 else "wheel_rl")
		draw_arc(side_c + Vector2(z, -wr) * sc, wr * sc, 0, TAU, 24, Color(0.12, 0.18, 0.24, 0.5), 2.0)
	var deck := BL.deck_y(build)
	draw_line(side_c + Vector2(-L * 0.5, -deck) * sc, side_c + Vector2(L * 0.5, -deck) * sc, Color(ch["color"]).lightened(0.4), 4.0)
	var cs := side_c + Vector2(cog.z, -cog.y) * sc
	_cross(cs, Color("e07b00"))
	# numeri: caselle e consiglio
	var rear: float = info["rear_frac"]
	var rx := cw + gap * 0.5
	var nr := _card(Rect2(rx, 0, size.x - rx, size.y), "NUMERI", BLUE)
	var wt := float(info["weight"])
	var th := 56.0
	var y := nr.position.y
	_tile(Rect2(nr.position.x, y, nr.size.x, th), "peso su %d g" % int(BL.weight_limit()), "%d g" % int(wt), BAD if wt > BL.weight_limit() else BLUE, "weight")
	y += th + 8
	# davanti / dietro con la barra divisa
	_text(Vector2(nr.position.x, y + 14), "Davanti %d%%" % roundi((1.0 - rear) * 100), 14, INK)
	_text(Vector2(nr.position.x, y + 14), "Dietro %d%%" % roundi(rear * 100), 14, INK, nr.size.x, HORIZONTAL_ALIGNMENT_RIGHT)
	var br := Rect2(nr.position.x, y + 22, nr.size.x, 14)
	draw_rect(Rect2(br.position, Vector2(br.size.x * (1.0 - rear), br.size.y)), Color("4dabf7"))
	draw_rect(Rect2(br.position + Vector2(br.size.x * (1.0 - rear), 0), Vector2(br.size.x * rear, br.size.y)), ORANGE)
	draw_line(Vector2(br.position.x + br.size.x * 0.45, br.position.y - 3), Vector2(br.position.x + br.size.x * 0.45, br.end.y + 3), Color(INK, 0.4), 1.5)
	draw_line(Vector2(br.position.x + br.size.x * 0.35, br.position.y - 3), Vector2(br.position.x + br.size.x * 0.35, br.end.y + 3), Color(INK, 0.4), 1.5)
	_text(Vector2(nr.position.x, br.end.y + 16), "zona ideale: dietro tra 55% e 65%", 12, MUTED, nr.size.x, HORIZONTAL_ALIGNMENT_CENTER)
	y += 70
	_tile(Rect2(nr.position.x, y, nr.size.x, th), "altezza del baricentro", "%d mm" % roundi(cog.y * 100), Color("c26a00") if cog.y > 0.17 else GOOD, "stab")
	y += th + 8
	_tile(Rect2(nr.position.x, y, nr.size.x, th), "spostato " + ("a destra" if cog.x > 0 else "a sinistra"), "%d mm" % roundi(absf(cog.x) * 100), Color("c26a00") if absf(cog.x) > 0.02 else GOOD, "grip")
	y += th + 12
	var advice := "Bilanciamento buono."
	var acol := GOOD
	if rear < 0.45:
		advice = "Troppo peso davanti: le ruote posteriori slittano. Sposta la batteria indietro."
		acol = BAD
	elif rear > 0.65:
		advice = "Troppo peso dietro: sui salti si impenna. Sposta la batteria in avanti o aggiungi smorzatori."
		acol = BAD
	elif absf(cog.x) > 0.02:
		advice = "Peso sbilanciato di lato: in una direzione di curva tiene meno."
		acol = Color("c26a00")
	elif cog.y > 0.17:
		advice = "Baricentro alto: gomme più piccole o telaio basso aiutano la stabilità."
		acol = Color("c26a00")
	_callout(Rect2(nr.position.x, y, nr.size.x, 84), advice, acol)


func _cross(c: Vector2, col: Color) -> void:
	draw_circle(c, 10, Color(col, 0.3))
	draw_line(c - Vector2(14, 0), c + Vector2(14, 0), col, 3.0)
	draw_line(c - Vector2(0, 14), c + Vector2(0, 14), col, 3.0)
	_text(c + Vector2(14, -10), "baricentro", 13, col)


# ---------------------------------------------------------------- motore

func _chart_frame(r: Rect2, xlab: String, ylab: String) -> void:
	draw_rect(r, Color("fafbfc"))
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
	var inner := _card(Rect2(Vector2.ZERO, size), "MOTORI A CONFRONTO")
	var r := Rect2(inner.position + Vector2(44, 20), Vector2(inner.size.x * 0.58, inner.size.y - 60))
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
	var ly := r.position.y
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
	var vmax := 0.1
	for g in BL.parts_in("ingranaggi"):
		vmax = maxf(vmax, rpm0 / 60.0 / float(g["ratio"]) * TAU * rw * 0.75 * 3.6)
	var bw := maxf(inner.end.x - (r.end.x + 60) - 70, 30.0)
	for g in BL.parts_in("ingranaggi"):
		var v := rpm0 / 60.0 / float(g["ratio"]) * TAU * rw * 0.75 * 3.6
		ly += 20
		var sel: bool = build["mounts"].get("gear", "") == g["id"]
		var bl := v / vmax * bw
		draw_rect(Rect2(r.end.x + 60, ly - 12, bl, 12), Color(g["color"]) if sel else Color(g["color"], 0.4))
		_text(Vector2(r.end.x + 20, ly), "%s" % str(g["ratio"]).replace(".", ","), 13)
		_text(Vector2(r.end.x + 66 + bl, ly), "%.1f km/h" % v, 12, Color(0.12, 0.18, 0.24, 0.7))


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

## Pagella: grafico a ragnatela con la macchina in uso e, tratteggiate, le altre macchine del garage;
## a destra punti forti, punti deboli, peso e stile.
func _draw_stats() -> void:
	var s: Dictionary = info["stats"]
	var st: Dictionary = Game.STYLES[info["style"]]
	var keys: Array = Game.STAT_KEYS
	var n := keys.size()
	var e := 1.0 - pow(1.0 - grow, 3.0)
	var gap := 12.0
	var lw := size.x * 0.6
	var left := _card(Rect2(Vector2(0, 0), Vector2(lw - gap * 0.5, size.y)), "PAGELLA DELLA MACCHINA", ORANGE.darkened(0.1))
	var right_x := lw + gap * 0.5
	var rw := size.x - right_x
	var c := left.get_center() + Vector2(0, 8)
	var R := minf(left.size.x * 0.27, left.size.y * 0.3)
	# fasce alternate della griglia
	for ri in [1.0, 0.75, 0.5, 0.25]:
		var pts := PackedVector2Array()
		for i in n:
			pts.append(c + _axis(i, n) * R * ri)
		draw_colored_polygon(pts, Color("f4f6f9") if int(ri * 4) % 2 == 0 else Color.WHITE)
		pts.append(pts[0])
		draw_polyline(pts, Color(0.12, 0.18, 0.24, 0.1 if ri < 1.0 else 0.22), 1.2, true)
	for i in n:
		draw_line(c, c + _axis(i, n) * R, Color(0.12, 0.18, 0.24, 0.1), 1.0)
	# le altre macchine del garage (tratteggiate)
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
			_dash(pts2[k], pts2[k + 1], Color(col, 0.8))
		legend.append(["Macchina %d" % (si + 1), col])
	# macchina in uso, che cresce all'apertura
	var poly := PackedVector2Array()
	for i in n:
		poly.append(c + _axis(i, n) * R * clampf(float(s[keys[i]]) / 100.0 * e, 0.03, 1.0))
	draw_colored_polygon(poly, Color(1.0, 0.54, 0.12, 0.25))
	var outline := poly.duplicate()
	outline.append(poly[0])
	draw_polyline(outline, ORANGE, 3.0, true)
	for i in n:
		var col: Color = BU.STAT_COL[keys[i]]
		draw_circle(poly[i], 6.0, Color.WHITE)
		draw_circle(poly[i], 4.0, col)
	# icone e valori agli angoli
	for i in n:
		var k: String = keys[i]
		var col: Color = BU.STAT_COL[k]
		var lp := c + _axis(i, n) * (R + 30)
		draw_circle(lp, 15.0, Color(col, 0.12))
		BU.draw_stat(self, k, lp, 8.5, col)
		var ax := _axis(i, n)
		var nm: String = Game.STAT_NAMES[k]
		var val := str(roundi(float(s[k]) * e))
		# nome e voto sopra l'icona (in alto) o sotto (ai lati e in basso), centrati
		var y0 := lp.y - 38.0 if ax.y < -0.3 else lp.y + 32.0
		_text(Vector2(lp.x - 70, y0), nm, 13, MUTED, 140, HORIZONTAL_ALIGNMENT_CENTER)
		_text(Vector2(lp.x - 70, y0 + 17), val, 15, col.darkened(0.2), 140, HORIZONTAL_ALIGNMENT_CENTER)
	# legenda in basso
	var lx := left.position.x
	var ly := left.end.y - 4
	draw_line(Vector2(lx, ly - 5), Vector2(lx + 24, ly - 5), ORANGE, 3.0)
	_text(Vector2(lx + 30, ly), "Questa macchina", 13, INK)
	lx += 150
	for lg in legend:
		_dash(Vector2(lx, ly - 5), Vector2(lx + 24, ly - 5), lg[1])
		_text(Vector2(lx + 30, ly), lg[0], 13, INK)
		lx += 120

	# ---- colonna destra
	var y := 0.0
	# stile
	var sr := _card(Rect2(right_x, y, rw, 96), "STILE DI GUIDA", BLUE)
	_text(sr.position + Vector2(0, 22), str(st["name"]).to_upper(), 22, ORANGE.darkened(0.15))
	_text(sr.position + Vector2(0, 42), str(st["desc"]), 14, MUTED, sr.size.x)
	y += 96 + gap
	# punti forti e deboli
	var order := keys.duplicate()
	order.sort_custom(func(a1, b1): return float(s[a1]) > float(s[b1]))
	var hh := 2 * 52.0 + 10
	var fr := _card(Rect2(right_x, y, rw, 44 + hh + 12), "PUNTI FORTI", GOOD)
	for i in 2:
		var k: String = order[i]
		_tile(Rect2(fr.position + Vector2(0, i * 58.0), Vector2(fr.size.x, 50)), Game.STAT_NAMES[k], str(roundi(float(s[k]) * e)), GOOD, k)
	y += 44 + hh + 12 + gap
	var wr := _card(Rect2(right_x, y, rw, 44 + hh + 12), "DA MIGLIORARE", BAD)
	for i in 2:
		var k: String = order[order.size() - 1 - i]
		_tile(Rect2(wr.position + Vector2(0, i * 58.0), Vector2(wr.size.x, 50)), Game.STAT_NAMES[k], str(roundi(float(s[k]) * e)), BAD, k)
	y += 44 + hh + 12 + gap
	# peso con la barra
	var wt := float(info["weight"])
	var lim := BL.weight_limit()
	var hgt := maxf(size.y - y, 90.0)
	var pr := _card(Rect2(right_x, y, rw, hgt), "PESO", BLUE)
	var over := wt > lim
	var wcol := BAD if over else (Color("c26a00") if wt > lim * 0.93 else BLUE)
	_text(pr.position + Vector2(0, 20), "%d g" % roundi(wt * e), 22, wcol)
	_text(pr.position + Vector2(90, 20), "su %d g" % int(lim), 14, MUTED)
	var bar := Rect2(pr.position + Vector2(0, 32), Vector2(pr.size.x, 12))
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color("e6ebf0")
	bg.set_corner_radius_all(6)
	draw_style_box(bg, bar)
	var fg := StyleBoxFlat.new()
	fg.bg_color = wcol
	fg.set_corner_radius_all(6)
	draw_style_box(fg, Rect2(bar.position, Vector2(maxf(bar.size.x * clampf(wt / lim, 0.0, 1.0) * e, 12.0), bar.size.y)))
	var miss := BL.missing(build)
	if not miss.is_empty():
		_text(pr.position + Vector2(0, 64), "Mancano: " + ", ".join(miss) + ". Valori provvisori.", 13, BAD, pr.size.x)


func _axis(i: int, n: int) -> Vector2:
	return Vector2.from_angle(-PI * 0.5 + TAU * float(i % n) / float(n))


func _dash(a: Vector2, b: Vector2, col: Color) -> void:
	var L := a.distance_to(b)
	var d := (b - a) / maxf(L, 0.001)
	var u := 0.0
	while u < L:
		draw_line(a + d * u, a + d * minf(u + 8.0, L), col, 2.0)
		u += 14.0
