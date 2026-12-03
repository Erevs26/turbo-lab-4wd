extends Control
## Officina: montaggio pezzo per pezzo, carrozzeria, analisi, prova sul rullo
## e Mastro Volt che spiega tutto con parole semplici (i cavi si collegano da soli).

const BL = preload("res://scripts/build_logic.gd")
const Catalog = preload("res://scripts/catalog.gd")
const PM = preload("res://scripts/part_models.gd")
const Guide = preload("res://scripts/guide.gd")
const AnalysisView = preload("res://scripts/analysis_view.gd")
const Bench = preload("res://scripts/bench_scene.gd")
const Mechanic = preload("res://scripts/mechanic.gd")
const Buddy = preload("res://scripts/mech_buddy.gd")
const Sfx = preload("res://scripts/sfx.gd")
const PartInfo = preload("res://scripts/part_info.gd")
const Tracks = preload("res://scripts/tracks.gd")
const Look = preload("res://scripts/look.gd")
const GD = preload("res://scripts/garage_data.gd")

const INK := Color("1f2d3d")
const MUTED := Color("6b7a8c")
const OK_COL := Color("1f9d4a")
const WARN_COL := Color("c26a00")
const BAD_COL := Color("d43c3c")

const TABS := [["montaggio", "Montaggio"], ["carrozzeria", "Carrozzeria"], ["analisi", "Analisi"]]
const BENCH_LEN := 10.0
const SCREW_CATS := ["motore", "ingranaggi", "batteria", "interruttore", "scheda", "chip", "sensore", "smorzatore", "freno"]

var build: Dictionary
var tab := "montaggio"
var cur_cat := "telaio"
var selected_part := ""
var selected_mount := ""
var body_view := 0  # 0 trasparente, 1 nascosta, 2 piena
var analysis_mode := "stats"
var last_step := -1
var t := 0.0
var mech_tips: Array = []
var tip_mounts: Array = []
var tip_level := "warn"
var tip_t := 0.0
var tip_cycle := 0
var show_tech := false
var undo_stack: Array = []
var event_hold := 0.0        # per quanto il fumetto tiene un messaggio importante
var compare_res := {}

# prova sul rullo
var bench_on := false
var bench_time := 0.0
var bench_v := 0.0
var bench_vt := 1.0
var bench_a := 1.0
var bench_fx := {}
var bench_state := {}
var bench_show := 0.0
var bench_rollers: Node3D
var bench_smoke: CPUParticles3D
var bench_msg := ""
var bench_msg_t := 0.0

# nodi
var tab_buttons := {}
var level_btn: Button
var track_btn: Button
var race_btn: Button
var undo_btn: Button
var bench_btn: Button
var left_box: VBoxContainer
var view3d: Control
var overlay: Control
var analysis: AnalysisView
var guide_text: RichTextLabel
var guide_buttons: HBoxContainer
var info_text: RichTextLabel
var info_buttons: HBoxContainer
var viewport: SubViewport
var camera: Camera3D
var car_root: Node3D
var bench_wall: Node
var body_btn: Button
var preview_box: SubViewportContainer
var preview_root: Node3D
var preview_cam: Camera3D
var preview_id := ""
var preview_dist := 1.0
var buddy: Buddy
var sfx: Sfx

# camera
var yaw := 0.8
var pitch := 0.4
var dist := 3.7
var _press := Vector2.ZERO
var _dragging := false


func _ready() -> void:
	theme = Game.get_light_theme()
	build = Game.build
	if not Game.tutorial_done:
		Game.level = "apprendista"
	sfx = Sfx.new()
	add_child(sfx)
	_build_ui()
	_build_world()
	analysis.setup(build)
	_set_tab("montaggio")
	_changed(false)
	# Avvio diretto su una scheda (usato dai test): -- --tab=analisi
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--tab="):
			_set_tab(a.substr(6))
		if a.begins_with("--analysis="):
			analysis_mode = a.substr(11)
			_set_tab("analisi")
		if a.begins_with("--select="):
			var sp := BL.part(a.substr(9))
			if not sp.is_empty():
				cur_cat = sp["cat"]
				_fill_left()
				_select_part(sp["id"])
		if a.begins_with("--yaw="):
			yaw = float(a.substr(6))
		if a == "--bench":
			_start_bench.call_deferred()


# ================================================================ interfaccia

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color("eef1f5")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 8)
	add_child(margin)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	margin.add_child(root)

	# barra superiore
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	root.add_child(top)
	var back := Button.new()
	back.text = "◄ Garage"
	back.custom_minimum_size = Vector2(0, 52)
	back.pressed.connect(func():
		Game.save_game()
		Game.go("res://scenes/garage.tscn"))
	top.add_child(back)
	var sp0 := Control.new()
	sp0.custom_minimum_size.x = 6
	top.add_child(sp0)
	for tb in TABS:
		var b := Button.new()
		b.text = tb[1]
		b.toggle_mode = true
		b.theme_type_variation = "CatButton"
		b.custom_minimum_size = Vector2(132, 52)
		b.pressed.connect(func():
			sfx.play("tap")
			_set_tab(tb[0]))
		top.add_child(b)
		tab_buttons[tb[0]] = b
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(sp)
	track_btn = Button.new()
	track_btn.theme_type_variation = "CatButton"
	track_btn.custom_minimum_size = Vector2(0, 52)
	track_btn.pressed.connect(_cycle_track)
	top.add_child(track_btn)
	level_btn = Button.new()
	level_btn.theme_type_variation = "CatButton"
	level_btn.custom_minimum_size = Vector2(0, 52)
	level_btn.pressed.connect(_cycle_level)
	top.add_child(level_btn)
	race_btn = Button.new()
	race_btn.text = "IN GARA ►"
	race_btn.custom_minimum_size = Vector2(150, 52)
	race_btn.pressed.connect(_go_race)
	top.add_child(race_btn)

	var main := HBoxContainer.new()
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_theme_constant_override("separation", 8)
	root.add_child(main)

	# sinistra: vassoio dei pezzi
	var lp := PanelContainer.new()
	lp.custom_minimum_size.x = 320
	main.add_child(lp)
	var lscroll := ScrollContainer.new()
	lscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lp.add_child(lscroll)
	left_box = VBoxContainer.new()
	left_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_box.add_theme_constant_override("separation", 6)
	lscroll.add_child(left_box)

	# centro: la macchina in 3D, Mastro Volt e la prova sul rullo
	var center := Control.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.clip_contents = true
	main.add_child(center)
	view3d = Control.new()
	view3d.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.add_child(view3d)
	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.set_anchors_preset(Control.PRESET_FULL_RECT)
	svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	view3d.add_child(svc)
	viewport = SubViewport.new()
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_4X
	svc.add_child(viewport)
	overlay = Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.draw.connect(_draw_overlay)
	overlay.gui_input.connect(_overlay_input)
	view3d.add_child(overlay)
	var vbtns := HBoxContainer.new()
	vbtns.position = Vector2(8, 8)
	vbtns.add_theme_constant_override("separation", 6)
	view3d.add_child(vbtns)
	body_btn = _small_btn(vbtns, "Carrozzeria: trasparente", func():
		body_view = (body_view + 1) % 3
		_rebuild_car())
	_small_btn(vbtns, "  +  ", func(): dist = clampf(dist - 0.4, 1.6, 6.0))
	_small_btn(vbtns, "  −  ", func(): dist = clampf(dist + 0.4, 1.6, 6.0))
	undo_btn = _small_btn(vbtns, "↶ Annulla", _undo)
	bench_btn = Button.new()
	bench_btn.text = "► PROVA SUL RULLO"
	bench_btn.add_theme_font_size_override("font_size", 18)
	bench_btn.anchor_left = 1.0
	bench_btn.anchor_right = 1.0
	bench_btn.anchor_top = 1.0
	bench_btn.anchor_bottom = 1.0
	bench_btn.offset_left = -236
	bench_btn.offset_right = -8
	bench_btn.offset_top = -64
	bench_btn.offset_bottom = -10
	bench_btn.pressed.connect(func():
		if bench_on:
			_end_bench(true)
		else:
			_start_bench())
	view3d.add_child(bench_btn)
	buddy = Buddy.new()
	buddy.anchor_top = 1.0
	buddy.anchor_bottom = 1.0
	buddy.offset_left = 0
	buddy.offset_right = 400
	buddy.offset_top = -250
	buddy.offset_bottom = -4
	buddy.char_h = 190
	buddy.bubble_w = 250
	view3d.add_child(buddy)
	analysis = AnalysisView.new()
	analysis.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.add_child(analysis)

	# destra: consigli e scheda del pezzo
	var right := VBoxContainer.new()
	right.custom_minimum_size.x = 300
	right.add_theme_constant_override("separation", 8)
	main.add_child(right)
	var gp := PanelContainer.new()
	gp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(gp)
	var gv := VBoxContainer.new()
	gp.add_child(gv)
	_label(gv, "CONSIGLI DI MASTRO VOLT", 15, Color("2a6fb0")).autowrap_mode = TextServer.AUTOWRAP_OFF
	guide_text = _rich(gv)
	guide_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	guide_text.meta_clicked.connect(_on_tip_clicked)
	guide_buttons = HBoxContainer.new()
	gv.add_child(guide_buttons)
	var ip := PanelContainer.new()
	ip.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(ip)
	var iv := VBoxContainer.new()
	ip.add_child(iv)
	_build_preview(iv)
	info_text = _rich(iv)
	info_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	info_text.meta_clicked.connect(_on_info_meta)
	info_buttons = HBoxContainer.new()
	iv.add_child(info_buttons)


