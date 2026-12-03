extends RefCounted
## L'officina vista dall'alto, in scala reale: la mini 4WD è grande come un'auto vera
## (1 unità = 3 m). Le attrezzature sono modelli di Blender in res://models/garage
## (ponte a due colonne, cabina di verniciatura, smontagomme, equilibratrice, compressore,
## cric, carrello, banco, cassettiera, armadietti, scaffali, fusti, portone a serranda).
## Pavimento e pareti sono disegnati da shader.

const MK = preload("res://scripts/mesh_kit.gd")

const ROOM := Rect2(-4.2, -3.2, 8.4, 8.4)    # x, z, larghezza, profondità (25 x 25 m)
const LIFT := Vector3(0.0, 0.0, 0.6)
const PAINT := Vector3(-2.8, 0.0, 0.3)
const TIRES := Vector3(2.8, 0.0, 0.3)
const BENCH := Vector3(-3.0, 0.0, -2.85)
const BAYS := [Vector3(-1.35, 0.0, -2.2), Vector3(0.0, 0.0, -2.2), Vector3(1.35, 0.0, -2.2)]
const DOOR_Z := 5.2
const LANE_Z := 3.75     # corsia di manovra davanti al portone
const TURN_R := 1.15     # raggio di sterzata
const WALL_H := 0.85

## Zone cliccabili sul pavimento: id -> [centro, mezza larghezza, mezza profondità, colore, nome]
const ZONES := {
	"paint": [PAINT, 0.8, 1.25, Color("4fc3f7"), "VERNICE E LIVREA"],
	"tires": [TIRES, 0.85, 1.25, Color("ffca28"), "GOMMISTA"],
	"bench": [Vector3(-2.98, 0.0, -2.85), 0.85, 0.35, Color("ff8a1f"), "COMPONENTI"],
}

static var _cache := {}


static func build(root: Node3D) -> Dictionary:
	var out := {}
	_floor(root, out)
	_walls(root, out)
	_props(root, out)
	_bays(root)
	_lights(root)
	out["zones"] = _zone_marks(root)
	# attrezzi che possono trovarsi davanti alla telecamera (centro e raggio di ingombro)
	var mv := []
	for id in ["lift", "changer", "balancer", "rack", "compressor", "cart", "wrench", "jack", "bench", "chest", "lockers", "shelf", "drums"]:
		var n := root.get_node_or_null(id) as Node3D
		if n == null:
			continue
		if id == "lift":      # conta solo la colonnina dei comandi
			mv.append({"node": n, "at": LIFT + Vector3(2.07, 0.2, -1.8), "r": 0.22})
			continue
		var box := AABB()
		for mi in n.find_children("*", "MeshInstance3D", true, false):
			var b := (n.transform * (mi as Node3D).transform) * (mi as MeshInstance3D).mesh.get_aabb()
			box = b if box.size == Vector3.ZERO else box.merge(b)
		mv.append({"node": n, "at": box.get_center(), "r": box.size.length() * 0.42})
	out["movable"] = mv
	return out


# ---------------------------------------------------------------- modelli

# ---------------------------------------------------------------- percorsi

## I tragitti sono fatti di tratti [[punto, arrivo, partenza], ...] (maniglie di Curve3D) e retromarcia.
## Ogni tratto comincia e finisce dritto: la macchina non scivola mai di lato e arriva allineata.
static func _straight(a: Vector3, b: Vector3) -> Array:
	var h := (b - a) / 3.0
	return [[a, Vector3.ZERO, h], [b, -h, Vector3.ZERO]]


static func _ess(a: Vector3, b: Vector3) -> Array:
	var h := Vector3(0, 0, (b.z - a.z) * 0.5)
	return [[a, Vector3.ZERO, h], [b, -h, Vector3.ZERO]]


static func route_enter() -> Array:
	return [{"pts": _straight(Vector3(0, 0, DOOR_Z + 2.5), LIFT), "rev": false}]


