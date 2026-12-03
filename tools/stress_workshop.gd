extends SceneTree
## Prova l'officina come un giocatore: su ogni telaio monta ogni pezzo in ogni aggancio possibile,
## annulla, rimonta, cambia vista e scheda, prova il rullo e smonta tutto.
## Uso: godot --headless -s res://tools/stress_workshop.gd   (usa un salvataggio a parte!)
var n := 0


func _process(_d: float) -> bool:
	n += 1
	if n == 2:
		change_scene_to_file("res://scenes/workshop.tscn")
	if n == 8:
		_run()
	return false


func _run() -> void:
	var BL = load("res://scripts/build_logic.gd")
	var Cat = load("res://scripts/catalog.gd")
	var w = current_scene
	root.get_node("Game").level = "tecnico"
	root.get_node("Game").tutorial_done = true
	var done := 0
	var bad := 0
	for ch in Cat.CHASSIS:
		w._select_part(ch["id"])
		w._mount_direct("chassis", ch["id"])
		await process_frame
		for p in Cat.PARTS:
			for m in BL.mounts_def(w.build):
				if BL.can_mount(w.build, m, p["id"]) != "":
					continue
				w.selected_part = p["id"]
				w._set_preview(p["id"])
				w._try_mount(m)
				done += 1
				if w.build["mounts"].get(m, "") != p["id"]:
					print("NON MONTATO ", ch["id"], " ", m, " ", p["id"])
					bad += 1
				elif w.car_root.get_node_or_null(NodePath(m)) == null and w.body_view == 0:
					print("INVISIBILE ", ch["id"], " ", m, " ", p["id"])
					bad += 1
			w._undo()
			for m in BL.mounts_def(w.build):
				if BL.can_mount(w.build, m, p["id"]) == "":
					BL.do_mount(w.build, m, p["id"])
			w._changed(false)
			await process_frame
		for v in 3:
			w.body_view = v
			w._rebuild_car()
			await process_frame
		w.body_view = 0
		for t in ["carrozzeria", "analisi", "montaggio"]:
			w._set_tab(t)
			await process_frame
		w._start_bench()
		for i in 30:
			await process_frame
		w._end_bench(true)
		for m in w.build["mounts"].keys():
			if m != "chassis" and w.build["mounts"].has(m):
				w._unmount(m)
		await process_frame
		if w.build["mounts"].size() != 1:
			print("RESTANO MONTATI ", w.build["mounts"].keys())
			bad += 1
	print("Risultato officina: %d montaggi, %d problemi" % [done, bad])
	quit()
