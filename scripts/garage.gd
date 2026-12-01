extends Control
## Garage: tre macchine da preparare. Si sceglie quale portare in gara, si apre in officina
## o si ricomincia da capo.

const BL = preload("res://scripts/build_logic.gd")
const PM = preload("res://scripts/part_models.gd")

const INK := Color("1f2d3d")
const MUTED := Color("6b7a8c")
const OK_COL := Color("1f9d4a")
const WARN_COL := Color("c26a00")

var cards: Array = []       # [{panel, root, cam, ...}]
var t := 0.0
var confirm: ConfirmationDialog
var pending_reset := -1


func _ready() -> void:
	theme = Game.get_light_theme()
	var bg := ColorRect.new()
	bg.color = Color("eef1f5")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	add_child(margin)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	margin.add_child(root)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 14)
	root.add_child(top)
	var back := Button.new()
	back.text = "◄ Menu"
	back.theme_type_variation = "CatButton"
	back.custom_minimum_size = Vector2(110, 48)
	back.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))
	top.add_child(back)
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 0)
	top.add_child(tv)
	var title := Label.new()
	title.text = "GARAGE"
	title.add_theme_font_size_override("font_size", 32)
	tv.add_child(title)
	var sub := Label.new()
	sub.text = "Puoi preparare 3 macchine: una per ogni tipo di pista, o una per tutte. Scegli quale portare in gara."
	sub.add_theme_color_override("font_color", MUTED)
	sub.add_theme_font_size_override("font_size", 16)
	tv.add_child(sub)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(row)
	for i in Game.SLOT_COUNT:
		cards.append(_card(row, i))

	confirm = ConfirmationDialog.new()
	confirm.title = "Ricominciare da capo?"
	confirm.ok_button_text = "Sì, ricomincia"
	confirm.cancel_button_text = "Annulla"
	confirm.confirmed.connect(_do_reset)
	add_child(confirm)
	_refresh()


func _card(parent: Control, i: int) -> Dictionary:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var name_l := Label.new()
	name_l.text = "MACCHINA %d" % (i + 1)
	name_l.add_theme_font_size_override("font_size", 22)
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(name_l)
	var badge := Label.new()
	badge.text = "  IN GARA  "
	badge.add_theme_color_override("font_color", Color.WHITE)
	badge.add_theme_font_size_override("font_size", 14)
	var bsb := StyleBoxFlat.new()
	bsb.bg_color = Color("ff8a1f")
	bsb.set_corner_radius_all(8)
	bsb.content_margin_top = 3
	bsb.content_margin_bottom = 3
	badge.add_theme_stylebox_override("normal", bsb)
	head.add_child(badge)

	# anteprima 3D che gira
	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.custom_minimum_size = Vector2(0, 210)
	svc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(svc)
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_2X
	vp.transparent_bg = false
	svc.add_child(vp)
	var world := Node3D.new()
	vp.add_child(world)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("dfe5ec")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("ffffff")
	e.ambient_light_energy = 0.55
	e.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.environment = e
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -35, 0)
	sun.shadow_enabled = true
	world.add_child(sun)
	# pedana
	var disc := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.0
	cm.bottom_radius = 1.04
	cm.height = 0.06
	disc.mesh = cm
	var dm := StandardMaterial3D.new()
	dm.albedo_color = Color("5f6b7a")
	dm.roughness = 0.9
	disc.material_override = dm
	disc.position.y = -0.18
	world.add_child(disc)
	var car_root := Node3D.new()
	world.add_child(car_root)
	var cam := Camera3D.new()
	cam.fov = 36
	cam.position = Vector3(0, 1.35, 3.1)
	world.add_child(cam)
	cam.look_at(Vector3(0, 0.0, 0), Vector3.UP)
	cam.current = true
	var empty := Label.new()
	empty.text = "Posto vuoto\nInizia dal telaio in officina"
	empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	empty.add_theme_color_override("font_color", MUTED)
	empty.set_anchors_preset(Control.PRESET_FULL_RECT)
	empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
	svc.add_child(empty)

	var status := RichTextLabel.new()
	status.bbcode_enabled = true
	status.fit_content = true
	status.scroll_active = false
	status.custom_minimum_size = Vector2(0, 70)
	status.add_theme_font_size_override("normal_font_size", 16)
	status.add_theme_font_size_override("bold_font_size", 16)
	v.add_child(status)

	var use := Button.new()
	use.text = "Porta in gara"
	use.theme_type_variation = "CatButton"
	use.toggle_mode = true
	use.custom_minimum_size = Vector2(0, 46)
	use.pressed.connect(func():
		Game.select_slot(i)
		_refresh())
	v.add_child(use)
	var edit := Button.new()
	edit.text = "Officina"
	edit.custom_minimum_size = Vector2(0, 46)
	edit.pressed.connect(func():
		Game.select_slot(i)
		get_tree().change_scene_to_file("res://scenes/workshop.tscn"))
	v.add_child(edit)
	var reset := Button.new()
	reset.text = "Ricomincia da capo"
	reset.theme_type_variation = "DangerButton"
	reset.custom_minimum_size = Vector2(0, 40)
	reset.pressed.connect(func():
		pending_reset = i
		confirm.dialog_text = "La Macchina %d verrà smontata del tutto: tolti tutti i pezzi e i cavi.\nNon si può annullare." % (i + 1)
		confirm.popup_centered())
	v.add_child(reset)
	return {"panel": panel, "badge": badge, "root": car_root, "empty": empty, "status": status,
		"use": use, "edit": edit, "reset": reset}


