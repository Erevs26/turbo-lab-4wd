extends Node2D
## Pista a tre corsie: geometria, zone speciali (salto, cambio corsia, salita) e disegno.

enum Zone { NONE, JUMP, CHANGER, UP, DOWN }

const STEP := 6.0
const LANE_OFFSETS := [-38.0, 0.0, 38.0]
const LANE_W := 38.0
const STRAIGHT_R := 100000.0

# Tracciato: "S" rettilineo (lunghezza), "R"/"L" curva a destra/sinistra (gradi, raggio).
# Le zone sono [tipo, inizio relativo al tratto, lunghezza].
const SEGMENTS := [
	["S", 1000.0, [[Zone.JUMP, 560.0, 120.0]]],
	["R", 90.0, 220.0],
	["S", 500.0, [[Zone.CHANGER, 140.0, 200.0]]],
	["R", 90.0, 220.0],
	["S", 200.0],
	["R", 90.0, 140.0],
	["L", 180.0, 140.0],
	["R", 90.0, 140.0],
	["S", 239.8],
	["R", 90.0, 220.0],
	["S", 500.0, [[Zone.UP, 30.0, 220.0], [Zone.DOWN, 260.0, 210.0]]],
	["R", 90.0, 220.0],
]

var center := PackedVector2Array()
var normals := PackedVector2Array()
var lanes: Array = []        # PackedVector2Array per corsia
var lane_seg: Array = []     # PackedFloat32Array: distanza dal punto i al successivo
var lane_radius: Array = []  # PackedFloat32Array: raggio di curvatura nel punto i
var curv_sign := PackedFloat32Array()  # >0 curva a destra
var zones := PackedByteArray()
var n := 0
var length := 0.0

var lane_colors: Array[Color] = [Color("44566c"), Color("3d4e63"), Color("44566c")]


var segments: Array = SEGMENTS
var track_name := "Prato Verde"
var closure_info := ""


## Costruisce la pista; def è una voce di tracks.gd (vuoto = pista classica).
func build(def: Dictionary = {}) -> void:
	if def.has("segments"):
		segments = def["segments"].duplicate(true)
		track_name = def.get("name", "")
	_close_loop()
	var tr := _trace(segments)
	var raw: PackedVector2Array = tr["raw"]
	var zone_iv: Array = tr["zones"]
	raw.remove_at(raw.size() - 1)  # l'ultimo punto coincide con il primo
	_resample(raw)
	_finish(zone_iv)


## Percorre i tratti e restituisce i punti, le zone, il punto d'arrivo e le direzioni dei tratti "A".
func _trace(segs: Array) -> Dictionary:
	var raw := PackedVector2Array()
	var zone_iv: Array = []
	var adj: Array = []
	var pos := Vector2.ZERO
	var h := 0.0
	var s := 0.0
	raw.append(pos)
	for si in segs.size():
		var seg: Array = segs[si]
		if seg[0] == "S" or seg[0] == "A":
			var ls: float = seg[1]
			if seg.size() > 2:
				for z in seg[2]:
					var z0: float = z[1]
					var zl: float = z[2]
					zone_iv.append([z[0], s + z0, s + z0 + zl])
			var steps := maxi(ceili(ls / 20.0), 1)
			var dir := Vector2.from_angle(h)
			if seg[0] == "A":
				adj.append([si, dir])
			for i in steps:
				pos += dir * (ls / steps)
				raw.append(pos)
			s += ls
		else:
			var sgn := 1.0 if seg[0] == "R" else -1.0
			var deg: float = seg[1]
			var r: float = seg[2]
			var steps := ceili(deg / 3.0)
			var da := deg_to_rad(deg) / steps
			for i in steps:
				pos += Vector2.from_angle(h + sgn * da * 0.5) * (r * da)
				h += sgn * da
				raw.append(pos)
			s += r * deg_to_rad(deg)
	return {"raw": raw, "zones": zone_iv, "end": pos, "adj": adj}


