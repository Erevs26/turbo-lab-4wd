extends RefCounted
## Mesh procedurali leggere per lo scenario delle piste (da usare in MultiMesh):
## pubblico a figura intera, saguari costolati con le braccia, palme ad anelli con fronde vere,
## rocce irregolari a strati. Colori e ombre nei colori dei vertici: un solo materiale per tipo.
## Unità come la vista di gara (persona alta circa 0,5).


# ---------------------------------------------------------------- utilità

static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, ca: Color, cb := Color(-1, 0, 0), cc := Color(-1, 0, 0), cd := Color(-1, 0, 0)) -> void:
	if cb.r < 0.0:
		cb = ca
		cc = ca
		cd = ca
	var vs := [a, b, c, a, c, d]
	var cs := [ca, cb, cc, ca, cc, cd]
	for i in 6:
		st.set_color(cs[i])
		st.add_vertex(vs[i])


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, ca: Color, cb: Color, cc: Color) -> void:
	st.set_color(ca)
	st.add_vertex(a)
	st.set_color(cb)
	st.add_vertex(b)
	st.set_color(cc)
	st.add_vertex(c)


## Parallelepipedo orientato: centro, mezze misure, base (assi), colore (sotto più scuro).
static func _cuboid(st: SurfaceTool, c: Vector3, h: Vector3, b: Basis, col: Color, bottom_dark := 0.75) -> void:
	var p := []
	for i in 8:
		var s := Vector3(-1 if i & 1 == 0 else 1, -1 if i & 2 == 0 else 1, -1 if i & 4 == 0 else 1)
		p.append(c + b * (s * h))
	var lo := Color(col.r * bottom_dark, col.g * bottom_dark, col.b * bottom_dark, col.a)
	var faces := [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]]
	for f in faces:
		var cs := []
		for idx in f:
			cs.append(col if (idx & 2) != 0 else lo)
		_quad(st, p[f[0]], p[f[1]], p[f[2]], p[f[3]], cs[0], cs[1], cs[2], cs[3])


