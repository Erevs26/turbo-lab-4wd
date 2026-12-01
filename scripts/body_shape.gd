extends RefCounted
## Carrozzerie in stile mini 4WD: un guscio unico che copre tutto il telaio,
## con parafanghi e passaruota sopra le ruote e gobbe dove sotto c'è un pezzo alto.
##
## Parametri di una carrozzeria (catalogo):
##   plan:  [[z_norm, mezza_larghezza], ...]       pianta vista dall'alto
##   crown: [[z_norm, altezza_centro, altezza_fianco], ...]
##   exp:   forma della sezione (2 = tonda, 8 = squadrata), 1.5 = a cresta
##   canopy: [z_norm, mezza_lunghezza, mezza_larghezza, altezza]  abitacolo
##   decals: [[u0, u1, z0, z1, "colore", speculare], ...]  u = frazione della larghezza
##   fins: pinne posteriori
## ctx (dalla build): half, bottom, wheels [[x, z, y_centro, raggio_arco, mezza_larghezza]],
##   boxes [[x0, x1, z0, z1, y_top]] ingombri dei pezzi.

const MK = preload("res://scripts/mesh_kit.gd")
const Look = preload("res://scripts/look.gd")

const NX := 40
const NZ := 72


static func default_ctx(length: float) -> Dictionary:
	var half := length * 0.5 * 0.98
	var zw := 0.41 * length / 1.5
	var wheels := []
	for x in [-0.45, 0.45]:
		for z in [-zw, zw]:
			wheels.append([x, z, 0.035, 0.15, 0.115])
	return {"half": half, "bottom": -0.04, "wheels": wheels, "boxes": []}


static func _tab(t: Array, zn: float, col: int) -> float:
	if zn <= float(t[0][0]):
		return float(t[0][col])
	for k in t.size() - 1:
		var a: Array = t[k]
		var b: Array = t[k + 1]
		if zn <= float(b[0]):
			var f := (zn - float(a[0])) / maxf(float(b[0]) - float(a[0]), 0.0001)
			f = f * f * (3.0 - 2.0 * f)
			return lerpf(float(a[col]), float(b[col]), f)
	return float(t[t.size() - 1][col])


## Mezza larghezza della scocca a una certa z: almeno quanto serve a coprire ruote e pezzi.
static func width(p: Dictionary, ctx: Dictionary, z: float) -> float:
	var w := _tab(p["plan"], z / float(ctx["half"]), 1)
	for wh in ctx["wheels"]:
		var over := maxf(0.0, absf(z - float(wh[1])) - float(wh[3]) * 0.6)
		w = maxf(w, absf(float(wh[0])) + float(wh[4]) + 0.012 - 5.0 * over * over)
	for b in ctx["boxes"]:
		var dz := maxf(0.0, maxf(float(b[2]) - z, z - float(b[3])))
		w = maxf(w, maxf(absf(float(b[0])), absf(float(b[1]))) + 0.03 - 5.0 * dz * dz)
	return w


## Altezza richiesta per coprire ruote (e pezzi, se comps) nel punto x, z.
static func _req(ctx: Dictionary, x: float, z: float, comps: bool) -> float:
	var r := -1.0
	for wh in ctx["wheels"]:
		var dz := absf(z - float(wh[1]))
		var R: float = wh[3]
		var dx := maxf(0.0, absf(x - float(wh[0])) - float(wh[4]))
		var y: float
		if dz < R:
			y = float(wh[2]) + sqrt(R * R - dz * dz) + 0.022
		else:
			y = float(wh[2]) + 0.022 - 4.0 * (dz - R) * (dz - R)
		r = maxf(r, y - 4.0 * dx * dx)
	if comps:
		for b in ctx["boxes"]:
			var dx := maxf(0.0, maxf(float(b[0]) - x, x - float(b[1])))
			var dz := maxf(0.0, maxf(float(b[2]) - z, z - float(b[3])))
			r = maxf(r, float(b[4]) + 0.018 - 2.2 * (dx * dx + dz * dz))
	return r


static func _smax(a: float, b: float, k: float) -> float:
	var h := clampf(0.5 + 0.5 * (a - b) / k, 0.0, 1.0)
	return lerpf(b, a, h) + k * h * (1.0 - h) * 0.5


