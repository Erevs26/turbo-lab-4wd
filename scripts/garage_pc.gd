extends Control
## Il PC dell'officina: un negozio online dove si spendono i crediti.
## A sinistra le categorie (OFFICINA: migliorie, boost, arredi, skin e insegna, posti auto;
## RICAMBI: una per ogni categoria del catalogo dei pezzi), a destra i prodotti.

signal closed
signal changed(what: String)     # "world" ridisegna il garage, "hud" solo l'interfaccia

const GD = preload("res://scripts/garage_data.gd")
const Icons = preload("res://scripts/garage_icons.gd")
const BL = preload("res://scripts/build_logic.gd")
const Catalog = preload("res://scripts/catalog.gd")
const PartInfo = preload("res://scripts/part_info.gd")
const CoinBadge = preload("res://scripts/coin_badge.gd")
const Sfx = preload("res://scripts/sfx.gd")

const NAV := Color("131921")
const NAV2 := Color("232f3e")
const ACCENT := Color("ff9900")
const INK := Color("0f1111")
const MUTED := Color("565959")
const PRICE := Color("b12704")

const OFFICE := [["migliorie", "Migliorie", "building"], ["boost", "Boost", "bolt"], ["arredo", "Arredi", "sofa"],
	["skin", "Skin e insegna", "palette"], ["posti", "Posti auto", "parking"]]
const CAT_ICON := {"telaio": "telaio", "motore": "motore", "ingranaggi": "ingranaggi", "gomme": "gomme", "rullini": "rullini",
	"batteria": "batteria", "interruttore": "interruttore", "scheda": "scheda", "chip": "chip", "sensore": "sensore",
	"smorzatore": "smorzatore", "freno": "freno", "carrozzeria": "carrozzeria", "alettone": "alettone"}

var cat := "migliorie"
var cat_btns := {}
var close_btn: Button
var body: VBoxContainer
var scroll: ScrollContainer
var coins: Control
var search: LineEdit
var toast_l: Label
var toast_t := 0.0
var sfx: Sfx
var job_bar: ProgressBar
var job_lab: Label
var _t := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = Game.get_light_theme()
	sfx = Sfx.new()
	add_child(sfx)
	var veil := ColorRect.new()
	veil.color = Color(0, 0, 0, 0.55)
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(veil)
	# il monitor: cornice scura, dentro la pagina del negozio
	var bezel := PanelContainer.new()
	var bsb := StyleBoxFlat.new()
	bsb.bg_color = Color("1a1d22")
	bsb.set_corner_radius_all(22)
	bsb.set_content_margin_all(12)
	bsb.shadow_color = Color(0, 0, 0, 0.5)
	bsb.shadow_size = 24
	bezel.add_theme_stylebox_override("panel", bsb)
	bezel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bezel.offset_left = 36
	bezel.offset_right = -36
	bezel.offset_top = 22
	bezel.offset_bottom = -22
	add_child(bezel)
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 0)
	bezel.add_child(page)
	page.add_child(_header())
	var sub := _subnav()
	page.add_child(sub)
	var main := HBoxContainer.new()
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_theme_constant_override("separation", 0)
	page.add_child(main)
	main.add_child(_sidebar())
	var right := PanelContainer.new()
	var rsb := StyleBoxFlat.new()
	rsb.bg_color = Color("eaeded")
	rsb.corner_radius_bottom_right = 12
	right.add_theme_stylebox_override("panel", rsb)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.add_child(right)
	scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(scroll)
	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for sd in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + sd, 18)
	scroll.add_child(pad)
	body = VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 14)
	pad.add_child(body)
	toast_l = Label.new()
	toast_l.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	toast_l.position = Vector2(-320, -80)
	toast_l.size = Vector2(640, 40)
	toast_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_l.add_theme_font_size_override("font_size", 20)
	toast_l.add_theme_color_override("font_color", Color.WHITE)
	var tsb := StyleBoxFlat.new()
	tsb.bg_color = Color(0.07, 0.09, 0.12, 0.92)
	tsb.set_corner_radius_all(20)
	tsb.set_content_margin_all(8)
	toast_l.add_theme_stylebox_override("normal", tsb)
	toast_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_l.modulate.a = 0.0
	add_child(toast_l)
	show_cat(cat)
	# entra con un piccolo zoom
	bezel.pivot_offset = get_viewport_rect().size * 0.5
	bezel.scale = Vector2(0.94, 0.94)
	modulate.a = 0.0
	var tw := create_tween().set_parallel()
	tw.tween_property(self, "modulate:a", 1.0, 0.18)
	tw.tween_property(bezel, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _process(delta: float) -> void:
	_t += delta
	toast_t -= delta
	toast_l.modulate.a = clampf(toast_t * 2.0, 0.0, 1.0)
	if job_bar and is_instance_valid(job_bar):
		job_bar.value = GD.job_progress() * 100.0
		job_lab.text = "Pronto tra " + GD.fmt_time(GD.time_left())
		if GD.busy() and GD.time_left() <= 0:
			var done := GD.tick()
			if done != "":
				_toast("%s migliorato al livello %d!" % [GD.STATIONS[done]["name"], GD.lv(done)])
				sfx.play("ok")
				changed.emit("world")
				show_cat(cat)


func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed and ev.keycode == KEY_ESCAPE:
		_close()
		get_viewport().set_input_as_handled()


func _close() -> void:
	closed.emit()
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.14)
	tw.tween_callback(queue_free)


