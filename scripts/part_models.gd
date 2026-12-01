extends RefCounted
## Modelli 3D dei pezzi e della macchina montata.

const MK = preload("res://scripts/mesh_kit.gd")
const BL = preload("res://scripts/build_logic.gd")
const BS = preload("res://scripts/body_shape.gd")
const Look = preload("res://scripts/look.gd")

const COPPER := Color("c8873a")
const GOLD := Color("d4af37")
const SILVER := Color("c7ccd1")
const BLACK := Color("161616")
const INSIDE := ["motore", "ingranaggi", "batteria", "interruttore", "scheda", "chip", "sensore"]


## Costruisce tutta la macchina. Ogni pezzo è un Node3D chiamato come il suo aggancio.
## I pezzi con un modello realistico in res://models (generati con Blender) usano quello,
## gli altri il modello costruito dal codice.
## look: {"finish": "lucido", "livery": [...], "lights": true}
static func build_car(root: Node3D, build: Dictionary, body_col: Color, show_body := true, body_alpha := 1.0, look := {}) -> void:
	for c in root.get_children():
		root.remove_child(c)
		c.queue_free()
	var ch := BL.chassis(build)
	if ch.is_empty():
		return
	var deck := BL.deck_y(build)
	var length := float(ch["length"])
	var cn := Node3D.new()
	cn.name = "chassis"
	root.add_child(cn)
	var chm := _model("chassis", ch["id"])
	if chm:
		chm.position.y = deck
		_skin(chm, {"chassis": _std(Color(ch["color"]), 0.0, 0.5)})
		cn.add_child(chm)
	else:
		chassis_model(cn, ch, deck)
	var fit := BL.body_fit(build)
	var finish := str(look.get("finish", "lucido"))
	var body_id := str(build["mounts"].get("body", ""))
	# sotto una carrozzeria vera e piena i pezzi interni non si vedono: non si disegnano
	var hide_inside := show_body and body_alpha >= 1.0 and body_id != "" and ResourceLoader.exists("res://models/bodies/%s.glb" % body_id)
	for m in build["mounts"]:
		if m == "chassis":
			continue
		var p := BL.part(build["mounts"][m])
		if p.is_empty():
			continue
		if (p["cat"] == "carrozzeria" or p["cat"] == "alettone") and not show_body:
			continue
		if hide_inside and p["cat"] in INSIDE:
			continue
		var n := Node3D.new()
		n.name = m
		n.position = BL.world_pos(build, m)
		root.add_child(n)
		var side := -1.0 if n.position.x < 0 else 1.0
		match p["cat"]:
			"carrozzeria":
				n.position.y = deck
				var bm := _model("bodies", p["id"])
				if bm:
					bm.scale = Vector3(1, 1, length / 1.5)
					_paint_model(bm, body_col, body_alpha, finish)
					n.add_child(bm)
				else:
					body_model(n, p, length, body_col, body_alpha, fit, finish)
				if body_alpha >= 1.0:
					_body_details(root, n, p, fit, length, look.get("lights", true), bm)
			"alettone":
				var wm := _model("wings", p["id"])
				if wm and _tail_height(body_id, n.position.z, length) > 0.0:
					n.position.y = deck + _tail_height(body_id, n.position.z, length) + 0.02
					_skin(wm, {"paint_dark": _std(body_col.darkened(0.35), 0.2, 0.3, true)})
					n.add_child(wm)
				else:
					# appoggiato sulla coda, anche se la scocca si è alzata
					n.position.y = maxf(n.position.y, deck + BL.body_top_at(fit, n.position.z) + 0.03)
					part_model(n, p, side, body_col)
			"gomme":
				# la ruota gira attorno al suo asse: tutto dentro un nodo "spin"
				var spin := Node3D.new()
				spin.name = "spin"
				n.add_child(spin)
				var tm := _model("tires", p["id"])
				if tm:
					if side > 0.0:
						tm.scale = Vector3(-1, 1, 1)
					_skin(tm, {"rim": _std(Color(p.get("rim", "e0e0e0")), 0.6, 0.3)})
					spin.add_child(tm)
				else:
					part_model(spin, p, side, body_col)
			"rullini":
				var rm := _model("rollers", p["id"])
				if rm:
					_skin(rm, {})
					n.add_child(rm)
				else:
					part_model(n, p, side, body_col)
			_:
				part_model(n, p, side, body_col)
	if show_body and body_alpha >= 1.0 and look.has("livery"):
		Look.apply_livery(root, look["livery"])


# ---------------------------------------------------------------- modelli da Blender

static var _scenes := {}
static var _meta := {}
static var _mats := {}