## Tubo lungo una spezzata con raggi diversi per ogni punto; prof(angolo) modula il raggio (costole).
static func _sweep(st: SurfaceTool, pts: Array, radii: Array, sides: int, cols: Array, ribs := 0, rib_k := 0.0, cap := true) -> void:
	var rings := []
	var prev := Vector3.ZERO
	for i in pts.size():
		var t: Vector3
		if i == 0:
			t = pts[1] - pts[0]
		elif i == pts.size() - 1:
			t = pts[i] - pts[i - 1]
		else:
			t = pts[i + 1] - pts[i - 1]
		t = t.normalized()
		var a: Vector3
		if i == 0:
			a = t.cross(Vector3.FORWARD if absf(t.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
		else:
			a = (prev - t * prev.dot(t)).normalized()
		prev = a
		var b := t.cross(a).normalized()
		var ring := []
		for k in sides:
			var ang := TAU * k / sides
			var r: float = radii[i]
			if ribs > 0:
				r *= 1.0 + rib_k * cos(ang * ribs)
			ring.append(pts[i] + (a * cos(ang) + b * sin(ang)) * r)
		rings.append(ring)
	for i in rings.size() - 1:
		for k in sides:
			var k1 := (k + 1) % sides
			var ci: Color = cols[i]
			var cj: Color = cols[i + 1]
			if ribs > 0:
				# solchi tra le costole più scuri
				var g0 := 0.8 + 0.2 * cos(TAU * k / sides * ribs)
				var g1 := 0.8 + 0.2 * cos(TAU * k1 / sides * ribs)
				_quad(st, rings[i][k], rings[i][k1], rings[i + 1][k1], rings[i + 1][k], ci * g0, ci * g1, cj * g1, cj * g0)
			else:
				_quad(st, rings[i][k], rings[i][k1], rings[i + 1][k1], rings[i + 1][k], ci, ci, cj, cj)
	if cap:
		var last: Array = rings[rings.size() - 1]
		var tip: Vector3 = pts[pts.size() - 1] + (pts[pts.size() - 1] - pts[pts.size() - 2]).normalized() * float(radii[radii.size() - 1]) * 0.6
		var cl: Color = cols[cols.size() - 1]
		for k in sides:
			_tri(st, last[k], last[(k + 1) % sides], tip, cl, cl, cl.lightened(0.05))


static func _commit(st: SurfaceTool) -> ArrayMesh:
	st.generate_normals()
	return st.commit()


# ---------------------------------------------------------------- pubblico

## Spettatore in piedi, origine ai piedi. pose: 0 braccia giù, 1 braccia alzate, 2 un braccio alzato.
## Colori dei vertici: r = maglia, g = pelle, b = pantaloni, a = ombra (il materiale li ricolora).
static func person(pose: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var shirt := Color(1, 0, 0, 1)
	var skin := Color(0, 1, 0, 1)
	var pants := Color(0, 0, 1, 1)
	var hair := Color(0, 0, 0, 1)
	var I := Basis()
	for sx in [-1.0, 1.0]:
		_cuboid(st, Vector3(sx * 0.03, 0.11, 0), Vector3(0.024, 0.11, 0.026), I, pants, 0.6)
		_cuboid(st, Vector3(sx * 0.03, 0.008, 0.012), Vector3(0.026, 0.008, 0.036), I, hair, 1.0)
	_cuboid(st, Vector3(0, 0.3, 0), Vector3(0.062, 0.085, 0.034), I, shirt, 0.7)
	_cuboid(st, Vector3(0, 0.395, 0), Vector3(0.016, 0.012, 0.016), I, skin)
	# testa: prisma a sei lati con calotta di capelli
	var hc := Vector3(0, 0.44, 0)
	var sides := 6
	var r := 0.034
	for k in sides:
		var a0 := TAU * k / sides
		var a1 := TAU * (k + 1) / sides
		var p0 := Vector3(cos(a0) * r, 0, sin(a0) * r)
		var p1 := Vector3(cos(a1) * r, 0, sin(a1) * r)
		_quad(st, hc + p0 + Vector3(0, -0.035, 0), hc + p1 + Vector3(0, -0.035, 0), hc + p1 + Vector3(0, 0.02, 0), hc + p0 + Vector3(0, 0.02, 0), skin)
		_quad(st, hc + p0 + Vector3(0, 0.02, 0), hc + p1 + Vector3(0, 0.02, 0), hc + p1 * 0.7 + Vector3(0, 0.042, 0), hc + p0 * 0.7 + Vector3(0, 0.042, 0), hair)
		_tri(st, hc + p0 * 0.7 + Vector3(0, 0.042, 0), hc + p1 * 0.7 + Vector3(0, 0.042, 0), hc + Vector3(0, 0.046, 0), hair, hair, hair)
	# braccia
	for sx in [-1.0, 1.0]:
		var up: bool = pose == 1 or (pose == 2 and sx > 0)
		var sh := Vector3(sx * 0.078, 0.37, 0)
		var b := Basis(Vector3.BACK, sx * (2.7 if up else 0.12))
		var c := sh + b * Vector3(0, -0.085, 0)
		_cuboid(st, c, Vector3(0.017, 0.085, 0.018), b, shirt if not up else shirt, 0.8)
		_cuboid(st, sh + b * Vector3(0, -0.18, 0), Vector3(0.014, 0.015, 0.014), b, skin)
	return _commit(st)


## Materiale del pubblico: ricolora maglia, pelle, pantaloni e capelli dall'INSTANCE_CUSTOM.
static func crowd_material() -> ShaderMaterial:
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
varying vec4 mask;
varying vec4 pick;
const vec3 SHIRT[10] = vec3[](vec3(0.45,0.06,0.05), vec3(0.06,0.15,0.35), vec3(0.6,0.5,0.15), vec3(0.12,0.25,0.1), vec3(0.7,0.7,0.68),
	vec3(0.2,0.12,0.3), vec3(0.6,0.25,0.06), vec3(0.06,0.06,0.07), vec3(0.3,0.32,0.35), vec3(0.75,0.35,0.4));
const vec3 PANTS[5] = vec3[](vec3(0.06,0.09,0.18), vec3(0.04,0.04,0.045), vec3(0.35,0.3,0.2), vec3(0.2,0.2,0.22), vec3(0.1,0.13,0.24));
const vec3 SKIN[4] = vec3[](vec3(0.8,0.55,0.42), vec3(0.62,0.4,0.28), vec3(0.4,0.24,0.15), vec3(0.88,0.66,0.52));
const vec3 HAIR[4] = vec3[](vec3(0.05,0.035,0.025), vec3(0.25,0.15,0.07), vec3(0.6,0.5,0.3), vec3(0.4,0.4,0.4));
void vertex() {
	mask = COLOR;
	pick = INSTANCE_CUSTOM;
}
void fragment() {
	vec3 shirt = SHIRT[int(pick.r * 9.99)];
	vec3 pants = PANTS[int(pick.g * 4.99)];
	vec3 skin = SKIN[int(pick.b * 3.99)];
	vec3 hair = HAIR[int(pick.a * 3.99)];
	float hm = clamp(1.0 - mask.r - mask.g - mask.b, 0.0, 1.0);
	vec3 c = shirt * mask.r + skin * mask.g + pants * mask.b + hair * hm;
	ALBEDO = c * (0.6 + 0.4 * mask.a);
	ROUGHNESS = 0.85;
	SPECULAR = 0.3;
}
"""
	sm.shader = sh
	return sm


# ---------------------------------------------------------------- deserto: saguaro e rocce

## Saguaro costolato (alto circa 2,6 x scala): fusto con la cima tonda e 0-2 braccia a gomito.
static func saguaro(rng: RandomNumberGenerator, arms: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var g := Color(0.42, 0.52, 0.3)
	var gd := Color(0.3, 0.38, 0.22)
	var hgt := rng.randf_range(2.2, 3.0)
	var r := 0.22
	var pts := []
	var rad := []
	var cols := []
	for i in 6:
		var f := float(i) / 5.0
		pts.append(Vector3(sin(f * 2.0) * 0.04, f * hgt, 0))
		rad.append(r * (1.06 - f * 0.12))
		cols.append(gd.lerp(g, minf(f * 2.0, 1.0)))
	_sweep(st, pts, rad, 16, cols, 8, 0.08)
	for k in arms:
		var side := 1.0 if k == 0 else -1.0
		var ang := rng.randf_range(-0.5, 0.5) + (0.0 if side > 0 else PI)
		var dir := Vector3(cos(ang), 0, sin(ang))
		var y0 := hgt * rng.randf_range(0.35, 0.55)
		var out := rng.randf_range(0.35, 0.5)
		var up := rng.randf_range(0.6, 1.1)
		var base := Vector3(0, y0, 0) + dir * r * 0.6
		var ap := [base, base + dir * out * 0.6 + Vector3(0, 0.05, 0), base + dir * out + Vector3(0, 0.25, 0),
			base + dir * out + Vector3(0, 0.25 + up * 0.5, 0), base + dir * out + Vector3(0, 0.25 + up, 0)]
		var ar := [r * 0.62, r * 0.6, r * 0.6, r * 0.6, r * 0.55]
		var ac := [gd, g, g, g, g]
		_sweep(st, ap, ar, 14, ac, 7, 0.09)
	return _commit(st)


## Roccia irregolare a strati (arenaria): icosaedro suddiviso, schiacciato, gradini d'erosione,
## bande di colore orizzontali e base più scura.
static func rock(rng: RandomNumberGenerator, base_col: Color) -> ArrayMesh:
	var t := (1.0 + sqrt(5.0)) / 2.0
	var v := [Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0), Vector3(0, -1, t), Vector3(0, 1, t),
		Vector3(0, -1, -t), Vector3(0, 1, -t), Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]
	var f := [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8],
		[3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1]]
	# due suddivisioni (320 triangoli)
	var verts: Array = []
	for p in v:
		verts.append((p as Vector3).normalized())
	var faces: Array = f
	for pass_i in 2:
		var mid := {}
		var nf := []
		for tri in faces:
			var m := []
			for e in [[tri[0], tri[1]], [tri[1], tri[2]], [tri[2], tri[0]]]:
				var key := "%d_%d" % [mini(e[0], e[1]), maxi(e[0], e[1])]
				if not mid.has(key):
					verts.append(((verts[e[0]] as Vector3) + (verts[e[1]] as Vector3)).normalized())
					mid[key] = verts.size() - 1
				m.append(mid[key])
			nf.append([tri[0], m[0], m[2]])
			nf.append([tri[1], m[1], m[0]])
			nf.append([tri[2], m[2], m[1]])
			nf.append([m[0], m[1], m[2]])
		faces = nf
	var sx := rng.randf_range(1.0, 1.6)
	var sz := rng.randf_range(0.8, 1.3)
	var steps := rng.randf_range(6.0, 9.0)
	var pos := []
	for p in verts:
		var q: Vector3 = p
		var n := 1.0 + (sin(q.x * 3.1 + rng.randf()) * 0.12 + sin(q.z * 4.3) * 0.1 + rng.randf_range(-0.08, 0.08))
		q *= n
		q = Vector3(q.x * sx, q.y * 0.55, q.z * sz)
		# gradini d'erosione: l'altezza si appiattisce a strati
		var yy := (q.y + 0.6) * steps
		q.y = (floorf(yy) + smoothstep(0.65, 1.0, yy - floorf(yy))) / steps - 0.6
		q.y = maxf(q.y, -0.15)
		pos.append(q)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for fc in faces:
		var a: Vector3 = pos[fc[0]]
		var b: Vector3 = pos[fc[2]]
		var c3: Vector3 = pos[fc[1]]
		# sfaccettata: normale della faccia, spigoli vivi come la pietra spaccata
		var nrm := (b - a).cross(c3 - a).normalized()
		if nrm.dot((a + b + c3) / 3.0 - Vector3(0, 0.05, 0)) < 0.0:
			nrm = -nrm
		for q in [a, b, c3]:
			var band := 0.8 + 0.2 * sin(q.y * 30.0 + 1.3) + 0.08 * sin(q.y * 83.0)
			var low := clampf((q.y + 0.15) * 2.5, 0.55, 1.0)
			var c := base_col * band * low
			c.a = 1.0
			st.set_normal(nrm)
			st.set_color(c)
			st.add_vertex(q)
	return st.commit()


# ---------------------------------------------------------------- spiaggia: palme

## Palma: tronco incurvato ad anelli, nove fronde arcuate con le foglioline a pettine, noci di cocco.
static func palm(rng: RandomNumberGenerator) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hgt := rng.randf_range(3.2, 4.2)
	var lean := rng.randf_range(0.3, 0.9)
	var bark := Color(0.45, 0.37, 0.27)
	var pts := []
	var rad := []
	var cols := []
	var n := 14
	for i in n + 1:
		var f := float(i) / n
		pts.append(Vector3(lean * f * f, f * hgt, 0))
		var ringed := 1.0 if i % 2 == 0 else 0.9
		rad.append(lerpf(0.17, 0.1, f) * ringed)
		cols.append(bark * (0.75 if i % 2 == 1 else 1.0) * lerpf(0.8, 1.05, f))
	_sweep(st, pts, rad, 7, cols, 0, 0.0, false)
	var top: Vector3 = pts[n]
	# noci di cocco
	for k in 3:
		var a := TAU * k / 3.0
		var c := top + Vector3(cos(a) * 0.1, -0.1, sin(a) * 0.1)
		var cc := Color(0.35, 0.25, 0.12)
		for s in [[Vector3(0.06, 0, 0), Vector3(0, 0, 0.06)], [Vector3(0, 0, 0.06), Vector3(-0.06, 0, 0)], [Vector3(-0.06, 0, 0), Vector3(0, 0, -0.06)], [Vector3(0, 0, -0.06), Vector3(0.06, 0, 0)]]:
			_tri(st, c + s[0], c + s[1], c + Vector3(0, 0.06, 0), cc, cc, cc)
			_tri(st, c + s[1], c + s[0], c + Vector3(0, -0.06, 0), cc * 0.7, cc * 0.7, cc * 0.7)
	# fronde
	var fronds := 9
	for k in fronds:
		var a := TAU * k / fronds + rng.randf_range(-0.2, 0.2)
		var dir := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-dir.z, 0, dir.x)
		var length := rng.randf_range(1.5, 2.0)
		var lift := rng.randf_range(0.25, 0.55)
		var segs := 7
		var prev_c := top
		var base_g := Color(0.34, 0.44, 0.17)
		var tip_g := Color(0.22, 0.32, 0.11)
		for j in range(1, segs + 1):
			var f := float(j) / segs
			var c := top + dir * length * f + Vector3(0, lift * sin(f * PI * 0.8) - f * f * 0.9, 0)
			var col := base_g.lerp(tip_g, f)
			# rachide sottile
			var rw := 0.025 * (1.0 - f * 0.7)
			_quad(st, prev_c - side * rw, c - side * rw * 0.7, c + side * rw * 0.7, prev_c + side * rw, Color(0.42, 0.4, 0.22))
			# foglioline a pettine, piegate verso il basso, due per lato per segmento
			if f > 0.1:
				var w := 0.42 * sin(f * PI * 0.85 + 0.2)
				for h in 2:
					var base := prev_c.lerp(c, 0.25 + h * 0.5)
					var along := (c - prev_c).normalized()
					for sd in [-1.0, 1.0]:
						var tip: Vector3 = base + side * sd * w + along * w * 0.55 + Vector3(0, -w * 0.55, 0)
						var half := along * 0.045
						var mid: Vector3 = base + side * sd * w * 0.5 + along * w * 0.3 + Vector3(0, -w * 0.18, 0)
						var lc: Color = col * (1.08 if sd > 0 else 0.9)
						_tri(st, base - half, mid - half * 0.6, base + half, lc, lc, lc)
						_tri(st, base + half, mid - half * 0.6, mid + half * 0.6, lc, lc, lc * 0.95)
						_tri(st, mid - half * 0.6, tip, mid + half * 0.6, lc, lc * 0.9, lc * 0.95)
			prev_c = c
	return _commit(st)
