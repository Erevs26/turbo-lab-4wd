extends RefCounted
## Pezzi grafici del banco da lavoro (officina): icone delle prestazioni, scheda della macchina
## con le barre (e l'anteprima di cosa cambia montando un pezzo), tessere delle categorie,
## schede dei pezzi e pulsanti a icona. Tutto disegnato a mano: niente immagini da caricare.

const GI = preload("res://scripts/garage_icons.gd")
const GD = preload("res://scripts/garage_data.gd")
const Self = preload("res://scripts/bench_ui.gd")

const INK := Color("1f2d3d")
const MUTED := Color("6b7a8c")
const BLUE := Color("2a6fb0")
const UP_COL := Color("1f9d4a")
const DOWN_COL := Color("d43c3c")
const WARN_COL := Color("c26a00")
const ORANGE := Color("ff8a1f")

## Colore di ogni prestazione (lo stesso nelle barre e nei chip dei pezzi).
const STAT_COL := {
	"top": Color("e8590c"), "accel": Color("f2a100"), "grip": Color("2f9e44"), "stab": Color("1c7ed6"),
	"autonomy": Color("37b24d"), "react": Color("7048e8"), "rob": Color("495057"), "brake": Color("d6336c"),
}


static var _tex_cache := {}

## Foto 3D del pezzo (icons/parts/<id>.png, fatta da tools/render_part_icons.gd), o null se manca.
static func part_tex(id: String) -> Texture2D:
	if _tex_cache.has(id):
		return _tex_cache[id]
	var path := "res://icons/parts/%s.png" % id
	var t: Texture2D = load(path) if ResourceLoader.exists(path) else null
	_tex_cache[id] = t
	return t


static func _font() -> Font:
	return ThemeDB.fallback_font


## Icona di una prestazione della macchina (chiavi di Game.STAT_KEYS, più "weight").
static func draw_stat(ci: CanvasItem, key: String, c: Vector2, s: float, col: Color) -> void:
	match key:
		"top":  # tachimetro
			ci.draw_arc(c + Vector2(0, 0.2) * s, s * 0.85, PI * 1.05, PI * 1.95, 18, col, s * 0.22, true)
			ci.draw_line(c + Vector2(0, 0.2) * s, c + Vector2(0.5, -0.38) * s, col, s * 0.2, true)
			ci.draw_circle(c + Vector2(0, 0.2) * s, s * 0.2, col)
		"accel":  # doppia freccia avanti
			for dx in [-0.42, 0.18]:
				GI._pl(ci, [Vector2(dx - 0.25, -0.6), Vector2(dx + 0.3, 0.0), Vector2(dx - 0.25, 0.6)], c, s, col, s * 0.24)
		"grip":  # curva con la freccia
			ci.draw_arc(c + Vector2(0.55, 0.55) * s, s * 0.95, PI, PI * 1.5, 14, col, s * 0.24, true)
			GI._poly(ci, [Vector2(0.55, -0.72), Vector2(0.95, -0.4), Vector2(0.55, -0.08)], c, s, col)
		"stab":  # livella: barra dritta sul triangolo
			GI._rr(ci, Rect2(c + Vector2(-0.95, -0.42) * s, Vector2(1.9, 0.26) * s), col, s * 0.1)
			GI._poly(ci, [Vector2(0, -0.1), Vector2(0.55, 0.75), Vector2(-0.55, 0.75)], c, s, col)
		"autonomy":  # pila
			GI._rr(ci, Rect2(c + Vector2(-0.9, -0.45) * s, Vector2(1.6, 0.9) * s), col, s * 0.14, false, s * 0.16)
			GI._rr(ci, Rect2(c + Vector2(0.72, -0.18) * s, Vector2(0.2, 0.36) * s), col, s * 0.05)
			GI._rr(ci, Rect2(c + Vector2(-0.68, -0.24) * s, Vector2(0.9, 0.48) * s), col, s * 0.06)
		"react":  # fulmine
			GI._poly(ci, [Vector2(0.15, -1.0), Vector2(-0.6, 0.12), Vector2(-0.05, 0.12), Vector2(-0.2, 1.0), Vector2(0.62, -0.18), Vector2(0.06, -0.18)], c, s, col)
		"rob":  # scudo
			GI._poly(ci, [Vector2(0, -0.95), Vector2(0.8, -0.6), Vector2(0.7, 0.2), Vector2(0, 0.95), Vector2(-0.7, 0.2), Vector2(-0.8, -0.6)], c, s, col)
			GI._pl(ci, [Vector2(-0.3, 0.0), Vector2(-0.05, 0.28), Vector2(0.35, -0.25)], c, s, Color.WHITE, s * 0.16)
		"brake":  # disco con la pinza
			ci.draw_arc(c, s * 0.78, 0, TAU, 24, col, s * 0.22, true)
			ci.draw_circle(c, s * 0.22, col)
			GI._rr(ci, Rect2(c + Vector2(0.38, -0.62) * s, Vector2(0.5, 0.62) * s), col, s * 0.12)
		"weight":
			GI.draw_icon(ci, "weight", c, s, col, Color.WHITE)
		_:
			ci.draw_circle(c, s * 0.7, col)


