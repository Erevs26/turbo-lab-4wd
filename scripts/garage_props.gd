extends RefCounted
## L'officina vista dall'alto, in scala reale: la mini 4WD è grande come un'auto vera
## (1 unità = 3 m). Le attrezzature sono modelli di Blender in res://models/garage
## (ponte a due colonne, cabina di verniciatura, smontagomme, equilibratrice, compressore,
## cric, carrello, banco, cassettiera, armadietti, scaffali, fusti, portone a serranda).
## Pavimento e pareti sono disegnati da shader.
##
## L'aspetto cambia con l'officina del giocatore (garage_data.look()):
##   - livello di ogni postazione: 1 rovinata (ruggine, sporco, luce che sfarfalla), 2 in ordine,
##     3 moderna, 4 hi-tech (strisce LED), 5 futuristica (metallo scuro, luci azzurre, ologrammi);
##   - skin del garage (colori di pareti e pavimento), arredi comprati, insegna sul muro;
##   - cantiere sulla postazione che si sta migliorando, sbarre sui posti auto ancora chiusi.
## Fuori dal garage c'è la scrivania del costruttore: il garage è un plastico su un tappetino da taglio,
## con tazza, matita, righello, pile e la scatola del kit.

const MK = preload("res://scripts/mesh_kit.gd")
const EnvLook = preload("res://scripts/env_look.gd")

const ROOM := Rect2(-5.6, -4.0, 10.6, 9.2)    # x, z, larghezza, profondità (32 x 28 m)
const LIFT := Vector3(0.0, 0.0, 1.1)
const PAINT := Vector3(-3.9, 0.0, 0.3)
const TIRES := Vector3(3.1, 0.0, 0.3)
const BENCH := Vector3(-4.6, 0.0, -3.65)
const PC := Vector3(-5.22, 0.0, 3.0)
const BAYS := [Vector3(-2.6, 0.0, -3.1), Vector3(-1.3, 0.0, -3.1), Vector3(0.0, 0.0, -3.1), Vector3(1.3, 0.0, -3.1)]
const DOOR_Z := 5.2
const LANE_Z := 3.75     # corsia di manovra davanti al portone
const TURN_R := 1.15     # raggio di sterzata
const WALL_H := 0.85

## Zone cliccabili sul pavimento: id -> [centro, mezza larghezza, mezza profondità, colore, postazione]
const ZONES := {
	"paint": [PAINT, 0.8, 1.25, Color("4fc3f7"), "vernice"],
	"tires": [TIRES, 0.85, 1.25, Color("ffca28"), "gommista"],
	"bench": [Vector3(-4.65, 0.0, -3.55), 0.8, 0.4, Color("ff8a1f"), "banco"],
	"pc": [PC + Vector3(0.08, 0, 0), 0.42, 0.48, Color("00e5ff"), ""],
}
## Centro di ogni postazione (per il cantiere e gli ologrammi).
const SPOTS := {"struttura": Vector3(4.72, 0, -1.1), "ponte": LIFT, "banco": Vector3(-4.65, 0, -3.3),
	"gommista": TIRES, "vernice": PAINT}

static var _cache := {}


static func default_look() -> Dictionary:
	return {"lv": {}, "skin": "base", "decor": [], "sign": "", "slots": [true, true, true, true], "work": "", "paint_open": true, "pc": true}


static func build(root: Node3D, look := {}) -> Dictionary:
	# luce e ambiente più naturali (vedi env_look.gd): si applica all'ambiente della scena
	var env := EnvLook.find_env(root)
	if env:
		EnvLook.apply_garage(env)
	var lk := default_look()
	lk.merge(look, true)
	var out := {"flicker": [], "spin": [], "beacons": [], "bay_locks": {}}
	var GD = load("res://scripts/garage_data.gd")
	var skin: Dictionary = GD.SKINS.get(lk["skin"], GD.SKINS["base"])
	_backdrop(root)
	_floor(root, out, lk, skin)
	_walls(root, out, lk, skin)
	_props(root, out, lk)
	_bays(root, out, lk)
	_lights(root, out, lk, skin)
	if lk["pc"]:
		_pc(root)
	_decor(root, out, lk, skin)
	out["zones"] = _zone_marks(root, lk)
	# attrezzi che possono trovarsi davanti alla telecamera (centro e raggio di ingombro)
	var mv := []
	for id in ["lift", "changer", "balancer", "rack", "compressor", "cart", "wrench", "jack", "bench", "chest", "lockers", "shelf", "drums", "pc_desk", "work"]:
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
	for n in root.find_children("decor_*", "Node3D", false, false):
		mv.append({"node": n, "at": (n as Node3D).position + Vector3(0, 0.2, 0), "r": 0.35})
	out["movable"] = mv
	return out


static func _lv(lk: Dictionary, id: String) -> int:
	return clampi(int(lk["lv"].get(id, 1)), 1, 5)


# ---------------------------------------------------------------- percorsi

## I tragitti sono fatti di tratti [[punto, arrivo, partenza], ...] (maniglie di Curve3D) e retromarcia.
## Ogni tratto comincia e finisce dritto: la macchina non scivola mai di lato e arriva allineata.
static func _straight(a: Vector3, b: Vector3) -> Array:
	var h := (b - a) / 3.0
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


## Dal ponte al parcheggio i: avanti, giù dal ponte, con una S morbida fino al posto e dentro dritti.
## Al contrario (back) è una sola retromarcia dal posto al ponte: niente giri nella corsia del portone.
static func route_bay(i: int) -> Array:
	var bay: Vector3 = BAYS[i]
	# i posti vicini entrano dritti per più strada, così il muso non sfiora la macchina accanto;
	# il più lontano curva prima per stare lontano dalla cabina di verniciatura
	var far := absf(bay.x - LIFT.x) > 2.0
	var entry := Vector3(bay.x, 0, bay.z + (1.05 if far else 1.3))
	var pts := []
	if absf(bay.x - LIFT.x) < 0.01:
		pts = _straight(LIFT, bay)
	else:
		var dz := LIFT.z - entry.z
		var a := 0.5 if far else 0.4
		pts = [[LIFT, Vector3.ZERO, Vector3(0, 0, -dz * a)], [entry, Vector3(0, 0, dz * (1.0 - a)), Vector3(0, 0, -0.35)],
			[bay, Vector3(0, 0, 0.35), Vector3.ZERO]]
	return [{"pts": pts, "rev": false}]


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


# ---------------------------------------------------------------- modelli

static func _prop(root: Node3D, id: String, pos: Vector3, yaw := 0.0, kind := "garage", lv := 2) -> Node3D:
	if not _cache.has(id):
		var path := "res://models/%s/%s.glb" % [kind, id]
		_cache[id] = load(path) if ResourceLoader.exists(path) else null
	var ps: PackedScene = _cache[id]
	var n: Node3D = ps.instantiate() if ps else Node3D.new()
	n.name = id
	n.position = pos
	n.rotation_degrees.y = yaw
	_skin(n, lv)
	root.add_child(n)
	return n


static var _mats := {}


## Materiali dei modelli: si tengono i colori di Blender, con le ombre cotte nei vertici.
## Il livello della postazione cambia la superficie: ruggine e polvere al livello 1,
## metallo lucido al 4, metallo scuro con riflessi azzurri al 5.
static func _skin(n: Node, lv := 2) -> void:
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (mi as MeshInstance3D).mesh
		for i in mesh.get_surface_count():
			var src := mesh.surface_get_material(i) as StandardMaterial3D
			if src == null:
				continue
			var key := "%s#%d" % [src.resource_name, lv]
			if not _mats.has(key):
				var m := src.duplicate() as StandardMaterial3D
				m.vertex_color_use_as_albedo = true
				var nm := src.resource_name
				if nm.begins_with("glass"):
					m.albedo_color = Color(0.75, 0.88, 1.0, 0.14)
					m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
					m.roughness = 0.03
					m.vertex_color_use_as_albedo = false
					if lv == 1:
						m.albedo_color = Color(0.7, 0.66, 0.55, 0.45)
						m.roughness = 0.6
				elif nm.begins_with("lamp") or nm.begins_with("screen"):
					m.emission_enabled = true
					m.emission = src.albedo_color if lv < 5 else Color("4fe8ff")
					m.emission_energy_multiplier = 0.6 if lv == 1 else 2.5
				else:
					# vernice industriale: colori un filo spenti, mai lucidissimi; acciaio vero più riflettente
					var hsv := src.albedo_color
					m.albedo_color = Color.from_hsv(hsv.h, hsv.s * 0.85, hsv.v, hsv.a)
					m.roughness = clampf(src.roughness, 0.3, 0.92)
					if src.metallic > 0.8:
						m.roughness = clampf(src.roughness, 0.22, 0.5)
					m.vertex_color_is_srgb = false
					match lv:
						1:
							m.albedo_color = m.albedo_color * Color(0.8, 0.68, 0.56)
							m.roughness = 0.95
							m.metallic = src.metallic * 0.3
						3:
							m.metallic = maxf(src.metallic, 0.25)
							m.roughness = src.roughness * 0.8
						4:
							m.albedo_color = src.albedo_color * Color(1.06, 1.08, 1.12)
							m.metallic = maxf(src.metallic, 0.5)
							m.roughness = minf(src.roughness, 0.3)
						5:
							m.albedo_color = src.albedo_color * Color(0.42, 0.47, 0.58)
							m.metallic = 0.85
							m.roughness = 0.18
							m.emission_enabled = true
							m.emission = Color(0.0, 0.55, 0.8)
							m.emission_energy_multiplier = 0.12
				_mats[key] = m
			(mi as MeshInstance3D).set_surface_override_material(i, _mats[key])


