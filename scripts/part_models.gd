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
	var fit := BL.body_fit(build)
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
				body_model(n, p, float(ch["length"]), body_col, body_alpha, fit)
			"alettone":
				# appoggiato sulla coda, anche se la scocca si è alzata
				n.position.y = maxf(n.position.y, deck + BL.body_top_at(fit, n.position.z) + 0.03)
				part_model(n, p, side, body_col)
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
			motor_model(n, p)
		"ingranaggi":
			MK.box(n, Vector3(0.36, 0.1, 0.12), Vector3(0, 0.05, 0), Color("2a2a2a"))
			MK.cyl(n, 0.08, 0.02, Vector3(0.19, 0.085, 0), col, Vector3(0, 0, 90), 0.0, 20)
			MK.cyl(n, 0.035, 0.03, Vector3(0.19, 0.085, -0.07), col.darkened(0.2), Vector3(0, 0, 90), 0.0, 12)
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


## Motori: stesso ingombro (25 x 20 x 17 mm circa), forme diverse per riconoscerli.
## L'asse è lungo x, il centro dell'albero a 0.085 sopra l'aggancio.
static func motor_model(n: Node3D, p: Dictionary) -> void:
	var col := Color(p.get("color", "888888"))
	var cy := 0.085
	var axis := Vector3(0, 0, 90)
	var top := cy + 0.08
	match p.get("shape", "flat"):
		"flat":
			# lattina classica coi fianchi piatti e tappo di plastica bianco
			var can := MK.cyl(n, 0.1, 0.22, Vector3(0.015, cy, 0), SILVER, axis, 0.85)
			can.scale = Vector3(0.78, 1, 1)
			var band := MK.cyl(n, 0.102, 0.07, Vector3(0.04, cy, 0), col, axis, 0.3)
			band.scale = Vector3(0.78, 1, 1)
			var cap := MK.cyl(n, 0.09, 0.05, Vector3(-0.115, cy, 0), Color("ece7da"), axis, 0.0)
			cap.scale = Vector3(0.78, 1, 1)
			top = cy + 0.078
		"square":
			# corpo squadrato a spigoli smussati, alette di raffreddamento sopra
			var rr := 0.025
			MK.box(n, Vector3(0.23, 0.15, 0.17 - rr * 2), Vector3(0.01, cy, 0), col, 0.5)
			MK.box(n, Vector3(0.23, 0.15 - rr * 2, 0.17), Vector3(0.01, cy, 0), col, 0.5)
			for y in [-0.075 + rr, 0.075 - rr]:
				for z in [-0.085 + rr, 0.085 - rr]:
					MK.cyl(n, rr, 0.23, Vector3(0.01, cy + y, z), col, axis, 0.5, 12)
			for i in 4:
				MK.box(n, Vector3(0.018, 0.012, 0.15), Vector3(-0.06 + i * 0.045, cy + 0.08, 0), col.lightened(0.25), 0.6)
			MK.box(n, Vector3(0.04, 0.13, 0.15), Vector3(-0.12, cy, 0), Color("2b2b2b"))
			top = cy + 0.086
		"vented":
			# lattina nera con prese d'aria e campana rossa
			var can := MK.cyl(n, 0.095, 0.22, Vector3(0.015, cy, 0), Color("1c1c1c"), axis, 0.6)
			can.scale = Vector3(0.82, 1, 1)
			var bell := MK.cyl(n, 0.097, 0.06, Vector3(0.1, cy, 0), col, axis, 0.4)
			bell.scale = Vector3(0.82, 1, 1)
			for z in [-0.096, 0.096]:
				for i in 3:
					MK.box(n, Vector3(0.035, 0.022, 0.006), Vector3(-0.05 + i * 0.05, cy, z), Color("5a5a5a"), 0.2)
			var cap := MK.cyl(n, 0.085, 0.05, Vector3(-0.115, cy, 0), col.darkened(0.3), axis, 0.2)
			cap.scale = Vector3(0.82, 1, 1)
			top = cy + 0.078
		"finned":
			# nucleo dorato con anelli dissipatori
			var core := MK.cyl(n, 0.075, 0.24, Vector3(0.005, cy, 0), col.darkened(0.15), axis, 0.9)
			core.scale = Vector3(0.95, 1, 1)
			for i in 7:
				var fin := MK.cyl(n, 0.098, 0.012, Vector3(-0.09 + i * 0.03, cy, 0), col, axis, 0.85)
				fin.scale = Vector3(0.82, 1, 1)
			MK.cyl(n, 0.08, 0.03, Vector3(-0.125, cy, 0), Color("333333"), axis, 0.2)
			top = cy + 0.08
		"round":
			# tutto tondo e più lungo, fasce argento e tappo in ottone
			MK.cyl(n, 0.085, 0.24, Vector3(0.005, cy, 0), col, axis, 0.4)
			for x in [-0.06, 0.07]:
				MK.cyl(n, 0.087, 0.018, Vector3(x, cy, 0), SILVER, axis, 0.9)
			MK.cyl(n, 0.07, 0.04, Vector3(-0.13, cy, 0), Color("b5913a"), axis, 0.8)
			top = cy + 0.085
		"hex":
			# lattina esagonale con ventola posteriore
			var hexc := MK.cyl(n, 0.098, 0.22, Vector3(0.015, cy, 0), col, axis, 0.7, 6)
			hexc.rotate_object_local(Vector3.UP, deg_to_rad(30))
			hexc.scale = Vector3(0.88, 1, 1)
			MK.cyl(n, 0.075, 0.035, Vector3(-0.115, cy, 0), Color("1a1a1a"), axis, 0.2)
			for i in 6:
				var blade := MK.box(n, Vector3(0.012, 0.11, 0.022), Vector3(-0.137, cy, 0), Color("9e9e9e"), 0.6)
				blade.rotation_degrees = Vector3(i * 30.0, 0, 0)
			top = cy + 0.086
	# albero e morsetti, uguali per tutti
	var shaft := MK.cyl(n, 0.012, 0.42, Vector3(0, cy, 0), SILVER, axis, 0.9, 8)
	shaft.name = "shaft"
	for z in [-0.04, 0.04]:
		MK.box(n, Vector3(0.02, 0.04, 0.015), Vector3(-0.15, cy + 0.05, z), COPPER, 0.8)
	# sigla stampata sopra
	var lab := Label3D.new()
	lab.text = str(p.get("code", ""))
	lab.font_size = 48
	lab.outline_size = 0
	lab.pixel_size = 0.0011
	lab.modulate = Color("ffffff") if p.get("shape", "") != "flat" else Color("222222")
	lab.position = Vector3(0.02, top + 0.003, 0)
	lab.rotation_degrees = Vector3(-90, 0, 0)
	lab.double_sided = false
	n.add_child(lab)