## Prestazione più vicina a una voce delle schede dei pezzi (part_info.gd), per l'icona.
static func rating_key(name: String) -> String:
	return {"Velocità": "top", "Forza": "accel", "Spinta": "accel", "Curve": "grip", "Presa": "grip",
		"Agilità": "grip", "Stabilità": "stab", "Durata": "autonomy", "Consumo": "autonomy",
		"Riflessi": "react", "Robustezza": "rob", "Regge volt": "rob", "Frenata": "brake",
		"Leggerezza": "weight"}.get(name, "")


# ================================================================ scheda della macchina

## Peso e 8 prestazioni con le barre. Con un pezzo scelto mostra cosa cambierebbe:
## la parte verde è quello che guadagni, quella rossa quello che perdi.
class StatPanel extends Control:
	var stats := {}          # prestazione -> 0..100 (vuoto: macchina non finita)
	var preview := {}        # prestazione -> valore se monti il pezzo scelto
	var weight := 0.0
	var weight_new := -1.0   # peso se monti il pezzo scelto (-1: niente anteprima)
	var limit := 200.0
	var style_name := ""
	var note := ""

	func _init() -> void:
		custom_minimum_size = Vector2(0, 292)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_data(p_stats: Dictionary, p_prev: Dictionary, w: float, w_new: float, lim: float, p_style := "", p_note := "") -> void:
		stats = p_stats
		preview = p_prev
		weight = w
		weight_new = w_new
		limit = lim
		style_name = p_style
		note = p_note
		queue_redraw()

	func _draw() -> void:
		var f := ThemeDB.fallback_font
		var x := 4.0
		var w := size.x - 8.0
		draw_string(f, Vector2(x, 16), "LA TUA MACCHINA", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, BLUE)
		if style_name != "":
			draw_string(f, Vector2(x, 16), style_name, HORIZONTAL_ALIGNMENT_RIGHT, w, 14, ORANGE.darkened(0.15))
		# peso
		var y := 40.0
		var over := weight > limit
		var wcol := DOWN_COL if over else (WARN_COL if weight > limit * 0.93 else BLUE)
		Self.draw_stat(self, "weight", Vector2(x + 11, y - 2), 10.0, wcol)
		var bx := x + 30.0
		var bw := w - 30.0 - 92.0
		_bar_bg(Rect2(bx, y - 8, bw, 12))
		var fw := clampf(weight / limit, 0.0, 1.0) * bw
		draw_rect(Rect2(bx, y - 8, fw, 12), Color(wcol, 0.75))
		if weight_new >= 0.0 and absf(weight_new - weight) >= 0.5:
			var nw := clampf(weight_new / limit, 0.0, 1.0) * bw
			var col := DOWN_COL if weight_new > weight else UP_COL
			draw_rect(Rect2(bx + minf(fw, nw), y - 8, absf(nw - fw), 12), Color(col, 0.85))
		var wt := "%d / %d g" % [roundi(weight), roundi(limit)]
		var tc := wcol
		if weight_new >= 0.0 and absf(weight_new - weight) >= 0.5:
			wt = "%+d g" % roundi(weight_new - weight)
			tc = DOWN_COL if weight_new > weight else UP_COL
		draw_string(f, Vector2(bx + bw + 6, y + 3), wt, HORIZONTAL_ALIGNMENT_RIGHT, 86, 14, tc)
		# prestazioni
		y += 30.0
		var keys: Array = Game.STAT_KEYS
		var empty := stats.is_empty()
		for k in keys:
			var col: Color = STAT_COL[k]
			var a := 0.35 if empty else 1.0
			Self.draw_stat(self, k, Vector2(x + 11, y - 3), 9.0, Color(col, a))
			draw_string(f, Vector2(x + 26, y + 2), Game.STAT_NAMES[k], HORIZONTAL_ALIGNMENT_LEFT, 84, 14, Color(INK, a))
			var rx := x + 112.0
			var rw := w - 112.0 - 46.0
			_bar_bg(Rect2(rx, y - 8, rw, 10))
			if not empty:
				var v := float(stats.get(k, 0.0))
				var vx := clampf(v / 100.0, 0.0, 1.0) * rw
				draw_rect(Rect2(rx, y - 8, vx, 10), Color(col, 0.85))
				var txt := "%d" % roundi(v)
				var tcol := INK
				if preview.has(k):
					var nv := float(preview[k])
					var nx := clampf(nv / 100.0, 0.0, 1.0) * rw
					if roundi(nv) > roundi(v):
						draw_rect(Rect2(rx + vx, y - 8, nx - vx, 10), Color(UP_COL, 0.9))
						txt = "▲%d" % (roundi(nv) - roundi(v))
						tcol = UP_COL
					elif roundi(nv) < roundi(v):
						draw_rect(Rect2(rx + nx, y - 8, vx - nx, 10), Color(DOWN_COL, 0.9))
						txt = "▼%d" % (roundi(v) - roundi(nv))
						tcol = DOWN_COL
				draw_string(f, Vector2(rx + rw + 4, y + 2), txt, HORIZONTAL_ALIGNMENT_RIGHT, 40, 14, tcol)
			y += 25.0
		if note != "":
			draw_multiline_string(f, Vector2(x, y + 2), note, HORIZONTAL_ALIGNMENT_LEFT, w, 13, 2, MUTED)

	func _bar_bg(r: Rect2) -> void:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color("e6ebf0")
		sb.set_corner_radius_all(int(r.size.y * 0.5))
		draw_style_box(sb, r)


