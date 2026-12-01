extends AudioStreamPlayer
## Musica della gara: brano elettronico disco in stile spaziale, generato da tools/make_music.gd.

const TRACK_PATH := "res://audio/race_music.wav"


func play_music() -> void:
	if not ResourceLoader.exists(TRACK_PATH):
		return
	stream = load(TRACK_PATH)
	volume_db = -6.0
	if Game.music_on:
		play()


func set_enabled(on: bool) -> void:
	if on and not playing and stream:
		play()
	elif not on:
		stop()
