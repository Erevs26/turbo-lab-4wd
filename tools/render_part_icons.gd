extends SceneTree
## Foto 3D di ogni pezzo del catalogo per le icone del gioco (res://icons/parts/<id>.png, sfondo trasparente).
## Si lancia con la grafica (non headless), poi si reimporta:
##   godot --path . -s res://tools/render_part_icons.gd [-- filtro]
##   godot --headless --path . --import
## Da rifare quando cambiano i modelli in models/ o i pezzi in catalog.gd.

const Catalog = preload("res://scripts/catalog.gd")
const PM = preload("res://scripts/part_models.gd")
const BL = preload("res://scripts/build_logic.gd")
const SIZE := 160
const OUT := "res://icons/parts/"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var filt := ""
	for a in OS.get_cmdline_user_args():
		filt = a
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var vp := SubViewport.new()
	vp.size = Vector2i(SIZE, SIZE)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_8X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.78, 0.82, 0.9)
	env.ambient_light_energy = 0.75
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	we.environment = env
	vp.add_child(we)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-48, 35, 0)
	key.light_energy = 1.15
	vp.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-15, -145, 0)
	fill.light_energy = 0.45
	vp.add_child(fill)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-10, 180, 0)
	rim.light_energy = 0.35
	vp.add_child(rim)
	var cam := Camera3D.new()
	cam.fov = 26
	vp.add_child(cam)
	var holder := Node3D.new()
	vp.add_child(holder)
	var n_done := 0
	for p in Catalog.CHASSIS + Catalog.PARTS:
		var id: String = p["id"]
		if filt != "" and not id.begins_with(filt):
			continue
		for c in holder.get_children():
			c.free()
		var n := Node3D.new()
		holder.add_child(n)
		PM.preview_part(n, BL.part(id), Color("ff8a1f"), "lucido")
		var box := _aabb(n, Transform3D.IDENTITY)
		if box.size == Vector3.ZERO:
			print("vuoto: ", id)
			continue
		n.position = -box.get_center()
		# vista di tre quarti dall'alto; i pezzi piatti (schede, telai) un po' più dall'alto
		var flat := box.size.y < 0.35 * maxf(box.size.x, box.size.z)
		var dir := Vector3(-0.75, 0.75 if flat else 0.5, 1.0).normalized()
		var radius := maxf(box.size.length() * 0.5, 0.01)
		var dist := radius / tan(deg_to_rad(cam.fov * 0.5)) * 1.02
		cam.position = dir * dist
		cam.look_at(Vector3.ZERO)
		cam.near = dist * 0.05
		cam.far = dist * 4.0
		await process_frame
		await process_frame
		await RenderingServer.frame_post_draw
		var img := vp.get_texture().get_image()
		img.save_png(ProjectSettings.globalize_path(OUT + id + ".png"))
		n_done += 1
	print("icone fatte: ", n_done)
	quit()


func _aabb(node: Node3D, xf: Transform3D) -> AABB:
	var out := AABB()
	var first := true
	for c in node.get_children():
		if not c is Node3D:
			continue
		var cx: Transform3D = xf * (c as Node3D).transform
		var b := AABB()
		var ok := false
		if c is MeshInstance3D and c.mesh != null and c.name != "shaft":
			b = cx * c.mesh.get_aabb()
			ok = true
		var sub := _aabb(c, cx)
		if sub.size != Vector3.ZERO:
			b = b.merge(sub) if ok else sub
			ok = true
		if ok:
			out = b if first else out.merge(b)
			first = false
	return out