func _toast(msg: String) -> void:
	toast_l.text = "  " + msg + "  "
	toast_t = 2.6


# ================================================================ intestazione

func _header() -> Control:
	var bar := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = NAV
	sb.corner_radius_top_left = 12
	sb.corner_radius_top_right = 12
	sb.content_margin_left = 18
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	bar.add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	bar.add_child(h)
	var logo := Logo.new()
	logo.custom_minimum_size = Vector2(196, 48)
	h.add_child(logo)
	search = LineEdit.new()
	search.placeholder_text = "Cerca ricambi, arredi, skin…"
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search.custom_minimum_size = Vector2(0, 44)
	search.clear_button_enabled = true
	var ssb := StyleBoxFlat.new()
	ssb.bg_color = Color.WHITE
	ssb.set_corner_radius_all(8)
	ssb.border_color = ACCENT
	ssb.set_border_width_all(2)
	ssb.content_margin_left = 14
	search.add_theme_stylebox_override("normal", ssb)
	search.add_theme_stylebox_override("focus", ssb)
	search.add_theme_color_override("font_color", INK)
	search.text_changed.connect(func(t: String):
		if t.strip_edges().length() >= 2:
			_show_search(t.strip_edges())
		elif t.strip_edges() == "":
			show_cat(cat))
	h.add_child(search)
	coins = CoinBadge.new()
	coins.amount = Game.credits
	coins.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(coins)
	var x := Button.new()
	x.text = "✕"
	x.custom_minimum_size = Vector2(48, 44)
	x.tooltip_text = "Chiudi il PC"
	x.add_theme_font_size_override("font_size", 22)
	for st in ["normal", "hover", "pressed"]:
		var b := StyleBoxFlat.new()
		b.bg_color = Color(1, 1, 1, 0.08 if st == "normal" else 0.18)
		b.set_corner_radius_all(8)
		x.add_theme_stylebox_override(st, b)
	x.add_theme_color_override("font_color", Color.WHITE)
	x.add_theme_color_override("font_hover_color", Color.WHITE)
	x.pressed.connect(_close)
	h.add_child(x)
	close_btn = x
	return bar


func _subnav() -> Control:
	var bar := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = NAV2
	sb.content_margin_left = 18
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	bar.add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 22)
	bar.add_child(h)
	for t in ["Consegna immediata in officina", "Pagamento in crediti", "Reso gratuito? No, è un gioco :)"]:
		var l := Label.new()
		l.text = t
		l.add_theme_font_size_override("font_size", 14)
		l.add_theme_color_override("font_color", Color(1, 1, 1, 0.85))
		h.add_child(l)
	return bar


func _sidebar() -> Control:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color.WHITE
	sb.corner_radius_bottom_left = 12
	sb.border_color = Color("dddddd")
	sb.border_width_right = 1
	panel.add_theme_stylebox_override("panel", sb)
	panel.custom_minimum_size = Vector2(236, 0)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(sc)
	var m := MarginContainer.new()
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for sd in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + sd, 10)
	sc.add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	m.add_child(v)
	_side_title(v, "OFFICINA")
	for o in OFFICE:
		_side_btn(v, o[0], o[1], o[2])
	_side_title(v, "RICAMBI")
	for c in Catalog.CATEGORIES:
		_side_btn(v, c["id"], c["name"], CAT_ICON.get(c["id"], c["id"]))
	return panel


func _side_title(v: VBoxContainer, t: String) -> void:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", MUTED)
	v.add_child(l)


func _side_btn(v: VBoxContainer, id: String, name: String, icon: String) -> void:
	var b := SideButton.new()
	b.caption = name
	b.icon_kind = icon
	b.custom_minimum_size = Vector2(0, 40)
	b.pressed.connect(func():
		sfx.play("tap")
		search.text = ""
		show_cat(id))
	v.add_child(b)
	cat_btns[id] = b


# ================================================================ pagine

func show_cat(id: String) -> void:
	cat = id
	for k in cat_btns:
		(cat_btns[k] as SideButton).on = k == id
		(cat_btns[k] as SideButton).queue_redraw()
	coins.amount = Game.credits
	job_bar = null
	for c in body.get_children():
		c.queue_free()
	scroll.scroll_vertical = 0
	match id:
		"migliorie":
			_page_upgrades()
		"boost":
			_page_boost()
		"arredo":
			_page_decor()
		"skin":
			_page_skin()
		"posti":
			_page_slots()
		_:
			_page_parts(id)


