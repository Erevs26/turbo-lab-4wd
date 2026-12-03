extends Control
## Crediti del giocatore: moneta d'oro con una macchinina al centro e il numero accanto.

var amount := 0:
	set(v):
		amount = v
		_fit()
		queue_redraw()

const COIN := 48.0
const FS := 26


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	tooltip_text = "Crediti"
	_fit()


func _fit() -> void:
	var w := ThemeDB.fallback_font.get_string_size(_txt(), HORIZONTAL_ALIGNMENT_LEFT, -1, FS).x
	custom_minimum_size = Vector2(COIN + 12 + w + 18, COIN + 8)


func _txt() -> String:
	# migliaia col punto, all'italiana
	var s := str(absi(amount))
	var out := ""
	while s.length() > 3:
		out = "." + s.right(3) + out
		s = s.left(s.length() - 3)
	return ("-" if amount < 0 else "") + s + out


func _draw() -> void:
	# pillola scura dietro
	var pill := StyleBoxFlat.new()
	pill.bg_color = Color(0, 0, 0, 0.35)
	pill.border_color = Color("f4b400", 0.45)
	pill.set_border_width_all(1)
	pill.set_corner_radius_all(int(size.y * 0.5))
	draw_style_box(pill, Rect2(Vector2(COIN * 0.5, 4), Vector2(size.x - COIN * 0.5, size.y - 8)))
	draw_coin(self, Vector2(COIN * 0.5 + 2, size.y * 0.5), COIN * 0.5)
	var font := ThemeDB.fallback_font
	var y := size.y * 0.5 + FS * 0.36
	draw_string_outline(font, Vector2(COIN + 12, y), _txt(), HORIZONTAL_ALIGNMENT_LEFT, -1, FS, 4, Color(0, 0, 0, 0.5))
	draw_string(font, Vector2(COIN + 12, y), _txt(), HORIZONTAL_ALIGNMENT_LEFT, -1, FS, Color("ffe08a"))


## Moneta disegnabile ovunque: bordo zigrinato, faccia d'oro, macchinina in rilievo.
static func draw_coin(ci: CanvasItem, c: Vector2, r: float) -> void:
	var edge := Color("b07800")
	var face := Color("f4b400")
	var hi := Color("ffe07a")
	var ink := Color("8a5a00")
	ci.draw_circle(c + Vector2(0, r * 0.1), r, Color(0, 0, 0, 0.35))
	ci.draw_circle(c, r, edge)
	# zigrinatura
	for i in 28:
		var a := i * TAU / 28.0
		var d := Vector2(cos(a), sin(a))
		ci.draw_line(c + d * r * 0.86, c + d * r * 0.98, Color(1, 0.85, 0.4, 0.55), 1.5)
	ci.draw_circle(c, r * 0.82, face)
	ci.draw_arc(c, r * 0.82, PI * 1.05, PI * 1.75, 20, hi, r * 0.07)
	ci.draw_arc(c, r * 0.7, 0, TAU, 40, Color(ink, 0.55), maxf(1.0, r * 0.05))
	# macchinina vista di fianco, muso a destra
	var s := r * 0.5
	var o := c + Vector2(0, s * 0.12)
	var body := PackedVector2Array([
		o + Vector2(-1.0, 0.15) * s, o + Vector2(-0.95, -0.2) * s, o + Vector2(-0.55, -0.25) * s,
		o + Vector2(-0.3, -0.58) * s, o + Vector2(0.25, -0.58) * s, o + Vector2(0.55, -0.22) * s,
		o + Vector2(1.0, -0.12) * s, o + Vector2(1.02, 0.15) * s])
	ci.draw_colored_polygon(body, ink)
	# finestrino
	ci.draw_colored_polygon(PackedVector2Array([o + Vector2(-0.22, -0.48) * s, o + Vector2(0.2, -0.48) * s,
		o + Vector2(0.4, -0.24) * s, o + Vector2(-0.38, -0.24) * s]), face)
	# alettone
	ci.draw_line(o + Vector2(-0.95, -0.2) * s, o + Vector2(-1.05, -0.45) * s, ink, maxf(1.5, s * 0.12))
	ci.draw_line(o + Vector2(-1.18, -0.45) * s, o + Vector2(-0.82, -0.45) * s, ink, maxf(1.5, s * 0.12))
	for wx in [-0.58, 0.6]:
		ci.draw_circle(o + Vector2(wx, 0.18) * s, s * 0.26, ink)
		ci.draw_circle(o + Vector2(wx, 0.18) * s, s * 0.11, face)