func _rich(parent: Control) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.scroll_active = true
	r.add_theme_font_size_override("normal_font_size", 16)
	r.add_theme_font_size_override("bold_font_size", 18)
	r.add_theme_font_size_override("italics_font_size", 15)
	parent.add_child(r)
	return r


func _small_btn(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.theme_type_variation = "CatButton"
	b.custom_minimum_size = Vector2(52, 48)
	b.add_theme_font_size_override("font_size", 17)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _label(parent: Control, text: String, fs := 16, col := INK) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", col)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(l)
	return l


func _clear(c: Control) -> void:
	for ch in c.get_children():
		ch.queue_free()


func _set_tab(p_tab: String) -> void:
	if bench_on:
		_end_bench(true)
	tab = p_tab
	for k in tab_buttons:
		tab_buttons[k].button_pressed = (k == tab)
	view3d.visible = tab == "montaggio" or tab == "carrozzeria"
	analysis.visible = tab == "analisi"
	if tab == "carrozzeria":
		selected_part = ""
	_rebuild_car()
	_fill_left()
	_update_guide()


# ---------------------------------------------------------------- pannello sinistro

func _fill_left() -> void:
	_clear(left_box)
	match tab:
		"montaggio":
			_fill_parts()
		"carrozzeria":
			_fill_body()
		"analisi":
			_fill_analysis()


func _fill_parts() -> void:
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 5)
	grid.add_theme_constant_override("v_separation", 5)
	left_box.add_child(grid)
	var has_ch := not BL.chassis(build).is_empty()
	for c in Catalog.CATEGORIES:
		if c["id"] == "carrozzeria" or c["id"] == "alettone":
			continue
		var b := Button.new()
		b.text = {"Schede motore": "Schede", "Interruttori": "Interrutt."}.get(c["name"], c["name"])
		b.toggle_mode = true
		b.button_pressed = c["id"] == cur_cat
		b.theme_type_variation = "CatButton"
		b.add_theme_font_size_override("font_size", 14)
		b.custom_minimum_size = Vector2(97, 48)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.clip_text = true
		b.disabled = not has_ch and c["id"] != "telaio"
		b.pressed.connect(func():
			sfx.play("tap")
			cur_cat = c["id"]
			selected_part = ""
			_fill_left()
			_show_info())
		grid.add_child(b)
	_label(left_box, "① Tocca un pezzo   ② Tocca il cerchio verde sulla macchina", 14, Color("2a6fb0"))
	for p in BL.parts_in(cur_cat):
		left_box.add_child(_part_button(p))


func _part_button(p: Dictionary, cb := Callable()) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.button_pressed = p["id"] == selected_part
	b.theme_type_variation = "CatButton"
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.add_theme_font_size_override("font_size", 15)
	var n_mounted := 0
	for m in build["mounts"]:
		if build["mounts"][m] == p["id"]:
			n_mounted += 1
	var tag := ("   ✔ montato ×%d" % n_mounted) if n_mounted > 1 else ("   ✔ montato" if n_mounted == 1 else "")
	b.text = "%s%s\n%s" % [p["name"], tag, PartInfo.line(p)]
	b.custom_minimum_size.y = 72
	# i ricambi si comprano al PC del garage: quelli che non hai restano chiusi
	if not GD.owns_part(p["id"]) and n_mounted == 0:
		b.disabled = true
		b.text = "🔒 %s\n%s" % [p["name"], "Si compra al PC del garage"]
		b.tooltip_text = "Al PC del garage: %d crediti" % GD.part_price(p["id"])
		return b
	if cb.is_valid():
		b.pressed.connect(cb)
	else:
		b.pressed.connect(_select_part.bind(p["id"]))
	return b


func _fill_body() -> void:
	_label(left_box, "CARROZZERIA", 18)
	if BL.chassis(build).is_empty():
		_label(left_box, "Prima monta un telaio.", 16, WARN_COL)
		return
	for p in BL.parts_in("carrozzeria"):
		var b := _part_button(p, _mount_direct.bind("body", p["id"]))
		b.button_pressed = build["mounts"].get("body", "") == p["id"]
		left_box.add_child(b)
	_label(left_box, "ALETTONE", 18)
	for p in BL.parts_in("alettone"):
		var b := _part_button(p, _mount_direct.bind("wing", p["id"]))
		b.button_pressed = build["mounts"].get("wing", "") == p["id"]
		b.disabled = b.disabled or not build["mounts"].has("body")
		left_box.add_child(b)
	var nb := Button.new()
	nb.text = "Togli l'alettone"
	nb.theme_type_variation = "CatButton"
	nb.custom_minimum_size.y = 48
	nb.disabled = not build["mounts"].has("wing")
	nb.pressed.connect(func():
		_push_undo()
		BL.do_unmount(build, "wing")
		sfx.play("pop")
		_changed(true))
	left_box.add_child(nb)
	_label(left_box, "COLORE", 18)
	if not GD.paint_open():
		_label(left_box, "🔒 I colori si sbloccano con la cabina di verniciatura: finisci il capitolo %d della Storia." % GD.PAINT_CHAPTER, 14, MUTED)
		return
	var cg := GridContainer.new()
	cg.columns = 4
	left_box.add_child(cg)
	for col in Game.body_colors:
		var sw := Button.new()
		sw.custom_minimum_size = Vector2(64, 48)
		var sb := StyleBoxFlat.new()
		sb.bg_color = col
		sb.set_corner_radius_all(8)
		sb.border_color = INK if col == Game.body_color else Color(0, 0, 0, 0.08)
		sb.set_border_width_all(3)
		for st in ["normal", "hover", "pressed"]:
			sw.add_theme_stylebox_override(st, sb)
		sw.pressed.connect(func():
			_push_undo()
			Game.body_color = col
			Game.save_game()
			sfx.play("tap")
			_rebuild_car()
			_fill_left())
		cg.add_child(sw)


func _fill_analysis() -> void:
	_label(left_box, "ANALISI", 18)
	for pair in [["stats", "Pagella della macchina"], ["balance", "Pesi e baricentro"], ["motor", "Motori a confronto"]]:
		var b := Button.new()
		b.text = pair[1]
		b.toggle_mode = true
		b.theme_type_variation = "CatButton"
		b.button_pressed = analysis_mode == pair[0]
		b.custom_minimum_size.y = 52
		b.pressed.connect(func():
			sfx.play("tap")
			analysis_mode = pair[0]
			analysis.mode = pair[0]
			analysis.queue_redraw()
			_fill_left())
		left_box.add_child(b)
	analysis.mode = analysis_mode
	var hint := {
		"stats": "La ragnatela mostra in cosa è brava la macchina: più è grande, meglio è. Le linee tratteggiate sono le altre macchine del garage.",
		"balance": "Il mirino arancione è il baricentro: il punto dove si concentra il peso.",
		"motor": "Ogni linea è un motore: più è lunga verso destra, più gira veloce. Più parte in alto, più ha forza.",
	}
	_label(left_box, hint.get(analysis_mode, ""), 15, MUTED)