func _title(t: String, sub := "") -> void:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", 28)
	l.add_theme_color_override("font_color", INK)
	body.add_child(l)
	if sub != "":
		var s := Label.new()
		s.text = sub
		s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		s.add_theme_font_size_override("font_size", 15)
		s.add_theme_color_override("font_color", MUTED)
		body.add_child(s)


func _grid() -> GridContainer:
	var g := GridContainer.new()
	g.columns = 3
	g.add_theme_constant_override("h_separation", 14)
	g.add_theme_constant_override("v_separation", 14)
	body.add_child(g)
	return g


func _card(icon: String, col: Color, title: String, sub: String, price: int, state: String, cb: Callable, note := "") -> PanelContainer:
	var c := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color.WHITE
	sb.set_corner_radius_all(10)
	sb.border_color = Color("e3e6e6")
	sb.set_border_width_all(1)
	sb.set_content_margin_all(12)
	c.add_theme_stylebox_override("panel", sb)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	c.add_child(v)
	var th := Thumb.new()
	th.kind = icon
	th.col = col
	th.custom_minimum_size = Vector2(0, 118)
	th.dim = state == "locked"
	v.add_child(th)
	var t := Label.new()
	t.text = title
	t.add_theme_font_size_override("font_size", 17)
	t.add_theme_color_override("font_color", Color("007185") if state != "locked" else MUTED)
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(t)
	var stars := Label.new()
	var r := 3 + (hash(title) % 3)
	stars.text = "★".repeat(r) + "☆".repeat(5 - r) + "  " + str(20 + absi(hash(title + "n")) % 480)
	stars.add_theme_font_size_override("font_size", 13)
	stars.add_theme_color_override("font_color", Color("de7921"))
	v.add_child(stars)
	if sub != "":
		var s := Label.new()
		s.text = sub
		s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		s.add_theme_font_size_override("font_size", 13)
		s.add_theme_color_override("font_color", MUTED)
		v.add_child(s)
	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(sp)
	if price > 0 and state in ["buy", "locked"]:
		var ph := HBoxContainer.new()
		ph.add_theme_constant_override("separation", 6)
		v.add_child(ph)
		var coin := MiniCoin.new()
		coin.custom_minimum_size = Vector2(22, 22)
		coin.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		ph.add_child(coin)
		var pl := Label.new()
		pl.text = _num(price)
		pl.add_theme_font_size_override("font_size", 22)
		pl.add_theme_color_override("font_color", PRICE if Game.credits >= price else MUTED)
		ph.add_child(pl)
	if note != "":
		var nl := Label.new()
		nl.text = note
		nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		nl.add_theme_font_size_override("font_size", 13)
		nl.add_theme_color_override("font_color", Color("007600") if state in ["owned", "using"] else Color("b12704"))
		v.add_child(nl)
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 40)
	b.add_theme_font_size_override("font_size", 15)
	match state:
		"buy":
			b.text = "Compra ora" if price > 0 else "Prendi gratis"
			_btn_style(b, Color("ffd814"), Color("f7ca00"), INK)
		"owned":
			b.text = "Acquistato ✓"
			_btn_style(b, Color("e7f4e4"), Color("d5ecd0"), Color("007600"))
		"use":
			b.text = "Usa questa"
			_btn_style(b, Color("ffa41c"), Color("fa8900"), INK)
		"using":
			b.text = "In uso ✓"
			_btn_style(b, Color("e7f4e4"), Color("d5ecd0"), Color("007600"))
		"locked":
			b.text = "Non disponibile"
			_btn_style(b, Color("f0f2f2"), Color("f0f2f2"), MUTED)
	b.pressed.connect(cb)
	v.add_child(b)
	return c


