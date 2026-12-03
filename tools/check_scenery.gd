extends Node
## Controlla che nessun oggetto dello scenario (tribune, colline, alberi, bandiere...) stia sulla strada.
## Serve la grafica vera (le MultiMesh senza schermo non tengono le posizioni):
## godot --path . --resolution 320x200 res://tools/check_scenery.tscn
const Track = preload("res://scripts/track.gd")
const Tracks = preload("res://scripts/tracks.gd")
const View = preload("res://scripts/race_view3d.gd")
const S := 0.03

func _ready() -> void:
	var problems := 0
	for def in Tracks.TRACKS:
		var t := Track.new()
		t.build(def)
		var v = View.new()
		add_child(v)
		v.track = t
		v.th = Tracks.theme_of(def)
		v.bank = t.bank
		v.jump_runs = t.jump_runs
		v._environment()
		v._track_mesh()
		var n0: int = v.get_child_count()
		v._scenery()
		var pts: Array[Vector3] = []
		var ks: Array[int] = []
		for k in range(0, t.n, 2):
			pts.append(t.p3[k] * S)
			ks.append(k)
			for L in [0, 2]:
				if absf(t.split_ex[L][k]) > 1.0:
					pts.append(t.pos3_at(k, t.lane_offset(L, k)) * S)
					ks.append(k)
		var hits := {}
		for ci in range(n0, v.get_child_count()):
			var node = v.get_child(ci)
			var boxes: Array = []   # [aabb, label]
			_collect(node, boxes)
			for b in boxes:
				var ab: AABB = b[0]
				for pi in pts.size():
					var p := pts[pi]
					var cp := Vector3(clampf(p.x, ab.position.x, ab.end.x), 0, clampf(p.z, ab.position.z, ab.end.z))
					if Vector2(cp.x - p.x, cp.z - p.z).length() < 1.6 and ab.end.y > p.y + 0.05 and ab.position.y < p.y + 0.8:
						if b.size() > 2 and b[2] != null:
							var loc: Vector3 = (b[2] as Transform3D).affine_inverse() * (p + Vector3(0, 0.3, 0))
							if loc.length() > 1.0:
								continue
						var key: String = b[1]
						if not hits.has(key):
							hits[key] = []
						hits[key].append(ks[pi])
						break
		print("== ", def["id"])
		problems += hits.size()
		for key in hits:
			print("  ", key, " x", hits[key].size(), " es. ", hits[key].slice(0, 8))
		v.free()
		t.free()
	print("Scenario: %d problemi" % problems)
	get_tree().quit()


func _collect(node: Node, out: Array) -> void:
	if node is MultiMeshInstance3D:
		var mm: MultiMesh = node.multimesh
		if mm and mm.mesh:
			var a := mm.mesh.get_aabb()
			for i in mm.instance_count:
				var xf: Transform3D = node.global_transform * mm.get_instance_transform(i) if node.is_inside_tree() else node.transform * mm.get_instance_transform(i)
				var sph: bool = mm.mesh is SphereMesh
				out.append([xf * a, "multi:" + mm.mesh.get_class() + ":" + str(node.get_index()) + ("#%d o=%s s=%.1f" % [i, xf.origin, xf.basis.x.length()] if sph else ""), xf if sph else null])
	elif node is MeshInstance3D and node.mesh:
		var xf2: Transform3D = _xf(node)
		out.append([xf2 * node.mesh.get_aabb(), "mesh:" + node.mesh.get_class() + ":" + _path(node)])
	for c in node.get_children():
		_collect(c, out)


func _xf(n: Node) -> Transform3D:
	var xf := Transform3D()
	var cur := n
	while cur and cur is Node3D and not (cur is View):
		xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


func _path(n: Node) -> String:
	var s := n.name
	var cur := n.get_parent()
	while cur and not (cur is View):
		s = str(cur.get_index()) + "/" + s
		cur = cur.get_parent()
	return s