# ================================================================ tessere e pulsanti

## Tessera di una categoria di pezzi: icona grande e nome piccolo sotto.
class CatTile extends Button:
	var cat := ""
	var label := ""

	func _init(p_cat: String, p_label: String) -> void:
		cat = p_cat
		label = p_label
		toggle_mode = true
		theme_type_variation = "CatButton"
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(66, 64)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tooltip_text = p_label

	func _draw() -> void:
		var on := button_pressed
		var col := Color.WHITE if on else (Color("b8c2cc") if disabled else Color("44566c"))
		var c := Vector2(size.x * 0.5, size.y * 0.42)
		GI.draw_icon(self, cat, c, 15.0, Color("ffd8b0") if on else col, Color("ff8a1f") if on else Color("f2f5f8"))
		draw_string(ThemeDB.fallback_font, Vector2(0, size.y - 7), label, HORIZONTAL_ALIGNMENT_CENTER, size.x, 12, col)


## Pulsante quadrato con un'icona disegnata: "body_ghost", "body_off", "body_full", "undo", "bench".
class ToolBtn extends Button:
	var kind := ""

	func _init(p_kind: String, tip := "") -> void:
		kind = p_kind
		theme_type_variation = "CatButton"
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(52, 52)
		tooltip_text = tip

	func set_kind(k: String, tip := "") -> void:
		kind = k
		if tip != "":
			tooltip_text = tip
		queue_redraw()

	func _draw() -> void:
		var c := size * 0.5
		var col := Color("b8c2cc") if disabled else INK
		match kind:
			"body_ghost", "body_off", "body_full":
				var a := 0.35 if kind == "body_ghost" else 1.0
				if kind == "body_full":
					GI._car(self, c + Vector2(0, 2), 17.0, ORANGE, Color.WHITE)
				else:
					GI._car(self, c + Vector2(0, 2), 17.0, Color(ORANGE, a), Color(1, 1, 1, 0.0))
				if kind == "body_ghost":
					# telaio che si vede attraverso
					draw_line(c + Vector2(-13, 6), c + Vector2(13, 6), INK, 2.5)
					draw_circle(c + Vector2(-10, 7), 3.0, INK)
					draw_circle(c + Vector2(10, 7), 3.0, INK)
				if kind == "body_off":
					draw_line(c + Vector2(-17, 13), c + Vector2(17, -13), DOWN_COL, 4.0, true)
			"undo":
				draw_arc(c + Vector2(2, 3), 11.0, PI * 1.1, PI * 2.4, 16, col, 4.0, true)
				GI._poly(self, [Vector2(-0.95, -0.55), Vector2(-0.2, -0.15), Vector2(-1.1, 0.35)], c + Vector2(0, 3), 11.0, col)