func _btn_style(b: Button, bg: Color, hover: Color, fg: Color) -> void:
	for st in ["normal", "hover", "pressed", "disabled"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = hover if st in ["hover", "pressed"] else bg
		sb.set_corner_radius_all(20)
		sb.border_color = bg.darkened(0.12)
		sb.set_border_width_all(1)
		b.add_theme_stylebox_override(st, sb)
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_disabled_color"]:
		b.add_theme_color_override(k, fg)


static func _num(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "." + s.right(3) + out
		s = s.left(s.length() - 3)
	return s + out


func _bought(msg: String, what := "hud") -> void:
	sfx.play("ok")
	_toast(msg)
	coins.amount = Game.credits
	changed.emit(what)
	show_cat(cat)


func _fail(why: String) -> void:
	sfx.play("bad")
	_toast(why)


# ---------------------------------------------------------------- migliorie

func _page_upgrades() -> void:
	_title("Migliorie dell'officina", "Ogni miglioria richiede crediti e un po' di tempo. Il Capannone decide fin dove arrivano le altre postazioni. Un cantiere alla volta: con i boost finisci prima.")
	if GD.busy():
		var j := GD.job()
		var box := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color("fff8e5")
		sb.border_color = Color("ffd814")
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(10)
		sb.set_content_margin_all(14)
		box.add_theme_stylebox_override("panel", sb)
		body.add_child(box)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 8)
		box.add_child(v)
		var t := Label.new()
		t.text = "Cantiere aperto: %s → livello %d (%s)" % [GD.STATIONS[j["id"]]["name"], j["to"], GD.LV_NAMES[int(j["to"])]]
		t.add_theme_font_size_override("font_size", 18)
		t.add_theme_color_override("font_color", INK)
		v.add_child(t)
		job_bar = ProgressBar.new()
		job_bar.custom_minimum_size = Vector2(0, 18)
		job_bar.show_percentage = false
		v.add_child(job_bar)
		job_lab = Label.new()
		job_lab.add_theme_color_override("font_color", MUTED)
		v.add_child(job_lab)
		var bh := HFlowContainer.new()
		bh.add_theme_constant_override("h_separation", 8)
		bh.add_theme_constant_override("v_separation", 8)
		v.add_child(bh)
		var any := false
		for bo in GD.BOOSTS:
			var n := GD.boosts(bo[0])
			if n <= 0:
				continue
			any = true
			var b := Button.new()
			b.text = "⚡ %s  ×%d" % [bo[1], n]
			b.custom_minimum_size = Vector2(0, 40)
			_btn_style(b, Color("ffa41c"), Color("fa8900"), INK)
			var sec: int = bo[0]
			b.pressed.connect(func():
				if GD.use_boost(sec):
					sfx.play("ok")
					_toast("Boost usato: −" + GD.fmt_time(sec))
					if GD.time_left() <= 0:
						GD.tick()
						_toast("Lavori finiti!")
						changed.emit("world")
					changed.emit("hud")
					show_cat("migliorie"))
			bh.add_child(b)
		if not any:
			var nb := Button.new()
			nb.text = "Nessun boost: prendine nella pagina Boost"
			nb.custom_minimum_size = Vector2(0, 40)
			_btn_style(nb, Color("f0f2f2"), Color("e3e6e6"), INK)
			nb.pressed.connect(func(): show_cat("boost"))
			bh.add_child(nb)
	for id in GD.ORDER:
		body.add_child(_upgrade_row(id))


func _upgrade_row(id: String) -> Control:
	var row := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color.WHITE
	sb.set_corner_radius_all(10)
	sb.border_color = Color("e3e6e6")
	sb.set_border_width_all(1)
	sb.set_content_margin_all(12)
	row.add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	row.add_child(h)
	var th := Thumb.new()
	th.kind = {"struttura": "building", "ponte": "lift", "banco": "bench", "gommista": "tire", "vernice": "spray"}[id]
	th.col = Color("37475a")
	th.custom_minimum_size = Vector2(110, 96)
	h.add_child(th)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 4)
	h.add_child(v)
	var l := GD.lv(id)
	var t := Label.new()
	t.text = "%s  ·  livello %d — %s" % [GD.STATIONS[id]["name"], l, GD.LV_NAMES[l]]
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	t.add_theme_font_size_override("font_size", 19)
	t.add_theme_color_override("font_color", INK)
	v.add_child(t)
	var pips := Pips.new()
	pips.level = l
	pips.custom_minimum_size = Vector2(0, 16)
	v.add_child(pips)
	var d := Label.new()
	d.text = GD.STATIONS[id]["desc"]
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.add_theme_font_size_override("font_size", 14)
	d.add_theme_color_override("font_color", MUTED)
	v.add_child(d)
	if id == "vernice" and not GD.paint_open():
		var lk := Label.new()
		lk.text = "🔒 La cabina si apre finendo il capitolo %d della Storia" % GD.PAINT_CHAPTER
		lk.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lk.add_theme_font_size_override("font_size", 14)
		lk.add_theme_color_override("font_color", PRICE)
		v.add_child(lk)
	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(230, 0)
	right.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_child(right)
	if l >= GD.MAX_LV:
		var m := Label.new()
		m.text = "Livello massimo ✓"
		m.add_theme_color_override("font_color", Color("007600"))
		m.add_theme_font_size_override("font_size", 17)
		right.add_child(m)
		return row
	var to := l + 1
	var info := HBoxContainer.new()
	info.add_theme_constant_override("separation", 6)
	right.add_child(info)
	var coin := MiniCoin.new()
	coin.custom_minimum_size = Vector2(22, 22)
	info.add_child(coin)
	var pl := Label.new()
	pl.text = _num(GD.UP_COST[to])
	pl.add_theme_font_size_override("font_size", 20)
	pl.add_theme_color_override("font_color", PRICE)
	info.add_child(pl)
	var tl := Label.new()
	tl.text = "   ⏱ " + GD.fmt_time(GD.UP_TIME[to])
	tl.add_theme_color_override("font_color", MUTED)
	info.add_child(tl)
	var why := GD.can_upgrade(id)
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 42)
	b.clip_text = true   # testi lunghi non allargano la finestra
	if GD.busy(id):
		b.text = "In costruzione…"
		_btn_style(b, Color("fff8e5"), Color("fff8e5"), INK)
	elif why == "" or why == "Crediti insufficienti":
		b.text = "Migliora a livello %d" % to
		_btn_style(b, Color("ffd814"), Color("f7ca00"), INK)
	else:
		b.text = why
		_btn_style(b, Color("f0f2f2"), Color("f0f2f2"), MUTED)
		b.add_theme_font_size_override("font_size", 14)
	b.pressed.connect(func():
		var w := GD.start_upgrade(id)
		if w != "":
			_fail(w)
			return
		_bought("Cantiere aperto: %s" % GD.STATIONS[id]["name"], "world"))
	right.add_child(b)
	return row


