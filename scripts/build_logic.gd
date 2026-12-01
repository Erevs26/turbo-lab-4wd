extends RefCounted
## Regole della macchina costruita: montaggio, baricentro, fisica e controllo del circuito.
## Una "build" è un Dictionary: {"mounts": {aggancio: id pezzo, "chassis": id telaio}, "wires": [[a, b], ...]}
## dove a e b sono terminali "aggancio.terminale" (es. "motor.mp").

const Catalog = preload("res://scripts/catalog.gd")

static var _parts := {}


static func part(id: String) -> Dictionary:
	if _parts.is_empty():
		for p in Catalog.CHASSIS:
			_parts[p["id"]] = p
		for p in Catalog.PARTS:
			var q: Dictionary = p
			if q["cat"] == "motore":
				q = q.duplicate()
				q["terms"] = [{"id": "mp", "name": "M+", "kind": "motor_p"}, {"id": "mn", "name": "M−", "kind": "motor_n"}]
			_parts[q["id"]] = q
	return _parts.get(id, {})


static func parts_in(cat: String) -> Array:
	if cat == "telaio":
		return Catalog.CHASSIS.duplicate()
	var out := []
	for p in Catalog.PARTS:
		if p["cat"] == cat:
			out.append(part(p["id"]))
	return out


static func mount_type_of(cat: String) -> String:
	for c in Catalog.CATEGORIES:
		if c["id"] == cat:
			return c["mount"]
	return ""


static func new_build() -> Dictionary:
	return {"mounts": {}, "wires": []}


static func chassis(build: Dictionary) -> Dictionary:
	return part(build["mounts"].get("chassis", ""))


static func mounts_def(build: Dictionary) -> Dictionary:
	var ch := chassis(build)
	if ch.is_empty():
		return {}
	return ch["mounts"]


static func mounted(build: Dictionary, mount_id: String) -> Dictionary:
	return part(build["mounts"].get(mount_id, ""))


static func find_mount_of_type(build: Dictionary, type: String) -> String:
	var md := mounts_def(build)
	for m in md:
		if md[m]["type"] == type and build["mounts"].has(m):
			return m
	return ""


## Motivo per cui un pezzo non si può montare in un aggancio ("" = si può).
static func can_mount(build: Dictionary, mount_id: String, part_id: String) -> String:
	var p := part(part_id)
	if p.is_empty():
		return "Pezzo sconosciuto"
	if p["cat"] == "telaio":
		return ""
	var md := mounts_def(build)
	if not md.has(mount_id):
		return "Prima scegli un telaio"
	var m: Dictionary = md[mount_id]
	if m["type"] != mount_type_of(p["cat"]):
		return "Questo pezzo non va qui"
	if m.has("needs") and not build["mounts"].has(m["needs"]):
		return "Prima monta la carrozzeria"
	return ""


static func do_mount(build: Dictionary, mount_id: String, part_id: String) -> void:
	var p := part(part_id)
	if p["cat"] == "telaio":
		build["mounts"] = {"chassis": part_id}
		build["wires"] = []
		return
	var md := mounts_def(build)
	var m: Dictionary = md[mount_id]
	if m.has("group"):
		for other in md:
			if other != mount_id and md[other].get("group", "") == m["group"] and build["mounts"].has(other):
				_move_wires(build, other, mount_id)
				build["mounts"].erase(other)
	var old: String = build["mounts"].get(mount_id, "")
	if old != "":
		_prune_wires(build, mount_id, p)
	build["mounts"][mount_id] = part_id


static func do_unmount(build: Dictionary, mount_id: String) -> void:
	if mount_id == "chassis":
		build["mounts"] = {}
		build["wires"] = []
		return
	build["mounts"].erase(mount_id)
	_remove_wires(build, mount_id)
	var md := mounts_def(build)
	for m in md:
		if md[m].get("needs", "") == mount_id:
			build["mounts"].erase(m)


static func _remove_wires(build: Dictionary, mount_id: String) -> void:
	var keep := []
	for w in build["wires"]:
		if not (str(w[0]).begins_with(mount_id + ".") or str(w[1]).begins_with(mount_id + ".")):
			keep.append(w)
	build["wires"] = keep


