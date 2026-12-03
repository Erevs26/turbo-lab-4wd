extends Control
## Torneo a gradi: stato del proprio grado, classifica del grado e "Partecipa a un torneo".
## Partecipando si vedono tutte le piste, poi una ruota gira e sceglie dove si corre.

const Modes = preload("res://scripts/modes.gd")
const Menu = preload("res://scripts/main_menu.gd")
const Story = preload("res://scripts/story.gd")
const Tracks = preload("res://scripts/tracks.gd")
const TS = preload("res://scripts/track_select.gd")
const Ranked = preload("res://scripts/ranked.gd")
const Sfx = preload("res://scripts/sfx.gd")

const MEDALS := [Color("f4c430"), Color("c9d3dd"), Color("cd8a4b")]

var content: Control
var sfx


func _ready() -> void:
	theme = Game.get_theme()
	sfx = Sfx.new()
	add_child(sfx)
	var col := Ranked.color(Game.tier)
	Story.Screen.background(self, col.darkened(0.55))
	content = Control.new()
	content.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(content)
	var t := Ranked.tier(Game.tier)
	var sub := "Sei tra i primi 10 al mondo!" if Game.tier == Ranked.TIERS.size() - 1 else \
		"Entra nei primi %d della classifica %s per salire di grado" % [int(t["promote"]), t["name"]]
	var root := Story.Screen.frame(content, "TORNEO", sub)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 22)
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(h)

	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 440
	left.add_theme_constant_override("separation", 16)
	h.add_child(left)
	var tp := TierPanel.new()
	tp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(tp)
	var b = Menu.MenuBlock.new()
	b.setup("PARTECIPA A UN TORNEO", "Pista a sorte, 3 avversari del tuo grado", col.darkened(0.1), "cup", _join)
	b.custom_minimum_size = Vector2(0, 130)
	b.appear_delay = 0.35
	left.add_child(b)

	var right := PanelContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.07, 0.11, 0.86)
	sb.set_corner_radius_all(22)
	sb.set_border_width_all(2)
	sb.border_width_top = 6
	sb.border_color = col
	for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
		sb.set_content_margin(side, 18)
	right.add_theme_stylebox_override("panel", sb)
	h.add_child(right)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	right.add_child(v)
	var hd := Label.new()
	hd.text = "CLASSIFICA %s" % str(t["name"]).to_upper()
	hd.add_theme_font_size_override("font_size", 22)
	v.add_child(hd)
	var rows := Ranked.rows(Game.tier, Game.player_name, Game.trophies)
	var last := 0
	for i in rows.size():
		var rw: Array = rows[i]
		if int(rw[3]) > last + 1 and last > 0:
			var gap := Label.new()
			gap.text = "· · ·"
			gap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			gap.add_theme_color_override("font_color", Color(1, 1, 1, 0.4))
			gap.add_theme_font_size_override("font_size", 14)
			v.add_child(gap)
		last = int(rw[3])
		var r := LbRow.new()
		r.pos = int(rw[3])
		r.who = str(rw[0])
		r.trophies = int(rw[1])
		r.me = bool(rw[2])
		r.promote = int(t["promote"])
		r.delay = 0.2 + i * 0.05
		v.add_child(r)
	if OS.get_cmdline_user_args().has("--draw"):
		_join.call_deferred()


func _join() -> void:
	sfx.play("click")
	var tw := create_tween()
	tw.tween_property(content, "modulate:a", 0.0, 0.25)
	tw.tween_callback(func():
		content.visible = false
		var w := Draw.new()
		w.set_anchors_preset(Control.PRESET_FULL_RECT)
		w.sfx = sfx
		add_child(w))


