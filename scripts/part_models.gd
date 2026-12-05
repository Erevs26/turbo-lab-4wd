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
const INSIDE := ["motore", "ingranaggi", "batteria", "interruttore", "scheda", "chip", "sensore", "smorzatore"]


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
		_axles(cn, build)
	else:
		chassis_model(cn, ch, deck)
	var fit := BL.body_fit(build)
	var finish := str(look.get("finish", "lucido"))
	var body_y := deck + body_lift(build)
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
				n.position.y = body_y
				var bm := _model("bodies", p["id"])
				if bm:
					bm.scale = Vector3(1, 1, length / 1.5)
					_paint_model(bm, body_col, body_alpha, finish, p["id"], bool(look.get("gfx", true)))
					n.add_child(bm)
				else:
					body_model(n, p, length, body_col, body_alpha, fit, finish)
				if body_alpha >= 1.0:
					_body_details(root, n, p, fit, length, look.get("lights", true), bm)
			"alettone":
				var wm := _model("wings", p["id"])
				if wm and _surface(body_id) != null:
					_fit_wing(n, wm, p, body_id, body_y, length, _std(body_col.darkened(0.35), 0.2, 0.3, true))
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
				if chm:
					_support(n, p, deck)
	if show_body and body_alpha >= 1.0 and look.has("livery"):
		Look.apply_livery(root, look["livery"])


## Un pezzo da solo, per l'anteprima: lo stesso modello che si vedrà montato.
static func preview_part(n: Node3D, p: Dictionary, col: Color, finish := "lucido") -> void:
	var kind: String = {"telaio": "chassis", "carrozzeria": "bodies", "gomme": "tires", "rullini": "rollers", "alettone": "wings"}.get(p["cat"], "")
	var m := _model(kind, p["id"]) if kind != "" else null
	if m == null:
		part_model(n, p, 1.0, col)
		return
	n.add_child(m)
	match p["cat"]:
		"telaio":
			_skin(m, {"chassis": _std(Color(p["color"]), 0.0, 0.5)})
		"carrozzeria":
			_paint_model(m, col, 1.0, finish, p["id"])
		"gomme":
			_skin(m, {"rim": _std(Color(p.get("rim", "e0e0e0")), 0.6, 0.3)})
		"alettone":
			_skin(m, {"paint_dark": _std(col.darkened(0.35), 0.2, 0.3, true)})
			if float(p["height"]) <= 0.0:
				# il labbro prende la forma della coda su cui si monta: qui quella della Classica
				m.free()
				var lip := _std(Color("141518"), 0.25, 0.3, true).duplicate() as StandardMaterial3D
				lip.cull_mode = BaseMaterial3D.CULL_DISABLED
				MK.mesh(n, _lip_mesh("bo_classic", float(p["span"]), 1.0), Vector3.ZERO, lip)
		_:
			_skin(m, {})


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


## Di quanto si alza la scocca perché la gomma più grande stia sotto il parafango:
## il passaruota dei modelli arriva a 0,195 sopra il piano del telaio.
static func body_lift(build: Dictionary) -> float:
	var top := 0.0
	for m in ["wheel_fl", "wheel_fr", "wheel_rl", "wheel_rr"]:
		if build["mounts"].has(m):
			top = maxf(top, BL.tire_radius(build, m) * 2.0)
	return maxf(0.0, top + 0.006 - BL.deck_y(build) - 0.195) if top > 0.0 else 0.0


## Superfici della scocca (guscio e finiture) per appoggiarci sopra gli alettoni.
static func _surface(body_id: String):
	if not _meta.has(body_id):
		var tris := []
		var m := _model("bodies", body_id)
		if m:
			for mi in m.find_children("*", "MeshInstance3D", true, false):
				if mi.name in ["shell", "trim"]:
					tris.append((mi as MeshInstance3D).mesh.generate_triangle_mesh())
			m.free()
		_meta[body_id] = tris if not tris.is_empty() else null
	return _meta[body_id]


## Altezza della scocca in (x, z), nelle coordinate del modello; -1 fuori dalla scocca.
## only_shell: solo la carrozzeria, senza pinne e prese d'aria.
static func surface_y(body_id: String, x: float, z: float, only_shell := false) -> float:
	var best := -1.0
	var tris = _surface(body_id)
	if tris == null:
		return best
	for i in (1 if only_shell else tris.size()):
		var r: Dictionary = (tris[i] as TriangleMesh).intersect_ray(Vector3(x, 1.0, z), Vector3.DOWN)
		if not r.is_empty():
			best = maxf(best, (r["position"] as Vector3).y)
	return best