## Istanza del modello res://models/<kind>/<id>.glb, o null se non c'è.
static func _model(kind: String, id: String) -> Node3D:
	var key := kind + "/" + id
	if not _scenes.has(key):
		var path := "res://models/%s/%s.glb" % [kind, id]
		_scenes[key] = load(path) if ResourceLoader.exists(path) else null
	var ps: PackedScene = _scenes[key]
	return ps.instantiate() as Node3D if ps else null


## Altezza della coda della carrozzeria (per l'alettone), dal file meta.json di Blender.
static func _tail_height(body_id: String, z: float, length: float) -> float:
	if _meta.is_empty():
		var f := FileAccess.open("res://models/bodies/meta.json", FileAccess.READ)
		if f:
			var d = JSON.parse_string(f.get_as_text())
			_meta = d if typeof(d) == TYPE_DICTIONARY else {"_": {}}
		else:
			_meta = {"_": {}}
	if not _meta.has(body_id):
		return -1.0
	var tails: Dictionary = _meta[body_id]["tail"]
	var zn := z / (0.735 * length / 1.5)
	var best := -1.0
	var bd := 1e9
	for k in tails:
		if absf(float(k) - zn) < bd:
			bd = absf(float(k) - zn)
			best = float(tails[k])
	return best


## Materiale standard che usa le ombre "cotte" nei colori dei vertici.
static func _std(col: Color, metal := 0.0, rough := 0.5, coat := false, emit := 0.0) -> StandardMaterial3D:
	var key := "%s_%.2f_%.2f_%s_%.1f" % [col.to_html(), metal, rough, coat, emit]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.metallic = metal
	m.roughness = rough
	if coat:
		m.clearcoat_enabled = true
		m.clearcoat = 0.8
		m.clearcoat_roughness = 0.08
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = emit
	_mats[key] = m
	return m


static func _default_mats() -> Dictionary:
	return {
		"trim": _std(Color("0b0b0d"), 0.0, 0.55),
		"chrome": _std(Color("d9dce0"), 1.0, 0.12),
		"bearing": _std(Color("9fa5ab"), 0.9, 0.25),
		"rubber": _std(Color("121212"), 0.0, 0.85),
		"sponge": _std(Color("c9561a"), 0.0, 0.95),
		"rim": _std(Color("e0e0e0"), 0.6, 0.3),
		"chassis": _std(Color("222222"), 0.0, 0.5),
		"frp": _std(Color("17181b"), 0.2, 0.35, true),
		"plastic_white": _std(Color("ecebe6"), 0.0, 0.45),
		"plastic_blue": _std(Color("1e55c8"), 0.0, 0.4),
		"paint_dark": _std(Color("444444"), 0.2, 0.3, true),
	}


## Sostituisce i materiali del modello per nome (quelli in "over" hanno la precedenza).
static func _skin(node: Node, over: Dictionary) -> void:
	var defs := _default_mats()
	for k in over:
		defs[k] = over[k]
	for mi in node.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (mi as MeshInstance3D).mesh
		for i in mesh.get_surface_count():
			var sm := mesh.surface_get_material(i)
			var nm := sm.resource_name if sm else ""
			nm = nm.get_slice(".", 0)
			if defs.has(nm):
				(mi as MeshInstance3D).set_surface_override_material(i, defs[nm])


## Vernice della carrozzeria: colore scelto, finitura, vetri, fari e fanali.
static func _paint_model(node: Node3D, col: Color, alpha: float, finish: String) -> void:
	var paint := Look.paint_material(finish, alpha)
	paint.albedo_color = Color(col, alpha)
	var over := {"paint": paint, "glass": BS._glass(),
		"light_head": _std(Color("fff8ea"), 0.0, 0.1, false, 1.5),
		"light_tail": StandardMaterial3D.new()}
	var tail: StandardMaterial3D = over["light_tail"]
	tail.albedo_color = Color("7a0d0d")
	tail.vertex_color_use_as_albedo = true
	tail.emission_enabled = true
	tail.emission = Color("ff1a1a")
	tail.emission_energy_multiplier = 0.8
	over["light_head"] = _std(Color("fff8ea"), 0.0, 0.1, false, 1.5).duplicate()
	_skin(node, over)
	node.set_meta("tail_mat", tail)
	node.set_meta("head_mat", over["light_head"])
	if alpha < 1.0:
		for mi in node.find_children("*", "MeshInstance3D", true, false):
			var mesh: Mesh = (mi as MeshInstance3D).mesh
			for i in mesh.get_surface_count():
				var m := (mi as MeshInstance3D).get_active_material(i)
				if m is StandardMaterial3D and m != paint:
					var t := (m as StandardMaterial3D).duplicate() as StandardMaterial3D
					t.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
					t.albedo_color.a = alpha
					(mi as MeshInstance3D).set_surface_override_material(i, t)
	var shell := node.find_child("shell", true, false) as MeshInstance3D
	if shell:
		shell.layers = 1 | (1 << (Look.BODY_LAYER - 1))


