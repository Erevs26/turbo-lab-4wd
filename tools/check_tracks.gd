extends SceneTree
## Controlla le piste: chiusura del giro, lunghezza e distanza minima tra tratti non vicini.
## Uso: godot --headless -s res://tools/check_tracks.gd

const Track = preload("res://scripts/track.gd")
const Tracks = preload("res://scripts/tracks.gd")


func _init() -> void:
	var fails := 0
	for def in Tracks.TRACKS:
		var t := Track.new()
		t.build(def)
		# distanza minima tra punti lontani lungo il percorso (pista che si incrocia o si tocca)
		var min_d := 1e9
		var step := 3
		for i in range(0, t.n, step):
			for j in range(i + step, t.n, step):
				var along := mini(j - i, t.n - (j - i))
				if along * Track.STEP < 500.0:
					continue
				min_d = minf(min_d, t.center[i].distance_to(t.center[j]))
		var zc := {}
		for z in t.zones:
			zc[z] = zc.get(z, 0) + 1
		var ok := min_d > 150.0
		if not ok:
			fails += 1
		var mn := Vector2(1e9, 1e9)
		var mx := Vector2(-1e9, -1e9)
		for p in t.center:
			mn = mn.min(p)
			mx = mx.max(p)
		print("%s %s: lunghezza %.0f px, %d campioni, distanza minima %.0f px, %s, zone %s, area %s" % [
			"OK  " if ok else "FAIL", def["id"], t.length, t.n, min_d, t.closure_info, zc, mx - mn])
		t.free()
	print("Piste: %d falliti" % fails)
	quit()