# ---------------------------------------------------------------- azioni

func _select_part(id: String) -> void:
	if bench_on:
		return
	sfx.play("tap")
	var p := BL.part(id)
	if p["cat"] == "telaio":
		if BL.chassis(build).is_empty() or build["mounts"]["chassis"] == id:
			if BL.chassis(build).is_empty():
				_push_undo()
				BL.do_mount(build, "chassis", id)
				_changed(true)
				_pop("chassis", p)
				_buddy_event("Ottimo telaio! Ora scegliamo il motore.", "happy")
			selected_part = ""
			_show_info()
			_fill_left()
			return
		selected_part = id
		_show_info()
		_fill_left()
		return
	if p["cat"] == "carrozzeria":
		_mount_direct("body", id)
		return
	if p["cat"] == "alettone":
		_mount_direct("wing", id)
		return
	selected_part = "" if selected_part == id else id
	selected_mount = ""
	compare_res = {}
	if selected_part != "":
		compare_res = Mechanic.compare(build, _hypo_build(selected_part), p)
		_buddy_compare()
	_show_info()
	_fill_left()
	overlay.queue_redraw()


## Copia della macchina con il pezzo montato dove andrebbe (per l'anteprima).
func _hypo_build(id: String) -> Dictionary:
	var p := BL.part(id)
	var hb := {"mounts": build["mounts"].duplicate(), "wires": []}
	var md := BL.mounts_def(build)
	var valid := []
	for m in md:
		if BL.can_mount(build, m, id) == "":
			valid.append(m)
	if valid.is_empty():
		return hb
	if p["cat"] == "gomme" or p["cat"] == "rullini" or p["cat"] == "smorzatore":
		for m in valid:
			BL.do_mount(hb, m, id)
		return hb
	var target: String = valid[0]
	for m in valid:
		if hb["mounts"].has(m):
			target = m
			break
	if not hb["mounts"].has(target):
		for m in valid:
			if str(m).contains("center"):
				target = m
	BL.do_mount(hb, target, id)
	return hb


func _buddy_compare() -> void:
	if compare_res.is_empty() or compare_res["say"] == "":
		return
	match Game.level:
		"ingegnere":
			return
		"tecnico":
			if not compare_res["new_bad"].is_empty():
				_buddy_event("Mmh… sei sicuro di questo pezzo? Guarda bene i numeri.", "think")
				sfx.play("bad")
			return
	var mood: String = compare_res["mood"]
	_buddy_event(compare_res["say"], mood)
	if mood == "bad" or mood == "warn":
		sfx.play("bad")


func _mount_direct(mount_id: String, id: String) -> void:
	var why := BL.can_mount(build, mount_id, id)
	if why != "":
		_toast(why)
		return
	_push_undo()
	BL.do_mount(build, mount_id, id)
	selected_part = ""
	_changed(true)
	_pop(mount_id, BL.part(id))
	_after_mount(BL.part(id))


func _try_mount(mount_id: String) -> void:
	var why := BL.can_mount(build, mount_id, selected_part)
	if why != "":
		_toast(why)
		return
	_push_undo()
	BL.do_mount(build, mount_id, selected_part)
	var p := BL.part(selected_part)
	# per gomme, rullini, smorzatori e sensori il pezzo resta selezionato: se ne montano tanti
	if p["cat"] != "gomme" and p["cat"] != "rullini" and p["cat"] != "smorzatore" and p["cat"] != "sensore":
		selected_part = ""
	_changed(true)
	_pop(mount_id, p)
	_after_mount(p)


func _after_mount(p: Dictionary) -> void:
	if Game.level == "ingegnere":
		return
	var tl := Mechanic.tips(build)
	var w := Mechanic.worst(tl)
	if w == "bad" and Game.level == "apprendista":
		_buddy_event(Mechanic.short(tl[0]), "bad")
		return
	var nice := ["Fatto!", "Perfetto!", "Ecco qua!", "Ben montato!"]
	var msg: String = nice[randi() % nice.size()] + " " + p["name"] + " al suo posto."
	if p["cat"] == "gomme" or p["cat"] == "rullini":
		var n := 0
		for m in build["mounts"]:
			if BL.part(build["mounts"][m]).get("cat", "") == p["cat"]:
				n += 1
		msg = ("%d su 4! Continua così." % n) if n < 4 else "Tutte e 4 montate. Bravo!"
	_buddy_event(msg, "happy")


func _unmount(mount_id: String) -> void:
	_push_undo()
	BL.do_unmount(build, mount_id)
	selected_mount = ""
	sfx.play("pop")
	_changed(true)


func _push_undo() -> void:
	undo_stack.append({"mounts": build["mounts"].duplicate(), "color": Game.body_color})
	if undo_stack.size() > 40:
		undo_stack.pop_front()


func _undo() -> void:
	if undo_stack.is_empty() or bench_on:
		return
	var snap: Dictionary = undo_stack.pop_back()
	build["mounts"] = snap["mounts"]
	BL.auto_wire(build)
	Game.body_color = snap["color"]
	selected_part = ""
	selected_mount = ""
	sfx.play("pop", 0.8)
	_changed(true)
	_buddy_event("Fatto: ho rimesso tutto com'era prima.", "ok")


## Il pezzo appena montato scende dall'alto, rimbalza e fa "clic" (più l'avvitatore per i pezzi con le viti).
func _pop(mount_id: String, p: Dictionary) -> void:
	await get_tree().process_frame
	var n := car_root.get_node_or_null(mount_id)
	if n == null:
		sfx.play("click")
		return
	var y0: float = n.position.y
	n.position.y = y0 + 0.55
	n.scale = Vector3.ONE * 1.15
	var tw := create_tween()
	tw.tween_property(n, "position:y", y0, 0.42).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(n, "scale", Vector3.ONE, 0.42)
	await get_tree().create_timer(0.16).timeout
	sfx.play("click")
	if SCREW_CATS.has(p.get("cat", "")):
		await get_tree().create_timer(0.18).timeout
		sfx.play("drill")


func _toast(msg: String) -> void:
	info_text.text = Game.it("[color=#c26a00][b]%s[/b][/color]" % msg)
	sfx.play("bad")
	_buddy_event(msg, "warn")


func _cycle_level() -> void:
	if not Game.tutorial_done:
		_toast("Prima finisci la macchina del manuale: poi potrai cambiare livello.")
		return
	var order := ["apprendista", "tecnico", "ingegnere"]
	Game.level = order[(order.find(Game.level) + 1) % 3]
	Game.save_game()
	sfx.play("tap")
	event_hold = 0.0
	_update_guide()
	_fill_left()


func _cycle_track() -> void:
	var order := ["random"]
	for tr in Tracks.TRACKS:
		order.append(tr["id"])
	Game.track_choice = order[(order.find(Game.track_choice) + 1) % order.size()]
	Game.save_game()
	sfx.play("tap")
	_update_guide()
	if Game.level != "ingegnere" and not BL.missing(build).is_empty():
		_buddy_event("Pista scelta: %s. Quando la macchina è finita ti dico se va bene per questa pista." % Tracks.track_name(Game.track_choice), "think")
	elif Game.level != "ingegnere":
		var tt := Mechanic.track_tips(BL.compute(build)["stats"], Game.track_choice)
		if not tt.is_empty():
			var bad: bool = tt[0]["level"] != "ok"
			_buddy_event(Mechanic.short(tt[0]), "warn" if bad else "happy")


