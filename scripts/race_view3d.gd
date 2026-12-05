extends Node3D
## Vista 3D della gara: pista a tre corsie con pareti, salto, salita, ponte del cambio corsia,
## curve sopraelevate, prato con alberi e telecamera solo da dietro.
## La simulazione resta quella della pista 2D (track.gd, race_car.gd): qui la si disegna in 3D.

const Track = preload("res://scripts/track.gd")
const PM = preload("res://scripts/part_models.gd")
const MK = preload("res://scripts/mesh_kit.gd")
const BL = preload("res://scripts/build_logic.gd")
const Tracks = preload("res://scripts/tracks.gd")
const SkillFx = preload("res://scripts/skill_fx.gd")
const Look = preload("res://scripts/look.gd")
const CarFx = preload("res://scripts/car_fx.gd")
const EnvLook = preload("res://scripts/env_look.gd")
const SK = preload("res://scripts/scenery_kit.gd")
const TerrainLand = preload("res://scripts/terrain_land.gd")

const S := 0.03            # unità 3D per pixel della pista 2D (corsia 38 px = 114 mm)
const WALL_H := 0.4
const WALL_T := 0.045
const CAR_K := 0.9         # macchine un filo più piccole della corsia: i rullini toccano il muro, non lo bucano
const RAMP_N := 6
const BANK_DEG := 14.0
const TUNNEL_H := 2.6

var track: Track
var bank := PackedFloat32Array()
var jump_runs: Array = []
var car_nodes := {}
var skill_fx: Node3D
var cam: Camera3D
var cam_fwd := Vector3.FORWARD
var cam_up := Vector3.UP
var _cam_init := false
var th: Dictionary = {}
var car_fx := {}
var car_size := {}           # macchina -> Vector2(mezza larghezza, mezza lunghezza) in pixel della pista
var aura := {}
var steer := {}              # macchina -> [corsia della volta prima, sterzata disegnata]
var _shake := 0.0
var land: TerrainLand = null   # paesaggio Terrain3D (piste con "t3d" nel tema)
var ext := Vector2(35, 30)   # mezza larghezza e mezza altezza della pista (unita 3D)


func setup(p_track: Track, cars: Array, builds: Array, p_theme: Dictionary = {}) -> void:
	track = p_track
	th = p_theme if not p_theme.is_empty() else Tracks.THEMES["prato"]
	bank = track.bank
	jump_runs = track.jump_runs
	_environment()
	_track_mesh()
	_decks()
	_scenery()
	for k in cars.size():
		var holder := Node3D.new()
		add_child(holder)
		var inner := Node3D.new()
		holder.add_child(inner)
		var look := {"lights": th.get("lamps", false)}
		if cars[k].is_player:
			look = Game.car_look()
			look["lights"] = th.get("lamps", false)
		PM.build_car(inner, builds[k], cars[k].color, true, 1.0, look)
		inner.scale = Vector3.ONE * CAR_K
		car_nodes[cars[k]] = holder
		car_size[cars[k]] = _half_size(inner)
		car_fx[cars[k]] = CarFx.attach(inner, builds[k], th.get("lamps", false), cars[k].is_player)
	skill_fx = SkillFx.new()
	add_child(skill_fx)
	skill_fx.setup(cars, car_nodes)
	cam = Camera3D.new()
	cam.fov = 62
	cam.near = 0.05
	cam.far = 600
	add_child(cam)
	cam.current = true


# ---------------------------------------------------------------- punti della pista (il profilo 3D lo calcola track.gd)

func _lerp_arr(arr: PackedFloat32Array, idx: float) -> float:
	var n := track.n
	var i := floori(idx)
	var t := idx - i
	return lerpf(arr[posmod(i, n)], arr[posmod(i + 1, n)], t)


## Punto della superficie: idx lungo la pista, o = spostamento laterale in pixel.
func surface(idx: float, o: float) -> Vector3:
	return track.pos3_at(idx, o) * S


## Punto della pista nel campione k: o = spostamento laterale (pixel), dy = sollevamento (unità 3D).
func _pt(k: int, o: float, dy := 0.0) -> Vector3:
	var kk := posmod(k, track.n)
	return (track.p3[kk] + track.r3[kk] * o) * S + track.u3[kk] * dy


func _hy(k: int) -> float:
	return track.p3[posmod(k, track.n)].y * S


# ---------------------------------------------------------------- pista

func _track_mesh() -> void:
	var n := track.n
	var road := SurfaceTool.new()
	road.begin(Mesh.PRIMITIVE_TRIANGLES)
	var walls := SurfaceTool.new()
	walls.begin(Mesh.PRIMITIVE_TRIANGLES)
	var base := SurfaceTool.new()
	base.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tun := SurfaceTool.new()
	tun.begin(Mesh.PRIMITIVE_TRIANGLES)
	var glow := SurfaceTool.new()
	glow.begin(Mesh.PRIMITIVE_TRIANGLES)
	var W: float = Track.LANE_W
	var edge := Track.EDGE
	var asphalt := Color("3a3d42")
	var in_jump := PackedByteArray()
	in_jump.resize(n)
	for k in n:
		in_jump[k] = 1 if track.zones[k] == Track.Zone.JUMP else 0
	var dist := 0.0
	var has_tunnel := false
	for k in n:
		var k1 := k + 1
		var d0 := dist
		dist += track.seg_len(1.0, k) * S
		if in_jump[k] == 1 or in_jump[k1 % n] == 1:
			continue
		var zone := track.zones[k]
		var crossing := track.cross[k] == 1
		var curve := absf(track.curv_sign[k]) > 0.0 and track.radius_at(1.0, k) < 2000.0
		# bordi di ogni corsia (nel bivio una corsia si stacca e ha i suoi bordi e le sue pareti)
		var ea := _lane_edges(k)
		var eb := _lane_edges(k1)
		for L in 3:
			var lo: float = ea[L][2]
			var o0: float = ea[L][0]
			var o1: float = ea[L][1]
			var lo_b: float = eb[L][2]
			var col := asphalt
			var lines := 1.0
			match track.surf_at(L, k):
				Track.Surf.ICE:
					col = Color("cfe6f2") if (k / 5) % 2 == 0 else Color("bcdcec")
					lines = 0.4
				Track.Surf.SAND:
					col = Color("d29c4e") if (k / 3) % 2 == 0 else Color("c08a3e")
					lines = 0.0
				Track.Surf.ARROWS:
					col = Color("f2c12e") if (k / 3) % 3 == 0 else asphalt
			if zone == Track.Zone.CHANGER:
				col = Color("5a5f66") if (k / 4) % 2 == 0 else Color("c8661a")
				lines = 0.0
			if zone == Track.Zone.SWITCH:
				col = Color("5a5f66") if (k / 4) % 2 == 0 else Color("2f6fd0")
				lines = 0.0
			if crossing:
				col = Color("e8c021") if (k / 2) % 2 == 0 else Color("2a2c30")
				lines = 0.0
			if zone == Track.Zone.LOOP and (k / 3) % 2 == 0:
				col = Color("44474d")
			if _is_ramp(k) or _in_kick(k):
				col = Color("f2c12e") if (k % 2) == 0 else Color("1d1d1d")
				lines = 0.0
			# varco nel muro: strisce verdi prima, verde e bianco dentro
			var gw := _gap_mark(k, L)
			if gw == 1 and (k / 3) % 2 == 0:
				col = Color("2fbf5b")
				lines = 0.0
			elif gw == 2:
				col = Color("2fbf5b") if (k / 4) % 2 == 0 else Color("e9efe9")
				lines = 0.0
			if k < 4:
				col = Color.WHITE if ((k / 2) + L) % 2 == 0 else Color("111111")
				lines = 0.0
			var u0 := (o0 - lo) / W
			var u1 := (o1 - lo) / W
			var ub0: float = (eb[L][0] - lo_b) / W
			var ub1: float = (eb[L][1] - lo_b) / W
			_quad_uv(road, _pt(k, o0), _pt(k, o1), _pt(k1, eb[L][1]), _pt(k1, eb[L][0]),
				[Vector2(u0, d0), Vector2(u1, d0), Vector2(ub1, dist), Vector2(ub0, dist)], col, lines)
		# spessore del fondo (più alto sui ponti e nel giro della morte)
		var depth := 0.16 if (_hy(k) > 0.3 or zone == Track.Zone.LOOP) else 0.06
		if _in_kick(k) or _in_kick(k1):
			depth = maxf(_hy(k), _hy(k1)) + 0.06   # la rampa di lancio è un blocco pieno
		var side_col := Color("4a4f56") if depth < 0.1 else Color("c7ccd3")
		for L in 3:
			var a0: float = ea[L][0]
			var a1: float = ea[L][1]
			var b0: float = eb[L][0]
			var b1: float = eb[L][1]
			if ea[L][3]:
				_quad(base, _pt(k, a0), _pt(k1, b0), _pt(k1, b0, -depth), _pt(k, a0, -depth), side_col)
			if ea[L][4]:
				_quad(base, _pt(k, a1), _pt(k1, b1), _pt(k1, b1, -depth), _pt(k, a1, -depth), side_col)
			_quad(base, _pt(k, a0, -depth), _pt(k, a1, -depth), _pt(k1, b1, -depth), _pt(k1, b0, -depth), Color("2c333b") if depth < 0.1 else Color("8f99a5"))
		# pareti: ai bordi sempre (tranne all'incrocio), tra le corsie tranne sul cambio corsia e sullo smistatore;
		# in curva bianche e rosse
		if not crossing:
			for L in 3:
				for sd in [0, 1]:
					var outer: bool = ea[L][3 + sd]
					var oa: float = ea[L][sd]
					var ob: float = eb[L][sd]
					if not outer:
						# parete in comune con la corsia vicina: la disegna una sola delle due
						if sd == 0 or zone == Track.Zone.CHANGER or zone == Track.Zone.SWITCH or track.gap_open(k, L):
							continue
					var wc := Color("e8e6e0")
					if (curve or zone == Track.Zone.LOOP) and outer and (k / 3) % 2 == 0:
						wc = Color("c23a2e")
					_wall2(walls, k, oa, ob, wc)
		if track.tunnel[k] == 1:
			has_tunnel = true
			_tunnel_piece(tun, glow, k)
	var rm := ShaderMaterial.new()
	rm.shader = _asphalt_shader()
	road.generate_normals()
	MK.mesh(self, road.commit(), Vector3.ZERO, rm)
	var wm := StandardMaterial3D.new()
	wm.vertex_color_use_as_albedo = true
	wm.vertex_color_is_srgb = true
	wm.roughness = 0.42
	wm.clearcoat_enabled = true
	wm.clearcoat = 0.25
	wm.clearcoat_roughness = 0.3
	wm.cull_mode = BaseMaterial3D.CULL_DISABLED
	walls.generate_normals()
	MK.mesh(self, walls.commit(), Vector3.ZERO, wm)
	var bm := StandardMaterial3D.new()
	bm.vertex_color_use_as_albedo = true
	bm.vertex_color_is_srgb = true
	bm.roughness = 0.8
	bm.cull_mode = BaseMaterial3D.CULL_DISABLED
	base.generate_normals()
	MK.mesh(self, base.commit(), Vector3.ZERO, bm)
	if has_tunnel:
		var tm := StandardMaterial3D.new()
		tm.vertex_color_use_as_albedo = true
		tm.vertex_color_is_srgb = true
		tm.roughness = 0.9
		tm.cull_mode = BaseMaterial3D.CULL_DISABLED
		tun.generate_normals()
		MK.mesh(self, tun.commit(), Vector3.ZERO, tm)
		var gm := StandardMaterial3D.new()
		gm.albedo_color = Color("fff1c9")
		gm.emission_enabled = true
		gm.emission = Color("ffd98a")
		gm.emission_energy_multiplier = 2.5
		gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		gm.cull_mode = BaseMaterial3D.CULL_DISABLED
		MK.mesh(self, glow.commit(), Vector3.ZERO, gm)
		_tunnel_portals()
	# piloni sotto le parti rialzate (non dove sotto passa l'altra pista)
	var low: Array[Vector2] = []
	for k in range(0, n, 2):
		if _hy(k) < 0.6:
			low.append(Vector2(track.p3[k].x, track.p3[k].z) * S)
	for k in range(0, n, 10):
		if _hy(k) < 0.18 or in_jump[k] == 1 or track.zones[k] == Track.Zone.LOOP:
			continue
		for o in [-edge * 0.8, edge * 0.8]:
			var top := _pt(k, o, -0.16)
			var tp := Vector2(top.x, top.z)
			var blocked := false
			if top.y > 1.2:
				for q in low:
					if q.distance_to(tp) < edge * S + 0.35:
						blocked = true
						break
			if blocked:
				continue
			var pil := MK.box(self, Vector3(0.14, maxf(top.y + 0.05, 0.05), 0.14), Vector3(top.x, (top.y - 0.05) * 0.5, top.z), Color("9b9a95"))
			pil.material_override = _concrete_mat()
	# sostegni del giro della morte: due torri ai lati della cima, unite da una trave.
	# Il giro si sposta di lato mentre sale e scende: le torri vanno fuori da tutto il suo ingombro,
	# non a distanza fissa dalla cima (finivano dentro le parti verticali).
	for ft in track.features:
		if ft["type"] != Track.Zone.LOOP:
			continue
		var tk: int = ft["top"]
		var top_y := _hy(tk) + 0.3
		var lat := Vector3(track.r3[tk].x, 0.0, track.r3[tk].z)
		if lat.length() < 0.01:
			lat = Vector3(track.t3[tk].z, 0.0, -track.t3[tk].x)
		lat = lat.normalized()
		var c0 := _pt(tk, 0.0)
		c0.y = 0.0
		var lo := 0.0
		var hi := 0.0
		var a0: int = ft["start"]
		var span := posmod(int(ft["end"]) - a0, n)
		for m in range(-12, span + 13):
			for o in [-edge, edge]:
				var d := (_pt(a0 + m, o) - c0).dot(lat)
				lo = minf(lo, d)
				hi = maxf(hi, d)
		var ends := []
		for side_d in [lo - 0.45, hi + 0.45]:
			var p: Vector3 = c0 + lat * side_d
			ends.append(p)
			MK.box(self, Vector3(0.22, top_y, 0.22), Vector3(p.x, top_y * 0.5, p.z), Color("b9bcbf"), 0.7)
		var e0: Vector3 = ends[0]
		var e1: Vector3 = ends[1]
		var mid := (e0 + e1) * 0.5
		var beam := MK.box(self, Vector3(0.18, 0.18, e0.distance_to(e1) + 0.22), Vector3(mid.x, top_y, mid.z), Color("d0782e"), 0.4)
		beam.look_at(Vector3(e1.x, top_y, e1.z), Vector3.UP)
	_switch_bridges()
	# bordo della buca del salto
	for run in jump_runs:
		var a := _pt(run[0], 0.0)
		var b := _pt(run[1] + 1, 0.0)
		var mid := (a + b) * 0.5
		var pit := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(edge * 2.0 * S + 0.6, a.distance_to(b) + 0.2)
		pit.mesh = pm
		pit.material_override = MK.mat(th["pit"], 0.0, 0.95)
		pit.position = Vector3(mid.x, -0.035, mid.z)
		pit.look_at_from_position(pit.position, Vector3(b.x, -0.035, b.z), Vector3.UP)
		add_child(pit)