static func _props(root: Node3D, out: Dictionary, lk: Dictionary) -> void:
	var lv_lift := _lv(lk, "ponte")
	var lv_paint := _lv(lk, "vernice")
	var lv_tire := _lv(lk, "gommista")
	var lv_bench := _lv(lk, "banco")
	var lv_room := _lv(lk, "struttura")
	# ponte a due colonne sul posto centrale
	_prop(root, "lift", LIFT, 0.0, "garage", lv_lift)
	# cabina di verniciatura (aperta verso il portone) con pavimento grigliato
	var booth := _prop(root, "booth", PAINT, 0.0, "garage", lv_paint)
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
uniform float rust = 0.0;
uniform float tech = 0.0;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 g = abs(fract(wp.xz * 12.0) - 0.5);
	float bar = step(0.38, max(g.x, g.y));
	vec3 metal = mix(vec3(0.62, 0.64, 0.66), vec3(0.45, 0.3, 0.18), rust);
	ALBEDO = mix(vec3(0.07), metal, bar);
	ROUGHNESS = mix(0.8, 0.35 + rust * 0.5, bar);
	METALLIC = bar * 0.6 * (1.0 - rust);
	EMISSION = vec3(0.1, 0.8, 1.0) * (1.0 - bar) * tech * 0.35;
}
""")
	(grate.material_override as ShaderMaterial).set_shader_parameter("rust", 1.0 if lv_paint == 1 else 0.0)
	(grate.material_override as ShaderMaterial).set_shader_parameter("tech", 1.0 if lv_paint >= 5 else 0.0)
	root.add_child(grate)
	var bl := OmniLight3D.new()
	bl.position = PAINT + Vector3(0, 1.3, 0)
	bl.light_energy = [0.0, 0.7, 1.6, 1.8, 2.0, 2.2][lv_paint]
	bl.omni_range = 2.4
	bl.light_color = Color("ffe2b0") if lv_paint == 1 else (Color("c8f4ff") if lv_paint >= 5 else Color("eef7ff"))
	root.add_child(bl)
	out["paint_light"] = bl
	if lv_paint == 1:
		out["flicker"].append(bl)
	if not lk["paint_open"]:
		_barrier(root, PAINT + Vector3(0, 0, 1.32), 1.5, 0.0, true).name = "barrier_paint"
	# angolo del gommista
	_prop(root, "changer", TIRES + Vector3(-0.5, 0, -1.2), 0.0, "garage", lv_tire)
	_prop(root, "balancer", TIRES + Vector3(0.5, 0, -1.2), 0.0, "garage", lv_tire)
	_prop(root, "rack", Vector3(ROOM.end.x - 0.12, 0, 0.2), 90.0, "garage", lv_tire)
	_prop(root, "compressor", Vector3(ROOM.end.x - 0.2, 0, 1.5), 90.0, "garage", lv_tire)
	out["jack"] = _prop(root, "jack", TIRES + Vector3(1.05, 0, 0.75), 0.0, "garage", lv_tire)
	_prop(root, "cart", TIRES + Vector3(0.78, 0, 0.1), 90.0, "garage", lv_tire)
	out["wrench"] = _prop(root, "wrench", TIRES + Vector3(0.78, 0.3, 0.1), 0.0, "garage", lv_tire)
	_stripe(root, TIRES + Vector3(0, 0.002, 0), Vector2(1.7, 2.5), Color("33373d") if lv_tire < 5 else Color("1b2230"))
	# banco dei componenti con cassettiera
	_prop(root, "bench", BENCH + Vector3(-0.3, 0, -0.05), 0.0, "garage", lv_bench)
	_prop(root, "chest", BENCH + Vector3(0.62, 0, -0.1), 0.0, "garage", lv_bench)
	# armadietti, scaffali, fusti
	_prop(root, "lockers", Vector3(ROOM.end.x - 0.1, 0, -3.3), -90.0, "garage", lv_room)
	_prop(root, "shelf", Vector3(ROOM.position.x + 0.1, 0, -1.9), 90.0, "garage", lv_room)
	_prop(root, "drums", Vector3(ROOM.position.x + 0.55, 0, 4.95), 0.0, "garage", lv_room)
	# portone a serranda
	var dz := Vector3(0, 0, DOOR_Z + 0.05)
	out["door"] = _prop(root, "door_slats", dz, 0.0, "garage", lv_room)
	for nd in [_prop(root, "door_frame", dz, 0.0, "garage", lv_room), out["door"]]:
		(out["walls"] as Array).append({"node": nd, "at": dz, "out": Vector3(0, 0, 1)})
	# livello 5: anelli olografici che girano sopra le postazioni
	for pair in [["ponte", LIFT + Vector3(0, 0.62, 0), 1.0], ["vernice", PAINT + Vector3(0, 1.22, 0), 0.7],
			["gommista", TIRES + Vector3(0, 0.75, 0), 0.75], ["banco", SPOTS["banco"] + Vector3(0, 0.55, 0), 0.5]]:
		if _lv(lk, pair[0]) >= 5:
			out["spin"].append({"node": _holo_ring(root, pair[1], pair[2]), "speed": 0.6})
	# rovinato: scatoloni, gomme vecchie, assi e una macchia d'olio
	if lv_room == 1:
		_junk(root)
	# cantiere sulla postazione che si migliora
	if lk["work"] != "":
		_work_site(root, out, lk["work"])


# ---------------------------------------------------------------- pavimento e pareti

static func _shader(code: String) -> ShaderMaterial:
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = code
	sm.shader = sh
	return sm


static func _v3(c: Color) -> Vector3:
	return Vector3(c.r, c.g, c.b)


## Usura e tecnologia del capannone: 1 rovinato, 2 pulito, 3-5 sempre più hi-tech.
static func _wear(lv: int) -> float:
	return 1.0 if lv == 1 else 0.0


static func _tech(lv: int) -> float:
	return [0.0, 0.0, 0.0, 0.33, 0.66, 1.0][lv]


static func _floor(root: Node3D, out: Dictionary, lk: Dictionary, skin: Dictionary) -> void:
	var lv := _lv(lk, "struttura")
	var fl := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(ROOM.size.x, ROOM.size.y)
	fl.mesh = pm
	fl.position = Vector3(ROOM.position.x + ROOM.size.x * 0.5, 0, ROOM.position.y + ROOM.size.y * 0.5)
	# cemento industriale lisciato: inerti in superficie, segni della frattazzatrice, giunti tagliati
	# ogni 4 m con gli spigoli sbrecciati, aloni d'olio lucidi, polvere opaca; crepe rare e sottili
	# da rovinato, resina lucida da moderno, pannelli con fughe luminose da futuristico
	var sm := _shader("""