# ---------------------------------------------------------------- boost

func _page_boost() -> void:
	_title("Boost", "Accorciano il cantiere in corso. Per ora sono gratis: prendine quanti ne vuoi.")
	var g := _grid()
	for bo in GD.BOOSTS:
		var sec: int = bo[0]
		var n := GD.boosts(sec)
		var c := _card("bolt", Color("ff9900"), "Boost " + str(bo[1]), "Toglie %s al lavoro in corso" % bo[1], 0, "buy", func():
			GD.add_boost(sec)
			_bought("Boost %s aggiunto" % bo[1]), "Ne hai %d" % n if n > 0 else "")
		g.add_child(c)
	var go := Button.new()
	go.text = "Vai alle migliorie ►"
	go.custom_minimum_size = Vector2(0, 44)
	_btn_style(go, Color("ffa41c"), Color("fa8900"), INK)
	go.pressed.connect(func(): show_cat("migliorie"))
	body.add_child(go)


# ---------------------------------------------------------------- arredi

func _page_decor() -> void:
	_title("Arredi", "Oggetti per l'officina. Più alto è il livello del Capannone, più cose trovi.")
	var g := _grid()
	for d in GD.DECOR:
		var id: String = d["id"]
		var has := GD.has_decor(id)
		var need := int(d["lv"])
		var ok := GD.lv("struttura") >= need
		var state := "owned" if has else ("buy" if ok else "locked")
		var note := "Nella tua officina" if has else ("" if ok else "Serve il Capannone a livello %d" % need)
		g.add_child(_card("sofa" if id in ["divano"] else _decor_icon(id), Color(d["col"]), d["name"], d["desc"], int(d["price"]), state, func():
			if has:
				return
			var w := GD.buy_decor(id)
			if w != "":
				_fail(w)
				return
			_bought(str(d["name"]) + " arriva in officina!", "world"), note))


func _decor_icon(id: String) -> String:
	return {"pianta": "decor_plant", "caffe": "decor_coffee", "trofei": "decor_cup", "neon": "decor_neon", "arcade": "decor_arcade",
		"robot": "decor_robot", "ologramma": "decor_holo", "drone": "decor_drone"}.get(id, "sofa")


# ---------------------------------------------------------------- skin e insegna

func _page_skin() -> void:
	_title("Skin del garage", "Cambiano i colori di pareti e pavimento. Alcune si sbloccano con la Storia o con i traguardi, altre si comprano.")
	var g := _grid()
	for id in GD.SKIN_ORDER:
		var s: Dictionary = GD.SKINS[id]
		var own := GD.owns_skin(id)
		var lock := GD.skin_lock(id)
		var using: bool = Game.garage["skin"] == id
		var state := "using" if using else ("use" if own else ("locked" if lock != "" else "buy"))
		var note := ""
		if not own and lock != "":
			note = "🔒 " + lock
		elif not own and not s.has("price"):
			note = ""
		var sid: String = id
		var c := _card("skin:" + id, s["band"], s["name"], s["desc"], int(s.get("price", 0)), state, func():
			if using:
				return
			var w := GD.pick_skin(sid)
			if w != "":
				_fail(w)
				return
			_bought("Skin in uso: " + str(s["name"]), "world"), note)
		g.add_child(c)
	# insegna sul muro di fondo
	_title("Insegna sul muro", "Scrivi il nome della tua officina (vuota = nessuna insegna).")
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	body.add_child(h)
	var le := LineEdit.new()
	le.text = str(Game.garage["sign"])
	le.max_length = 26
	le.placeholder_text = "Es. Officina di " + (Game.player_name if Game.player_name != "" else "Volt")
	le.custom_minimum_size = Vector2(0, 44)
	le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(le)
	var ok := Button.new()
	ok.text = "Applica"
	ok.custom_minimum_size = Vector2(140, 44)
	_btn_style(ok, Color("ffd814"), Color("f7ca00"), INK)
	ok.pressed.connect(func():
		Game.garage["sign"] = le.text.strip_edges()
		Game.save_game()
		_bought("Insegna aggiornata" if le.text.strip_edges() != "" else "Insegna tolta", "world"))
	h.add_child(ok)
	le.text_submitted.connect(func(_t): ok.pressed.emit())