## Fanali, luci di stop e scarichi del turbo sulla coda della scocca.
## Con un modello di Blender i fari ci sono già: si prendono i suoi materiali.
static func _body_details(root: Node3D, n: Node3D, p: Dictionary, fit: Dictionary, length: float, lights: bool, model: Node3D = null) -> void:
	var ctx: Dictionary = fit["ctx"] if fit.has("ctx") else BS.default_ctx(length)
	var half: float = ctx["half"]
	var deck := n.position.y
	var fx := Node3D.new()
	fx.name = "fx"
	root.add_child(fx)
	var head: StandardMaterial3D
	var tail: StandardMaterial3D
	if model:
		head = model.get_meta("head_mat")
		tail = model.get_meta("tail_mat")
		head.emission_energy_multiplier = 2.5 if lights else 0.6
	else:
		var zf := -half + 0.05
		var zr := half - 0.04
		var wf := BS.width(p, ctx, zf)
		var wr := BS.width(p, ctx, zr)
		head = StandardMaterial3D.new()
		head.albedo_color = Color("fffaf0")
		head.emission_enabled = true
		head.emission = Color("fff3d6")
		head.emission_energy_multiplier = 2.5 if lights else 0.4
		tail = StandardMaterial3D.new()
		tail.albedo_color = Color("7a0d0d")
		tail.emission_enabled = true
		tail.emission = Color("ff1a1a")
		tail.emission_energy_multiplier = 0.8
		for sx in [-1.0, 1.0]:
			var xh: float = sx * wf * 0.62
			var h := MK.box(fx, Vector3(0.1, 0.035, 0.03), Vector3(xh, deck + BS.height(p, ctx, xh, zf) - 0.02, zf - 0.012), Color.WHITE)
			h.material_override = head
			var xt: float = sx * wr * 0.6
			var tl := MK.box(fx, Vector3(0.12, 0.035, 0.025), Vector3(xt, deck + BS.height(p, ctx, xt, zr) - 0.03, zr + 0.012), Color.WHITE)
			tl.material_override = tail
	for sx in [-1.0, 1.0]:
		# terminale del turbo cromato sotto la coda
		var ex := MK.cyl(fx, 0.016, 0.05, Vector3(sx * 0.12, deck + 0.045, half + 0.01), SILVER, Vector3(90, 0, 0), 1.0, 14)
		ex.name = "exhaust_%s" % ("l" if sx < 0 else "r")
	fx.set_meta("tail_mat", tail)
	fx.set_meta("head_mat", head)
	fx.set_meta("exhaust_z", half + 0.04)
	fx.set_meta("exhaust_y", deck + 0.045)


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
			# battistrada: tasselli in rilievo (si vede la ruota girare)
			var tread := Color(p.get("color", "1c1c1c")).darkened(0.25)
			for k in 18:
				var a := TAU * k / 18.0
				var lug := MK.box(n, Vector3(w * 0.85, 0.006, r * 0.2), Vector3(side * 0.02, cos(a) * r * 0.975, sin(a) * r * 0.975), tread)
				lug.rotation.x = a
			# cerchio con razze
			var rim_col := Color(p.get("rim", "e0e0e0"))
			MK.cyl(n, r * 0.56, w * 0.7, Vector3(side * 0.02, 0, 0), rim_col.darkened(0.55), Vector3(0, 0, 90), 0.3)
			MK.cyl(n, r * 0.5, 0.01, Vector3(side * (0.02 + w * 0.36), 0, 0), rim_col.darkened(0.2), Vector3(0, 0, 90), 0.6)
			for k in 5:
				var a := TAU * k / 5.0
				var sp := MK.box(n, Vector3(0.012, r * 0.42, r * 0.11), Vector3(side * (0.026 + w * 0.36), cos(a) * r * 0.24, sin(a) * r * 0.24), rim_col, 0.7)
				sp.rotation.x = a
			MK.cyl(n, r * 0.16, w * 1.05, Vector3(side * 0.02, 0, 0), SILVER, Vector3(0, 0, 90), 0.9, 12)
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
				MK.mesh(n, MK.airfoil(span, float(p["chord"]), float(p["chord"]) * 0.14), Vector3(0, h - 0.05, 0), MK.mat(wc, 0.2, 0.4), Vector3(-8, 0, 0))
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


static func body_model(n: Node3D, p: Dictionary, length: float, col: Color, alpha := 1.0, fit := {}, finish := "lucido") -> void:
	var ctx: Dictionary = fit["ctx"] if fit.has("ctx") else BS.default_ctx(length)
	BS.build(n, p, ctx, col, alpha, finish)
