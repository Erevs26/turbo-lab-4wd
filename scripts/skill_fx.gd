extends Node3D
## Effetti grafici delle mosse in gara (3D): fiamma del razzo, cavo dell'argano, ali di vetro,
## buco nero del varco sicuro, onda d'urto e fulmini del corto circuito.
## Legge lo stato delle macchine (race_car.gd) e i colpi singoli in c.fx_shots.

var cars: Array = []
var nodes: Dictionary = {}       # macchina -> Node3D (holder della macchina nella vista)
var per_car := {}                # macchina -> {"flame", "cable", "wings", "hole"}
var bursts: Array = []           # effetti a tempo: {"node", "t", "len", "kind", ...}
var _mats := {}


func setup(p_cars: Array, p_nodes: Dictionary) -> void:
	cars = p_cars
	nodes = p_nodes


func _mat(col: Color, add := true) -> StandardMaterial3D:
	var key := str(col) + str(add)
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.disable_fog = true
	m.albedo_color = col
	if add:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_mats[key] = m
	return m


func _own_mat(col: Color, add := true) -> StandardMaterial3D:
	var m: StandardMaterial3D = _mat(col, add).duplicate()
	return m


func update(delta: float) -> void:
	for c in cars:
		var h: Node3D = nodes.get(c)
		if h == null:
			continue
		var pc: Dictionary = per_car.get(c, {})
		if pc.is_empty():
			pc = _make_car_fx(h)
			per_car[c] = pc
		var running: bool = c.state == 0
		# fiamma del razzo e della partenza lampo
		var flame: Node3D = pc["flame"]
		var fl_on: bool = running and c.special_t > 0.0 and (c.skill == "razzo" or c.skill == "partenza")
		flame.visible = fl_on
		if fl_on:
			var k := 0.8 + 0.35 * sin(Time.get_ticks_msec() * 0.05 + h.get_instance_id())
			flame.scale = Vector3(1.0, 1.0, k * (1.4 if c.skill == "razzo" else 1.0))
		# ali di vetro pronte o in volo
		var wings: Node3D = pc["wings"]
		wings.visible = running and (c.ali_armed > 0.0 or c.ali_jump)
		if wings.visible:
			var flap := 0.12 * sin(Time.get_ticks_msec() * 0.012) if c.ali_jump else 0.0
			(wings.get_child(0) as Node3D).rotation.z = 0.15 + flap
			(wings.get_child(1) as Node3D).rotation.z = -0.15 - flap
		# cavo dell'argano
		var cable: MeshInstance3D = pc["cable"]
		var tow = c.tow
		cable.visible = running and tow != null and nodes.has(tow)
		if cable.visible:
			var a := h.global_position + Vector3(0, 0.12, 0)
			var b: Vector3 = (nodes[tow] as Node3D).global_position + Vector3(0, 0.12, 0)
			var d := a.distance_to(b)
			if d > 0.05:
				cable.global_transform = Transform3D(Basis.looking_at(b - a, Vector3.UP), (a + b) * 0.5)
				cable.scale = Vector3(1, 1, d)
		# buco nero del varco sicuro: due vortici ai lati finché ci sono passaggi
		var hole: Node3D = pc["hole"]
		hole.visible = running and c.varco_t > 0.0 and c.varco_uses > 0
		if hole.visible:
			hole.rotation.y = 0.0
			for k2 in hole.get_child_count():
				var ring := hole.get_child(k2) as Node3D
				ring.rotate_object_local(Vector3.FORWARD, delta * (5.0 + k2 * 2.0))
		# colpi singoli
		while not c.fx_shots.is_empty():
			var shot: Array = c.fx_shots.pop_front()
			_shot(c, h, str(shot[0]), shot[1])
	_update_bursts(delta)