# ---------------------------------------------------------------- posti auto

func _page_slots() -> void:
	_title("Posti auto", "Ogni posto è una macchina in più nel garage.")
	var g := _grid()
	for i in Game.SLOT_COUNT:
		var open := GD.slot_open(i)
		var state := "owned" if open else "locked"
		var price := 0
		var note := "Già tuo" if open else GD.slot_lock_text(i)
		if i == 0:
			note = "Il posto di partenza"
		if i == 3 and not open:
			state = "buy"
			price = GD.SLOT4_PRICE
			note = ""
		var idx := i
		g.add_child(_card("parking", Color("1e88e5"), "Posto auto %d" % (i + 1), "", price, state, func():
			if idx != 3 or GD.slot_open(3):
				return
			var w := GD.buy_slot4()
			if w != "":
				_fail(w)
				return
			_bought("Posto auto 4 sbloccato!", "world"), note))


# ---------------------------------------------------------------- ricambi

func _page_parts(cat_id: String, filter := "") -> void:
	var name := cat_id
	for c in Catalog.CATEGORIES:
		if c["id"] == cat_id:
			name = c["name"]
	if filter == "":
		var st := "gommista" if cat_id == "gomme" else "banco"
		_title(name, "I pezzi migliori arrivano con il %s di livello più alto. Il primo di ogni categoria ce l'hai già." % GD.STATIONS[st]["name"])
	var g := _grid()
	var n := 0
	for p in BL.parts_in(cat_id):
		if filter != "" and not str(p["name"]).to_lower().contains(filter.to_lower()):
			continue
		n += 1
		var id: String = p["id"]
		var own := GD.owns_part(id)
		var rq := GD.part_req(id)
		var ok: bool = GD.lv(rq[0]) >= int(rq[1])
		var state := "owned" if own else ("buy" if ok else "locked")
		var note := "Nel tuo magazzino" if own else ("" if ok else "Serve %s a livello %d" % [GD.STATIONS[rq[0]]["name"], rq[1]])
		var col := Color(str(p.get("color", "607d8b")))
		if cat_id == "gomme":
			col = Color(str(p.get("rim", "e0e0e0")))
		var pic: String = ("part:" + id) if load("res://scripts/bench_ui.gd").part_tex(id) != null else CAT_ICON.get(cat_id, cat_id)
		g.add_child(_card(pic, col, p["name"], PartInfo.line(p), GD.part_price(id), state, func():
			if own:
				return
			var w := GD.buy_part(id)
			if w != "":
				_fail(w)
				return
			_bought(str(p["name"]) + " nel magazzino!"), note))
	if n == 0:
		body.remove_child(g)
		g.queue_free()


func _show_search(q: String) -> void:
	for k in cat_btns:
		(cat_btns[k] as SideButton).on = false
		(cat_btns[k] as SideButton).queue_redraw()
	for c in body.get_children():
		c.queue_free()
	job_bar = null
	_title("Risultati per \"%s\"" % q)
	for c in Catalog.CATEGORIES:
		_page_parts(c["id"], q)
	var g := _grid()
	for d in GD.DECOR:
		if str(d["name"]).to_lower().contains(q.to_lower()):
			var id: String = d["id"]
			var has := GD.has_decor(id)
			var ok := GD.lv("struttura") >= int(d["lv"])
			g.add_child(_card(_decor_icon(id), Color(d["col"]), d["name"], d["desc"], int(d["price"]), "owned" if has else ("buy" if ok else "locked"), func():
				var w := GD.buy_decor(id)
				if w != "":
					_fail(w)
					return
				_bought(str(d["name"]) + " arriva in officina!", "world")))


# ================================================================ disegni

class Logo extends Control:
	func _draw() -> void:
		var f := ThemeDB.fallback_font
		var y := size.y * 0.5 + 10
		draw_string(f, Vector2(0, y), "turbo", HORIZONTAL_ALIGNMENT_LEFT, -1, 30, Color.WHITE)
		var w := f.get_string_size("turbo", HORIZONTAL_ALIGNMENT_LEFT, -1, 30).x
		draw_string(f, Vector2(w + 2, y), "shop", HORIZONTAL_ALIGNMENT_LEFT, -1, 30, Color("ff9900"))
		var w2 := f.get_string_size("turboshop", HORIZONTAL_ALIGNMENT_LEFT, -1, 30).x
		# il sorriso sotto la scritta
		var pts := PackedVector2Array()
		for i in 13:
			var u := i / 12.0
			pts.append(Vector2(6 + u * (w2 - 10), y + 6 + sin(u * PI) * 6))
		draw_polyline(pts, Color("ff9900"), 3.0, true)
		draw_line(pts[12], pts[12] + Vector2(-7, -2), Color("ff9900"), 3.0)
		draw_line(pts[12], pts[12] + Vector2(-3, -7), Color("ff9900"), 3.0)