static func _fit_wing(n: Node3D, wm: Node3D, p: Dictionary, body_id: String, body_y: float, length: float, dark: StandardMaterial3D) -> void:
	var zs := length / 1.5
	var span := float(p["span"])
	var chord := float(p["chord"])
	var h := float(p["height"])
	if h <= 0.0:
		# spoiler a labbro: un nastro che segue la curva della coda da un fianco all'altro
		wm.free()
		n.position = Vector3(0, body_y, 0)
		var lip := _std(Color("141518"), 0.25, 0.3, true).duplicate() as StandardMaterial3D
		lip.cull_mode = BaseMaterial3D.CULL_DISABLED
		MK.mesh(n, _lip_mesh(body_id, span, zs), Vector3.ZERO, lip)
		return
	var zc := n.position.z
	var top := 0.0
	for i in 15:
		for j in 6:
			top = maxf(top, surface_y(body_id, lerpf(-span * 0.5, span * 0.5, i / 14.0), (zc + lerpf(-0.45, 0.7, j / 5.0) * chord) / zs))
	# altezza della lama: sopra il punto più alto che ha sotto, di più per l'alettone grande
	var blade := body_y + top + 0.045 + h * 0.4
	n.position = Vector3(0, blade - (h - 0.05), zc)
	_skin(wm, {"paint_dark": dark})
	n.add_child(wm)
	for sx in [-1.0, 1.0]:
		var x: float = sx * span * 0.28
		var fz := minf(zc + chord * 0.1, 0.69 * zs)
		var foot := surface_y(body_id, x, fz / zs, true)
		if foot < 0.0:
			continue
		foot += body_y
		var hh := blade - foot
		var black := _std(Color("0f1012"), 0.2, 0.4, true)
		for q in [[Vector3(0.012, hh + 0.012, chord * 0.32), Vector3(x, foot + hh * 0.5, fz)], [Vector3(0.045, 0.012, chord * 0.5), Vector3(x, foot + 0.003, fz)]]:
			var b := MK.box(n, q[0], (q[1] as Vector3) - n.position, Color.BLACK)
			b.material_override = black


static func _lip_mesh(body_id: String, span: float, zs: float) -> ArrayMesh:
	var rows := []
	var nseg := 28
	for i in nseg + 1:
		var f := float(i) / nseg * 2.0 - 1.0
		var x := f * span * 0.5
		var y0 := surface_y(body_id, x, 0.655, true)
		var y1 := surface_y(body_id, x, 0.725, true)
		if y0 < 0.0 or y1 < 0.0:
			continue
		var t := 1.0 - pow(absf(f), 6.0) * 0.75
		rows.append([Vector3(x, y0 - 0.004, 0.655 * zs), Vector3(x, maxf(y0, y1) + 0.062 * t, 0.755 * zs),
			Vector3(x, maxf(y0, y1) + 0.052 * t, 0.768 * zs), Vector3(x, y1 - 0.006, 0.728 * zs)])
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	for i in rows.size() - 1:
		for k in 4:
			var a: Vector3 = rows[i][k]
			var b: Vector3 = rows[i][(k + 1) % 4]
			var c: Vector3 = rows[i + 1][(k + 1) % 4]
			var d: Vector3 = rows[i + 1][k]
			for v in [a, c, b, a, d, c]:
				st.add_vertex(v)
	for r in [rows[0], rows[rows.size() - 1]] if rows.size() > 1 else []:
		for v in [r[0], r[1], r[2], r[0], r[2], r[3]]:
			st.add_vertex(v)
	st.generate_normals()
	return st.commit()


## Assali all'altezza vera delle ruote (davanti e dietro possono avere gomme diverse).
static func _axles(root: Node3D, build: Dictionary) -> void:
	var md := BL.mounts_def(build)
	for m in ["wheel_fl", "wheel_rl"]:
		var pos: Array = md[m]["pos"]
		var ax := MK.cyl(root, 0.011, absf(float(pos[0])) * 2.0, Vector3(0, BL.tire_radius(build, m), pos[2]), SILVER, Vector3(0, 0, 90), 0.9, 12)
		ax.name = "axle_" + m
	# telaio col motore al centro: l'albero lungo porta il moto ai due assali
	if absf(float(md["motor"]["pos"][2])) < 0.2:
		var za := float(md["wheel_fl"]["pos"][2])
		var zb := float(md["wheel_rl"]["pos"][2])
		var y := (BL.tire_radius(build, "wheel_fl") + BL.tire_radius(build, "wheel_rl")) * 0.5
		MK.cyl(root, 0.013, zb - za, Vector3(0.245, y, 0), SILVER, Vector3(90, 0, 0), 0.9, 10)
		for z in [za, zb]:
			MK.cyl(root, 0.04, 0.022, Vector3(0.245, y, z - signf(z) * 0.035), Color("e8b923"), Vector3(90, 0, 0), 0.0, 18)
			MK.cyl(root, 0.045, 0.022, Vector3(0.2, y, z), Color("e8b923"), Vector3(0, 0, 90), 0.0, 18)