## Smistatore: un ponticello porta la corsia di un lato sopra le altre fino al lato opposto.
func _switch_bridges() -> void:
	if track.switches.is_empty():
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var W: float = Track.LANE_W
	var deck := Color("2f6fd0")
	var top_col := Color("3a3d42")
	for sw in track.switches:
		var a: int = sw["start"]
		var len := posmod(int(sw["end"]) - a, track.n) + 1
		var from := 0.0 if int(sw["dir"]) > 0 else 2.0
		var to := 2.0 - from
		for m in len:
			var p0 := float(m) / len
			var p1 := float(m + 1) / len
			var h0 := Track.switch_height(p0) * S
			var h1 := Track.switch_height(p1) * S
			if h0 < 0.02 and h1 < 0.02:
				continue
			var o0 := track.lane_offset(Track.switch_lane(from, to, p0, true))
			var o1 := track.lane_offset(Track.switch_lane(from, to, p1, true))
			var k := a + m
			var l0 := _pt(k, o0 - W * 0.5 - 2.0, h0)
			var r0 := _pt(k, o0 + W * 0.5 + 2.0, h0)
			var l1 := _pt(k + 1, o1 - W * 0.5 - 2.0, h1)
			var r1 := _pt(k + 1, o1 + W * 0.5 + 2.0, h1)
			_quad(st, l0, r0, r1, l1, top_col)
			var dn := Vector3(0, -0.07, 0)
			_quad(st, l0 + dn, r0 + dn, r1 + dn, l1 + dn, deck)
			_quad(st, l0, l1, l1 + dn, l0 + dn, deck)
			_quad(st, r0, r1, r1 + dn, r0 + dn, deck)
			# parapetti
			var wh := Vector3(0, 0.28, 0)
			_quad(st, l0, l1, l1 + wh, l0 + wh, Color("f3f1ec"))
			_quad(st, r0, r1, r1 + wh, r0 + wh, Color("f3f1ec"))
		# due pilastri ai lati, nel punto più alto
		var km := a + len / 2
		var hm := Track.switch_height(0.5) * S
		for sd in [-1.0, 1.0]:
			var p := _pt(km, sd * (Track.EDGE + 4.0))
			MK.box(self, Vector3(0.16, hm + 0.1, 0.16), Vector3(p.x, p.y + (hm + 0.1) * 0.5, p.z), Color("d8dde3"), 0.3)
		var e0 := _pt(km, -(Track.EDGE + 4.0), hm)
		var e1 := _pt(km, Track.EDGE + 4.0, hm)
		var beam := MK.box(self, Vector3(0.1, 0.1, e0.distance_to(e1)), (e0 + e1) * 0.5, deck, 0.3)
		beam.look_at_from_position(beam.position, e1, Vector3.UP)
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 0.6
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	st.generate_normals()
	MK.mesh(self, st.commit(), Vector3.ZERO, m)

## Un pezzo di galleria: pareti e tetto dentro (cemento) e fuori (roccia o prato), con una striscia di luce.
func _tunnel_piece(st: SurfaceTool, glow: SurfaceTool, k: int) -> void:
	var k1 := k + 1
	var ow := Track.EDGE + 10.0
	var thick := 0.35
	var inner := Color("9a9890")
	var outer: Color = th["hill"][0]
	var ua := track.u3[posmod(k, track.n)]
	var ub := track.u3[posmod(k1, track.n)]
	var ra := track.r3[posmod(k, track.n)]
	var rb := track.r3[posmod(k1, track.n)]
	var l0 := _pt(k, -ow)
	var r0 := _pt(k, ow)
	var l1 := _pt(k1, -ow)
	var r1 := _pt(k1, ow)
	var lt0 := l0 + ua * TUNNEL_H
	var rt0 := r0 + ua * TUNNEL_H
	var lt1 := l1 + ub * TUNNEL_H
	var rt1 := r1 + ub * TUNNEL_H
	_quad(st, l0, l1, lt1, lt0, inner)
	_quad(st, r0, r1, rt1, rt0, inner)
	_quad(st, lt0, rt0, rt1, lt1, inner.darkened(0.2))
	# guscio esterno
	var dl0 := -ra * thick
	var dl1 := -rb * thick
	_quad(st, l0 + dl0, l1 + dl1, lt1 + dl1 + ub * thick, lt0 + dl0 + ua * thick, outer)
	_quad(st, r0 - dl0, r1 - dl1, rt1 - dl1 + ub * thick, rt0 - dl0 + ua * thick, outer)
	_quad(st, lt0 + dl0 + ua * thick, rt0 - dl0 + ua * thick, rt1 - dl1 + ub * thick, lt1 + dl1 + ub * thick, outer.lightened(0.08))
	# striscia di luce sulle pareti
	for sd in [-1.0, 1.0]:
		var a := _pt(k, sd * (ow - 1.0), 1.75)
		var b := _pt(k1, sd * (ow - 1.0), 1.75)
		_quad(glow, a, b, b + ub * 0.09, a + ua * 0.09, Color.WHITE)


func _tunnel_portals() -> void:
	var n := track.n
	var ow := Track.EDGE + 10.0
	for k in n:
		var a := track.tunnel[k] == 1
		var b := track.tunnel[(k + 1) % n] == 1
		if a == b:
			continue
		var kk := k + 1 if b else k
		var c := _pt(kk, 0.0)
		var f := track.t3[posmod(kk, n)]
		var g := Node3D.new()
		g.position = c
		g.basis = Basis.looking_at(Vector3(f.x, 0, f.z).normalized(), Vector3.UP)
		add_child(g)
		var w := ow * S
		var col := Color("d6d0c2")
		for sd in [-1.0, 1.0]:
			MK.box(g, Vector3(0.5, TUNNEL_H + 0.5, 0.5), Vector3(sd * (w + 0.25), (TUNNEL_H + 0.5) * 0.5, 0), col, 0.3)
		MK.box(g, Vector3(w * 2.0 + 1.0, 0.55, 0.5), Vector3(0, TUNNEL_H + 0.27, 0), col, 0.3)
		MK.box(g, Vector3(w * 2.0 + 1.0, 0.12, 0.56), Vector3(0, TUNNEL_H - 0.02, 0), Color("ffb020"), 0.3)


