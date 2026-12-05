extends SceneTree
## Controlla che pali, piloni e torri non bucino la strada e non stiano dentro un giro della morte.
## godot --headless --path . -s res://tools/check_poles.gd

## Gli script si caricano dopo l'avvio: con -s le preload arrivano prima del nodo Game.
var Track
var Tracks
var View


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	Track = load("res://scripts/track.gd")
	Tracks = load("res://scripts/tracks.gd")
	View = load("res://scripts/race_view3d.gd")
	var problems := 0
	for def in Tracks.TRACKS:
		var t = Track.new()
		t.build(def)
		var v = View.new()
		root.add_child(v)
		v.track = t
		v.th = Tracks.theme_of(def)
		v.bank = t.bank
		v.jump_runs = t.jump_runs
		v._track_mesh()
		# punti della strada: centro e bordi di ogni campione
		var pts: Array[Vector3] = []
		for k in t.n:
			for o in [-Track.EDGE * 0.9, -Track.LANE_W, 0.0, Track.LANE_W, Track.EDGE * 0.9]:
				pts.append(v._pt(k, o, 0.05))
		# ingombro di ogni giro della morte, visto dall'alto: [centro, avanti, lato, mezze misure]
		var loops := []
		for ft in t.features:
			if ft["type"] != Track.Zone.LOOP:
				continue
			var a0: int = ft["start"]
			var span: int = posmod(int(ft["end"]) - a0, t.n)
			var fw: Vector3 = (v._pt(a0 + span, 0.0) - v._pt(a0, 0.0))
			fw.y = 0.0
			fw = fw.normalized()
			var sd := Vector3(fw.z, 0, -fw.x)
			var c0: Vector3 = v._pt(a0, 0.0)
			var mn := Vector2(1e9, 1e9)
			var mx := Vector2(-1e9, -1e9)
			for m in span + 1:
				var q: Vector3 = v._pt(a0 + m, 0.0) - c0
				var qq := Vector2(q.dot(fw), q.dot(sd))
				mn = mn.min(qq)
				mx = mx.max(qq)
			loops.append([c0, fw, sd, mn, mx])
		var bad := 0
		for c in v.get_children():
			if not (c is MeshInstance3D) or not ((c as MeshInstance3D).mesh is BoxMesh):
				continue
			var mi := c as MeshInstance3D
			var sz: Vector3 = (mi.mesh as BoxMesh).size
			if sz.y < 0.4 or sz.y < maxf(sz.x, sz.z) * 2.0:
				continue          # solo pali verticali
			var inside_loop := false
			for lp in loops:
				var q: Vector3 = mi.position - lp[0]
				var qq := Vector2(q.dot(lp[1]), q.dot(lp[2]))
				if qq.x > lp[3].x and qq.x < lp[4].x and qq.y > lp[3].y and qq.y < lp[4].y:
					inside_loop = true
			if inside_loop:
				bad += 1
				print("  %s: palo in %s dentro un giro della morte" % [def["id"], mi.position])
				continue
			var inv := mi.transform.affine_inverse()
			var half := sz * 0.5
			for p in pts:
				var q := inv * p
				if absf(q.x) < half.x and absf(q.z) < half.z and absf(q.y) < half.y:
					bad += 1
					if bad <= 3:
						print("  %s: palo in %s attraversa la strada in %s" % [def["id"], mi.position, p])
					break
		print("%s: %d pali fuori posto" % [def["id"], bad])
		problems += bad
		v.free()
		t.free()
	print("ESITO: ", "OK" if problems == 0 else "PROBLEMI %d" % problems)
	quit(0 if problems == 0 else 1)