func _do_reset() -> void:
	if pending_reset < 0:
		return
	Game.reset_slot(pending_reset)
	pending_reset = -1
	_refresh()


func _refresh() -> void:
	for i in cards.size():
		var c: Dictionary = cards[i]
		var b := Game.slot_build(i)
		var active := i == Game.active_slot
		(c["badge"] as Label).visible = active
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color.WHITE
		sb.set_corner_radius_all(14)
		sb.content_margin_left = 14
		sb.content_margin_right = 14
		sb.content_margin_top = 12
		sb.content_margin_bottom = 12
		sb.border_color = Color("ff8a1f") if active else Color("e3e8ee")
		sb.set_border_width_all(3 if active else 1)
		(c["panel"] as PanelContainer).add_theme_stylebox_override("panel", sb)
		var use: Button = c["use"]
		use.set_pressed_no_signal(active)
		use.text = "In gara ✓" if active else "Porta in gara"
		var root: Node3D = c["root"]
		var empty_build: bool = BL.chassis(b).is_empty()
		(c["empty"] as Label).visible = empty_build
		PM.build_car(root, b, Game.slot_color(i), true, 1.0)
		(c["reset"] as Button).disabled = empty_build
		(c["edit"] as Button).text = "Inizia in officina" if empty_build else "Modifica in officina"
		var r := BL.ready_info(b)
		var txt := ""
		if empty_build:
			txt = "[color=#%s]Nessun pezzo montato.[/color]" % MUTED.to_html(false)
		elif r["ready"]:
			var info: Dictionary = r["info"]
			var st: Dictionary = info["stats"]
			txt = "[color=#%s][b]Pronta per la gara[/b][/color]\nStile %s · Velocità %d · Curve %d · Batteria %d" % [
				OK_COL.to_html(false), Game.STYLES[info["style"]]["name"], int(st["top"]), int(st["grip"]), int(st["autonomy"])]
		else:
			var miss: Array = r["missing"]
			var why := ""
			if not miss.is_empty():
				why = "Mancano: " + ", ".join(miss.slice(0, 4)) + ("…" if miss.size() > 4 else "")
			elif not r["circuit"]["errors"].is_empty():
				why = "Il circuito ha degli errori da correggere."
			elif r["overweight"]:
				why = "Troppo pesante."
			txt = "[color=#%s][b]Da completare[/b][/color]\n%s" % [WARN_COL.to_html(false), why]
		(c["status"] as RichTextLabel).text = Game.it(txt)


func _process(delta: float) -> void:
	t += delta
	for c in cards:
		(c["root"] as Node3D).rotation.y = t * 0.5
