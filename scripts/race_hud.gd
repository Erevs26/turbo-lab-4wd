extends RefCounted
## Grafica dei comandi e degli strumenti di gara: pulsanti con simboli, cruscotto, giri e mappa.

const Track = preload("res://scripts/track.gd")

const GLASS := Color(0.035, 0.05, 0.08, 0.78)
const LINE := Color(1, 1, 1, 0.13)
const DIM := Color(0.72, 0.79, 0.88)


static func panel(ci: CanvasItem, r: Rect2, radius := 16) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = GLASS
	sb.set_corner_radius_all(radius)
	sb.border_color = LINE
	sb.set_border_width_all(1)
	sb.border_width_top = 2
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 8
	ci.draw_style_box(sb, r)


static func text(ci: CanvasItem, pos: Vector2, s: String, size: int, col := Color.WHITE, w := -1.0, al := HORIZONTAL_ALIGNMENT_LEFT, outline := 4) -> void:
	var f := ThemeDB.fallback_font
	if outline > 0:
		ci.draw_string_outline(f, pos, s, al, w, size, outline, Color(0, 0, 0, 0.75))
	ci.draw_string(f, pos, s, al, w, size, col)


static func poly(ci: CanvasItem, c: Vector2, s: float, pts: Array, col: Color) -> void:
	var p := PackedVector2Array()
	for q in pts:
		p.append(c + Vector2(q[0], q[1]) * s)
	ci.draw_colored_polygon(p, col)