## Scheda di un pezzo nel vassoio: icona, nome, peso, segno "montato" e cosa cambia sulla macchina.
## effects: [[prestazione, variazione]] (con la macchina finita) oppure [[voce, pallini 1..5]].
class PartCard extends Button:
	var part := {}
	var cat_col := Color("44566c")
	var mounted := 0
	var locked := false
	var price := 0
	var effects: Array = []
	var dots_mode := false
	var dweight := 0.0
	var tag := ""

	func _init() -> void:
		toggle_mode = true
		theme_type_variation = "CatButton"
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(0, 74)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL

	func _draw() -> void:
		var f := ThemeDB.fallback_font
		var on := button_pressed and not locked
		var ink := Color.WHITE if on else (Color("a3afbc") if locked else INK)
		var sub := Color(1, 1, 1, 0.85) if on else MUTED
		var tex := Self.part_tex(str(part.get("id", "")))
		if tex:
			# foto vera del pezzo, su un tondo chiaro
			draw_circle(Vector2(27, 34), 24.0, Color(1, 1, 1, 0.9 if on else 0.75))
			draw_texture_rect(tex, Rect2(3, 10, 48, 48), false, Color(1, 1, 1, 0.45) if locked else Color.WHITE)
		else:
			GI.draw_icon(self, str(part.get("cat", "")), Vector2(28, 30), 15.0,
				Color("ffd8b0") if on else (Color("c8d0d8") if locked else Color("44566c")), Color("ff8a1f") if on else Color("f2f5f8"))
		if locked:
			GI.draw_icon(self, "lock", Vector2(44, 52), 7.0, Color("8795a3"), Color.WHITE)
		var x := 54.0
		var name: String = part.get("name", "")
		draw_string(f, Vector2(x, 24), name, HORIZONTAL_ALIGNMENT_LEFT, size.x - x - 60, 15, ink)
		# peso (o prezzo se non lo hai)
		var rt := "%d g" % int(part.get("weight", 0))
		if locked:
			rt = "%d cr" % price
		draw_string(f, Vector2(size.x - 62, 24), rt, HORIZONTAL_ALIGNMENT_RIGHT, 54, 13, sub)
		if mounted > 0:
			GI.draw_icon(self, "check", Vector2(size.x - 14, 50), 8.0, Color.WHITE)
			if mounted > 1:
				draw_string(f, Vector2(size.x - 40, 55), "×%d" % mounted, HORIZONTAL_ALIGNMENT_RIGHT, 22, 13, sub)
		var y := 52.0
		if locked:
			draw_string(f, Vector2(x, y + 4), "Si compra al PC del garage", HORIZONTAL_ALIGNMENT_LEFT, size.x - x - 8, 13, sub)
			return
		var cx := x
		if tag != "":
			draw_string(f, Vector2(cx, y + 4), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, sub)
			cx += f.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 10
		for e in effects:
			var k: String = e[0]
			var key := k if not dots_mode else rating_key_of(k)
			var col: Color = STAT_COL.get(key, Color("8795a3"))
			if key == "weight":
				col = Color("8795a3")
			if on:
				col = Color.WHITE
			Self.draw_stat(self, key, Vector2(cx + 8, y), 7.5, col)
			cx += 19
			if dots_mode:
				var n := int(e[1])
				for i in 5:
					var pc := Vector2(cx + i * 8, y)
					if i < n:
						draw_circle(pc, 3.2, col)
					else:
						draw_arc(pc, 3.0, 0, TAU, 10, Color(col, 0.5), 1.2, true)
				cx += 48
			else:
				var d := int(e[1])
				var tc := (Color.WHITE if on else (UP_COL if d > 0 else DOWN_COL))
				var s := ("▲%d" % d) if d > 0 else ("▼%d" % -d)
				draw_string(f, Vector2(cx, y + 5), s, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, tc)
				cx += f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 10
			if cx > size.x - 40:
				break

	static func rating_key_of(n: String) -> String:
		return {"Velocità": "top", "Forza": "accel", "Spinta": "accel", "Curve": "grip", "Presa": "grip",
			"Agilità": "grip", "Stabilità": "stab", "Durata": "autonomy", "Consumo": "autonomy",
			"Riflessi": "react", "Robustezza": "rob", "Regge volt": "rob", "Frenata": "brake",
			"Leggerezza": "weight"}.get(n, "")