## Toglie solo i cavi collegati a morsetti che il nuovo pezzo non ha.
static func _prune_wires(build: Dictionary, mount_id: String, p: Dictionary) -> void:
	var ids := []
	for t in p.get("terms", []):
		ids.append(t["id"])
	var keep := []
	for w in build["wires"]:
		var ok := true
		for k in 2:
			var s: String = w[k]
			if s.begins_with(mount_id + ".") and not ids.has(s.substr(mount_id.length() + 1)):
				ok = false
		if ok:
			keep.append(w)
	build["wires"] = keep


static func _move_wires(build: Dictionary, from_m: String, to_m: String) -> void:
	for w in build["wires"]:
		for k in 2:
			var s: String = w[k]
			if s.begins_with(from_m + "."):
				w[k] = to_m + s.substr(from_m.length())


# ---------------------------------------------------------------- geometria

static func tire_radius(build: Dictionary, mount_id: String) -> float:
	var t := mounted(build, mount_id)
	if t.is_empty():
		return 0.13
	return float(t["dia"]) / 200.0


static func deck_y(build: Dictionary) -> float:
	var ch := chassis(build)
	var r := 0.0
	var n := 0
	for m in ["wheel_fl", "wheel_fr", "wheel_rl", "wheel_rr"]:
		if build["mounts"].has(m):
			r += tire_radius(build, m)
			n += 1
	var avg := r / n if n > 0 else 0.13
	return avg - 0.035 + float(ch.get("deck", 0.0))


static func world_pos(build: Dictionary, mount_id: String) -> Vector3:
	var md := mounts_def(build)
	if not md.has(mount_id):
		return Vector3.ZERO
	var m: Dictionary = md[mount_id]
	var p: Array = m["pos"]
	if m.get("wheel", false):
		return Vector3(p[0], tire_radius(build, mount_id), p[2])
	return Vector3(p[0], deck_y(build) + float(p[1]), p[2])


## Ingombro di un pezzo sotto la carrozzeria: (mezza larghezza, altezza, mezza lunghezza)
## misurati dal suo aggancio. Vector3.ZERO = non conta (ruote, rullini, carrozzeria...).
static func part_box(p: Dictionary) -> Vector3:
	match p.get("cat", ""):
		"motore":
			return Vector3(0.13, 0.17, 0.1)
		"ingranaggi":
			return Vector3(0.21, 0.17, 0.1)
		"batteria":
			match p.get("cells", ""):
				"aa":
					return Vector3(0.15, 0.15, 0.26)
				"pack_big":
					return Vector3(0.13, 0.085, 0.3)
				_:
					return Vector3(0.13, 0.065, 0.25)
		"interruttore":
			return Vector3(0.06, 0.105, 0.04)
		"scheda":
			return Vector3(0.12, 0.085, 0.15)
		"chip":
			return Vector3(0.1, 0.045, 0.12)
		"sensore":
			return Vector3(0.06, 0.045, 0.05)
		"smorzatore":
			return Vector3(0.05, 0.075, 0.11)
	return Vector3.ZERO


## Sezione della carrozzeria a una certa z normalizzata (stessa interpolazione della mesh).
static func _station_at(st: Array, zn: float) -> Array:
	var k := 0
	while k < st.size() - 2 and zn > float(st[k + 1][0]):
		k += 1
	var a: Array = st[k]
	var b: Array = st[k + 1]
	var t := clampf((zn - float(a[0])) / maxf(float(b[0]) - float(a[0]), 0.0001), 0.0, 1.0)
	t = t * t * (3.0 - 2.0 * t)
	return [zn, lerpf(a[1], b[1], t), lerpf(a[2], b[2], t), lerpf(a[3], b[3], t), lerpf(a[4], b[4], t)]


static func _inside(hw: float, top: float, bot: float, ex: float, x: float, y: float) -> bool:
	var mid := (top + bot) * 0.5
	var hh := (top - bot) * 0.5
	if hh <= 0.0 or hw <= 0.0:
		return false
	return pow(absf(x) / hw, ex) + pow(absf(y - mid) / hh, ex) <= 1.0