## Simboli dei comandi, centrati in c, grandi circa s di raggio.
static func icon(ci: CanvasItem, kind: String, c: Vector2, s: float, w := Color.WHITE) -> void:
	match kind:
		"turbo":      # tre frecce in su, sempre più piene
			for k in 3:
				var y := 0.55 - k * 0.52
				poly(ci, c, s, [[0, y - 0.48], [0.72, y + 0.12], [0.72, y + 0.42], [0, y - 0.18], [-0.72, y + 0.42], [-0.72, y + 0.12]], Color(w, 0.5 + 0.25 * k))
		"freno":      # disco forato con la pinza
			ci.draw_arc(c, s * 0.7, 0, TAU, 40, w, s * 0.2, true)
			ci.draw_circle(c, s * 0.2, w)
			for k in 8:
				ci.draw_circle(c + Vector2.from_angle(k * TAU / 8.0) * s * 0.42, s * 0.06, w)
			ci.draw_arc(c, s * 1.0, -0.75, 0.75, 16, w, s * 0.2, true)
		"carica":     # megafono con le onde
			poly(ci, c, s, [[-0.85, -0.22], [-0.45, -0.22], [0.3, -0.68], [0.3, 0.68], [-0.45, 0.22], [-0.85, 0.22]], w)
			poly(ci, c, s, [[-0.62, 0.3], [-0.34, 0.3], [-0.22, 0.82], [-0.5, 0.82]], w)
			for k in 2:
				ci.draw_arc(c + Vector2(s * 0.28, 0), s * (0.42 + k * 0.28), -0.75, 0.75, 12, w, s * 0.13, true)
		"razzo":      # razzo con la fiamma
			poly(ci, c, s, [[0, -1.0], [0.3, -0.55], [0.3, 0.35], [-0.3, 0.35], [-0.3, -0.55]], w)
			poly(ci, c, s, [[0.3, 0.05], [0.62, 0.5], [0.3, 0.42]], w)
			poly(ci, c, s, [[-0.3, 0.05], [-0.62, 0.5], [-0.3, 0.42]], w)
			poly(ci, c, s, [[-0.2, 0.45], [0.2, 0.45], [0, 1.0]], Color(w, 0.6))
		"argano":     # gancio con il cavo
			ci.draw_line(c + Vector2(-0.9, 0.7) * s, c + Vector2(0.15, -0.35) * s, w, s * 0.14, true)
			ci.draw_arc(c + Vector2(0.35, -0.1) * s, s * 0.38, -PI * 0.9, PI * 0.55, 16, w, s * 0.18, true)
			poly(ci, c, s, [[0.62, 0.22], [0.92, 0.0], [0.82, 0.42]], w)
		"partenza":   # bandiera e lampo
			ci.draw_line(c + Vector2(-0.6, 1.0) * s, c + Vector2(-0.6, -0.9) * s, w, s * 0.14, true)
			poly(ci, c, s, [[-0.55, -0.9], [0.8, -0.6], [-0.55, -0.15]], w)
			poly(ci, c + Vector2(s * 0.35, s * 0.45), s * 0.45, [[0.22, -1.0], [-0.62, 0.14], [-0.06, 0.14], [-0.24, 1.0], [0.62, -0.22], [0.06, -0.22]], w)
		"fantasma":   # fantasmino
			var pts := PackedVector2Array()
			for k in 13:
				var a := PI + PI * k / 12.0
				pts.append(c + Vector2(cos(a) * 0.7, -0.15 + sin(a) * 0.7) * s)
			pts.append(c + Vector2(0.7, 0.9) * s)
			for k in 4:
				pts.append(c + Vector2(0.7 - (k + 0.5) * 0.35, 0.6 + (k % 2) * 0.3) * s)
			pts.append(c + Vector2(-0.7, 0.9) * s)
			ci.draw_colored_polygon(pts, w)
			ci.draw_circle(c + Vector2(-0.25, -0.2) * s, s * 0.14, Color(0, 0, 0, 0.6))
			ci.draw_circle(c + Vector2(0.25, -0.2) * s, s * 0.14, Color(0, 0, 0, 0.6))
		"varco":      # buco nero a spirale
			for k in 3:
				ci.draw_arc(c, s * (0.3 + k * 0.28), k * 1.3, k * 1.3 + PI * 1.3, 16, Color(w, 1.0 - k * 0.25), s * 0.14, true)
			ci.draw_circle(c, s * 0.2, w)
		"onda":       # onde che si allargano
			ci.draw_circle(c, s * 0.2, w)
			for k in 3:
				ci.draw_arc(c, s * (0.4 + k * 0.25), 0, TAU, 32, Color(w, 1.0 - k * 0.28), s * 0.11, true)
		"corto", "freccia":    # fulmine
			poly(ci, c, s, [[0.22, -1.0], [-0.62, 0.14], [-0.06, 0.14], [-0.24, 1.0], [0.62, -0.22], [0.06, -0.22]], w)
		"artiglio":   # tre graffi
			for k in 3:
				var x := -0.56 + k * 0.56
				poly(ci, c, s, [[x + 0.2, -0.9 + absf(k - 1) * 0.2], [x + 0.24, 0.1], [x - 0.16, 0.95 - absf(k - 1) * 0.2], [x - 0.04, 0.0]], w)
		"montagna", "ali":   # ali
			poly(ci, c, s, [[0, 0.1], [-0.35, -0.42], [-1.1, -0.6], [-0.85, -0.12], [-0.6, 0.08], [-0.5, 0.36], [-0.22, 0.4], [0, 0.85]], w)
			poly(ci, c, s, [[0, 0.1], [0.35, -0.42], [1.1, -0.6], [0.85, -0.12], [0.6, 0.08], [0.5, 0.36], [0.22, 0.4], [0, 0.85]], w)
		"maratona", "ricarica":   # pila che si ricarica
			ci.draw_rect(Rect2(c + Vector2(-0.5, -0.72) * s, Vector2(1.0, 1.6) * s), w, false, s * 0.15)
			ci.draw_rect(Rect2(c + Vector2(-0.2, -0.98) * s, Vector2(0.4, 0.2) * s), w)
			poly(ci, c + Vector2(0, s * 0.08), s * 0.55, [[0.22, -1.0], [-0.62, 0.14], [-0.06, 0.14], [-0.24, 1.0], [0.62, -0.22], [0.06, -0.22]], w)