shader_type spatial;
uniform vec3 c_a = vec3(0.33, 0.35, 0.37);
uniform vec3 c_b = vec3(0.45, 0.46, 0.47);
uniform vec3 glow = vec3(0.1, 0.8, 1.0);
uniform float wear = 0.0;
uniform float tech = 0.0;
uniform float checker = 0.0;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vn(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) { float r = 0.0; float a = 0.5; for (int i = 0; i < 5; i++) { r += a * vn(p); p = p * 2.03 + 1.7; a *= 0.5; } return r; }
void fragment() {
	vec2 p = wp.xz;
	float dist = length(VERTEX);
	float near = 1.0 - smoothstep(4.0, 14.0, dist);
	vec2 tile = p / 1.333;
	vec2 tid = floor(tile);
	vec2 g = abs(fract(tile) - 0.5);
	float jd = 0.5 - max(g.x, g.y);
	// giunto sottile con lo spigolo un po' sbrecciato
	float chip = vn(p * 30.0) * 0.004;
	float joint = 1.0 - smoothstep(0.0015, 0.0045 + chip, jd);
	float n = fbm(p * 0.9 + tid * 3.1);
	float slab = h(tid) * 0.06 - 0.03;
	vec3 base = mix(c_a, c_b, 0.5 + slab);
	// macchie della gettata (nuvolette chiare e scure), tinta un filo calda
	vec3 c = base * (0.86 + 0.22 * n) * vec3(1.0, 0.995, 0.98);
	// segni circolari della frattazzatrice
	float swirl = sin(length(fract(p * 0.9) - 0.5) * 40.0 + vn(p * 3.0) * 6.0) * 0.5 + 0.5;
	c *= 1.0 + (swirl - 0.5) * 0.035 * (1.0 - tech);
	// inerti: puntini chiari e scuri
	float agg = h(floor(p * 160.0));
	c *= mix(1.0, 0.9 + 0.2 * agg, near * (1.0 - tech * 0.8));
	float chk = mod(tid.x + tid.y, 2.0);
	c = mix(c, mix(c * 0.55, c * 1.35, chk), checker * 0.6);
	// aloni d'olio e di gomma: scuri, un po' lucidi
	float oil = smoothstep(0.62 - wear * 0.1, 0.8, fbm(p * 0.8 + 7.0));
	c = mix(c, c * vec3(0.55, 0.53, 0.5), oil * (0.55 - tech * 0.45));
	// polvere opaca negli angoli e lungo i muri, molta da rovinato
	float dust = smoothstep(0.45, 0.85, fbm(p * 0.45 + 2.0));
	c = mix(c, vec3(0.5, 0.46, 0.4), dust * (0.12 + wear * 0.3) * (1.0 - tech));
	// crepe sottili che partono dai giunti (solo rovinato)
	float cl = abs(fbm(p * 1.4 + 3.0) - 0.5);
	float crack = (1.0 - smoothstep(0.0, 0.006, cl)) * step(0.62, vn(p * 0.5 + 11.0)) * near;
	c = mix(c, c * 0.35, crack * wear);
	// segni di gomme lungo la corsia d'ingresso
	float lane = (1.0 - smoothstep(0.0, 0.08, abs(abs(p.x) - 0.42))) * smoothstep(-0.5, 1.0, p.y) * 0.16 * (0.5 + 0.5 * vn(p * vec2(30.0, 2.0)));
	c *= 1.0 - lane * (1.0 - tech);
	c *= 1.0 - joint * 0.45;
	ALBEDO = c;
	float r = 0.58 + 0.18 * n - oil * 0.3 + dust * 0.2 + joint * 0.3;
	r = mix(r, 0.12 + 0.1 * n + oil * 0.05, tech);
	ROUGHNESS = clamp(r + wear * 0.2, 0.05, 1.0);
	SPECULAR = 0.5;
	METALLIC = tech * 0.2;
	EMISSION = glow * joint * smoothstep(0.5, 1.0, tech) * (0.7 + 0.3 * sin(TIME * 1.5 + p.x * 0.8 + p.y * 0.5));
	// micro-rilievo: inerti e giunti
	vec2 e = vec2(0.002, 0.0);
	float hx = vn((p + e.xy) * 120.0) - vn((p - e.xy) * 120.0);
	float hz = vn((p + e.yx) * 120.0) - vn((p - e.yx) * 120.0);
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(hx, 0.0, hz, 0.0)).xyz * 0.12 * near * (1.0 - tech));
}
""")
	sm.set_shader_parameter("c_a", _v3(skin["floor"]))
	sm.set_shader_parameter("c_b", _v3(skin["floor2"]))
	sm.set_shader_parameter("glow", _v3((skin["band"] as Color) if skin.get("neon", false) else Color("1ad0ff")))
	sm.set_shader_parameter("wear", _wear(lv))
	sm.set_shader_parameter("tech", _tech(lv))
	sm.set_shader_parameter("checker", 1.0 if skin.get("checker", false) else 0.0)
	fl.material_override = sm
	root.add_child(fl)
	# pavimento più grande, sotto: nelle viste da vicino copre la scrivania
	var wide := MeshInstance3D.new()
	var wp := PlaneMesh.new()
	wp.size = Vector2(40, 40)
	wide.mesh = wp
	wide.material_override = fl.material_override
	wide.position.y = -0.003
	wide.visible = false
	root.add_child(wide)
	out["wide_floor"] = wide
	# linee gialle della corsia dal portone al ponte
	for sx in [-1.0, 1.0]:
		_stripe(root, Vector3(sx * 0.72, 0.002, 4.55), Vector2(0.035, 1.2), Color("e2b318") if lv > 1 else Color("8a7a3a"))
	# hi-tech: strisce LED alla base delle pareti
	if lv >= 4:
		var led: Color = skin["band"] if skin.get("neon", false) else Color("1ad0ff")
		var x0 := ROOM.position.x + 0.03
		var x1 := ROOM.end.x - 0.03
		var z0 := ROOM.position.y + 0.03
		_stripe(root, Vector3((x0 + x1) * 0.5, 0.004, z0), Vector2(ROOM.size.x - 0.06, 0.03), led, 3.0)
		_stripe(root, Vector3(x0, 0.004, (z0 + DOOR_Z) * 0.5), Vector2(0.03, ROOM.size.y - 0.06), led, 3.0)
		_stripe(root, Vector3(x1, 0.004, (z0 + DOOR_Z) * 0.5), Vector2(0.03, ROOM.size.y - 0.06), led, 3.0)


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


static func _wall_mat(lk: Dictionary, skin: Dictionary) -> ShaderMaterial:
	# blocchi di cemento verniciati: zoccolo, parete, fascia colorata; scrostati da rovinati,
	# pannelli lisci con la fascia luminosa da futuristici
	var lv := _lv(lk, "struttura")
	var sm := _shader("""
