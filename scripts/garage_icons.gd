extends RefCounted
## Icone disegnate a mano per il garage e il catalogo del PC: niente immagini da caricare,
## stanno bene a ogni grandezza. draw_icon(ci, tipo, centro, raggio, colore).

const UI = preload("res://scripts/ui_kit.gd")

const GREEN := Color("2ecc71")
const ORANGE := Color("ff9800")
const RED := Color("e53935")


static func _pl(ci: CanvasItem, pts: Array, c: Vector2, s: float, col: Color, w: float, closed := false) -> void:
	var p := PackedVector2Array()
	for q in pts:
		p.append(c + (q as Vector2) * s)
	if closed:
		p.append(p[0])
	ci.draw_polyline(p, col, w, true)


static func _poly(ci: CanvasItem, pts: Array, c: Vector2, s: float, col: Color) -> void:
	var p := PackedVector2Array()
	for q in pts:
		p.append(c + (q as Vector2) * s)
	ci.draw_colored_polygon(p, col)


static func _rr(ci: CanvasItem, r: Rect2, col: Color, rad: float, filled := true, w := 2.0) -> void:
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(int(rad))
	if filled:
		sb.bg_color = col
	else:
		sb.draw_center = false
		sb.border_color = col
		sb.set_border_width_all(int(maxf(1.0, w)))
	ci.draw_style_box(sb, r)


static func gear(ci: CanvasItem, c: Vector2, r: float, col: Color, hole: Color, spin := 0.0) -> void:
	var pts := PackedVector2Array()
	var teeth := 8
	for i in teeth * 4:
		var a := spin + i * TAU / (teeth * 4) - TAU / (teeth * 8)
		pts.append(c + Vector2(cos(a), sin(a)) * r * (1.0 if (i % 4) < 2 else 0.76))
	ci.draw_colored_polygon(pts, col)
	ci.draw_circle(c, r * 0.32, hole)