## Bollino in alto: macchina pronta per correre (spunta verde) o no (divieto rosso).
class StatusChip extends Button:
	var ok := false

	func _init() -> void:
		flat = true
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(240, 52)

	func set_ok(v: bool) -> void:
		ok = v
		tooltip_text = "Pronta per correre" if ok else "Non ancora pronta: tocca per sapere cosa manca"
		queue_redraw()

	func _draw() -> void:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color("e3f6e9") if ok else Color("fdecec")
		sb.border_color = Color("9fd8b0") if ok else Color("f5c9c9")
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(12)
		if is_hovered():
			sb.bg_color = sb.bg_color.darkened(0.04)
		draw_style_box(sb, Rect2(Vector2.ZERO, size))
		var c := Vector2(28, size.y * 0.5)
		if ok:
			GI.draw_icon(self, "check", c, 12.0, Color.WHITE)
		else:
			GI.draw_icon(self, "ban", c, 12.0, Color.WHITE)
		var txt := "PRONTA PER CORRERE" if ok else "NON ANCORA PRONTA"
		draw_string(ThemeDB.fallback_font, Vector2(48, size.y * 0.5 + 6), txt, HORIZONTAL_ALIGNMENT_LEFT, size.x - 56, 16,
			UP_COL if ok else DOWN_COL)


## Scheda in alto dell'officina come icona (con il nome al passaggio del mouse): garage, montaggio,
## carrozzeria, analisi.
class TabIcon extends Button:
	var kind := ""

	func _init(p_kind: String, tip := "") -> void:
		kind = p_kind
		toggle_mode = true
		theme_type_variation = "CatButton"
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(68, 52)
		tooltip_text = tip
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _draw() -> void:
		var on := button_pressed or theme_type_variation == "Button"
		var col := Color.WHITE if on else INK
		var c := size * 0.5
		match kind:
			"garage":
				# casetta con la saracinesca e la freccia indietro
				GI._poly(self, [Vector2(-0.95, -0.15), Vector2(0, -0.95), Vector2(0.95, -0.15)], c + Vector2(4, 0), 14.0, col)
				GI._rr(self, Rect2(c + Vector2(-9, -2), Vector2(26, 15)), col, 2.0)
				for i in 3:
					draw_line(c + Vector2(-5, 2 + i * 4), c + Vector2(13, 2 + i * 4), ORANGE if on else Color("f2f5f8"), 1.6)
				GI._pl(self, [Vector2(-0.3, -0.45), Vector2(-0.85, 0.0), Vector2(-0.3, 0.45)], c + Vector2(-14, 5), 10.0, col, 3.0)
			"montaggio":
				GI.draw_icon(self, "wrench", c, 15.0, col, ORANGE if on else Color("f2f5f8"))
			"carrozzeria":
				GI._car(self, c + Vector2(0, 2), 17.0, col, ORANGE if on else Color("f2f5f8"))
			"analisi":
				# grafico a barre con la linea che sale
				var base := c + Vector2(-14, 12)
				for i in 4:
					var h: float = [8.0, 14.0, 11.0, 20.0][i]
					GI._rr(self, Rect2(base + Vector2(i * 8, -h), Vector2(6, h)), col, 1.5)
				GI._pl(self, [Vector2(-1.0, 0.1), Vector2(-0.3, -0.45), Vector2(0.2, -0.15), Vector2(1.0, -0.95)], c + Vector2(0, -2), 13.0, ORANGE if not on else Color("ffd8b0"), 2.5)