shader_type spatial;
uniform vec3 c_wall = vec3(0.84, 0.83, 0.8);
uniform vec3 c_base = vec3(0.28, 0.3, 0.33);
uniform vec3 c_band = vec3(0.95, 0.45, 0.08);
uniform float wear = 0.0;
uniform float tech = 0.0;
uniform float neon = 0.0;
uniform float wall_h = 0.85;
varying vec3 wp;
varying vec3 wn;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; wn = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz; }
float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vn(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y);
}
void fragment() {
	float u = abs(wn.x) > 0.5 ? wp.z : wp.x;
	// blocchi di cemento 40 x 20 cm verniciati: fuga incassata, superficie porosa
	vec2 b = vec2(u / 0.133, wp.y / 0.0667);
	b.x += step(1.0, mod(floor(b.y), 2.0)) * 0.5;
	vec2 f = fract(b);
	float mortar = 1.0 - smoothstep(0.02, 0.05, min(f.x, 1.0 - f.x) * 2.0) * smoothstep(0.03, 0.08, min(f.y, 1.0 - f.y));
	vec2 pn = fract(vec2(u / 0.6, wp.y / 0.42));
	float seam = 1.0 - step(0.012, pn.x) * step(pn.x, 0.988) * step(0.02, pn.y) * step(pn.y, 0.98);
	vec3 c = wp.y < 0.33 ? c_base : c_wall;
	float on_band = step(0.36, wp.y) * step(wp.y, 0.4);
	c = mix(c, c_band * 0.85, on_band);
	float pore = vn(vec2(u, wp.y) * 160.0);
	c *= (0.94 + 0.08 * h(floor(b))) * (0.95 + 0.07 * pore) * (1.0 - tech * 0.05);
	c *= 1.0 - mortar * 0.16 * (1.0 - tech) - seam * 0.18 * tech;
	// sporco: zona bassa annerita (schizzi, scarpe), colature sotto la fascia, più scuro in basso
	float grime = smoothstep(0.12, 0.0, wp.y) * (0.6 + 0.4 * vn(vec2(u * 6.0, 1.0)));
	float drip = smoothstep(0.6, 0.95, vn(vec2(u * 14.0, wp.y * 1.5))) * smoothstep(0.36, 0.2, wp.y) * step(0.12, wp.y);
	c *= 1.0 - (grime * 0.35 + drip * 0.12) * (1.0 - tech * 0.8);
	c *= 0.9 + 0.1 * smoothstep(0.0, 0.5, wp.y);
	// intonaco scrostato, muffa in basso, aloni di ruggine (rovinato)
	float peel = smoothstep(0.64, 0.7, vn(vec2(u, wp.y) * 24.0) * 0.55 + vn(vec2(u, wp.y) * 3.0) * 0.45) * wear;
	c = mix(c, vec3(0.42, 0.4, 0.37) * (0.85 + 0.3 * vn(vec2(u, wp.y) * 90.0)), peel * 0.85);
	c *= 1.0 - wear * 0.35 * smoothstep(0.35, 0.0, wp.y) * vn(vec2(u * 3.0, wp.y * 8.0));
	c = mix(c, vec3(0.36, 0.22, 0.12), wear * 0.25 * smoothstep(0.75, 0.95, vn(vec2(u * 2.0, wp.y * 4.0) + 5.0)));
	if (wn.y > 0.5) { c = mix(vec3(0.5, 0.5, 0.5), c_base * 1.4, tech); }
	ALBEDO = c;
	ROUGHNESS = mix(0.85 + mortar * 0.1, 0.35, tech) + wear * 0.1;
	METALLIC = tech * 0.3;
	EMISSION = c_band * on_band * max(smoothstep(0.5, 1.0, tech), neon) * 2.2;
	vec2 e = vec2(0.002, 0.0);
	float hx = vn((vec2(u, wp.y) + e.xy) * 160.0) - vn((vec2(u, wp.y) - e.xy) * 160.0);
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(wn.z * hx, 0.0, -wn.x * hx, 0.0)).xyz * 0.08);
}
""")
	sm.set_shader_parameter("c_wall", _v3(skin["wall"]))
	sm.set_shader_parameter("c_base", _v3(skin["base"]))
	sm.set_shader_parameter("c_band", _v3(skin["band"]))
	sm.set_shader_parameter("wear", _wear(lv))
	sm.set_shader_parameter("tech", _tech(lv))
	sm.set_shader_parameter("neon", 1.0 if skin.get("neon", false) else 0.0)
	return sm


static func _walls(root: Node3D, out: Dictionary, lk: Dictionary, skin: Dictionary) -> void:
	var h := WALL_H
	var t := 0.1
	var x0 := ROOM.position.x
	var x1 := ROOM.end.x
	var z0 := ROOM.position.y
	var z1 := ROOM.end.y
	var wm := _wall_mat(lk, skin)
	var parts := [
		[Vector3(ROOM.size.x + t * 2, h, t), Vector3((x0 + x1) * 0.5, h * 0.5, z0 - t * 0.5)],
		[Vector3(t, h, ROOM.size.y), Vector3(x0 - t * 0.5, h * 0.5, (z0 + z1) * 0.5)],
		[Vector3(t, h, ROOM.size.y), Vector3(x1 + t * 0.5, h * 0.5, (z0 + z1) * 0.5)],
	]
	for ends in [[x0, -0.88], [0.88, x1]]:
		var w: float = ends[1] - ends[0]
		parts.append([Vector3(w, h, t), Vector3((ends[0] + ends[1]) * 0.5, h * 0.5, z1 + t * 0.5)])
	var occ := []
	out["walls"] = occ
	var lv_room := _lv(lk, "struttura")
	for i in parts.size():
		var p: Array = parts[i]
		var b := MK.box(root, p[0], p[1], Color.WHITE)
		b.material_override = wm
		var at: Vector3 = p[1]
		var dir := Vector3(0, 0, signf(at.z)) if absf(at.z) > 3.5 else Vector3(signf(at.x), 0, 0)
		occ.append({"node": b, "at": at, "out": dir, "tall": true})
		if i < 3:
			_wall_lamps(b, p[0], -dir, lv_room, skin)
	# architrave sopra il portone: serve solo quando i muri sono alti (viste da vicino)
	var beam := MK.box(root, Vector3(1.78, WALL_H * 3.4 - 1.2, t), Vector3(0, (WALL_H * 3.4 + 1.2) * 0.5, z1 + t * 0.5), Color.WHITE)
	beam.material_override = wm
	occ.append({"node": beam, "at": beam.position, "out": Vector3(0, 0, 1), "near_only": true})
	# pilastri in acciaio fra i posti auto
	var lv := _lv(lk, "struttura")
	var pil := Color("5a3f30") if lv == 1 else (Color("2a3140") if lv >= 5 else Color("3d4450"))
	for x in [-3.25, -1.95, -0.65, 0.65, 1.95]:
		MK.box(root, Vector3(0.08, h + 0.05, 0.06), Vector3(x, (h + 0.05) * 0.5, z0 + 0.03), pil, 0.6)
	# insegna sul muro di fondo: la scrive il giocatore (vuota = niente insegna)
	var text := str(lk["sign"]).strip_edges()
	if text != "":
		var neon: bool = (lk["decor"] as Array).has("neon")
		var sign := Label3D.new()
		sign.text = text
		sign.font_size = 96
		sign.pixel_size = 0.0028
		sign.modulate = Color("ffe6fb") if neon else (skin["band"] as Color)
		sign.outline_size = 14
		sign.outline_modulate = Color("ff3df0") if neon else Color("1f2d3d")
		sign.shaded = false
		sign.position = Vector3(0, 0.66, z0 + 0.012)
		root.add_child(sign)
		if neon:
			var w := clampf(text.length() * 0.135 + 0.3, 0.8, 6.0)
			var nc := Color("ff3df0")
			for e in [[Vector3(0, 0.79, z0 + 0.02), Vector3(w, 0.012, 0.01)], [Vector3(0, 0.53, z0 + 0.02), Vector3(w, 0.012, 0.01)],
					[Vector3(-w * 0.5, 0.66, z0 + 0.02), Vector3(0.012, 0.27, 0.01)], [Vector3(w * 0.5, 0.66, z0 + 0.02), Vector3(0.012, 0.27, 0.01)]]:
				var tube := MK.box(root, e[1], e[0], nc)
				var tm := tube.material_override as StandardMaterial3D
				tm.emission_enabled = true
				tm.emission = nc
				tm.emission_energy_multiplier = 4.0
			var gl := OmniLight3D.new()
			gl.position = Vector3(0, 0.66, z0 + 0.25)
			gl.light_color = nc
			gl.light_energy = 0.8
			gl.omni_range = 1.6
			root.add_child(gl)


## Plafoniere a LED sui muri (solo geometria luminosa, nessuna luce in più): figlie del muro,
## così spariscono con lui quando il muro sta davanti alla telecamera. Da rovinato una è spenta.
static func _wall_lamps(wall: MeshInstance3D, size: Vector3, inward: Vector3, lv: int, skin: Dictionary) -> void:
	var along_x := size.x > size.z
	var length := size.x if along_x else size.z
	var n := int(length / 2.2)
	var y := WALL_H - 0.12 - WALL_H * 0.5
	var lit := StandardMaterial3D.new()
	lit.albedo_color = Color(0.95, 0.96, 1.0)
	lit.emission_enabled = true
	lit.emission = (skin["light"] as Color)
	lit.emission_energy_multiplier = 0.9 if lv == 1 else 2.2
	var dead := StandardMaterial3D.new()
	dead.albedo_color = Color(0.55, 0.55, 0.52)
	dead.roughness = 0.4
	# alone sul muro: un quad additivo con sfumatura radiale, niente luci dinamiche
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1))
	grad.set_color(1, Color(1, 1, 1, 0))
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(0.5, 0.0)
	gt.width = 64
	gt.height = 64
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	glow.albedo_texture = gt
	glow.albedo_color = (skin["light"] as Color) * Color(1, 1, 1, 0.4 if lv == 1 else 0.55)
	glow.cull_mode = BaseMaterial3D.CULL_DISABLED
	glow.disable_receive_shadows = true
	var quad := QuadMesh.new()
	quad.size = Vector2(0.9, 0.34)
	for k in n:
		var o := -length * 0.5 + (k + 0.5) * length / n
		var c := Vector3(o, y, 0) if along_x else Vector3(0, y, o)
		c += inward * (size.z if along_x else size.x) * 0.5
		var lsz := Vector3(0.44, 0.032, 0.035) if along_x else Vector3(0.035, 0.032, 0.44)
		var housing := MK.box(wall, lsz, c + inward * 0.018, Color("8f9499"), 0.5)
		housing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var dsz := Vector3(0.42, 0.014, 0.026) if along_x else Vector3(0.026, 0.014, 0.42)
		var on := not (lv == 1 and k % 3 == 1)
		var diff := MK.box(wall, dsz, c + inward * 0.022 + Vector3(0, -0.018, 0), Color.WHITE)
		diff.material_override = lit if on else dead
		diff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if on:
			var g := MeshInstance3D.new()
			g.mesh = quad
			g.material_override = glow
			g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			g.position = c + inward * 0.004 + Vector3(0, -0.04, 0)
			if not along_x:
				g.rotation.y = PI * 0.5
			wall.add_child(g)


static func _bays(root: Node3D, out: Dictionary, lk: Dictionary) -> void:
	var slots: Array = lk["slots"]
	for i in BAYS.size():
		var p: Vector3 = BAYS[i]
		_stripe(root, p + Vector3(-0.65, 0.002, 0.0), Vector2(0.03, 1.9), Color("e9e9e6"))
		if i == BAYS.size() - 1:
			_stripe(root, p + Vector3(0.65, 0.002, 0.0), Vector2(0.03, 1.9), Color("e9e9e6"))
		MK.box(root, Vector3(0.5, 0.05, 0.06), p + Vector3(0, 0.025, -0.86), Color("e2b318"))
		var lab := Label3D.new()
		lab.text = "%d" % (i + 1)
		lab.font_size = 160
		lab.pixel_size = 0.0022
		lab.modulate = Color(1, 1, 1, 0.45)
		lab.outline_size = 0
		lab.rotation_degrees = Vector3(-90, 0, 0)
		lab.position = p + Vector3(0, 0.003, 0.65)
		root.add_child(lab)
		if i < slots.size() and not slots[i]:
			out["bay_locks"][i] = _barrier(root, p + Vector3(0, 0, 0.98), 1.15, 0.0, true)
			_stripe(root, p + Vector3(0, 0.003, 0), Vector2(1.2, 1.85), Color(0.1, 0.1, 0.12))


static func _lights(root: Node3D, out: Dictionary, lk: Dictionary, skin: Dictionary) -> void:
	# plafoniere industriali: luce fredda dall'alto; solo due fanno ombra (telefoni)
	var lv := _lv(lk, "struttura")
	var spots := [Vector3(0, 2.6, 0.6), Vector3(-3.4, 2.6, -1.8), Vector3(2.9, 2.6, -1.8), Vector3(-0.6, 2.6, -2.8),
		Vector3(-3.4, 2.6, 1.8), Vector3(2.9, 2.6, 1.8), Vector3(0, 2.6, 4.2)]
	for i in spots.size():
		var l := OmniLight3D.new()
		l.position = spots[i]
		var k: float = [0.0, 0.62, 1.0, 1.05, 1.15, 1.2][lv]
		l.light_energy = (1.6 if i == 0 else 1.1) * k
		l.omni_range = 4.8
		l.omni_attenuation = 1.4
		l.light_color = Color("ffd9a8") if lv == 1 else (skin["light"] as Color)
		l.shadow_enabled = i < 2
		root.add_child(l)
		if lv == 1 and i in [3, 5]:
			out["flicker"].append(l)


## Rettangoli luminosi delle zone cliccabili (senza scritte): più accesi con le postazioni hi-tech.
static func _zone_marks(root: Node3D, lk: Dictionary) -> Dictionary:
	var out := {}
	for id in ZONES:
		if id == "pc" and not lk["pc"]:
			continue
		var z: Array = ZONES[id]
		var c: Vector3 = z[0]
		var hw: float = z[1]
		var hd: float = z[2]
		var col: Color = z[3]
		var st: String = z[4]
		var lv := _lv(lk, st) if st != "" else 2
		if lv == 1:
			col = col.darkened(0.35)
		var mats := []
		for edge in [[Vector3(0, 0, -hd), Vector2(hw * 2, 0.03)], [Vector3(0, 0, hd), Vector2(hw * 2, 0.03)],
				[Vector3(-hw, 0, 0), Vector2(0.03, hd * 2)], [Vector3(hw, 0, 0), Vector2(0.03, hd * 2)]]:
			var mi := _stripe(root, c + edge[0] + Vector3(0, 0.004, 0), edge[1], col, 1.0 if lv < 4 else 2.2)
			mats.append(mi.material_override)
		out[id] = {"mats": mats, "base": 1.0 if lv < 4 else 2.2}
	return out


# ---------------------------------------------------------------- pezzi fatti col codice

static func _emit(mi: MeshInstance3D, col: Color, e := 2.0) -> MeshInstance3D:
	var m := mi.material_override as StandardMaterial3D
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = e
	return mi


static func _sphere(parent: Node3D, r: float, pos: Vector3, col: Color, rough := 0.7) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 16
	sm.rings = 8
	mi.mesh = sm
	mi.material_override = MK.mat(col, 0.0, rough)
	mi.position = pos
	parent.add_child(mi)
	return mi


static func _torus(parent: Node3D, r_in: float, r_out: float, pos: Vector3, col: Color, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = r_in
	tm.outer_radius = r_out
	tm.rings = 24
	tm.ring_segments = 10
	mi.mesh = tm
	mi.material_override = MK.mat(col, 0.2, 0.5)
	mi.position = pos
	mi.rotation_degrees = rot
	parent.add_child(mi)
	return mi


## Sbarra bianca e rossa su due paletti, con il lucchetto se è chiusa.
static func _barrier(root: Node3D, at: Vector3, width: float, yaw: float, padlock: bool) -> Node3D:
	var n := Node3D.new()
	n.position = at
	n.rotation_degrees.y = yaw
	root.add_child(n)
	for sx in [-0.5, 0.5]:
		MK.cyl(n, 0.025, 0.3, Vector3(sx * width, 0.15, 0), Color("d8dde3"), Vector3.ZERO, 0.4, 10)
		MK.cyl(n, 0.06, 0.02, Vector3(sx * width, 0.01, 0), Color("3a3f47"), Vector3.ZERO, 0.2, 12)
	var seg := 8
	for i in seg:
		var w := width / seg
		MK.box(n, Vector3(w, 0.045, 0.03), Vector3(-width * 0.5 + w * (i + 0.5), 0.26, 0), Color("e53935") if i % 2 == 0 else Color("f5f5f5"))
	if padlock:
		var body := MK.box(n, Vector3(0.12, 0.1, 0.04), Vector3(0, 0.2, 0.03), Color("f4b400"), 0.6)
		body.name = "padlock"
		_torus(n, 0.035, 0.05, Vector3(0, 0.26, 0.03), Color("b0b6bd"), Vector3(90, 0, 0))
		MK.box(n, Vector3(0.02, 0.035, 0.045), Vector3(0, 0.19, 0.035), Color("3a2a00"))
	return n


static func _holo_ring(root: Node3D, at: Vector3, r: float) -> Node3D:
	var n := Node3D.new()
	n.position = at
	root.add_child(n)
	var c := Color("1ad0ff")
	for k in 2:
		var t := _torus(n, r - 0.01 - k * 0.06, r - k * 0.06, Vector3.ZERO, c, Vector3(0, 0, 0))
		var m := t.material_override as StandardMaterial3D
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(c, 0.55 - k * 0.2)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = 2.5
	for i in 6:
		var a := i * TAU / 6.0
		var d := MK.box(n, Vector3(0.05, 0.012, 0.012), Vector3(cos(a), 0, sin(a)) * (r - 0.03), c)
		d.rotation.y = -a
		_emit(d, c, 3.0)
	return n


## Officina appena presa: scatoloni, gomme vecchie, assi appoggiate e una macchia d'olio.
static func _junk(root: Node3D) -> void:
	var card := Color("9c7a52")
	for b in [[Vector3(3.95, 0.1, 4.8), Vector3(0.26, 0.2, 0.22), 12.0], [Vector3(4.3, 0.08, 4.72), Vector3(0.22, 0.16, 0.2), -20.0],
			[Vector3(4.12, 0.27, 4.8), Vector3(0.18, 0.14, 0.16), 35.0], [Vector3(ROOM.position.x + 0.3, 0.09, -0.6), Vector3(0.22, 0.18, 0.3), 8.0],
			[Vector3(3.6, 0.08, -3.85), Vector3(0.3, 0.16, 0.2), -5.0]]:
		var bx := MK.box(root, b[1], b[0], card.darkened(randf_range(0.0, 0.2)), 0.0, Vector3(0, b[2], 0))
		MK.box(bx, Vector3((b[1] as Vector3).x * 1.01, 0.012, 0.03), Vector3(0, (b[1] as Vector3).y * 0.5, 0), Color("c8b48a"))
	for i in 3:
		_torus(root, 0.06, 0.13, Vector3(ROOM.position.x + 0.42, 0.035 + i * 0.07, 4.1), Color("1a1a1a"), Vector3(0, 0, 0))
	_torus(root, 0.06, 0.13, Vector3(ROOM.position.x + 0.7, 0.12, 4.25), Color("1a1a1a"), Vector3(70, 20, 0))
	for k in 3:
		MK.box(root, Vector3(0.05, 0.6, 0.015), Vector3(4.2 + k * 0.09, 0.28, -3.93), Color("8a6a44"), 0.0, Vector3(-10, 0, 4 - k * 3))
	# macchia d'olio: chiazze lucide e scure, non nere
	for o in [[Vector3(1.9, 0.003, 2.4), 0.2], [Vector3(2.08, 0.0031, 2.5), 0.12], [Vector3(1.78, 0.0032, 2.55), 0.08]]:
		var oil := MeshInstance3D.new()
		var om := CylinderMesh.new()
		om.top_radius = o[1]
		om.bottom_radius = o[1]
		om.height = 0.002
		om.radial_segments = 20
		oil.mesh = om
		oil.scale = Vector3(1.0, 1.0, 0.7)
		oil.position = o[0]
		var mm := MK.mat(Color(0.12, 0.1, 0.08, 0.7), 0.4, 0.04)
		mm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		oil.material_override = mm
		root.add_child(oil)
	# ragnatela d'angolo: fili sottili
	for a in 5:
		var ang := a * 0.3 + 0.2
		MK.box(root, Vector3(0.45, 0.003, 0.003), Vector3(ROOM.end.x - 0.2, WALL_H - 0.1, ROOM.position.y + 0.2),
			Color(0.85, 0.85, 0.85), 0.0, Vector3(0, rad_to_deg(ang) + 135, -25))


## Cantiere: transenne gialle e nere, lampeggiante arancione e un'impalcatura.
static func _work_site(root: Node3D, out: Dictionary, id: String) -> void:
	var at: Vector3 = SPOTS.get(id, LIFT)
	var n := Node3D.new()
	n.name = "work"
	n.position = at
	root.add_child(n)
	var r := 0.55 if id in ["banco", "struttura"] else 0.95
	for i in 4:
		var a := i * TAU / 4.0 + PI * 0.25
		var p := Vector3(cos(a), 0, sin(a)) * r
		var cone := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.008
		cm.bottom_radius = 0.045
		cm.height = 0.13
		cone.mesh = cm
		cone.material_override = MK.mat(Color("ff7a00"), 0.0, 0.6)
		cone.position = p + Vector3(0, 0.065, 0)
		n.add_child(cone)
		MK.box(n, Vector3(0.07, 0.015, 0.07), p + Vector3(0, 0.0075, 0), Color("222222"))
	var beacon := Node3D.new()
	beacon.position = Vector3(0, 0.55 if id != "ponte" else 0.75, 0)
	n.add_child(beacon)
	MK.cyl(beacon, 0.04, 0.06, Vector3.ZERO, Color("444444"), Vector3.ZERO, 0.4, 12)
	var cap := MK.cyl(beacon, 0.035, 0.05, Vector3(0, 0.05, 0), Color("ff8a1f"), Vector3.ZERO, 0.0, 12)
	_emit(cap, Color("ff8a1f"), 3.0)
	var sl := SpotLight3D.new()
	sl.light_color = Color("ff9a2a")
	sl.light_energy = 3.0
	sl.spot_range = 2.2
	sl.spot_angle = 35
	sl.rotation_degrees = Vector3(-35, 0, 0)
	sl.position = Vector3(0, 0.05, 0)
	beacon.add_child(sl)
	out["beacons"].append(beacon)
	if id != "ponte":
		MK.cyl(n, 0.012, 0.55, Vector3(0, 0.275, 0), Color("444444"), Vector3.ZERO, 0.4, 8)
	# impalcatura: tubi e tavole
	if id == "struttura":
		for sz in [-0.4, 0.4]:
			for sy in [0.0]:
				MK.cyl(n, 0.012, 0.8, Vector3(-0.15, 0.4 + sy, sz), Color("9aa3ad"), Vector3.ZERO, 0.6, 8)
				MK.cyl(n, 0.012, 0.8, Vector3(0.18, 0.4 + sy, sz), Color("9aa3ad"), Vector3.ZERO, 0.6, 8)
		for y in [0.3, 0.6]:
			MK.box(n, Vector3(0.38, 0.02, 0.95), Vector3(0.015, y, 0), Color("b5864f"))


# ---------------------------------------------------------------- PC dell'officina

static func _pc(root: Node3D) -> void:
	var n := Node3D.new()
	n.name = "pc_desk"
	n.position = PC
	root.add_child(n)
	# scrivania con il monitor rivolto verso la stanza
	MK.box(n, Vector3(0.3, 0.025, 0.56), Vector3(0, 0.25, 0), Color("6d4c33"))
	for sz in [-0.25, 0.25]:
		MK.box(n, Vector3(0.26, 0.24, 0.02), Vector3(0, 0.12, sz), Color("3a3f47"), 0.4)
	MK.box(n, Vector3(0.03, 0.06, 0.05), Vector3(-0.08, 0.29, 0), Color("2a2f36"), 0.4)
	var mon := MK.box(n, Vector3(0.02, 0.15, 0.26), Vector3(-0.08, 0.385, 0), Color("15181d"), 0.3)
	mon.rotation_degrees.y = 0
	var scr := MK.box(n, Vector3(0.004, 0.13, 0.24), Vector3(-0.068, 0.385, 0), Color("00e5ff"))
	_emit(scr, Color("33d6ff"), 2.2)
	MK.box(n, Vector3(0.07, 0.006, 0.18), Vector3(0.05, 0.266, 0), Color("22262c"))
	# sedia
	MK.cyl(n, 0.08, 0.025, Vector3(0.24, 0.15, 0), Color("263238"), Vector3.ZERO, 0.2, 16)
	MK.box(n, Vector3(0.025, 0.14, 0.15), Vector3(0.32, 0.23, 0), Color("263238"))
	MK.cyl(n, 0.012, 0.14, Vector3(0.24, 0.07, 0), Color("7d8794"), Vector3.ZERO, 0.6, 8)
	var gl := OmniLight3D.new()
	gl.position = Vector3(0.1, 0.42, 0)
	gl.light_color = Color("33d6ff")
	gl.light_energy = 0.6
	gl.omni_range = 0.9
	n.add_child(gl)


# ---------------------------------------------------------------- arredi

static func _decor(root: Node3D, out: Dictionary, lk: Dictionary, skin: Dictionary) -> void:
	for id in lk["decor"]:
		var n := Node3D.new()
		n.name = "decor_" + str(id)
		root.add_child(n)
		match str(id):
			"pianta":
				n.position = Vector3(4.72, 0, 4.72)
				MK.cyl(n, 0.12, 0.18, Vector3(0, 0.09, 0), Color("c0653a"), Vector3.ZERO, 0.0, 16)
				MK.cyl(n, 0.11, 0.01, Vector3(0, 0.18, 0), Color("3e2a1c"), Vector3.ZERO, 0.0, 16)
				for k in 7:
					var a := k * TAU / 7.0
					_sphere(n, 0.09, Vector3(cos(a) * 0.07, 0.3 + (k % 3) * 0.07, sin(a) * 0.07), Color("3f9b48").darkened(k * 0.04))
				_sphere(n, 0.1, Vector3(0, 0.45, 0), Color("4caf50"))
			"caffe":
				n.position = Vector3(4.78, 0, 3.95)
				MK.box(n, Vector3(0.2, 0.24, 0.2), Vector3(0, 0.12, 0), Color("2b2b2b"), 0.3)
				var front := MK.box(n, Vector3(0.09, 0.3, 0.22), Vector3(-0.06, 0.15, 0), Color("c62828"), 0.4)
				front.position.x = -0.06
				_emit(MK.box(n, Vector3(0.01, 0.03, 0.05), Vector3(-0.1, 0.2, 0.05), Color("76ff03")), Color("76ff03"), 3.0)
				MK.cyl(n, 0.025, 0.04, Vector3(-0.06, 0.02, 0), Color("f5f5f5"), Vector3.ZERO, 0.0, 12)
			"divano":
				n.position = Vector3(4.66, 0, 3.05)
				var sc: Color = skin["band"]
				MK.box(n, Vector3(0.32, 0.1, 0.8), Vector3(0, 0.08, 0), sc.darkened(0.25))
				MK.box(n, Vector3(0.1, 0.22, 0.8), Vector3(0.13, 0.17, 0), sc.darkened(0.35))
				for sz in [-0.4, 0.4]:
					MK.box(n, Vector3(0.32, 0.16, 0.07), Vector3(0, 0.11, sz), sc.darkened(0.4))
				for sz in [-0.17, 0.17]:
					MK.box(n, Vector3(0.24, 0.05, 0.33), Vector3(-0.02, 0.155, sz), sc.darkened(0.1))
			"trofei":
				n.position = Vector3(3.6, 0, ROOM.position.y + 0.06)
				MK.box(n, Vector3(1.0, 0.025, 0.1), Vector3(0, 0.5, 0), Color("5d4037"))
				MK.box(n, Vector3(1.0, 0.025, 0.1), Vector3(0, 0.7, 0), Color("5d4037"))
				var cols := [Color("f4c430"), Color("c0c8d2"), Color("cd7f32"), Color("f4c430"), Color("c0c8d2")]
				for k in 5:
					var cp: Color = cols[k]
					var x := -0.4 + k * 0.2
					var y := 0.5 if k % 2 == 0 else 0.7
					MK.cyl(n, 0.025, 0.03, Vector3(x, y + 0.03, 0), Color("3e2723"), Vector3.ZERO, 0.0, 10)
					MK.cyl(n, 0.008, 0.04, Vector3(x, y + 0.065, 0), cp, Vector3.ZERO, 0.9, 8)
					var cup := MeshInstance3D.new()
					var cm := CylinderMesh.new()
					cm.top_radius = 0.045
					cm.bottom_radius = 0.015
					cm.height = 0.07
					cup.mesh = cm
					cup.material_override = MK.mat(cp, 0.9, 0.2)
					cup.position = Vector3(x, y + 0.12, 0)
					n.add_child(cup)
			"arcade":
				n.position = Vector3(ROOM.position.x + 0.22, 0, 0.3)
				MK.box(n, Vector3(0.3, 0.62, 0.34), Vector3(0, 0.31, 0), Color("4527a0"))
				MK.box(n, Vector3(0.12, 0.06, 0.36), Vector3(0.18, 0.36, 0), Color("311b92"), 0.0, Vector3(0, 0, -20))
				_emit(MK.box(n, Vector3(0.01, 0.16, 0.26), Vector3(0.155, 0.5, 0), Color("00e5ff")), Color("40c4ff"), 2.5)
				_emit(MK.box(n, Vector3(0.012, 0.05, 0.3), Vector3(0.155, 0.62, 0), Color("ff4081")), Color("ff4081"), 3.0)
				MK.cyl(n, 0.012, 0.04, Vector3(0.22, 0.41, -0.06), Color("e53935"), Vector3.ZERO, 0.0, 8)
				for bz in [0.03, 0.08]:
					MK.cyl(n, 0.014, 0.012, Vector3(0.22, 0.395, bz), Color("ffd23f"), Vector3.ZERO, 0.0, 10)
			"robot":
				n.position = Vector3(ROOM.position.x + 0.35, 0, -0.95)
				MK.cyl(n, 0.12, 0.06, Vector3(0, 0.03, 0), Color("37474f"), Vector3.ZERO, 0.5, 18)
				var turret := Node3D.new()
				turret.position = Vector3(0, 0.06, 0)
				n.add_child(turret)
				MK.cyl(turret, 0.07, 0.1, Vector3(0, 0.05, 0), Color("ff8a1f"), Vector3.ZERO, 0.3, 16)
				MK.box(turret, Vector3(0.05, 0.36, 0.05), Vector3(0.06, 0.25, 0), Color("ff8a1f"), 0.3, Vector3(0, 0, -25))
				MK.cyl(turret, 0.035, 0.07, Vector3(0.14, 0.41, 0), Color("37474f"), Vector3(90, 0, 0), 0.5, 12)
				MK.box(turret, Vector3(0.3, 0.04, 0.04), Vector3(0.28, 0.44, 0), Color("ff8a1f"), 0.3, Vector3(0, 0, -12))
				_emit(MK.box(turret, Vector3(0.04, 0.05, 0.06), Vector3(0.43, 0.41, 0), Color("263238")), Color("00e5ff"), 0.6)
				out["spin"].append({"node": turret, "speed": 0.35, "swing": true})
			"ologramma":
				n.position = Vector3(ROOM.position.x + 0.9, 0, 4.55)
				MK.cyl(n, 0.24, 0.16, Vector3(0, 0.08, 0), Color("263238"), Vector3.ZERO, 0.6, 24)
				_emit(MK.cyl(n, 0.22, 0.01, Vector3(0, 0.165, 0), Color("00e5ff"), Vector3.ZERO, 0.0, 24), Color("00e5ff"), 2.0)
				var holo := Node3D.new()
				holo.position = Vector3(0, 0.3, 0)
				n.add_child(holo)
				var ring := _torus(holo, 0.1, 0.13, Vector3.ZERO, Color("00e5ff"), Vector3(0, 0, 0))
				ring.scale = Vector3(1.0, 1.0, 0.55)
				var rm := ring.material_override as StandardMaterial3D
				rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				rm.albedo_color = Color(0.0, 0.9, 1.0, 0.55)
				_emit(MK.box(holo, Vector3(0.05, 0.02, 0.03), Vector3(0.115, 0.02, 0), Color("ffea00")), Color("ffea00"), 3.0)
				out["spin"].append({"node": holo, "speed": 0.9})
				var hl := OmniLight3D.new()
				hl.position = Vector3(0, 0.35, 0)
				hl.light_color = Color("00e5ff")
				hl.light_energy = 0.7
				hl.omni_range = 0.9
				n.add_child(hl)
			"drone":
				n.position = LIFT + Vector3(0.6, 1.3, -0.3)
				MK.box(n, Vector3(0.12, 0.04, 0.12), Vector3.ZERO, Color("eceff1"), 0.4)
				for k in 4:
					var a := k * TAU / 4.0 + PI * 0.25
					var arm := Vector3(cos(a), 0, sin(a)) * 0.11
					var am := MK.box(n, Vector3(0.1, 0.012, 0.015), arm * 0.5, Color("90a4ae"), 0.4)
					am.rotation.y = -a
					var rot := MK.cyl(n, 0.045, 0.004, arm + Vector3(0, 0.02, 0), Color(0.2, 0.2, 0.2), Vector3.ZERO, 0.0, 16)
					(rot.material_override as StandardMaterial3D).albedo_color = Color(0.15, 0.15, 0.15, 0.4)
					(rot.material_override as StandardMaterial3D).transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				_emit(MK.cyl(n, 0.02, 0.01, Vector3(0, -0.025, 0), Color("fff8e1"), Vector3.ZERO, 0.0, 12), Color("fff8e1"), 4.0)
				var dl := SpotLight3D.new()
				dl.rotation_degrees = Vector3(-90, 0, 0)
				dl.light_energy = 1.5
				dl.spot_range = 2.0
				dl.spot_angle = 30
				n.add_child(dl)
				out["drone"] = n


# ---------------------------------------------------------------- fuori: la scrivania del costruttore

static func _backdrop(root: Node3D) -> void:
	# piano di legno della scrivania
	var desk := MeshInstance3D.new()
	var dm := PlaneMesh.new()
	dm.size = Vector2(260, 260)
	desk.mesh = dm
	desk.position = Vector3(0, -0.03, 0)
	desk.material_override = _shader("""
