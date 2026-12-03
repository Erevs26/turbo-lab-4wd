extends Control
## Negozio: si spendono i crediti (vernici speciali, cromature, adesivi, skin delle piste)
## e si guadagnano con le sfide giornaliere, settimanali e gli obiettivi.

const Story = preload("res://scripts/story.gd")
const Shop = preload("res://scripts/shop_items.gd")
const Challenges = preload("res://scripts/challenges.gd")
const CoinBadge = preload("res://scripts/coin_badge.gd")
const Look = preload("res://scripts/look.gd")

const TABS := [["car", "LIVREE E CROMATURE"], ["skin", "SKIN DELLE PISTE"], ["boost", "BOOST OFFICINA"], ["sfide", "SFIDE E OBIETTIVI"]]
const GD = preload("res://scripts/garage_data.gd")
const Icons = preload("res://scripts/garage_icons.gd")

var tab := "car"
var coins: Control
var tab_btns := {}
var body: VBoxContainer
var toast_l: Label
var toast_t := 0.0


func _ready() -> void:
	theme = Game.get_theme()
	Challenges.refresh()
	Story.Screen.background(self, Color("5a1a3a"))
	var root := Story.Screen.frame(self, "NEGOZIO", "Spendi i crediti che guadagni vincendo e completando le sfide")
	coins = CoinBadge.new()
	coins.amount = Game.credits
	coins.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	(root.get_child(0) as HBoxContainer).add_child(coins)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 10)
	root.add_child(tabs)
	for tb in TABS:
		var b := TabButton.new()
		b.caption = tb[1]
		b.custom_minimum_size = Vector2(220, 48)
		var id: String = tb[0]
		b.pressed.connect(func(): _show(id))
		tabs.add_child(b)
		tab_btns[id] = b
	(tab_btns["sfide"] as TabButton).badge = Challenges.ready_count()
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(sc)
	body = VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	sc.add_child(body)
	toast_l = Label.new()
	toast_l.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	toast_l.position = Vector2(-300, -70)
	toast_l.size = Vector2(600, 40)
	toast_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_l.add_theme_font_size_override("font_size", 22)
	toast_l.add_theme_color_override("font_color", Color("ffd23f"))
	toast_l.add_theme_constant_override("outline_size", 6)
	toast_l.add_theme_color_override("font_outline_color", Color.BLACK)
	toast_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(toast_l)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--tab="):
			tab = a.substr(6)
	_show(tab)


func _process(delta: float) -> void:
	toast_t -= delta
	toast_l.modulate.a = clampf(toast_t, 0.0, 1.0)


func _toast(msg: String) -> void:
	toast_l.text = msg
	toast_t = 2.4


func _show(id: String) -> void:
	tab = id
	for k in tab_btns:
		(tab_btns[k] as TabButton).on = k == id
	for c in body.get_children():
		c.queue_free()
	match id:
		"car":
			_grid(["finish", "sticker"])
		"skin":
			_skins()
		"sfide":
			_challenges()
		"boost":
			_boosts()


func _grid(kinds: Array) -> void:
	var g := GridContainer.new()
	g.columns = 3
	g.add_theme_constant_override("h_separation", 14)
	g.add_theme_constant_override("v_separation", 14)
	body.add_child(g)
	var n := 0
	for it in Shop.ITEMS:
		if not kinds.has(it["kind"]):
			continue
		var card := ItemCard.new()
		card.item = it
		card.delay = 0.05 + n * 0.06
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.pressed.connect(func(): _press(card))
		g.add_child(card)
		n += 1


func _skins() -> void:
	var orig := ItemCard.new()
	orig.item = {"id": "", "kind": "skin", "ref": "", "name": "Piste originali", "price": 0,
		"desc": "Ogni pista con il suo cielo di sempre", "col": "6ec6ff"}
	orig.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	orig.pressed.connect(func(): _press(orig))
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 14)
	g.add_theme_constant_override("v_separation", 14)
	body.add_child(g)
	g.add_child(orig)
	var n := 1
	for it in Shop.ITEMS:
		if it["kind"] != "skin":
			continue
		var card := ItemCard.new()
		card.item = it
		card.delay = 0.05 + n * 0.06
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.pressed.connect(func(): _press(card))
		g.add_child(card)
		n += 1


