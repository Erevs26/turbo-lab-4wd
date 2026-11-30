extends Control
## Officina: scegli i pezzi per categoria, guarda la macchina in 3D e le statistiche.

const CarModel = preload("res://scripts/car_model.gd")

const GRID_SHADER := """
shader_type spatial;
uniform vec4 base_col : source_color = vec4(0.10, 0.32, 0.20, 1.0);
uniform vec4 line_col : source_color = vec4(0.32, 0.72, 0.46, 1.0);
void fragment() {
	vec2 uv = UV * 24.0;
	vec2 g = abs(fract(uv - 0.5) - 0.5) / fwidth(uv);
	float l = 1.0 - min(min(g.x, g.y), 1.0);
	ALBEDO = mix(base_col.rgb, line_col.rgb, l * 0.8);
	ROUGHNESS = 0.9;
}
"""

var current_cat := "telaio"
var cat_buttons := {}
var cat_title: Label
var parts_box: VBoxContainer
var stat_bars := {}
var stat_vals := {}
var weight_label: Label
var style_label: Label
var credits_label: Label
var race_btn: Button
var viewport: SubViewport
var car_root: Node3D
var rot_y := 0.7
var dragging := false
var idle_t := 3.0


func _ready() -> void:
	theme = Game.get_theme()
	_build_ui()
	_build_world()
	_select_cat("telaio")


# ---------------------------------------------------------------- interfaccia

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color("14202e")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	margin.add_child(root)

	# Barra superiore
	var top := HBoxContainer.new()
	root.add_child(top)
	var back := Button.new()
	back.text = "◄ Menu"
	back.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))
	top.add_child(back)
	var title := Label.new()
	title.text = "OFFICINA"
	title.add_theme_font_size_override("font_size", 30)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top.add_child(title)
	credits_label = Label.new()
	credits_label.add_theme_color_override("font_color", Color("ffd23f"))
	credits_label.add_theme_font_size_override("font_size", 24)
	top.add_child(credits_label)

	var main := HBoxContainer.new()
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_theme_constant_override("separation", 12)
	root.add_child(main)

	# Colonna categorie
	var cats := VBoxContainer.new()
	cats.custom_minimum_size.x = 170
	cats.add_theme_constant_override("separation", 6)
	main.add_child(cats)
	for c in Game.CATEGORIES:
		var b := Button.new()
		b.text = c["name"]
		b.toggle_mode = true
		b.theme_type_variation = "CatButton"
		b.size_flags_vertical = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 18)
		b.pressed.connect(_select_cat.bind(c["id"]))
		cats.add_child(b)
		cat_buttons[c["id"]] = b

	# Centro: vista 3D + colori + pulsante gara
	var center := VBoxContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.add_child(center)
	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	svc.gui_input.connect(_on_view_input)
	center.add_child(svc)
	viewport = SubViewport.new()
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_4X
	svc.add_child(viewport)

	style_label = Label.new()
	style_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	style_label.add_theme_font_size_override("font_size", 22)
	center.add_child(style_label)

	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 6)
	center.add_child(bottom)
	for col in Game.body_colors:
		var sw := Button.new()
		sw.custom_minimum_size = Vector2(40, 40)
		var sb := StyleBoxFlat.new()
		sb.bg_color = col
		sb.set_corner_radius_all(20)
		sb.border_color = Color(1, 1, 1, 0.5)
		sb.set_border_width_all(2)
		for st in ["normal", "hover", "pressed"]:
			sw.add_theme_stylebox_override(st, sb)
		sw.pressed.connect(_set_color.bind(col))
		bottom.add_child(sw)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(spacer)
	race_btn = Button.new()
	race_btn.text = "IN GARA! ►"
	race_btn.custom_minimum_size = Vector2(200, 52)
	race_btn.add_theme_font_size_override("font_size", 24)
	race_btn.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/race.tscn"))
	bottom.add_child(race_btn)

	# Colonna destra: pezzi + statistiche
	var right := VBoxContainer.new()
	right.custom_minimum_size.x = 430
	right.add_theme_constant_override("separation", 8)
	main.add_child(right)
	cat_title = Label.new()
	cat_title.add_theme_font_size_override("font_size", 22)
	right.add_child(cat_title)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(scroll)
	parts_box = VBoxContainer.new()
	parts_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parts_box.add_theme_constant_override("separation", 6)
	scroll.add_child(parts_box)

	var stats_panel := PanelContainer.new()
	right.add_child(stats_panel)
	var sv := VBoxContainer.new()
	stats_panel.add_child(sv)
	weight_label = Label.new()
	weight_label.add_theme_font_size_override("font_size", 16)
	sv.add_child(weight_label)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("v_separation", 2)
	sv.add_child(grid)
	for k in Game.STAT_KEYS:
		var n := Label.new()
		n.text = Game.STAT_NAMES[k]
		n.add_theme_font_size_override("font_size", 15)
		n.custom_minimum_size.x = 140
		grid.add_child(n)
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.max_value = 100
		bar.custom_minimum_size = Vector2(200, 14)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(bar)
		stat_bars[k] = bar
		var v := Label.new()
		v.add_theme_font_size_override("font_size", 15)
		v.custom_minimum_size.x = 36
		v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		grid.add_child(v)
		stat_vals[k] = v


func _select_cat(cat: String) -> void:
	current_cat = cat
	for id in cat_buttons:
		cat_buttons[id].button_pressed = (id == cat)
	_refresh()