shader_type spatial;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vn(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y);
}
void fragment() {
	// assi da 2 m con le venature
	float plank = floor(wp.z / 6.0);
	float x = wp.x + h(vec2(plank, 1.0)) * 40.0;
	float grain = sin((wp.z * 3.0 + vn(vec2(x * 0.15, wp.z * 0.6)) * 6.0) * 2.4) * 0.5 + 0.5;
	float fine = vn(vec2(x * 4.0, wp.z * 30.0));
	vec3 a = vec3(0.42, 0.26, 0.14);
	vec3 b = vec3(0.6, 0.4, 0.23);
	vec3 c = mix(a, b, grain * 0.7 + fine * 0.3) * (0.9 + 0.15 * h(vec2(plank, 3.0)));
	float gap = 1.0 - smoothstep(0.0, 0.03, abs(fract(wp.z / 6.0) - 0.0) * 6.0);
	c *= 1.0 - gap * 0.5;
	ALBEDO = c;
	ROUGHNESS = 0.45 + fine * 0.2;
}
""")
	root.add_child(desk)
	# la stanza intorno alla scrivania, lontana e velata dalla nebbia: niente vuoto nero sopra i muri
	var room := MeshInstance3D.new()
	var bx := BoxMesh.new()
	bx.size = Vector3(150, 60, 150)
	bx.flip_faces = true
	room.mesh = bx
	room.position = Vector3(0, 28, 0)
	room.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	room.material_override = _shader("""