func _press(card) -> void:
	var it: Dictionary = card.item
	var id: String = it["id"]
	if it["kind"] == "skin" and (id == "" or Game.owned.has(id)):
		Game.track_skin = it["ref"]
		Game.save_game()
		_toast("Skin in uso: " + str(it["name"]))
		_refresh_cards()
		return
	if Game.owned.has(id):
		_toast("Ce l'hai già: si usa in Garage, in cabina di verniciatura")
		return
	var why := Shop.buy(id)
	if why != "":
		_toast(why)
		card.shake = 1.0
		return
	coins.amount = Game.credits
	card.bought = 1.0
	_toast("Comprato: " + str(it["name"]) + ("!" if it["kind"] == "skin" else ". Lo trovi in Garage."))
	_refresh_cards()


func _refresh_cards() -> void:
	for c in body.get_children():
		for cc in c.get_children():
			cc.queue_redraw()


func _challenges() -> void:
	var secs := [["SFIDE DI OGGI", Challenges.daily_list(), false, _left_txt(false)],
		["SFIDE DELLA SETTIMANA", Challenges.weekly_list(), true, _left_txt(true)],
		["OBIETTIVI", Challenges.ACHIEVEMENTS, false, ""]]
	var n := 0
	for sec in secs:
		var hh := HBoxContainer.new()
		body.add_child(hh)
		var t := Label.new()
		t.text = sec[0]
		t.add_theme_font_size_override("font_size", 22)
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hh.add_child(t)
		if sec[3] != "":
			var lt := Label.new()
			lt.text = sec[3]
			lt.add_theme_color_override("font_color", Color("9fc3e8"))
			hh.add_child(lt)
		var list: Array = sec[1]
		# negli obiettivi prima quelli da riscuotere, poi in corso, poi già presi
		if sec[0] == "OBIETTIVI":
			list = list.duplicate()
			list.sort_custom(func(a, b): return _ach_order(a) < _ach_order(b))
		for c in list:
			var row := ChallengeRow.new()
			row.ch = c
			row.weekly = sec[2]
			row.delay = 0.05 + n * 0.03
			row.pressed.connect(func():
				var got := Challenges.claim(row.ch, row.weekly)
				if got > 0:
					coins.amount = Game.credits
					row.flash = 1.0
					_toast("+%d crediti!" % got)
					(tab_btns["sfide"] as TabButton).badge = Challenges.ready_count())
			body.add_child(row)
			n += 1


## Boost per i lavori dell'officina: per ora gratis.
func _boosts() -> void:
	var l := Label.new()
	l.text = "Accorciano i lavori di miglioria del garage. Per ora sono gratis: prendine quanti ne vuoi e usali dal PC dell'officina."
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_color_override("font_color", Color("9fc3e8"))
	body.add_child(l)
	var g := GridContainer.new()
	g.columns = 3
	g.add_theme_constant_override("h_separation", 14)
	g.add_theme_constant_override("v_separation", 14)
	body.add_child(g)
	var n := 0
	for bo in GD.BOOSTS:
		var sec: int = bo[0]
		var card := ItemCard.new()
		card.item = {"id": "boost_%d" % sec, "kind": "boost", "ref": str(sec), "name": "Boost " + str(bo[1]), "price": 0,
			"desc": "Ne hai %d · gratis" % GD.boosts(sec), "col": "ff9800"}
		card.delay = 0.05 + n * 0.06
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.pressed.connect(func():
			GD.add_boost(sec)
			card.item["desc"] = "Ne hai %d · gratis" % GD.boosts(sec)
			card.bought = 1.0
			_toast("Boost %s preso! Usalo dal PC del garage" % bo[1]))
		g.add_child(card)
		n += 1


func _ach_order(c: Dictionary) -> int:
	var s := Challenges.state(c)
	if s[2]:
		return 2
	return 0 if s[0] >= s[1] else 1


func _left_txt(weekly: bool) -> String:
	var now := Challenges.now_local()
	var end := 0.0
	if weekly:
		end = (Challenges.week_key() + 1) * 7 * 86400.0 - 3 * 86400.0
	else:
		end = (Challenges.day_key() + 1) * 86400.0
	var left := int(end - now)
	if left > 86400:
		return "Nuove tra %d giorni" % ceili(left / 86400.0)
	return "Nuove tra %d h %02d min" % [left / 3600, (left % 3600) / 60]