func _go_race() -> void:
	var r := BL.ready_info(build)
	if r["ready"]:
		if Game.tut_step in ["build", "race"]:
			# tutorial: dritti alla pista di prova
			Game.tut_step = "race"
			Game.mode = "tutorial"
			Game.save_game()
			Game.go("res://scenes/race.tscn")
			return
		Game.save_game()
		Game.go("res://scenes/track_select.tscn")
		return
	var s := "La macchina non è ancora pronta. "
	if not r["missing"].is_empty():
		s += "Mancano: " + ", ".join(r["missing"]) + "."
	elif r["overweight"]:
		s += "È troppo pesante: %d grammi su %d." % [int(r["info"]["weight"]), int(Catalog.WEIGHT_LIMIT)]
	info_text.text = Game.it("[color=#d43c3c][b]%s[/b][/color]" % s)
	sfx.play("bad")
	_buddy_event(s, "warn")


## Da chiamare dopo ogni modifica della macchina.
func _changed(save: bool) -> void:
	if save:
		Game.save_game()
	compare_res = {}
	if selected_part != "" and BL.part(selected_part)["cat"] != "telaio":
		compare_res = Mechanic.compare(build, _hypo_build(selected_part), BL.part(selected_part))
	analysis.refresh()
	_rebuild_car()
	_fill_left()
	_update_guide()
	_show_info()


# ---------------------------------------------------------------- Mastro Volt e consigli

## Messaggio importante nel fumetto (resta qualche secondo prima dei messaggi normali).
func _buddy_event(text: String, mood: String) -> void:
	buddy.say(Game.it(text), mood)
	if mood == "happy":
		buddy.hop()
	event_hold = 5.0 + text.length() * 0.03


## Messaggio "di base" del fumetto, secondo il livello e il passo del manuale.
func _buddy_idle() -> void:
	if event_hold > 0.0 or bench_on:
		return
	var w := Mechanic.worst(mech_tips)
	match Game.level:
		"ingegnere":
			buddy.say("Io guardo e basta. Ne parliamo dopo la gara!", "ok")
			return
		"tecnico":
			if w != "ok":
				buddy.say(Game.it(Mechanic._hint(mech_tips[0])), "think")
			else:
				buddy.say("Tutto in ordine, capo. Quando vuoi, provala sul rullo!", "ok")
			return
	var cur := Guide.current_step(build, Game.bench_done, true, Game.skipped_steps)
	if w == "bad":
		buddy.say(Mechanic.short(mech_tips[0]), "bad")
	elif cur < Guide.STEPS.size():
		buddy.say(Guide.STEPS[cur]["say"], "point" if cur > 0 else "ok")
	elif w == "warn":
		buddy.say(Mechanic.short(mech_tips[0]), "warn")
	elif Game.tut_step == "race":
		buddy.say("Che macchina, {name}! Ora proviamola sulla pista di prova: premi IN GARA in alto a destra.".replace("{name}", Game.player_name), "happy")
	else:
		buddy.say("La macchina è pronta! Premi IN GARA in alto a destra.", "happy")


func _update_guide() -> void:
	_clear(guide_buttons)
	var lv: Dictionary = Game.LEVELS[Game.level]
	level_btn.text = "Livello: " + lv["name"]
	track_btn.text = "Pista: " + Tracks.track_name(Game.track_choice)
	undo_btn.disabled = undo_stack.is_empty()
	var ri := BL.ready_info(build)
	race_btn.disabled = false
	race_btn.text = "IN GARA ►" if ri["ready"] else "IN GARA ✖"
	bench_btn.visible = tab == "montaggio" or tab == "carrozzeria"
	var cur := Guide.current_step(build, Game.bench_done, true, Game.skipped_steps)
	var steps: Array = Guide.STEPS
	if cur >= steps.size() and not Game.tutorial_done:
		Game.tutorial_done = true
		Game.save_game()
	if cur >= steps.size() and Game.tut_step == "build" and BL.ready_info(build)["ready"]:
		Game.tut_step = "race"
		Game.save_game()
	var s := ""
	match Game.level:
		"apprendista":
			if cur >= steps.size():
				s = "[b]Manuale completato![/b]\nLa macchina è pronta. Premi IN GARA, oppure cambia livello in alto per costruire con meno aiuti."
			else:
				var st: Dictionary = steps[cur]
				s = "[color=#2a6fb0]MANUALE · passo %d di %d[/color]\n[b]%s[/b]\n%s" % [cur + 1, steps.size(), st["title"], st["why"]]
				if st["tab"] != tab:
					var gb := Button.new()
					gb.text = "Vai a %s ►" % st["tab"].capitalize()
					gb.custom_minimum_size.y = 46
					gb.pressed.connect(_set_tab.bind(st["tab"]))
					guide_buttons.add_child(gb)
				if st.get("optional", false):
					var kb := Button.new()
					kb.text = "Salta"
					kb.theme_type_variation = "CatButton"
					kb.custom_minimum_size.y = 46
					kb.pressed.connect(func():
						Game.skipped_steps.append(st["id"])
						Game.save_game()
						event_hold = 0.0
						_update_guide())
					guide_buttons.add_child(kb)
				if cur != last_step and tab == "montaggio" and st.has("cat") and st["cat"] != "carrozzeria" and cur_cat != st["cat"]:
					cur_cat = st["cat"]
					selected_part = ""
					_fill_left()
		"tecnico":
			s = "[color=#2a6fb0]CONTROLLI[/color]\n"
			for i in steps.size():
				var st: Dictionary = steps[i]
				var done := Guide.step_done(st, build, Game.bench_done, true)
				var opt: bool = st.get("optional", false)
				s += "%s %s%s\n" % ["[color=#1f9d4a]✔[/color]" if done else ("[color=#a0aab5]○[/color]" if opt else "[color=#d43c3c]✖[/color]"), st["title"], " (facoltativo)" if opt else ""]
		"ingegnere":
			s = "[color=#2a6fb0]INGEGNERE[/color]\nNessun aiuto. Costruisci e scopri sul rullo come va.\n"
			s += "Pezzi montati: %d" % (build["mounts"].size())
	last_step = cur
	# consigli di Mastro Volt (anche per la pista scelta)
	mech_tips = Mechanic.tips(build, Game.track_choice)
	if not mech_tips.is_empty():
		var tips_s := Mechanic.bbcode(mech_tips, Game.level)
		if Mechanic.worst(mech_tips) == "bad" and Game.level != "ingegnere":
			s = tips_s + ("\n" + s if s != "" else "")
		else:
			s += ("\n\n" if s != "" else "") + tips_s
	if not BL.chassis(build).is_empty():
		var wt := float(BL.compute(build)["weight"])
		s = "[color=%s][b]Peso della macchina: %d g su %d[/b][/color]
" % ["#d43c3c" if wt > Catalog.WEIGHT_LIMIT else "#2a6fb0", int(wt), int(Catalog.WEIGHT_LIMIT)] + s
	guide_text.text = Game.it(s)
	_buddy_idle()
	overlay.queue_redraw()


func _on_tip_clicked(meta) -> void:
	var s := str(meta)
	if not s.begins_with("tip_"):
		return
	var i := int(s.substr(4))
	if i < 0 or i >= mech_tips.size():
		return
	tip_mounts = mech_tips[i]["mounts"]
	tip_level = mech_tips[i]["level"]
	tip_t = 4.0
	sfx.play("tap")
	if tab != "montaggio":
		_set_tab("montaggio")
	_buddy_event("Guarda qui, dove lampeggia!", "point")


## Toccando Mastro Volt si scorrono i suoi consigli.
func _buddy_tapped() -> void:
	sfx.play("blip")
	if Game.level == "ingegnere":
		_buddy_event("Ehi, niente suggerimenti! Sei tu l'ingegnere.", "happy")
		return
	if mech_tips.is_empty():
		_buddy_event("Inizia scegliendo un telaio dal vassoio a sinistra!", "point")
		return
	tip_cycle = (tip_cycle + 1) % mech_tips.size()
	var tp: Dictionary = mech_tips[tip_cycle]
	var mood := "bad" if tp["level"] == "bad" else ("warn" if tp["level"] == "warn" else "happy")
	_buddy_event(Mechanic.short(tp) if Game.level == "apprendista" else Mechanic._hint(tp), mood)
	if not (tp["mounts"] as Array).is_empty() and tp["level"] != "ok":
		tip_mounts = tp["mounts"]
		tip_level = tp["level"]
		tip_t = 4.0


