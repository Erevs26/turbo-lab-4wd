extends RefCounted
## Generatori di mesh: superfici lisce (carrozzerie), piastre sagomate (telai), profili alari.

static var _mats := {}


static func mat(col: Color, metal := 0.0, rough := 0.55, alpha := 1.0) -> StandardMaterial3D:
	var key := "%s_%.2f_%.2f_%.2f" % [col.to_html(), metal, rough, alpha]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(col, alpha)
	m.metallic = metal
	# i metalli veri riflettono: più lucidi se non è stato chiesto altro
	m.roughness = 0.28 if metal > 0.6 and is_equal_approx(rough, 0.55) else rough
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mats[key] = m
	return m


static func _sp(v: float, e: float) -> float:
	return signf(v) * pow(absf(v), 2.0 / e)


## Superficie liscia tra sezioni superellittiche.
## stations: [[z_norm, mezza_larghezza, y_sopra, y_sotto, esponente], ...], z reale = z_norm * half_len
static func loft(stations: Array, half_len: float, ring_seg := 28, samples := 36) -> ArrayMesh:
	var z0: float = stations[0][0]
	var z1: float = stations[stations.size() - 1][0]
	var rings: Array = []
	for s in samples + 1:
		var zn := lerpf(z0, z1, float(s) / samples)
		var k := 0
		while k < stations.size() - 2 and zn > float(stations[k + 1][0]):
			k += 1
		var a: Array = stations[k]
		var b: Array = stations[k + 1]
		var t := clampf((zn - float(a[0])) / maxf(float(b[0]) - float(a[0]), 0.0001), 0.0, 1.0)
		t = t * t * (3.0 - 2.0 * t)
		var hw := lerpf(a[1], b[1], t)
		var top := lerpf(a[2], b[2], t)
		var bot := lerpf(a[3], b[3], t)
		var ex := lerpf(a[4], b[4], t)
		var mid := (top + bot) * 0.5
		var hh := (top - bot) * 0.5
		var ring := PackedVector3Array()
		for i in ring_seg:
			var ang := TAU * i / ring_seg
			ring.append(Vector3(hw * _sp(cos(ang), ex), mid + hh * _sp(sin(ang), ex), zn * half_len))
		rings.append(ring)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for s in samples:
		var r0: PackedVector3Array = rings[s]
		var r1: PackedVector3Array = rings[s + 1]
		for i in ring_seg:
			var j := (i + 1) % ring_seg
			_tri(st, r0[i], r1[i], r1[j])
			_tri(st, r0[i], r1[j], r0[j])
	for end in [0, samples]:
		var r: PackedVector3Array = rings[end]
		var c := Vector3.ZERO
		for p in r:
			c += p
		c /= r.size()
		for i in ring_seg:
			var j := (i + 1) % ring_seg
			if end == 0:
				_tri(st, c, r[j], r[i])
			else:
				_tri(st, c, r[i], r[j])
	st.generate_normals()
	return st.commit()


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)


## Piastra con contorno poligonale (punti [x, z]) e spessore.
static func plate(outline: Array, y0: float, thick: float) -> ArrayMesh:
	var poly := PackedVector2Array()
	for p in outline:
		poly.append(Vector2(p[0], p[1]))
	var idx := Geometry2D.triangulate_polygon(poly)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var y1 := y0 + thick
	for i in range(0, idx.size(), 3):
		var a := poly[idx[i]]
		var b := poly[idx[i + 1]]
		var c := poly[idx[i + 2]]
		_tri(st, Vector3(a.x, y1, a.y), Vector3(c.x, y1, c.y), Vector3(b.x, y1, b.y))
		_tri(st, Vector3(a.x, y0, a.y), Vector3(b.x, y0, b.y), Vector3(c.x, y0, c.y))
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		_tri(st, Vector3(a.x, y0, a.y), Vector3(a.x, y1, a.y), Vector3(b.x, y1, b.y))
		_tri(st, Vector3(a.x, y0, a.y), Vector3(b.x, y1, b.y), Vector3(b.x, y0, b.y))
	st.generate_normals()
	return st.commit()


## Profilo alare estruso lungo x.
static func airfoil(span: float, chord: float, thick: float) -> ArrayMesh:
	var prof := PackedVector2Array()
	var n := 14
	for i in n + 1:
		var t := float(i) / n
		var z := (t - 0.35) * chord
		var yy := thick * (0.2969 * sqrt(t) - 0.126 * t - 0.3516 * t * t + 0.2843 * t * t * t - 0.1015 * t * t * t * t) * 5.0
		prof.append(Vector2(z, yy))
	for i in range(n - 1, 0, -1):
		var t := float(i) / n
		var z := (t - 0.35) * chord
		prof.append(Vector2(z, -thick * 0.25 * sin(t * PI)))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var x0 := -span * 0.5
	var x1 := span * 0.5
	for i in prof.size():
		var a := prof[i]
		var b := prof[(i + 1) % prof.size()]
		_tri(st, Vector3(x0, a.y, a.x), Vector3(x1, a.y, a.x), Vector3(x1, b.y, b.x))
		_tri(st, Vector3(x0, a.y, a.x), Vector3(x1, b.y, b.x), Vector3(x0, b.y, b.x))
	var idx := Geometry2D.triangulate_polygon(prof)
	for i in range(0, idx.size(), 3):
		for x in [x0, x1]:
			var a := prof[idx[i]]
			var b := prof[idx[i + 1]]
			var c := prof[idx[i + 2]]
			_tri(st, Vector3(x, a.y, a.x), Vector3(x, b.y, b.x), Vector3(x, c.y, c.x))
	st.generate_normals()
	return st.commit()


# ---------------------------------------------------------------- primitive pronte

static func box(parent: Node3D, size: Vector3, pos: Vector3, col: Color, metal := 0.0, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	mi.mesh = m
	mi.material_override = mat(col, metal)
	mi.position = pos
	mi.rotation_degrees = rot
	parent.add_child(mi)
	return mi


static func cyl(parent: Node3D, r: float, h: float, pos: Vector3, col: Color, rot := Vector3.ZERO, metal := 0.0, seg := 24) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := CylinderMesh.new()
	m.top_radius = r
	m.bottom_radius = r
	m.height = h
	m.radial_segments = seg
	m.rings = 1
	mi.mesh = m
	mi.material_override = mat(col, metal)
	mi.position = pos
	mi.rotation_degrees = rot
	parent.add_child(mi)
	return mi


static func mesh(parent: Node3D, am: Mesh, pos: Vector3, m: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = am
	mi.material_override = m
	mi.position = pos
	mi.rotation_degrees = rot
	parent.add_child(mi)
	return mi