static func _pcb(n: Node3D, size: Vector3, col: Color) -> void:
	MK.box(n, size, Vector3(0, size.y * 0.5, 0), col, 0.1)
	# fori di fissaggio
	for x in [-size.x * 0.4, size.x * 0.4]:
		for z in [-size.z * 0.4, size.z * 0.4]:
			MK.cyl(n, 0.008, size.y * 1.1, Vector3(x, size.y * 0.5, z), GOLD, Vector3.ZERO, 0.8, 8)


static func body_model(n: Node3D, p: Dictionary, length: float, col: Color, alpha := 1.0, fit := {}) -> void:
	var half := length * 0.5 * 1.02
	var bm := MK.mat(col, 0.25, 0.35, alpha)
	var stations: Array = fit["stations"] if fit.has("stations") else p["stations"]
	MK.mesh(n, MK.loft(stations, half), Vector3.ZERO, bm)
	var cp: Array = p.get("canopy", [])
	if cp.size() == 5:
		var sph := SphereMesh.new()
		sph.radius = 1.0
		sph.height = 2.0
		sph.is_hemisphere = true
		var cy := float(cp[2]) - 0.005 + float(fit.get("canopy_dy", 0.0))
		var mi := MK.mesh(n, sph, Vector3(cp[0], cy, float(cp[1]) * half), MK.mat(Color("0d1b2a"), 0.6, 0.15, maxf(alpha, 0.85)))
		mi.scale = Vector3(float(cp[3]) * 0.95, float(cp[3]) * 0.55, float(cp[4]) * 0.45)
	# fari e strisce
	if alpha >= 1.0:
		var front: Array = stations[0]
		for x in [-0.12, 0.12]:
			MK.box(n, Vector3(0.06, 0.02, 0.02), Vector3(x * float(front[1]) / 0.3, float(front[2]) * 0.7, -half * 1.0 + 0.01), Color("fff59d"))