## Dal ponte a una postazione laterale: indietro girando, poi avanti girando dentro, diritti.
static func route_station(spot: Vector3) -> Array:
	var s := signf(spot.x)
	var k := TURN_R * 0.5523
	var c1 := Vector3(0, 0, LANE_Z - TURN_R)
	var out := Vector3(-s * TURN_R, 0, LANE_Z)
	var turn := Vector3(spot.x - s * TURN_R, 0, LANE_Z)
	var up := Vector3(spot.x, 0, LANE_Z - TURN_R)
	var a := _straight(LIFT, c1)
	a[1][2] = Vector3(0, 0, k)
	a.append([out, Vector3(s * k, 0, 0), Vector3.ZERO])
	var b := _straight(out, turn)
	b[1][2] = Vector3(s * k, 0, 0)
	b.append([up, Vector3(0, 0, k), Vector3(0, 0, (spot.z - up.z) / 3.0)])
	b.append([spot, Vector3(0, 0, (up.z - spot.z) / 3.0), Vector3.ZERO])
	return [{"pts": a, "rev": true}, {"pts": b, "rev": false}]


## Dal ponte al parcheggio i: indietro fino alla corsia, poi avanti dritti nel posto.
static func route_bay(i: int) -> Array:
	var bay: Vector3 = BAYS[i]
	var lane := Vector3(bay.x, 0, LANE_Z)
	return [{"pts": _ess(LIFT, lane), "rev": true}, {"pts": _straight(lane, bay), "rev": false}]


## Lo stesso tragitto al contrario.
static func back(route: Array) -> Array:
	var out := []
	for sg in route:
		var pts := []
		for p in sg["pts"]:
			pts.push_front([p[0], p[2], p[1]])
		out.push_front({"pts": pts, "rev": not sg["rev"]})
	return out


static func curve_of(sg: Dictionary) -> Curve3D:
	var c := Curve3D.new()
	c.bake_interval = 0.02
	for p in sg["pts"]:
		c.add_point(p[0], p[1], p[2])
	return c


## Posizione e direzione del muso alla distanza d lungo il tratto.
static func pose(c: Curve3D, d: float, rev: bool) -> Array:
	var l := c.get_baked_length()
	var a := c.sample_baked(clampf(d - 0.02, 0.0, l), true)
	var b := c.sample_baked(clampf(d + 0.02, 0.0, l), true)
	var dir := (b - a).normalized()
	return [c.sample_baked(d, true), -dir if rev else dir]


static func _prop(root: Node3D, id: String, pos: Vector3, yaw := 0.0, kind := "garage") -> Node3D:
	if not _cache.has(id):
		var path := "res://models/%s/%s.glb" % [kind, id]
		_cache[id] = load(path) if ResourceLoader.exists(path) else null
	var ps: PackedScene = _cache[id]
	var n: Node3D = ps.instantiate() if ps else Node3D.new()
	n.name = id
	n.position = pos
	n.rotation_degrees.y = yaw
	_skin(n)
	root.add_child(n)
	return n


static var _mats := {}


## Materiali dei modelli: si tengono i colori di Blender, con le ombre cotte nei vertici.
static func _skin(n: Node) -> void:
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (mi as MeshInstance3D).mesh
		for i in mesh.get_surface_count():
			var src := mesh.surface_get_material(i) as StandardMaterial3D
			if src == null:
				continue
			var key := src.resource_name
			if not _mats.has(key):
				var m := src.duplicate() as StandardMaterial3D
				m.vertex_color_use_as_albedo = true
				if key.begins_with("glass"):
					m.albedo_color = Color(0.75, 0.88, 1.0, 0.14)
					m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
					m.roughness = 0.03
					m.vertex_color_use_as_albedo = false
				if key.begins_with("lamp") or key.begins_with("screen"):
					m.emission_enabled = true
					m.emission = src.albedo_color
					m.emission_energy_multiplier = 2.5
				_mats[key] = m
			(mi as MeshInstance3D).set_surface_override_material(i, _mats[key])


