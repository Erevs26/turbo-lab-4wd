extends SceneTree
## Controlla le piste: chiusura del giro, lunghezza, incroci, ponti, giri della morte e tratti troppo vicini.
## Uso: godot --headless -s res://tools/check_tracks.gd [-- --png=cartella]
## Con --png disegna ogni pista vista dall'alto (verde = a terra, giallo = rialzata, rosso = giro della morte,
## grigio scuro = galleria, arancione = cambio corsia, viola = incrocio a raso).

const Track = preload("res://scripts/track.gd")
const Tracks = preload("res://scripts/tracks.gd")


func _init() -> void:
	var png := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--png="):
			png = a.substr(6)
	var fails := 0
	for def in Tracks.TRACKS:
		var t := Track.new()
		t.build(def)
		var zc := {}
		for z in t.zones:
			zc[z] = zc.get(z, 0) + 1
		var ok := t.warnings.is_empty() and t.length > 11000.0
		if not ok:
			fails += 1
		var mn := Vector2(1e9, 1e9)
		var mx := Vector2(-1e9, -1e9)
		for p in t.center:
			mn = mn.min(p)
			mx = mx.max(p)
		var kinds := []
		for c in t.crossings:
			kinds.append("%s@%d/%d" % [c["kind"], c["i"], c["j"]])
		for ft in t.features:
			kinds.append("%s@%d-%d" % ["ponte" if ft["type"] == Track.Zone.BRIDGE else "giro", ft["start"], ft["end"]])
		var tun := 0
		for k in t.n:
			tun += t.tunnel[k]
		var vlen := 0.0
		for k in t.n:
			vlen += t.seg_len(1.0, k)
		print("%s %s: pianta %.0f px, percorso %.0f px, %d campioni, %s\n     incroci %s, ponti/giri %d, galleria %d campioni, zone %s, area %s" % [
			"OK  " if ok else "FAIL", def["id"], t.length, vlen, t.n, t.closure_info, kinds, t.features.size(), tun, zc, mx - mn])
		var extra := []
		for sp in t.splits:
			extra.append("bivio corsia %d @%d-%d (meglio: %s, %.2fs contro %.2fs)" % [sp["lane"], sp["start"], sp["end"], sp["best"], sp.get("t_split", 0.0), sp.get("t_main", 0.0)])
		for sw in t.switches:
			extra.append("smistatore @%d-%d verso %d" % [sw["start"], sw["end"], sw["dir"]])
		var sc := {}
		for L in 3:
			for k in t.n:
				if t.surf[L][k] != 0:
					sc[t.surf[L][k]] = int(sc.get(t.surf[L][k], 0)) + 1
		var nb := 0
		var npar := 0
		for k in t.n:
			nb += t.bumpy[k]
			npar += t.banked[k]
		print("     %s, fondi %s, dossi %d, parabolica %d" % [extra, sc, nb, npar])
		if t.splits.is_empty():
			print("     ! nessun bivio")
			fails += 1
		for w in t.warnings:
			print("     ! ", w)
		if png != "":
			_draw_png(t, png + "/track_%s.png" % def["id"], mn, mx)
		t.free()
	print("Piste: %d falliti" % fails)
	quit()


func _draw_png(t: Track, path: String, mn: Vector2, mx: Vector2) -> void:
	var W := 900
	var pad := 40.0
	var sc := minf((W - pad * 2) / (mx.x - mn.x), (W - pad * 2) / (mx.y - mn.y))
	var img := Image.create(W, W, false, Image.FORMAT_RGB8)
	img.fill(Color("2f5e2f"))
	# prima la parte bassa, poi quella rialzata sopra
	for pass_i in 2:
		for k in t.n:
			var high := t.p3[k].y > 25.0
			if (pass_i == 1) != high:
				continue
			var col := Color("8fa3b8")
			match t.zones[k]:
				Track.Zone.CHANGER:
					col = Color("ff8a1f")
				Track.Zone.JUMP:
					col = Color("1a1a1a")
				Track.Zone.UP, Track.Zone.DOWN:
					col = Color("7fd4ff")
				Track.Zone.LOOP:
					col = Color("e53935")
			if high and t.zones[k] != Track.Zone.LOOP:
				col = Color("ffd23f")
			if t.tunnel[k] == 1:
				col = col.darkened(0.6)
			if t.cross[k] == 1:
				col = Color("b05cff")
			var p := (t.center[k] - mn) * sc + Vector2(pad, pad)
			var r := maxi(2, int(Track.EDGE * sc))
			img.fill_rect(Rect2i(int(p.x) - r, int(p.y) - r, r * 2, r * 2), col.darkened(0.35))
			img.fill_rect(Rect2i(int(p.x) - r + 1, int(p.y) - r + 1, r * 2 - 2, r * 2 - 2), col)
	var s := (t.center[0] - mn) * sc + Vector2(pad, pad)
	img.fill_rect(Rect2i(int(s.x) - 6, int(s.y) - 6, 12, 12), Color.WHITE)
	var s2 := (t.center[20] - mn) * sc + Vector2(pad, pad)
	img.fill_rect(Rect2i(int(s2.x) - 3, int(s2.y) - 3, 6, 6), Color.BLACK)
	img.save_png(path)