class MiniCoin extends Control:
	func _draw() -> void:
		CoinBadge.draw_coin(self, size * 0.5, minf(size.x, size.y) * 0.5)


class Pips extends Control:
	var level := 1

	func _draw() -> void:
		for i in 5:
			var r := Rect2(Vector2(i * 34, 2), Vector2(28, size.y - 4))
			var sb := StyleBoxFlat.new()
			sb.set_corner_radius_all(4)
			sb.bg_color = Color("ff9900") if i < level else Color("e3e6e6")
			draw_style_box(sb, r)


class SideButton extends Button:
	var caption := ""
	var icon_kind := ""
	var on := false

	func _init() -> void:
		flat = true
		focus_mode = Control.FOCUS_NONE
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _process(_d: float) -> void:
		if is_hovered():
			queue_redraw()

	func _draw() -> void:
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(8)
		sb.bg_color = Color("fff1db") if on else (Color("f3f3f3") if is_hovered() else Color(0, 0, 0, 0))
		draw_style_box(sb, Rect2(Vector2.ZERO, size))
		if on:
			draw_rect(Rect2(Vector2(0, 6), Vector2(4, size.y - 12)), Color("ff9900"))
		var col := Color("c45500") if on else Color("37475a")
		Icons.draw_icon(self, icon_kind, Vector2(24, size.y * 0.5), 11.0, col, Color.WHITE if not on else Color("fff1db"))
		draw_string(ThemeDB.fallback_font, Vector2(46, size.y * 0.5 + 6), caption, HORIZONTAL_ALIGNMENT_LEFT, size.x - 50, 16, Color("0f1111"))