static func _props(root: Node3D, out: Dictionary) -> void:
	# ponte a due colonne sul posto centrale
	_prop(root, "lift", LIFT, 0.0)
	# cabina di verniciatura (aperta verso il portone) con pavimento grigliato
	var booth := _prop(root, "booth", PAINT, 0.0)
	var sides := []
	for d in [["side_l", Vector3(-1, 0, 0), 0.75], ["side_r", Vector3(1, 0, 0), 0.75], ["front", Vector3(0, 0, 1), 1.2], ["back", Vector3(0, 0, -1), 1.2]]:
		var nd := booth.find_child(d[0], true, false) as Node3D
		if nd:
			sides.append({"node": nd, "at": PAINT + (d[1] as Vector3) * float(d[2]), "out": d[1]})
	out["booth_sides"] = sides
	var grate := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(1.48, 2.38)
	grate.mesh = pm
	grate.position = PAINT + Vector3(0, 0.003, 0)
	grate.material_override = _shader("""
shader_type spatial;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 g = abs(fract(wp.xz * 12.0) - 0.5);
	float bar = step(0.38, max(g.x, g.y));
	ALBEDO = mix(vec3(0.07), vec3(0.62, 0.64, 0.66), bar);
	ROUGHNESS = mix(0.8, 0.35, bar);
	METALLIC = bar * 0.6;
}
""")
	root.add_child(grate)
	var bl := OmniLight3D.new()
	bl.position = PAINT + Vector3(0, 1.3, 0)
	bl.light_energy = 1.6
	bl.omni_range = 2.4
	bl.light_color = Color("eef7ff")
	root.add_child(bl)
	out["paint_light"] = bl
	# angolo del gommista
	_prop(root, "changer", TIRES + Vector3(-0.5, 0, -1.2), 0.0)
	_prop(root, "balancer", TIRES + Vector3(0.5, 0, -1.2), 0.0)
	_prop(root, "rack", Vector3(ROOM.end.x - 0.12, 0, 0.2), 90.0)
	_prop(root, "compressor", Vector3(ROOM.end.x - 0.2, 0, 1.5), 90.0)
	out["jack"] = _prop(root, "jack", TIRES + Vector3(1.05, 0, 0.75), 0.0)
	_prop(root, "cart", TIRES + Vector3(0.78, 0, 0.1), 90.0)
	out["wrench"] = _prop(root, "wrench", TIRES + Vector3(0.78, 0.3, 0.1), 0.0)
	_stripe(root, TIRES + Vector3(0, 0.002, 0), Vector2(1.7, 2.5), Color("33373d"))
	# banco dei componenti con cassettiera
	_prop(root, "bench", BENCH + Vector3(-0.3, 0, -0.05), 0.0)
	_prop(root, "chest", BENCH + Vector3(0.62, 0, -0.1), 0.0)
	# armadietti, scaffali, fusti, gomme impilate
	_prop(root, "lockers", Vector3(ROOM.end.x - 0.1, 0, -2.5), -90.0)
	_prop(root, "shelf", Vector3(ROOM.position.x + 0.1, 0, -1.9), 90.0)
	_prop(root, "drums", Vector3(-3.65, 0, 4.95), 0.0)
	# portone a serranda
	var dz := Vector3(0, 0, DOOR_Z + 0.05)
	out["door"] = _prop(root, "door_slats", dz, 0.0)
	for nd in [_prop(root, "door_frame", dz, 0.0), out["door"]]:
		(out["walls"] as Array).append({"node": nd, "at": dz, "out": Vector3(0, 0, 1)})


# ---------------------------------------------------------------- pavimento e pareti

static func _shader(code: String) -> ShaderMaterial:
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = code
	sm.shader = sh
	return sm


