extends RefCounted
## Modelli 3D dei pezzi e della macchina montata.

const MK = preload("res://scripts/mesh_kit.gd")
const BL = preload("res://scripts/build_logic.gd")

const COPPER := Color("c8873a")
const GOLD := Color("d4af37")
const SILVER := Color("c7ccd1")
const BLACK := Color("161616")


## Costruisce tutta la macchina. Ogni pezzo è un Node3D chiamato come il suo aggancio.
static func build_car(root: Node3D, build: Dictionary, body_col: Color, show_body := true, body_alpha := 1.0) -> void:
	for c in root.get_children():
		c.queue_free()
	var ch := BL.chassis(build)
	if ch.is_empty():
		return
	var deck := BL.deck_y(build)
	var cn := Node3D.new()
	cn.name = "chassis"
	root.add_child(cn)
	chassis_model(cn, ch, deck)
	for m in build["mounts"]:
		if m == "chassis":
			continue
		var p := BL.part(build["mounts"][m])
		if p.is_empty():
			continue
		if (p["cat"] == "carrozzeria" or p["cat"] == "alettone") and not show_body:
			continue
		var n := Node3D.new()
		n.name = m
		n.position = BL.world_pos(build, m)
		root.add_child(n)
		var side := -1.0 if n.position.x < 0 else 1.0
		match p["cat"]:
			"carrozzeria":
				n.position.y = deck
				body_model(n, p, float(ch["length"]), body_col, body_alpha)
			_:
				part_model(n, p, side, body_col)


static func chassis_model(n: Node3D, ch: Dictionary, deck: float) -> void:
	var col := Color(ch["color"])
	MK.mesh(n, MK.plate(ch["outline"], deck - 0.02, 0.025), Vector3.ZERO, MK.mat(col, 0.1, 0.7))
	# sponde laterali
	var hl := float(ch["length"]) * 0.5
	for x in [-0.44, 0.44]:
		MK.box(n, Vector3(0.025, 0.05, hl * 1.5), Vector3(x, deck + 0.02, 0), col.lightened(0.08))
	# paraurti e supporti dei rullini
	for z in [-hl + 0.02, hl - 0.02]:
		MK.box(n, Vector3(1.0, 0.02, 0.07), Vector3(0, deck - 0.005, z), col.lightened(0.05))
	# assali
	for z in [-0.41, 0.41]:
		MK.cyl(n, 0.012, 0.92, Vector3(0, deck - 0.0, z * float(ch["length"]) / 1.5), SILVER, Vector3(0, 0, 90), 0.8, 10)