## Adatta la carrozzeria montata ai pezzi che ci sono sotto: dove un pezzo sporge,
## la scocca si alza o si allarga. Più si gonfia, più cresce la resistenza all'aria.
## Restituisce {stations, area_ratio, canopy_dy, half} oppure {} senza carrozzeria.
static func body_fit(build: Dictionary) -> Dictionary:
	var body := mounted(build, "body")
	var ch := chassis(build)
	if body.is_empty() or ch.is_empty():
		return {}
	var half := float(ch["length"]) * 0.5 * 1.02
	var md := mounts_def(build)
	var boxes := []
	for m in build["mounts"]:
		if m == "chassis" or not md.has(m):
			continue
		var b := part_box(part(build["mounts"][m]))
		if b == Vector3.ZERO:
			continue
		var pos: Array = md[m]["pos"]
		boxes.append([absf(float(pos[0])) + b.x, float(pos[1]) + b.y, float(pos[1]), float(pos[2]) - b.z, float(pos[2]) + b.z])
	var src: Array = body["stations"]
	var z0: float = src[0][0]
	var z1: float = src[src.size() - 1][0]
	var n := 17
	var dz := half * (z1 - z0) / (n - 1)
	var base := []
	var fit := []
	for i in n:
		var f := float(i) / (n - 1)
		var s := _station_at(src, lerpf(z0, z1, f))
		# fianchi che scendono a coprire il telaio, più chiusi verso muso e coda
		var skirt := -0.07 * (1.0 - 0.6 * pow(absf(f * 2.0 - 1.0), 4.0))
		s[3] = minf(float(s[3]), skirt)
		base.append(s.duplicate())
		var hw: float = s[1]
		var top: float = s[2]
		var ex: float = s[4]
		var z := float(s[0]) * half
		for bx in boxes:
			if float(bx[4]) < z - dz or float(bx[3]) > z + dz:
				continue
			var x: float = float(bx[0]) + 0.012
			hw = minf(maxf(hw, x / 0.9), 0.53)
			var guard := 0
			while guard < 120 and not (_inside(hw, top, s[3], ex, x, float(bx[1]) + 0.012) and _inside(hw, top, s[3], ex, x, maxf(float(bx[2]), 0.01))):
				top += 0.005
				guard += 1
		s[1] = hw
		s[2] = top
		fit.append(s)
	# raccordi morbidi: niente gobbe improvvise tra una sezione e l'altra
	# (si smussano solo le aggiunte, così la forma originale resta riconoscibile)
	var dt := []
	var dw := []
	for i in n:
		dt.append(float(fit[i][2]) - float(base[i][2]))
		dw.append(float(fit[i][1]) - float(base[i][1]))
	for order in [range(1, n), range(n - 2, -1, -1)]:
		for i in order:
			var j: int = i - 1 if order[0] == 1 else i + 1
			dt[i] = maxf(dt[i], dt[j] - 0.03)
			dw[i] = maxf(dw[i], dw[j] - 0.04)
	var raw_t := dt.duplicate()
	var raw_w := dw.duplicate()
	for _k in 2:
		var bt := dt.duplicate()
		var bw := dw.duplicate()
		for i in range(1, n - 1):
			bt[i] = dt[i - 1] * 0.25 + dt[i] * 0.5 + dt[i + 1] * 0.25
			bw[i] = dw[i - 1] * 0.25 + dw[i] * 0.5 + dw[i + 1] * 0.25
		dt = bt
		dw = bw
	for i in n:
		fit[i][2] = float(base[i][2]) + maxf(dt[i], raw_t[i])
		fit[i][1] = minf(float(base[i][1]) + maxf(dw[i], raw_w[i]), 0.53)
	var a0 := 0.0
	var a1 := 0.0
	for i in n:
		a0 = maxf(a0, float(base[i][1]) * (float(base[i][2]) - float(base[i][3])))
		a1 = maxf(a1, float(fit[i][1]) * (float(fit[i][2]) - float(fit[i][3])))
	var cdy := 0.0
	var cp: Array = body.get("canopy", [])
	if cp.size() == 5:
		cdy = float(_station_at(fit, float(cp[1]))[2]) - float(_station_at(base, float(cp[1]))[2])
	return {"stations": fit, "area_ratio": a1 / maxf(a0, 0.0001), "canopy_dy": cdy, "half": half}