static func _floor(root: Node3D, out: Dictionary) -> void:
	var fl := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(ROOM.size.x, ROOM.size.y)
	fl.mesh = pm
	fl.position = Vector3(ROOM.position.x + ROOM.size.x * 0.5, 0, ROOM.position.y + ROOM.size.y * 0.5)
	# resina grigia su cemento: lastre da 4 m, segni di gomme, macchie e graffi
	fl.material_override = _shader("""
shader_type spatial;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vn(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) { float r = 0.0; float a = 0.5; for (int i = 0; i < 5; i++) { r += a * vn(p); p *= 2.03; a *= 0.5; } return r; }
void fragment() {
	vec2 g = abs(fract(wp.xz / 1.333) - 0.5);
	float joint = 1.0 - smoothstep(0.0, 0.006, 0.5 - max(g.x, g.y));
	float n = fbm(wp.xz * 1.6);
	float fine = vn(wp.xz * 40.0);
	vec3 c = mix(vec3(0.33, 0.35, 0.37), vec3(0.45, 0.46, 0.47), n) * (0.93 + 0.1 * fine);
	float stain = smoothstep(0.6, 0.82, fbm(wp.xz * 1.1 + 7.0));
	c = mix(c, vec3(0.15, 0.14, 0.13), stain * 0.6);
	// segni di gomme lungo la corsia d'ingresso
	float lane = (1.0 - smoothstep(0.0, 0.1, abs(abs(wp.x) - 0.42))) * smoothstep(-0.5, 1.0, wp.z) * 0.18 * (0.5 + 0.5 * vn(wp.xz * vec2(30.0, 2.0)));
	c *= 1.0 - lane;
	c *= 1.0 - joint * 0.55;
	ALBEDO = c;
	ROUGHNESS = 0.22 + 0.35 * n - stain * 0.12 + joint * 0.5;
	SPECULAR = 0.55;
}
""")
	root.add_child(fl)
	# pavimento più grande, sotto: nelle viste da vicino copre prato e piazzale
	var wide := MeshInstance3D.new()
	var wp := PlaneMesh.new()
	wp.size = Vector2(40, 40)
	wide.mesh = wp
	wide.material_override = fl.material_override
	wide.position.y = -0.003
	wide.visible = false
	root.add_child(wide)
	out["wide_floor"] = wide
	# piazzale d'asfalto fuori dal portone e prato
	var yard := MeshInstance3D.new()
	var om := PlaneMesh.new()
	om.size = Vector2(20, 9)
	yard.mesh = om
	yard.position = Vector3(0, -0.005, DOOR_Z + 4.5)
	yard.material_override = MK.mat(Color("26282c"), 0.0, 0.9)
	root.add_child(yard)
	var grass := MeshInstance3D.new()
	var gm := PlaneMesh.new()
	gm.size = Vector2(40, 40)
	grass.mesh = gm
	grass.position = Vector3(0, -0.01, 0)
	grass.material_override = MK.mat(Color("2e4528"), 0.0, 1.0)
	root.add_child(grass)
	# linee gialle della corsia dal portone al ponte
	for sx in [-1.0, 1.0]:
		_stripe(root, Vector3(sx * 0.72, 0.002, 4.55), Vector2(0.035, 1.2), Color("e2b318"))