func _asphalt_shader() -> Shader:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_disabled;
varying vec3 wp;
varying float lines;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	lines = UV2.x;
}
float h21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vn(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y);
}
void fragment() {
	vec3 base = COLOR.rgb;
	float big = vn(wp.xz * 1.3) * 0.6 + vn(wp.xz * 4.0) * 0.4;
	float grain = h21(floor(wp.xz * 260.0));
	float stones = step(0.93, h21(floor(wp.xz * 120.0)));
	vec3 c = base * (0.82 + 0.22 * big) + vec3(grain * 0.035) + vec3(stones * 0.05);
	// traiettoria gommata al centro della corsia
	float rub = (1.0 - smoothstep(0.0, 0.28, abs(UV.x - 0.5))) * lines;
	c *= 1.0 - rub * 0.22;
	// linee bianche dipinte sui bordi della corsia
	float d = min(abs(UV.x), abs(UV.x - 1.0));
	float paint = (1.0 - smoothstep(0.018, 0.03, d)) * lines * step(-0.001, UV.x) * step(UV.x, 1.001);
	paint *= 0.85 + 0.15 * vn(wp.xz * 30.0);
	c = mix(c, vec3(0.9, 0.9, 0.88), paint);
	ALBEDO = c;
	ROUGHNESS = mix(0.86 - rub * 0.18, 0.55, paint);
	SPECULAR = 0.35;
	// piccoli rilievi dell'asfalto
	vec2 e = vec2(0.004, 0.0);
	float hx = vn((wp.xz + e.xy) * 90.0) - vn((wp.xz - e.xy) * 90.0);
	float hz = vn((wp.xz + e.yx) * 90.0) - vn((wp.xz - e.yx) * 90.0);
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(hx, 0.0, hz, 0.0)).xyz * 0.25 * (1.0 - paint));
}
"""
	return sh


func _quad_uv(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, uv: Array, col: Color, lines: float) -> void:
	var vs := [a, b, c, a, c, d]
	var us := [uv[0], uv[1], uv[2], uv[0], uv[2], uv[3]]
	for i in 6:
		st.set_color(col)
		st.set_uv(us[i])
		st.set_uv2(Vector2(lines, 0))
		st.add_vertex(vs[i])


func _is_ramp(k: int) -> bool:
	var n := track.n
	for run in jump_runs:
		var d0 := posmod(run[0] - k, n)
		var d1 := posmod(k - run[1] - 1, n)
		if (d0 > 0 and d0 <= RAMP_N) or (d1 >= 0 and d1 < RAMP_N):
			return true
	return false


func _wall(st: SurfaceTool, k: int, o: float, col := Color("f4f1ea")) -> void:
	var t := WALL_T / S * 0.5
	var k1 := k + 1
	var a0 := _pt(k, o - t)
	var a1 := _pt(k, o + t)
	var b0 := _pt(k1, o - t)
	var b1 := _pt(k1, o + t)
	var ua := track.u3[posmod(k, track.n)] * WALL_H
	var ub := track.u3[posmod(k1, track.n)] * WALL_H
	_quad(st, a0, b0, b0 + ub, a0 + ua, col)
	_quad(st, a1, b1, b1 + ub, a1 + ua, col.darkened(0.06))
	_quad(st, a0 + ua, b0 + ub, b1 + ub, a1 + ua, col.lightened(0.05))


## Bordi delle 3 corsie nel campione k: [sinistra, destra, sinistra senza margine, bordo esterno a sinistra?, a destra?].
## Le corsie attaccate condividono il bordo; nel bivio la corsia staccata ha due bordi esterni.
## Con at >= 0 i bordi sono quelli nel punto esatto (tra due campioni), come la macchina.
func _lane_edges(k: int, at := -1.0) -> Array:
	var kk := posmod(k, track.n)
	var W: float = Track.LANE_W
	var pad := Track.EDGE - W * 1.5
	var offs: Array[float] = []
	for L in 3:
		var ex: float = track._lerp_ex(L, at) if at >= 0.0 else float(track.split_ex[L][kk])
		offs.append(float(Track.LANE_OFFSETS[L]) + ex)
	var out: Array = []
	for L in 3:
		var lo: float = offs[L] - W * 0.5
		var hi: float = offs[L] + W * 0.5
		var open_lo := L == 0 or offs[L] - offs[L - 1] > W + 0.5
		var open_hi := L == 2 or offs[L + 1] - offs[L] > W + 0.5
		out.append([lo - (pad if open_lo else 0.0), hi + (pad if open_hi else 0.0), lo, open_lo, open_hi])
	return out


## Campione k sulla rampa di lancio.
func _in_kick(k: int) -> bool:
	for kc in track.kicks:
		if posmod(k - int(kc["start"]), track.n) <= posmod(int(kc["lip"]) - int(kc["start"]), track.n):
			return true
	return false


## Piste in alto: tavola sopra la strada con frecce turbo, bordi e piloni ai lati.
func _decks() -> void:
	if track.decks.is_empty():
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var E: float = Track.EDGE
	var H: float = Track.DECK_H * S
	var T := 0.22
	for d in track.decks:
		var a: int = d["start"]
		var len: int = posmod(int(d["end"]) - a, track.n)
		for j in len:
			var k := a + j
			var k1 := k + 1
			var up0 := Vector3(0, H, 0)
			var col := Color("f2c12e") if (j / 3) % 3 == 0 else Color("5c636d")
			if j < 3 or j > len - 4:
				col = Color.WHITE if (j % 2) == 0 else Color("111111")
			_quad(st, _pt(k, -E) + up0, _pt(k, E) + up0, _pt(k1, E) + up0, _pt(k1, -E) + up0, col)
			var dn := Vector3(0, H - T, 0)
			_quad(st, _pt(k, -E) + dn, _pt(k1, -E) + dn, _pt(k1, E) + dn, _pt(k, E) + dn, Color("8f99a5"))
			for sd in [-1.0, 1.0]:
				var o: float = E * sd
				_quad(st, _pt(k, o) + dn, _pt(k1, o) + dn, _pt(k1, o) + up0, _pt(k, o) + up0, Color("c7ccd3"))
				# bordino basso
				var wh := Vector3(0, H + 0.22, 0)
				_quad(st, _pt(k, o) + up0, _pt(k1, o) + up0, _pt(k1, o) + wh, _pt(k, o) + wh, Color("e9472f") if (j / 4) % 2 == 0 else Color("f3f1ec"))
				# piloni fuori dalla strada
				if j % 14 == 0:
					var po: float = (E + 7.0) * sd
					var g0 := _pt(k, po)
					var w := 0.12
					var side := track.r3[posmod(k, track.n)] * w
					var fw := track.t3[posmod(k, track.n)] * w
					var c0 := Color("9aa3ad")
					for f in [[side, fw], [fw, -side], [-side, -fw], [-fw, side]]:
						var p0: Vector3 = g0 + f[0] + f[1]
						var p1: Vector3 = g0 + f[0] - f[1]
						_quad(st, p0, p1, p1 + Vector3(0, H, 0), p0 + Vector3(0, H, 0), c0)
					_quad(st, _pt(k, po * 0.0 + E * sd) + dn, _pt(k, po) + dn, _pt(k1, po) + dn, _pt(k1, E * sd) + dn, c0)
		# fronte della tavola (ci si sbatte se si arriva un po' bassi)
		var f0 := Vector3(0, H - T, 0)
		_quad(st, _pt(a, -E) + f0, _pt(a, E) + f0, _pt(a, E) + Vector3(0, H, 0), _pt(a, -E) + Vector3(0, H, 0), Color("e9472f"))
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 0.6
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	st.generate_normals()
	MK.mesh(self, st.commit(), Vector3.ZERO, m)


## Meteo: neve della bufera, sabbia, spruzzi del mare, foglie della brezza (attaccati alla telecamera).
func set_weather(w: Dictionary) -> void:
	var kind: String = w.get("kind", "calma")
	if kind == "calma" or cam == null:
		return
	var p := CPUParticles3D.new()
	var dir := float(w.get("dir", 1))
	var col := Color(1, 1, 1, 0.9)
	var amount := 260
	var size := 0.035
	var speed := 6.0
	match kind:
		"bufera":
			amount = 520
			size = 0.04
			speed = 9.0
		"sabbia":
			col = Color(0.85, 0.66, 0.42, 0.55)
			amount = 420
			size = 0.03
			speed = 10.0
		"mare":
			col = Color(0.85, 0.95, 1.0, 0.5)
			amount = 140
			size = 0.025
			speed = 8.0
		"brezza":
			col = Color(0.45, 0.65, 0.3, 0.85)
			amount = 50
			size = 0.04
			speed = 4.0
	p.amount = amount
	p.lifetime = 1.6
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(7, 3, 6)
	p.position = Vector3(0, 0.5, -5)
	p.direction = Vector3(dir, -0.35, 0)
	p.spread = 12.0
	p.gravity = Vector3(0, -0.5, 0)
	p.initial_velocity_min = speed * 0.7
	p.initial_velocity_max = speed
	var qm := QuadMesh.new()
	qm.size = Vector2(size, size)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	qm.material = mat
	p.mesh = qm
	cam.add_child(p)


## Macchina trasparente (dopo lo schianto in un varco): si cambia solo quando serve.
func _set_ghost(holder: Node3D, on: bool) -> void:
	if bool(holder.get_meta("ghost", false)) == on:
		return
	holder.set_meta("ghost", on)
	for g in holder.find_children("*", "GeometryInstance3D", true, false):
		(g as GeometryInstance3D).transparency = 0.6 if on else 0.0


## Segni del varco sulla corsia L nel campione k: 0 niente, 1 avviso prima, 2 dentro il varco.
func _gap_mark(k: int, L: int) -> int:
	for g in track.gaps:
		if L != int(g["pair"]) and L != int(g["pair"]) + 1:
			continue
		var into := posmod(k - int(g["start"]) + track.n / 2, track.n) - track.n / 2
		if into >= 0 and into <= Track.GAP_LEN:
			return 2
		if into >= -Track.GAP_WARN and into < 0:
			return 1
	return 0


## Parete che va dallo spostamento oa (campione k) a ob (campione k+1).
func _wall2(st: SurfaceTool, k: int, oa: float, ob: float, col: Color) -> void:
	var t := WALL_T / S * 0.5
	var k1 := k + 1
	var a0 := _pt(k, oa - t)
	var a1 := _pt(k, oa + t)
	var b0 := _pt(k1, ob - t)
	var b1 := _pt(k1, ob + t)
	var ua := track.u3[posmod(k, track.n)] * WALL_H
	var ub := track.u3[posmod(k1, track.n)] * WALL_H
	_quad(st, a0, b0, b0 + ub, a0 + ua, col)
	_quad(st, a1, b1, b1 + ub, a1 + ua, col.darkened(0.06))
	_quad(st, a0 + ua, b0 + ub, b1 + ub, a1 + ua, col.lightened(0.05))


func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	for v in [a, b, c, a, c, d]:
		st.set_color(col)
		st.add_vertex(v)


# ---------------------------------------------------------------- ambiente all'aperto

func _environment() -> void:
	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	var night: bool = th.get("lamps", false)
	Look.polish_env(env, 0.5 if night else 0.12)
	# cielo con nuvole e foschia, nebbia di profondità, AgX morbido, sole con penombra
	EnvLook.apply_race(env, th)
	env_node.environment = env
	add_child(env_node)
	EnvLook.race_sun(self, th)


func _scenery() -> void:
	var mn := Vector2(1e9, 1e9)
	var mx := Vector2(-1e9, -1e9)
	for p in track.center:
		mn = mn.min(p)
		mx = mx.max(p)
	var c := (mn + mx) * 0.5 * S
	var size := (mx - mn) * S + Vector2(60, 60)
	ext = (mx - mn) * S * 0.5
	# terreno: erba (o sabbia, neve) con chiazze secche, terra battuta lungo la pista e
	# l'erba consumata vicino ai bordi (maschera piccola calcolata una volta sola)
	var grass := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(900, 900)
	grass.mesh = pm
	var sm := ShaderMaterial.new()
	sm.shader = _ground_shader()
	_ground_params(sm, th.get("terrain", th["ground"]), th.get("verge", Color("6e604c")))
	var mask := _track_mask(c, ext + Vector2(14, 14))
	sm.set_shader_parameter("mask", mask[0])
	sm.set_shader_parameter("mask_rect", mask[1])
	sm.set_shader_parameter("mask2", mask[2])
	grass.material_override = sm
	grass.position = Vector3(c.x, -0.04, c.y)
	grass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(grass)
	_land_build(c, sm)
	if th.get("sea", false):
		_sea(c, size)
	# alberi (o palazzi) intorno, lontano dalla pista
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var city: bool = th["tree"] == "city"
	var spots: Array[Vector3] = []
	var tries := 0
	var area_k := clampf((size.x * size.y) / 9000.0, 1.0, 4.0)
	var want := int((45 if city else 70) * area_k)
	var clear := 7.0 if city else (5.5 if land != null else 4.0)
	var spread := 0.6 if city else 0.45
	while spots.size() < want and tries < 6000:
		tries += 1
		var p := Vector2(rng.randf_range(c.x - size.x * spread, c.x + size.x * spread), rng.randf_range(c.y - size.y * spread, c.y + size.y * spread))
		if th.get("sea", false) and p.y > c.y + size.y * 0.5 - 30.0 + 4.0:
			continue
		var ok := _free(p, clear)
		if ok:
			for q in spots:
				if city and Vector2(q.x, q.z).distance_to(p) < 5.5:
					ok = false
					break
		if ok and land != null:
			var gy := land.height_at(p)
			var cfg: Dictionary = th["t3d"]
			if gy < land.water + 0.4 or (float(cfg.get("snow", 0.0)) > 0.0 and gy > float(cfg["snow"]) - 4.0) or gy > float(cfg.get("h", 40.0)) * 0.8:
				continue
			spots.append(Vector3(p.x, gy, p.y))
		elif ok:
			spots.append(Vector3(p.x, 0, p.y))
	_trees(spots, rng)
	# gazebo colorati vicino al traguardo
	var start := _pt(0, 0.0)
	var side := Vector3(track.normals[0].x, 0, track.normals[0].y)
	var fwd := Vector3(-side.z, 0, side.x)
	var cols := [Color("b23a32"), Color("2f5d8c"), Color("e7e4dc")]
	for i in 3:
		var pos := start + side * -6.0 + fwd * (i * 4.0 - 4.0)
		pos.y = 0
		if _free(Vector2(pos.x, pos.z), 4.6):
			_tent(pos, cols[i])
	_venue(c)



## Terreno realistico: colori del vero, chiazze a più scale, terra battuta lungo la pista,
## sfumato con la distanza (niente sfarfallio dei dettagli fini sul telefono).
func _ground_shader() -> Shader:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
uniform vec3 col_a;
uniform vec3 col_b;
uniform vec3 col_dry;
uniform vec3 col_verge;
uniform float rough = 0.95;
uniform float spec = 0.25;
uniform float steep = 0.0;
uniform vec3 col_rock = vec3(0.3, 0.28, 0.25);
uniform sampler2D mask : filter_linear, repeat_disable, hint_default_black;
uniform sampler2D mask2 : filter_linear, repeat_disable, hint_default_black;
uniform vec4 mask_rect = vec4(0.0, 0.0, 0.0, 0.0);
uniform sampler2D clip : filter_linear, repeat_disable, hint_default_white;
uniform vec4 clip_rect = vec4(0.0, 0.0, 0.0, 0.0);
varying vec3 wp;
varying vec3 wn;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
float h(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
float vn(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) {
	float a = 0.5; float r = 0.0;
	for (int i = 0; i < 4; i++) { r += a * vn(p); p = p * 2.07 + 3.1; a *= 0.5; }
	return r;
}
void fragment() {
	vec2 p = wp.xz;
	// paesaggio Terrain3D: il prato resta solo nella striscia in piano lungo la pista
	if (clip_rect.z > 0.0) {
		vec2 cu = (p - clip_rect.xy) / clip_rect.zw;
		if (cu.x < 0.0 || cu.x > 1.0 || cu.y < 0.0 || cu.y > 1.0 || texture(clip, cu).r < 0.5) { discard; }
	}
	float dist = length(VERTEX);
	float near = 1.0 - smoothstep(12.0, 45.0, dist);
	float big = fbm(p * 0.035);
	float mid = fbm(p * 0.21 + 5.0);
	vec3 c = mix(col_a, col_b, smoothstep(0.3, 0.72, big));
	// chiazze secche o più chiare, a macchie irregolari
	c = mix(c, col_dry, smoothstep(0.55, 0.8, mid) * 0.55);
	// dettaglio fine (ciuffi, granelli), che si spegne in lontananza
	float fine = vn(p * 7.0) * 0.6 + h(floor(p * 40.0)) * 0.4;
	c *= mix(1.0, 0.86 + 0.24 * fine, near);
	c *= 0.92 + 0.12 * vn(p * 1.3);
	// pista: terra battuta / ghiaino a ridosso dei bordi, erba consumata un po' più in là
	vec2 mu = (p - mask_rect.xy) / max(mask_rect.zw, vec2(0.001));
	vec2 m = vec2(0.0);
	if (mask_rect.z > 0.0 && mu.x > 0.0 && mu.x < 1.0 && mu.y > 0.0 && mu.y < 1.0) { m = vec2(texture(mask, mu).r, texture(mask2, mu).r); }
	float verge = smoothstep(0.45, 0.8, m.r + (vn(p * 2.3) - 0.5) * 0.3) * 0.9;
	vec3 vc = col_verge * (0.85 + 0.3 * vn(p * 9.0)) * mix(1.0, 0.85 + 0.3 * h(floor(p * 60.0)), near);
	c = mix(c, mix(c, col_dry, 0.4) * 0.95, smoothstep(0.2, 0.9, m.g) * 0.5);
	c = mix(c, vc, verge);
	// pendii ripidi (colline): roccia
	float slope = smoothstep(0.62, 0.32, wn.y + (mid - 0.5) * 0.3) * steep;
	c = mix(c, col_rock * (0.8 + 0.4 * fbm(p * 0.6 + wp.y)), slope);
	ALBEDO = c;
	ROUGHNESS = mix(rough, 0.9, verge);
	SPECULAR = spec;
	vec2 e = vec2(0.05, 0.0);
	float hx = vn((p + e.xy) * 4.0) - vn((p - e.xy) * 4.0);
	float hz = vn((p + e.yx) * 4.0) - vn((p - e.yx) * 4.0);
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(hx, 0.0, hz, 0.0)).xyz * (0.35 + verge * 0.4) * near);
}
"""
	return sh