## Pulsante rotondo multi-dito con simbolo, nome e (per la mossa) anello di carica.
class HudButton extends Node2D:
	var size := Vector2(150, 150)
	var text := ""
	var kind := ""
	var action := ""
	var col := Color.WHITE
	var ring := -1.0          # 0..1: anello di carica; -1 = senza anello
	var ready_glow := false
	var off := false          # comando non disponibile adesso
	var tsb: TouchScreenButton
	var _p := 0.0

	func setup(p_text: String, p_kind: String, p_action: String, d: float, p_col: Color) -> void:
		text = p_text
		kind = p_kind
		action = p_action
		size = Vector2(d, d)
		col = p_col
		tsb = TouchScreenButton.new()
		var sh := CircleShape2D.new()
		sh.radius = d * 0.54
		tsb.shape = sh
		tsb.action = action
		tsb.visibility_mode = TouchScreenButton.VISIBILITY_ALWAYS
		add_child(tsb)

	func _process(delta: float) -> void:
		_p = lerpf(_p, 1.0 if Input.is_action_pressed(action) else 0.0, 1.0 - exp(-22.0 * delta))
		queue_redraw()

	func _draw() -> void:
		var r := size.x * 0.5 * (1.0 - 0.06 * _p)
		var c := col if not off else col.lerp(Color(0.45, 0.5, 0.56), 0.6)
		if ready_glow:
			var k := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.011)
			for i in 4:
				draw_circle(Vector2.ZERO, r + 4.0 + i * (4.0 + 2.0 * k), Color(col, 0.13))
		draw_circle(Vector2(0, 4), r + 2.0, Color(0, 0, 0, 0.3))
		draw_circle(Vector2.ZERO, r, Color(0.03, 0.045, 0.07, 0.72))
		# corpo colorato: più acceso quando si preme
		for i in 7:
			var f := i / 6.0
			draw_circle(Vector2(0, -r * 0.1 * f), r * (0.9 - 0.42 * f), Color(c.lightened(0.18 * f), 0.11 + 0.13 * _p))
		if ring >= 0.0:
			draw_arc(Vector2.ZERO, r - 5.0, 0, TAU, 64, Color(1, 1, 1, 0.14), 8.0, true)
			if ring > 0.005:
				draw_arc(Vector2.ZERO, r - 5.0, -PI * 0.5, -PI * 0.5 + TAU * ring, 64, c, 8.0, true)
		else:
			draw_arc(Vector2.ZERO, r - 2.0, 0, TAU, 64, Color(c.lightened(0.25), 0.95), 3.5, true)
		draw_arc(Vector2.ZERO, r - 11.0, PI * 1.15, PI * 1.85, 24, Color(1, 1, 1, 0.22), 2.5, true)
		var H := load("res://scripts/race_hud.gd")
		H.icon(self, kind, Vector2(0, -r * 0.16), r * 0.4, Color(1, 1, 1, 0.55 if off else 1.0))
		var fs := int(clampf(r * 0.25, 13, 20))
		H.text(self, Vector2(-r, r * 0.6), text, fs, Color(1, 1, 1, 0.7 if off else 1.0), r * 2.0, HORIZONTAL_ALIGNMENT_CENTER)