static func _stripe(root: Node3D, pos: Vector3, size: Vector2, col: Color, emit := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = size
	mi.mesh = pm
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.5
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = emit
	mi.material_override = m
	mi.position = pos
	root.add_child(mi)
	return mi


static func _wall_mat() -> ShaderMaterial:
	# blocchi di cemento verniciati: zoccolo grigio scuro, parete chiara, fascia arancione
	return _shader("""
shader_type spatial;
varying vec3 wp;
varying vec3 wn;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; wn = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz; }
float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
void fragment() {
	float u = abs(wn.x) > 0.5 ? wp.z : wp.x;
	vec2 b = vec2(u / 0.133, wp.y / 0.0667);
	b.x += step(1.0, mod(floor(b.y), 2.0)) * 0.5;
	vec2 f = fract(b);
	float mortar = 1.0 - step(0.04, f.x) * step(f.x, 0.96) * step(0.07, f.y) * step(f.y, 0.93);
	vec3 c = wp.y < 0.33 ? vec3(0.28, 0.3, 0.33) : vec3(0.84, 0.83, 0.8);
	if (wp.y > 0.36 && wp.y < 0.4) { c = vec3(0.95, 0.45, 0.08); }
	c *= 0.95 + 0.08 * h(floor(b));
	c *= 1.0 - mortar * 0.12;
	if (wn.y > 0.5) { c = vec3(0.55, 0.57, 0.6); }
	ALBEDO = c;
	ROUGHNESS = 0.8;
}
""")


static func _walls(root: Node3D, out: Dictionary) -> void:
	var h := WALL_H
	var t := 0.1
	var x0 := ROOM.position.x
	var x1 := ROOM.end.x
	var z0 := ROOM.position.y
	var z1 := ROOM.end.y
	var wm := _wall_mat()
	var parts := [
		[Vector3(ROOM.size.x + t * 2, h, t), Vector3(0, h * 0.5, z0 - t * 0.5)],
		[Vector3(t, h, ROOM.size.y), Vector3(x0 - t * 0.5, h * 0.5, (z0 + z1) * 0.5)],
		[Vector3(t, h, ROOM.size.y), Vector3(x1 + t * 0.5, h * 0.5, (z0 + z1) * 0.5)],
	]
	var side_w := ROOM.size.x * 0.5 - 0.88
	for sd in [-1.0, 1.0]:
		parts.append([Vector3(side_w, h, t), Vector3(sd * (0.88 + side_w * 0.5), h * 0.5, z1 + t * 0.5)])
	var occ := []
	out["walls"] = occ
	for p in parts:
		var b := MK.box(root, p[0], p[1], Color.WHITE)
		b.material_override = wm
		var at: Vector3 = p[1]
		var dir := Vector3(0, 0, signf(at.z)) if absf(at.z) > 3.0 else Vector3(signf(at.x), 0, 0)
		occ.append({"node": b, "at": at, "out": dir, "tall": true})
	# architrave sopra il portone: serve solo quando i muri sono alti (viste da vicino)
	var beam := MK.box(root, Vector3(1.78, WALL_H * 3.4 - 1.2, t), Vector3(0, (WALL_H * 3.4 + 1.2) * 0.5, z1 + t * 0.5), Color.WHITE)
	beam.material_override = wm
	occ.append({"node": beam, "at": beam.position, "out": Vector3(0, 0, 1), "near_only": true})
	# pilastri in acciaio
	for x in [-2.1, 0.0, 2.1]:
		MK.box(root, Vector3(0.1, h + 0.05, 0.08), Vector3(x, (h + 0.05) * 0.5, z0 + 0.04), Color("3d4450"), 0.6)
	# insegna sul muro di fondo
	var sign := Label3D.new()
	sign.text = "TURBO LAB 4WD · OFFICINA"
	sign.font_size = 96
	sign.pixel_size = 0.0028
	sign.modulate = Color("ff8a1f")
	sign.outline_size = 14
	sign.outline_modulate = Color("1f2d3d")
	sign.position = Vector3(0.45, 0.65, z0 + 0.01)
	root.add_child(sign)


static func _bays(root: Node3D) -> void:
	for i in BAYS.size():
		var p: Vector3 = BAYS[i]
		for sx in [-1.0, 1.0]:
			_stripe(root, p + Vector3(sx * 0.665, 0.002, 0.0), Vector2(0.03, 1.9), Color("e9e9e6"))
		MK.box(root, Vector3(0.5, 0.05, 0.06), p + Vector3(0, 0.025, -0.955), Color("e2b318"))
		var lab := Label3D.new()
		lab.text = "%d" % (i + 1)
		lab.font_size = 160
		lab.pixel_size = 0.0022
		lab.modulate = Color(1, 1, 1, 0.45)
		lab.outline_size = 0
		lab.rotation_degrees = Vector3(-90, 0, 0)
		lab.position = p + Vector3(0, 0.003, 0.65)
		root.add_child(lab)


static func _lights(root: Node3D) -> void:
	# plafoniere industriali: luce fredda dall'alto; solo due fanno ombra (telefoni)
	var spots := [Vector3(0, 2.6, 0.6), Vector3(-2.8, 2.6, -1.6), Vector3(2.8, 2.6, -1.6), Vector3(0, 2.6, -2.3), Vector3(-2.8, 2.6, 1.8), Vector3(2.8, 2.6, 1.8), Vector3(0, 2.6, 4.2)]
	for i in spots.size():
		var l := OmniLight3D.new()
		l.position = spots[i]
		l.light_energy = 1.6 if i == 0 else 1.1
		l.omni_range = 4.6
		l.omni_attenuation = 1.4
		l.light_color = Color("f2f6ff")
		l.shadow_enabled = i < 2
		root.add_child(l)


## Rettangoli luminosi delle zone cliccabili con il loro nome.
static func _zone_marks(root: Node3D) -> Dictionary:
	var out := {}
	for id in ZONES:
		var z: Array = ZONES[id]
		var c: Vector3 = z[0]
		var hw: float = z[1]
		var hd: float = z[2]
		var col: Color = z[3]
		var mats := []
		for edge in [[Vector3(0, 0, -hd), Vector2(hw * 2, 0.03)], [Vector3(0, 0, hd), Vector2(hw * 2, 0.03)],
				[Vector3(-hw, 0, 0), Vector2(0.03, hd * 2)], [Vector3(hw, 0, 0), Vector2(0.03, hd * 2)]]:
			var mi := _stripe(root, c + edge[0] + Vector3(0, 0.004, 0), edge[1], col, 1.0)
			mats.append(mi.material_override)
		var lab := Label3D.new()
		lab.text = z[4]
		lab.font_size = 96
		lab.pixel_size = 0.0022
		lab.modulate = col
		lab.outline_size = 18
		lab.outline_modulate = Color(0.05, 0.07, 0.1, 0.9)
		lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lab.no_depth_test = true
		lab.position = c + Vector3(0, 1.15, -hd + 0.1)
		root.add_child(lab)
		out[id] = {"mats": mats, "label": lab}
	return out