func _ground_params(sm: ShaderMaterial, cols: Array, verge: Color) -> void:
	sm.set_shader_parameter("col_a", _lin(cols[0]))
	sm.set_shader_parameter("col_b", _lin(cols[1]))
	sm.set_shader_parameter("col_dry", _lin(cols[2] if cols.size() > 2 else (cols[1] as Color).lightened(0.15)))
	sm.set_shader_parameter("col_verge", _lin(verge))
	var snowy: bool = th.get("tree", "") == "pine"
	sm.set_shader_parameter("rough", 0.62 if snowy else 0.95)
	sm.set_shader_parameter("spec", 0.45 if snowy else 0.25)


## Maschere del terreno intorno alla pista (terra battuta sotto e accanto, erba consumata più in là).
## Piccola (256 px) e fatta di rettangoli pieni sfumati: si calcola in pochi millisecondi.
func _track_mask(center: Vector2, half: Vector2) -> Array:
	# terra battuta: maschera fine (512) e striscia stretta, così tra due tratti vicini resta l'erba
	var res := 512
	var res2 := 256
	var rect := Rect2(center - half, half * 2.0)
	var img := Image.create(res, res, false, Image.FORMAT_L8)
	img.fill(Color.BLACK)
	var px := rect.size / float(res)
	var px2 := rect.size / float(res2)
	var edge := _edge_px() * S
	var r1 := Vector2i(ceili((edge + 0.28) / px.x), ceili((edge + 0.28) / px.y))
	var img2 := Image.create(res2, res2, false, Image.FORMAT_L8)
	img2.fill(Color.BLACK)
	var r2 := Vector2i(ceili((edge + 2.0) / px2.x), ceili((edge + 2.0) / px2.y))
	for k in range(0, track.n, 2):
		if _hy(k) > 1.2:
			continue
		var w := Vector2(track.p3[k].x, track.p3[k].z) * S - rect.position
		var qi := Vector2i(roundi(w.x / px.x), roundi(w.y / px.y))
		var qi2 := Vector2i(roundi(w.x / px2.x), roundi(w.y / px2.y))
		img.fill_rect(Rect2i(qi - r1, r1 * 2), Color.WHITE)
		img2.fill_rect(Rect2i(qi2 - r2, r2 * 2), Color.WHITE)
	# sfumatura: giù e su di risoluzione (poca sulla terra, tanta sull'erba consumata)
	img.resize(res / 4, res / 4, Image.INTERPOLATE_BILINEAR)
	img.resize(res, res, Image.INTERPOLATE_BILINEAR)
	img2.resize(res2 / 8, res2 / 8, Image.INTERPOLATE_BILINEAR)
	img2.resize(res2, res2, Image.INTERPOLATE_BILINEAR)
	return [ImageTexture.create_from_image(img), Vector4(rect.position.x, rect.position.y, rect.size.x, rect.size.y),
		ImageTexture.create_from_image(img2)]


var _concrete: ShaderMaterial = null


