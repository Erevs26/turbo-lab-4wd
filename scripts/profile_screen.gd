extends Control
## Profilo: livello ed esperienza, vittorie e gare, bacheca dei trofei di fine stagione, prossimi sblocchi.

const Story = preload("res://scripts/story.gd")
const Profile = preload("res://scripts/profile.gd")
const Ranked = preload("res://scripts/ranked.gd")
const Seasons = preload("res://scripts/seasons.gd")
const Tracks = preload("res://scripts/tracks.gd")
const Race = preload("res://scripts/race.gd")


func _ready() -> void:
	theme = Game.get_theme()
	Seasons.check()
	Story.Screen.background(self, Color("173d63"))
	var root := Story.Screen.frame(self, "PROFILO", "Il tuo livello da pilota, le vittorie e i trofei di stagione")
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 18)
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(h)

	# 1. pilota: casco, nome, livello, esperienza e numeri delle gare
	var left := _card(h, Color("3aa0ff"))
	left.size_flags_stretch_ratio = 1.15
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 10)
	left.add_child(lv)
	var head := Head.new()
	head.custom_minimum_size = Vector2(0, 104)
	head.tooltip_text = "Cambia icona"
	head.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	lv.add_child(head)
	# icona del profilo: toccando il casco si sceglie un'altra icona
	var picks := HBoxContainer.new()
	picks.alignment = BoxContainer.ALIGNMENT_CENTER
	picks.add_theme_constant_override("separation", 8)
	picks.visible = false
	lv.add_child(picks)
	for i in Profile.AVATARS.size():
		var b := AvatarPick.new()
		b.idx = i
		b.pressed.connect(func():
			Game.avatar = i
			Game.save_game()
			picks.visible = false)
		picks.add_child(b)
	head.gui_input.connect(func(ev: InputEvent):
		if (ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT) or (ev is InputEventScreenTouch and ev.pressed):
			picks.visible = not picks.visible)
	var bar := XpBar.new()
	bar.custom_minimum_size = Vector2(0, 50)
	lv.add_child(bar)
	var pr: Array = Profile.progress(Game.xp)
	var miss := Label.new()
	miss.text = "Mancano %d XP per il livello %d" % [int(pr[1]) - int(pr[0]), Game.level_num() + 1]
	miss.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	miss.add_theme_font_size_override("font_size", 18)
	lv.add_child(miss)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	lv.add_child(grid)
	var races := int(Game.stats.get("race", 0))
	var wins := int(Game.stats.get("win", 0))
	var pods := int(Game.stats.get("podium", 0))
	for d in [["VITTORIE", str(wins), Color("ffd23f")], ["GARE", str(races), Color("9fe3ff")],
			["PODI", str(pods), Color("ff9f43")], ["% VITTORIE", "%d%%" % (roundi(100.0 * wins / races) if races > 0 else 0), Color("6ee07a")]]:
		var tile := Tile.new()
		tile.caption = d[0]
		tile.value = d[1]
		tile.col = d[2]
		tile.custom_minimum_size = Vector2(0, 64)
		tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(tile)

	# record per pista: gara intera e giro migliore
	var rt := Label.new()
	rt.text = "RECORD PER PISTA"
	rt.add_theme_font_size_override("font_size", 17)
	rt.add_theme_color_override("font_color", Color("9fc3e8"))
	lv.add_child(rt)
	var tg := GridContainer.new()
	tg.columns = 3
	tg.add_theme_constant_override("h_separation", 14)
	tg.add_theme_constant_override("v_separation", 3)
	lv.add_child(tg)
	for hd in ["", "GARA", "GIRO"]:
		var hl := Label.new()
		hl.text = hd
		hl.add_theme_font_size_override("font_size", 12)
		hl.add_theme_color_override("font_color", Color("7f93ad"))
		tg.add_child(hl)
	for tr in Tracks.TRACKS:
		var b: Dictionary = Game.best_times.get(tr["id"], {})
		var cells := [str(tr["name"]), Race.fmt_time(float(b.get("race", -1.0))), Race.fmt_time(float(b.get("lap", -1.0)))]
		for k in 3:
			var cl := Label.new()
			cl.text = cells[k]
			cl.add_theme_font_size_override("font_size", 15)
			if k == 0:
				cl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				cl.add_theme_color_override("font_color", Color("cfd8e6") if not b.is_empty() else Color(1, 1, 1, 0.4))
			else:
				cl.add_theme_color_override("font_color", Color("ffd23f") if cells[k] != "--" else Color(1, 1, 1, 0.3))
			tg.add_child(cl)

	# 2. bacheca: trofei di fine stagione, stagione in corso e stagioni passate
	var mid := _card(h, Color("f4c430"))
	mid.size_flags_stretch_ratio = 1.25
	var mv := VBoxContainer.new()
	mv.add_theme_constant_override("separation", 8)
	mid.add_child(mv)
	var t0 := Label.new()
	t0.text = "TROFEI DI STAGIONE"
	t0.add_theme_font_size_override("font_size", 22)
	mv.add_child(t0)
	var shelf := Shelf.new()
	shelf.custom_minimum_size = Vector2(0, 190)
	mv.add_child(shelf)
	var cur_t := Ranked.tier(Game.tier)
	var now := Label.new()
	now.text = "Stagione di %s · finisce tra %d giorni" % [Seasons.label(Game.season), Seasons.days_left()]
	now.add_theme_font_size_override("font_size", 17)
	now.add_theme_color_override("font_color", Color("ffd23f"))
	mv.add_child(now)
	var now2 := Label.new()
	now2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if Game.level_num() < Profile.LV_TOURNEY:
		now2.text = "Il Torneo si sblocca al livello %d: poi ogni mese vinci il trofeo del grado che raggiungi." % Profile.LV_TOURNEY
	elif Game.season_races == 0:
		now2.text = "Corri almeno un torneo questo mese per avere il trofeo a fine stagione."
	else:
		now2.text = "Grado %s · %d trofei · %d° in classifica. A fine mese ricevi il trofeo %s." % [cur_t["name"], Game.trophies,
			Ranked.rank_of(Game.tier, Game.trophies), cur_t["name"]]
	now2.add_theme_font_size_override("font_size", 15)
	now2.add_theme_color_override("font_color", Color("cfd8e6"))
	mv.add_child(now2)
	if not Game.season_log.is_empty():
		var t3 := Label.new()
		t3.text = "STAGIONI PASSATE"
		t3.add_theme_font_size_override("font_size", 15)
		t3.add_theme_color_override("font_color", Color("9fc3e8"))
		mv.add_child(t3)
		var log: Array = Game.season_log.duplicate()
		log.reverse()
		for e in log.slice(0, 3):
			var ti := 0
			for k in Ranked.TIERS.size():
				if Ranked.TIERS[k]["id"] == str(e.get("tier", "")):
					ti = k
			var el := Label.new()
			el.text = "%s  ·  %s  ·  %d°" % [Seasons.label(str(e.get("season", ""))).capitalize(), Ranked.tier(ti)["name"], int(e.get("rank", 0))]
			el.add_theme_font_size_override("font_size", 15)
			el.add_theme_color_override("font_color", Ranked.color(ti))
			mv.add_child(el)

	# 3. prossimi livelli e sblocchi
	var right := _card(h, Color("6ee07a"))
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 6)
	right.add_child(rv)
	var t1 := Label.new()
	t1.text = "PROSSIMI LIVELLI"
	t1.add_theme_font_size_override("font_size", 22)
	rv.add_child(t1)
	var cur := Game.level_num()
	for k in 4:
		var l := cur + k
		var row := Row.new()
		row.level = l
		row.current = k == 0
		row.xp = Profile.need(l)
		for u in Profile.UNLOCKS:
			if int(u["level"]) == l + 1:
				row.unlock = str(u["short"])
		row.delay = 0.2 + k * 0.08
		rv.add_child(row)
	var t2 := Label.new()
	t2.text = "SBLOCCHI"
	t2.add_theme_font_size_override("font_size", 22)
	rv.add_child(t2)
	for u in Profile.UNLOCKS:
		var ul := Label.new()
		var ok: bool = cur >= int(u["level"])
		ul.text = ("✓  " if ok else "Liv. %d  ·  " % int(u["level"])) + str(u["what"])
		ul.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ul.add_theme_font_size_override("font_size", 16)
		ul.add_theme_color_override("font_color", Color("6ee07a") if ok else Color("cfd8e6"))
		rv.add_child(ul)
	var how := Label.new()
	how.text = "Ogni gara dà esperienza: %d XP al primo, %d al secondo, %d al terzo, %d al quarto." % Profile.XP_PLACE
	how.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	how.add_theme_color_override("font_color", Color("9fc3e8"))
	how.add_theme_font_size_override("font_size", 14)
	rv.add_child(how)


