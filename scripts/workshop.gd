extends Control
## Officina: montaggio pezzo per pezzo, cablaggio, carrozzeria e analisi.

const BL = preload("res://scripts/build_logic.gd")
const Catalog = preload("res://scripts/catalog.gd")
const PM = preload("res://scripts/part_models.gd")
const Guide = preload("res://scripts/guide.gd")
const WiringView = preload("res://scripts/wiring_view.gd")
const AnalysisView = preload("res://scripts/analysis_view.gd")

const GRID_SHADER := """
shader_type spatial;
uniform vec4 base_col : source_color = vec4(0.80, 0.84, 0.88, 1.0);
uniform vec4 line_col : source_color = vec4(0.68, 0.74, 0.81, 1.0);
void fragment() {
	vec2 uv = UV * 225.0;
	vec2 g = abs(fract(uv - 0.5) - 0.5) / fwidth(uv);
	float l = 1.0 - min(min(g.x, g.y), 1.0);
	ALBEDO = mix(base_col.rgb, line_col.rgb, l * 0.7);
	ROUGHNESS = 0.9;
}
"""

const INK := Color("1f2d3d")
const MUTED := Color("6b7a8c")
const OK_COL := Color("1f9d4a")
const WARN_COL := Color("c26a00")
const BAD_COL := Color("d43c3c")

const TABS := [["montaggio", "Montaggio"], ["cablaggio", "Cablaggio"], ["carrozzeria", "Carrozzeria"], ["analisi", "Analisi"]]

var build: Dictionary
var tab := "montaggio"
var cur_cat := "telaio"
var selected_part := ""
var selected_mount := ""
var verified := false
var verify_result := {}
var body_view := 0  # 0 trasparente, 1 nascosta, 2 piena
var analysis_mode := "balance"
var last_step := -1
var t := 0.0

# nodi
var tab_buttons := {}
var level_btn: Button
var race_btn: Button
var left_box: VBoxContainer
var view3d: Control
var overlay: Control
var wiring: WiringView
var analysis: AnalysisView
var guide_text: RichTextLabel
var guide_buttons: HBoxContainer
var info_text: RichTextLabel
var info_buttons: HBoxContainer
var viewport: SubViewport
var camera: Camera3D
var car_root: Node3D
var body_btn: Button
var preview_box: SubViewportContainer
var preview_root: Node3D
var preview_cam: Camera3D
var preview_id := ""
var preview_dist := 1.0

# camera
var yaw := 0.8
var pitch := 0.55
var dist := 3.4
var _press := Vector2.ZERO
var _dragging := false


func _ready() -> void:
	theme = Game.get_light_theme()
	build = Game.build
	if not Game.tutorial_done:
		Game.level = "apprendista"
	_build_ui()
	_build_world()
	wiring.setup(build)
	analysis.setup(build)
	_set_tab("montaggio")
	_changed(false)
	# Avvio diretto su una scheda (usato dai test): -- --tab=cablaggio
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
	back.text = "◄ Menu"
	back.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))
	top.add_child(back)
	var sp0 := Control.new()
	sp0.custom_minimum_size.x = 10
	top.add_child(sp0)
	for tb in TABS:
		var b := Button.new()
		b.text = tb[1]
		b.toggle_mode = true
		b.theme_type_variation = "CatButton"
		b.custom_minimum_size = Vector2(130, 44)
		b.pressed.connect(_set_tab.bind(tb[0]))
		top.add_child(b)
		tab_buttons[tb[0]] = b
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(sp)
	level_btn = Button.new()
	level_btn.theme_type_variation = "CatButton"
	level_btn.pressed.connect(_cycle_level)
	top.add_child(level_btn)
	race_btn = Button.new()
	race_btn.text = "IN GARA ►"
	race_btn.custom_minimum_size = Vector2(150, 44)
	race_btn.pressed.connect(_go_race)
	top.add_child(race_btn)

	var main := HBoxContainer.new()
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_theme_constant_override("separation", 8)
	root.add_child(main)

	# sinistra
	var lp := PanelContainer.new()
	lp.custom_minimum_size.x = 300
	main.add_child(lp)
	var lscroll := ScrollContainer.new()
	lscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lp.add_child(lscroll)
	left_box = VBoxContainer.new()
	left_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_box.add_theme_constant_override("separation", 6)
	lscroll.add_child(left_box)

	# centro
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
	view3d.add_child(vbtns)
	body_btn = _small_btn(vbtns, "Carrozzeria: trasparente", func():
		body_view = (body_view + 1) % 3
		_rebuild_car())
	_small_btn(vbtns, "＋", func(): dist = clampf(dist - 0.4, 1.6, 6.0))
	_small_btn(vbtns, "－", func(): dist = clampf(dist + 0.4, 1.6, 6.0))
	wiring = WiringView.new()
	wiring.set_anchors_preset(Control.PRESET_FULL_RECT)
	wiring.wires_changed.connect(func(): _changed(true))
	wiring.selection_changed.connect(func():
		if tab == "cablaggio":
			_fill_left())
	center.add_child(wiring)
	analysis = AnalysisView.new()
	analysis.set_anchors_preset(Control.PRESET_FULL_RECT)
	analysis.bench_finished.connect(_on_bench_finished)
	center.add_child(analysis)

	# destra
	var right := VBoxContainer.new()
	right.custom_minimum_size.x = 300
	right.add_theme_constant_override("separation", 8)
	main.add_child(right)
	var gp := PanelContainer.new()
	gp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(gp)
	var gv := VBoxContainer.new()
	gp.add_child(gv)
	guide_text = _rich(gv)
	guide_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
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
	info_buttons = HBoxContainer.new()
	iv.add_child(info_buttons)