## Altezza del guscio (sopra il piano del telaio) nel punto u (−1..1 sulla larghezza), z.
static func height_u(p: Dictionary, ctx: Dictionary, u: float, z: float, w: float, comps := true) -> float:
	var zn := z / float(ctx["half"])
	var c := _tab(p["crown"], zn, 1)
	var s := _tab(p["crown"], zn, 2)
	var base := s + (c - s) * (1.0 - pow(absf(u), float(p.get("exp", 3.0))))
	return _smax(base, _req(ctx, u * w, z, comps), 0.05)


static func height(p: Dictionary, ctx: Dictionary, x: float, z: float, comps := true) -> float:
	var w := width(p, ctx, z)
	return height_u(p, ctx, clampf(x / w, -1.0, 1.0), z, w, comps)


## Bordo inferiore della fiancata: si alza ad arco sopra le ruote (passaruota).
static func _skirt_bottom(ctx: Dictionary, side: float, z: float) -> float:
	var y: float = ctx["bottom"]
	for wh in ctx["wheels"]:
		if signf(float(wh[0])) != side:
			continue
		var dz := absf(z - float(wh[1]))
		var R: float = wh[3]
		if dz < R:
			y = maxf(y, float(wh[2]) + sqrt(R * R - dz * dz))
	return y


## Sezione frontale massima (per la resistenza all'aria).
static func frontal_area(p: Dictionary, ctx: Dictionary, comps: bool) -> float:
	var half: float = ctx["half"]
	var best := 0.0
	for i in 25:
		var z := lerpf(-half, half, i / 24.0)
		var w := width(p, ctx, z)
		var a := 0.0
		for j in 20:
			var u := -1.0 + (j + 0.5) / 10.0
			a += (height_u(p, ctx, u, z, w, comps) - float(ctx["bottom"])) * (w / 10.0)
		best = maxf(best, a)
	return best


# ---------------------------------------------------------------- mesh

static func build(n: Node3D, p: Dictionary, ctx: Dictionary, col: Color, alpha := 1.0, finish := "lucido") -> void:
	var half: float = ctx["half"]
	var grid := []
	for i in NZ + 1:
		var z := lerpf(-half, half, float(i) / NZ)
		var w := width(p, ctx, z)
		var row := []
		for j in NX + 1:
			# più punti vicino ai fianchi, dove la sezione curva di più
			var s := -1.0 + 2.0 * float(j) / NX
			var u := signf(s) * (1.0 - pow(1.0 - absf(s), 1.4))
			row.append(Vector3(u * w, height_u(p, ctx, u, z, w), z))
		grid.append(row)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var side_col := col.darkened(0.12)
	# guscio superiore
	for i in NZ:
		for j in NX:
			var a: Vector3 = grid[i][j]
			var b: Vector3 = grid[i + 1][j]
			var c: Vector3 = grid[i + 1][j + 1]
			var d: Vector3 = grid[i][j + 1]
			_quad(st, a, b, c, d, _nrm(grid, i, j), _nrm(grid, i + 1, j), _nrm(grid, i + 1, j + 1), _nrm(grid, i, j + 1), col)
	# fiancate con i passaruota
	for jj in [0, NX]:
		var side := -1.0 if jj == 0 else 1.0
		for i in NZ:
			var a: Vector3 = grid[i][jj]
			var b: Vector3 = grid[i + 1][jj]
			var ab := Vector3(a.x, _skirt_bottom(ctx, side, a.z), a.z)
			var bb := Vector3(b.x, _skirt_bottom(ctx, side, b.z), b.z)
			var tg := Vector3(b.x - a.x, 0, b.z - a.z).normalized()
			var nn := Vector3(tg.z, 0, -tg.x)
			if nn.x * side < 0.0:
				nn = -nn
			if side > 0.0:
				_quad(st, a, b, bb, ab, nn, nn, nn, nn, side_col)
			else:
				_quad(st, b, a, ab, bb, nn, nn, nn, nn, side_col)
	# muso e coda
	for ii in [0, NZ]:
		var nz := Vector3(0, 0, -1) if ii == 0 else Vector3(0, 0, 1)
		var y0: float = ctx["bottom"]
		for j in NX:
			var a: Vector3 = grid[ii][j]
			var b: Vector3 = grid[ii][j + 1]
			if ii == 0:
				_quad(st, a, b, Vector3(b.x, y0, b.z), Vector3(a.x, y0, a.z), nz, nz, nz, nz, side_col)
			else:
				_quad(st, b, a, Vector3(a.x, y0, a.z), Vector3(b.x, y0, b.z), nz, nz, nz, nz, side_col)
	var shell := MK.mesh(n, st.commit(), Vector3.ZERO, Look.paint_material(finish, alpha))
	shell.name = "shell"
	# solo la scocca riceve gli adesivi della livrea
	shell.layers = 1 | (1 << (Look.BODY_LAYER - 1))
	if alpha < 1.0:
		return
	# abitacolo
	var cp: Array = p.get("canopy", [])
	if cp.size() == 4:
		var cz := float(cp[0]) * half
		var sph := SphereMesh.new()
		sph.radius = 1.0
		sph.height = 2.0
		sph.is_hemisphere = true
		sph.radial_segments = 32
		sph.rings = 12
		var mi := MK.mesh(n, sph, Vector3(0, height(p, ctx, 0.0, cz) - 0.012, cz), _glass())
		mi.scale = Vector3(float(cp[2]), float(cp[3]), float(cp[1]) * half)
	# decorazioni: strisce, prese d'aria, fari
	for d in p.get("decals", []):
		_decal(n, p, ctx, float(d[0]), float(d[1]), float(d[2]), float(d[3]), Color(d[4]))
		if d.size() > 5 and d[5]:
			_decal(n, p, ctx, -float(d[1]), -float(d[0]), float(d[2]), float(d[3]), Color(d[4]))
	# pinne posteriori
	if p.get("fins", false):
		var zt := half * 0.78
		var wt := width(p, ctx, zt)
		for sx in [-1.0, 1.0]:
			var x: float = sx * wt * 0.82
			var y: float = height(p, ctx, x, zt)
			MK.box(n, Vector3(0.018, 0.09, 0.2), Vector3(x, y + 0.04, zt), col.darkened(0.35), 0.0, Vector3(-12, 0, 0))