## Allunga o accorcia due tratti "A" non paralleli perché il giro si chiuda esattamente.
func _close_loop() -> void:
	var tr := _trace(segments)
	var err: Vector2 = tr["end"]
	var adj: Array = tr["adj"]
	if err.length() < 0.01 or adj.size() < 2:
		closure_info = "chiusura %.1f px" % err.length()
		return
	var best := [-1, -1]
	var best_c := 0.0
	for a in adj.size():
		for b in range(a + 1, adj.size()):
			var c := absf((adj[a][1] as Vector2).cross(adj[b][1]))
			if c > best_c:
				best_c = c
				best = [a, b]
	if best_c < 0.2:
		return
	var d1: Vector2 = adj[best[0]][1]
	var d2: Vector2 = adj[best[1]][1]
	# x*d1 + y*d2 = -err
	var det := d1.cross(d2)
	var x := (-err).cross(d2) / det
	var y := d1.cross(-err) / det
	var s1: int = adj[best[0]][0]
	var s2: int = adj[best[1]][0]
	segments[s1][1] = float(segments[s1][1]) + x
	segments[s2][1] = float(segments[s2][1]) + y
	closure_info = "tratto %d %+.0f px, tratto %d %+.0f px" % [s1, x, s2, y]
	if segments[s1][1] < 40.0 or segments[s2][1] < 40.0:
		push_warning("Pista %s: tratto troppo corto dopo la chiusura (%s)" % [track_name, closure_info])


func _finish(zone_iv: Array) -> void:

	normals.resize(n)
	curv_sign.resize(n)
	zones.resize(n)
	for k in n:
		var t := (center[(k + 1) % n] - center[(k - 1 + n) % n]).normalized()
		normals[k] = Vector2(-t.y, t.x)
		var a := center[(k - 3 + n) % n]
		var b := center[k]
		var c := center[(k + 3) % n]
		curv_sign[k] = signf((b - a).cross(c - b))
		var sk := k * length / n
		zones[k] = Zone.NONE
		for iv in zone_iv:
			if sk >= iv[1] and sk < iv[2]:
				zones[k] = iv[0]

	for off in LANE_OFFSETS:
		var pts := PackedVector2Array()
		pts.resize(n)
		for k in n:
			pts[k] = center[k] + normals[k] * off
		var segs := PackedFloat32Array()
		segs.resize(n)
		for k in n:
			segs[k] = pts[k].distance_to(pts[(k + 1) % n])
		var rad := PackedFloat32Array()
		rad.resize(n)
		for k in n:
			rad[k] = _circum_r(pts[(k - 4 + n) % n], pts[k], pts[(k + 4) % n])
		# prudente: prendi il raggio minimo nei dintorni
		var rad2 := PackedFloat32Array()
		rad2.resize(n)
		for k in n:
			var m := rad[k]
			for d in range(-2, 3):
				m = minf(m, rad[(k + d + n) % n])
			rad2[k] = m
		lanes.append(pts)
		lane_seg.append(segs)
		lane_radius.append(rad2)
	queue_redraw()


func _resample(raw: PackedVector2Array) -> void:
	var pts := raw.duplicate()
	pts.append(raw[0])
	var total := 0.0
	for i in pts.size() - 1:
		total += pts[i].distance_to(pts[i + 1])
	n = roundi(total / STEP)
	var step := total / n
	center.resize(n)
	var si := 0
	var s0 := 0.0
	var sl := pts[0].distance_to(pts[1])
	for k in n:
		var d := k * step
		while d > s0 + sl and si < pts.size() - 2:
			s0 += sl
			si += 1
			sl = pts[si].distance_to(pts[si + 1])
		center[k] = pts[si].lerp(pts[si + 1], clampf((d - s0) / maxf(sl, 0.0001), 0.0, 1.0))
	length = total


func _circum_r(a: Vector2, b: Vector2, c: Vector2) -> float:
	var cr := absf((b - a).cross(c - a))
	if cr < 0.5:
		return STRAIGHT_R
	return minf(a.distance_to(b) * b.distance_to(c) * c.distance_to(a) / (2.0 * cr), STRAIGHT_R)


# ---------------------------------------------------------------- interrogazioni

func lane_offset(lane_f: float) -> float:
	var i0 := clampi(floori(lane_f), 0, 2)
	var i1 := clampi(i0 + 1, 0, 2)
	var off0: float = LANE_OFFSETS[i0]
	var off1: float = LANE_OFFSETS[i1]
	return lerpf(off0, off1, lane_f - i0)


func pos_at(lane_f: float, idx: float) -> Vector2:
	var i := floori(idx) % n
	var j := (i + 1) % n
	var t := idx - floorf(idx)
	var c := center[i].lerp(center[j], t)
	var nr := normals[i].lerp(normals[j], t).normalized()
	return c + nr * lane_offset(lane_f)


func angle_at(idx: float) -> float:
	var i := floori(idx) % n
	return (center[(i + 2) % n] - center[(i - 1 + n) % n]).angle()