func _rich(parent: Control) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.scroll_active = true
	r.add_theme_font_size_override("normal_font_size", 15)
	r.add_theme_font_size_override("bold_font_size", 17)
	parent.add_child(r)
	return r


func _small_btn(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.theme_type_variation = "CatButton"
	b.add_theme_font_size_override("font_size", 15)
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
	tab = p_tab
	for k in tab_buttons:
		tab_buttons[k].button_pressed = (k == tab)
	view3d.visible = tab == "montaggio" or tab == "carrozzeria"
	wiring.visible = tab == "cablaggio"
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
		"cablaggio":
			_fill_wiring()
		"carrozzeria":
			_fill_body()
		"analisi":
			_fill_analysis()


func _fill_parts() -> void:
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	left_box.add_child(grid)
	var has_ch := not BL.chassis(build).is_empty()
	for c in Catalog.CATEGORIES:
		var b := Button.new()
		b.text = c["name"]
		b.toggle_mode = true
		b.button_pressed = c["id"] == cur_cat
		b.theme_type_variation = "CatButton"
		b.add_theme_font_size_override("font_size", 13)
		b.custom_minimum_size = Vector2(90, 36)
		b.disabled = not has_ch and c["id"] != "telaio"
		b.pressed.connect(func():
			cur_cat = c["id"]
			selected_part = ""
			_fill_left()
			_show_info())
		grid.add_child(b)
	_label(left_box, "Tocca un pezzo, poi tocca un aggancio verde sulla macchina.", 13, MUTED)
	for p in BL.parts_in(cur_cat):
		left_box.add_child(_part_button(p))


func _part_button(p: Dictionary, cb := Callable()) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.button_pressed = p["id"] == selected_part
	b.theme_type_variation = "CatButton"
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.add_theme_font_size_override("font_size", 14)
	var n_mounted := 0
	for m in build["mounts"]:
		if build["mounts"][m] == p["id"]:
			n_mounted += 1
	var tag := ("   ✔ montato ×%d" % n_mounted) if n_mounted > 1 else ("   ✔ montato" if n_mounted == 1 else "")
	b.text = "%s%s\n%s · %d g" % [p["name"], tag, _short_spec(p), int(p["weight"])]
	b.custom_minimum_size.y = 58
	if cb.is_valid():
		b.pressed.connect(cb)
	else:
		b.pressed.connect(_select_part.bind(p["id"]))
	return b


func _short_spec(p: Dictionary) -> String:
	match p["cat"]:
		"telaio":
			return p["specs"]["Motore"] + ", passo " + p["specs"]["Passo"]
		"motore":
			return "%d giri/V · coppia %.2f · %.0f V" % [int(p["kv"]), float(p["kt"]), float(p["vnom"])]
		"ingranaggi":
			return "rapporto %s:1" % str(p["ratio"]).replace(".", ",")
		"gomme":
			return "Ø %d mm · aderenza %.2f" % [int(p["dia"]), float(p["mu"])]
		"rullini":
			return "Ø %d mm" % roundi(float(p["size"]) * 200)
		"batteria":
			return "%.1f V · %d mAh · %d A" % [float(p["volt"]), int(p["mah"]), int(p["imax"])]
		"interruttore":
			return "max %d A" % int(p["imax"])
		"scheda":
			return "%.0f–%.0f V · %.1f A%s" % [float(p["vmin"]), float(p["vmax"]), float(p["imax"]), " · 5V" if p["reg5"] else ""]
		"chip":
			return "%.1f–%.1f V · reattività %d" % [float(p["vmin"]), float(p["vmax"]), int(p["react"])]
		"sensore":
			return "%.0f–%.1f V" % [float(p["vmin"]), float(p["vmax"])]
		"smorzatore":
			return "stabilità +%d" % int(p["stab"])
		"carrozzeria":
			return "Cx %.2f · carico %d" % [float(p["cd"]), int(p["df"])]
		"alettone":
			return "carico +%d · resistenza %+.2f" % [int(p["df"]), float(p["cd"])]
	return ""


func _fill_wiring() -> void:
	_label(left_box, "CABLAGGIO", 18)
	_label(left_box, "Trascina da un morsetto all'altro per tirare un cavo. Per toglierlo, tocca il cavo e poi «Togli cavo», oppure usa la ✕ nell'elenco qui sotto.", 14, MUTED)
	for pair in [["Alimentazione +", Color("e53935")], ["Massa (GND, −)", Color("212121")], ["Motore", Color("1e88e5")], ["Segnali", Color("f2b705")], ["Interruttore", Color("ff8a1f")]]:
		var h := HBoxContainer.new()
		var cr := ColorRect.new()
		cr.color = pair[1]
		cr.custom_minimum_size = Vector2(26, 14)
		cr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(cr)
		var ll := _label(h, "  " + pair[0], 14)
		ll.autowrap_mode = TextServer.AUTOWRAP_OFF
		left_box.add_child(h)
	var vb := Button.new()
	vb.text = "VERIFICA CIRCUITO"
	vb.custom_minimum_size.y = 50
	vb.pressed.connect(_verify)
	left_box.add_child(vb)
	var wires: Array = build["wires"]
	if not wires.is_empty():
		_label(left_box, "CAVI COLLEGATI (%d)" % wires.size(), 14, MUTED)
	for i in wires.size():
		var w: Array = wires[i]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		var sw := ColorRect.new()
		sw.color = wiring.wire_color(w[0], w[1])
		sw.custom_minimum_size = Vector2(6, 0)
		row.add_child(sw)
		var wb := Button.new()
		wb.theme_type_variation = "CatButton"
		wb.toggle_mode = true
		wb.button_pressed = wiring.selected_wire == i
		wb.text = "%s\n→ %s" % [wiring.term_label(w[0]), wiring.term_label(w[1])]
		wb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		wb.custom_minimum_size.y = 48
		wb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		wb.add_theme_font_size_override("font_size", 13)
		wb.pressed.connect(func():
			wiring.selected_wire = i
			wiring.queue_redraw()
			_fill_left())
		row.add_child(wb)
		var xb := Button.new()
		xb.text = "✕"
		xb.tooltip_text = "Togli questo cavo"
		xb.custom_minimum_size = Vector2(40, 36)
		xb.theme_type_variation = "DangerButton"
		xb.pressed.connect(wiring.remove_wire.bind(i))
		row.add_child(xb)
		left_box.add_child(row)
	if wires.size() > 1:
		var cb := Button.new()
		cb.text = "Togli tutti i cavi"
		cb.theme_type_variation = "CatButton"
		cb.pressed.connect(func():
			build["wires"].clear()
			wiring.selected_wire = -1
			_changed(true))
		left_box.add_child(cb)
	if not verify_result.is_empty():
		var r := RichTextLabel.new()
		r.bbcode_enabled = true
		r.fit_content = true
		r.add_theme_font_size_override("normal_font_size", 14)
		r.text = _verify_bbcode()
		left_box.add_child(r)


func _verify_bbcode() -> String:
	var s := ""
	var errs: Array = verify_result["errors"]
	var warns: Array = verify_result["warnings"]
	if errs.is_empty():
		s += "[color=#1f9d4a][b]✔ Il circuito funziona![/b][/color]\n"
	if Game.level == "ingegnere" and not errs.is_empty():
		s += "[color=#d43c3c][b]✖ La macchina non parte.[/b] Il tester segnala %d problemi.[/color]\n" % errs.size()
		s += "[color=#d43c3c]%s[/color]\n" % errs[0]["text"]
		return s
	for e in errs:
		s += "[color=#d43c3c]✖ %s[/color]\n" % e["text"]
	for w in warns:
		s += "[color=#c26a00]⚠ %s[/color]\n" % w["text"]
	var sens: Array = verify_result.get("sensors", [])
	for m in sens:
		s += "[color=#1f9d4a]✔ %s attivo[/color]\n" % BL.mounted(build, m)["name"]
	return s


func _fill_body() -> void:
	_label(left_box, "CARROZZERIA", 18)
	if BL.chassis(build).is_empty():
		_label(left_box, "Prima monta un telaio.", 15, WARN_COL)
		return
	for p in BL.parts_in("carrozzeria"):
		var b := _part_button(p, _mount_direct.bind("body", p["id"]))
		b.button_pressed = build["mounts"].get("body", "") == p["id"]
		left_box.add_child(b)
	_label(left_box, "ALETTONE", 18)
	for p in BL.parts_in("alettone"):
		var b := _part_button(p, _mount_direct.bind("wing", p["id"]))
		b.button_pressed = build["mounts"].get("wing", "") == p["id"]
		b.disabled = not build["mounts"].has("body")
		left_box.add_child(b)
	var nb := Button.new()
	nb.text = "Togli l'alettone"
	nb.theme_type_variation = "CatButton"
	nb.pressed.connect(func():
		BL.do_unmount(build, "wing")
		_changed(true))
	left_box.add_child(nb)
	_label(left_box, "COLORE", 18)
	var cg := GridContainer.new()
	cg.columns = 4
	left_box.add_child(cg)
	for col in Game.body_colors:
		var sw := Button.new()
		sw.custom_minimum_size = Vector2(56, 40)
		var sb := StyleBoxFlat.new()
		sb.bg_color = col
		sb.set_corner_radius_all(8)
		sb.border_color = INK if col == Game.body_color else Color(0, 0, 0, 0.08)
		sb.set_border_width_all(3)
		for st in ["normal", "hover", "pressed"]:
			sw.add_theme_stylebox_override(st, sb)
		sw.pressed.connect(func():
			Game.body_color = col
			Game.save_game()
			_rebuild_car()
			_fill_left())
		cg.add_child(sw)


func _fill_analysis() -> void:
	_label(left_box, "ANALISI", 18)
	for pair in [["balance", "Baricentro e pesi"], ["motor", "Curve del motore"], ["bench", "Banco a rulli"], ["stats", "Statistiche"]]:
		var b := Button.new()
		b.text = pair[1]
		b.toggle_mode = true
		b.theme_type_variation = "CatButton"
		b.button_pressed = analysis_mode == pair[0]
		b.custom_minimum_size.y = 46
		b.pressed.connect(func():
			analysis_mode = pair[0]
			analysis.mode = pair[0]
			analysis.queue_redraw()
			_fill_left())
		left_box.add_child(b)
	analysis.mode = analysis_mode
	if analysis_mode == "bench":
		var sb := Button.new()
		sb.text = "AVVIA PROVA"
		sb.custom_minimum_size.y = 50
		sb.disabled = not BL.missing(build).is_empty()
		sb.pressed.connect(func(): analysis.start_bench())
		left_box.add_child(sb)
		if sb.disabled:
			_label(left_box, "Per il banco serve la macchina completa.", 14, WARN_COL)
	_label(left_box, "La pista di prova arriverà con la gara in 3D.", 13, MUTED)


# ---------------------------------------------------------------- azioni

func _select_part(id: String) -> void:
	var p := BL.part(id)
	if p["cat"] == "telaio":
		if BL.chassis(build).is_empty() or build["mounts"]["chassis"] == id:
			if BL.chassis(build).is_empty():
				BL.do_mount(build, "chassis", id)
				_changed(true)
				_pop("chassis")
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
	_show_info()
	_fill_left()
	overlay.queue_redraw()


func _mount_direct(mount_id: String, id: String) -> void:
	var why := BL.can_mount(build, mount_id, id)
	if why != "":
		_toast(why)
		return
	BL.do_mount(build, mount_id, id)
	selected_part = ""
	_changed(true)
	_pop(mount_id)


func _try_mount(mount_id: String) -> void:
	var why := BL.can_mount(build, mount_id, selected_part)
	if why != "":
		_toast(why)
		return
	BL.do_mount(build, mount_id, selected_part)
	var p := BL.part(selected_part)
	# per gomme e rullini il pezzo resta selezionato: si montano a quattro a quattro
	if p["cat"] != "gomme" and p["cat"] != "rullini" and p["cat"] != "smorzatore" and p["cat"] != "sensore":
		selected_part = ""
	_changed(true)
	_pop(mount_id)


func _unmount(mount_id: String) -> void:
	BL.do_unmount(build, mount_id)
	selected_mount = ""
	_changed(true)


func _pop(mount_id: String) -> void:
	await get_tree().process_frame
	var n := car_root.get_node_or_null(mount_id)
	if n:
		n.scale = Vector3.ONE * 1.3
		var tw := create_tween()
		tw.tween_property(n, "scale", Vector3.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _toast(msg: String) -> void:
	info_text.text = "[color=#c26a00][b]%s[/b][/color]" % msg


func _verify() -> void:
	if not BL.missing(build).is_empty():
		verify_result = {"errors": [{"text": "Prima monta tutti i pezzi: mancano " + ", ".join(BL.missing(build)) + ".", "mount": ""}], "warnings": [], "sensors": []}
	else:
		verify_result = BL.check_circuit(build)
	verified = verify_result["errors"].is_empty()
	wiring.smoke = verify_result.get("smoke", [])
	_fill_left()
	_update_guide()


func _on_bench_finished() -> void:
	if not Game.bench_done:
		Game.bench_done = true
		Game.save_game()
	_update_guide()


func _cycle_level() -> void:
	if not Game.tutorial_done:
		_toast("Completa prima la macchina del tutorial in modalità Apprendista: poi potrai scegliere il livello.")
		return
	var order := ["apprendista", "tecnico", "ingegnere"]
	Game.level = order[(order.find(Game.level) + 1) % 3]
	Game.save_game()
	_update_guide()
	_fill_left()


func _go_race() -> void:
	var r := BL.ready_info(build)
	if r["ready"]:
		get_tree().change_scene_to_file("res://scenes/race.tscn")
		return
	var s := "[b]La macchina non è pronta[/b]\n"
	if not r["missing"].is_empty():
		s += "Mancano: " + ", ".join(r["missing"]) + "\n"
	elif not r["circuit"]["errors"].is_empty():
		s += "Il circuito non funziona: vai al Cablaggio e premi Verifica.\n" if Game.level != "ingegnere" else "Non parte. Prova a capire perché al banco e con il tester.\n"
	if r["overweight"]:
		s += "È troppo pesante: %d g su %d g.\n" % [int(r["info"]["weight"]), int(Catalog.WEIGHT_LIMIT)]
	info_text.text = "[color=#d43c3c]%s[/color]" % s


## Da chiamare dopo ogni modifica della macchina.
func _changed(save: bool) -> void:
	verified = false
	verify_result = {}
	wiring.smoke = []
	if save:
		Game.save_game()
	wiring.setup(build)
	analysis.refresh()
	_rebuild_car()
	_fill_left()
	_update_guide()
	_show_info()


# ---------------------------------------------------------------- guida e informazioni

func _update_guide() -> void:
	_clear(guide_buttons)
	var lv: Dictionary = Game.LEVELS[Game.level]
	level_btn.text = "Livello: " + lv["name"]
	var ri := BL.ready_info(build)
	race_btn.disabled = false
	race_btn.text = "IN GARA ►" if ri["ready"] else "IN GARA ✖"
	var cur := Guide.current_step(build, Game.bench_done, verified, Game.skipped_steps)
	var steps: Array = Guide.STEPS
	if cur >= steps.size() and not Game.tutorial_done:
		Game.tutorial_done = true
		Game.save_game()
	var s := ""
	wiring.highlight = []
	match Game.level:
		"apprendista":
			if cur >= steps.size():
				s = "[b]Manuale completato![/b]\nLa macchina è pronta. Premi IN GARA, oppure cambia livello in alto per costruire con meno aiuti."
			else:
				var st: Dictionary = steps[cur]
				s = "[color=#2a6fb0]MANUALE · passo %d di %d[/color]\n[b]%s[/b]\n\n%s" % [cur + 1, steps.size(), st["title"], st["why"]]
				if st["tab"] != tab:
					var gb := Button.new()
					gb.text = "Vai a %s ►" % st["tab"].capitalize()
					gb.pressed.connect(_set_tab.bind(st["tab"]))
					guide_buttons.add_child(gb)
				if st.get("optional", false):
					var kb := Button.new()
					kb.text = "Salta"
					kb.theme_type_variation = "CatButton"
					kb.pressed.connect(func():
						Game.skipped_steps.append(st["id"])
						Game.save_game()
						_update_guide())
					guide_buttons.add_child(kb)
				if st["tab"] == "analisi" and tab == "analisi" and analysis_mode != "bench":
					analysis_mode = "bench"
					analysis.mode = "bench"
					_fill_left()
				for k in st.get("keys", []):
					wiring.highlight.append(Guide.resolve_key(build, k))
				if cur != last_step and tab == "montaggio" and st.has("cat") and st["cat"] != "carrozzeria" and cur_cat != st["cat"]:
					cur_cat = st["cat"]
					selected_part = ""
					_fill_left()
		"tecnico":
			s = "[color=#2a6fb0]CONTROLLI[/color]\n"
			for i in steps.size():
				var st: Dictionary = steps[i]
				var done := Guide.step_done(st, build, Game.bench_done, verified)
				var opt: bool = st.get("optional", false)
				s += "%s %s%s\n" % ["[color=#1f9d4a]✔[/color]" if done else ("[color=#a0aab5]○[/color]" if opt else "[color=#d43c3c]✖[/color]"), st["title"], " (facoltativo)" if opt else ""]
			var mb := Button.new()
			mb.text = "Manuale"
			mb.theme_type_variation = "CatButton"
			mb.pressed.connect(func():
				var c := Guide.current_step(build, Game.bench_done, verified, Game.skipped_steps)
				if c < steps.size():
					info_text.text = "[b]%s[/b]\n%s" % [steps[c]["title"], steps[c]["why"]])
			guide_buttons.add_child(mb)
		"ingegnere":
			s = "[color=#2a6fb0]INGEGNERE[/color]\nNessun aiuto. Costruisci, collega e scopri al banco o con «Verifica circuito» se funziona.\n\n"
			s += "Pezzi montati: %d" % (build["mounts"].size())
	last_step = cur
	guide_text.text = s
	overlay.queue_redraw()
	wiring.queue_redraw()


# ---------------------------------------------------------------- anteprima 3D del pezzo

func _build_preview(parent: Control) -> void:
	preview_box = SubViewportContainer.new()
	preview_box.stretch = true
	preview_box.custom_minimum_size = Vector2(0, 170)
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
	match p["cat"]:
		"telaio":
			PM.chassis_model(n, p, 0.0)
		"carrozzeria":
			PM.body_model(n, p, 1.5, Game.body_color)
		_:
			PM.part_model(n, p, 1.0, Game.body_color)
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
			s += "\n[color=#c26a00]Cambiare telaio smonta tutti i pezzi.[/color]"
			var b := Button.new()
			b.text = "Cambia telaio"
			b.pressed.connect(func():
				BL.do_mount(build, "chassis", selected_part)
				selected_part = ""
				_changed(true))
			info_buttons.add_child(b)
		elif p["cat"] != "telaio":
			s += "\n[color=#1f9d4a]Ora tocca un aggancio verde sulla macchina.[/color]"
	elif selected_mount != "":
		var p := BL.mounted(build, selected_mount)
		var md := BL.mounts_def(build)
		var label: String = md[selected_mount]["label"] if md.has(selected_mount) else "Telaio"
		s = "[color=#2a6fb0]%s[/color]\n" % label + _spec_bbcode(p)
		if p.get("cat", "") == "carrozzeria":
			var fr := float(BL.body_fit(build).get("area_ratio", 1.0))
			if fr > 1.02:
				s += "\n[color=#c26a00]La scocca si è alzata/allargata per coprire i pezzi sotto: sezione frontale +%d%%, quindi più resistenza all'aria. Pezzi più bassi o più stretti la fanno tornare snella.[/color]" % roundi((fr - 1.0) * 100.0)
		var b := Button.new()
		b.text = "Smonta"
		b.pressed.connect(_unmount.bind(selected_mount))
		info_buttons.add_child(b)
	else:
		var ch := BL.chassis(build)
		if ch.is_empty():
			s = "[b]Banco vuoto[/b]\nScegli un telaio dal vassoio a sinistra."
		else:
			var info := BL.compute(build)
			s = "[b]%s[/b]\nPeso: %d g / %d g\nTocca un pezzo montato per vederlo o smontarlo." % [ch["name"], int(info["weight"]), int(Catalog.WEIGHT_LIMIT)]
	info_text.text = s


func _spec_bbcode(p: Dictionary) -> String:
	var s := "[b]%s[/b]\n%s\n\n" % [p["name"], p["desc"]]
	var rows := []
	match p["cat"]:
		"telaio":
			for k in p["specs"]:
				rows.append([k, p["specs"][k]])
		"motore":
			rows = [["Giri a vuoto", "%d giri/min a %.1f V" % [int(float(p["kv"]) * float(p["vnom"])), float(p["vnom"])]],
				["Coppia di stallo", "%.2f mN·m a %.1f V" % [float(p["kt"]) * float(p["vnom"]), float(p["vnom"])]],
				["Corrente di stallo", "%.1f A" % (float(p["ka"]) * float(p["vnom"]))],
				["Tensione", "%.1f V (max %.1f V)" % [float(p["vnom"]), float(p["vmax"])]]]
		"ingranaggi":
			rows = [["Rapporto", "%s:1" % str(p["ratio"]).replace(".", ",")], ["Rendimento", "%d%%" % roundi(float(p["eff"]) * 100)]]
		"gomme":
			rows = [["Diametro", "%d mm" % int(p["dia"])], ["Larghezza", "%d mm" % int(p["wid"])], ["Aderenza", "%.2f" % float(p["mu"])]]
		"rullini":
			rows = [["Diametro", "%d mm" % roundi(float(p["size"]) * 200)], ["Tenuta in curva", "+%d" % int(p["grip"])], ["Stabilità", "+%d" % int(p["stab"])]]
		"batteria":
			rows = [["Tensione", "%.1f V" % float(p["volt"])], ["Capacità utile", "%d mAh" % int(p["mah"])], ["Corrente massima", "%d A" % int(p["imax"])]]
		"interruttore":
			rows = [["Corrente massima", "%d A" % int(p["imax"])]]
		"scheda":
			rows = [["Tensione", "%.1f–%.1f V" % [float(p["vmin"]), float(p["vmax"])]], ["Corrente", "%.1f A" % float(p["imax"])], ["Uscita 5 V", "sì" if p["reg5"] else "no"], ["Freno", "sì" if p["brake"] else "no"]]
		"chip":
			rows = [["Alimentazione", "%.1f–%.1f V" % [float(p["vmin"]), float(p["vmax"])]], ["Reattività", str(p["react"])]]
		"sensore":
			rows = [["Alimentazione", "%.1f–%.1f V" % [float(p["vmin"]), float(p["vmax"])]]]
			for k in p["bonus"]:
				rows.append([Game.STAT_NAMES[k], "+%d" % int(p["bonus"][k])])
		"smorzatore":
			rows = [["Stabilità", "+%d" % int(p["stab"])]]
		"carrozzeria":
			rows = [["Resistenza (Cx)", "%.2f" % float(p["cd"])], ["Carico", "%d" % int(p["df"])], ["Robustezza", "+%d" % int(p["rob"])]]
		"alettone":
			rows = [["Carico", "+%d" % int(p["df"])], ["Resistenza", "%+.2f" % float(p["cd"])]]
	rows.append(["Peso", "%d g" % int(p["weight"])])
	for r in rows:
		s += "[color=#6b7a8c]%s:[/color] %s\n" % [r[0], r[1]]
	var terms: Array = p.get("terms", [])
	if not terms.is_empty():
		var names := []
		for tt in terms:
			names.append(tt["name"])
		s += "[color=#6b7a8c]Morsetti:[/color] %s\n" % ", ".join(names)
	return s


# ================================================================ mondo 3D

func _build_world() -> void:
	var world := Node3D.new()
	viewport.add_child(world)
	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("e0e8f0")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.7, 0.75, 0.82)
	env.ambient_light_energy = 0.75
	env_node.environment = env
	world.add_child(env_node)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, 35, 0)
	light.light_energy = 1.0
	light.shadow_enabled = true
	world.add_child(light)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-30, -140, 0)
	fill.light_energy = 0.35
	world.add_child(fill)
	camera = Camera3D.new()
	camera.fov = 36
	world.add_child(camera)
	var mat_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(60, 60)
	mat_mesh.mesh = plane
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = GRID_SHADER
	sm.shader = sh
	mat_mesh.material_override = sm
	world.add_child(mat_mesh)
	car_root = Node3D.new()
	world.add_child(car_root)
	_update_camera()