# ---------------------------------------------------------------- anteprima 3D del pezzo

func _build_preview(parent: Control) -> void:
	preview_box = SubViewportContainer.new()
	preview_box.stretch = true
	preview_box.custom_minimum_size = Vector2(0, 130)
	preview_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(preview_box)
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	preview_box.add_child(vp)
	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("f4f6f9")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.8, 0.88)
	env.ambient_light_energy = 0.8
	env_node.environment = env
	vp.add_child(env_node)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50, 30, 0)
	vp.add_child(light)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20, -150, 0)
	fill.light_energy = 0.4
	vp.add_child(fill)
	preview_cam = Camera3D.new()
	preview_cam.fov = 30
	vp.add_child(preview_cam)
	preview_root = Node3D.new()
	vp.add_child(preview_root)
	preview_box.visible = false


func _set_preview(id: String) -> void:
	preview_box.visible = id != ""
	if id == preview_id:
		return
	preview_id = id
	for c in preview_root.get_children():
		c.queue_free()
	if id == "":
		return
	var p := BL.part(id)
	var n := Node3D.new()
	preview_root.add_child(n)
	PM.preview_part(n, p, Game.body_color, Game.body_finish)
	# centra il pezzo e allontana la camera quanto basta per vederlo tutto
	var box := _node_aabb(n, Transform3D.IDENTITY)
	n.position = -box.get_center()
	var radius := maxf(box.size.length() * 0.5, 0.05)
	preview_dist = radius / tan(deg_to_rad(preview_cam.fov * 0.5)) * 0.8
	preview_root.rotation = Vector3.ZERO


func _node_aabb(node: Node3D, xf: Transform3D) -> AABB:
	var out := AABB()
	var first := true
	for c in node.get_children():
		if not c is Node3D:
			continue
		var cx: Transform3D = xf * (c as Node3D).transform
		var b := AABB()
		var ok := false
		if c is MeshInstance3D and c.mesh != null and c.name != "shaft":
			b = cx * c.mesh.get_aabb()
			ok = true
		var sub := _node_aabb(c, cx)
		if sub.size != Vector3.ZERO:
			b = b.merge(sub) if ok else sub
			ok = true
		if ok:
			out = b if first else out.merge(b)
			first = false
	return out


func _update_preview(delta: float) -> void:
	if not preview_box.visible:
		return
	preview_root.rotate_y(delta * 0.6)
	preview_cam.position = Vector3(0, preview_dist * 0.45, preview_dist * 0.9).normalized() * preview_dist
	preview_cam.look_at(Vector3.ZERO)


func _show_info() -> void:
	_clear(info_buttons)
	var s := ""
	var pid := selected_part
	if pid == "" and selected_mount != "":
		pid = build["mounts"].get(selected_mount, "")
	_set_preview(pid)
	if selected_part != "":
		var p := BL.part(selected_part)
		s = _spec_bbcode(p)
		if p["cat"] == "telaio" and not BL.chassis(build).is_empty() and build["mounts"]["chassis"] != selected_part:
			s += "\n[color=#c26a00]Cambiando telaio si smontano tutti i pezzi.[/color]"
			var b := Button.new()
			b.text = "Cambia telaio"
			b.custom_minimum_size.y = 48
			b.pressed.connect(func():
				_push_undo()
				BL.do_mount(build, "chassis", selected_part)
				selected_part = ""
				sfx.play("click")
				_changed(true))
			info_buttons.add_child(b)
		elif p["cat"] != "telaio":
			s = _compare_bbcode() + s
	elif selected_mount != "":
		var p := BL.mounted(build, selected_mount)
		var md := BL.mounts_def(build)
		var label: String = md[selected_mount]["label"] if md.has(selected_mount) else "Telaio"
		s = "[color=#2a6fb0]%s[/color]\n" % label + _spec_bbcode(p)
		if p.get("cat", "") == "carrozzeria":
			var fr := float(BL.body_fit(build).get("area_ratio", 1.0))
			if fr > 1.02:
				s += "\n[color=#c26a00]La carrozzeria si è gonfiata per coprire i pezzi sotto: frena l'aria del %d%% in più. Pezzi più bassi la fanno tornare snella.[/color]" % roundi((fr - 1.0) * 100.0)
		var b := Button.new()
		b.text = "Smonta"
		b.theme_type_variation = "DangerButton"
		b.custom_minimum_size = Vector2(140, 48)
		b.pressed.connect(_unmount.bind(selected_mount))
		info_buttons.add_child(b)
	else:
		var ch := BL.chassis(build)
		if ch.is_empty():
			s = "[b]Banco vuoto[/b]\nScegli un telaio dal vassoio a sinistra."
		else:
			var info := BL.compute(build)
			s = "[b]%s[/b]\nPeso: %d grammi (massimo %d)\n\nTocca un pezzo montato (pallino blu) per vederlo o smontarlo." % [ch["name"], int(info["weight"]), int(Catalog.WEIGHT_LIMIT)]
	info_text.text = Game.it(s)


## Cosa cambia montando il pezzo selezionato: frecce verdi e rosse.
func _compare_bbcode() -> String:
	if compare_res.is_empty():
		return "[color=#1f9d4a][b]Tocca un cerchio verde sulla macchina per montarlo.[/b][/color]\n\n"
	var s := "[color=#2a6fb0][b]SE LO MONTI:[/b][/color]\n"
	var any := false
	for d in compare_res["deltas"]:
		var dd: int = d[2] - d[1]
		if absi(dd) < 1:
			continue
		any = true
		var col := "#1f9d4a" if dd > 0 else "#d43c3c"
		s += "%s  %d → [color=%s][b]%d %s[/b][/color]\n" % [Game.STAT_NAMES[d[0]], d[1], col, d[2], "▲" if dd > 0 else "▼"]
	var w: Array = compare_res["weight"]
	var dw := roundi(w[1] - w[0])
	if dw != 0:
		s += "Peso  %+d grammi\n" % dw
	if not any and compare_res["deltas"].is_empty():
		s += "[color=#6b7a8c]Finisci la macchina per vedere come cambiano velocità, curve e batteria.[/color]\n"
	elif not any:
		s += "[color=#6b7a8c]Non cambia niente di importante.[/color]\n"
	if Game.level != "ingegnere":
		for nb in compare_res["new_bad"]:
			if Game.level == "apprendista":
				s += "[color=#d43c3c]⚠ %s[/color]\n" % nb["text"]
			else:
				s += "[color=#d43c3c]⚠ Qualcosa non va d'accordo…[/color]\n"
				break
		for fx in compare_res["fixed"]:
			s += "[color=#1f9d4a]✔ Risolve: %s[/color]\n" % Mechanic._first_sentence(fx["text"])
	return s + "[color=#1f9d4a]Tocca un cerchio verde sulla macchina per montarlo.[/color]\n\n"