## Cemento a vista per piloni e sostegni: macchie, colature e base sporca di terra.
func _concrete_mat() -> ShaderMaterial:
	if _concrete:
		return _concrete
	_concrete = ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float h(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
float vn(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y);
}
void fragment() {
	vec2 p = vec2(wp.x + wp.z, wp.y);
	float n = vn(p * 3.0) * 0.6 + vn(p * 17.0) * 0.4;
	vec3 c = vec3(0.56, 0.55, 0.52) * (0.85 + 0.25 * n);
	c *= 1.0 - smoothstep(0.7, 1.0, vn(vec2(p.x * 9.0, p.y * 0.8))) * 0.15;
	c = mix(c * vec3(0.8, 0.72, 0.6), c, smoothstep(0.0, 0.35, wp.y));
	ALBEDO = c;
	ROUGHNESS = 0.9;
	SPECULAR = 0.3;
}
"""
	_concrete.shader = sh
	return _concrete


## Riempie una MultiMesh con coppie [trasformazione, colore].
func _fill(mi: MultiMeshInstance3D, items: Array) -> void:
	mi.multimesh.instance_count = items.size()
	for j in items.size():
		mi.multimesh.set_instance_transform(j, items[j][0])
		mi.multimesh.set_instance_color(j, items[j][1])


func _multi(mesh: Mesh, col: Color, count: int) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = count
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 0.9
	mi.material_override = m
	for i in count:
		mm.set_instance_color(i, Color.WHITE)
	add_child(mi)
	return mi


func _tent(pos: Vector3, col: Color) -> void:
	for x in [-1.2, 1.2]:
		for z in [-1.2, 1.2]:
			MK.cyl(self, 0.03, 2.0, pos + Vector3(x, 1.0, z), Color("a9adb1"), Vector3.ZERO, 0.75, 8)
	var roof := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.0
	cm.bottom_radius = 1.9
	cm.height = 0.8
	cm.radial_segments = 4
	roof.mesh = cm
	roof.material_override = MK.mat(col, 0.0, 0.85)
	roof.position = pos + Vector3(0, 2.4, 0)
	roof.rotation_degrees.y = 45
	add_child(roof)
	MK.box(self, Vector3(2.0, 0.05, 0.6), pos + Vector3(0, 0.72, 0.6), Color("d9d6cf"))
	for x in [-0.9, 0.9]:
		MK.box(self, Vector3(0.04, 0.72, 0.5), pos + Vector3(x, 0.36, 0.6), Color("5d6166"), 0.6)


# ---------------------------------------------------------------- macchine e telecamera

func _car_height(c, base: float) -> float:
	if c.airborne:
		for run in jump_runs:
			var a: int = run[0]
			var b: int = run[1] + 1
			var len := float(posmod(b - a, track.n))
			var p: float = float(posmod(floori(c.idx) - a, track.n)) + (c.idx - floorf(c.idx))
			if p >= 0.0 and p <= len:
				var f: float = p / len
				return lerpf(_hy(a - 1), _hy(b), f) + 4.0 * 0.55 * f * (1.0 - f)
	return base


## Mezza larghezza e mezza lunghezza della macchina (rullini compresi), in pixel della pista.
func _half_size(inner: Node3D) -> Vector2:
	var box := AABB()
	var first := true
	for mi in inner.find_children("*", "MeshInstance3D", true, false):
		var xf := inner.transform * _rel_xform(inner, mi as Node3D)
		var a: AABB = xf * (mi as MeshInstance3D).get_aabb()
		box = a if first else box.merge(a)
		first = false
	if first:
		return Vector2(17.0, 26.0)
	return Vector2(maxf(absf(box.position.x), absf(box.end.x)), maxf(absf(box.position.z), absf(box.end.z))) / S


func _rel_xform(root: Node3D, n: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = n
	while cur != root and cur is Node3D:
		xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


## Spostamento laterale da disegnare: la macchina resta tra i muri della sua corsia.
## Dove c'è un muro (bordo pista o parete tra due corsie) i rullini lo toccano ma non lo attraversano;
## dove non c'è (cambio corsia, smistatore, varco aperto, incrocio) passa liberamente.
func _wall_clamp(c, o: float) -> float:
	var k := posmod(floori(c.idx), track.n)
	if track.cross[k] == 1:
		return o
	var e := _lane_edges(k, c.idx)
	var hw: float = (car_size.get(c, Vector2(17, 26)) as Vector2).x
	var t := WALL_T / S * 0.5
	var zone := track.zones[k]
	var free_mid := zone == Track.Zone.CHANGER or zone == Track.Zone.SWITCH
	# corsia di riferimento: quella più vicina a dove la macchina "è" davvero (non dove sbatte)
	var L := clampi(roundi(float(c.lane)), 0, 2)
	var lo := -INF
	var hi := INF
	# verso il basso: muro esterno, oppure parete con la corsia vicina
	var Ld := L
	while true:
		if e[Ld][3]:
			lo = float(e[Ld][0]) + t + hw
			break
		if not free_mid and not track.gap_open(k, Ld - 1):
			lo = float(e[Ld][2]) + t + hw
			break
		Ld -= 1
		if Ld < 0:
			break
	var Lu := L
	while true:
		if e[Lu][4]:
			hi = float(e[Lu][1]) - t - hw
			break
		if not free_mid and not track.gap_open(k, Lu):
			hi = float(e[Lu][2]) + Track.LANE_W - t - hw
			break
		Lu += 1
		if Lu > 2:
			break
	if lo > hi:
		return (lo + hi) * 0.5
	return clampf(o, lo, hi)


func update_view(cars: Array, player, delta: float) -> void:
	for c in cars:
		var holder: Node3D = car_nodes[c]
		var raw_o: float = c.lateral() + float(c.nudge) * 16.0
		var o := raw_o if c.airborne or c.on_high else _wall_clamp(c, raw_o)
		var p3 := surface(c.idx, o)
		var fwd := track.fwd_at(c.idx + 0.5)
		var up := track.up_at(c.idx + 0.5)
		if not c.airborne and c.state != 1:
			# appoggiata come una corda tra le ruote davanti e dietro: in curva non sporge dal muro esterno
			var kk := posmod(floori(c.idx), track.n)
			var hl: float = (car_size.get(c, Vector2(17, 26)) as Vector2).y * 0.8
			var dh := hl / (Track.STEP * maxf(float(track.stretch[kk]), 0.2))
			# nel bivio la corsia si sposta di lato: la corda segue la corsia, così la macchina sterza
			var base_off: float = track.lane_offset(c.lane, c.idx)
			var pf := surface(c.idx + dh, o + track.lane_offset(c.lane, c.idx + dh) - base_off)
			var pr := surface(c.idx - dh, o + track.lane_offset(c.lane, c.idx - dh) - base_off)
			var ch := pf - pr
			if ch.length() > 0.001:
				fwd = ch.normalized()
				# in curva il centro della corda sta un po' verso l'interno, come la macchina vera
				p3 = (pf + pr) * 0.5 + (p3 - (pf + pr) * 0.5).project(up)
			# cambiando corsia la macchina punta un po' verso dove va, invece di scivolare di lato
			var sw: Array = steer.get(c, [float(c.lane), 0.0])
			var lat_v: float = (track.lane_offset(c.lane) - track.lane_offset(sw[0])) / maxf(delta, 0.001)
			var want := clampf(atan2(lat_v, maxf(float(c.v), 60.0)), -0.4, 0.4)
			sw[1] = lerpf(sw[1], want, 1.0 - exp(-14.0 * delta))
			sw[0] = float(c.lane)
			steer[c] = sw
			if absf(sw[1]) > 0.002:
				fwd = fwd.rotated(up, -sw[1]).normalized()
			# contro il muro la macchina traballa invece di bucarlo
			var squeeze := clampf((raw_o - o) / 16.0, -1.0, 1.0)
			if absf(squeeze) > 0.01:
				up = up.rotated(fwd, squeeze * 0.12).normalized()
		var b: Basis
		if c.state == 1:  # fuori pista: vola via, gira e cade a terra
			var t: float = 1.0 - clampf(c.out_timer / c.out_total, 0.0, 1.0)
			var y0: float = c.out_y * S
			var fall := clampf(t * 1.5, 0.0, 1.0)
			var y := lerpf(y0, 0.0, fall * fall) + sin(minf(t * 2.5, 1.0) * PI) * (1.4 if y0 < 0.6 else 0.5)
			p3 = Vector3(c.position.x * S, maxf(y, 0.0), c.position.y * S)
			var ang: float = c.rotation
			b = Basis.looking_at(Vector3(cos(ang), 0, sin(ang)), Vector3.UP) * Basis(Vector3.FORWARD, t * 9.0)
			holder.visible = t < 0.7 or fmod(t * 20.0, 2.0) < 1.0
		else:
			holder.visible = true
			if c.airborne:
				p3.y = float(c.air_h) * S
				var pitch := clampf(float(c.air_vz) / maxf(float(c.v), 1.0), -0.5, 0.5)
				fwd = Vector3(fwd.x, pitch, fwd.z).normalized()
				up = Vector3.UP
			elif c.on_high:
				p3.y += Track.DECK_H * S
			p3 += up * (float(c.hop) + float(c.sw_h)) * S
			b = Basis.looking_at(fwd, up)
		holder.transform = Transform3D(b, p3)
		_set_ghost(holder, c.ghost_t > 0.0)
		_update_fx(c, holder, delta)
		_update_aura(c, holder, delta)
	skill_fx.update(delta)
	# telecamera da dietro, morbida; nel giro della morte si gira con la pista
	var anchor: Vector3
	var f: Vector3
	var u: Vector3
	if player.state != 1:
		anchor = car_nodes[player].position - track.up_at(player.idx) * (float(player.hop) + float(player.sw_h)) * S * 0.6
		f = track.fwd_at(player.idx + 3.0)
		u = track.up_at(player.idx + 2.0)
		if player.airborne:
			f = Vector3(f.x, f.y * 0.4, f.z).normalized()
			u = Vector3.UP
	else:
		anchor = car_nodes[player].position
		f = Vector3(cam_fwd.x, 0, cam_fwd.z).normalized()
		u = Vector3.UP
	var pi := floori(player.idx)
	var in_loop: bool = track.zone_at(pi) == Track.Zone.LOOP or track.zone_at(pi + 8) == Track.Zone.LOOP
	var k := 1.0 - exp(-(9.0 if in_loop else 5.0) * delta)
	if not _cam_init:
		cam_fwd = f
		cam_up = u
	cam_fwd = cam_fwd.lerp(f, k).normalized()
	cam_up = cam_up.lerp(u, k).normalized()
	var target := anchor - cam_fwd * 3.8 + cam_up * 1.7
	# la telecamera segue la pista dietro la macchina: così resta dentro le gallerie in curva
	# e dentro il cerchio del giro della morte (in linea retta finirebbe fuori)
	var near_loop := in_loop or track.zone_at(pi - 12) == Track.Zone.LOOP
	if player.state != 1 and not player.airborne:
		var bi: float = player.idx
		var back := 0.0
		var want := 105.0 if near_loop else 122.0
		while back < want:
			bi -= 1.0
			back += track.seg_len(player.lane, floori(bi))
		var lat: float = track.lane_offset(player.lane) * 0.6 + (track.lane_offset(player.lane, bi) - track.lane_offset(player.lane))
		var ch := 1.15 if near_loop else 1.6
		var under: bool = track.deck[posmod(floori(bi), track.n)] == 1 or track.deck[posmod(pi, track.n)] == 1
		if player.on_high:
			ch += Track.DECK_H * S
		elif under:
			ch = 0.85   # sotto la pista in alto: telecamera bassa per non finirci dentro
		target = surface(bi, lat) + track.up_at(bi) * ch
	if not _cam_init:
		cam.position = target
		_cam_init = true
	cam.position = cam.position.lerp(target, 1.0 - exp(-(12.0 if in_loop else 8.0) * delta))
	# leggero tremolio quando la macchina slitta o traballa
	var shake_amt: float = clampf(maxf(player.slip, player.wobble), 0.0, 1.0) * 0.06 if player.state == 0 else 0.0
	if player.state == 0 and player.boosting:
		shake_amt += 0.012
	_shake += delta * 40.0
	var jig := Vector3(sin(_shake * 1.3), sin(_shake * 1.7), 0) * shake_amt
	var look_pt := anchor + cam_fwd * 2.2 + cam_up * 0.25 + jig
	if (look_pt - cam.position).cross(cam_up).length() > 0.001:
		cam.look_at(look_pt, cam_up)
	var boost: float = clampf(player.v / maxf(player.vmax, 1.0), 0.0, 1.5)
	var fov_t := 58.0 + boost * 10.0 + (8.0 if player.special_t > 0.0 else 0.0)
	cam.fov = lerpf(cam.fov, fov_t, k)


## Bagliore colorato intorno alla macchina durante la mossa speciale.
func _update_aura(c, holder: Node3D, _delta: float) -> void:
	var mi: MeshInstance3D = aura.get(c)
	var on: bool = c.special_t > 0.0 and c.state == 0
	if mi == null:
		if not on:
			return
		mi = MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.55
		sm.height = 0.7
		mi.mesh = sm
		var m := StandardMaterial3D.new()
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.disable_fog = true
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		mi.material_override = m
		mi.position = Vector3(0, 0.18, 0)
		holder.add_child(mi)
		aura[c] = mi
	mi.visible = on
	if on:
		var col: Color = c.special_color()
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.018)
		(mi.material_override as StandardMaterial3D).albedo_color = Color(col, 0.18 + 0.14 * pulse)
		mi.scale = Vector3.ONE * (1.0 + 0.12 * pulse)


# ---------------------------------------------------------------- ambientazione: tribuna, cartelloni, bandiere, colline

var _samples: Array[Vector2] = []


## Vero se il punto (sul piano, in unità 3D) è ad almeno r dalla pista.
func _free(p: Vector2, r: float) -> bool:
	if _samples.is_empty():
		for k in range(0, track.n, 2):
			_samples.append(Vector2(track.p3[k].x, track.p3[k].z) * S)
			for L in [0, 2]:
				if absf(track.split_ex[L][k]) > 1.0:
					_samples.append((track.lanes[L][k] as Vector2) * S)
	for s in _samples:
		if s.distance_to(p) < r:
			return false
	return true


## Direzione di marcia e lato destro della pista nel campione k.
func _frame(k: int) -> Dictionary:
	var kk := posmod(k, track.n)
	var nr := Vector3(track.normals[kk].x, 0, track.normals[kk].y)
	var t := track.center[(kk + 2) % track.n] - track.center[(kk - 1 + track.n) % track.n]
	return {"n": nr, "f": Vector3(t.x, 0, t.y).normalized()}


func _edge_px() -> float:
	return Track.LANE_W * 1.5 + 3.0


func _venue(center: Vector2) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var edge_u := _edge_px() * S
	_start_gantry(edge_u)
	_grandstand(edge_u, rng)
	_boards(edge_u)
	_flags(edge_u)
	_tire_stacks(edge_u)
	_bushes(center, rng)
	if land == null:
		_hills(center, rng)
	_clouds(center, rng)
	if th.get("lamps", false):
		_lamps(edge_u)


## Portale di partenza come in Formula 1: traliccio d'acciaio, fascia a scacchi e 5 semafori
## (2 luci per colonna) rivolti verso la griglia. Le luci le accende race.gd con set_start_lights().
var _start_mats: Array = []   # un materiale per colonna


func _start_gantry(edge_u: float) -> void:
	var fr := _frame(2)
	var base := _pt(2, 0.0)
	var g := Node3D.new()
	g.position = Vector3(base.x, 0, base.z)
	g.basis = Basis.looking_at(fr["f"], Vector3.UP)
	add_child(g)
	var steel := Color("3a3f45")
	var w := edge_u + 0.5
	var top := 3.05   # alto abbastanza perché la telecamera ci passi sotto
	# gambe a traliccio: due montanti con le traverse
	for x in [-w, w]:
		for dz in [-0.14, 0.14]:
			MK.box(g, Vector3(0.09, top, 0.09), Vector3(x, top * 0.5, dz), steel, 0.6)
		for i in 7:
			var y := 0.25 + i * (top - 0.4) / 6.0
			MK.box(g, Vector3(0.05, 0.05, 0.3), Vector3(x, y, 0), steel, 0.6)
			MK.box(g, Vector3(0.04, 0.33, 0.04), Vector3(x, y + 0.17, 0), steel, 0.6, Vector3(52 if i % 2 == 0 else -52, 0, 0))
		MK.box(g, Vector3(0.36, 0.08, 0.46), Vector3(x, 0.04, 0), Color("6b6f73"), 0.2)
	# trave in alto a traliccio
	var bw := w * 2.0 + 0.3
	for dy in [-0.16, 0.16]:
		for dz in [-0.14, 0.14]:
			MK.box(g, Vector3(bw, 0.07, 0.07), Vector3(0, top + dy, dz), steel, 0.6)
	var nseg := int(bw / 0.32)
	for i in nseg + 1:
		var x := -bw * 0.5 + i * bw / nseg
		MK.box(g, Vector3(0.04, 0.32, 0.04), Vector3(x, top, 0.14), steel, 0.6)
		MK.box(g, Vector3(0.04, 0.32, 0.04), Vector3(x, top, -0.14), steel, 0.6)
	# fascia a scacchi sotto la trave, su entrambe le facce
	var nck := 24
	for i in nck:
		for row in 2:
			var col := Color.WHITE if (i + row) % 2 == 0 else Color("111111")
			MK.box(g, Vector3(bw / nck, 0.09, 0.32), Vector3(-bw * 0.5 + (i + 0.5) * bw / nck, top - 0.26 - row * 0.09, 0), col)
	# pannello dei semafori appeso al centro
	var pw := minf(bw * 0.62, 2.3)
	var py := top - 0.82
	MK.box(g, Vector3(pw + 0.16, 0.86, 0.12), Vector3(0, py, 0.04), Color("111214"), 0.3)
	MK.box(g, Vector3(0.06, 0.3, 0.06), Vector3(-pw * 0.3, py + 0.55, 0.04), steel, 0.6)
	MK.box(g, Vector3(0.06, 0.3, 0.06), Vector3(pw * 0.3, py + 0.55, 0.04), steel, 0.6)
	_start_mats.clear()
	for c in 5:
		var x := -pw * 0.5 + (c + 0.5) * pw / 5.0
		MK.box(g, Vector3(pw / 5.0 - 0.06, 0.76, 0.1), Vector3(x, py, 0.11), Color("1b1c1f"), 0.3)
		# luce "piatta" (non illuminata dalla scena): rosso e verde restano pieni anche con la tonemap
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.disable_fog = true
		m.albedo_color = Color("2a0a0a")
		_start_mats.append(m)
		for row in 2:
			var ly := py + 0.17 - row * 0.34
			# visiera sopra la luce e la luce rivolta verso le macchine
			MK.box(g, Vector3(0.26, 0.03, 0.12), Vector3(x, ly + 0.15, 0.22), Color("0c0c0d"), 0.3)
			var lamp := MK.cyl(g, 0.12, 0.05, Vector3(x, ly, 0.17), Color.WHITE, Vector3(90, 0, 0), 0.0, 20)
			lamp.material_override = m
			lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# scritte START ai lati del pannello
	for sx in [-1.0, 1.0]:
		var lab := Label3D.new()
		lab.text = "START"
		lab.font_size = 80
		lab.pixel_size = 0.0035
		lab.outline_size = 10
		lab.modulate = Color("f2f2f2")
		lab.position = Vector3(sx * (pw * 0.5 + (bw * 0.5 - pw * 0.5) * 0.5), top, 0.2)
		g.add_child(lab)
	set_start_lights(0, false)


## Semafori di partenza: n colonne rosse accese (0..5); green = tutte verdi (VIA!).
func set_start_lights(n: int, green: bool) -> void:
	for c in _start_mats.size():
		var m: StandardMaterial3D = _start_mats[c]
		if green:
			m.albedo_color = Color(0.05, 0.78, 0.12)
		elif c < n:
			m.albedo_color = Color(0.95, 0.02, 0.0)
		else:
			m.albedo_color = Color("2a0a0a")


func _grandstand(edge_u: float, rng: RandomNumberGenerator) -> void:
	# su un rettilineo il più vicino possibile al traguardo, dove tutta la tribuna sta fuori pista
	var spot := _stand_spot(edge_u)
	if spot.is_empty():
		return
	var k0: int = spot[0]
	var k1: int = spot[1]
	var side: float = spot[2]
	var km := (k0 + k1) / 2
	var fr := _frame(km)
	var mid := _pt(km, 0.0)
	var length := track.center[k0 % track.n].distance_to(track.center[k1 % track.n]) * S
	var g := Node3D.new()
	g.position = Vector3(mid.x, 0, mid.z) + fr["n"] * side * (edge_u + 2.2)
	# le file salgono allontanandosi dalla pista (+Z locale = verso l'esterno)
	g.basis = Basis.looking_at(-fr["n"] * side, Vector3.UP)
	add_child(g)
	var rows := 6
	for r in rows:
		var h := 0.35 + r * 0.35
		var step := MK.box(g, Vector3(length, h, 0.55), Vector3(0, h * 0.5, r * 0.55), Color("a19f99") if r % 2 == 0 else Color("989690"))
		(step.material_override as StandardMaterial3D).roughness = 0.9
		# fila di seggiolini in plastica
		MK.box(g, Vector3(length - 0.1, 0.06, 0.2), Vector3(0, h + 0.03, r * 0.55 - 0.08), Color("3e5a7a"))
	for x in [-length * 0.5 + 0.2, 0.0, length * 0.5 - 0.2]:
		MK.box(g, Vector3(0.12, 3.6, 0.12), Vector3(x, 1.8, rows * 0.55), Color("6c7176"), 0.7)
	var roof := MK.box(g, Vector3(length + 0.6, 0.06, rows * 0.55 + 0.8), Vector3(0, 3.6, rows * 0.55 * 0.5), Color("c3c6c9"), 0.6, Vector3(-6, 0, 0))
	(roof.material_override as StandardMaterial3D).roughness = 0.45
	# pubblico: sagome intere in tre pose (braccia giù, su, una su), colori dal dato d'istanza
	var per_row := int((length - 0.4) / 0.32)
	var mat := SK.crowd_material()
	var crowd := []
	for pose in 3:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = SK.person(pose)
		crowd.append([])
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		crowd[pose] = mi
	var spots := [[], [], []]
	for r in rows:
		for c in per_row:
			if rng.randf() > 0.85:
				continue
			var p := Vector3(-length * 0.5 + 0.2 + c * 0.32 + rng.randf_range(-0.05, 0.05), 0.35 + r * 0.35, r * 0.55 - 0.02)
			var hs := rng.randf_range(0.88, 1.08)
			var b := Basis(Vector3.UP, PI + rng.randf_range(-0.35, 0.35)).scaled(Vector3(hs * rng.randf_range(0.92, 1.1), hs, hs))
			var roll := rng.randf()
			var pose := 0 if roll < 0.78 else (1 if roll < 0.9 else 2)
			var pick := Color(rng.randf(), rng.randf(), rng.randf(), rng.randf())
			spots[pose].append([g.transform * Transform3D(b, p), pick])
	for pose in 3:
		var mm: MultiMesh = crowd[pose].multimesh
		mm.instance_count = spots[pose].size()
		for j in spots[pose].size():
			mm.set_instance_transform(j, spots[pose][j][0])
			mm.set_instance_custom_data(j, spots[pose][j][1])


## Cerca un rettilineo piano lungo 90 campioni con un lato libero per la tribuna: [k0, k1, lato].
func _stand_spot(edge_u: float) -> Array:
	var span := 90
	var depth := 6 * 0.55 + 0.8
	for off in range(0, track.n, 15):
		for k0 in [posmod(40 + off, track.n), posmod(40 - off, track.n)]:
			var k1: int = k0 + span
			var ok := true
			for k in range(k0, k1 + 1, 5):
				var kk := posmod(k, track.n)
				if track.radius_at(1.0, kk) < 4000.0 or track.zones[kk] != Track.Zone.NONE or track.cross[kk] != 0 or track.hgt[kk] > 1.0:
					ok = false
					break
			if not ok:
				continue
			for sd in [-1.0, 1.0]:
				var free := true
				for k in range(k0, k1 + 1, 4):
					var fr := _frame(k)
					var base := _pt(posmod(k, track.n), 0.0)
					for dd in [edge_u + 2.2, edge_u + 2.2 + depth * 0.5, edge_u + 2.2 + depth]:
						var q: Vector3 = Vector3(base.x, 0, base.z) + fr["n"] * sd * dd
						if not _free(Vector2(q.x, q.z), edge_u + 0.6):
							free = false
							break
					if not free:
						break
				if free:
					return [k0, k1, sd]
	return []


## Vero se vicino al campione k c'è un giro della morte (lì niente oggetti a bordo pista).
func _near_loop(k: int) -> bool:
	for d in range(-24, 25, 4):
		var kk := posmod(k + d, track.n)
		if track.zones[kk] == Track.Zone.LOOP or track.deck[kk] == 1:
			return true   # (anche la pista in alto: niente pali che la bucano)
	return false


## Guardrail in acciaio zincato (lama a doppia onda su paletti) al posto dei pannelli colorati.
func _boards(edge_u: float) -> void:
	var xfs: Array[Transform3D] = []
	var step := 5
	for k in range(0, track.n, step):
		if track.zones[k] == Track.Zone.JUMP or _near_loop(k):
			continue
		var fr := _frame(k)
		for sd in [-1.0, 1.0]:
			var p := _pt(k, sd * _edge_px())
			var q: Vector3 = Vector3(p.x, 0, p.z) + fr["n"] * sd * 0.9
			if not _free(Vector2(q.x, q.z), edge_u + 0.5):
				continue
			xfs.append(Transform3D(Basis.looking_at(fr["f"], Vector3.UP), q))
	var mm := _multi(_armco_mesh(float(step) * track.length / track.n * S * 0.98), Color.WHITE, xfs.size())
	var m := mm.material_override as StandardMaterial3D
	m.metallic = 0.65
	m.roughness = 0.42
	m.vertex_color_is_srgb = true
	for i in xfs.size():
		mm.multimesh.set_instance_transform(i, xfs[i])
		mm.multimesh.set_instance_color(i, Color.WHITE)


## Una campata di guardrail lunga L (asse z): lama ondulata sui due lati, paletto a metà.
func _armco_mesh(L: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var prof := [Vector2(0.0, 0.0), Vector2(0.022, 0.03), Vector2(0.022, 0.07), Vector2(0.008, 0.1),
		Vector2(0.022, 0.13), Vector2(0.022, 0.17), Vector2(0.0, 0.2)]
	var y0 := 0.12
	var steel := Color("b4b8bb")
	for sd in [-1.0, 1.0]:
		for i in prof.size() - 1:
			var a: Vector2 = prof[i]
			var b: Vector2 = prof[i + 1]
			var pa := Vector3(sd * (a.x + 0.012), y0 + a.y, 0)
			var pb := Vector3(sd * (b.x + 0.012), y0 + b.y, 0)
			var dz := Vector3(0, 0, L * 0.5)
			var col := steel.darkened(0.04 * i)
			_quad(st, pa - dz, pb - dz, pb + dz, pa + dz, col)
	# bordo superiore e inferiore
	for yy in [y0, y0 + 0.2]:
		_quad(st, Vector3(-0.012, yy, -L * 0.5), Vector3(0.012, yy, -L * 0.5), Vector3(0.012, yy, L * 0.5), Vector3(-0.012, yy, L * 0.5), steel.darkened(0.1))
	# paletto
	var w := 0.03
	var post := Color("8a8f93")
	var hgt := y0 + 0.2
	for f in [[Vector3(-w, 0, -w), Vector3(w, 0, -w)], [Vector3(w, 0, -w), Vector3(w, 0, w)], [Vector3(w, 0, w), Vector3(-w, 0, w)], [Vector3(-w, 0, w), Vector3(-w, 0, -w)]]:
		var p0: Vector3 = f[0]
		var p1: Vector3 = f[1]
		_quad(st, p0, p1, p1 + Vector3(0, hgt, 0), p0 + Vector3(0, hgt, 0), post)
	st.generate_normals()
	return st.commit()


func _flags(edge_u: float) -> void:
	var poles: Array[Transform3D] = []
	var flags: Array[Transform3D] = []
	var cols: Array[Color] = []
	var palette := [Color("a8322d"), Color("2d5f9a"), Color("c9a53a"), Color("3f7044"), Color("d0d0cc")]
	for k in range(10, track.n, 36):
		if _near_loop(k):
			continue
		var fr := _frame(k)
		for sd in [-1.0, 1.0]:
			var p := _pt(k, sd * _edge_px())
			var q: Vector3 = Vector3(p.x, 0, p.z) + fr["n"] * sd * 1.6
			if not _free(Vector2(q.x, q.z), edge_u + 1.0):
				continue
			poles.append(Transform3D(Basis(), q + Vector3(0, 1.4, 0)))
			var b := Basis.looking_at(fr["n"], Vector3.UP)
			flags.append(Transform3D(b, q + Vector3(0, 2.5, 0) + b.x * 0.32))
			cols.append(palette[cols.size() % palette.size()])
	var pm := CylinderMesh.new()
	pm.top_radius = 0.03
	pm.bottom_radius = 0.04
	pm.height = 2.8
	var mp := _multi(pm, Color("9da2a6"), poles.size())
	(mp.material_override as StandardMaterial3D).metallic = 0.7
	(mp.material_override as StandardMaterial3D).roughness = 0.4
	var fm := BoxMesh.new()
	fm.size = Vector3(0.6, 0.38, 0.006)
	var mf := _multi(fm, Color.WHITE, flags.size())
	(mf.material_override as StandardMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
	(mf.material_override as StandardMaterial3D).backlight_enabled = true
	(mf.material_override as StandardMaterial3D).backlight = Color(0.35, 0.35, 0.35)
	for j in poles.size():
		mp.multimesh.set_instance_transform(j, poles[j])
		mf.multimesh.set_instance_transform(j, flags[j])
		mf.multimesh.set_instance_color(j, cols[j])


func _tire_stacks(edge_u: float) -> void:
	var xfs: Array[Transform3D] = []
	var cols: Array[Color] = []
	for k in range(0, track.n, 4):
		if absf(bank[k]) < deg_to_rad(BANK_DEG) * 0.5 or _near_loop(k):
			continue
		var sd := -signf(bank[k])  # lato esterno della curva
		var fr := _frame(k)
		var p := _pt(k, sd * _edge_px())
		var q: Vector3 = Vector3(p.x, 0, p.z) + fr["n"] * sd * 0.65
		if not _free(Vector2(q.x, q.z), edge_u + 0.3):
			continue
		for h in 3:
			xfs.append(Transform3D(Basis(), q + Vector3(0, 0.07 + h * 0.13, 0)))
			cols.append(Color("1c1c1c") if (k / 4 + h) % 3 != 0 else Color("d6d4cf"))
	var tor := TorusMesh.new()
	tor.inner_radius = 0.12
	tor.outer_radius = 0.24
	tor.rings = 20
	tor.ring_segments = 8
	var mm := _multi(tor, Color.WHITE, xfs.size())
	(mm.material_override as StandardMaterial3D).roughness = 0.88
	for i in xfs.size():
		mm.multimesh.set_instance_transform(i, xfs[i])
		mm.multimesh.set_instance_color(i, cols[i])


func _bushes(center: Vector2, rng: RandomNumberGenerator) -> void:
	var xfs: Array[Transform3D] = []
	var tries := 0
	var nb := int(140.0 * clampf(ext.x * ext.y / 1050.0, 1.0, 4.0))
	while xfs.size() < nb and tries < 6000:
		tries += 1
		var p := center + Vector2(rng.randf_range(-ext.x - 6.0, ext.x + 6.0), rng.randf_range(-ext.y - 6.0, ext.y + 6.0))
		if not _free(p, 3.2):
			continue
		var s := rng.randf_range(0.4, 0.9)
		var gy := land.height_at(p) if land != null else 0.0
		if land != null and gy < land.water + 0.3:
			continue
		xfs.append(Transform3D(Basis().scaled(Vector3(s, s * 0.7, s)), Vector3(p.x, maxf(gy, 0.0) + s * 0.25, p.y)))
	var sph := SphereMesh.new()
	sph.radius = 0.6
	sph.height = 1.0
	sph.radial_segments = 12
	sph.rings = 6
	var mm := _multi(sph, Color.WHITE, xfs.size())
	_foliage(mm)
	for i in xfs.size():
		mm.multimesh.set_instance_transform(i, xfs[i])
		mm.multimesh.set_instance_color(i, EnvLook.mute((th["bush"][0] as Color).lerp(th["bush"][1], rng.randf()), 0.72, 0.85))


func _hills(center: Vector2, rng: RandomNumberGenerator) -> void:
	var sph := SphereMesh.new()
	sph.radius = 1.0
	sph.height = 2.0
	sph.radial_segments = 24
	sph.rings = 10
	var mm := _multi(sph, Color.WHITE, 26)
	# colline col terreno vero (erba o sabbia), roccia sui fianchi ripidi
	var hs := ShaderMaterial.new()
	hs.shader = _ground_shader()
	var hc: Array = th.get("terrain", th["ground"])
	_ground_params(hs, [EnvLook.mute(th["hill"][0], 0.8, 0.95).lerp(hc[0], 0.65), EnvLook.mute(th["hill"][1], 0.8, 0.95).lerp(hc[1], 0.65), hc[2] if hc.size() > 2 else hc[1]], th.get("verge", Color("6e604c")))
	hs.set_shader_parameter("steep", 0.45)
	hs.set_shader_parameter("col_rock", _lin(EnvLook.mute(th["mount"][0], 0.6, 0.8)))
	mm.material_override = hs
	for i in 26:
		var a := TAU * i / 26.0 + rng.randf_range(-0.1, 0.1)
		var s := rng.randf_range(18, 34)
		var dir := Vector2(cos(a) * (ext.x + 30.0), sin(a) * (ext.y + 30.0))
		var p := center + dir * rng.randf_range(1.0, 1.5)
		# la collina non deve coprire la pista: la si allontana finché è libera
		var tries := 0
		while not _free(p, s + 2.5) and tries < 40:
			p += dir.normalized() * 3.0
			tries += 1
		mm.multimesh.set_instance_transform(i, Transform3D(Basis().scaled(Vector3(s, s * rng.randf_range(0.25, 0.45), s)), Vector3(p.x, -s * 0.1, p.y)))
		mm.multimesh.set_instance_color(i, (th["hill"][0] as Color).lerp(th["hill"][1], rng.randf()))
	# montagne lontane
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 1.0
	cone.height = 1.0
	cone.radial_segments = 9
	cone.rings = 3
	var mt := _multi(cone, Color.WHITE, 12)
	mt.material_override = _mountain_mat()
	mt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for i in 12:
		var a := TAU * i / 12.0 + 0.2
		var p := center + Vector2(cos(a), sin(a)) * (ext.length() + rng.randf_range(90.0, 130.0))
		var s := rng.randf_range(40, 70)
		mt.multimesh.set_instance_transform(i, Transform3D(Basis().scaled(Vector3(s, s * 0.7, s)), Vector3(p.x, s * 0.3, p.y)))
		mt.multimesh.set_instance_color(i, EnvLook.mute((th["mount"][0] as Color).lerp(th["mount"][1], rng.randf()), 0.7, 0.9))


## Paesaggio vero (Terrain3D) per i temi con "t3d": montagne, pareti di canyon o vulcano intorno,
## il prato resta solo nella striscia in piano lungo la pista; laghi o lava nelle conche.
func _land_build(c: Vector2, grass_mat: ShaderMaterial) -> void:
	if not th.has("t3d") or not TerrainLand.available():
		return
	var pts := PackedVector2Array()
	for k in range(0, track.n, 2):
		pts.append(track.center[k] * S)
	var cfg: Dictionary = th["t3d"]
	var l := TerrainLand.new()
	if not l.build(self, pts, c, ext, cfg):
		return
	land = l
	var cm := l.clip_mask(float(cfg.get("near", 16.0)) * 0.8)
	grass_mat.set_shader_parameter("clip", cm[0])
	grass_mat.set_shader_parameter("clip_rect", cm[1])
	# sotto tutto, oltre il bordo della mappa: un fondo dello stesso colore delle pareti
	var back := MeshInstance3D.new()
	var bp := PlaneMesh.new()
	bp.size = Vector2(1600, 1600)
	back.mesh = bp
	var bm := StandardMaterial3D.new()
	bm.albedo_color = (cfg.get("slope", Color("6e655c")) as Color).darkened(0.2)
	bm.roughness = 1.0
	back.material_override = bm
	back.position = Vector3(c.x, -4.0, c.y)
	back.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(back)
	if l.water > -50.0:
		var mc := Vector2(l.ox + l.nx * TerrainLand.CELL * 0.5, l.oz + l.nz * TerrainLand.CELL * 0.5)
		_basin(mc, str(cfg.get("basin", "lake")), l.water, Vector2(l.nx, l.nz) * TerrainLand.CELL - Vector2(6, 6))
	if l.crater.w > 0.0:
		# lava che ribolle nel cratere del vulcano, visibile da lontano
		var cr := MeshInstance3D.new()
		var cy := CylinderMesh.new()
		cy.top_radius = l.crater.w
		cy.bottom_radius = l.crater.w * 0.7
		cy.height = 1.0
		cr.mesh = cy
		var lm := StandardMaterial3D.new()
		lm.albedo_color = Color(1.0, 0.4, 0.08)
		lm.emission_enabled = true
		lm.emission = Color(1.0, 0.45, 0.1)
		lm.emission_energy_multiplier = 3.0
		lm.disable_fog = true
		cr.material_override = lm
		cr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var floor_y := l.height_at(Vector2(l.crater.x, l.crater.z))
		var rim_y := l.height_at(Vector2(l.crater.x + l.crater.w * 1.15, l.crater.z))
		cr.position = Vector3(l.crater.x, lerpf(floor_y, rim_y, 0.55), l.crater.z)
		add_child(cr)
		# bagliore sopra il cratere (si vede dalla pista anche se la lava è dentro)
		var glow := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(l.crater.w * 5.0, l.crater.w * 3.5)
		glow.mesh = qm
		var gs := ShaderMaterial.new()
		var gsh := Shader.new()
		gsh.code = """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;
