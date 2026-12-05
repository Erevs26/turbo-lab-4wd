extends Node
## Prova dell'account per le prove (ItacaLite): tutto sbloccato, solo con le maiuscole esatte.
## Uso: godot --headless --path . res://tools/check_admin.tscn

const Skills = preload("res://scripts/skills.gd")
const GD = preload("res://scripts/garage_data.gd")
const Profile = preload("res://scripts/profile.gd")


func _ready() -> void:
	Game.set_meta("no_save", true)
	var bad := 0
	Game.player_name = "itacalite"
	if Game.is_admin():
		print("FAIL itacalite minuscolo non deve essere amministratore")
		bad += 1
	Game.player_name = "ItacaLite"
	Game.apply_admin()
	var checks := {
		"amministratore": Game.is_admin(),
		"crediti": Game.credits >= 999999,
		"livello 30": Profile.level_of(Game.xp) >= 30,
		"torneo campione": Game.tier == 8,
		"storia finita": Game.story_done >= load("res://scripts/modes.gd").STORY.size(),
		"tutorial saltato": Game.tut_step == "done" and Game.tutorial_done,
		"officina al massimo": GD.lv("banco") == GD.MAX_LV and GD.lv("struttura") == GD.MAX_LV,
		"tutti i posti auto": GD.slot_open(1) and GD.slot_open(2) and GD.slot_open(3),
		"mosse al livello 5": Skills.lv("razzo") == 5 and Skills.lv("corto") == 5,
		"pezzi comprati": GD.owns_part("fr_double"),
	}
	for k in checks:
		print(("OK   " if checks[k] else "FAIL ") + k)
		if not checks[k]:
			bad += 1
	print("Risultato amministratore: %d falliti" % bad)
	get_tree().quit()