func _spec_bbcode(p: Dictionary) -> String:
	var s := "[b]%s[/b]\n%s\n" % [p["name"], p["desc"]]
	var tg := PartInfo.tag(p)
	if tg != "":
		s += "[color=#2a6fb0]%s[/color]\n" % tg
	s += PartInfo.bbcode_ratings(p)
	s += "Peso: %d grammi\n" % int(p["weight"])
	if not show_tech and Game.level != "ingegnere":
		return s + "[url=tech][color=#6b7a8c][u]Dati tecnici ▸[/u][/color][/url]\n"
	s += "[url=tech][color=#6b7a8c][u]Dati tecnici ▾[/u][/color][/url]\n"
	var rows := []
	match p["cat"]:
		"telaio":
			for k in p["specs"]:
				rows.append([k, p["specs"][k]])
		"motore":
			rows = [["Giri a vuoto", "%d giri/min a %.1f V" % [int(float(p["kv"]) * float(p["vnom"])), float(p["vnom"])]],
				["Forza (coppia)", "%.2f mN·m a %.1f V" % [float(p["kt"]) * float(p["vnom"]), float(p["vnom"])]],
				["Corrente da fermo", "%.1f A" % (float(p["ka"]) * float(p["vnom"]))],
				["Volt", "%.1f V (max %.1f V)" % [float(p["vnom"]), float(p["vmax"])]]]
		"ingranaggi":
			rows = [["Rapporto", "%s:1" % str(p["ratio"])], ["Rendimento", "%d%%" % roundi(float(p["eff"]) * 100)]]
		"gomme":
			rows = [["Diametro", "%d mm" % int(p["dia"])], ["Larghezza", "%d mm" % int(p["wid"])], ["Aderenza", "%.2f" % float(p["mu"])]]
		"rullini":
			rows = [["Diametro", "%d mm" % roundi(float(p["size"]) * 200)], ["Curve", "+%d" % int(p["grip"])], ["Stabilità", "+%d" % int(p["stab"])]]
		"batteria":
			rows = [["Volt", "%.1f V" % float(p["volt"])], ["Capacità", "%d mAh" % int(p["mah"])], ["Corrente massima", "%d A" % int(p["imax"])]]
		"interruttore":
			rows = [["Corrente massima", "%d A" % int(p["imax"])]]
		"scheda":
			rows = [["Volt", "da %.1f a %.1f V" % [float(p["vmin"]), float(p["vmax"])]], ["Corrente", "%.1f A" % float(p["imax"])], ["Uscita 5 V", "sì" if p["reg5"] else "no"], ["Freno", "sì" if p["brake"] else "no"]]
		"chip":
			rows = [["Volt", "da %.1f a %.1f V" % [float(p["vmin"]), float(p["vmax"])]], ["Riflessi", str(p["react"])]]
		"sensore":
			rows = [["Volt", "da %.1f a %.1f V" % [float(p["vmin"]), float(p["vmax"])]]]
		"smorzatore":
			rows = [["Stabilità", "+%d" % int(p["stab"])]]
		"freno":
			rows = [["Forza frenante", "+%d%%" % roundi(float(p["power"]) * 100.0)]]
		"carrozzeria":
			rows = [["Resistenza all'aria", "%.2f" % float(p["cd"])], ["Carico", "%d" % int(p["df"])], ["Robustezza", "+%d" % int(p["rob"])]]
		"alettone":
			rows = [["Carico", "+%d" % int(p["df"])], ["Resistenza all'aria", "%+.2f" % float(p["cd"])]]
	for r in rows:
		s += "[color=#6b7a8c]%s:[/color] %s\n" % [r[0], r[1]]
	return s


func _on_info_meta(meta) -> void:
	if str(meta) == "tech":
		show_tech = not show_tech
		sfx.play("tap")
		_show_info()


# ================================================================ mondo 3D

func _build_world() -> void:
	var world := Node3D.new()
	viewport.add_child(world)
	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("33373e")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.8, 0.86, 0.95)
	env.ambient_light_energy = 0.5
	Look.polish_env(env, 0.25)
	Look.studio(env, 1.0)
	env_node.environment = env
	world.add_child(env_node)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, 35, 0)
	light.light_energy = 0.9
	light.light_color = Color("ffeedd")
	light.shadow_enabled = true
	light.shadow_blur = 2.0
	light.directional_shadow_max_distance = 14.0
	world.add_child(light)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-30, -140, 0)
	fill.light_energy = 0.35
	world.add_child(fill)
	# luce calda della lampada da banco
	var lamp := SpotLight3D.new()
	lamp.position = Vector3(1.4, 2.6, -1.9)
	lamp.light_color = Color("ffe2b8")
	lamp.light_energy = 5.0
	lamp.spot_range = 6.0
	lamp.spot_angle = 55.0
	world.add_child(lamp)
	lamp.look_at(Vector3(0.4, 0, -0.2), Vector3.UP)
	camera = Camera3D.new()
	camera.fov = 36
	world.add_child(camera)
	# banco da lavoro con tester, saldatore e componenti sparsi
	var bench := Node3D.new()
	world.add_child(bench)
	Bench.build(bench)
	car_root = Node3D.new()
	world.add_child(car_root)
	bench_rollers = Node3D.new()
	world.add_child(bench_rollers)
	_update_camera()


func _rebuild_car() -> void:
	if car_root == null or bench_on:
		return
	var show_body := true
	var alpha := 1.0
	if tab == "montaggio":
		show_body = body_view != 1
		alpha = 0.3 if body_view == 0 else 1.0
		body_btn.text = ["Carrozzeria: trasparente", "Carrozzeria: nascosta", "Carrozzeria: piena"][body_view]
	body_btn.visible = tab == "montaggio"
	PM.build_car(car_root, build, Game.body_color, show_body, alpha, Game.car_look() if alpha >= 1.0 else {})


func _update_camera() -> void:
	var target := Vector3(0, 0.12, 0)
	var dir := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
	camera.position = target + dir * dist
	# la parete del banco non deve coprire la vista da dietro
	if bench_wall == null and car_root:
		bench_wall = car_root.get_parent().find_child("wall", true, false)
	if bench_wall:
		(bench_wall as Node3D).visible = camera.position.z > -3.6
	camera.look_at(target)


func _process(delta: float) -> void:
	t += delta
	tip_t = maxf(0.0, tip_t - delta)
	bench_msg_t = maxf(0.0, bench_msg_t - delta)
	if event_hold > 0.0:
		event_hold -= delta
		if event_hold <= 0.0 and not buddy.is_talking():
			_buddy_idle()
	if bench_on:
		_bench_step(delta)
	elif bench_show > 0.0:
		bench_show -= delta
	_update_preview(delta)
	if view3d.visible:
		_update_camera()
		overlay.queue_redraw()


# ================================================================ prova sul rullo

func _start_bench() -> void:
	var miss := BL.missing(build)
	if not miss.is_empty():
		sfx.play("bad")
		_buddy_event("Prima finisci la macchina! Mancano: " + ", ".join(miss.slice(0, 3)) + ".", "warn")
		return
	if tab != "montaggio" and tab != "carrozzeria":
		_set_tab("montaggio")
	var info := BL.compute(build)
	bench_vt = maxf(float(info["v_top"]) * 3.6, 1.0)
	bench_a = maxf(float(info["accel"]) * 3.6, 0.5)
	bench_fx = info["effects"]
	var batt_end := clampf(float(info["stats"]["autonomy"]) / 100.0 * 0.85, 0.03, 0.9)
	batt_end -= float(bench_fx.get("sag", 0.0)) * 0.08
	bench_state = {"heat": 0.0, "cut": false, "motor_wear": 0.0, "esc_wear": 0.0, "glitch_t": 0.0,
		"glitch_cd": 2.5, "overheat": 0, "glitch": 0, "vmax": 0.0, "batt": 1.0,
		"batt_end": clampf(batt_end, 0.02, 0.9), "broken": "", "broken_t": 0.0}
	bench_on = true
	bench_time = 0.0
	bench_v = 0.0
	bench_show = 0.0
	selected_part = ""
	selected_mount = ""
	bench_btn.text = "■ FERMA LA PROVA"
	# la macchina sale sui rulli, con la carrozzeria piena
	PM.build_car(car_root, build, Game.body_color, true, 1.0, Game.car_look())
	car_root.position.y = 0.06
	_make_rollers()
	sfx.start_motor()
	sfx.play("click")
	_buddy_event("Si parte! Guardiamo velocità, calore e batteria.", "point")
	_fill_left()
	_show_info()