void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}
void fragment() {
	vec2 q = (UV - vec2(0.5, 0.75)) * vec2(1.0, 1.4);
	float g = exp(-dot(q, q) * 9.0) * (0.85 + 0.15 * sin(TIME * 2.3));
	g *= smoothstep(0.5, 0.25, abs(UV.x - 0.5)) * smoothstep(0.0, 0.25, UV.y) * smoothstep(1.0, 0.85, UV.y);
	ALBEDO = vec3(1.0, 0.42, 0.12) * g * 1.3;
}
"""
		gs.shader = gsh
		glow.material_override = gs
		glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		glow.position = Vector3(l.crater.x, rim_y + l.crater.w * 0.9, l.crater.z)
		add_child(glow)


## Specchio d'acqua (lago) o lava che scorre e brilla, alla quota delle conche.
func _basin(c: Vector2, kind: String, y: float, w: Vector2) -> void:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = w   # solo dentro la mappa del paesaggio, mai oltre il bordo
	mi.mesh = pm
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	if kind == "lava":
		sh.code = """
shader_type spatial;
render_mode unshaded, fog_disabled;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float h(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
float vn(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) {
	float a = 0.5; float r = 0.0;
	for (int i = 0; i < 4; i++) { r += a * vn(p); p = p * 2.03 + 1.7; a *= 0.5; }
	return r;
}
void fragment() {
	vec2 p = wp.xz * 0.12;
	float n = fbm(p + vec2(TIME * 0.05, TIME * 0.03));
	float m = fbm(p * 1.7 - vec2(TIME * 0.04, 0.0) + 9.0);
	// croste scure che galleggiano, crepe incandescenti tra una crosta e l'altra
	float crust = smoothstep(0.47, 0.56, n);
	float crack = 1.0 - smoothstep(0.0, 0.035, abs(n - 0.5));
	vec3 hot = mix(vec3(0.75, 0.13, 0.02), vec3(1.0, 0.5, 0.08), m);
	vec3 c = mix(hot, vec3(0.09, 0.035, 0.025) + hot * 0.08, crust);
	c += vec3(1.0, 0.6, 0.2) * crack * 0.7;
	ALBEDO = c;
}
"""
	else:
		sh.code = """
shader_type spatial;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float spark = pow(max(sin(wp.x * 1.6 + TIME * 1.7) * sin(wp.z * 1.3 - TIME * 1.2), 0.0), 14.0);
	ALBEDO = vec3(0.07, 0.27, 0.36) + vec3(spark * 0.45);
	ROUGHNESS = 0.08;
	SPECULAR = 0.85;
	METALLIC = 0.1;
}
"""
	sm.shader = sh
	mi.material_override = sm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(c.x, y, c.y)
	add_child(mi)


## Nuvole e stelle sono disegnate dal cielo (env_look.gd): niente sfere bianche appese.
func _clouds(_center: Vector2, _rng: RandomNumberGenerator) -> void:
	pass


## Montagne lontane: roccia con canaloni, neve in cima, velate dalla foschia.
func _mountain_mat() -> ShaderMaterial:
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
uniform float snow = 0.0;
varying vec3 wp;
varying vec3 tint;
varying float top;
void vertex() {
	tint = COLOR.rgb;
	top = VERTEX.y + 0.5;
	float a = atan(VERTEX.x, VERTEX.z);
	VERTEX.xz *= 1.0 + sin(a * 5.0 + VERTEX.y * 4.0) * 0.06 * (1.0 - top);
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
float h(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
float vn(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y);
}
void fragment() {
	float n = vn(wp.xz * 0.08 + wp.y * 0.1) * 0.6 + vn(wp.xz * 0.4) * 0.4;
	float gully = smoothstep(0.4, 0.8, vn(vec2(atan(wp.x, wp.z) * 20.0, wp.y * 0.05)));
	vec3 c = tint * (0.75 + 0.4 * n) * (1.0 - gully * 0.2);
	float cap = smoothstep(0.92 - snow * 0.55, 1.0 - snow * 0.55, top + (n - 0.5) * 0.25) * step(0.01, snow);
	c = mix(c, vec3(0.86, 0.88, 0.92), cap);
	ALBEDO = c;
	ROUGHNESS = 0.9;
	SPECULAR = 0.2;
}
"""
	sm.shader = sh
	# neve in cima: tanta sul passo innevato, un po' sulle Alpi del prato, mai su deserto e spiaggia
	sm.set_shader_parameter("snow", {"pine": 1.0, "round": 0.55}.get(th.get("tree", ""), 0.0))
	return sm