func _set_color(col: Color) -> void:
	Game.body_color = col
	Game.save_game()
	_refresh()


func _refresh() -> void:
	credits_label.text = "Crediti: %d" % Game.credits
	for c in Game.CATEGORIES:
		if c["id"] == current_cat:
			cat_title.text = c["name"]
	# Lista pezzi
	for ch in parts_box.get_children():
		ch.queue_free()
	for p in Game.parts_in(current_cat):
		parts_box.add_child(_part_card(p))
	# Statistiche
	var info := Game.compute(Game.equipped)
	var s: Dictionary = info["stats"]
	for k in Game.STAT_KEYS:
		stat_bars[k].value = s[k]
		stat_vals[k].text = str(int(round(s[k])))
	var w: float = info["weight"]
	weight_label.text = "Peso: %d g / limite %d g" % [int(w), int(Game.WEIGHT_LIMIT)]
	var over := w > Game.WEIGHT_LIMIT
	weight_label.add_theme_color_override("font_color", Color("ff6b6b") if over else Color("9fc3e8"))
	var st: Dictionary = Game.STYLES[info["style"]]
	style_label.text = "Stile: %s  ·  %s  ·  Mossa: %s" % [st["name"], st["desc"], st["special"]]
	race_btn.disabled = over
	race_btn.text = "TROPPO PESANTE" if over else "IN GARA! ►"
	if car_root:
		CarModel.build(car_root, Game.equipped, Game.body_color)


func _part_card(p: Dictionary) -> Control:
	var id: String = p["id"]
	var is_eq: bool = Game.equipped.get(p["cat"], "") == id
	var is_owned: bool = Game.owned.has(id)
	var panel := PanelContainer.new()
	if is_eq:
		var sb := Game._box(Color("2a3d52"), 10, 12)
		sb.border_color = Color("ff8a1f")
		sb.set_border_width_all(2)
		panel.add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	panel.add_child(h)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 0)
	h.add_child(v)
	var name_lbl := Label.new()
	name_lbl.text = p["name"]
	name_lbl.add_theme_font_size_override("font_size", 19)
	v.add_child(name_lbl)
	var desc := Label.new()
	desc.text = p["desc"]
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_font_size_override("font_size", 14)
	desc.add_theme_color_override("font_color", Color("9fb3c8"))
	v.add_child(desc)
	var rt := RichTextLabel.new()
	rt.bbcode_enabled = true
	rt.fit_content = true
	rt.scroll_active = false
	rt.add_theme_font_size_override("normal_font_size", 14)
	rt.text = _deltas_bbcode(p)
	v.add_child(rt)

	var btn := Button.new()
	btn.custom_minimum_size = Vector2(110, 44)
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.add_theme_font_size_override("font_size", 16)
	if is_eq:
		btn.text = "Montato"
		btn.disabled = true
	elif is_owned:
		btn.text = "Monta"
		btn.pressed.connect(func():
			Game.equip(id)
			_refresh())
	else:
		btn.text = "Compra\n%d" % int(p["cost"])
		btn.disabled = Game.credits < int(p["cost"])
		btn.pressed.connect(func():
			if Game.buy(id):
				Game.equip(id)
			_refresh())
	h.add_child(btn)
	return panel


func _deltas_bbcode(p: Dictionary) -> String:
	var parts := []
	var ps: Dictionary = p["stats"]
	for k in Game.STAT_KEYS:
		if ps.has(k):
			var d := int(ps[k])
			var col := "#6ee07a" if d > 0 else "#ff6b6b"
			parts.append("[color=%s]%s %s%d[/color]" % [col, Game.STAT_NAMES[k], "+" if d > 0 else "", d])
	parts.append("[color=#8899aa]Peso %d g[/color]" % int(p["weight"]))
	if p.has("draw") and float(p["draw"]) > 1.0:
		parts.append("[color=#ffb347]Consumo ×%.2f[/color]" % float(p["draw"]))
	return "  ".join(parts)


# ---------------------------------------------------------------- mondo 3D

func _build_world() -> void:
	var world := Node3D.new()
	viewport.add_child(world)
	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("0f1a26")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.65, 0.7, 0.78)
	env.ambient_light_energy = 0.7
	env_node.environment = env
	world.add_child(env_node)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, 35, 0)
	light.light_energy = 1.1
	light.shadow_enabled = true
	world.add_child(light)

	var cam := Camera3D.new()
	cam.fov = 38
	world.add_child(cam)
	cam.position = Vector3(0, 1.5, 2.9)
	cam.look_at(Vector3(0, 0.15, 0))

	var mat_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(6, 6)
	mat_mesh.mesh = plane
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = GRID_SHADER
	sm.shader = sh
	mat_mesh.material_override = sm
	world.add_child(mat_mesh)

	car_root = Node3D.new()
	world.add_child(car_root)
	CarModel.build(car_root, Game.equipped, Game.body_color)


func _process(delta: float) -> void:
	if not dragging:
		idle_t += delta
		if idle_t > 2.0:
			rot_y += delta * 0.4
	if car_root:
		car_root.rotation.y = rot_y


func _on_view_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		dragging = event.pressed
		idle_t = 0.0
	elif event is InputEventMouseMotion and dragging:
		rot_y += event.relative.x * 0.01
		idle_t = 0.0