## Altezza della scocca adattata in un punto z reale (per appoggiare l'alettone).
static func body_top_at(fit: Dictionary, z: float) -> float:
	if fit.is_empty():
		return 0.0
	var st: Array = fit["stations"]
	var zn := clampf(z / float(fit["half"]), float(st[0][0]), float(st[st.size() - 1][0]))
	return float(_station_at(st, zn)[2])


## Altezza del centro di massa di un pezzo rispetto al suo aggancio.
static func _part_cy(p: Dictionary) -> float:
	match p.get("cat", ""):
		"motore":
			return 0.05
		"batteria":
			return 0.04 if p.get("cells", "") == "aa" else 0.03
		"carrozzeria":
			return 0.09
		"alettone":
			return float(p.get("height", 0.1))
		"scheda", "chip", "sensore":
			return 0.02
	return 0.02


# ---------------------------------------------------------------- montaggio completo

## Elenco dei pezzi obbligatori mancanti.
static func missing(build: Dictionary) -> Array:
	var out := []
	if chassis(build).is_empty():
		return ["Telaio"]
	var need := [["motor", "Motore"], ["gear", "Ingranaggi"], ["switch", "Interruttore"], ["esc", "Scheda motore"], ["chip", "Chip"], ["body", "Carrozzeria"]]
	for pair in need:
		if not build["mounts"].has(pair[0]):
			out.append(pair[1])
	if find_mount_of_type(build, "battery") == "":
		out.append("Batteria")
	var wheels := 0
	for m in ["wheel_fl", "wheel_fr", "wheel_rl", "wheel_rr"]:
		if build["mounts"].has(m):
			wheels += 1
	if wheels < 4:
		out.append("Gomme (%d/4)" % wheels)
	var rollers := 0
	for m in ["roller_fl", "roller_fr", "roller_rl", "roller_rr"]:
		if build["mounts"].has(m):
			rollers += 1
	if rollers < 4:
		out.append("Rullini (%d/4)" % rollers)
	return out


# ---------------------------------------------------------------- circuito

static func terminals(build: Dictionary) -> Array:
	## [{key, mount, id, name, kind}]
	var out := []
	for m in build["mounts"]:
		if m == "chassis":
			continue
		var p := part(build["mounts"][m])
		for t in p.get("terms", []):
			out.append({"key": m + "." + t["id"], "mount": m, "id": t["id"], "name": t["name"], "kind": t["kind"]})
	return out


static func term_kind(build: Dictionary, key: String) -> String:
	var parts := key.split(".")
	if parts.size() != 2:
		return ""
	var p := mounted(build, parts[0])
	for t in p.get("terms", []):
		if t["id"] == parts[1]:
			return t["kind"]
	return ""


class Nets:
	var parent := {}

	func find(k: String) -> String:
		if not parent.has(k):
			parent[k] = k
		var r: String = k
		while parent[r] != r:
			r = parent[r]
		parent[k] = r
		return r

	func union(a: String, b: String) -> void:
		var ra := find(a)
		var rb := find(b)
		if ra != rb:
			parent[ra] = rb

	func same(a: String, b: String) -> bool:
		return find(a) == find(b)


static func _nets(build: Dictionary, switch_on: bool) -> Nets:
	var n := Nets.new()
	for w in build["wires"]:
		n.union(w[0], w[1])
	var sw := find_mount_of_type(build, "switch")
	if switch_on and sw != "":
		n.union(sw + ".a", sw + ".b")
	return n


static func _any_wire(build: Dictionary, key: String) -> bool:
	for w in build["wires"]:
		if w[0] == key or w[1] == key:
			return true
	return false