## Cruscotto: tachimetro in km/h, batteria, rischio di uscita.
class Dash extends Control:
	var kmh := 0.0
	var kmh_max := 30.0
	var battery := 1.0
	var risk := 0.0
	var turbo := false

	func _draw() -> void:
		var H := load("res://scripts/race_hud.gd")
		H.panel(self, Rect2(0, 12, size.x, 92), 20)
		var c := Vector2(size.x * 0.5, 70)
		var R := 66.0
		draw_circle(c, R + 5.0, Color(0.03, 0.04, 0.065, 0.96))
		draw_arc(c, R + 4.0, 0, TAU, 72, Color(1, 1, 1, 0.16), 2.0, true)
		var a0 := PI * 0.78
		var a1 := PI * 2.22
		var f := clampf(kmh / kmh_max, 0.0, 1.0)
		draw_arc(c, R - 5.0, a0, a1, 64, Color(1, 1, 1, 0.1), 8.0, true)
		var n := 44
		for i in n:
			if float(i) / n < f:
				var q := float(i) / n
				var col := Color("39c7ff").lerp(Color("ffd23f"), clampf(q / 0.65, 0, 1)) if q < 0.65 else Color("ffd23f").lerp(Color("ff4a2e"), (q - 0.65) / 0.35)
				draw_arc(c, R - 5.0, lerpf(a0, a1, q), lerpf(a0, a1, (i + 1.1) / n), 3, col, 8.0, true)
		# tacche e numeri
		var step := 5.0 if kmh_max <= 32.0 else 10.0
		var v := 0.0
		while v <= kmh_max + 0.01:
			var d := Vector2.from_angle(lerpf(a0, a1, v / kmh_max))
			draw_line(c + d * (R - 17), c + d * (R - 11), Color(1, 1, 1, 0.75), 2.0, true)
			v += step
		var nd := Vector2.from_angle(lerpf(a0, a1, f))
		draw_line(c + nd * (R - 26), c + nd * (R + 1), Color.WHITE, 3.0, true)
		H.text(self, c + Vector2(-R, 12), "%d" % roundi(kmh), 38, Color.WHITE, R * 2, HORIZONTAL_ALIGNMENT_CENTER, 0)
		H.text(self, c + Vector2(-R, 30), "km/h", 13, H.DIM, R * 2, HORIZONTAL_ALIGNMENT_CENTER, 0)
		if turbo:
			H.text(self, c + Vector2(-R, 49), "TURBO", 13, Color("ffb347"), R * 2, HORIZONTAL_ALIGNMENT_CENTER, 0)
		# batteria: pila con dieci celle
		var bx := 20.0
		var low := battery < 0.2
		var bc := Color("ff4a3d") if low else (Color("ffd23f") if battery < 0.45 else Color("58e07a"))
		if low:
			bc.a = 0.6 + 0.4 * sin(Time.get_ticks_msec() * 0.012)
		H.text(self, Vector2(bx, 37), "BATTERIA", 13, H.DIM, -1, HORIZONTAL_ALIGNMENT_LEFT, 0)
		H.text(self, Vector2(bx, 37), "%d%%" % roundi(battery * 100.0), 15, Color.WHITE, 122, HORIZONTAL_ALIGNMENT_RIGHT, 0)
		var br := Rect2(bx, 48, 116, 34)
		draw_rect(Rect2(br.end.x + 1, br.position.y + 10, 6, 14), Color(1, 1, 1, 0.7))
		draw_rect(br, Color(0, 0, 0, 0.45))
		draw_rect(br, Color(1, 1, 1, 0.7), false, 2.0)
		for i in 10:
			var on := battery * 10.0 - i
			if on > 0.0:
				draw_rect(Rect2(br.position.x + 5 + i * 10.7, br.position.y + 5, 8.6, 24), Color(bc, bc.a * clampf(on, 0.3, 1.0)))
		# rischio di uscita: triangolo e scala
		var rx := size.x - 142.0
		var rc := Color("58e07a").lerp(Color("ffd23f"), clampf(risk / 0.55, 0, 1)) if risk < 0.55 else Color("ffd23f").lerp(Color("ff3b30"), clampf((risk - 0.55) / 0.3, 0, 1))
		H.text(self, Vector2(rx, 37), "TENUTA", 13, H.DIM, -1, HORIZONTAL_ALIGNMENT_LEFT, 0)
		H.text(self, Vector2(rx, 37), "SICURA" if risk < 0.3 else ("ATTENTO" if risk < 0.7 else "LIMITE"), 13, rc, 122, HORIZONTAL_ALIGNMENT_RIGHT, 0)
		for i in 12:
			var q := (i + 0.5) / 12.0
			var h := 12.0 + i * 1.9
			var col := Color("58e07a") if q < 0.45 else (Color("ffd23f") if q < 0.72 else Color("ff3b30"))
			draw_rect(Rect2(rx + i * 10.2, 83 - h, 8.0, h), Color(col, 1.0 if q <= risk else 0.16))