# ---------------------------------------------------------------- ambientazioni: alberi, mare, luci, effetti

func _lin(c: Color) -> Vector3:
	var l := c.srgb_to_linear()
	return Vector3(l.r, l.g, l.b)


func _trees(spots: Array[Vector3], rng: RandomNumberGenerator) -> void:
	var leaf: Array = th["leaf"]
	var n := spots.size()
	match th["tree"]:
		"pine":
			var trunk := CylinderMesh.new()
			trunk.top_radius = 0.12
			trunk.bottom_radius = 0.18
			trunk.height = 1.0
			var cone := CylinderMesh.new()
			cone.top_radius = 0.0
			cone.bottom_radius = 1.0
			cone.height = 1.6
			cone.radial_segments = 9
			cone.rings = 2
			var mt := _multi(trunk, Color("4a3426"), n)
			_bark(mt)
			# abete: quattro palchi di rami sempre più stretti, neve sopra i rami
			var tiers := 4
			var mc := _multi(cone, Color.WHITE, n * tiers)
			_foliage(mc, 1.0 if th.get("terrain", [Color.WHITE])[0].v > 0.8 else 0.0)
			for i in n:
				var s := rng.randf_range(0.8, 1.7)
				var p := spots[i]
				mt.multimesh.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ONE * s), p + Vector3(0, 0.5 * s, 0)))
				mt.multimesh.set_instance_color(i, Color("4a3426").darkened(rng.randf() * 0.2))
				var col := EnvLook.mute((leaf[0] as Color).lerp(leaf[1], rng.randf()), 0.75, 0.85)
				var yaw := Basis(Vector3.UP, rng.randf() * TAU)
				for j in tiers:
					var f := float(j) / tiers
					var w := lerpf(1.25, 0.45, f) * s
					var b := yaw * Basis().scaled(Vector3(w, lerpf(0.95, 0.7, f) * s, w))
					mc.multimesh.set_instance_transform(i * tiers + j, Transform3D(b, p + Vector3(0, (1.35 + f * 2.1) * s, 0)))
					mc.multimesh.set_instance_color(i * tiers + j, col.lightened(f * 0.06))
		"cactus":
			# saguari costolati con 0, 1 o 2 braccia e rocce d'arenaria a strati: tre varianti ciascuno
			var cact := []
			var rks := []
			var rock_base := EnvLook.mute((th["hill"][0] as Color).lerp(th["hill"][1], 0.5), 0.8, 0.95)
			for v in 3:
				var mc := _multi(SK.saguaro(rng, [2, 1, 0][v]), Color.WHITE, 0)
				(mc.material_override as StandardMaterial3D).roughness = 0.75
				cact.append([mc, []])
				var mr := _multi(SK.rock(rng, rock_base), Color.WHITE, 0)
				rks.append([mr, []])
			for i in n:
				var s := rng.randf_range(0.8, 1.4)
				var p := spots[i]
				var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s)
				var tint := Color.WHITE.lerp(Color(0.85, 0.95, 0.8), rng.randf())
				cact[i % 3][1].append([Transform3D(b, p), tint])
				var rp := p + Vector3(rng.randf_range(-2, 2), 0, rng.randf_range(-2, 2))
				var rs := rng.randf_range(0.4, 1.1)
				var rb := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(rs, rs * rng.randf_range(0.8, 1.3), rs))
				rks[(i * 7 + 1) % 3][1].append([Transform3D(rb, rp), Color.WHITE.darkened(rng.randf() * 0.15)])
			for grp in cact + rks:
				_fill(grp[0], grp[1])
		"palm":
			# palme: tronco curvo ad anelli e fronde arcuate, tre varianti in un'unica mesh ciascuna
			var pal := []
			for v in 3:
				var ml := _multi(SK.palm(rng), Color.WHITE, 0)
				var m := ml.material_override as StandardMaterial3D
				m.cull_mode = BaseMaterial3D.CULL_DISABLED
				m.backlight_enabled = true
				m.backlight = Color(0.25, 0.3, 0.12)
				m.roughness = 0.75
				pal.append([ml, []])
			for i in n:
				var s := rng.randf_range(0.85, 1.3)
				var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s)
				var tint := Color.WHITE.lerp(Color(0.9, 1.0, 0.85), rng.randf())
				pal[i % 3][1].append([Transform3D(b, spots[i]), tint])
			for grp in pal:
				_fill(grp[0], grp[1])
		"city":
			_buildings(spots, rng)
		_:
			var trunk := CylinderMesh.new()
			trunk.top_radius = 0.14
			trunk.bottom_radius = 0.24
			trunk.height = 2.0
			trunk.radial_segments = 8
			var crown := SphereMesh.new()
			crown.radius = 1.0
			crown.height = 1.8
			crown.radial_segments = 14
			crown.rings = 8
			var mt := _multi(trunk, Color("4f3b2c"), n)
			_bark(mt)
			var parts := 5
			var mc := _multi(crown, Color.WHITE, n * parts)
			_foliage(mc)
			for i in n:
				var s := rng.randf_range(0.8, 1.5)
				var b := Basis().scaled(Vector3.ONE * s)
				mt.multimesh.set_instance_transform(i, Transform3D(b, spots[i] + Vector3(0, 1.0 * s, 0)))
				mt.multimesh.set_instance_color(i, Color("4f3b2c").darkened(rng.randf() * 0.2))
				var base_col := EnvLook.mute((leaf[0] as Color).lerp(leaf[1], rng.randf()), 0.72, 0.8)
				for j in parts:
					var off := Vector3(rng.randf_range(-0.7, 0.7), rng.randf_range(2.2, 3.4), rng.randf_range(-0.7, 0.7))
					if j == 0:
						off = Vector3(0, 2.8, 0)
					var cs := rng.randf_range(0.8, 1.25) * s
					var cb := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(cs, cs * 0.9, cs))
					mc.multimesh.set_instance_transform(i * parts + j, Transform3D(cb, spots[i] + off * s))
					mc.multimesh.set_instance_color(i * parts + j, base_col.lightened(rng.randf_range(-0.08, 0.1)))


