extends SceneTree
## Scrive un salvataggio dimostrativo (macchina completa o a metà) per provare l'officina.
## Uso: godot --headless -s res://tools/demo_save.gd -- full|half|clear [body=bo_drop] [motor=mo_turbo] [batt=ba_lipo2s] [esc=es_mini]
const BL = preload("res://scripts/build_logic.gd")

func _init() -> void:
	var mode := "half"
	var body := "bo_wedge"
	var motor := "mo_base"
	var batt := "ba_aa_alk"
	var esc := "es_3a"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("body="):
			body = a.substr(5)
		elif a.begins_with("batt="):
			batt = a.substr(5)
		elif a.begins_with("esc="):
			esc = a.substr(4)
		elif a.begins_with("motor="):
			motor = a.substr(6)
		elif not a.begins_with("--"):
			mode = a
	if mode == "clear":
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://save_v2.json"))
		quit()
		return
	var b := BL.new_build()
	BL.do_mount(b, "chassis", "ch_t1")
	var parts := [["gear", "gr_42"], ["batt_center", batt], ["switch", "sw_slide"], ["esc", esc], ["chip", "cp_8bit"]]
	if mode == "full":
		parts += [["motor", motor], ["body", body], ["wing", "wi_big"], ["sensor_front", "se_ir"], ["damper_l", "da_light"], ["damper_r", "da_light"]]
	for pair in parts:
		BL.do_mount(b, pair[0], pair[1])
	for w in ["wheel_fl", "wheel_fr", "wheel_rl", "wheel_rr"]:
		BL.do_mount(b, w, "ti_soft")
	for r in ["roller_fl", "roller_fr", "roller_rl", "roller_rr"]:
		BL.do_mount(b, r, "ro_bearing")
	if mode == "full":
		b["wires"] = [["batt_center.p", "switch.a"], ["switch.b", "esc.vin"], ["batt_center.n", "esc.gnd"], ["esc.mp", "motor.mn"], ["esc.mn", "motor.mp"], ["chip.vcc", "esc.v5"], ["chip.gnd", "esc.gnd"]]
		var bf := BL.body_fit(b)
		print("fit ", body, " area x", bf.get("area_ratio", 1.0), " cd ", BL.compute(b)["drag"])
	var f := FileAccess.open("user://save_v2.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"build": b, "color": "1e88e5", "level": "apprendista", "tutorial_done": false}))
	quit()
