extends SceneTree
## Simula ogni tragitto del garage e controlla che la macchina non urti attrezzi, muri o altre macchine,
## e che arrivi dritta. Uso: godot --headless -s res://tools/check_garage.gd
const GP = preload("res://scripts/garage_props.gd")
const HW := 0.6     # mezza larghezza con i rullini
const HL := 0.88    # mezza lunghezza (telaio T3 con i rullini)

var pts: Array = []   # [punto, nome]


func _init() -> void:
	_go.call_deferred()


func _go() -> void:
	var w := Node3D.new()
	root.add_child(w)
	# officina rovinata (scatoloni e gomme vecchie) e, sopra, tutti gli arredi e il cantiere
	GP.build(w)
	var full := Node3D.new()
	root.add_child(full)
	var GD = load("res://scripts/garage_data.gd")
	var decor := []
	for d in GD.DECOR:
		decor.append(d["id"])
	GP.build(full, {"decor": decor, "work": "struttura", "lv": {"ponte": 5}, "paint_open": false})
	_collect(w, w)
	_collect(full, full)
	var bad := 0
	bad += _check("ingresso", GP.route_enter(), [0, 1, 2])
	for s in [["vernice", GP.PAINT], ["gommista", GP.TIRES]]:
		bad += _check("ponte -> " + s[0], GP.route_station(s[1]), [0, 1, 2])
		bad += _check(s[0] + " -> ponte", GP.back(GP.route_station(s[1])), [0, 1, 2])
	var all := range(GP.BAYS.size())
	for i in all:
		var others := all.filter(func(k): return k != i)
		bad += _check("ponte -> posto %d" % (i + 1), GP.route_bay(i), others)
		bad += _check("posto %d -> ponte" % (i + 1), GP.back(GP.route_bay(i)), others)
	print("Risultato garage: %d problemi" % bad)
	quit()


## Punti lungo i triangoli di tutto ciò che sta fra 2 e 40 cm (in scala) da terra: sopra si passa, sotto anche.
func _collect(n: Node, w: Node3D) -> void:
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh is PlaneMesh:
			continue
		var nm := ""
		var p: Node = m
		var xf := Transform3D()
		while p != w:
			xf = (p as Node3D).transform * xf
			nm = p.name
			p = p.get_parent()
		if nm == "door_slats" or nm == "barrier_paint":
			continue      # la serranda è alzata quando si passa
		var f := m.mesh.get_faces()
		for i in range(0, f.size(), 3):
			for e in 3:
				var a := xf * f[i + e]
				var b := xf * f[i + (e + 1) % 3]
				var k := maxi(1, ceili(a.distance_to(b) / 0.05))
				for j in k:
					var q := a.lerp(b, float(j) / k)
					if q.y > 0.06 and q.y < 0.36:
						pts.append([Vector2(q.x, q.z), nm])


func _check(title: String, route: Array, parked: Array) -> int:
	var hits := {}
	var last := Vector3.ZERO
	var jump := 0.0
	var prev := Vector3.ZERO
	for sg in route:
		var c := GP.curve_of(sg)
		var l := c.get_baked_length()
		var n := ceili(l / 0.06)
		for i in n + 1:
			var ps := GP.pose(c, l * i / n, sg["rev"])
			var pos := Vector2(ps[0].x, ps[0].z)
			var f := Vector2(ps[1].x, ps[1].z)
			var r := Vector2(-f.y, f.x)
			if prev != Vector3.ZERO:
				jump = maxf(jump, rad_to_deg(prev.angle_to(ps[1])))
			prev = ps[1]
			last = ps[1]
			for q in pts:
				var d: Vector2 = (q[0] as Vector2) - pos
				if absf(d.dot(f)) < HL and absf(d.dot(r)) < HW:
					hits[q[1]] = true
			for b in parked:
				var bp := Vector2(GP.BAYS[b].x, GP.BAYS[b].z)
				for sx in [-1.0, -0.5, 0.0, 0.5, 1.0]:
					for sz in [-1.0, -0.5, 0.0, 0.5, 1.0]:
						var d: Vector2 = bp + Vector2(sx * HW, sz * HL) - pos
						if absf(d.dot(f)) < HL and absf(d.dot(r)) < HW:
							hits["macchina %d" % (b + 1)] = true
	var skew := rad_to_deg(last.angle_to(Vector3.FORWARD))
	var ok := hits.is_empty() and skew < 1.0 and jump < 12.0
	print("%s %-20s storta %.1f gradi, scatto max %.1f, urti: %s" % ["OK  " if ok else "NO  ", title, skew, jump, hits.keys()])
	return 0 if ok else 1