## Chiome degli alberi e cespugli: masse di foglie irregolari, interno in ombra, controluce,
## un filo di vento. Colori dalla tinta dell'istanza.
func _foliage(mi: MultiMeshInstance3D, snow := 0.0) -> void:
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
uniform float snow = 0.0;
varying vec3 lp;
varying vec3 tint;
varying float wy;
float h3(vec3 p) { return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453); }
float vn3(vec3 p) {
	vec3 i = floor(p); vec3 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(h3(i), h3(i + vec3(1, 0, 0)), f.x), mix(h3(i + vec3(0, 1, 0)), h3(i + vec3(1, 1, 0)), f.x), f.y);
	float b = mix(mix(h3(i + vec3(0, 0, 1)), h3(i + vec3(1, 0, 1)), f.x), mix(h3(i + vec3(0, 1, 1)), h3(i + vec3(1, 1, 1)), f.x), f.y);
	return mix(a, b, f.z);
}
void vertex() {
	lp = VERTEX;
	tint = pow(COLOR.rgb, vec3(2.2));
	vec3 w = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float n = vn3(VERTEX * 2.2 + w.xzx * 0.1) - 0.5;
	VERTEX += NORMAL * n * 0.32;
	VERTEX.x += sin(TIME * 1.3 + w.x * 0.7 + w.z * 0.5) * 0.025 * max(VERTEX.y, 0.0);
	wy = (MODEL_MATRIX * vec4(NORMAL, 0.0)).y;
}
void fragment() {
	float clump = vn3(lp * 6.0);
	float leaf = vn3(lp * 22.0);
	float occl = clamp(0.45 + 0.55 * (lp.y * 0.5 + 0.5), 0.0, 1.0);
	vec3 c = tint * (0.55 + 0.45 * clump) * (0.82 + 0.3 * leaf) * occl;
	// cime più chiare e giallognole dove batte il sole
	c = mix(c, c * vec3(1.15, 1.12, 0.85), smoothstep(0.3, 0.9, wy) * 0.35);
	float sn = smoothstep(0.45, 0.8, wy + (clump - 0.5) * 0.9) * snow * 0.85;
	c = mix(c, vec3(0.88, 0.9, 0.93), sn);
	ALBEDO = c;
	ROUGHNESS = mix(0.78, 0.55, sn);
	SPECULAR = 0.3;
	BACKLIGHT = tint * 0.45 * (1.0 - sn);
	vec3 g = vec3(vn3(lp * 14.0 + 1.0), vn3(lp * 14.0 + 7.0), vn3(lp * 14.0 + 13.0)) - 0.5;
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(g, 0.0)).xyz * 0.9);
}
"""
	sm.shader = sh
	sm.set_shader_parameter("snow", snow)
	mi.material_override = sm


## Corteccia: venature verticali e tinta del legno dell'istanza.
func _bark(mi: MultiMeshInstance3D) -> void:
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
varying vec3 lp;
varying vec3 tint;
void vertex() { lp = VERTEX; tint = pow(COLOR.rgb, vec3(2.2)); }
float h(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
float vn(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y);
}
void fragment() {
	float a = atan(lp.x, lp.z);
	float ridge = vn(vec2(a * 6.0, lp.y * 3.0));
	vec3 c = tint * (0.6 + 0.55 * ridge);
	c *= 0.75 + 0.25 * smoothstep(-0.5, 0.2, lp.y);
	ALBEDO = c;
	ROUGHNESS = 0.92;
	SPECULAR = 0.2;
}
"""
	sm.shader = sh
	mi.material_override = sm


## Palazzi con finestre accese (pista di notte).
func _buildings(spots: Array[Vector3], rng: RandomNumberGenerator) -> void:
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = bm
	mm.instance_count = spots.size()
	var palette := [Color("2a3350"), Color("343c5c"), Color("232a44"), Color("3d3550")]
	for i in spots.size():
		var w := rng.randf_range(2.5, 4.5)
		var d := rng.randf_range(2.5, 4.5)
		var h := rng.randf_range(4.0, 14.0)
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(w, h, d))
		mm.set_instance_transform(i, Transform3D(b, spots[i] + Vector3(0, h * 0.5, 0)))
		mm.set_instance_color(i, palette[rng.randi() % palette.size()])
		mm.set_instance_custom_data(i, Color(w, h, d, rng.randf()))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
varying vec3 lp;
varying vec3 sz;
varying float seed;
varying vec3 base;
void vertex() {
	lp = VERTEX;
	sz = INSTANCE_CUSTOM.xyz;
	seed = INSTANCE_CUSTOM.w;
	base = COLOR.rgb;
}
float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7)) + seed * 17.0) * 43758.5453); }
void fragment() {
	vec3 p = (lp + 0.5) * sz;
	vec2 uv = abs(lp.x) > 0.49 ? p.zy : p.xy;
	vec2 cell = floor(uv / vec2(0.7, 0.9));
	vec2 f = fract(uv / vec2(0.7, 0.9));
	float win = step(0.2, f.x) * step(f.x, 0.8) * step(0.25, f.y) * step(f.y, 0.75);
	float on = step(0.68, h(cell));
	if (abs(lp.y) > 0.49 || p.y < 0.6) { win = 0.0; }
	ALBEDO = base * 0.6;
	ROUGHNESS = 0.8;
	EMISSION = vec3(1.0, 0.82, 0.45) * win * on * 1.1;
}
"""
	sm.shader = sh
	mi.material_override = sm
	add_child(mi)


func _sea(c: Vector2, size: Vector2) -> void:
	var shore_z := c.y + size.y * 0.5 - 30.0
	var sea := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(500, 200)
	pm.subdivide_width = 40
	pm.subdivide_depth = 16
	sea.mesh = pm
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
uniform float shore_z;
varying vec3 wp;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += sin(wp.x * 0.35 + TIME * 1.3) * 0.08 + sin(wp.z * 0.5 + TIME) * 0.06;
}
void fragment() {
	float deep_f = smoothstep(0.0, 8.0, wp.z - shore_z);
	vec3 deep = vec3(0.05, 0.22, 0.38);
	vec3 shallow = vec3(0.18, 0.55, 0.62);
	float spark = pow(max(sin(wp.x * 2.1 + TIME * 2.0) * sin(wp.z * 1.7 - TIME * 1.4), 0.0), 12.0);
	ALBEDO = mix(shallow, deep, deep_f) + vec3(spark * 0.5);
	ROUGHNESS = 0.15;
	SPECULAR = 0.8;
}
"""
	sm.shader = sh
	sm.set_shader_parameter("shore_z", shore_z)
	sea.material_override = sm
	sea.position = Vector3(c.x, -0.02, shore_z + 100.0)
	add_child(sea)
	# schiuma sulla riva
	MK.box(self, Vector3(500, 0.02, 0.6), Vector3(c.x, -0.015, shore_z), Color("f4efe2"), 0.0)


func _stars(center: Vector2, rng: RandomNumberGenerator) -> void:
	var sph := SphereMesh.new()
	sph.radius = 0.35
	sph.height = 0.7
	sph.radial_segments = 6
	sph.rings = 3
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = sph
	mm.instance_count = 260
	for i in 260:
		var a := rng.randf() * TAU
		var e := rng.randf_range(0.12, 1.3)
		var r := 170.0 + ext.length()
		var p := Vector3(center.x + cos(a) * cos(e) * r, sin(e) * r, center.y + sin(a) * cos(e) * r)
		mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ONE * rng.randf_range(0.5, 1.4)), p))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(1.0, 1.0, 1.0)
	m.disable_fog = true
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


## Lampioni lungo la pista con luce calda.
func _lamps(edge_u: float) -> void:
	var poles: Array[Transform3D] = []
	var heads: Array[Transform3D] = []
	var lights := 0
	var every := 22
	for k in range(6, track.n, every):
		if _near_loop(k):
			continue
		var fr := _frame(k)
		var sd := 1.0 if (k / every) % 2 == 0 else -1.0
		var p := _pt(k, sd * _edge_px())
		var q: Vector3 = Vector3(p.x, 0, p.z) + fr["n"] * sd * 1.1
		if not _free(Vector2(q.x, q.z), edge_u + 0.6):
			continue
		poles.append(Transform3D(Basis(), q + Vector3(0, 1.6, 0)))
		heads.append(Transform3D(Basis(), q + Vector3(0, 3.2, 0) - fr["n"] * sd * 0.5))
		if lights < 8 and (k / every) % 4 == 0:
			var ol := OmniLight3D.new()
			ol.position = q + Vector3(0, 3.0, 0) - fr["n"] * sd * 0.8
			ol.light_color = Color("ffd9a0")
			ol.light_energy = 2.0
			ol.omni_range = 7.0
			add_child(ol)
			lights += 1
	var pm := CylinderMesh.new()
	pm.top_radius = 0.04
	pm.bottom_radius = 0.06
	pm.height = 3.2
	var mp := _multi(pm, Color("3a4152"), poles.size())
	for i in poles.size():
		mp.multimesh.set_instance_transform(i, poles[i])
	var hm := BoxMesh.new()
	hm.size = Vector3(0.5, 0.12, 0.25)
	var mh := MultiMesh.new()
	mh.transform_format = MultiMesh.TRANSFORM_3D
	mh.mesh = hm
	mh.instance_count = heads.size()
	for i in heads.size():
		mh.set_instance_transform(i, heads[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mh
	var m := StandardMaterial3D.new()
	m.albedo_color = Color("fff1d0")
	m.emission_enabled = true
	m.emission = Color("ffd9a0")
	m.emission_energy_multiplier = 3.0
	mi.material_override = m
	add_child(mi)


func _update_fx(c, holder: Node3D, delta: float) -> void:
	var fx = car_fx[c]
	var running: bool = c.state == 0 and holder.visible
	var speed: float = c.v if c.state != 1 else 0.0
	# assetto: si siede dietro in accelerazione, si tuffa in frenata, si piega fuori in curva
	var pitch_t := clampf(float(c.accel_now) * 0.00012, -0.06, 0.06)
	if c.braking and speed > 80.0:
		pitch_t = -0.07
	var r: float = track.radius_at(c.lane, floori(c.idx))
	var lat := 0.0
	if r < 3000.0 and running:
		lat = clampf(speed * speed / maxf(r, 1.0) * 0.00011, 0.0, 0.09) * -track.curv_sign[posmod(floori(c.idx), track.n)]
	fx.update(delta, speed * S, pitch_t, lat, running and c.boosting, c.braking,
		running and not c.airborne and (c.slip > 0.08 or (c.braking and speed > 200.0)),
		running and c.slip > 0.15 and not c.airborne,
		running and c.v > c.vmax * 0.95 and not c.airborne)