func seg_len(lane_f: float, i: int) -> float:
	var l0: PackedFloat32Array = lane_seg[clampi(floori(lane_f), 0, 2)]
	var l1: PackedFloat32Array = lane_seg[clampi(ceili(lane_f), 0, 2)]
	return lerpf(l0[i % n], l1[i % n], lane_f - floorf(lane_f))


func radius_at(lane_f: float, i: int) -> float:
	var r: PackedFloat32Array = lane_radius[clampi(roundi(lane_f), 0, 2)]
	return r[i % n]


func zone_at(i: int) -> int:
	return zones[i % n]


## Indice del primo campione di una zona dopo i (entro max_k campioni), oppure -1.
func next_zone(i: int, zone: int, max_k: int) -> int:
	for k in max_k:
		if zones[(i + k) % n] == zone:
			return k
	return -1


# ---------------------------------------------------------------- disegno

func _closed(p: PackedVector2Array) -> PackedVector2Array:
	var c := p.duplicate()
	c.append(p[0])
	return c


func _offset_line(off: float, from_k: int, to_k: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	var k := from_k
	while true:
		out.append(center[k % n] + normals[k % n] * off)
		if k % n == to_k % n:
			break
		k += 1
	return out


func _zone_runs(zone: int) -> Array:
	var runs := []
	var k := 0
	while k < n:
		if zones[k] == zone:
			var s := k
			while k < n and zones[k] == zone:
				k += 1
			runs.append([s, k - 1])
		else:
			k += 1
	return runs


func _draw() -> void:
	# Prato a strisce
	draw_rect(Rect2(-1400, -1200, 4200, 3400), Color("3f8f46"))
	for i in 30:
		draw_rect(Rect2(-1400, -1200 + i * 120, 4200, 60), Color("47994e"))
	var half := LANE_W * 1.5 + 8.0
	# Bordo e pareti bianche
	draw_polyline(_closed(_offset_line(0, 0, n - 1)), Color("2b2b2b"), half * 2 + 16, false)
	draw_polyline(_closed(_offset_line(0, 0, n - 1)), Color("eeeae0"), half * 2, false)
	# Corsie
	for L in 3:
		draw_polyline(_closed(lanes[L]), lane_colors[L], LANE_W - 7, false)
	# Cambio corsia: niente pareti interne
	for run in _zone_runs(Zone.CHANGER):
		draw_polyline(_offset_line(0, run[0], run[1]), Color("44566c"), LANE_W * 3 - 6, false)
		var k: int = run[0]
		while k < run[1]:
			var a := center[k] + normals[k] * (-LANE_W * 1.5)
			var b := center[k] + normals[k] * (LANE_W * 1.5)
			draw_line(a, b, Color("ff8a1f", 0.55), 4.0)
			k += 6
	# Salto: rampa gialla e vuoto scuro
	for run in _zone_runs(Zone.JUMP):
		draw_polyline(_offset_line(0, run[0], run[1]), Color("1a1a1a"), half * 2, false)
		for side in [0, 1]:
			var kk: int = run[0] - 4 if side == 0 else run[1]
			for j in 4:
				var col := Color("ffd23f") if j % 2 == 0 else Color("222222")
				draw_polyline(_offset_line(0, kk + j, kk + j + 1), col, half * 2, false)
	# Salita e discesa: frecce
	for zinfo in [[Zone.UP, Color(1, 1, 1, 0.45)], [Zone.DOWN, Color(1, 0.85, 0.3, 0.45)]]:
		for run in _zone_runs(zinfo[0]):
			var k: int = run[0] + 3
			while k < run[1] - 3:
				var dir := (center[(k + 1) % n] - center[k]).normalized()
				var nr := normals[k]
				var tip := center[k] + dir * 14
				for off in [-LANE_W, 0.0, LANE_W]:
					var o: Vector2 = nr * off
					draw_polyline(PackedVector2Array([o + center[k] - dir * 4 + nr * 10, o + tip, o + center[k] - dir * 4 - nr * 10]), zinfo[1], 4.0)
				k += 7
	# Linea del traguardo a scacchi
	for row in 2:
		for col in 8:
			var k := row * 2
			var w := half * 2 / 8.0
			var off := -half + col * w
			var p1 := center[k] + normals[k] * off
			var p2 := center[k] + normals[k] * (off + w)
			var p3 := center[k + 2] + normals[k + 2] * (off + w)
			var p4 := center[k + 2] + normals[k + 2] * off
			var colr := Color.WHITE if (row + col) % 2 == 0 else Color.BLACK
			draw_colored_polygon(PackedVector2Array([p1, p2, p3, p4]), colr)