func _make_car_fx(h: Node3D) -> Dictionary:
	# fiamma: due coni additivi dietro la macchina
	var flame := Node3D.new()
	h.add_child(flame)
	for k in 2:
		var cone := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.0
		cm.bottom_radius = 0.07 if k == 0 else 0.045
		cm.height = 0.55 if k == 0 else 0.35
		cm.radial_segments = 10
		cone.mesh = cm
		cone.material_override = _mat(Color(1.0, 0.5, 0.12, 0.75) if k == 0 else Color(1.0, 0.95, 0.6, 0.9))
		cone.rotation.x = -PI * 0.5      # punta all'indietro (+Z)
		cone.position = Vector3(0, 0.1, 0.42 + cm.height * 0.5)
		flame.add_child(cone)
	flame.visible = false
	# ali di vetro: due lastre azzurre trasparenti
	var wings := Node3D.new()
	h.add_child(wings)
	for sd in [-1.0, 1.0]:
		var piv := Node3D.new()
		piv.position = Vector3(sd * 0.16, 0.16, 0.02)
		wings.add_child(piv)
		var w := MeshInstance3D.new()
		var pm := PrismMesh.new()
		pm.size = Vector3(0.62, 0.02, 0.36)
		w.mesh = pm
		w.material_override = _mat(Color(0.62, 0.9, 1.0, 0.45))
		w.position = Vector3(sd * 0.3, 0, 0.05)
		w.rotation.y = sd * 0.25
		piv.add_child(w)
	wings.visible = false
	# cavo (un cilindro sottile allungato su Z)
	var cable := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.018, 0.018, 1.0)
	cable.mesh = bm
	cable.material_override = _mat(Color(1.0, 0.85, 0.3, 0.95), false)
	cable.top_level = true
	h.add_child(cable)
	cable.visible = false
	# buco nero: disco scuro con anelli viola che girano, ai due lati della macchina
	var hole := Node3D.new()
	h.add_child(hole)
	for sd in [-1.0, 1.0]:
		var v := Node3D.new()
		v.position = Vector3(sd * 0.55, 0.22, -0.25)
		v.rotation.y = sd * PI * 0.5
		hole.add_child(v)
		var disc := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.26
		cyl.bottom_radius = 0.26
		cyl.height = 0.01
		disc.mesh = cyl
		disc.rotation.x = PI * 0.5
		disc.material_override = _mat(Color(0.02, 0.0, 0.05, 0.92), false)
		v.add_child(disc)
		for r in 2:
			var ring := MeshInstance3D.new()
			var tm := TorusMesh.new()
			tm.inner_radius = 0.26 + r * 0.07
			tm.outer_radius = 0.31 + r * 0.08
			tm.rings = 24
			ring.mesh = tm
			ring.rotation.x = PI * 0.5
			ring.material_override = _mat(Color(0.7, 0.4, 1.0, 0.95 - r * 0.3))
			ring.scale = Vector3(1, 1, 0.6 + r * 0.25)
			v.add_child(ring)
	hole.visible = false
	return {"flame": flame, "wings": wings, "cable": cable, "hole": hole}


func _shot(c, h: Node3D, kind: String, target) -> void:
	match kind:
		"onda":
			var mi := MeshInstance3D.new()
			var tm := TorusMesh.new()
			tm.inner_radius = 0.9
			tm.outer_radius = 1.0
			tm.rings = 48
			mi.mesh = tm
			mi.material_override = _own_mat(Color(0.36, 0.88, 1.0, 0.8))
			add_child(mi)
			mi.global_position = h.global_position + Vector3(0, 0.12, 0)
			bursts.append({"node": mi, "t": 0.0, "len": 0.7, "kind": "onda"})
		"corto":
			if target == null or not nodes.has(target):
				return
			var bolt := Node3D.new()
			add_child(bolt)
			for k in 7:
				var seg := MeshInstance3D.new()
				var bm := BoxMesh.new()
				bm.size = Vector3(0.03, 0.03, 1.0)
				seg.mesh = bm
				seg.material_override = _mat(Color(0.75, 1.0, 0.3, 0.95))
				bolt.add_child(seg)
			bursts.append({"node": bolt, "t": 0.0, "len": 0.45, "kind": "corto", "from": h, "to": nodes[target]})
		"varco", "ali":
			var mi2 := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 0.4
			sm.height = 0.8
			mi2.mesh = sm
			var col := Color(0.5, 0.25, 1.0, 0.6) if kind == "varco" else Color(0.6, 0.9, 1.0, 0.5)
			mi2.material_override = _own_mat(col)
			add_child(mi2)
			mi2.global_position = h.global_position + Vector3(0, 0.15, 0)
			bursts.append({"node": mi2, "t": 0.0, "len": 0.5, "kind": "puff"})
		"argano":
			pass   # il cavo si vede finché si è agganciati


func _update_bursts(delta: float) -> void:
	for b in bursts.duplicate():
		b["t"] += delta
		var p: float = b["t"] / b["len"]
		var n: Node3D = b["node"]
		if p >= 1.0 or not is_instance_valid(n):
			if is_instance_valid(n):
				n.queue_free()
			bursts.erase(b)
			continue
		match str(b["kind"]):
			"onda":
				n.scale = Vector3.ONE * (0.3 + p * 3.2)
				((n as MeshInstance3D).material_override as StandardMaterial3D).albedo_color.a = 0.8 * (1.0 - p)
			"puff":
				n.scale = Vector3.ONE * (0.5 + p * 1.8)
				((n as MeshInstance3D).material_override as StandardMaterial3D).albedo_color.a = 0.6 * (1.0 - p)
			"corto":
				var fr: Node3D = b["from"]
				var to: Node3D = b["to"]
				if not is_instance_valid(fr) or not is_instance_valid(to):
					continue
				var a := fr.global_position + Vector3(0, 0.25, 0)
				var z := to.global_position + Vector3(0, 0.2, 0)
				var pts := [a]
				var cnt := n.get_child_count()
				for k in range(1, cnt):
					var q := a.lerp(z, float(k) / cnt)
					q += Vector3(randf_range(-0.12, 0.12), randf_range(-0.08, 0.16), randf_range(-0.12, 0.12))
					pts.append(q)
				pts.append(z)
				for k in cnt:
					var s := n.get_child(k) as MeshInstance3D
					var p0: Vector3 = pts[k]
					var p1: Vector3 = pts[k + 1]
					var d := p0.distance_to(p1)
					if d < 0.001:
						continue
					s.global_transform = Transform3D(Basis.looking_at(p1 - p0, Vector3.UP), (p0 + p1) * 0.5)
					s.scale = Vector3(1, 1, d)
				n.visible = fmod(b["t"] * 30.0, 2.0) < 1.4