## Controlla il circuito. Restituisce errori (la macchina non parte), avvisi e sensori attivi.
static func check_circuit(build: Dictionary) -> Dictionary:
	var errors := []
	var warnings := []
	var active_sensors := []
	var res := {"errors": errors, "warnings": warnings, "sensors": active_sensors, "smoke": [], "power_scale": 1.0, "volt": 0.0, "overvolt": false}
	var bat := find_mount_of_type(build, "battery")
	var esc := find_mount_of_type(build, "esc")
	var mot := "motor" if build["mounts"].has("motor") else ""
	var chip := "chip" if build["mounts"].has("chip") else ""
	var sw := find_mount_of_type(build, "switch")
	if bat == "" or esc == "" or mot == "" or chip == "":
		errors.append({"text": "Mancano componenti elettrici: servono batteria, scheda motore, motore e chip.", "mount": ""})
		return res
	var B := part(build["mounts"][bat])
	var E := part(build["mounts"][esc])
	var M := part(build["mounts"]["motor"])
	var C := part(build["mounts"]["chip"])
	var V: float = B["volt"]
	res["volt"] = V
	var on := _nets(build, true)
	var off := _nets(build, false)
	var bp := bat + ".p"
	var bn := bat + ".n"

	if build["wires"].is_empty():
		errors.append({"text": "Nessun cavo collegato. Vai al Cablaggio.", "mount": ""})
		return res

	# 1. Cortocircuito
	if on.same(bp, bn):
		errors.append({"text": "Cortocircuito! Il + e il − della batteria sono collegati tra loro: la batteria scalda e fa fumo.", "mount": bat})
		res["smoke"].append(bat)
		return res

	# 2. Alimentazione della scheda motore
	var vin := esc + ".vin"
	var egnd := esc + ".gnd"
	if on.same(vin, bn) and on.same(egnd, bp):
		errors.append({"text": "Polarità invertita sulla scheda motore: VIN va al + e GND al −. La scheda ha fatto fumo!", "mount": esc})
		res["smoke"].append(esc)
	else:
		if not on.same(vin, bp):
			errors.append({"text": "La scheda motore non riceve corrente: collega il + della batteria (passando dall'interruttore) a VIN.", "mount": esc})
		elif off.same(vin, bp):
			if sw == "" or not (_any_wire(build, sw + ".a") or _any_wire(build, sw + ".b")):
				warnings.append({"text": "L'interruttore non è nel circuito: la macchina non si può spegnere.", "mount": sw})
			else:
				warnings.append({"text": "L'interruttore è collegato ma non interrompe il + della batteria.", "mount": sw})
		if not on.same(egnd, bn):
			errors.append({"text": "Manca il negativo alla scheda motore: collega il − della batteria a GND.", "mount": esc})
	if V > float(E["vmax"]):
		errors.append({"text": "Tensione troppo alta per la scheda motore (%.1f V, massimo %.1f V): fumo!" % [V, float(E["vmax"])], "mount": esc})
		res["smoke"].append(esc)
	elif V < float(E["vmin"]):
		errors.append({"text": "Tensione troppo bassa per la scheda motore (%.1f V, minimo %.1f V): non si accende." % [V, float(E["vmin"])], "mount": esc})

	# 3. Motore
	var mp := "motor.mp"
	var mn := "motor.mn"
	var emp := esc + ".mp"
	var emn := esc + ".mn"
	if on.same(mp, bp) or on.same(mn, bp) or on.same(mp, bn) or on.same(mn, bn):
		errors.append({"text": "Il motore è collegato direttamente alla batteria: il chip non può controllarlo. Collegalo alle uscite M+ e M− della scheda.", "mount": "motor"})
	elif on.same(mp, emn) and on.same(mn, emp):
		errors.append({"text": "Il motore gira al contrario: la macchina andrebbe in retromarcia. Scambia i due cavi del motore.", "mount": "motor"})
	elif not (on.same(mp, emp) and on.same(mn, emn)):
		errors.append({"text": "Il motore non è collegato alla scheda: unisci M+ con M+ e M− con M−.", "mount": "motor"})
	if on.same(emp, emn):
		errors.append({"text": "Le uscite M+ e M− della scheda sono in corto: la scheda fa fumo.", "mount": esc})
		res["smoke"].append(esc)
	var run_current: float = float(M["ka"]) * V * 0.45
	if V > float(M["vmax"]):
		res["overvolt"] = true
		warnings.append({"text": "Tensione oltre il massimo del motore (%.1f V su %.1f V): andrà fortissimo ma si surriscalda e consuma." % [V, float(M["vmax"])], "mount": "motor"})
	if run_current > float(E["imax"]):
		res["power_scale"] *= 0.82
		warnings.append({"text": "Il motore chiede %.1f A ma la scheda ne regge %.1f: scalda e taglia la potenza." % [run_current, float(E["imax"])], "mount": esc})
	if sw != "" and run_current > float(part(build["mounts"][sw])["imax"]):
		res["power_scale"] *= 0.95
		warnings.append({"text": "L'interruttore regge poca corrente per questo motore: scalda e perde un po' di potenza.", "mount": sw})
	if run_current > float(B["imax"]):
		res["power_scale"] *= 0.9
		warnings.append({"text": "La batteria fatica a dare tutta questa corrente: la tensione cala sotto sforzo.", "mount": bat})

	# 4. Alimentazione del chip
	var vcc := chip + ".vcc"
	var cgnd := chip + ".gnd"
	var has5: bool = E.get("reg5", false)
	var v5 := esc + ".v5"
	var chip_ok := true
	if on.same(vcc, bn):
		errors.append({"text": "VCC del chip è collegato al negativo: il chip non si accende.", "mount": chip})
		chip_ok = false
	elif has5 and on.same(vcc, v5):
		pass
	elif on.same(vcc, bp):
		if V > float(C["vmax"]):
			errors.append({"text": "Il chip è collegato direttamente a %.1f V ma regge al massimo %.1f V: fumo! Usa l'uscita 5V della scheda." % [V, float(C["vmax"])], "mount": chip})
			res["smoke"].append(chip)
			chip_ok = false
		elif V < float(C["vmin"]):
			errors.append({"text": "Il chip riceve solo %.1f V, gliene servono almeno %.1f: non si accende." % [V, float(C["vmin"])], "mount": chip})
			chip_ok = false
	else:
		errors.append({"text": "Il chip non è alimentato: collega VCC all'uscita 5V della scheda (o al + della batteria se la tensione va bene).", "mount": chip})
		chip_ok = false
	if chip_ok and not on.same(cgnd, bn):
		errors.append({"text": "Il chip non ha il negativo in comune con la scheda: collega GND del chip al GND.", "mount": chip})
		chip_ok = false
	if has5 and on.same(v5, bp):
		errors.append({"text": "L'uscita 5V della scheda è collegata al + della batteria: due alimentazioni insieme, la scheda fa fumo.", "mount": esc})
		res["smoke"].append(esc)

	# 5. Segnale di comando
	var pwm := chip + ".pwm"
	var sig := esc + ".sig"
	if on.same(pwm, bp) or on.same(pwm, bn) or (has5 and on.same(pwm, v5)):
		errors.append({"text": "Il PWM del chip è collegato a un'alimentazione: il chip si rovina.", "mount": chip})
		res["smoke"].append(chip)
	elif not on.same(pwm, sig):
		errors.append({"text": "La scheda motore non riceve comandi: collega PWM del chip a SIG della scheda.", "mount": esc})

	# 6. Sensori (facoltativi)
	for m in build["mounts"]:
		var p := part(build["mounts"][m])
		if p.get("cat", "") != "sensore":
			continue
		var s_vcc: String = m + ".vcc"
		var s_gnd: String = m + ".gnd"
		var s_out: String = m + ".out"
		var why := ""
		var powered := (has5 and on.same(s_vcc, v5)) or (on.same(s_vcc, bp) and V <= float(p["vmax"]) and V >= float(p["vmin"]))
		if on.same(s_vcc, bp) and V > float(p["vmax"]):
			why = "la tensione della batteria è troppo alta per lui"
		elif not powered:
			why = "non è alimentato (VCC)"
		elif not on.same(s_gnd, bn):
			why = "manca il GND"
		elif not (on.same(s_out, chip + ".s1") or on.same(s_out, chip + ".s2")):
			why = "OUT non arriva a S1 o S2 del chip"
		if why == "":
			active_sensors.append(m)
		else:
			warnings.append({"text": "%s non funziona: %s." % [p["name"], why], "mount": m})
	return res