func _card(parent: Control, col: Color) -> PanelContainer:
	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.07, 0.11, 0.86)
	sb.set_corner_radius_all(22)
	sb.set_border_width_all(2)
	sb.border_width_top = 6
	sb.border_color = col
	for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
		sb.set_content_margin(side, 22)
	p.add_theme_stylebox_override("panel", sb)
	parent.add_child(p)
	return p


## Casco grande, nome e numero del livello in un distintivo.
class Head extends Control:
	var t := 0.0

	func _process(delta: float) -> void:
		t += delta
		queue_redraw()

	func _draw() -> void:
		var font := get_theme_default_font()
		var c := Vector2(size.x * 0.5 - 110, size.y * 0.5 + sin(t * 2.0) * 3.0)
		Profile.draw_avatar(self, c, 58.0, Game.avatar)
		# matita: il casco si tocca per cambiare icona
		var pc := c + Vector2(-46, 40)
		draw_circle(pc, 17.0, Color("0b1a2b"))
		draw_circle(pc, 14.0, Color("ff8a1f"))
		var dir := Vector2(1, -1).normalized()
		draw_line(pc - dir * 7.0, pc + dir * 6.0, Color.WHITE, 4.0)
		draw_colored_polygon(PackedVector2Array([pc - dir * 7.0 + Vector2(-2, -2).rotated(0.0), pc - dir * 11.0, pc - dir * 7.0 + Vector2(2, 2)]), Color.WHITE)
		# distintivo del livello sul casco
		var bc := c + Vector2(44, 42)
		draw_circle(bc, 24.0, Color("0b1a2b"))
		draw_circle(bc, 21.0, Color("3aa0ff"))
		var lvs := str(Game.level_num())
		var w := font.get_string_size(lvs, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
		draw_string(font, bc + Vector2(-w * 0.5, 8), lvs, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color.WHITE)
		draw_string_outline(font, Vector2(c.x + 84, c.y - 4), Game.player_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 34, 6, Color(0, 0, 0, 0.4))
		draw_string(font, Vector2(c.x + 84, c.y - 4), Game.player_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 34, Color.WHITE)
		draw_string(font, Vector2(c.x + 86, c.y + 28), "LIVELLO %d" % Game.level_num(), HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color("9fe3ff"))


## Barra dell'esperienza che si riempie all'apertura.
class XpBar extends Control:
	var t := 0.0

	func _process(delta: float) -> void:
		t += delta
		queue_redraw()

	func _draw() -> void:
		var font := get_theme_default_font()
		var pr: Array = Profile.progress(Game.xp)
		var k := clampf((t - 0.3) / 0.9, 0.0, 1.0)
		var f := (1.0 - pow(1.0 - k, 3.0)) * float(pr[0]) / float(pr[1])
		var r := Rect2(Vector2(0, 10), Vector2(size.x, 30))
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color(0, 0, 0, 0.5)
		bg.set_corner_radius_all(15)
		bg.set_border_width_all(2)
		bg.border_color = Color(1, 1, 1, 0.1)
		draw_style_box(bg, r)
		if f > 0.0:
			var fg := StyleBoxFlat.new()
			fg.bg_color = Color("3aa0ff")
			fg.set_corner_radius_all(15)
			var fr := Rect2(r.position, Vector2(maxf(r.size.x * f, 30.0), r.size.y))
			draw_style_box(fg, fr)
			# luccichio che scorre
			var ph := fmod(t * 0.5, 1.0)
			var x := fr.position.x + fr.size.x * ph
			draw_rect(Rect2(Vector2(x - 10, fr.position.y + 4), Vector2(20, fr.size.y - 8)), Color(1, 1, 1, 0.18))
		var txt := "%d / %d XP" % [int(round(float(pr[0]) * k)), int(pr[1])]
		var w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
		draw_string_outline(font, Vector2((size.x - w) * 0.5, r.position.y + 21), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, 5, Color(0, 0, 0, 0.6))
		draw_string(font, Vector2((size.x - w) * 0.5, r.position.y + 21), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color.WHITE)


## Riga di un livello: quanta esperienza serve e cosa sblocca il successivo.
class Row extends Control:
	var level := 1
	var xp := 0
	var current := false
	var unlock := ""
	var delay := 0.0
	var t := 0.0

	func _init() -> void:
		custom_minimum_size = Vector2(0, 40)

	func _process(delta: float) -> void:
		t += delta
		queue_redraw()

	func _draw() -> void:
		var k := clampf((t - delay) / 0.35, 0.0, 1.0)
		var e := 1.0 - pow(1.0 - k, 3.0)
		var r := Rect2(Vector2(60.0 * (1.0 - e), 2), size - Vector2(0, 4))
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color("3aa0ff", 0.18 * e) if current else Color(1, 1, 1, 0.05 * e)
		sb.set_corner_radius_all(12)
		draw_style_box(sb, r)
		var font := get_theme_default_font()
		var y := r.position.y + r.size.y * 0.5 + 6
		draw_string(font, Vector2(r.position.x + 14, y), "Liv. %d → %d" % [level, level + 1], HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(1, 1, 1, e))
		draw_string(font, Vector2(r.position.x + 124, y), "%d XP" % xp, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(0.62, 0.89, 1.0, e))
		if unlock != "":
			draw_string(font, Vector2(r.position.x + 208, y - 1), unlock, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 214, 13, Color(1.0, 0.82, 0.25, e))


## Casella con un numero grande (vittorie, gare...).
class Tile extends Control:
	var caption := ""
	var value := ""
	var col := Color.WHITE

	func _draw() -> void:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(1, 1, 1, 0.06)
		sb.set_corner_radius_all(14)
		sb.border_width_left = 4
		sb.border_color = col
		draw_style_box(sb, Rect2(Vector2.ZERO, size))
		var font := get_theme_default_font()
		draw_string(font, Vector2(16, 30), value, HORIZONTAL_ALIGNMENT_LEFT, -1, 28, col)
		draw_string(font, Vector2(16, 52), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("cfd8e6"))


## Bacheca: una coppa per grado (Legno ... Campione) con quante volte l'hai vinta.
class Shelf extends Control:
	var t := 0.0

	func _process(delta: float) -> void:
		t += delta
		queue_redraw()

	func _draw() -> void:
		var font := get_theme_default_font()
		var n := Ranked.TIERS.size()
		var per_row := 5
		var cw := size.x / per_row
		var rh := size.y / 2.0
		for i in n:
			var cx := cw * (i % per_row + 0.5) + (cw * 0.5 if i >= per_row else 0.0)
			var cy := rh * (i / per_row) + rh * 0.42
			var cnt := int(Game.cups.get(Ranked.TIERS[i]["id"], 0))
			# mensola
			draw_rect(Rect2(cx - cw * 0.42, cy + rh * 0.3, cw * 0.84, 4), Color(1, 1, 1, 0.12))
			var pop := clampf((t - 0.1 * i) / 0.4, 0.0, 1.0)
			var r := minf(cw, rh) * 0.3 * (0.6 + 0.4 * pop)
			if cnt > 0:
				draw_circle(Vector2(cx, cy), r * 1.5, Color(Ranked.color(i), 0.12 + 0.05 * sin(t * 3.0 + i)))
			Seasons.draw_cup(self, Vector2(cx, cy), r, i, cnt == 0)
			if cnt > 0:
				var txt := "x%d" % cnt
				draw_string_outline(font, Vector2(cx + r * 0.55, cy + r * 0.95), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, 5, Color(0, 0, 0, 0.7))
				draw_string(font, Vector2(cx + r * 0.55, cy + r * 0.95), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color.WHITE)
			var nm: String = Ranked.TIERS[i]["name"]
			var w := font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			draw_string(font, Vector2(cx - w * 0.5, cy + rh * 0.3 + 18), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 12,
				Ranked.color(i) if cnt > 0 else Color(1, 1, 1, 0.35))


## Una delle icone da scegliere (casco colorato).
class AvatarPick extends Button:
	var idx := 0

	func _init() -> void:
		flat = true
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(52, 52)
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _process(_d: float) -> void:
		queue_redraw()

	func _draw() -> void:
		var on: bool = Game.avatar == idx
		var c := size * 0.5
		if on:
			draw_circle(c, 26.0, Color(1, 0.55, 0.12, 0.4))
		Profile.draw_avatar(self, c, 21.0 if on or is_hovered() else 18.0, idx)