## Posizione, giri e tempi.
class LapBox extends Control:
	var place := 1
	var total := 4
	var lap := 0
	var laps := 3
	var part := 0.0           # quanto del giro in corso è fatto
	var time := 0.0
	var last := -1.0
	var best := -1.0

	static func fmt(v: float) -> String:
		return "%d:%04.1f" % [int(v / 60.0), fmod(v, 60.0)]

	func _draw() -> void:
		var H := load("res://scripts/race_hud.gd")
		H.panel(self, Rect2(Vector2.ZERO, size), 18)
		var medal: Color = [Color("ffd23f"), Color("d5dde6"), Color("e0975a"), Color("8fa3b8")][clampi(place - 1, 0, 3)]
		draw_rect(Rect2(0, 18, 5, 52), medal)
		H.text(self, Vector2(18, 62), "%d°" % place, 56, medal, -1, HORIZONTAL_ALIGNMENT_LEFT, 0)
		H.text(self, Vector2(84, 62), "/ %d" % total, 20, H.DIM, -1, HORIZONTAL_ALIGNMENT_LEFT, 0)
		# anello dei giri: uno spicchio per giro, si riempie man mano
		var c := Vector2(size.x - 48, 46)
		for i in laps:
			var a := -PI * 0.5 + TAU * i / laps + 0.09
			var b := -PI * 0.5 + TAU * (i + 1) / laps - 0.09
			draw_arc(c, 31, a, b, 20, Color(1, 1, 1, 0.14), 7.0, true)
			var f := 1.0 if i < lap else (part if i == lap else 0.0)
			if f > 0.02:
				draw_arc(c, 31, a, lerpf(a, b, f), 20, Color("39c7ff") if i == lap else Color("58e07a"), 7.0, true)
		H.text(self, c + Vector2(-30, 8), "%d/%d" % [clampi(lap + 1, 1, laps), laps], 21, Color.WHITE, 60, HORIZONTAL_ALIGNMENT_CENTER, 0)
		H.text(self, c + Vector2(-30, 52), "GIRO" if lap < laps - 1 else "ULTIMO", 12, H.DIM if lap < laps - 1 else Color("ffb347"), 60, HORIZONTAL_ALIGNMENT_CENTER, 0)
		draw_line(Vector2(16, 82), Vector2(size.x - 92, 82), H.LINE, 1.0)
		H.text(self, Vector2(18, 106), fmt(time), 22, Color.WHITE, -1, HORIZONTAL_ALIGNMENT_LEFT, 0)
		if best > 0.0:
			H.text(self, Vector2(18, 128), "Migliore %s" % fmt(best), 14, Color("c79bff"), -1, HORIZONTAL_ALIGNMENT_LEFT, 0)
			H.text(self, Vector2(18, 128), "Ultimo %s" % fmt(last), 14, H.DIM, size.x - 34, HORIZONTAL_ALIGNMENT_RIGHT, 0)