## Pannello del grado: emblema, trofei, posizione e quanto manca alla promozione; sotto la scala dei gradi.
class TierPanel extends Control:
	var t := 0.0

	func _process(delta: float) -> void:
		t += delta
		queue_redraw()

	func _draw() -> void:
		var i: int = Game.tier
		var tier := Ranked.tier(i)
		var col := Ranked.color(i)
		var font := get_theme_default_font()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.06, 0.07, 0.11, 0.86)
		sb.set_corner_radius_all(22)
		sb.set_border_width_all(2)
		sb.border_color = Color(col, 0.6)
		draw_style_box(sb, Rect2(Vector2.ZERO, size))
		var a := clampf(t / 0.5, 0.0, 1.0)
		var ec := Vector2(86, 92 + sin(t * 2.0) * 4.0)
		# raggi dietro l'emblema
		for k in 8:
			var a0 := t * 0.4 + k * TAU / 8.0
			draw_colored_polygon(PackedVector2Array([ec, ec + Vector2(cos(a0), sin(a0)) * 74.0,
				ec + Vector2(cos(a0 + 0.2), sin(a0 + 0.2)) * 74.0]), Color(col, 0.1 * a))
		Ranked.draw_emblem(self, ec, 52.0 * (0.6 + 0.4 * a), i, 1.0)
		var x := 168.0
		draw_string(font, Vector2(x, 62), "GRADO", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 1, 1, 0.6))
		draw_string_outline(font, Vector2(x, 98), str(tier["name"]).to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 34, 6, Color(0, 0, 0, 0.4))
		draw_string(font, Vector2(x, 98), str(tier["name"]).to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 34, col.lightened(0.2))
		# trofei
		_trophy(Vector2(x + 10, 128), 11.0, Color("ffd23f"))
		draw_string(font, Vector2(x + 28, 136), "%d trofei" % Game.trophies, HORIZONTAL_ALIGNMENT_LEFT, -1, 21, Color.WHITE)
		var my := Ranked.rank_of(i, Game.trophies)
		draw_string(font, Vector2(x, 164), "Posizione %d° su %d" % [my, int(tier["size"])], HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color("9fc3e8"))
		# barra verso la promozione
		if i < Ranked.TIERS.size() - 1:
			var bd := Ranked.board(i)
			var goal: int = int(bd[mini(int(tier["promote"]) - 1, bd.size() - 1)][1]) + 1
			var b0 := Ranked.base(i)
			var f := clampf(float(Game.trophies - b0) / maxf(1.0, goal - b0), 0.0, 1.0) * a
			var br := Rect2(Vector2(20, 192), Vector2(size.x - 40, 16))
			var bg := StyleBoxFlat.new()
			bg.bg_color = Color(0, 0, 0, 0.5)
			bg.set_corner_radius_all(8)
			draw_style_box(bg, br)
			if f > 0.0:
				var fg := StyleBoxFlat.new()
				fg.bg_color = col
				fg.set_corner_radius_all(8)
				draw_style_box(fg, Rect2(br.position, Vector2(maxf(16.0, br.size.x * f), br.size.y)))
			var nxt := Ranked.tier(i + 1)
			draw_string(font, Vector2(20, 230), "Circa %d trofei per i primi %d: poi sali a %s" % [goal, int(tier["promote"]), nxt["name"]],
				HORIZONTAL_ALIGNMENT_LEFT, size.x - 40, 15, Color(1, 1, 1, 0.75))
		# scala dei gradi
		var n := Ranked.TIERS.size()
		var step := (size.x - 40) / n
		var y := size.y - 34
		for k in n:
			var c := Vector2(20 + step * (k + 0.5), y)
			var on := k == i
			var s := 17.0 if on else 12.0
			if on:
				s += sin(t * 4.0) * 1.5
			Ranked.draw_emblem(self, c, s, k, 0.6 if on else 0.0)
			if k > i:
				draw_circle(c, s + 2.0, Color(0.05, 0.06, 0.09, 0.55))

	func _trophy(c: Vector2, s: float, col: Color) -> void:
		draw_colored_polygon(PackedVector2Array([c + Vector2(-s, -s), c + Vector2(s, -s), c + Vector2(s * 0.6, s * 0.2), c + Vector2(-s * 0.6, s * 0.2)]), col)
		draw_rect(Rect2(c + Vector2(-s * 0.15, s * 0.2), Vector2(s * 0.3, s * 0.5)), col)
		draw_rect(Rect2(c + Vector2(-s * 0.6, s * 0.7), Vector2(s * 1.2, s * 0.3)), col)


