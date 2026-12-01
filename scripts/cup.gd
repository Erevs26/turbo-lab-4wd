extends Control
## Torneo: si sceglie una coppa (3 gare a punti). Tra una gara e l'altra si vede la classifica.

const Modes = preload("res://scripts/modes.gd")
const Menu = preload("res://scripts/main_menu.gd")
const Story = preload("res://scripts/story.gd")
const Tracks = preload("res://scripts/tracks.gd")


func _ready() -> void:
	theme = Game.get_theme()
	Story.Screen.background(self, Color("4a3a10"))
	var in_cup: bool = Game.mode == "cup" and Game.mode_data.has("cup") and int(Game.mode_data.get("race", 0)) > 0
	if in_cup:
		_standings()
	else:
		_choose()


func _choose() -> void:
	var root := Story.Screen.frame(self, "TORNEO", "Tre gare di fila: 10 punti al primo, 6 al secondo, 4 al terzo, 2 al quarto")
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(row)
	for i in Modes.CUPS.size():
		var c: Dictionary = Modes.CUPS[i]
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_theme_constant_override("separation", 10)
		row.add_child(v)
		var names := []
		for tid in c["tracks"]:
			names.append(Tracks.get_track(tid)["name"])
		var b = Menu.MenuBlock.new()
		var id: String = c["id"]
		b.setup(c["name"].to_upper(), "Premio: %d crediti" % int(c["reward"]), Color(c["color"]).darkened(0.15), "cup", func():
			Modes.start_cup(id)
			get_tree().change_scene_to_file("res://scenes/race.tscn"))
		b.custom_minimum_size = Vector2(0, 190)
		b.appear_delay = 0.1 + i * 0.1
		v.add_child(b)
		var lt := Label.new()
		lt.text = "Gare:\n" + "\n".join(names.map(func(n): return "• " + n))
		lt.add_theme_color_override("font_color", Color("e0e6ef"))
		lt.add_theme_font_size_override("font_size", 18)
		v.add_child(lt)


func _standings() -> void:
	var d: Dictionary = Game.mode_data
	var cup := Modes.cup_def(d["cup"])
	var over := Modes.cup_over()
	var done := int(d["race"])
	var root := Story.Screen.frame(self, cup["name"].to_upper(), "Coppa finita!" if over else "Gara %d di 3 completata" % done)
	var panel := PanelContainer.new()
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)
	var head := Label.new()
	head.text = "CLASSIFICA DELLA COPPA"
	head.add_theme_font_size_override("font_size", 26)
	v.add_child(head)
	var st := Modes.cup_standings()
	for i in st.size():
		var row := HBoxContainer.new()
		v.add_child(row)
		var pos := Label.new()
		pos.text = "%d°" % (i + 1)
		pos.custom_minimum_size.x = 60
		pos.add_theme_font_size_override("font_size", 28)
		row.add_child(pos)
		var nm := Label.new()
		nm.text = str(st[i][0])
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nm.add_theme_font_size_override("font_size", 28)
		if st[i][0] == "Tu":
			nm.add_theme_color_override("font_color", Color("ffd23f"))
		row.add_child(nm)
		var pt := Label.new()
		pt.text = "%d punti" % int(st[i][1])
		pt.add_theme_font_size_override("font_size", 28)
		row.add_child(pt)
	if over and not st.is_empty():
		var res := Label.new()
		res.text = "HAI VINTO LA COPPA!" if st[0][0] == "Tu" else "Vince %s. Riprova per la coppa!" % st[0][0]
		res.add_theme_font_size_override("font_size", 30)
		res.add_theme_color_override("font_color", Color(cup["color"]) if st[0][0] == "Tu" else Color("ff8a65"))
		v.add_child(res)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	v.add_child(h)
	if over:
		var b := Button.new()
		b.text = "ALTRE COPPE"
		b.custom_minimum_size = Vector2(220, 56)
		b.pressed.connect(func():
			Game.mode = "free"
			Game.mode_data = {}
			get_tree().reload_current_scene())
		h.add_child(b)
	else:
		var nxt: String = cup["tracks"][done]
		var b := Button.new()
		b.text = "GARA %d: %s ►" % [done + 1, Tracks.get_track(nxt)["name"].to_upper()]
		b.custom_minimum_size = Vector2(0, 56)
		b.add_theme_font_size_override("font_size", 22)
		b.pressed.connect(func():
			Modes.next_cup_race()
			get_tree().change_scene_to_file("res://scenes/race.tscn"))
		h.add_child(b)
		var g := Button.new()
		g.text = "Garage"
		g.custom_minimum_size = Vector2(140, 56)
		g.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/garage.tscn"))
		h.add_child(g)