func _make_rollers() -> void:
	for c in bench_rollers.get_children():
		c.queue_free()
	var md := BL.mounts_def(build)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("6d7a88")
	mat.metallic = 0.7
	mat.roughness = 0.35
	var base_mat := StandardMaterial3D.new()
	base_mat.albedo_color = Color("2b3540")
	for wm in ["wheel_fl", "wheel_rl"]:
		if not md.has(wm):
			continue
		var z: float = md[wm]["pos"][2]
		var r := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.06
		cm.bottom_radius = 0.06
		cm.height = 1.1
		r.mesh = cm
		r.material_override = mat
		r.rotation.z = PI * 0.5
		r.position = Vector3(0, 0.0, z)
		r.name = "roll"
		bench_rollers.add_child(r)
		# righe sul rullo per vederlo girare
		for k in 4:
			var st := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.012, 1.11, 0.02)
			st.mesh = bm
			var sm := StandardMaterial3D.new()
			sm.albedo_color = Color("ffd23f")
			st.material_override = sm
			st.position = Vector3(cos(k * PI * 0.5) * 0.06, 0, sin(k * PI * 0.5) * 0.06)
			r.add_child(st)
		var base := MeshInstance3D.new()
		var bx := BoxMesh.new()
		bx.size = Vector3(1.2, 0.05, 0.2)
		base.mesh = bx
		base.material_override = base_mat
		base.position = Vector3(0, -0.06, z)
		bench_rollers.add_child(base)
	bench_smoke = CPUParticles3D.new()
	bench_smoke.amount = 40
	bench_smoke.lifetime = 1.6
	bench_smoke.emitting = false
	bench_smoke.direction = Vector3.UP
	bench_smoke.spread = 25.0
	bench_smoke.initial_velocity_min = 0.25
	bench_smoke.initial_velocity_max = 0.5
	bench_smoke.gravity = Vector3(0, 0.15, 0)
	bench_smoke.scale_amount_min = 0.6
	bench_smoke.scale_amount_max = 1.4
	var sm2 := SphereMesh.new()
	sm2.radius = 0.05
	sm2.height = 0.1
	var smat := StandardMaterial3D.new()
	smat.albedo_color = Color(0.35, 0.35, 0.38, 0.6)
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm2.material = smat
	bench_smoke.mesh = sm2
	bench_smoke.position = BL.world_pos(build, "motor") + Vector3(0, 0.12, 0)
	bench_rollers.add_child(bench_smoke)


func _bench_step(dt: float) -> void:
	bench_time += dt
	var bs := bench_state
	var load := clampf(bench_v / bench_vt, 0.0, 1.2)
	var pf := 1.0
	if bs["broken"] == "":
		# scheda che scalda e va in protezione
		var h: float = bench_fx.get("esc_heat", 0.0)
		if h > 1.0:
			if bs["cut"]:
				bs["heat"] -= dt * 0.25
				pf *= 0.55
				if bs["heat"] < 0.55:
					bs["cut"] = false
			else:
				bs["heat"] = clampf(bs["heat"] + dt * (load * (h - 1.0) * 0.7 - 0.04), 0.0, 1.0)
				if bs["heat"] >= 1.0:
					bs["cut"] = true
					bs["overheat"] += 1
					_bench_alert("SCHEDA ROVENTE! Va in protezione")
		else:
			bs["heat"] = lerpf(bs["heat"], load * h * 0.6, dt)
		# troppi volt: il pezzo si consuma (sul rullo il tempo va più veloce)
		var mb: float = bench_fx.get("motor_burn", 0.0)
		if mb > 0.0:
			bs["motor_wear"] += dt * mb * 0.24 * load
			if bs["motor_wear"] >= 1.0:
				_bench_break("motor_burned", "MOTORE BRUCIATO!")
		var eb: float = bench_fx.get("esc_burn", 0.0)
		if eb > 0.0:
			bs["esc_wear"] += dt * eb * 0.4 * load
			if bs["esc_wear"] >= 1.0:
				_bench_break("esc_burned", "SCHEDA BRUCIATA!")
		# chip alimentato male
		var g: float = bench_fx.get("chip_glitch", 0.0)
		if g > 0.0:
			if bs["glitch_t"] > 0.0:
				bs["glitch_t"] -= dt
				pf = 0.0
			else:
				bs["glitch_cd"] -= dt
				if bs["glitch_cd"] <= 0.0:
					bs["glitch_cd"] = randf_range(2.5, 4.0) / g
					bs["glitch_t"] = 0.45
					bs["glitch"] += 1
					_bench_alert("CHIP BLOCCATO!")
		var target := bench_vt * pf
		bench_v += (target - bench_v) * minf(1.0, dt * bench_a / bench_vt * 1.6)
		bs["batt"] = lerpf(1.0, bs["batt_end"], clampf(bench_time / BENCH_LEN, 0.0, 1.0))
	else:
		bench_v = maxf(0.0, bench_v - dt * bench_vt * 0.8)
		bs["broken_t"] += dt
	bs["vmax"] = maxf(bs["vmax"], bench_v)
	# ruote e rulli che girano
	var spin := bench_v * dt * 1.6
	for m in ["wheel_fl", "wheel_fr", "wheel_rl", "wheel_rr"]:
		var w := car_root.get_node_or_null(m)
		if w:
			w.rotate_object_local(Vector3.RIGHT, -spin)
	for r in bench_rollers.get_children():
		if r.name.begins_with("roll"):
			(r as Node3D).rotate_object_local(Vector3.UP, spin * 2.0)
	car_root.position.y = 0.06 + sin(t * 40.0) * 0.002 * load
	bench_smoke.emitting = bs["broken"] != "" or float(bs["motor_wear"]) > 0.6 or float(bs["esc_wear"]) > 0.6
	if float(bs["esc_wear"]) > 0.6 or bs["broken"] == "esc_burned":
		bench_smoke.position = BL.world_pos(build, BL.find_mount_of_type(build, "esc")) + Vector3(0, 0.1, 0)
	yaw += dt * 0.25
	sfx.motor_speed = clampf(bench_v / maxf(bench_vt, 1.0), 0.0, 1.0) * (0.5 + 0.5 * clampf(bench_vt / 30.0, 0.0, 1.0))
	sfx.motor_rough = 0.6 if bs["cut"] else (1.0 if bs["broken"] != "" else float(bs["motor_wear"]) * 0.5)
	if bench_time >= BENCH_LEN or float(bs["broken_t"]) > 2.5:
		_end_bench(false)


func _bench_alert(msg: String) -> void:
	bench_msg = msg
	bench_msg_t = 1.8
	sfx.play("bad")
	buddy.set_mood("warn")


func _bench_break(key: String, msg: String) -> void:
	bench_state["broken"] = key
	bench_state[key] = true
	bench_msg = msg
	bench_msg_t = 3.0
	sfx.play("burn")
	buddy.set_mood("bad")


func _end_bench(stopped: bool) -> void:
	if not bench_on:
		return
	bench_on = false
	sfx.stop_motor()
	bench_smoke.emitting = false
	for c in bench_rollers.get_children():
		c.queue_free()
	car_root.position.y = 0.0
	bench_btn.text = "► PROVA SUL RULLO"
	_rebuild_car()
	if stopped and bench_time < BENCH_LEN * 0.5 and bench_state["broken"] == "":
		_buddy_event("Prova fermata. Quando vuoi, la rifacciamo!", "ok")
		return
	bench_show = 8.0
	if not Game.bench_done:
		Game.bench_done = true
		Game.save_game()
	var cm := Mechanic.bench_comment(bench_state)
	if Game.level == "ingegnere":
		cm = ["Prova finita. Velocità massima: %d km orari. Il resto, scoprilo tu!" % roundi(float(bench_state["vmax"])), "ok"]
	sfx.play("cheer" if cm[1] == "happy" else "bad")
	_buddy_event(cm[0], cm[1])
	event_hold = 9.0
	_update_guide()
	_fill_left()


