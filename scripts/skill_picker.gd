extends Control
## Prima del via: si sceglie la mossa da portare in gara e la si può migliorare con i crediti.
## Disegnata a mano (come il resto dell'HUD di gara): 10 schede, dettagli della scelta, MIGLIORA e VIA.

signal done(id: String)

const Skills = preload("res://scripts/skills.gd")
const Hud = preload("res://scripts/race_hud.gd")

var sel := "ricarica"
var cards: Array = []        # [Rect2, id]
var up_rect := Rect2()
var go_rect := Rect2()
var flash := ""              # messaggio (crediti insufficienti, migliorata...)
var flash_t := 0.0
var t := 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	sel = Skills.selected()


func _process(delta: float) -> void:
	t += delta
	position = Vector2.ZERO
	size = get_viewport_rect().size
	flash_t = maxf(0.0, flash_t - delta)
	queue_redraw()


func _gui_input(ev: InputEvent) -> void:
	var pos := Vector2.ZERO
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		pos = ev.position
	elif ev is InputEventScreenTouch and ev.pressed:
		pos = ev.position
	else:
		return
	accept_event()
	for c in cards:
		if (c[0] as Rect2).has_point(pos):
			sel = c[1]
			Skills.select(sel)
			return
	if up_rect.has_point(pos):
		var why := Skills.upgrade(sel)
		flash = ("%s al livello %d!" % [Skills.name_of(sel), Skills.lv(sel)]) if why == "" else why
		flash_t = 1.6
		return
	if go_rect.has_point(pos):
		Skills.select(sel)
		done.emit(sel)
		queue_free()


func _draw() -> void:
	var vs := size
	draw_rect(Rect2(Vector2.ZERO, vs), Color(0.01, 0.02, 0.04, 0.72))
	var scale_k := clampf(minf(vs.x / 1280.0, vs.y / 720.0), 0.6, 1.6)
	var title_y := 58.0 * scale_k
	Hud.text(self, Vector2(0, title_y), "SCEGLI LA MOSSA", int(40 * scale_k), Color("ffd23f"), vs.x, HORIZONTAL_ALIGNMENT_CENTER)
	Hud.text(self, Vector2(0, title_y + 30 * scale_k), "Una mossa per gara: la usi con il tasto MOSSA quando la barra è piena", int(17 * scale_k), Hud.DIM, vs.x, HORIZONTAL_ALIGNMENT_CENTER, 2)
	Hud.text(self, Vector2(0, 40 * scale_k), "%d crediti" % int(Game.credits), int(20 * scale_k), Color("ffd23f"), vs.x - 24 * scale_k, HORIZONTAL_ALIGNMENT_RIGHT, 3)
	# schede: 5 per riga, 2 righe
	cards.clear()
	var cw := 180.0 * scale_k
	var ch := 150.0 * scale_k
	var gap := 14.0 * scale_k
	var x0 := (vs.x - (cw * 5.0 + gap * 4.0)) * 0.5
	var y0 := title_y + 54.0 * scale_k
	for k in Skills.ORDER.size():
		var id: String = Skills.ORDER[k]
		var r := Rect2(x0 + (k % 5) * (cw + gap), y0 + (k / 5) * (ch + gap), cw, ch)
		cards.append([r, id])
		_card(r, id, id == sel, scale_k)
	# dettagli della mossa scelta
	var dy := y0 + 2.0 * (ch + gap) + 6.0 * scale_k
	var dr := Rect2(x0, dy, cw * 5.0 + gap * 4.0, 112.0 * scale_k)
	Hud.panel(self, dr, 16)
	var col := Skills.color_of(sel)
	var lv := Skills.lv(sel)
	Hud.text(self, dr.position + Vector2(20, 34) * scale_k, Skills.name_of(sel).to_upper() + "  ·  Livello %d/%d" % [lv, Skills.MAX_LV], int(24 * scale_k), col)
	Hud.text(self, dr.position + Vector2(20, 62) * scale_k, Skills.SKILLS[sel]["desc"], int(16 * scale_k), Color.WHITE, dr.size.x * 0.62, HORIZONTAL_ALIGNMENT_LEFT, 2)
	var nxt := "Al massimo" if lv >= Skills.MAX_LV else "Livello %d: %s" % [lv + 1, Skills.stats_text(sel, lv + 1)]
	Hud.text(self, dr.position + Vector2(20, 90) * scale_k, "Ora: " + Skills.stats_text(sel, lv) + "    →    " + nxt, int(15 * scale_k), Hud.DIM, dr.size.x * 0.62, HORIZONTAL_ALIGNMENT_LEFT, 2)
	# MIGLIORA
	up_rect = Rect2(dr.end.x - 360 * scale_k, dr.position.y + 22 * scale_k, 160 * scale_k, 68 * scale_k)
	var cost := Skills.next_cost(sel)
	var can := lv < Skills.MAX_LV and Game.credits >= cost
	_button(up_rect, "MIGLIORA" if lv < Skills.MAX_LV else "MASSIMO", ("%d crediti" % cost) if lv < Skills.MAX_LV else "", Color("3aa0ff") if can else Color(0.35, 0.4, 0.48), scale_k)
	# VIA
	go_rect = Rect2(dr.end.x - 186 * scale_k, dr.position.y + 16 * scale_k, 168 * scale_k, 80 * scale_k)
	var k2 := 0.5 + 0.5 * sin(t * 5.0)
	_button(go_rect, "VIA!", "", Color("2fd36b").lerp(Color("5cff95"), k2 * 0.4), scale_k)
	if flash_t > 0.0:
		Hud.text(self, Vector2(0, dr.end.y + 34 * scale_k), flash, int(20 * scale_k), Color(1, 0.9, 0.4, minf(1.0, flash_t * 2.0)), vs.x, HORIZONTAL_ALIGNMENT_CENTER)