## Linguetta in alto.
class TabButton extends Button:
	var caption := ""
	var on := false
	var badge := 0
	var hot := 0.0

	func _init() -> void:
		flat = true
		focus_mode = Control.FOCUS_NONE
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _process(delta: float) -> void:
		hot = move_toward(hot, 1.0 if is_hovered() else 0.0, delta * 6.0)
		queue_redraw()

	func _draw() -> void:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color("e0457b") if on else Color(1, 1, 1, 0.06 + 0.08 * hot)
		sb.set_corner_radius_all(24)
		if on:
			sb.shadow_color = Color("e0457b", 0.4)
			sb.shadow_size = 10
		draw_style_box(sb, Rect2(Vector2.ZERO, size))
		var font := get_theme_default_font()
		var w := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
		draw_string(font, Vector2((size.x - w) * 0.5, size.y * 0.5 + 6), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color.WHITE if on else Color(1, 1, 1, 0.75))
		if badge > 0:
			var bc := Vector2(size.x - 12, 8)
			draw_circle(bc, 12, Color("e53935"))
			var bt := str(badge)
			var bw := font.get_string_size(bt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
			draw_string(font, bc + Vector2(-bw * 0.5, 5), bt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color.WHITE)


## Biglietto di un oggetto in vendita: anteprima, nome, prezzo o "in uso".
class ItemCard extends Button:
	var item := {}
	var delay := 0.0
	var t := 0.0
	var hot := 0.0
	var shake := 0.0
	var bought := 0.0

	func _init() -> void:
		flat = true
		focus_mode = Control.FOCUS_NONE
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _ready() -> void:
		custom_minimum_size = Vector2(0, 230 if item["kind"] == "skin" else 210)

	func _process(delta: float) -> void:
		t += delta
		hot = move_toward(hot, 1.0 if is_hovered() else 0.0, delta * 6.0)
		shake = maxf(0.0, shake - delta * 2.5)
		bought = maxf(0.0, bought - delta * 1.2)
		queue_redraw()

	func _owned() -> bool:
		return item["id"] == "" or Game.owned.has(item["id"])

	func _draw() -> void:
		var k := clampf((t - delay) / 0.4, 0.0, 1.0)
		var e := 1.0 - pow(1.0 - k, 3.0)
		if e <= 0.0:
			return
		var col := Color(item["col"])
		var off := Vector2(sin(shake * 40.0) * 8.0 * shake, 40.0 * (1.0 - e) - hot * 4.0)
		var r := Rect2(off + Vector2(0, 4), size - Vector2(0, 8))
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.07, 0.08, 0.12, 0.9 * e)
		sb.set_corner_radius_all(20)
		sb.set_border_width_all(2)
		sb.border_color = Color(col, (0.35 + 0.45 * hot) * e)
		sb.shadow_color = Color(col, 0.25 * hot + 0.6 * bought)
		sb.shadow_size = int(6 + 10 * hot + 20 * bought)
		draw_style_box(sb, r)
		var pv := Rect2(r.position + Vector2(12, 12), Vector2(r.size.x - 24, r.size.y * 0.5))
		_preview(pv, col, e)
		var font := get_theme_default_font()
		draw_string(font, Vector2(r.position.x + 16, pv.end.y + 30), item["name"], HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 32, 21, Color(1, 1, 1, e))
		draw_string(font, Vector2(r.position.x + 16, pv.end.y + 52), item["desc"], HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 180, 14, Color(0.75, 0.82, 0.9, e))
		# prezzo, "tuo" o "in uso"
		var br := Rect2(Vector2(r.end.x - 150, r.end.y - 46), Vector2(136, 34))
		var bb := StyleBoxFlat.new()
		bb.set_corner_radius_all(17)
		var txt := ""
		var tc := Color.WHITE
		if item["kind"] == "skin" and _owned():
			var in_use: bool = Game.track_skin == item["ref"]
			bb.bg_color = Color("2e9e52") if in_use else Color(1, 1, 1, 0.12 + 0.1 * hot)
			txt = "IN USO ✓" if in_use else "USA"
		elif _owned():
			bb.bg_color = Color(1, 1, 1, 0.1)
			txt = "TUO ✓"
			tc = Color("6ee07a")
		elif int(item["price"]) == 0:
			bb.bg_color = Color("2e9e52").lightened(0.1 * hot)
			txt = "GRATIS"
		else:
			var can: bool = Game.credits >= int(item["price"])
			bb.bg_color = Color("f4b400") if can else Color(0.3, 0.3, 0.35)
			txt = str(item["price"])
			tc = Color("2a1d00") if can else Color(1, 1, 1, 0.6)
		bb.bg_color.a *= e
		draw_style_box(bb, br)
		var w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
		var tx := br.get_center().x - w * 0.5
		if not _owned() and int(item["price"]) > 0:
			tx += 12
			CoinBadge.draw_coin(self, Vector2(tx - 16, br.get_center().y), 11)
		draw_string(font, Vector2(tx, br.get_center().y + 6), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(tc, tc.a * e))

	func _preview(pv: Rect2, col: Color, e: float) -> void:
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(14)
		match str(item["kind"]):
			"skin":
				# cielo a strisce con sole, colline e un pezzo di pista
				var Shop2 = load("res://scripts/shop_items.gd")
				var th: Dictionary = Shop2.SKINS.get(item["ref"], {"sky_top": Color("4a8fe0"), "sky_hor": Color("cfe4f7"), "sun": Color.WHITE})
				for i in 12:
					var y0 := pv.position.y + pv.size.y * i / 12.0
					var c: Color = (th["sky_top"] as Color).lerp(th["sky_hor"], i / 11.0)
					draw_rect(Rect2(Vector2(pv.position.x, y0), Vector2(pv.size.x, pv.size.y / 12.0 + 1)), Color(c, e))
				var sun := pv.position + Vector2(pv.size.x * 0.72, pv.size.y * 0.42 + sin(t) * 3.0)
				draw_circle(sun, 30, Color(th["sun"], 0.25 * e))
				draw_circle(sun, 18, Color(th["sun"], e))
				if th.get("lamps", false):
					for i in 14:
						var sp := pv.position + Vector2(fmod(i * 97.0, pv.size.x), fmod(i * 41.0, pv.size.y * 0.5))
						draw_circle(sp, 1.5 + 0.8 * sin(t * 3.0 + i), Color(1, 1, 1, 0.8 * e))
				var hills := PackedVector2Array([pv.position + Vector2(0, pv.size.y)])
				for i in 9:
					hills.append(pv.position + Vector2(pv.size.x * i / 8.0, pv.size.y * (0.66 + 0.08 * sin(i * 1.7))))
				hills.append(pv.end)
				draw_colored_polygon(hills, Color((th["sky_top"] as Color).darkened(0.4), e))
				draw_line(pv.position + Vector2(0, pv.size.y * 0.92), pv.position + Vector2(pv.size.x, pv.size.y * 0.86), Color(0.2, 0.22, 0.26, e), 10.0)
			"sticker":
				sb.bg_color = Color(col.darkened(0.6), 0.8 * e)
				draw_style_box(sb, pv)
				var tex: Texture2D = Look.sticker_texture(item["ref"])
				var s := minf(pv.size.x, pv.size.y) * 0.72
				var rot := sin(t * 1.5) * 0.15
				draw_set_transform(pv.get_center(), rot, Vector2.ONE)
				draw_texture_rect(tex, Rect2(Vector2(-s, -s) * 0.5, Vector2(s, s)), false, Color(col, e))
				draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			"boost":
				# fulmine che pulsa su fondo scuro
				sb.bg_color = Color(0.03, 0.04, 0.06, 0.8 * e)
				draw_style_box(sb, pv)
				var bc := pv.get_center()
				var bs := pv.size.y * (0.32 + 0.03 * sin(t * 4.0))
				Icons.draw_icon(self, "bolt", bc, bs, Color(col, e))
				Icons.draw_icon(self, "clock", bc + Vector2(bs * 1.3, bs * 0.5), bs * 0.4, Color(1, 1, 1, 0.8 * e))
			_:
				# vernice: sfera lucida con il riflesso che gira
				sb.bg_color = Color(0.03, 0.04, 0.06, 0.8 * e)
				draw_style_box(sb, pv)
				var c := pv.get_center()
				var rad := pv.size.y * 0.4
				var base := col.darkened(0.35)
				for i in 10:
					draw_circle(c - Vector2(rad, rad) * 0.03 * i, rad * (1.0 - i * 0.07), Color(base.lerp(col.lightened(0.3), i / 9.0), e))
				var a := t * 0.8
				draw_circle(c + Vector2(cos(a), sin(a) * 0.5 - 0.5) * rad * 0.45, rad * 0.16, Color(1, 1, 1, 0.8 * e))
				if item["ref"] == "cromo":
					draw_arc(c, rad * 0.75, a, a + 1.2, 16, Color(1, 1, 1, 0.5 * e), 3.0, true)
				elif item["ref"] == "perla":
					draw_arc(c, rad * 0.8, -a, -a + 1.5, 16, Color(0.75, 0.6, 1.0, 0.6 * e), 5.0, true)