# ---------------------------------------------------------------- fisica

static func compute(build: Dictionary, circuit = null) -> Dictionary:
	var mounts: Dictionary = build["mounts"]
	var ch := chassis(build)
	if circuit == null:
		circuit = check_circuit(build)
	# Massa e baricentro
	var mass := 0.0
	var moment := Vector3.ZERO
	if not ch.is_empty():
		var cw := float(ch["weight"])
		mass += cw
		moment += Vector3(0, deck_y(build) - 0.01, 0) * cw
	for m in mounts:
		if m == "chassis":
			continue
		var p := part(mounts[m])
		var w := float(p.get("weight", 0))
		var pos := world_pos(build, m)
		pos.y += _part_cy(p) if not mounts_def(build)[m].get("wheel", false) else 0.0
		mass += w
		moment += pos * w
	mass += build["wires"].size() * 0.6
	var cog := moment / maxf(mass, 1.0)
	var front_z := -0.41
	var rear_z := 0.41
	var md := mounts_def(build)
	if md.has("wheel_fl"):
		front_z = md["wheel_fl"]["pos"][2]
		rear_z = md["wheel_rl"]["pos"][2]
	var rear_frac := clampf((cog.z - front_z) / (rear_z - front_z), 0.0, 1.0)

	# Motore, trasmissione, ruote
	var M := mounted(build, "motor")
	var G := mounted(build, "gear")
	var B := part(mounts.get(find_mount_of_type(build, "battery"), ""))
	var V: float = B.get("volt", 3.0) if not B.is_empty() else 3.0
	var ps: float = circuit["power_scale"]
	var kv: float = M.get("kv", 4000)
	var kt: float = M.get("kt", 0.55)
	var ka: float = M.get("ka", 0.9)
	var ratio: float = G.get("ratio", 4.2)
	var eff: float = G.get("eff", 0.9)
	var r_rear := (tire_radius(build, "wheel_rl") + tire_radius(build, "wheel_rr")) * 0.5 * 0.1  # metri
	var rpm0 := kv * V * ps
	var drag_cd := 0.4
	var downforce := 0.0
	var fit_ratio := 1.0
	var body := mounted(build, "body")
	if not body.is_empty():
		drag_cd = body["cd"]
		downforce += float(body["df"])
		# scocca gonfiata per coprire pezzi alti o larghi: più sezione frontale
		var bf := body_fit(build)
		fit_ratio = float(bf.get("area_ratio", 1.0))
		drag_cd *= 1.0 + (fit_ratio - 1.0) * 0.8
	var wing := mounted(build, "wing")
	if not wing.is_empty():
		drag_cd += float(wing["cd"])
		downforce += float(wing["df"])
	var v_top := rpm0 / 60.0 / ratio * TAU * r_rear * 0.75 * (1.0 - (drag_cd - 0.3) * 0.3)
	if circuit["overvolt"]:
		v_top *= 1.05
	var force := kt * V * ps * 0.001 * ratio * eff / r_rear * 0.5
	var accel := force / (mass * 0.001)
	var i_run := ka * V * 0.35 * ps
	var mah: float = B.get("mah", 700)
	var run_time := mah / 1000.0 / maxf(i_run, 0.05) * 3600.0

	# Aderenza
	var mu := 0.0
	var nt := 0
	for m in ["wheel_fl", "wheel_fr", "wheel_rl", "wheel_rr"]:
		var t := mounted(build, m)
		if not t.is_empty():
			mu += float(t["mu"])
			nt += 1
	mu = mu / nt if nt > 0 else 0.7
	var roller_grip := 0.0
	var roller_stab := 0.0
	var nr := 0
	for m in ["roller_fl", "roller_fr", "roller_rl", "roller_rr"]:
		var rl := mounted(build, m)
		if not rl.is_empty():
			roller_grip += float(rl["grip"]) / 4.0
			roller_stab += float(rl["stab"]) / 4.0
			nr += 1
	var grip := (mu - 0.6) / 0.8 * 55.0 + roller_grip + downforce * 0.9 + 5.0
	if nr < 4:
		grip -= (4 - nr) * 12.0
	# Bilanciamento
	if rear_frac < 0.45:
		grip -= (0.45 - rear_frac) * 150.0
	grip -= absf(cog.x) * 400.0

	# Stabilità
	var stab := 22.0 + (0.17 - cog.y) * 280.0 + roller_stab
	for m in ["damper_l", "damper_r"]:
		var d := mounted(build, m)
		if not d.is_empty():
			stab += float(d["stab"])
	if not body.is_empty():
		stab += float(body.get("stab", 0))
	if rear_frac > 0.65:
		stab -= (rear_frac - 0.65) * 200.0

	# Reattività e robustezza
	var C := mounted(build, "chip")
	var react: float = C.get("react", 10)
	var rob := 10.0 + float(ch.get("rob", 0)) + (float(body.get("rob", 0)) if not body.is_empty() else 0.0)
	if circuit["overvolt"]:
		rob -= 20.0

	var stats := {
		"top": clampf((v_top - 1.5) / 5.0 * 100.0, 0, 100),
		"accel": clampf((accel - 0.5) / 4.0 * 100.0, 0, 100),
		"grip": clampf(grip, 0, 100),
		"stab": clampf(stab, 0, 100),
		"autonomy": clampf((run_time / 30.0 - 25.0) / 90.0 * 100.0, 0, 100),
		"react": clampf(react, 0, 100),
		"rob": clampf(rob, 0, 100),
	}
	for m in circuit["sensors"]:
		var sb: Dictionary = mounted(build, m).get("bonus", {})
		for k in sb:
			stats[k] = clampf(stats[k] + float(sb[k]), 0, 100)
		stats["react"] = clampf(stats["react"] + 5, 0, 100)

	return {
		"stats": stats, "weight": mass, "draw": 1.0, "style": _style_of(stats),
		"cog": cog, "rear_frac": rear_frac,
		"v_top": v_top, "accel": accel, "rpm0": rpm0, "volt": V, "current": i_run,
		"run_time": run_time, "drag": drag_cd, "downforce": downforce, "ratio": ratio, "fit_ratio": fit_ratio,
		"r_wheel": r_rear, "torque0": kt * V * ps, "eff": eff,
	}