## Foto del prodotto: fondo chiaro e disegno del pezzo.
class Thumb extends Control:
	var kind := ""
	var col := Color.WHITE
	var dim := false

	func _draw() -> void:
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(8)
		sb.bg_color = Color("f7f8f8")
		draw_style_box(sb, Rect2(Vector2.ZERO, size))
		var c := size * 0.5
		var s := minf(size.x, size.y) * 0.32
		if kind.begins_with("skin:"):
			_skin(kind.substr(5), c, s)
		elif kind.begins_with("decor_"):
			_decor(kind.substr(6), c, s)
		elif kind.begins_with("part:"):
			var tex: Texture2D = load("res://scripts/bench_ui.gd").part_tex(kind.substr(5))
			if tex:
				var side := minf(size.x, size.y) * 0.96
				draw_texture_rect(tex, Rect2(c - Vector2(side, side) * 0.5, Vector2(side, side)), false)
		else:
			Icons.draw_icon(self, kind, c, s, col, Color("f7f8f8"))
		if dim:
			draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, 0.55))
			Icons.draw_icon(self, "lock", Vector2(size.x - 22, 22), 12.0, Color("565959"), Color.WHITE)

	## Anteprima della skin: un angolo di garage con pareti, fascia e pavimento.
	func _skin(id: String, c: Vector2, s: float) -> void:
		var GD2 = load("res://scripts/garage_data.gd")
		var sk: Dictionary = GD2.SKINS[id]
		var r := Rect2(c - Vector2(s * 2.2, s * 1.4), Vector2(s * 4.4, s * 2.8))
		draw_rect(Rect2(r.position, Vector2(r.size.x, r.size.y * 0.55)), sk["wall"])
		draw_rect(Rect2(r.position + Vector2(0, r.size.y * 0.33), Vector2(r.size.x, r.size.y * 0.06)), sk["band"])
		draw_rect(Rect2(r.position + Vector2(0, r.size.y * 0.39), Vector2(r.size.x, r.size.y * 0.16)), sk["base"])
		var fl := Rect2(r.position + Vector2(0, r.size.y * 0.55), Vector2(r.size.x, r.size.y * 0.45))
		draw_rect(fl, sk["floor"])
		for i in 6:
			var x := fl.position.x + fl.size.x * i / 6.0
			draw_line(Vector2(x, fl.position.y), Vector2(x - 10, fl.end.y), (sk["floor2"] as Color), 2.0)
		if sk.get("checker", false):
			for i in 8:
				draw_rect(Rect2(fl.position + Vector2(i * fl.size.x / 8.0, fl.size.y * 0.7), Vector2(fl.size.x / 16.0, fl.size.y * 0.15)), Color.WHITE)
		Icons.draw_icon(self, "car", fl.get_center() + Vector2(0, -2), s * 0.6, Color("ff8a1f"), sk["floor"])

	func _decor(id: String, c: Vector2, s: float) -> void:
		match id:
			"plant":
				draw_rect(Rect2(c + Vector2(-0.4, 0.2) * s, Vector2(0.8, 0.75) * s), Color("c0653a"))
				for k in 6:
					var a := -PI * 0.5 + (k - 2.5) * 0.4
					draw_circle(c + Vector2(cos(a) * 0.55, sin(a) * 0.7 - 0.1) * s, s * 0.32, Color("43a047").darkened(k * 0.05))
			"coffee":
				Icons._rr(self, Rect2(c + Vector2(-0.7, -0.9) * s, Vector2(1.2, 1.8) * s), Color("2b2b2b"), s * 0.1)
				Icons._rr(self, Rect2(c + Vector2(0.2, -0.9) * s, Vector2(0.35, 1.8) * s), Color("c62828"), s * 0.05)
				draw_rect(Rect2(c + Vector2(-0.35, 0.4) * s, Vector2(0.4, 0.4) * s), Color.WHITE)
				for k in 3:
					draw_arc(c + Vector2(-0.15 + (k - 1) * 0.12, 0.15 - k * 0.12) * s, s * 0.08, 0, PI, 6, Color(0.6, 0.6, 0.6), 2.0)
			"cup":
				draw_colored_polygon(PackedVector2Array([c + Vector2(-0.6, -0.8) * s, c + Vector2(0.6, -0.8) * s, c + Vector2(0.3, 0.1) * s,
					c + Vector2(-0.3, 0.1) * s]), Color("f4c430"))
				draw_arc(c + Vector2(-0.6, -0.5) * s, s * 0.25, PI * 0.5, PI * 1.5, 10, Color("f4c430"), s * 0.1)
				draw_arc(c + Vector2(0.6, -0.5) * s, s * 0.25, -PI * 0.5, PI * 0.5, 10, Color("f4c430"), s * 0.1)
				draw_rect(Rect2(c + Vector2(-0.1, 0.1) * s, Vector2(0.2, 0.45) * s), Color("f4c430"))
				draw_rect(Rect2(c + Vector2(-0.45, 0.55) * s, Vector2(0.9, 0.3) * s), Color("5d4037"))
			"neon":
				Icons._rr(self, Rect2(c + Vector2(-1.3, -0.6) * s, Vector2(2.6, 1.2) * s), Color("ff3df0"), s * 0.2, false, s * 0.14)
				draw_string(ThemeDB.fallback_font, c + Vector2(-0.95, 0.22) * s, "NEON", HORIZONTAL_ALIGNMENT_LEFT, -1, int(s * 0.8), Color("ff3df0"))
			"arcade":
				Icons._rr(self, Rect2(c + Vector2(-0.6, -1.0) * s, Vector2(1.2, 2.0) * s), Color("4527a0"), s * 0.1)
				draw_rect(Rect2(c + Vector2(-0.42, -0.75) * s, Vector2(0.84, 0.6) * s), Color("40c4ff"))
				draw_circle(c + Vector2(-0.2, 0.3) * s, s * 0.1, Color("e53935"))
				draw_circle(c + Vector2(0.2, 0.3) * s, s * 0.1, Color("ffd23f"))
			"robot":
				draw_rect(Rect2(c + Vector2(-0.6, 0.7) * s, Vector2(1.2, 0.25) * s), Color("37474f"))
				draw_line(c + Vector2(0, 0.7) * s, c + Vector2(-0.3, -0.2) * s, Color("ff8a1f"), s * 0.25)
				draw_line(c + Vector2(-0.3, -0.2) * s, c + Vector2(0.6, -0.6) * s, Color("ff8a1f"), s * 0.2)
				draw_circle(c + Vector2(-0.3, -0.2) * s, s * 0.18, Color("37474f"))
				draw_circle(c + Vector2(0.65, -0.62) * s, s * 0.12, Color("00e5ff"))
			"holo":
				draw_rect(Rect2(c + Vector2(-0.8, 0.5) * s, Vector2(1.6, 0.4) * s), Color("263238"))
				draw_arc(c + Vector2(0, -0.1) * s, s * 0.6, 0, TAU, 32, Color("00e5ff"), s * 0.08)
				draw_arc(c + Vector2(0, -0.1) * s, s * 0.35, 0, TAU, 32, Color(0, 0.9, 1, 0.5), s * 0.05)
			"drone":
				draw_rect(Rect2(c + Vector2(-0.3, -0.15) * s, Vector2(0.6, 0.3) * s), Color("90a4ae"))
				for p in [Vector2(-0.8, -0.4), Vector2(0.8, -0.4), Vector2(-0.8, 0.4), Vector2(0.8, 0.4)]:
					draw_line(c, c + p * s, Color("607d8b"), s * 0.08)
					draw_arc(c + p * s, s * 0.3, 0, TAU, 20, Color("607d8b"), s * 0.06)
			_:
				Icons.draw_icon(self, "sofa", c, s, col, Color("f7f8f8"))