## Mappa: la pista vera vista dall'alto, coi colori dell'ambientazione, ponti sopra e gallerie sotto.
class Minimap extends Control:
	var race
	var ground := Color("306626")
	var _sc := 1.0
	var _off := Vector2.ZERO
	var _rot := false         # pista più alta che larga: mappa girata di 90 gradi
	var _dyn: Control

	func setup(p_race, th: Dictionary) -> void:
		race = p_race
		ground = th["ground"][0]
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_dyn = Control.new()
		_dyn.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_dyn.draw.connect(_draw_cars)
		add_child(_dyn)
		var mn := Vector2(1e9, 1e9)
		var mx := Vector2(-1e9, -1e9)
		for p in race.track.center:
			mn = mn.min(p)
			mx = mx.max(p)
		if mx.y - mn.y > (mx.x - mn.x) * 1.02:
			_rot = true
			var a := turn(mn)
			var b := turn(mx)
			mn = a.min(b)
			mx = a.max(b)
		var room := size - Vector2(40, 40)
		_sc = minf(room.x / (mx.x - mn.x), room.y / (mx.y - mn.y))
		_off = (size - (mx - mn) * _sc) * 0.5 - mn * _sc

	func turn(p: Vector2) -> Vector2:
		return Vector2(p.y, -p.x) if _rot else p

	func pt(p: Vector2) -> Vector2:
		return turn(p) * _sc + _off

	func refresh() -> void:
		_dyn.queue_redraw()

	## Parte fissa: si disegna una volta sola.
	func _draw() -> void:
		var H := load("res://scripts/race_hud.gd")
		var tr = race.track
		H.panel(self, Rect2(Vector2.ZERO, size), 18)
		var sb := StyleBoxFlat.new()
		sb.bg_color = ground.lerp(Color(0.04, 0.06, 0.08), 0.45)
		sb.bg_color.a = 0.92
		sb.set_corner_radius_all(13)
		draw_style_box(sb, Rect2(5, 5, size.x - 10, size.y - 10))
		var rng := RandomNumberGenerator.new()
		rng.seed = 5
		for i in 46:    # macchie di terreno e vegetazione
			var q := Vector2(rng.randf_range(16, size.x - 16), rng.randf_range(16, size.y - 16))
			draw_circle(q, rng.randf_range(2, 7), Color(ground.lightened(rng.randf_range(-0.1, 0.22)), 0.3))
		# tratti in ordine di altezza: il ponte copre la strada che gli passa sotto
		var st := 3
		var order := range(0, tr.n, st)
		order.sort_custom(func(a, b): return tr.hgt[a] < tr.hgt[b] if not is_equal_approx(tr.hgt[a], tr.hgt[b]) else a < b)
		for layer in 2:
			for k in order:
				var high: bool = tr.hgt[k] > 25.0
				if high != (layer == 1):
					continue
				_piece(tr, k, st, high)
		# bivi: la corsia che si stacca fa un'altra strada (in giallo)
		for spl in tr.splits:
			var L: int = spl["lane"]
			var line := PackedVector2Array()
			for m in range(0, posmod(int(spl["end"]) - int(spl["start"]), tr.n) + 1, st):
				line.append(pt(tr.lanes[L][posmod(int(spl["start"]) + m, tr.n)]))
			if line.size() > 1:
				draw_polyline(line, Color(0, 0, 0, 0.6), 6.0, true)
				draw_polyline(line, Color("ffd23f"), 3.0, true)
		# traguardo a scacchi
		var c0 := pt(tr.center[0])
		var nr := turn(tr.normals[0])
		var fw := Vector2(-nr.y, nr.x)
		for i in 6:
			for j in 2:
				var q := c0 + nr * (i - 2.5) * 3.0 + fw * (j - 0.5) * 3.0
				draw_rect(Rect2(q - Vector2(1.5, 1.5), Vector2(3, 3)), Color.WHITE if (i + j) % 2 == 0 else Color.BLACK)
		for ft in tr.features:
			if ft["type"] == Track.Zone.LOOP:
				var q := pt(tr.center[posmod(int(ft["top"]), tr.n)])
				draw_arc(q, 7.5, 0, TAU, 24, Color.BLACK, 5.0, true)
				draw_arc(q, 7.5, 0, TAU, 24, Color("ffb347"), 2.5, true)

	func _piece(tr, k: int, st: int, high: bool) -> void:
		var a := pt(tr.center[k])
		var b := pt(tr.center[(k + st) % tr.n])
		var d := (b - a).normalized() * 0.7
		a -= d
		b += d
		if high:
			draw_line(a + Vector2(2, 3), b + Vector2(2, 3), Color(0, 0, 0, 0.35), 11.0)
		var edge := Color("eef0ee")
		if absf(tr.bank[k]) > 0.08 and (k / 6) % 2 == 0:
			edge = Color("e03a30")
		draw_line(a, b, edge, 10.0)
		var col := Color("3b4048") if not high else Color("59616d")
		match int(tr.zones[k]):
			Track.Zone.JUMP: col = Color("ffd23f")
			Track.Zone.CHANGER: col = Color("e8832a")
			Track.Zone.SWITCH: col = Color("2f6fd0")
		if tr.cross[k] == 1:
			col = Color("c9473a")
		draw_line(a, b, col, 7.0)
		if tr.tunnel[k] == 1:
			draw_line(a, b, Color(0.05, 0.06, 0.08, 0.8), 11.0)
			if (k / 6) % 2 == 0:
				draw_line(a, b, Color(1, 1, 1, 0.35), 1.5)

	func _draw_cars() -> void:
		var tr = race.track
		var list: Array = race.cars.duplicate()
		list.sort_custom(func(a, _b): return not a.is_player)
		for c in list:
			var p := pt(tr.pos_at(c.lane, c.idx))
			var s := 8.5 if c.is_player else 6.0
			var dir := turn(Vector2.from_angle(tr.angle_at(c.idx)))
			var r := dir.orthogonal()
			if c.is_player:
				var k := fmod(Time.get_ticks_msec() * 0.0012, 1.0)
				_dyn.draw_arc(p, 9.0 + k * 10.0, 0, TAU, 24, Color(1, 1, 1, 0.7 * (1.0 - k)), 2.0, true)
			for q in [[s + 2.5, Color.WHITE if c.is_player else Color(0, 0, 0, 0.8)], [s, c.color]]:
				var z: float = q[0]
				_dyn.draw_colored_polygon(PackedVector2Array([p + dir * z * 1.15, p - dir * z * 0.8 + r * z * 0.8, p - dir * z * 0.4, p - dir * z * 0.8 - r * z * 0.8]), q[1])