static func _style_of(s: Dictionary) -> String:
	var best := "freccia"
	var best_v: float = s["top"]
	for pair in [["artiglio", "grip"], ["montagna", "stab"], ["maratona", "autonomy"]]:
		if float(s[pair[1]]) > best_v:
			best_v = s[pair[1]]
			best = pair[0]
	return best


## Pronta per la gara: tutto montato, circuito senza errori, peso nel limite.
static func ready_info(build: Dictionary) -> Dictionary:
	var miss := missing(build)
	var circ := check_circuit(build) if miss.is_empty() else {"errors": [], "warnings": []}
	var info := compute(build, circ) if not chassis(build).is_empty() and miss.is_empty() else {}
	var over := not info.is_empty() and float(info["weight"]) > Catalog.WEIGHT_LIMIT
	return {"missing": miss, "circuit": circ, "info": info, "overweight": over,
		"ready": miss.is_empty() and circ["errors"].is_empty() and not over}


## Visuale semplificata per la gara 2D.
static func race_visual(build: Dictionary) -> Dictionary:
	var w := mounted(build, "wing")
	var wing := "a_none"
	if not w.is_empty():
		wing = {"wi_small": "a_small", "wi_big": "a_big", "wi_lip": "a_low"}.get(w["id"], "a_none")
	var r := tire_radius(build, "wheel_rl")
	var tire := "w_big" if r > 0.145 else ("w_hard" if r < 0.125 else "w_std")
	return {"alettone": wing, "gomme": tire}