static func part_model(n: Node3D, p: Dictionary, side: float, body_col: Color) -> void:
	var col := Color(p.get("color", "888888"))
	match p["cat"]:
		"motore":
			MK.cyl(n, 0.1, 0.25, Vector3(0, 0.1, 0), SILVER, Vector3(0, 0, 90), 0.85)
			MK.cyl(n, 0.101, 0.1, Vector3(0.03, 0.1, 0), col, Vector3(0, 0, 90), 0.3)
			MK.cyl(n, 0.07, 0.04, Vector3(-0.14, 0.1, 0), Color("e0e0e0"), Vector3(0, 0, 90), 0.2)
			MK.cyl(n, 0.012, 0.42, Vector3(0, 0.1, 0), SILVER, Vector3(0, 0, 90), 0.9, 8)
			for z in [-0.04, 0.04]:
				MK.box(n, Vector3(0.02, 0.04, 0.015), Vector3(-0.16, 0.14, z), COPPER, 0.8)
		"ingranaggi":
			MK.box(n, Vector3(0.36, 0.1, 0.12), Vector3(0, 0.05, 0), Color("2a2a2a"))
			MK.cyl(n, 0.09, 0.02, Vector3(0.2, 0.1, 0), col, Vector3(0, 0, 90), 0.0, 20)
			MK.cyl(n, 0.035, 0.03, Vector3(0.2, 0.1, -0.09), col.darkened(0.2), Vector3(0, 0, 90), 0.0, 12)
		"gomme":
			var r := float(p["dia"]) / 200.0
			var w := float(p["wid"]) / 100.0
			var tor := TorusMesh.new()
			tor.inner_radius = r * 0.45
			tor.outer_radius = r
			tor.rings = 24
			tor.ring_segments = 12
			var ti := MK.mesh(n, tor, Vector3(side * 0.02, 0, 0), MK.mat(col, 0.0, 0.9), Vector3(0, 0, 90))
			ti.scale = Vector3(1, w / (r * 0.55), 1)
			MK.cyl(n, r * 0.5, w * 0.9, Vector3(side * 0.02, 0, 0), Color(p.get("rim", "e0e0e0")), Vector3(0, 0, 90), 0.5)
			MK.cyl(n, r * 0.2, w * 1.05, Vector3(side * 0.02, 0, 0), SILVER, Vector3(0, 0, 90), 0.8, 12)
		"rullini":
			var s := float(p["size"])
			MK.box(n, Vector3(0.14, 0.015, 0.05), Vector3(-side * 0.06, 0.0, 0), Color("444444"))
			MK.cyl(n, s, 0.05, Vector3(0, 0.03, 0), col, Vector3.ZERO, 0.7)
			MK.cyl(n, s * 0.35, 0.052, Vector3(0, 0.03, 0), Color("555555"), Vector3.ZERO, 0.5, 12)
			if p.get("double", false):
				MK.cyl(n, s, 0.05, Vector3(0, 0.09, 0), col, Vector3.ZERO, 0.7)
		"batteria":
			if p.get("cells", "") == "aa":
				for x in [-0.075, 0.075]:
					MK.cyl(n, 0.072, 0.5, Vector3(x, 0.072, 0), col, Vector3(90, 0, 0), 0.2)
					MK.cyl(n, 0.073, 0.06, Vector3(x, 0.072, -0.22), Color("222222"), Vector3(90, 0, 0), 0.1)
					MK.cyl(n, 0.02, 0.52, Vector3(x, 0.072, 0), SILVER, Vector3(90, 0, 0), 0.9, 10)
				MK.box(n, Vector3(0.32, 0.02, 0.52), Vector3(0, 0.0, 0), Color("1f1f1f"))
			else:
				var big: bool = p.get("cells", "") == "pack_big"
				var L := 0.5 if big else 0.4
				var st := [[-1.0, 0.13, 0.08 if big else 0.06, 0.0, 6.0], [1.0, 0.13, 0.08 if big else 0.06, 0.0, 6.0]]
				MK.mesh(n, MK.loft(st, L * 0.5, 24, 2), Vector3(0, 0.0, 0), MK.mat(col, 0.3, 0.4))
				MK.box(n, Vector3(0.18, 0.002, L * 0.6), Vector3(0, 0.081 if big else 0.061, 0), Color("ffd23f"))
				MK.cyl(n, 0.012, 0.12, Vector3(-0.04, 0.03, -L * 0.5 - 0.05), Color("d32f2f"), Vector3(90, 0, 0), 0.0, 8)
				MK.cyl(n, 0.012, 0.12, Vector3(0.04, 0.03, -L * 0.5 - 0.05), BLACK, Vector3(90, 0, 0), 0.0, 8)
		"interruttore":
			MK.box(n, Vector3(0.12, 0.06, 0.08), Vector3(0, 0.03, 0), col)
			MK.box(n, Vector3(0.03, 0.05, 0.03), Vector3(0.02, 0.08, 0), Color("eeeeee"))
		"scheda":
			_pcb(n, Vector3(0.24, 0.016, 0.3), col)
			MK.box(n, Vector3(0.08, 0.025, 0.08), Vector3(0, 0.03, 0.02), BLACK)
			MK.cyl(n, 0.025, 0.06, Vector3(0.08, 0.05, -0.08), Color("1e3a8a"), Vector3.ZERO, 0.3, 12)
			MK.box(n, Vector3(0.2, 0.04, 0.05), Vector3(0, 0.035, 0.12), Color("1976d2"))
			if p.get("brake", false):
				MK.box(n, Vector3(0.06, 0.05, 0.06), Vector3(-0.07, 0.04, -0.06), Color("9e9e9e"), 0.8)
		"chip":
			_pcb(n, Vector3(0.2, 0.016, 0.24), col)
			MK.box(n, Vector3(0.08, 0.02, 0.08), Vector3(0, 0.025, 0), BLACK)
			for i in 6:
				MK.box(n, Vector3(0.012, 0.03, 0.012), Vector3(-0.08 + i * 0.03, 0.03, -0.1), GOLD, 0.8)
			MK.box(n, Vector3(0.015, 0.01, 0.015), Vector3(0.07, 0.02, 0.08), Color("00e676"))
			if p.get("radio", false):
				MK.cyl(n, 0.006, 0.3, Vector3(0.08, 0.16, 0.08), Color("dddddd"), Vector3.ZERO, 0.8, 6)
		"sensore":
			_pcb(n, Vector3(0.12, 0.012, 0.1), col)
			match p["id"]:
				"se_ir":
					MK.cyl(n, 0.018, 0.03, Vector3(-0.03, 0.025, -0.04), BLACK, Vector3(90, 0, 0))
					MK.cyl(n, 0.018, 0.03, Vector3(0.03, 0.025, -0.04), Color("90caf9"), Vector3(90, 0, 0))
				"se_gyro":
					MK.box(n, Vector3(0.04, 0.012, 0.04), Vector3(0, 0.015, 0), BLACK)
				_:
					MK.cyl(n, 0.04, 0.008, Vector3(0, 0.02, 0), Color("e0e0e0"), Vector3.ZERO, 0.6)
		"smorzatore":
			MK.box(n, Vector3(0.02, 0.015, 0.22), Vector3(0, 0.01, 0), Color("444444"))
			var dr := 0.035 if p["id"] == "da_light" else 0.05
			for z in [-0.08, 0.08]:
				MK.cyl(n, dr, 0.06, Vector3(0, 0.04, z), col, Vector3.ZERO, 0.9)
		"alettone":
			var span := float(p["span"])
			var h := float(p["height"])
			var wc := body_col.darkened(0.4)
			if h > 0.0:
				for x in [-span * 0.3, span * 0.3]:
					MK.box(n, Vector3(0.02, h, 0.03), Vector3(x, h * 0.5 - 0.05, 0), Color("222222"))
				MK.mesh(n, MK.airfoil(span, float(p["chord"]), 0.12), Vector3(0, h - 0.05, 0), MK.mat(wc, 0.2, 0.4), Vector3(-8, 0, 0))
				for x in [-span * 0.5, span * 0.5]:
					MK.box(n, Vector3(0.012, 0.08, float(p["chord"]) * 1.1), Vector3(x, h - 0.05, 0), wc)
			else:
				MK.box(n, Vector3(span, 0.02, float(p["chord"])), Vector3(0, -0.06, 0), wc, 0.0, Vector3(-15, 0, 0))


