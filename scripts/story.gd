extends Control
## Modalità Storia: cinque capitoli, uno per pista. Si sblocca il successivo arrivando nei primi posti.

const Modes = preload("res://scripts/modes.gd")
const Menu = preload("res://scripts/main_menu.gd")
const Tracks = preload("res://scripts/tracks.gd")
const TS = preload("res://scripts/track_select.gd")

const COLS := ["43a047", "e08a2c", "4f9ad8", "5c6bc0", "ef6c5a"]

var sel := 0
var detail_title: Label
var detail_text: Label
var detail_need: Label
var preview_box: Control
var go_btn: Button


func _ready() -> void:
	theme = Game.get_theme()
	sel = mini(Game.story_done, Modes.STORY.size() - 1)
	Screen.background(self, Color("2a1d4a"))
	var root := Screen.frame(self, "STORIA", "Diventa il campione dei mini 4WD, una pista alla volta")
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	root.add_child(row)
	for i in Modes.STORY.size():
		var ch: Dictionary = Modes.STORY[i]
		var unlocked := i <= Game.story_done
		var done := i < Game.story_done
		var b = Menu.MenuBlock.new()
		var col := Color(COLS[i]) if unlocked else Color("4a4f5a")
		var sub := ("Superato ✓" if done else ("Da giocare" if unlocked else "Bloccato"))
		var idx := i
		b.setup("%d. %s" % [i + 1, ch["title"]], sub, col, "story", func():
			if idx <= Game.story_done:
				sel = idx
				_refresh())
		b.custom_minimum_size = Vector2(0, 150)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.appear_delay = 0.1 + i * 0.07
		row.add_child(b)
	var panel := PanelContainer.new()
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(panel)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 20)
	panel.add_child(h)
	preview_box = Control.new()
	preview_box.custom_minimum_size = Vector2(320, 200)
	h.add_child(preview_box)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 10)
	h.add_child(v)
	detail_title = Label.new()
	detail_title.add_theme_font_size_override("font_size", 30)
	v.add_child(detail_title)
	detail_text = Label.new()
	detail_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_text.add_theme_font_size_override("font_size", 19)
	detail_text.add_theme_color_override("font_color", Color("cfd8e6"))
	v.add_child(detail_text)
	detail_need = Label.new()
	detail_need.add_theme_color_override("font_color", Color("ffd23f"))
	v.add_child(detail_need)
	go_btn = Button.new()
	go_btn.text = "CORRI!"
	go_btn.custom_minimum_size = Vector2(220, 60)
	go_btn.add_theme_font_size_override("font_size", 26)
	go_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	go_btn.pressed.connect(func():
		Modes.start_story(sel)
		get_tree().change_scene_to_file("res://scenes/race.tscn"))
	v.add_child(go_btn)
	_refresh()


func _refresh() -> void:
	var ch: Dictionary = Modes.STORY[sel]
	var tdef := Tracks.get_track(ch["track"])
	detail_title.text = "Capitolo %d · %s" % [sel + 1, ch["title"]]
	detail_text.text = ch["text"] + "\nPista: " + str(tdef.get("name", ""))
	detail_need.text = "Obiettivo: vincere" if int(ch["need"]) == 1 else "Obiettivo: arrivare entro il %d° posto" % int(ch["need"])
	for c in preview_box.get_children():
		c.queue_free()
	var p = TS.TrackPreview.new()
	p.set_anchors_preset(Control.PRESET_FULL_RECT)
	p.setup(tdef)
	preview_box.add_child(p)


## Sfondo e cornice comuni alle schermate di Storia e Torneo.
class Screen:
	static func background(parent: Control, tint: Color) -> void:
		var bg := ColorRect.new()
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		var sm := ShaderMaterial.new()
		var sh := Shader.new()
		sh.code = """
shader_type canvas_item;
uniform vec3 tint;
void fragment() {
	vec2 c = UV - vec2(0.75, 0.2);
	float g = 1.0 - clamp(length(c) * 1.2, 0.0, 1.0);
	vec3 col = mix(vec3(0.03, 0.04, 0.06), tint, g * 0.8);
	float stripes = step(0.5, fract((UV.x + UV.y) * 18.0)) * 0.015;
	COLOR = vec4(col + stripes, 1.0);
}
"""
		sm.shader = sh
		sm.set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))
		bg.material = sm
		parent.add_child(bg)

	static func frame(parent: Control, title: String, sub: String) -> VBoxContainer:
		var margin := MarginContainer.new()
		margin.set_anchors_preset(Control.PRESET_FULL_RECT)
		for side in ["left", "right", "top", "bottom"]:
			margin.add_theme_constant_override("margin_" + side, 24)
		parent.add_child(margin)
		var root := VBoxContainer.new()
		root.add_theme_constant_override("separation", 18)
		margin.add_child(root)
		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 16)
		root.add_child(top)
		var back := Button.new()
		back.text = "◄ Menu"
		back.custom_minimum_size = Vector2(110, 48)
		back.pressed.connect(func(): parent.get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))
		top.add_child(back)
		var tv := VBoxContainer.new()
		tv.add_theme_constant_override("separation", 0)
		top.add_child(tv)
		var t := Label.new()
		t.text = title
		t.add_theme_font_size_override("font_size", 36)
		tv.add_child(t)
		var s := Label.new()
		s.text = sub
		s.add_theme_color_override("font_color", Color("9fc3e8"))
		tv.add_child(s)
		return root