## Nome della postazione del garage e il suo livello (tacche), nella barra in alto.
class StationBadge extends Control:
	var station := ""

	func _init(p_station: String) -> void:
		station = p_station
		custom_minimum_size = Vector2(190, 52)
		tooltip_text = "Migliora le postazioni al PC del garage"

	func _draw() -> void:
		var f := ThemeDB.fallback_font
		var l := GD.lv(station)
		draw_string(f, Vector2(0, 22), str(GD.STATIONS[station]["name"]), HORIZONTAL_ALIGNMENT_LEFT, size.x, 15, INK)
		draw_string(f, Vector2(0, 43), "Livello %d" % l, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, ORANGE.darkened(0.15))
		for i in GD.MAX_LV:
			var sb := StyleBoxFlat.new()
			sb.set_corner_radius_all(3)
			sb.bg_color = ORANGE if i < l else Color("e1e6ec")
			draw_style_box(sb, Rect2(68 + i * 13, 33, 10, 10))


## Voce del menu di Analisi: icona disegnata e nome.
class ModeBtn extends Button:
	var kind := ""
	var label := ""

	func _init(p_kind: String, p_label: String) -> void:
		kind = p_kind
		label = p_label
		toggle_mode = true
		theme_type_variation = "CatButton"
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(0, 58)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL

	func _draw() -> void:
		var on := button_pressed
		var col := Color.WHITE if on else INK
		var acc := Color.WHITE if on else ORANGE
		var c := Vector2(30, size.y * 0.5)
		match kind:
			"stats":  # ragnatela
				var pts := PackedVector2Array()
				for i in 7:
					var a := -PI * 0.5 + TAU * i / 6.0
					pts.append(c + Vector2(cos(a), sin(a)) * 13.0)
				draw_polyline(pts, col, 1.6, true)
				var q := PackedVector2Array()
				for i in 6:
					var a := -PI * 0.5 + TAU * i / 6.0
					q.append(c + Vector2(cos(a), sin(a)) * 13.0 * [0.9, 0.5, 0.8, 0.4, 0.7, 0.55][i])
				draw_colored_polygon(q, Color(acc, 0.6))
			"balance":  # mirino del baricentro
				draw_arc(c, 11.0, 0, TAU, 24, col, 2.0, true)
				draw_line(c + Vector2(-15, 0), c + Vector2(15, 0), col, 1.6)
				draw_line(c + Vector2(0, -15), c + Vector2(0, 15), col, 1.6)
				draw_circle(c, 4.0, acc)
			"motor":  # curve dei motori
				draw_line(c + Vector2(-14, 12), c + Vector2(14, 12), col, 1.6)
				draw_line(c + Vector2(-14, 12), c + Vector2(-14, -13), col, 1.6)
				draw_line(c + Vector2(-14, -9), c + Vector2(12, 10), acc, 2.5, true)
				draw_line(c + Vector2(-14, -2), c + Vector2(6, 10), col, 2.0, true)
			"rullo":  # due rulli con la ruota sopra
				for dx in [-8.0, 8.0]:
					draw_circle(c + Vector2(dx, 8), 6.0, col)
					draw_circle(c + Vector2(dx, 8), 2.0, acc)
				draw_arc(c + Vector2(0, -5), 8.5, 0, TAU, 20, acc, 3.5, true)
		draw_string(ThemeDB.fallback_font, Vector2(56, size.y * 0.5 + 6), label, HORIZONTAL_ALIGNMENT_LEFT, size.x - 62, 17, col)