static func _pcb(n: Node3D, size: Vector3, col: Color) -> void:
	MK.box(n, size, Vector3(0, size.y * 0.5, 0), col, 0.1)
	# fori di fissaggio
	for x in [-size.x * 0.4, size.x * 0.4]:
		for z in [-size.z * 0.4, size.z * 0.4]:
			MK.cyl(n, 0.008, size.y * 1.1, Vector3(x, size.y * 0.5, z), GOLD, Vector3.ZERO, 0.8, 8)


static func body_model(n: Node3D, p: Dictionary, length: float, col: Color, alpha := 1.0) -> void:
	var half := length * 0.5 * 1.02
	var bm := MK.mat(col, 0.25, 0.35, alpha)
	MK.mesh(n, MK.loft(p["stations"], half), Vector3.ZERO, bm)
	var cp: Array = p.get("canopy", [])
	if cp.size() == 5:
		var sph := SphereMesh.new()
		sph.radius = 1.0
		sph.height = 2.0
		sph.is_hemisphere = true
		var mi := MK.mesh(n, sph, Vector3(cp[0], float(cp[2]) - 0.005, float(cp[1]) * half), MK.mat(Color("0d1b2a"), 0.6, 0.15, maxf(alpha, 0.85)))
		mi.scale = Vector3(float(cp[3]) * 0.95, float(cp[3]) * 0.55, float(cp[4]) * 0.45)
	# fari e strisce
	if alpha >= 1.0:
		var front: Array = p["stations"][0]
		for x in [-0.12, 0.12]:
			MK.box(n, Vector3(0.06, 0.02, 0.02), Vector3(x * float(front[1]) / 0.3, float(front[2]) * 0.7, -half * 1.0 + 0.01), Color("fff59d"))