## Appoggi sul fondo della vasca: colonnine sotto le schede, culle sotto pile e motore.
static func _support(n: Node3D, p: Dictionary, deck: float) -> void:
	var floor_y := deck - 0.008 - n.position.y      # fondo, visto dal pezzo
	var h := -floor_y
	if h < 0.01:
		return
	var half := BL.part_box(p)
	match p["cat"]:
		"scheda", "chip", "sensore", "interruttore":
			for sx in [-0.8, 0.8]:
				for sz in [-0.8, 0.8]:
					var x: float = clampf(n.position.x + half.x * sx, -0.325, 0.325) - n.position.x
					MK.cyl(n, 0.01, h, Vector3(x, -h * 0.5, half.z * sz), Color("c8a13a"), Vector3.ZERO, 0.7, 6)
		"batteria":
			for sz in [-0.6, 0.6]:
				MK.box(n, Vector3(half.x * 2.1, h, 0.05), Vector3(0, -h * 0.5, half.z * sz), Color("1d1e21"))
		"motore", "ingranaggi":
			MK.box(n, Vector3(half.x * 1.6, h + 0.012, half.z * 1.5), Vector3(0, -h * 0.5 + 0.004, 0), Color("1d1e21"))


## Materiale standard che usa le ombre "cotte" nei colori dei vertici.
static func _std(col: Color, metal := 0.0, rough := 0.5, coat := false, emit := 0.0) -> StandardMaterial3D:
	var key := "%s_%.2f_%.2f_%s_%.1f" % [col.to_html(), metal, rough, coat, emit]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.vertex_color_use_as_albedo = true   # ombre cotte: nei .glb sono già lineari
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
static func _paint_model(node: Node3D, col: Color, alpha: float, finish: String, body_id := "", gfx := true) -> void:
	var paint: Material
	if alpha >= 1.0:
		paint = Look.paint_shader(finish, col, body_id, gfx)
	else:
		var pm := Look.paint_material(finish, alpha)
		pm.albedo_color = Color(col, alpha)
		pm.vertex_color_is_srgb = false
		paint = pm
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
					# corpo e tappo nero uno dopo l'altro: se si sovrappongono le facce coincidono e "sfarfallano"
					MK.cyl(n, 0.072, 0.44, Vector3(x, 0.072, 0.03), col, Vector3(90, 0, 0), 0.2)
					MK.cyl(n, 0.072, 0.06, Vector3(x, 0.072, -0.22), Color("222222"), Vector3(90, 0, 0), 0.1)
					MK.cyl(n, 0.02, 0.52, Vector3(x, 0.072, 0), SILVER, Vector3(90, 0, 0), 0.9, 10)
				MK.box(n, Vector3(0.32, 0.02, 0.52), Vector3(0, 0.0, 0), Color("1f1f1f"))
			else:
				var big: bool = p.get("cells", "") == "pack_big"
				var L := 0.5 if big else 0.4
				var st := [[-1.0, 0.13, 0.08 if big else 0.06, 0.0, 6.0], [1.0, 0.13, 0.08 if big else 0.06, 0.0, 6.0]]
				MK.mesh(n, MK.loft(st, L * 0.5, 24, 2), Vector3(0, 0.0, 0), MK.mat(col, 0.3, 0.4))
				MK.box(n, Vector3(0.18, 0.002, L * 0.6), Vector3(0, 0.081 if big else 0.061, 0), Color("ffd23f"))
				# fili rosso e nero che escono di lato (davanti toccherebbero ingranaggi e motore)
				MK.cyl(n, 0.012, 0.1, Vector3(0.17, 0.03, -L * 0.5 + 0.05), Color("d32f2f"), Vector3(0, 0, 90), 0.0, 8)
				MK.cyl(n, 0.012, 0.1, Vector3(0.17, 0.03, -L * 0.5 + 0.09), BLACK, Vector3(0, 0, 90), 0.0, 8)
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
			MK.box(n, Vector3(0.02, 0.012, 0.22), Vector3(0, -0.004, 0), Color("444444"))
			var dr := 0.035 if p["id"] == "da_light" else 0.048
			for z in [-0.08, 0.08]:
				MK.cyl(n, dr, 0.038, Vector3(0, 0.021, z), col, Vector3.ZERO, 0.9)
				MK.cyl(n, 0.01, 0.044, Vector3(0, 0.021, z), SILVER, Vector3.ZERO, 0.9, 6)
		"freno":
			# piastra sotto la coda con i pattini che toccano la pista quando si frena
			var pc := Color("1b1b1b") if p["id"] == "fr_double" else Color("37474f")
			MK.box(n, Vector3(0.34, 0.012, 0.13), Vector3(0, 0, 0), pc, 0.3 if p["id"] == "fr_double" else 0.0)
			var pad := Color("ff7a1a") if p["id"] == "fr_sponge" else Color("2a2a2a")
			var rows := [0.0] if p["id"] != "fr_double" else [-0.035, 0.035]
			for z in rows:
				for x in [-0.1, 0.1]:
					MK.box(n, Vector3(0.08, 0.022, 0.05 if rows.size() > 1 else 0.09), Vector3(x, -0.016, z), pad)
			for x in [-0.15, 0.15]:
				MK.cyl(n, 0.008, 0.02, Vector3(x, 0.008, 0), SILVER, Vector3.ZERO, 0.9, 6)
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