func _card(r: Rect2, id: String, on: bool, k: float) -> void:
	var col := Skills.color_of(id)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(col.darkened(0.72), 0.95) if on else Hud.GLASS
	sb.set_corner_radius_all(int(14 * k))
	sb.border_color = col if on else Hud.LINE
	sb.set_border_width_all(int(3 * k) if on else 1)
	draw_style_box(sb, r)
	var c := r.position + Vector2(r.size.x * 0.5, 50 * k)
	draw_circle(c, 32 * k, Color(col, 0.25 if on else 0.14))
	Hud.icon(self, id, c, 22 * k, col.lightened(0.25) if on else col)
	Hud.text(self, Vector2(r.position.x, r.position.y + 104 * k), Skills.name_of(id), int(17 * k), Color.WHITE, r.size.x, HORIZONTAL_ALIGNMENT_CENTER, 2)
	var lv := Skills.lv(id)
	var sw := 14.0 * k
	var sx := r.position.x + (r.size.x - sw * 5.0 - 4.0 * k * 4.0) * 0.5
	for i in Skills.MAX_LV:
		var rr := Rect2(sx + i * (sw + 4.0 * k), r.position.y + 120 * k, sw, 8 * k)
		draw_rect(rr, col if i < lv else Color(1, 1, 1, 0.15))


func _button(r: Rect2, label: String, sub: String, col: Color, k: float) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(int(16 * k))
	sb.shadow_color = Color(0, 0, 0, 0.4)
	sb.shadow_size = int(6 * k)
	draw_style_box(sb, r)
	var ly := r.position.y + r.size.y * (0.46 if sub != "" else 0.62)
	Hud.text(self, Vector2(r.position.x, ly), label, int(24 * k), Color.WHITE, r.size.x, HORIZONTAL_ALIGNMENT_CENTER, 3)
	if sub != "":
		Hud.text(self, Vector2(r.position.x, ly + 22 * k), sub, int(14 * k), Color(1, 1, 1, 0.9), r.size.x, HORIZONTAL_ALIGNMENT_CENTER, 2)