## Riga di una sfida o di un obiettivo: barra di avanzamento e pulsante per riscuotere.
class ChallengeRow extends Button:
	var ch := {}
	var weekly := false
	var delay := 0.0
	var t := 0.0
	var flash := 0.0

	func _init() -> void:
		flat = true
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(0, 62)

	func _process(delta: float) -> void:
		t += delta
		flash = maxf(0.0, flash - delta * 1.5)
		var st := Challenges.state(ch, weekly)
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if st[0] >= st[1] and not st[2] else Control.CURSOR_ARROW
		queue_redraw()

	func _draw() -> void:
		var k := clampf((t - delay) / 0.35, 0.0, 1.0)
		var e := 1.0 - pow(1.0 - k, 3.0)
		if e <= 0.0:
			return
		var st := Challenges.state(ch, weekly)
		var done: bool = st[0] >= st[1]
		var claimed: bool = st[2]
		var r := Rect2(Vector2(50.0 * (1.0 - e), 3), size - Vector2(0, 6))
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(1, 1, 1, 0.05 * e) if not done or claimed else Color(0.18, 0.62, 0.32, (0.25 + 0.1 * sin(t * 4.0)) * e)
		sb.set_corner_radius_all(14)
		sb.shadow_color = Color(1, 0.82, 0.25, 0.6 * flash)
		sb.shadow_size = int(20 * flash)
		draw_style_box(sb, r)
		var font := get_theme_default_font()
		var a := 0.45 if claimed else 1.0
		draw_string(font, r.position + Vector2(18, 26), ch["text"], HORIZONTAL_ALIGNMENT_LEFT, r.size.x * 0.5, 19, Color(1, 1, 1, a * e))
		# barra
		var br := Rect2(r.position + Vector2(18, 38), Vector2(r.size.x * 0.45, 10))
		draw_rect(br, Color(1, 1, 1, 0.1 * e))
		var f := float(st[0]) / float(st[1])
		draw_rect(Rect2(br.position, Vector2(br.size.x * f, br.size.y)), Color(Color("6ee07a") if done else Color("3aa0ff"), a * e))
		draw_string(font, Vector2(br.end.x + 10, br.end.y + 1), "%d/%d" % [st[0], st[1]], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1, 1, 1, 0.7 * a * e))
		# ricompensa
		var bx := Rect2(Vector2(r.end.x - 170, r.position.y + 12), Vector2(156, r.size.y - 24))
		var bb := StyleBoxFlat.new()
		bb.set_corner_radius_all(int(bx.size.y * 0.5))
		var txt := ""
		if claimed:
			bb.bg_color = Color(1, 1, 1, 0.06)
			txt = "RISCOSSO ✓"
		elif done:
			bb.bg_color = Color("f4b400")
			txt = "RISCUOTI %d" % int(ch["reward"])
		else:
			bb.bg_color = Color(0, 0, 0, 0.3)
			txt = "%d" % int(ch["reward"])
		bb.bg_color.a *= e
		draw_style_box(bb, bx)
		var w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		var tx := bx.get_center().x - w * 0.5 + (0.0 if claimed else 10.0)
		if not claimed:
			CoinBadge.draw_coin(self, Vector2(tx - 14, bx.get_center().y), 10)
		draw_string(font, Vector2(tx, bx.get_center().y + 6), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 16,
			Color("2a1d00") if done and not claimed else Color(1, 1, 1, 0.7 * e))