static func _decal(n: Node3D, p: Dictionary, ctx: Dictionary, u0: float, u1: float, zn0: float, zn1: float, c: Color) -> void:
	var half: float = ctx["half"]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var nu := 6
	var nz := maxi(4, int(absf(zn1 - zn0) * 30.0))
	var pts := []
	for i in nz + 1:
		var z := lerpf(zn0, zn1, float(i) / nz) * half
		var w := width(p, ctx, z)
		var row := []
		for j in nu + 1:
			var u := lerpf(u0, u1, float(j) / nu)
			row.append(Vector3(u * w, height_u(p, ctx, u, z, w) + 0.004, z))
		pts.append(row)
	for i in nz:
		for j in nu:
			_quad(st, pts[i][j], pts[i + 1][j], pts[i + 1][j + 1], pts[i][j + 1], Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP, c)
	st.generate_normals()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 0.85
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	MK.mesh(n, st.commit(), Vector3.ZERO, m)


static func _nrm(grid: Array, i: int, j: int) -> Vector3:
	var i0 := maxi(i - 1, 0)
	var i1 := mini(i + 1, grid.size() - 1)
	var j0 := maxi(j - 1, 0)
	var j1 := mini(j + 1, grid[0].size() - 1)
	var dx: Vector3 = grid[i][j1] - grid[i][j0]
	var dz: Vector3 = grid[i1][j] - grid[i0][j]
	var nn := dz.cross(dx).normalized()
	if nn.y < 0.0:
		nn = -nn
	return nn


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, na: Vector3, nb: Vector3, nc: Vector3, nd: Vector3, col: Color) -> void:
	# Godot considera "davanti" le facce in senso orario
	for v in [[a, na], [c, nc], [b, nb], [a, na], [d, nd], [c, nc]]:
		st.set_color(col)
		st.set_normal(v[1])
		st.add_vertex(v[0])


static var _glass_mat: StandardMaterial3D

static func _glass() -> StandardMaterial3D:
	if _glass_mat == null:
		_glass_mat = StandardMaterial3D.new()
		_glass_mat.albedo_color = Color(0.07, 0.11, 0.17)
		_glass_mat.metallic = 0.55
		_glass_mat.roughness = 0.03
		_glass_mat.clearcoat_enabled = true
		_glass_mat.clearcoat = 1.0
		_glass_mat.clearcoat_roughness = 0.0
		_glass_mat.rim_enabled = true
		_glass_mat.rim = 0.3
	return _glass_mat
