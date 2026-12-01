extends RefCounted
## L'officina vista dall'alto, in scala reale: la mini 4WD è grande come un'auto vera
## (1 unità = 3 m). Le attrezzature sono modelli di Blender in res://models/garage
## (ponte a due colonne, cabina di verniciatura, smontagomme, equilibratrice, compressore,
## cric, carrello, banco, cassettiera, armadietti, scaffali, fusti, portone a serranda).
## Pavimento e pareti sono disegnati da shader.

const MK = preload("res://scripts/mesh_kit.gd")

const ROOM := Rect2(-4.2, -3.2, 8.4, 6.4)    # x, z, larghezza, profondità (25 x 19 m)
const LIFT := Vector3(0.0, 0.0, 0.6)
const PAINT := Vector3(-2.8, 0.0, 0.3)
const TIRES := Vector3(2.8, 0.0, 0.3)
const BENCH := Vector3(-2.6, 0.0, -2.85)
const BAYS := [Vector3(-0.85, 0.0, -2.25), Vector3(0.45, 0.0, -2.25), Vector3(1.75, 0.0, -2.25)]
const DOOR_Z := 3.2
const WALL_H := 0.85

## Zone cliccabili sul pavimento: id -> [centro, mezza larghezza, mezza profondità, colore, nome]
const ZONES := {
	"paint": [PAINT, 0.8, 1.25, Color("4fc3f7"), "VERNICE E LIVREA"],
	"tires": [TIRES, 0.85, 1.25, Color("ffca28"), "GOMMISTA"],
	"bench": [Vector3(-2.55, 0.0, -2.85), 0.95, 0.35, Color("ff8a1f"), "COMPONENTI"],
}

static var _cache := {}


static func build(root: Node3D) -> Dictionary:
	var out := {}
	_floor(root)
	_walls(root)
	_props(root, out)
	_bays(root)
	_lights(root)
	out["zones"] = _zone_marks(root)
	return out


# ---------------------------------------------------------------- modelli

static func _prop(root: Node3D, id: String, pos: Vector3, yaw := 0.0) -> Node3D:
	if not _cache.has(id):
		var path := "res://models/garage/%s.glb" % id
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
				m.vertex_color_is_srgb = true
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
	_prop(root, "booth", PAINT, 0.0)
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
	_prop(root, "changer", TIRES + Vector3(-0.5, 0, -1.0), 0.0)
	_prop(root, "balancer", TIRES + Vector3(0.45, 0, -1.0), 0.0)
	_prop(root, "rack", Vector3(ROOM.end.x - 0.12, 0, 0.2), 90.0)
	_prop(root, "compressor", TIRES + Vector3(-0.76, 0, 0.75), 90.0)
	out["jack"] = _prop(root, "jack", TIRES + Vector3(0.7, 0, 0.95), 0.0)
	_prop(root, "cart", TIRES + Vector3(0.72, 0, 0.1), 90.0)
	out["wrench"] = _prop(root, "wrench", TIRES + Vector3(0.72, 0.3, 0.1), 0.0)
	_stripe(root, TIRES + Vector3(0, 0.002, 0), Vector2(1.7, 2.5), Color("33373d"))
	# banco dei componenti con cassettiera
	_prop(root, "bench", BENCH + Vector3(-0.3, 0, -0.05), 0.0)
	_prop(root, "chest", BENCH + Vector3(0.62, 0, -0.1), 0.0)
	# armadietti, scaffali, fusti, gomme impilate
	_prop(root, "lockers", Vector3(ROOM.end.x - 0.1, 0, -2.5), -90.0)
	_prop(root, "shelf", Vector3(ROOM.position.x + 0.1, 0, -1.9), 90.0)
	_prop(root, "drums", Vector3(-3.55, 0, 2.85), 0.0)
	# portone a serranda
	_prop(root, "door_frame", Vector3(0, 0, DOOR_Z + 0.05), 0.0)
	out["door"] = _prop(root, "door_slats", Vector3(0, 0, DOOR_Z + 0.05), 0.0)


# ---------------------------------------------------------------- pavimento e pareti

static func _shader(code: String) -> ShaderMaterial:
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = code
	sm.shader = sh
	return sm


static func _floor(root: Node3D) -> void:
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
	# piazzale d'asfalto fuori dal portone e prato
	var out := MeshInstance3D.new()
	var om := PlaneMesh.new()
	om.size = Vector2(20, 7)
	out.mesh = om
	out.position = Vector3(0, -0.005, DOOR_Z + 3.5)
	out.material_override = MK.mat(Color("26282c"), 0.0, 0.9)
	root.add_child(out)
	var grass := MeshInstance3D.new()
	var gm := PlaneMesh.new()
	gm.size = Vector2(40, 40)
	grass.mesh = gm
	grass.position = Vector3(0, -0.01, 0)
	grass.material_override = MK.mat(Color("2e4528"), 0.0, 1.0)
	root.add_child(grass)
	# linee gialle della corsia dal portone al ponte
	for sx in [-1.0, 1.0]:
		_stripe(root, Vector3(sx * 0.68, 0.002, 2.25), Vector2(0.035, 1.9), Color("e2b318"))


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


static func _walls(root: Node3D) -> void:
	var h := WALL_H
	var t := 0.1
	var x0 := ROOM.position.x
	var x1 := ROOM.end.x
	var z0 := ROOM.position.y
	var z1 := ROOM.end.y
	var wm := _wall_mat()
	var parts := [
		[Vector3(ROOM.size.x + t * 2, h, t), Vector3(0, h * 0.5, z0 - t * 0.5)],
		[Vector3(t, h, ROOM.size.y), Vector3(x0 - t * 0.5, h * 0.5, 0)],
		[Vector3(t, h, ROOM.size.y), Vector3(x1 + t * 0.5, h * 0.5, 0)],
	]
	var side_w := ROOM.size.x * 0.5 - 0.88
	for sd in [-1.0, 1.0]:
		parts.append([Vector3(side_w, h, t), Vector3(sd * (0.88 + side_w * 0.5), h * 0.5, z1 + t * 0.5)])
	for p in parts:
		var b := MK.box(root, p[0], p[1], Color.WHITE)
		b.material_override = wm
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
			_stripe(root, p + Vector3(sx * 0.62, 0.002, 0.0), Vector2(0.03, 1.8), Color("e9e9e6"))
		MK.box(root, Vector3(0.5, 0.05, 0.08), p + Vector3(0, 0.025, -0.82), Color("e2b318"))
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
	var spots := [Vector3(0, 2.6, 0.6), Vector3(-2.8, 2.6, -1.6), Vector3(2.8, 2.6, -1.6), Vector3(0, 2.6, -2.3), Vector3(-2.8, 2.6, 1.8), Vector3(2.8, 2.6, 1.8)]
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
