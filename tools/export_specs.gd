extends SceneTree
## Esporta le misure del catalogo per lo script di Blender (tools/blender/make_models.py).
## Uso: godot --headless -s res://tools/export_specs.gd -- <file.json>

const Catalog = preload("res://scripts/catalog.gd")
const BS = preload("res://scripts/body_shape.gd")


func _init() -> void:
	var out_path := "user://specs.json"
	for a in OS.get_cmdline_user_args():
		if a.ends_with(".json"):
			out_path = a
	var bodies := []
	var wings := []
	var tires := []
	var rollers := []
	for p in Catalog.PARTS:
		match p["cat"]:
			"carrozzeria":
				var ctx := BS.default_ctx(1.5)
				# profilo del guscio base (senza gobbe dei pezzi): altezze su una griglia
				var nz := 60
				var nu := 24
				var grid := []
				var widths := []
				for i in nz + 1:
					var z := lerpf(-ctx["half"], ctx["half"], float(i) / nz)
					var w := BS.width(p, ctx, z)
					widths.append(w)
					var row := []
					for j in nu + 1:
						var u := float(j) / nu
						row.append(BS.height_u(p, ctx, u, z, w, false))
					grid.append(row)
				bodies.append({"id": p["id"], "half": ctx["half"], "bottom": ctx["bottom"], "wheels": ctx["wheels"],
					"widths": widths, "heights": grid, "plan": p["plan"], "crown": p["crown"], "exp": p.get("exp", 3.0),
					"canopy": p.get("canopy", []), "fins": p.get("fins", false)})
			"alettone":
				wings.append({"id": p["id"], "span": p["span"], "chord": p["chord"], "height": p["height"]})
			"gomme":
				tires.append({"id": p["id"], "dia": p["dia"], "wid": p["wid"], "mu": p["mu"]})
			"rullini":
				rollers.append({"id": p["id"], "size": p["size"], "double": p.get("double", false)})
	var chassis := []
	for c in Catalog.CHASSIS:
		var md: Dictionary = c["mounts"]
		chassis.append({"id": c["id"], "length": c["length"], "width": c["width"], "outline": c["outline"],
			"wheel": md["wheel_fl"]["pos"], "roller": md["roller_fl"]["pos"], "motor": md["motor"]["pos"]})
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"bodies": bodies, "wings": wings, "tires": tires, "rollers": rollers, "chassis": chassis}, "  "))
	f.close()
	print("misure esportate in ", out_path)
	quit()