func _draw_bench_hud() -> void:
	if not bench_on and bench_show <= 0.0:
		return
	var bs := bench_state
	var font := ThemeDB.fallback_font
	var w := 228.0
	var r := Rect2(overlay.size.x - w - 8, 64, w, 236)
	var a := 1.0 if bench_on else clampf(bench_show, 0.0, 1.0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.1, 0.14, 0.2, 0.88 * a)
	sb.set_corner_radius_all(14)
	overlay.draw_style_box(sb, r)
	var x := r.position.x + 14
	var y := r.position.y + 28
	overlay.draw_string(font, Vector2(x, y), "PROVA SUL RULLO" if bench_on else "RISULTATO DELLA PROVA", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.6, 0.8, 1.0, a))
	# tachimetro
	var c := Vector2(r.position.x + w * 0.5, y + 70)
	var top := maxf(bench_vt * 1.2, 10.0)
	var shown_v := bench_v if bench_on else float(bs.get("vmax", 0.0))
	overlay.draw_arc(c, 52, PI * 0.8, PI * 2.2, 32, Color(1, 1, 1, 0.15 * a), 10.0)
	overlay.draw_arc(c, 52, PI * 0.8, PI * 0.8 + PI * 1.4 * clampf(shown_v / top, 0.0, 1.0), 32, Color(1.0, 0.55, 0.12, a), 10.0)
	overlay.draw_string(font, c + Vector2(-60, 10), "%d" % roundi(shown_v), HORIZONTAL_ALIGNMENT_CENTER, 120, 34, Color(1, 1, 1, a))
	overlay.draw_string(font, c + Vector2(-60, 32), "km/h" if bench_on else "km/h max", HORIZONTAL_ALIGNMENT_CENTER, 120, 13, Color(1, 1, 1, 0.7 * a))
	y = c.y + 62
	_hud_bar(Vector2(x, y), w - 28, "Batteria", float(bs.get("batt", 1.0)), Color("6ee07a"), a)
	var heat: float = bs.get("heat", 0.0)
	_hud_bar(Vector2(x, y + 34), w - 28, "Calore scheda", heat, Color("ffd23f") if heat < 0.7 else Color("ff5a3c"), a)
	var wear := maxf(float(bs.get("motor_wear", 0.0)), float(bs.get("esc_wear", 0.0)))
	if wear > 0.0:
		_hud_bar(Vector2(x, y + 68), w - 28, "Usura pezzi", wear, Color("ff5a3c"), a)
	if bench_msg_t > 0.0 and fmod(t, 0.5) < 0.35:
		var mr := Rect2(overlay.size.x * 0.5 - 170, 310, 340, 46)
		var mb := StyleBoxFlat.new()
		mb.bg_color = Color("d43c3c")
		mb.set_corner_radius_all(12)
		overlay.draw_style_box(mb, mr)
		overlay.draw_string(font, mr.position + Vector2(0, 31), bench_msg, HORIZONTAL_ALIGNMENT_CENTER, mr.size.x, 20, Color.WHITE)


func _hud_bar(p: Vector2, w: float, label: String, v: float, col: Color, a: float) -> void:
	var font := ThemeDB.fallback_font
	overlay.draw_string(font, p, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 1, 1, 0.8 * a))
	overlay.draw_rect(Rect2(p + Vector2(0, 6), Vector2(w, 10)), Color(1, 1, 1, 0.12 * a))
	overlay.draw_rect(Rect2(p + Vector2(0, 6), Vector2(w * clampf(v, 0.0, 1.0), 10)), Color(col, a))


# ---------------------------------------------------------------- agganci sulla vista 3D

func _mount_screen(mount_id: String) -> Vector2:
	var wp := BL.world_pos(build, mount_id)
	if mount_id == "body":
		wp.y += 0.25
	elif mount_id == "wing":
		# il segno sta dove l'alettone si vede davvero, sopra la coda
		var by := BL.deck_y(build) + PM.body_lift(build)
		var sy := PM.surface_y(str(build["mounts"].get("body", "")), 0.0, 0.62, true)
		wp.y = by + (sy if sy > 0.0 else 0.2) + 0.06
	if camera.is_position_behind(wp):
		return Vector2(-999, -999)
	return camera.unproject_position(wp)


func _visible_markers() -> Array:
	## [[aggancio, stato]] stato: "free" | "replace" | "mounted"
	var out := []
	if bench_on:
		return out
	var md := BL.mounts_def(build)
	if selected_part != "":
		var p := BL.part(selected_part)
		if p["cat"] == "telaio":
			return out
		for m in md:
			if BL.can_mount(build, m, selected_part) == "":
				out.append([m, "replace" if build["mounts"].has(m) else "free"])
	elif tab == "montaggio":
		for m in md:
			if build["mounts"].has(m):
				out.append([m, "mounted"])
	return out


func _draw_overlay() -> void:
	if not view3d.visible:
		return
	_draw_bench_hud()
	if BL.chassis(build).is_empty():
		return
	var font := ThemeDB.fallback_font
	var md := BL.mounts_def(build)
	var pulse := 0.5 + 0.5 * sin(t * 5.0)
	for mk in _visible_markers():
		var m: String = mk[0]
		var p := _mount_screen(m)
		if p.x < -900:
			continue
		match mk[1]:
			"free":
				overlay.draw_circle(p, 18 + pulse * 5, Color(0.1, 0.75, 0.3, 0.28))
				overlay.draw_arc(p, 18 + pulse * 5, 0, TAU, 24, Color(0.1, 0.65, 0.28), 3.5)
				_outlined(font, p + Vector2(-90, -28), md[m]["label"], 180, 15, Color("157a36"))
			"replace":
				overlay.draw_arc(p, 16, 0, TAU, 24, WARN_COL, 3.5)
				_outlined(font, p + Vector2(-90, -24), "Cambia", 180, 14, WARN_COL)
			"mounted":
				var sel := m == selected_mount
				overlay.draw_circle(p, 8 if not sel else 13, Color(0.16, 0.36, 0.62, 0.75) if not sel else Color("ff8a1f"))
				if sel:
					_outlined(font, p + Vector2(-90, -18), md[m]["label"], 180, 15, Color("c25e00"))
	# pezzi indicati dal meccanico ("Mostrami dove")
	if tip_t > 0.0 and not bench_on:
		var col := BAD_COL if tip_level == "bad" else (WARN_COL if tip_level == "warn" else OK_COL)
		for m in tip_mounts:
			if m == "" or not (md.has(m) or m == "chassis"):
				continue
			var q := _mount_screen(m)
			if q.x < -900:
				continue
			var r := 22.0 + pulse * 8.0
			overlay.draw_circle(q, r, Color(col, 0.18))
			overlay.draw_arc(q, r, 0, TAU, 32, col, 4.0)
			var lab: String = md[m]["label"] if md.has(m) else "Telaio"
			_outlined(font, q + Vector2(-90, -r - 8), lab, 180, 15, col)


func _outlined(font: Font, pos: Vector2, s: String, w: float, fs: int, col: Color) -> void:
	overlay.draw_string_outline(font, pos, s, HORIZONTAL_ALIGNMENT_CENTER, w, fs, 6, Color(1, 1, 1, 0.92))
	overlay.draw_string(font, pos, s, HORIZONTAL_ALIGNMENT_CENTER, w, fs, col)


func _overlay_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			dist = clampf(dist - 0.2, 1.6, 6.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			dist = clampf(dist + 0.2, 1.6, 6.0)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_press = event.position
				_dragging = false
			else:
				if not _dragging:
					_tap(event.position)
				_dragging = false
	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		if event.position.distance_to(_press) > 10.0:
			_dragging = true
		if _dragging:
			yaw -= event.relative.x * 0.01
			pitch = clampf(pitch + event.relative.y * 0.008, 0.12, 1.4)
	elif event is InputEventMagnifyGesture:
		dist = clampf(dist / event.factor, 1.6, 6.0)


func _tap(pos: Vector2) -> void:
	if buddy.char_rect().has_point(pos):
		_buddy_tapped()
		return
	var best := ""
	var bd := 34.0
	for mk in _visible_markers():
		var d := pos.distance_to(_mount_screen(mk[0]))
		if d < bd:
			bd = d
			best = mk[0]
	if best == "":
		if selected_mount != "":
			selected_mount = ""
			_show_info()
		return
	if selected_part != "":
		_try_mount(best)
	else:
		sfx.play("tap")
		selected_mount = best
		_show_info()