## Riga della classifica del grado.
class LbRow extends Control:
	var pos := 0
	var who := ""
	var trophies := 0
	var me := false
	var promote := 0
	var delay := 0.0
	var t := 0.0

	func _init() -> void:
		custom_minimum_size = Vector2(0, 32)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(delta: float) -> void:
		t += delta
		queue_redraw()

	func _draw() -> void:
		var k := clampf((t - delay) / 0.35, 0.0, 1.0)
		var e := 1.0 - pow(1.0 - k, 3.0)
		if e <= 0.0:
			return
		var r := Rect2(Vector2(80.0 * (1.0 - e), 1), size - Vector2(0, 2))
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(10)
		if me:
			sb.bg_color = Color("ffd23f", 0.16 * e)
			sb.border_color = Color("ffd23f", (0.55 + 0.3 * sin(t * 4.0)) * e)
			sb.set_border_width_all(2)
		else:
			sb.bg_color = Color(1, 1, 1, (0.06 if pos % 2 == 0 else 0.03) * e)
		draw_style_box(sb, r)
		var font := get_theme_default_font()
		var c := r.position + Vector2(24, r.size.y * 0.5)
		var num := str(pos)
		if pos <= 3:
			var mc: Color = MEDALS[pos - 1]
			draw_circle(c, 12, Color(mc.darkened(0.3), e))
			draw_circle(c, 10, Color(mc, e))
		var fs := 12 if num.length() > 3 else (13 if num.length() > 2 else 15)
		var nw := font.get_string_size(num, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(font, c + Vector2(-nw * 0.5, 5), num, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(Color("1a1d24") if pos <= 3 else Color.WHITE, e))
		draw_string(font, Vector2(r.position.x + 56, c.y + 6), who, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 200, 17,
			Color(Color("ffd23f") if me else Color.WHITE, e))
		# zona promozione: freccia verde
		if promote > 0 and pos <= promote:
			var ax := r.end.x - 130
			draw_colored_polygon(PackedVector2Array([Vector2(ax, c.y + 4), Vector2(ax + 6, c.y - 4), Vector2(ax + 12, c.y + 4)]), Color(0.43, 0.88, 0.48, 0.8 * e))
		var tt := "%d" % trophies
		var tw := font.get_string_size(tt, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
		draw_string(font, Vector2(r.end.x - tw - 34, c.y + 6), tt, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(1, 1, 1, e))
		var tc := Vector2(r.end.x - 20, c.y)
		var ycol := Color("ffd23f", e)
		draw_colored_polygon(PackedVector2Array([tc + Vector2(-7, -7), tc + Vector2(7, -7), tc + Vector2(4, 1), tc + Vector2(-4, 1)]), ycol)
		draw_rect(Rect2(tc + Vector2(-4, 4), Vector2(8, 3)), ycol)


## Sorteggio: tutte le piste in fila, poi la ruota gira e si ferma su quella della gara.
class Draw extends Control:
	const SPIN := 4.6
	var sfx
	var t := 0.0
	var cards: Array = []
	var ids: Array = []
	var cols: Array = []
	var chosen := 0
	var ang := 0.0
	var ang_end := 0.0
	var spin_t := -1.0
	var last_seg := -1
	var done := false
	var opps: Array = []

	func _ready() -> void:
		for d in Tracks.TRACKS:
			ids.append(d["id"])
			cols.append(Tracks.theme_of(d)["ground"][1])
		chosen = randi() % ids.size()
		var seg := TAU / ids.size()
		ang_end = 5.0 * TAU + fposmod(-chosen * seg, TAU) + randf_range(-0.3, 0.3) * seg
		opps = Ranked.opponents(Game.tier, Game.trophies)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		row.set_anchors_preset(Control.PRESET_TOP_WIDE)
		row.offset_left = 24
		row.offset_right = -24
		row.offset_top = 92
		row.offset_bottom = 92 + 160
		add_child(row)
		for i in ids.size():
			var c := MiniTrack.new()
			c.def = Tracks.get_track(ids[i])
			c.delay = 0.1 + i * 0.1
			c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(c)
			cards.append(c)

	func _process(delta: float) -> void:
		t += delta
		if t > 1.3 and spin_t < 0.0:
			spin_t = 0.0
			for c in cards:
				c.dimming = true
		if spin_t >= 0.0 and not done:
			spin_t += delta
			var u := clampf(spin_t / SPIN, 0.0, 1.0)
			ang = ang_end * (1.0 - pow(1.0 - u, 3.2))
			var seg := TAU / ids.size()
			var cur := int(fposmod(-ang + seg * 0.5, TAU) / seg) % ids.size()
			if cur != last_seg:
				last_seg = cur
				for i in cards.size():
					cards[i].lit = i == cur
				if sfx and u < 0.97:
					sfx.play("tap", 1.0 + u * 0.3)
			if u >= 1.0:
				done = true
				for i in cards.size():
					cards[i].lit = i == chosen
					cards[i].won = i == chosen
				if sfx:
					sfx.play("cheer")
				var tw := create_tween()
				tw.tween_interval(2.6)
				tw.tween_callback(func():
					Modes.start_ranked(ids[chosen], opps, Ranked.bot_bonus(Game.tier))
					Game.go("res://scenes/race.tscn"))
		queue_redraw()

	func _draw() -> void:
		var font := get_theme_default_font()
		var vs := size
		draw_rect(Rect2(Vector2.ZERO, vs), Color(0, 0, 0, 0.35))
		var title := "SORTEGGIO DELLA PISTA"
		var tw := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 36).x
		draw_string_outline(font, Vector2((vs.x - tw) * 0.5, 62), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 36, 8, Color(0, 0, 0, 0.5))
		draw_string(font, Vector2((vs.x - tw) * 0.5, 62), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 36, Color.WHITE)
		if spin_t < 0.0:
			return
		# la ruota entra crescendo
		var app := clampf(spin_t / 0.35, 0.0, 1.0) if not done else 1.0
		var e := 1.0 - pow(1.0 - app, 3.0)
		var c := Vector2(vs.x * 0.5, vs.y - 200)
		var R := 160.0 * e
		var n := ids.size()
		var seg := TAU / n
		draw_circle(c + Vector2(0, 8), R + 12, Color(0, 0, 0, 0.4))
		draw_circle(c, R + 12, Color("1c2733"))
		for i in n:
			var a0 := -PI * 0.5 + ang + i * seg - seg * 0.5
			var pts := PackedVector2Array([c])
			for q in 13:
				var a := a0 + seg * q / 12.0
				pts.append(c + Vector2(cos(a), sin(a)) * R)
			var cc: Color = cols[i]
			if done and i == chosen:
				cc = cc.lightened(0.2 + 0.15 * sin(t * 8.0))
			draw_colored_polygon(pts, cc)
			draw_line(c, c + Vector2(cos(a0), sin(a0)) * R, Color(1, 1, 1, 0.8), 3.0, true)
			# nome sulla fetta, lungo il raggio
			var am := a0 + seg * 0.5
			var nm: String = Tracks.get_track(ids[i])["name"]
			var fs := 14
			var w := font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			# a sinistra la scritta si gira, così non è mai a testa in giù
			draw_set_transform(c + Vector2(cos(am), sin(am)) * R * 0.58, am + (PI if cos(am) < 0.0 else 0.0), Vector2.ONE * e)
			draw_string_outline(font, Vector2(-w * 0.5, 5), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, 0.7))
			draw_string(font, Vector2(-w * 0.5, 5), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		# lucine sul bordo
		for q in 20:
			var a := q * TAU / 20.0
			var on := (q + int(t * 8.0)) % 2 == 0
			draw_circle(c + Vector2(cos(a), sin(a)) * (R + 6), 3.5, Color("ffd23f") if on else Color(1, 1, 1, 0.3))
		draw_circle(c, 24 * e, Color("ff8a1f"))
		draw_circle(c, 14 * e, Color.WHITE)
		# lancetta in alto
		var pt := c + Vector2(0, -R - 6)
		var tri := PackedVector2Array([pt + Vector2(-16, -22), pt + Vector2(16, -22), pt + Vector2(0, 12)])
		draw_colored_polygon(tri, Color("e53935"))
		tri.append(tri[0])
		draw_polyline(tri, Color.WHITE, 2.0, true)
		# avversari a sinistra, esito a destra
		var ox := 48.0
		var oy := vs.y - 300
		draw_string(font, Vector2(ox, oy), "AVVERSARI", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(1, 1, 1, 0.6))
		for i in opps.size():
			draw_string(font, Vector2(ox, oy + 36 + i * 34), str(opps[i]), HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color.WHITE)
		draw_string(font, Vector2(ox, oy + 36 + opps.size() * 34), "Grado " + str(Ranked.tier(Game.tier)["name"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Ranked.color(Game.tier))
		if done:
			var a := clampf((spin_t - SPIN) * 3.0 + 1.0, 0.0, 1.0)
			var nm: String = Tracks.get_track(ids[chosen])["name"]
			var lines := ["SI CORRE SU", nm.to_upper()]
			for li in 2:
				var fs2 := 20 if li == 0 else 32
				var w2 := font.get_string_size(lines[li], HORIZONTAL_ALIGNMENT_LEFT, -1, fs2).x
				var p := Vector2(vs.x - 48 - w2, vs.y - 260 + li * 44)
				draw_string_outline(font, p, lines[li], HORIZONTAL_ALIGNMENT_LEFT, -1, fs2, 6, Color(0, 0, 0, 0.5 * a))
				draw_string(font, p, lines[li], HORIZONTAL_ALIGNMENT_LEFT, -1, fs2, Color(1, 0.82, 0.25, a) if li == 1 else Color(1, 1, 1, a))


## Pista in miniatura del sorteggio: si accende quando la ruota ci passa sopra.
class MiniTrack extends Control:
	var def := {}
	var delay := 0.0
	var lit := false
	var won := false
	var dimming := false
	var t := 0.0
	var glow := 0.0
	var prev: Control

	func _ready() -> void:
		prev = TS.TrackPreview.new()
		prev.setup(def)
		prev.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(prev)
		resized.connect(_fit)
		_fit()

	func _fit() -> void:
		if prev:
			prev.position = Vector2(8, 8)
			prev.size = size - Vector2(16, 40)

	func _process(delta: float) -> void:
		t += delta
		glow = move_toward(glow, 1.0 if lit else 0.0, delta * 10.0)
		var k := clampf((t - delay) / 0.4, 0.0, 1.0)
		modulate.a = 1.0 - pow(1.0 - k, 3.0)
		pivot_offset = size * 0.5
		var s := 1.0 + 0.06 * glow + (0.03 * sin(t * 6.0) if won else 0.0)
		scale = Vector2(s, s)
		var dim := (1.0 - glow) if dimming else 0.0
		prev.modulate = Color.WHITE.lerp(Color(0.45, 0.45, 0.5), dim)
		queue_redraw()

	func _draw() -> void:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.06, 0.07, 0.11, 0.9)
		sb.set_corner_radius_all(16)
		sb.set_border_width_all(3)
		sb.border_color = Color(1, 1, 1, 0.15).lerp(Color("ffd23f"), glow)
		sb.shadow_color = Color(1, 0.82, 0.25, 0.5 * glow)
		sb.shadow_size = int(16 * glow)
		draw_style_box(sb, Rect2(Vector2.ZERO, size))
		var font := get_theme_default_font()
		var nm: String = def.get("name", "")
		var w := font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		draw_string(font, Vector2((size.x - w) * 0.5, size.y - 12), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color.WHITE)
