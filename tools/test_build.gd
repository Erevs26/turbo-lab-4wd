extends SceneTree
## Test automatico: monta una macchina completa, controlla circuito e fisica, prova gli errori tipici.
## Uso: godot --headless -s res://tools/test_build.gd

const BL = preload("res://scripts/build_logic.gd")
const Catalog = preload("res://scripts/catalog.gd")
const Guide = preload("res://scripts/guide.gd")

var fails := 0


func check(cond: bool, msg: String) -> void:
	print(("OK   " if cond else "FAIL ") + msg)
	if not cond:
		fails += 1


func full_build() -> Dictionary:
	var b := BL.new_build()
	BL.do_mount(b, "chassis", "ch_t1")
	for pair in [["motor", "mo_base"], ["gear", "gr_42"], ["batt_center", "ba_aa_alk"], ["switch", "sw_slide"],
			["esc", "es_3a"], ["chip", "cp_8bit"], ["body", "bo_wedge"], ["sensor_front", "se_ir"]]:
		if BL.can_mount(b, pair[0], pair[1]) != "":
			check(false, "montabile %s su %s" % [pair[1], pair[0]])
		BL.do_mount(b, pair[0], pair[1])
	for w in ["wheel_fl", "wheel_fr", "wheel_rl", "wheel_rr"]:
		BL.do_mount(b, w, "ti_med")
	for r in ["roller_fl", "roller_fr", "roller_rl", "roller_rr"]:
		BL.do_mount(b, r, "ro_bearing")
	b["wires"] = [
		["batt_center.p", "switch.a"], ["switch.b", "esc.vin"], ["batt_center.n", "esc.gnd"],
		["esc.mp", "motor.mp"], ["esc.mn", "motor.mn"], ["chip.vcc", "esc.v5"], ["chip.gnd", "esc.gnd"],
		["chip.pwm", "esc.sig"], ["sensor_front.vcc", "esc.v5"], ["sensor_front.gnd", "esc.gnd"], ["sensor_front.out", "chip.s1"],
	]
	return b


func _init() -> void:
	var b := full_build()
	check(BL.missing(b).is_empty(), "nessun pezzo mancante: %s" % str(BL.missing(b)))
	var c := BL.check_circuit(b)
	check(c["errors"].is_empty(), "circuito corretto senza errori: %s" % str(c["errors"]))
	check(c["sensors"].size() == 1, "sensore IR attivo")
	var info := BL.compute(b, c)
	print("  stats: ", info["stats"])
	print("  peso %.0f g, baricentro %s, dietro %.0f%%, v %.2f m/s, acc %.2f m/s2, durata %.0f s" % [info["weight"], info["cog"], info["rear_frac"] * 100, info["v_top"], info["accel"], info["run_time"]])
	check(BL.ready_info(b)["ready"], "macchina pronta per la gara")
	check(Guide.current_step(b, true, true, []) == Guide.STEPS.size(), "manuale completato")

	# Errori tipici
	var b2 := full_build()
	b2["wires"][3] = ["esc.mp", "motor.mn"]
	b2["wires"][4] = ["esc.mn", "motor.mp"]
	check(_has(BL.check_circuit(b2), "contrario"), "motore invertito rilevato")
	var b3 := full_build()
	b3["wires"].append(["batt_center.p", "batt_center.n"])
	check(_has(BL.check_circuit(b3), "Cortocircuito"), "cortocircuito rilevato")
	var b4 := full_build()
	b4["wires"].remove_at(7)
	check(_has(BL.check_circuit(b4), "PWM"), "PWM mancante rilevato")
	var b5 := full_build()
	BL.do_mount(b5, "batt_center", "ba_lipo2s")
	var c5 := BL.check_circuit(b5)
	check(c5["errors"].is_empty() and _has_w(c5, "massimo del motore"), "LiPo 2S su motore 3V: avviso surriscaldamento")
	var b6 := full_build()
	BL.do_mount(b6, "batt_rear", "ba_aa_alk")
	check(not b6["mounts"].has("batt_center") and b6["mounts"]["batt_rear"] == "ba_aa_alk", "batteria spostata dietro")
	check(BL.check_circuit(b6)["errors"].is_empty(), "cavi seguono la batteria spostata")
	var b7 := full_build()
	BL.do_mount(b7, "esc", "es_mini")
	var c7 := BL.check_circuit(b7)
	check(_has(c7, "chip non è alimentato"), "scheda senza 5V: chip non alimentato")
	b7["wires"].append(["chip.vcc", "switch.b"])
	check(BL.check_circuit(b7)["errors"].is_empty(), "chip alimentato dalla batteria a 3V va bene")

	# Bot
	for bot in Catalog.BOT_BUILDS:
		var bb := {"mounts": bot["mounts"], "wires": []}
		check(BL.missing(bb).is_empty(), "bot %s completo %s" % [bot["name"], str(BL.missing(bb))])
		var bi := BL.compute(bb, {"errors": [], "warnings": [], "sensors": [], "power_scale": 1.0, "overvolt": false})
		print("  %s: %s peso %.0f" % [bot["name"], bi["stats"], bi["weight"]])
	print("Risultato: %d falliti" % fails)
	quit(1 if fails > 0 else 0)


func _has(c: Dictionary, word: String) -> bool:
	for e in c["errors"]:
		if word in e["text"]:
			return true
	return false


func _has_w(c: Dictionary, word: String) -> bool:
	for e in c["warnings"]:
		if word in e["text"]:
			return true
	return false
