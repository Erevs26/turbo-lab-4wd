extends RefCounted
## Costruisce il modello 3D della macchina con forme semplici, in base ai pezzi montati.

static var _mats := {}


static func mat(col: Color, metal := 0.0, rough := 0.6) -> StandardMaterial3D:
	var key := "%s_%s_%s" % [col.to_html(), metal, rough]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.metallic = metal
	m.roughness = rough
	_mats[key] = m
	return m


static func box(parent: Node3D, size: Vector3, pos: Vector3, col: Color, metal := 0.0, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	mi.mesh = m
	mi.material_override = mat(col, metal)
	mi.position = pos
	mi.rotation_degrees = rot
	parent.add_child(mi)
	return mi


static func cyl(parent: Node3D, r: float, h: float, pos: Vector3, col: Color, rot := Vector3.ZERO, metal := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := CylinderMesh.new()
	m.top_radius = r
	m.bottom_radius = r
	m.height = h
	m.radial_segments = 24
	mi.mesh = m
	mi.material_override = mat(col, metal)
	mi.position = pos
	mi.rotation_degrees = rot
	parent.add_child(mi)
	return mi


## La macchina guarda verso -Z. Lunghezza circa 1,6 unità.
static func build(root: Node3D, eq: Dictionary, body_col: Color) -> void:
	for c in root.get_children():
		c.queue_free()
	var car := Node3D.new()
	root.add_child(car)

	var tire: String = eq.get("gomme", "w_std")
	var wheel_r := 0.18
	var tire_col := Color("1c1c1c")
	match tire:
		"w_hard":
			wheel_r = 0.15
			tire_col = Color("3a3a3a")
		"w_big":
			wheel_r = 0.23
		"w_sponge":
			wheel_r = 0.19
			tire_col = Color("d35400")
		"w_soft":
			tire_col = Color("101010")

	var chassis: String = eq.get("telaio", "t_std")
	var cy := wheel_r - 0.03
	var chassis_col := Color("2b2b2b")
	if chassis == "t_low":
		cy = wheel_r - 0.07
		chassis_col = Color("444444")
	elif chassis == "t_lite":
		chassis_col = Color("1f2a36")

	# Telaio
	box(car, Vector3(0.72, 0.05, 1.5), Vector3(0, cy, 0), chassis_col)
	# Ruote
	for x in [-0.43, 0.43]:
		for z in [-0.52, 0.52]:
			cyl(car, wheel_r, 0.13, Vector3(x, wheel_r, z), tire_col, Vector3(0, 0, 90))
			cyl(car, wheel_r * 0.55, 0.135, Vector3(x, wheel_r, z), Color("e0e0e0"), Vector3(0, 0, 90), 0.6)

	# Batteria (visibile dai lati)
	var batt_col := Color("c9a227")
	match eq.get("batteria", "b_alk"):
		"b_nimh":
			batt_col = Color("2e7dd1")
		"b_li":
			batt_col = Color("7b1fa2")
	box(car, Vector3(0.5, 0.06, 0.32), Vector3(0, cy + 0.05, 0.12), batt_col)

	# Motore posteriore
	var motor_col := Color("9e9e9e")
	match eq.get("motore", "m_base"):
		"m_torque":
			motor_col = Color("1e63c4")
		"m_rev":
			motor_col = Color("d32f2f")
		"m_sprint":
			motor_col = Color("f2b134")
	cyl(car, 0.075, 0.24, Vector3(0, cy + 0.08, 0.64), motor_col, Vector3(0, 0, 90), 0.7)

	# Carrozzeria
	var aero: String = eq.get("alettone", "a_none")
	var by := cy + 0.14
	box(car, Vector3(0.58, 0.17, 0.92), Vector3(0, by, 0.02), body_col)
	var nose_len := 0.46 if aero != "a_low" else 0.62
	box(car, Vector3(0.54, 0.06, nose_len), Vector3(0, cy + 0.08, -0.46 - nose_len * 0.5 + 0.1), body_col, 0.0, Vector3(12, 0, 0))
	for x in [-0.34, 0.34]:
		box(car, Vector3(0.12, 0.11, 0.62), Vector3(x, cy + 0.1, 0.05), body_col.darkened(0.15))
	# Abitacolo
	box(car, Vector3(0.3, 0.1, 0.34), Vector3(0, by + 0.12, -0.08), Color("101820"), 0.3)

	# Chip di bordo
	var pcb := Color("1b7f3b")
	var chip: String = eq.get("elettronica", "e_base")
	if chip != "e_base":
		pcb = Color("1e4fa8")
	box(car, Vector3(0.18, 0.02, 0.14), Vector3(0, by + 0.095, 0.25), pcb)
	box(car, Vector3(0.07, 0.025, 0.07), Vector3(0, by + 0.11, 0.25), Color("111111"))
	if chip == "e_radio":
		cyl(car, 0.008, 0.35, Vector3(0.2, by + 0.25, 0.35), Color("dddddd"), Vector3.ZERO, 0.8)

	# Rullini guida
	var roller: String = eq.get("rullini", "r_plastic")
	var roll_col := Color("f0f0f0") if roller == "r_plastic" else Color("c0c6cc")
	var metal := 0.0 if roller == "r_plastic" else 0.8
	for z in [-0.82, 0.8]:
		box(car, Vector3(0.9, 0.03, 0.08), Vector3(0, cy, z), chassis_col)
		for x in [-0.46, 0.46]:
			cyl(car, 0.06, 0.05, Vector3(x, cy + 0.02, z), roll_col, Vector3.ZERO, metal)
			if roller == "r_double":
				cyl(car, 0.06, 0.05, Vector3(x, cy + 0.09, z), roll_col, Vector3.ZERO, metal)

	# Smorzatori di massa
	var damp: String = eq.get("smorzatori", "d_none")
	if damp != "d_none":
		var dr := 0.045 if damp == "d_light" else 0.06
		for x in [-0.42, 0.42]:
			cyl(car, dr, 0.09, Vector3(x, cy + 0.06, -0.2), Color("d4af37"), Vector3.ZERO, 0.9)
			if damp == "d_heavy":
				cyl(car, dr, 0.09, Vector3(x, cy + 0.06, 0.32), Color("d4af37"), Vector3.ZERO, 0.9)

	# Alettone
	var wing_col := body_col.darkened(0.35)
	match aero:
		"a_small":
			for x in [-0.18, 0.18]:
				box(car, Vector3(0.03, 0.12, 0.03), Vector3(x, by + 0.12, 0.55), Color("222222"))
			box(car, Vector3(0.52, 0.025, 0.15), Vector3(0, by + 0.19, 0.58), wing_col)
		"a_big":
			for x in [-0.22, 0.22]:
				box(car, Vector3(0.03, 0.2, 0.03), Vector3(x, by + 0.16, 0.56), Color("222222"))
			box(car, Vector3(0.7, 0.03, 0.22), Vector3(0, by + 0.27, 0.6), wing_col, 0.0, Vector3(-10, 0, 0))
			for x in [-0.35, 0.35]:
				box(car, Vector3(0.02, 0.1, 0.24), Vector3(x, by + 0.25, 0.6), wing_col)
		"a_low":
			box(car, Vector3(0.6, 0.02, 0.22), Vector3(0, by + 0.095, 0.42), wing_col)