## s = mezza grandezza dell'icona.
static func draw_icon(ci: CanvasItem, kind: String, c: Vector2, s: float, col: Color, bg := Color(0, 0, 0, 0)) -> void:
	match kind:
		"check":
			ci.draw_circle(c, s, GREEN)
			_pl(ci, [Vector2(-0.45, 0.02), Vector2(-0.12, 0.36), Vector2(0.5, -0.34)], c, s, Color.WHITE, s * 0.22)
		"warn":
			_poly(ci, [Vector2(0, -0.98), Vector2(1.0, 0.82), Vector2(-1.0, 0.82)], c, s, ORANGE)
			_pl(ci, [Vector2(0, -0.98), Vector2(1.0, 0.82), Vector2(-1.0, 0.82)], c, s, ORANGE.lightened(0.2), s * 0.1, true)
			ci.draw_line(c + Vector2(0, -0.42) * s, c + Vector2(0, 0.25) * s, Color.WHITE, s * 0.2, true)
			ci.draw_circle(c + Vector2(0, 0.55) * s, s * 0.12, Color.WHITE)
		"ban":
			UI.draw_ban(ci, c, s)
		"empty":
			ci.draw_arc(c, s * 0.9, 0, TAU, 32, Color(col, 0.6), s * 0.14, true)
			ci.draw_line(c + Vector2(-0.4, 0) * s, c + Vector2(0.4, 0) * s, Color(col, 0.6), s * 0.18, true)
		"weight":
			# peso da bilancia: tronco di piramide con l'anello in cima
			ci.draw_arc(c + Vector2(0, -0.62) * s, s * 0.26, 0, TAU, 16, col, s * 0.16, true)
			_poly(ci, [Vector2(-0.5, -0.36), Vector2(0.5, -0.36), Vector2(0.92, 0.9), Vector2(-0.92, 0.9)], c, s, col)
			_rr(ci, Rect2(c + Vector2(-0.36, 0.12) * s, Vector2(0.72, 0.34) * s), bg if bg.a > 0 else Color(0, 0, 0, 0.45), s * 0.08)
		"lock":
			ci.draw_arc(c + Vector2(0, -0.2) * s, s * 0.42, PI, TAU, 16, col, s * 0.2, true)
			ci.draw_line(c + Vector2(-0.42, -0.2) * s, c + Vector2(-0.42, 0.05) * s, col, s * 0.2)
			ci.draw_line(c + Vector2(0.42, -0.2) * s, c + Vector2(0.42, 0.05) * s, col, s * 0.2)
			_rr(ci, Rect2(c + Vector2(-0.68, -0.05) * s, Vector2(1.36, 1.0) * s), col, s * 0.18)
			ci.draw_circle(c + Vector2(0, 0.38) * s, s * 0.14, bg if bg.a > 0 else Color(0, 0, 0, 0.6))
		"wrench":
			var a := Vector2(-0.62, 0.62)
			var b := Vector2(0.3, -0.3)
			ci.draw_line(c + a * s, c + b * s, col, s * 0.32, true)
			ci.draw_circle(c + b * s + Vector2(0.18, -0.18) * s, s * 0.38, col)
			_poly(ci, [Vector2(0.45, -0.75), Vector2(0.78, -0.42), Vector2(0.62, -0.26), Vector2(0.29, -0.59)], c, s, bg if bg.a > 0 else Color(0, 0, 0, 0.8))
			ci.draw_circle(c + a * s, s * 0.17, col)
		"spray":
			_rr(ci, Rect2(c + Vector2(-0.5, -0.35) * s, Vector2(0.72, 1.25) * s), col, s * 0.16)
			_rr(ci, Rect2(c + Vector2(-0.34, -0.62) * s, Vector2(0.4, 0.3) * s), col, s * 0.06)
			ci.draw_line(c + Vector2(-0.14, -0.62) * s, c + Vector2(0.06, -0.62) * s, col, s * 0.12)
			for i in 3:
				ci.draw_circle(c + Vector2(0.42 + i * 0.2, -0.62 + (i - 1) * 0.18) * s, s * (0.09 - i * 0.015), col)
			_rr(ci, Rect2(c + Vector2(-0.5, 0.1) * s, Vector2(0.72, 0.22) * s), Color(col, 0.35) if bg.a == 0 else bg, s * 0.02)
		"tire":
			ci.draw_circle(c, s * 0.95, col)
			ci.draw_circle(c, s * 0.52, bg if bg.a > 0 else Color(0, 0, 0, 0.75))
			ci.draw_circle(c, s * 0.36, col)
			for i in 10:
				var a2 := i * TAU / 10.0
				ci.draw_line(c + Vector2(cos(a2), sin(a2)) * s * 0.7, c + Vector2(cos(a2), sin(a2)) * s * 0.93,
					bg if bg.a > 0 else Color(0, 0, 0, 0.7), s * 0.1)
			ci.draw_circle(c, s * 0.12, bg if bg.a > 0 else Color(0, 0, 0, 0.75))
		"pc":
			_rr(ci, Rect2(c + Vector2(-0.95, -0.8) * s, Vector2(1.9, 1.25) * s), col, s * 0.14)
			_rr(ci, Rect2(c + Vector2(-0.78, -0.64) * s, Vector2(1.56, 0.93) * s), bg if bg.a > 0 else Color(0, 0, 0, 0.6), s * 0.06)
			_poly(ci, [Vector2(-0.25, 0.45), Vector2(0.25, 0.45), Vector2(0.38, 0.78), Vector2(-0.38, 0.78)], c, s, col)
			_rr(ci, Rect2(c + Vector2(-0.6, 0.76) * s, Vector2(1.2, 0.16) * s), col, s * 0.05)
			# carrello nello schermo
			var k := c + Vector2(0, -0.17) * s
			_pl(ci, [Vector2(-0.5, -0.3), Vector2(-0.34, -0.3), Vector2(-0.2, 0.18), Vector2(0.38, 0.18), Vector2(0.48, -0.16), Vector2(-0.28, -0.16)], k, s, col, s * 0.1)
			ci.draw_circle(k + Vector2(-0.12, 0.3) * s, s * 0.07, col)
			ci.draw_circle(k + Vector2(0.3, 0.3) * s, s * 0.07, col)
		"flag":
			ci.draw_line(c + Vector2(-0.6, -0.9) * s, c + Vector2(-0.6, 0.95) * s, col, s * 0.16, true)
			var fr := Rect2(c + Vector2(-0.52, -0.85) * s, Vector2(1.4, 0.95) * s)
			ci.draw_rect(fr, col)
			var q := fr.size / Vector2(4, 3)
			for yy in 3:
				for xx in 4:
					if (xx + yy) % 2 == 0:
						ci.draw_rect(Rect2(fr.position + q * Vector2(xx, yy), q), bg if bg.a > 0 else Color(0, 0, 0, 0.75))
		"clock":
			ci.draw_arc(c, s * 0.85, 0, TAU, 32, col, s * 0.16, true)
			ci.draw_line(c, c + Vector2(0, -0.55) * s, col, s * 0.14, true)
			ci.draw_line(c, c + Vector2(0.4, 0.12) * s, col, s * 0.14, true)
		"bolt":
			_poly(ci, [Vector2(0.15, -1.0), Vector2(-0.6, 0.12), Vector2(-0.05, 0.12), Vector2(-0.2, 1.0), Vector2(0.62, -0.18), Vector2(0.06, -0.18)], c, s, col)
		"helmet":
			ci.draw_arc(c + Vector2(0, 0.2) * s, s * 0.78, PI, TAU, 20, col, s * 0.3, true)
			_rr(ci, Rect2(c + Vector2(-1.0, 0.12) * s, Vector2(2.0, 0.26) * s), col, s * 0.08)
			_rr(ci, Rect2(c + Vector2(-0.14, -0.66) * s, Vector2(0.28, 0.55) * s), col, s * 0.06)
		"building":
			_poly(ci, [Vector2(-0.95, -0.15), Vector2(0, -0.85), Vector2(0.95, -0.15)], c, s, col)
			_rr(ci, Rect2(c + Vector2(-0.8, -0.2) * s, Vector2(1.6, 1.05) * s), col, s * 0.04)
			for i in 4:
				ci.draw_line(c + Vector2(-0.42, 0.1 + i * 0.18) * s, c + Vector2(0.42, 0.1 + i * 0.18) * s,
					bg if bg.a > 0 else Color(0, 0, 0, 0.55), s * 0.08)
		"lift":
			_rr(ci, Rect2(c + Vector2(-0.95, -0.85) * s, Vector2(0.22, 1.75) * s), col, s * 0.05)
			_rr(ci, Rect2(c + Vector2(0.73, -0.85) * s, Vector2(0.22, 1.75) * s), col, s * 0.05)
			_rr(ci, Rect2(c + Vector2(-0.75, -0.05) * s, Vector2(1.5, 0.16) * s), col, s * 0.04)
			_poly(ci, [Vector2(-0.6, -0.08), Vector2(-0.45, -0.42), Vector2(0.3, -0.42), Vector2(0.62, -0.08)], c, s, col)
		"bench":
			_rr(ci, Rect2(c + Vector2(-0.95, -0.2) * s, Vector2(1.9, 0.22) * s), col, s * 0.05)
			ci.draw_line(c + Vector2(-0.75, 0.0) * s, c + Vector2(-0.75, 0.9) * s, col, s * 0.16)
			ci.draw_line(c + Vector2(0.75, 0.0) * s, c + Vector2(0.75, 0.9) * s, col, s * 0.16)
			gear(ci, c + Vector2(-0.25, -0.58) * s, s * 0.34, col, bg if bg.a > 0 else Color(0, 0, 0, 0.6))
			_rr(ci, Rect2(c + Vector2(0.2, -0.62) * s, Vector2(0.55, 0.38) * s), col, s * 0.05)
		"sofa":
			_rr(ci, Rect2(c + Vector2(-0.8, -0.5) * s, Vector2(1.6, 0.6) * s), col, s * 0.14)
			_rr(ci, Rect2(c + Vector2(-1.0, -0.1) * s, Vector2(2.0, 0.55) * s), col.darkened(0.15), s * 0.14)
			ci.draw_line(c + Vector2(-0.8, 0.45) * s, c + Vector2(-0.8, 0.75) * s, col, s * 0.14)
			ci.draw_line(c + Vector2(0.8, 0.45) * s, c + Vector2(0.8, 0.75) * s, col, s * 0.14)
		"palette":
			ci.draw_circle(c, s * 0.92, col)
			for i in 4:
				var a3 := -PI * 0.85 + i * 0.55
				ci.draw_circle(c + Vector2(cos(a3), sin(a3)) * s * 0.55, s * 0.16, [RED, Color("ffd23f"), Color("1e88e5"), GREEN][i])
			ci.draw_circle(c + Vector2(0.35, 0.4) * s, s * 0.2, bg if bg.a > 0 else Color(0, 0, 0, 0.6))
		"parking":
			_rr(ci, Rect2(c + Vector2(-0.9, -0.9) * s, Vector2(1.8, 1.8) * s), col, s * 0.3)
			var f := ThemeDB.fallback_font
			var fs := int(s * 1.5)
			var tw := f.get_string_size("P", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			ci.draw_string(f, c + Vector2(-tw * 0.5, fs * 0.36), "P", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, bg if bg.a > 0 else Color.WHITE)
		"car":
			_car(ci, c, s, col, bg)
		_:
			_part(ci, kind, c, s, col, bg)


static func _car(ci: CanvasItem, c: Vector2, s: float, col: Color, bg: Color) -> void:
	var o := c + Vector2(0, s * 0.1)
	_poly(ci, [Vector2(-1.0, 0.2), Vector2(-0.95, -0.15), Vector2(-0.55, -0.22), Vector2(-0.28, -0.55), Vector2(0.28, -0.55),
		Vector2(0.58, -0.2), Vector2(1.0, -0.1), Vector2(1.02, 0.2)], o, s, col)
	_poly(ci, [Vector2(-0.2, -0.45), Vector2(0.22, -0.45), Vector2(0.42, -0.22), Vector2(-0.36, -0.22)], o, s, bg if bg.a > 0 else Color(1, 1, 1, 0.55))
	for wx in [-0.58, 0.6]:
		ci.draw_circle(o + Vector2(wx, 0.2) * s, s * 0.27, Color("1c1c1c"))
		ci.draw_circle(o + Vector2(wx, 0.2) * s, s * 0.11, Color("cfd8dc"))


## Pezzi della macchina, per categoria del catalogo.
static func _part(ci: CanvasItem, cat: String, c: Vector2, s: float, col: Color, bg: Color) -> void:
	var ink := Color("263238")
	var hole := bg if bg.a > 0 else Color.WHITE
	match cat:
		"telaio":
			_rr(ci, Rect2(c + Vector2(-0.5, -0.9) * s, Vector2(1.0, 1.8) * s), col, s * 0.2, false, s * 0.16)
			ci.draw_line(c + Vector2(-0.5, 0) * s, c + Vector2(0.5, 0) * s, col, s * 0.12)
			for p in [Vector2(-0.72, -0.55), Vector2(0.72, -0.55), Vector2(-0.72, 0.55), Vector2(0.72, 0.55)]:
				_rr(ci, Rect2(c + (p - Vector2(0.16, 0.28)) * s, Vector2(0.32, 0.56) * s), ink, s * 0.08)
		"motore":
			_rr(ci, Rect2(c + Vector2(-0.75, -0.55) * s, Vector2(1.3, 1.1) * s), col, s * 0.3)
			_rr(ci, Rect2(c + Vector2(-0.55, -0.55) * s, Vector2(0.2, 1.1) * s), col.darkened(0.25), s * 0.04)
			ci.draw_line(c + Vector2(0.55, 0) * s, c + Vector2(0.98, 0) * s, Color("b0bec5"), s * 0.14)
			ci.draw_circle(c + Vector2(0.98, 0) * s, s * 0.12, Color("ffd23f"))
		"ingranaggi":
			gear(ci, c + Vector2(-0.25, 0.1) * s, s * 0.62, col, hole)
			gear(ci, c + Vector2(0.55, -0.45) * s, s * 0.38, col.darkened(0.2), hole, 0.2)
		"gomme":
			ci.draw_circle(c, s * 0.95, Color("1c1c1c"))
			for i in 14:
				var a := i * TAU / 14.0
				ci.draw_line(c + Vector2(cos(a), sin(a)) * s * 0.78, c + Vector2(cos(a), sin(a)) * s * 0.95, Color("3a3a3a"), s * 0.1)
			ci.draw_circle(c, s * 0.55, col)
			for i in 5:
				var a2 := i * TAU / 5.0
				ci.draw_circle(c + Vector2(cos(a2), sin(a2)) * s * 0.32, s * 0.08, col.darkened(0.35))
			ci.draw_circle(c, s * 0.12, col.darkened(0.4))
		"rullini":
			for p in [Vector2(-0.45, 0.1), Vector2(0.45, -0.1)]:
				ci.draw_circle(c + p * s, s * 0.42, col)
				ci.draw_circle(c + p * s, s * 0.16, ink)
			ci.draw_line(c + Vector2(-0.45, 0.1) * s, c + Vector2(0.45, -0.1) * s, Color("90a4ae"), s * 0.1)
		"batteria":
			_rr(ci, Rect2(c + Vector2(-0.9, -0.42) * s, Vector2(1.65, 0.84) * s), col, s * 0.16)
			_rr(ci, Rect2(c + Vector2(0.75, -0.18) * s, Vector2(0.18, 0.36) * s), Color("b0bec5"), s * 0.04)
			_poly(ci, [Vector2(0.0, -0.32), Vector2(-0.3, 0.06), Vector2(-0.04, 0.06), Vector2(-0.12, 0.34), Vector2(0.22, -0.06), Vector2(-0.02, -0.06)], c, s, Color.WHITE)
		"interruttore":
			_rr(ci, Rect2(c + Vector2(-0.8, -0.35) * s, Vector2(1.6, 0.8) * s), col, s * 0.12)
			_rr(ci, Rect2(c + Vector2(-0.55, -0.15) * s, Vector2(1.1, 0.38) * s), ink, s * 0.18)
			ci.draw_circle(c + Vector2(0.3, 0.04) * s, s * 0.2, Color.WHITE)
		"scheda":
			_rr(ci, Rect2(c + Vector2(-0.9, -0.65) * s, Vector2(1.8, 1.3) * s), Color("2e7d32"), s * 0.1)
			_rr(ci, Rect2(c + Vector2(-0.55, -0.35) * s, Vector2(0.6, 0.6) * s), ink, s * 0.06)
			_rr(ci, Rect2(c + Vector2(0.25, -0.4) * s, Vector2(0.4, 0.3) * s), col, s * 0.05)
			for i in 4:
				ci.draw_circle(c + Vector2(-0.6 + i * 0.38, 0.48) * s, s * 0.07, Color("ffd23f"))
		"chip":
			_rr(ci, Rect2(c + Vector2(-0.55, -0.55) * s, Vector2(1.1, 1.1) * s), ink, s * 0.1)
			for i in 4:
				var t := -0.38 + i * 0.25
				for side in [-1.0, 1.0]:
					ci.draw_line(c + Vector2(side * 0.55, t) * s, c + Vector2(side * 0.85, t) * s, Color("b0bec5"), s * 0.1)
					ci.draw_line(c + Vector2(t, side * 0.55) * s, c + Vector2(t, side * 0.85) * s, Color("b0bec5"), s * 0.1)
			ci.draw_circle(c, s * 0.2, col)
		"sensore":
			_rr(ci, Rect2(c + Vector2(-0.8, -0.45) * s, Vector2(1.6, 0.9) * s), Color("1565c0"), s * 0.12)
			ci.draw_circle(c + Vector2(-0.3, 0) * s, s * 0.28, ink)
			ci.draw_circle(c + Vector2(0.3, 0) * s, s * 0.28, ink)
			ci.draw_circle(c + Vector2(-0.3, 0) * s, s * 0.12, col)
			ci.draw_circle(c + Vector2(0.3, 0) * s, s * 0.12, col)
		"smorzatore":
			ci.draw_circle(c, s * 0.82, col)
			ci.draw_circle(c, s * 0.62, col.darkened(0.2))
			ci.draw_circle(c, s * 0.18, hole)
		"freno":
			_rr(ci, Rect2(c + Vector2(-0.9, -0.2) * s, Vector2(1.8, 0.4) * s), Color("90a4ae"), s * 0.08)
			_rr(ci, Rect2(c + Vector2(-0.7, 0.18) * s, Vector2(1.4, 0.28) * s), col, s * 0.08)
			for x in [-0.6, 0.6]:
				ci.draw_circle(c + Vector2(x, 0) * s, s * 0.08, ink)
		"carrozzeria":
			_car(ci, c, s, col, Color(0, 0, 0, 0))
		"alettone":
			_poly(ci, [Vector2(-0.95, -0.35), Vector2(0.95, -0.35), Vector2(0.8, -0.08), Vector2(-0.8, -0.08)], c, s, col)
			ci.draw_line(c + Vector2(-0.45, -0.1) * s, c + Vector2(-0.35, 0.6) * s, ink, s * 0.12)
			ci.draw_line(c + Vector2(0.45, -0.1) * s, c + Vector2(0.35, 0.6) * s, ink, s * 0.12)
		_:
			ci.draw_circle(c, s * 0.8, col)


## Stato della macchina come simbolo: visto verde, punto esclamativo arancione, divieto rosso.
static func status_kind(st: String) -> String:
	return {"ok": "check", "warn": "warn", "bad": "ban"}.get(st, "empty")