func _rebuild_car() -> void:
	if car_root == null:
		return
	var show_body := true
	var alpha := 1.0
	if tab == "montaggio":
		show_body = body_view != 1
		alpha = 0.3 if body_view == 0 else 1.0
		body_btn.text = ["Carrozzeria: trasparente", "Carrozzeria: nascosta", "Carrozzeria: piena"][body_view]
	body_btn.visible = tab == "montaggio"
	PM.build_car(car_root, build, Game.body_color, show_body, alpha)


func _update_camera() -> void:
	var target := Vector3(0, 0.12, 0)
	var dir := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
	camera.position = target + dir * dist
	camera.look_at(target)


func _process(delta: float) -> void:
	t += delta
	_update_preview(delta)
	if view3d.visible:
		_update_camera()
		overlay.queue_redraw()


# ---------------------------------------------------------------- agganci sulla vista 3D

func _mount_screen(mount_id: String) -> Vector2:
	var wp := BL.world_pos(build, mount_id)
	if mount_id == "body":
		wp.y += 0.25
	if camera.is_position_behind(wp):
		return Vector2(-999, -999)
	return camera.unproject_position(wp)


func _visible_markers() -> Array:
	## [[aggancio, stato]] stato: "free" | "replace" | "mounted"
	var out := []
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
	if not view3d.visible or BL.chassis(build).is_empty():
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
				overlay.draw_circle(p, 16 + pulse * 4, Color(0.1, 0.75, 0.3, 0.25))
				overlay.draw_arc(p, 16 + pulse * 4, 0, TAU, 24, Color(0.1, 0.65, 0.28), 3.0)
				_outlined(font, p + Vector2(-90, -24), md[m]["label"], 180, 14, Color("157a36"))
			"replace":
				overlay.draw_arc(p, 15, 0, TAU, 24, WARN_COL, 3.0)
				_outlined(font, p + Vector2(-90, -22), "Sostituisci", 180, 13, WARN_COL)
			"mounted":
				var sel := m == selected_mount
				overlay.draw_circle(p, 7 if not sel else 12, Color(0.16, 0.36, 0.62, 0.75) if not sel else Color("ff8a1f"))
				if sel:
					_outlined(font, p + Vector2(-90, -18), md[m]["label"], 180, 14, Color("c25e00"))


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
	var best := ""
	var bd := 30.0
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
		selected_mount = best
		_show_info()
