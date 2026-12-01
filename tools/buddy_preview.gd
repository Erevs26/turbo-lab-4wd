extends SceneTree
## Anteprima delle pose di Mastro Volt (per controllare il disegno).

const Buddy = preload("res://scripts/mech_buddy.gd")


func _initialize() -> void:
	var bg := ColorRect.new()
	bg.color = Color("d9d3ca")
	bg.size = Vector2(1280, 720)
	root.add_child(bg)
	var moods := ["ok", "happy", "warn", "bad", "think", "point"]
	for i in moods.size():
		var b = Buddy.new()
		b.position = Vector2(20 + (i % 3) * 420, 20 + (i / 3) * 350)
		b.size = Vector2(400, 320)
		b.char_h = 230
		b.bubble_w = 230
		root.add_child(b)
		b.say("Umore: %s. Ciao pilota, montiamo il motore insieme!" % moods[i], moods[i])