## Indicatore del vento: una macchinina vista dall'alto e una freccia che la spinge di lato
## (verso destra o sinistra dello schermo, come la spinge davvero il vento). La freccia cresce
## e cambia colore con le raffiche; le scie scorrono nella direzione del vento.
class WindGauge extends Control:
	var title := "NIENTE VENTO"
	var dir := 1.0
	var level := 0            # 0 calma, 1 leggero, 2 forte, 3 fortissimo
	var source: Callable      # restituisce la spinta del vento in questo momento
	var acc := 0.0
	var t := 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(232, 96)
		size = custom_minimum_size

	func _process(delta: float) -> void:
		t += delta
		var target := 0.0
		if source.is_valid():
			target = float(source.call())
		acc = lerpf(acc, target, 1.0 - exp(-6.0 * delta))
		queue_redraw()

	func _panel(r: Rect2) -> void:
		var sb := StyleBoxFlat.new()
		sb.bg_color = GLASS
		sb.set_corner_radius_all(14)
		sb.border_color = LINE
		sb.set_border_width_all(1)
		sb.border_width_top = 2
		sb.shadow_color = Color(0, 0, 0, 0.35)
		sb.shadow_size = 8
		draw_style_box(sb, r)

	func _text(pos: Vector2, s: String, fs: int, col: Color, w := -1.0) -> void:
		var f := ThemeDB.fallback_font
		draw_string_outline(f, pos, s, HORIZONTAL_ALIGNMENT_LEFT, w, fs, 4, Color(0, 0, 0, 0.75))
		draw_string(f, pos, s, HORIZONTAL_ALIGNMENT_LEFT, w, fs, col)

	static func _heat(k: float) -> Color:
		var cool := Color("6fd6ff")
		var warm := Color("ffd23f")
		var hot := Color("ff5a2a")
		return cool.lerp(warm, k * 2.0) if k < 0.5 else warm.lerp(hot, (k - 0.5) * 2.0)

	func _draw() -> void:
		var W := size.x
		_panel(Rect2(Vector2.ZERO, size))
		var k := clampf(absf(acc) / 260.0, 0.0, 1.0) if level > 0 else 0.0
		var col := _heat(k) if level > 0 else DIM
		_text(Vector2(12, 21), title, 14, col if level > 0 else Color.WHITE, W - 62.0)
		# tacche della forza (fissa della pista)
		for i in 3:
			var h := 6.0 + i * 4.0
			var on := i < level
			draw_rect(Rect2(W - 44 + i * 10, 22 - h, 7, h), _heat(0.25 + i * 0.37) if on else Color(1, 1, 1, 0.16))
		# zona del disegno
		var area := Rect2(10, 30, W - 20, size.y - 38)
		var cy := area.position.y + area.size.y * 0.5
		var cx := area.position.x + area.size.x * 0.5
		var s := dir if absf(acc) < 1.0 else signf(acc)
		# scie che scorrono nel verso del vento
		if level > 0:
			var sp := 40.0 + 160.0 * k
			for i in 7:
				var y := area.position.y + 6 + fmod(i * 17.3, area.size.y - 12)
				var len := 14.0 + fmod(i * 11.7, 18.0)
				var x := fmod(t * sp + i * 53.0, area.size.x + len)
				var xa := area.position.x + (x if s > 0 else area.size.x - x)
				var xb := xa - len * s
				var a := 0.35 + 0.4 * k
				var edge := minf(minf(xa, xb) - area.position.x, area.end.x - maxf(xa, xb))
				a *= clampf(edge / 14.0, 0.0, 1.0)
				draw_line(Vector2(xb, y), Vector2(xa, y + sin(t * 5.0 + i) * 1.5), Color(0.8, 0.95, 1.0, a), 2.5, true)
		# macchinina spinta di lato (si sposta un po' con le raffiche)
		var car_c := Vector2(cx + s * 7.0 * k + sin(t * 9.0) * 1.2 * k, cy)
		var tilt := s * 0.12 * k
		draw_set_transform(car_c, tilt, Vector2.ONE)
		for wx in [-10.0, 10.0]:
			for wy in [-10.0, 10.0]:
				draw_rect(Rect2(wx - 3, wy - 5, 6, 10), Color(0.08, 0.08, 0.1))
		var body := StyleBoxFlat.new()
		body.bg_color = Color("ff8a1f")
		body.set_corner_radius_all(6)
		draw_style_box(body, Rect2(-8, -18, 16, 36))
		draw_rect(Rect2(-5, -6, 10, 9), Color(0.1, 0.15, 0.22))
		draw_rect(Rect2(-9, 13, 18, 4), Color(0.12, 0.12, 0.14))
		draw_set_transform_matrix(Transform2D.IDENTITY)
		if level == 0:
			return
		# freccia dal lato del vento verso la macchina
		var tip_x := car_c.x - s * 20.0
		var tail_x := tip_x - s * (34.0 + 46.0 * k)
		var th := 5.0 + 7.0 * k
		var head := 14.0 + 6.0 * k
		var pulse := 1.0 + 0.06 * sin(t * 8.0) * k
		var hy := (th * 0.5 + 6.0 + 4.0 * k) * pulse
		var base_x := tip_x - s * head
		var pts := PackedVector2Array([
			Vector2(tail_x, cy - th * 0.5), Vector2(base_x, cy - th * 0.5), Vector2(base_x, cy - hy),
			Vector2(tip_x, cy), Vector2(base_x, cy + hy), Vector2(base_x, cy + th * 0.5), Vector2(tail_x, cy + th * 0.5)])
		if s < 0:
			pts.reverse()
		var outline := pts.duplicate()
		outline.append(pts[0])
		draw_polyline(outline, Color(0, 0, 0, 0.6), 4.0, true)
		draw_colored_polygon(pts, col)
		draw_line(Vector2(tail_x, cy - th * 0.18), Vector2(base_x, cy - th * 0.18), Color(1, 1, 1, 0.35), 2.0)
