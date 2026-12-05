extends RefCounted
## Banco da lavoro dell'officina: tavolo in legno, tappetino da taglio, tester,
## saldatore, componenti sparsi e attrezzi. Tutto generato dal codice.

const MK = preload("res://scripts/mesh_kit.gd")

const GP = preload("res://scripts/garage_props.gd")
const EnvLook = preload("res://scripts/env_look.gd")

const NOISE := """
float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vn(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) { float r = 0.0; float a = 0.5; for (int i = 0; i < 4; i++) { r += a * vn(p); p *= 2.07; a *= 0.5; } return r; }
"""

## Tappetino da taglio: gomma verde scuro, griglia stampata, graffi di lama.
const MAT_SHADER := "shader_type spatial;
varying vec3 lp;
void vertex() { lp = VERTEX; }
" + NOISE + """
float grid(vec2 p, float w) { vec2 g = abs(fract(p - 0.5) - 0.5) / max(fwidth(p), vec2(0.0001)); return 1.0 - smoothstep(w, w + 1.0, min(g.x, g.y)); }
void fragment() {
	vec2 p = lp.xz;
	vec3 c = vec3(0.012, 0.075, 0.055) * (0.85 + 0.3 * fbm(p * 5.0));
	float inside = step(abs(p.x), 1.66) * step(abs(p.y), 1.21);
	float l = max(grid(p * 10.0, 0.1) * 0.16, grid(p * 2.0, 0.5) * 0.5) * inside;
	c = mix(c, vec3(0.42, 0.5, 0.36), l);
	float cut = smoothstep(0.985, 1.0, vn(vec2(p.x * 2.0 + p.y * 1.1, p.y * 90.0 - p.x * 60.0))) * 0.35;
	c = mix(c, vec3(0.1, 0.17, 0.13), cut);
	ALBEDO = c;
	ROUGHNESS = 0.62 + 0.15 * fbm(p * 18.0);
	SPECULAR = 0.35;
}
"""

## Piano in listellare di faggio oliato (listelli da 4,5 cm incollati, teste sfalsate): venature,
## tinta diversa da listello a listello, graffi, aloni scuri d'olio, bruciature di saldatore.
## La lucidità cambia con l'usura (dove si lavora è più opaco).
const WOOD_SHADER := "shader_type spatial;
varying vec3 wp;
void vertex() { wp = VERTEX; }
" + NOISE + """
void fragment() {
	vec2 p = wp.xz;
	float W = 0.45;
	float row = floor(p.y / W);
	float off = h(vec2(row, 3.0)) * 9.0;
	float plank = floor((p.x + off) / 4.2);
	float id = h(vec2(row, plank));
	// venature lunghe e ondulate lungo il listello, con qualche nodo
	vec2 q = vec2((p.x + off) * 0.9 + id * 50.0, (p.y - row * W) * 14.0 + id * 9.0);
	float warp = fbm(q * vec2(0.12, 0.25)) * 3.0;
	float rings = sin((q.y + warp) * 3.2) * 0.5 + 0.5;
	rings = pow(rings, 3.0);
	float pores = vn(vec2(q.x * 9.0, q.y * 2.5));
	vec3 light = vec3(0.46, 0.29, 0.16);
	vec3 dark = vec3(0.3, 0.17, 0.085);
	vec3 c = mix(light, dark, rings * 0.55 + pores * 0.15);
	c *= 0.8 + 0.35 * id;
	c = mix(c, c * vec3(1.08, 0.95, 0.85), h(vec2(row, plank + 7.0)) * 0.5);
	// fughe tra i listelli e teste
	float sy = min(fract(p.y / W), 1.0 - fract(p.y / W)) * W;
	float sx = min(fract((p.x + off) / 4.2), 1.0 - fract((p.x + off) / 4.2)) * 4.2;
	float seam = smoothstep(0.0, 0.01, sy) * smoothstep(0.0, 0.015, sx);
	c *= mix(0.55, 1.0, seam);
	// usura: graffi sottili, aloni d'olio, bruciature
	float scratch = smoothstep(0.97, 1.0, vn(vec2(p.x * 2.0 + p.y * 0.7, p.y * 120.0 - p.x * 40.0)));
	c = mix(c, c * 1.25 + 0.03, scratch * 0.35);
	float stain = smoothstep(0.62, 0.85, fbm(p * 0.35 + 4.0));
	c *= 1.0 - stain * 0.3;
	float burn = smoothstep(0.82, 0.9, fbm(p * 1.4 + 11.0));
	c = mix(c, vec3(0.05, 0.03, 0.02), burn * 0.6);
	float use = 1.0 - smoothstep(1.5, 4.0, length(p));
	ALBEDO = c;
	ROUGHNESS = clamp(0.42 + 0.18 * pores + use * 0.18 + scratch * 0.2 - stain * 0.15 + burn * 0.3, 0.2, 0.95);
	SPECULAR = 0.45;
	vec2 e = vec2(0.004, 0.0);
	float hy = vn(vec2(q.x * 9.0, (q.y + e.x * 14.0) * 2.5)) - pores;
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(0.0, 0.0, hy, 0.0)).xyz * 0.25 * seam);
}
"""


static func _shader_mat(code: String) -> ShaderMaterial:
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = code
	sm.shader = sh
	return sm


static func build(root: Node3D) -> void:
	# luce e ambiente più naturali (vedi env_look.gd)
	var env := EnvLook.find_env(root)
	if env:
		EnvLook.apply_workshop(env)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	# tavolo
	var top := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(13, 8.6)
	top.mesh = pm
	top.material_override = _shader_mat(WOOD_SHADER)
	top.position.y = -0.012
	root.add_child(top)
	# tappetino da taglio sotto la macchina
	var mat := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(3.6, 0.012, 2.7)
	mat.mesh = bm
	mat.material_override = _shader_mat(MAT_SHADER)
	mat.position.y = -0.006
	root.add_child(mat)

	# bordo del tavolo e pavimento scuro sotto
	var edge := MK.box(root, Vector3(13.0, 0.4, 0.12), Vector3(0, -0.215, 4.3), Color("5c3a22"))
	(edge.material_override as StandardMaterial3D).roughness = 0.6
	for x in [-6.5, 6.5]:
		MK.box(root, Vector3(0.12, 0.4, 8.6), Vector3(x, -0.215, 0), Color("5c3a22"))
	MK.box(root, Vector3(60, 0.1, 60), Vector3(0, -9.0, 0), Color("3a3d43"))
	# attrezzi modellati in Blender
	GP._prop(root, "wall", Vector3(0, 0, -4.2), 0.0, "bench")
	GP._prop(root, "organizer", Vector3(-4.3, 0, -3.1), 12.0, "bench")
	GP._prop(root, "solder", Vector3(-3.6, 0, -0.9), 28.0, "bench")
	GP._prop(root, "multimeter", Vector3(3.0, 0, -1.2), -22.0, "bench")
	GP._prop(root, "tools", Vector3(3.4, 0, 1.7), -8.0, "bench")
	GP._prop(root, "lamp", Vector3(1.4, 0, -3.1), 0.0, "bench")
	_wire_spool(root, Vector3(-2.7, 0, 1.4), Color("8e1c1c"))
	_wire_spool(root, Vector3(-3.1, 0, 1.95), Color("1a1a1a"))
	# gomme e un motore di ricambio
	for i in 3:
		_spare_tire(root, Vector3(-2.0 + i * 0.36, 0, -2.1 + rng.randf_range(-0.1, 0.1)), Color("1a1a1a") if i != 1 else Color("c62828"))
	_spare_motor(root, Vector3(1.9, 0, -1.9), 35.0)
	_aa_pair(root, Vector3(-1.9, 0, 2.2), 80.0)
	# componenti sparsi sul tavolo, lontano dalla macchina
	var n := 0
	while n < 26:
		var p := Vector3(rng.randf_range(-3.6, 3.6), 0, rng.randf_range(-2.6, 2.6))
		if absf(p.x) < 1.9 and absf(p.z) < 1.45:
			continue
		var rot := rng.randf_range(0, 360)
		match n % 5:
			0, 1:
				_resistor(root, p, rot, rng)
			2:
				_capacitor(root, p, rng)
			3:
				_led(root, p, rot, rng)
			4:
				_screw(root, p, rot)
		n += 1


static func _node(root: Node3D, pos: Vector3, yaw: float) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	n.rotation_degrees.y = yaw
	root.add_child(n)
	return n


static func _multimeter(root: Node3D, pos: Vector3, yaw: float) -> void:
	var n := _node(root, pos, yaw)
	MK.box(n, Vector3(0.62, 0.14, 1.05), Vector3(0, 0.07, 0), Color("f6b81a"))
	MK.box(n, Vector3(0.52, 0.03, 0.92), Vector3(0, 0.15, 0), Color("2b2b2b"))
	MK.box(n, Vector3(0.4, 0.012, 0.22), Vector3(0, 0.168, -0.28), Color("9fb8a0"), 0.0)
	# cifre sul display
	var lab := Label3D.new()
	lab.text = "3.02"
	lab.font_size = 64
	lab.pixel_size = 0.0022
	lab.modulate = Color("1d2a1d")
	lab.outline_size = 0
	lab.rotation_degrees = Vector3(-90, 0, 0)
	lab.position = Vector3(0, 0.176, -0.28)
	n.add_child(lab)
	MK.cyl(n, 0.14, 0.04, Vector3(0, 0.18, 0.08), Color("3a3a3a"), Vector3.ZERO, 0.2)
	MK.box(n, Vector3(0.03, 0.02, 0.16), Vector3(0, 0.205, 0.05), Color("eeeeee"))
	for i in 3:
		MK.cyl(n, 0.035, 0.03, Vector3(-0.14 + i * 0.14, 0.17, 0.36), [Color("111111"), Color("c62828"), Color("c62828")][i], Vector3.ZERO, 0.4)
	# puntali con i cavi
	_cable(n, Vector3(0, 0.18, 0.36), Vector3(-0.5, 0.02, 0.9), Vector3(-0.9, 0.02, 0.5), Color("111111"))
	_cable(n, Vector3(0.14, 0.18, 0.36), Vector3(0.4, 0.02, 1.0), Vector3(0.1, 0.02, 1.35), Color("c62828"))
	for pr in [[Vector3(-0.9, 0.025, 0.5), Color("111111"), 60.0], [Vector3(0.1, 0.025, 1.35), Color("c62828"), -20.0]]:
		var p := Node3D.new()
		p.position = pr[0]
		p.rotation_degrees.y = pr[2]
		n.add_child(p)
		MK.cyl(p, 0.025, 0.3, Vector3(0, 0, -0.15), pr[1], Vector3(90, 0, 0), 0.1, 10)
		MK.cyl(p, 0.008, 0.14, Vector3(0, 0, -0.37), Color("cfd3d6"), Vector3(90, 0, 0), 0.9, 6)


static func _cable(n: Node3D, a: Vector3, mid: Vector3, b: Vector3, col: Color) -> void:
	var pts := []
	for i in 13:
		var t := i / 12.0
		pts.append(a.lerp(mid, t).lerp(mid.lerp(b, t), t))
	for i in 12:
		var p0: Vector3 = pts[i]
		var p1: Vector3 = pts[i + 1]
		var mi := MK.cyl(n, 0.012, p0.distance_to(p1) + 0.01, (p0 + p1) * 0.5, col, Vector3.ZERO, 0.0, 6)
		var dir := (p1 - p0).normalized()
		if absf(dir.dot(Vector3.UP)) < 0.999:
			mi.basis = Basis(Quaternion(Vector3.UP, dir))


static func _soldering_station(root: Node3D, pos: Vector3, yaw: float) -> void:
	var n := _node(root, pos, yaw)
	# centralina
	MK.box(n, Vector3(0.7, 0.42, 0.55), Vector3(0, 0.21, 0), Color("3c4650"))
	MK.box(n, Vector3(0.5, 0.18, 0.02), Vector3(0, 0.28, -0.28), Color("1b1f24"))
	var lab := Label3D.new()
	lab.text = "350°"
	lab.font_size = 64
	lab.pixel_size = 0.002
	lab.modulate = Color("ff5a3c")
	lab.position = Vector3(0, 0.28, -0.292)
	lab.rotation_degrees = Vector3(0, 180, 0)
	n.add_child(lab)
	MK.cyl(n, 0.06, 0.04, Vector3(0.22, 0.12, -0.29), Color("d0d0d0"), Vector3(90, 0, 0), 0.6)
	# supporto a spirale con il saldatore
	var s := Node3D.new()
	s.position = Vector3(0.75, 0, 0.1)
	n.add_child(s)
	MK.cyl(s, 0.2, 0.05, Vector3(0, 0.025, 0), Color("2a2a2a"), Vector3.ZERO, 0.3)
	MK.box(s, Vector3(0.18, 0.04, 0.14), Vector3(0.0, 0.065, 0.06), Color("f3d34a"))  # spugnetta
	var coil := Node3D.new()
	coil.position = Vector3(0, 0.22, -0.02)
	coil.rotation_degrees = Vector3(-35, 0, 0)
	s.add_child(coil)
	for i in 6:
		var tor := TorusMesh.new()
		tor.inner_radius = 0.045
		tor.outer_radius = 0.058
		MK.mesh(coil, tor, Vector3(0, -0.12 + i * 0.045, 0), MK.mat(Color("c7ccd1"), 0.9, 0.3))
	MK.cyl(coil, 0.035, 0.32, Vector3(0, 0.05, 0), Color("1565c0"), Vector3.ZERO, 0.1, 14)
	MK.cyl(coil, 0.018, 0.2, Vector3(0, -0.2, 0), Color("b0b4b8"), Vector3.ZERO, 0.9, 10)
	MK.cyl(coil, 0.006, 0.08, Vector3(0, -0.33, 0), Color("8d6e63"), Vector3.ZERO, 0.8, 6)
	_cable(n, Vector3(0.3, 0.12, 0.28), Vector3(0.5, 0.02, 0.7), Vector3(0.75, 0.35, 0.05), Color("222222"))
	# bobina di stagno
	var sp := Node3D.new()
	sp.position = Vector3(-0.6, 0, 0.35)
	n.add_child(sp)
	MK.cyl(sp, 0.13, 0.12, Vector3(0, 0.06, 0), Color("c7ccd1"), Vector3.ZERO, 0.85)
	MK.cyl(sp, 0.15, 0.015, Vector3(0, 0.125, 0), Color("e53935"))
	MK.cyl(sp, 0.15, 0.015, Vector3(0, 0.005, 0), Color("e53935"))


static func _parts_box(root: Node3D, pos: Vector3, yaw: float) -> void:
	var n := _node(root, pos, yaw)
	MK.box(n, Vector3(1.2, 0.14, 0.8), Vector3(0, 0.07, 0), Color("4a5a6a"))
	var cols := [Color("e53935"), Color("fdd835"), Color("43a047"), Color("1e88e5"), Color("bdbdbd"), Color("8e24aa")]
	for i in 3:
		for j in 2:
			var c := Vector3(-0.4 + i * 0.4, 0.15, -0.2 + j * 0.4)
			MK.box(n, Vector3(0.36, 0.02, 0.36), c, Color("2e3a46"))
			for k in 5:
				var o := Vector3(sin(k * 2.3 + i) * 0.1, 0.02, cos(k * 1.7 + j) * 0.1)
				MK.cyl(n, 0.03, 0.03, c + o, cols[(i * 2 + j) % cols.size()], Vector3(90, k * 40.0, 0), 0.2, 10)
	# coperchio trasparente aperto
	var lid := MK.mesh(n, BoxMesh.new(), Vector3(0, 0.45, -0.42), MK.mat(Color("bfe3ff"), 0.0, 0.1, 0.25), Vector3(-80, 0, 0))
	lid.scale = Vector3(1.2, 0.8, 0.02)


static func _lamp(root: Node3D, pos: Vector3) -> void:
	var n := _node(root, pos, 0.0)
	MK.cyl(n, 0.3, 0.06, Vector3(0, 0.03, 0), Color("2b2b2b"), Vector3.ZERO, 0.4)
	MK.cyl(n, 0.025, 1.2, Vector3(0, 0.6, 0.2), Color("cfd3d6"), Vector3(-18, 0, 0), 0.9, 10)
	MK.cyl(n, 0.025, 1.0, Vector3(0, 1.3, 0.8), Color("cfd3d6"), Vector3(-75, 0, 0), 0.9, 10)
	var head := MK.cyl(n, 0.22, 0.25, Vector3(0, 1.38, 1.3), Color("ff8a1f"), Vector3(60, 0, 0), 0.3)
	head.mesh.top_radius = 0.1
	MK.cyl(n, 0.15, 0.01, Vector3(0, 1.3, 1.38), Color("fffbe6"), Vector3(60, 0, 0))


static func _screwdriver(root: Node3D, pos: Vector3, yaw: float) -> void:
	var n := _node(root, pos, yaw)
	MK.cyl(n, 0.05, 0.32, Vector3(0, 0.05, 0), Color("e53935"), Vector3(90, 0, 0), 0.1, 8)
	MK.cyl(n, 0.012, 0.4, Vector3(0, 0.05, -0.36), Color("c7ccd1"), Vector3(90, 0, 0), 0.9, 8)


static func _tweezers(root: Node3D, pos: Vector3, yaw: float) -> void:
	var n := _node(root, pos, yaw)
	for s in [-1.0, 1.0]:
		MK.box(n, Vector3(0.02, 0.008, 0.5), Vector3(s * 0.025, 0.008, 0), Color("b0b4b8"), 0.9, Vector3(0, s * 3.0, 0))


static func _wire_spool(root: Node3D, pos: Vector3, col: Color) -> void:
	var n := _node(root, pos, 0.0)
	MK.cyl(n, 0.2, 0.14, Vector3(0, 0.07, 0), col, Vector3.ZERO, 0.1)
	MK.cyl(n, 0.24, 0.015, Vector3(0, 0.145, 0), Color("eeeeee"))
	MK.cyl(n, 0.24, 0.015, Vector3(0, 0.005, 0), Color("eeeeee"))
	MK.cyl(n, 0.06, 0.16, Vector3(0, 0.08, 0), Color("444444"))


static func _spare_tire(root: Node3D, pos: Vector3, col: Color) -> void:
	var n := _node(root, pos, 0.0)
	var tor := TorusMesh.new()
	tor.inner_radius = 0.07
	tor.outer_radius = 0.13
	var ti := MK.mesh(n, tor, Vector3(0, 0.05, 0), MK.mat(col, 0.0, 0.9))
	ti.scale = Vector3(1, 1.6, 1)
	MK.cyl(n, 0.075, 0.09, Vector3(0, 0.05, 0), Color("fdd835"), Vector3.ZERO, 0.3)


static func _spare_motor(root: Node3D, pos: Vector3, yaw: float) -> void:
	var n := _node(root, pos, yaw)
	var can := MK.cyl(n, 0.1, 0.22, Vector3(0, 0.08, 0), Color("c7ccd1"), Vector3(0, 0, 90), 0.85)
	can.scale = Vector3(0.78, 1, 1)
	MK.cyl(n, 0.012, 0.36, Vector3(0, 0.08, 0), Color("c7ccd1"), Vector3(0, 0, 90), 0.9, 8)


static func _aa_pair(root: Node3D, pos: Vector3, yaw: float) -> void:
	var n := _node(root, pos, yaw)
	for x in [-0.08, 0.08]:
		MK.cyl(n, 0.072, 0.5, Vector3(x, 0.072, 0), Color("43a047"), Vector3(90, 0, 0), 0.2)
		MK.cyl(n, 0.073, 0.1, Vector3(x, 0.072, -0.2), Color("212121"), Vector3(90, 0, 0), 0.2)


static func _resistor(root: Node3D, pos: Vector3, yaw: float, rng: RandomNumberGenerator) -> void:
	var n := _node(root, pos, yaw)
	MK.cyl(n, 0.004, 0.36, Vector3(0, 0.025, 0), Color("c7ccd1"), Vector3(0, 0, 90), 0.9, 6)
	MK.cyl(n, 0.025, 0.12, Vector3(0, 0.025, 0), Color("e8d5a8"), Vector3(0, 0, 90), 0.0, 10)
	var bands := [Color("8d6e63"), Color("212121"), Color("e53935"), Color("ff9800"), Color("fdd835"), Color("d4af37")]
	for i in 4:
		MK.cyl(n, 0.026, 0.012, Vector3(-0.04 + i * 0.025, 0.025, 0), bands[rng.randi() % bands.size()], Vector3(0, 0, 90), 0.0, 10)


static func _capacitor(root: Node3D, pos: Vector3, rng: RandomNumberGenerator) -> void:
	var n := _node(root, pos, 0.0)
	var r := rng.randf_range(0.03, 0.05)
	var h := rng.randf_range(0.08, 0.13)
	MK.cyl(n, r, h, Vector3(0, h * 0.5, 0), Color("1e3a8a") if rng.randf() > 0.4 else Color("212121"), Vector3.ZERO, 0.3, 14)
	MK.box(n, Vector3(0.012, h * 0.98, r * 0.6), Vector3(r * 0.95, h * 0.5, 0), Color("cfd8dc"))


static func _led(root: Node3D, pos: Vector3, yaw: float, rng: RandomNumberGenerator) -> void:
	var n := _node(root, pos, yaw)
	var col: Color = [Color("ff1744"), Color("00e676"), Color("2979ff"), Color("ffea00")][rng.randi() % 4]
	var body := Node3D.new()
	body.rotation_degrees = Vector3(0, 0, 90)
	body.position.y = 0.025
	n.add_child(body)
	MK.cyl(body, 0.024, 0.05, Vector3.ZERO, col, Vector3.ZERO, 0.0, 12)
	var sph := SphereMesh.new()
	sph.radius = 0.024
	sph.height = 0.048
	MK.mesh(body, sph, Vector3(0, 0.025, 0), MK.mat(col, 0.0, 0.2))
	MK.cyl(n, 0.003, 0.2, Vector3(-0.12, 0.02, 0.008), Color("c7ccd1"), Vector3(0, 0, 90), 0.9, 6)
	MK.cyl(n, 0.003, 0.17, Vector3(-0.11, 0.02, -0.008), Color("c7ccd1"), Vector3(0, 0, 90), 0.9, 6)


static func _screw(root: Node3D, pos: Vector3, yaw: float) -> void:
	var n := _node(root, pos, yaw)
	MK.cyl(n, 0.012, 0.12, Vector3(0, 0.014, 0), Color("b0b4b8"), Vector3(0, 0, 90), 0.9, 8)
	MK.cyl(n, 0.026, 0.02, Vector3(0.065, 0.02, 0), Color("b0b4b8"), Vector3(0, 0, 90), 0.9, 12)