shader_type spatial;
render_mode cull_disabled;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vn(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y);
}
void fragment() {
	// intonaco caldo, più scuro in alto, con una leggera macchia di luce
	float u = abs(wp.x) > 74.0 ? wp.z : wp.x;
	vec3 c = vec3(0.3, 0.27, 0.23) * (0.88 + 0.12 * vn(vec2(u, wp.y) * 0.15));
	c *= mix(1.0, 0.45, smoothstep(2.0, 45.0, wp.y));
	ALBEDO = c;
	ROUGHNESS = 0.95;
}
""")
	root.add_child(room)
	# tappetino da taglio verde con la griglia (1 quadretto = 1 cm in scala mini 4WD)
	var mat := MeshInstance3D.new()
	var mm := PlaneMesh.new()
	mm.size = Vector2(17.0, 16.0)
	mat.mesh = mm
	mat.position = Vector3(0, -0.012, 1.4)
	mat.material_override = _shader("""
shader_type spatial;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 g = abs(fract(wp.xz / 0.333) - 0.5);
	vec2 G = abs(fract(wp.xz / 1.665) - 0.5);
	float thin = 1.0 - smoothstep(0.0, 0.025, 0.5 - max(g.x, g.y));
	float thick = 1.0 - smoothstep(0.0, 0.012, 0.5 - max(G.x, G.y));
	vec3 c = vec3(0.07, 0.36, 0.25);
	c = mix(c, vec3(0.75, 0.9, 0.8), thin * 0.25 + thick * 0.5);
	ALBEDO = c;
	ROUGHNESS = 0.75;
}
""")
	root.add_child(mat)
	# pezzo di pista da mini 4WD che arriva al portone
	var road := MK.box(root, Vector3(1.9, 0.02, 5.6), Vector3(0, -0.006, DOOR_Z + 2.9), Color("2c2f36"))
	(road.material_override as StandardMaterial3D).roughness = 0.6
	for sx in [-1.0, 1.0]:
		MK.box(root, Vector3(0.08, 0.12, 5.4), Vector3(sx * 1.0, 0.06, DOOR_Z + 3.0), Color("1e88e5"))
		MK.box(root, Vector3(0.03, 0.002, 5.4), Vector3(sx * 0.82, 0.006, DOOR_Z + 3.0), Color("f5f5f5"))
	for k in 6:
		MK.box(root, Vector3(0.03, 0.002, 0.4), Vector3(0, 0.006, DOOR_Z + 0.9 + k * 0.9), Color("ffd23f"))
	# tazza del caffè
	var mug := Node3D.new()
	mug.position = Vector3(-8.2, 0, 7.4)
	root.add_child(mug)
	MK.cyl(mug, 0.55, 1.1, Vector3(0, 0.55, 0), Color("f2efe9"), Vector3.ZERO, 0.0, 32)
	MK.cyl(mug, 0.5, 0.02, Vector3(0, 1.0, 0), Color("3b2414"), Vector3.ZERO, 0.0, 32)
	MK.cyl(mug, 0.552, 0.25, Vector3(0, 0.6, 0), Color("ff8a1f"), Vector3.ZERO, 0.0, 32)
	_torus(mug, 0.24, 0.34, Vector3(0.58, 0.6, 0), Color("f2efe9"), Vector3(90, 0, 0))
	# matita
	var pen := Node3D.new()
	pen.position = Vector3(7.4, 0.06, 6.6)
	pen.rotation_degrees.y = 28
	root.add_child(pen)
	MK.cyl(pen, 0.06, 2.6, Vector3.ZERO, Color("ffc107"), Vector3(0, 0, 90), 0.0, 6)
	var tip := MeshInstance3D.new()
	var tc := CylinderMesh.new()
	tc.top_radius = 0.0
	tc.bottom_radius = 0.06
	tc.height = 0.3
	tc.radial_segments = 6
	tip.mesh = tc
	tip.material_override = MK.mat(Color("e8c79a"))
	tip.rotation_degrees = Vector3(0, 0, -90)
	tip.position = Vector3(1.45, 0, 0)
	pen.add_child(tip)
	MK.cyl(pen, 0.062, 0.12, Vector3(-1.34, 0, 0), Color("b0b6bd"), Vector3(0, 0, 90), 0.8, 10)
	MK.cyl(pen, 0.06, 0.16, Vector3(-1.48, 0, 0), Color("f48fb1"), Vector3(0, 0, 90), 0.0, 10)
	# righello trasparente lungo il fondo
	var rul := MK.box(root, Vector3(9.0, 0.03, 0.75), Vector3(0.5, 0.0, ROOM.position.y - 1.35), Color(0.85, 0.95, 1.0))
	var rm := rul.material_override as StandardMaterial3D
	rm.albedo_color = Color(0.8, 0.92, 1.0, 0.35)
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rm.roughness = 0.1
	for k in 46:
		var tall := 0.25 if k % 5 == 0 else 0.13
		MK.box(root, Vector3(0.015, 0.002, tall), Vector3(-4.0 + k * 0.2, 0.017, ROOM.position.y - 1.35 + 0.375 - tall * 0.5), Color("263238"))
	# due pile stilo
	for k in 2:
		var bt := Node3D.new()
		bt.position = Vector3(7.2, 0.15, -1.2 + k * 0.4)
		bt.rotation_degrees.y = 8 + k * 6
		root.add_child(bt)
		MK.cyl(bt, 0.15, 1.2, Vector3.ZERO, Color("1b1b1b"), Vector3(0, 0, 90), 0.3, 20)
		MK.cyl(bt, 0.152, 0.4, Vector3(0.38, 0, 0), Color("ff8a1f"), Vector3(0, 0, 90), 0.3, 20)
		MK.cyl(bt, 0.05, 0.05, Vector3(0.62, 0, 0), Color("c0c0c0"), Vector3(0, 0, 90), 0.9, 12)
	# rocchetto di stagno e viti sparse
	_torus(root, 0.12, 0.45, Vector3(-7.6, 0.13, -2.6), Color("b0bec5"), Vector3.ZERO)
	MK.cyl(root, 0.13, 0.26, Vector3(-7.6, 0.13, -2.6), Color("e53935"), Vector3.ZERO, 0.0, 20)
	for s in [Vector3(6.3, 0, 2.4), Vector3(6.6, 0, 2.9), Vector3(-6.4, 0, 5.4), Vector3(5.9, 0, -3.4)]:
		MK.cyl(root, 0.06, 0.04, s + Vector3(0, 0.02, 0), Color("9e9e9e"), Vector3.ZERO, 0.8, 6)
		MK.cyl(root, 0.025, 0.22, s + Vector3(0.12, 0.025, 0), Color("bdbdbd"), Vector3(0, 0, 90), 0.8, 8)
	# scatola del kit con il coperchio colorato
	var box := Node3D.new()
	box.position = Vector3(-8.6, 0, 1.0)
	box.rotation_degrees.y = -12
	root.add_child(box)
	MK.box(box, Vector3(2.4, 0.6, 3.6), Vector3(0, 0.3, 0), Color("f5f5f5"))
	MK.box(box, Vector3(2.42, 0.04, 3.62), Vector3(0, 0.6, 0), Color("ff8a1f"))
	MK.box(box, Vector3(2.0, 0.005, 0.5), Vector3(0, 0.625, -1.1), Color("1f2d3d"))
	MK.box(box, Vector3(1.4, 0.005, 1.2), Vector3(0, 0.625, 0.6), Color("1e88e5"))
	# gomme di ricambio
	for k in 3:
		_torus(root, 0.1, 0.2, Vector3(6.4 + k * 0.5, 0.06, 4.2 + (k % 2) * 0.3), Color("151515"), Vector3.ZERO)
