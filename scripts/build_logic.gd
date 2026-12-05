extends RefCounted
## Regole della macchina costruita: montaggio, baricentro, fisica e controllo del circuito.
## Una "build" è un Dictionary: {"mounts": {aggancio: id pezzo, "chassis": id telaio}, "wires": [[a, b], ...]}
## dove a e b sono terminali "aggancio.terminale" (es. "motor.mp").

const Catalog = preload("res://scripts/catalog.gd")
const BS = preload("res://scripts/body_shape.gd")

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
	auto_wire(build)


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
	auto_wire(build)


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


## Contesto per la carrozzeria montata: ruote (per parafanghi e passaruota) e ingombri dei pezzi.
static func body_ctx(build: Dictionary) -> Dictionary:
	var ch := chassis(build)
	var half := float(ch["length"]) * 0.5 * 0.98
	var md := mounts_def(build)
	var deck := deck_y(build)
	var wheels := []
	for m in ["wheel_fl", "wheel_fr", "wheel_rl", "wheel_rr"]:
		var pos: Array = md[m]["pos"]
		var t := mounted(build, m)
		var r := tire_radius(build, m)
		var wid: float = float(t.get("wid", 20)) / 100.0
		var side := signf(float(pos[0]))
		wheels.append([float(pos[0]) + side * 0.02, float(pos[2]), r - deck, r + 0.02, wid * 0.5 + 0.015])
	var boxes := []
	for m in build["mounts"]:
		if m == "chassis" or not md.has(m):
			continue
		var b := part_box(part(build["mounts"][m]))
		if b == Vector3.ZERO:
			continue
		var pos: Array = md[m]["pos"]
		boxes.append([float(pos[0]) - b.x, float(pos[0]) + b.x, float(pos[2]) - b.z, float(pos[2]) + b.z, float(pos[1]) + b.y])
	return {"half": half, "bottom": -0.04, "wheels": wheels, "boxes": boxes}


## Adatta la carrozzeria montata ai pezzi che ci sono sotto: dove un pezzo sporge,
## la scocca fa una gobba. Più si gonfia la sezione frontale, più cresce la resistenza all'aria.
## Restituisce {ctx, part, area_ratio} oppure {} senza carrozzeria.
static func body_fit(build: Dictionary) -> Dictionary:
	var body := mounted(build, "body")
	if body.is_empty() or chassis(build).is_empty():
		return {}
	var ctx := body_ctx(build)
	var a1 := BS.frontal_area(body, ctx, true)
	var a0 := BS.frontal_area(body, ctx, false)
	return {"ctx": ctx, "part": body, "area_ratio": a1 / maxf(a0, 0.0001)}


## Altezza della scocca sulla mezzeria in un punto z reale (per appoggiare l'alettone).
static func body_top_at(fit: Dictionary, z: float) -> float:
	if fit.is_empty():
		return 0.0
	return BS.height(fit["part"], fit["ctx"], 0.0, z)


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


## Collega da solo tutti i cavi giusti in base ai pezzi montati (il giocatore non cabla più a mano).
static func auto_wire(build: Dictionary) -> void:
	var w := []
	var mounts: Dictionary = build["mounts"]
	var bat := find_mount_of_type(build, "battery")
	var esc := find_mount_of_type(build, "esc")
	var sw := find_mount_of_type(build, "switch")
	var has_mot := mounts.has("motor")
	var has_chip := mounts.has("chip")
	if bat != "" and esc != "":
		if sw != "":
			w.append([bat + ".p", sw + ".a"])
			w.append([sw + ".b", esc + ".vin"])
		else:
			w.append([bat + ".p", esc + ".vin"])
		w.append([bat + ".n", esc + ".gnd"])
	if esc != "" and has_mot:
		w.append([esc + ".mp", "motor.mp"])
		w.append([esc + ".mn", "motor.mn"])
	# alimentazione a bassa tensione: uscita 5V della scheda se c'è, altrimenti la batteria
	var low := ""
	if esc != "" and bool(part(mounts[esc]).get("reg5", false)):
		low = esc + ".v5"
	elif bat != "":
		low = (sw + ".b") if sw != "" else (bat + ".p")
	var gnd := (bat + ".n") if bat != "" else ""
	if has_chip:
		if low != "":
			w.append(["chip.vcc", low])
		if gnd != "":
			w.append(["chip.gnd", gnd])
		if esc != "":
			w.append(["chip.pwm", esc + ".sig"])
	var inputs := ["chip.s1", "chip.s2"]
	for m in mounts:
		if part(mounts[m]).get("cat", "") != "sensore":
			continue
		if low != "":
			w.append([m + ".vcc", low])
		if gnd != "":
			w.append([m + ".gnd", gnd])
		if has_chip and not inputs.is_empty():
			w.append([m + ".out", inputs.pop_front()])
	build["wires"] = w


## Analisi elettrica (i cavi sono sempre giusti): pezzi che non vanno d'accordo tra loro.
## Non blocca mai la gara: ogni problema diventa un consiglio del meccanico e un effetto in gara.
## Ogni avviso: {text, fix, level ("ok"|"warn"|"bad"), mount, mounts}.
static func check_circuit(build: Dictionary) -> Dictionary:
	var errors := []
	var warnings := []
	var active_sensors := []
	var fx := {"esc_heat": 0.0, "esc_burn": 0.0, "motor_burn": 0.0, "sag": 0.0, "chip_glitch": 0.0, "esc_weak": false}
	var res := {"errors": errors, "warnings": warnings, "sensors": active_sensors, "smoke": [], "power_scale": 1.0,
		"volt": 0.0, "overvolt": false, "effects": fx, "sensor_mult": 1.0}
	var bat := find_mount_of_type(build, "battery")
	var esc := find_mount_of_type(build, "esc")
	var sw := find_mount_of_type(build, "switch")
	if bat == "" or esc == "" or not build["mounts"].has("motor") or not build["mounts"].has("chip"):
		errors.append({"text": "Mancano componenti elettrici: servono batteria, scheda motore, motore e chip.", "mount": ""})
		return res
	var B := part(build["mounts"][bat])
	var E := part(build["mounts"][esc])
	var M := part(build["mounts"]["motor"])
	var C := part(build["mounts"]["chip"])
	var V: float = B["volt"]
	res["volt"] = V
	var run_current: float = float(M["ka"]) * V * 0.45

	# scheda motore e tensione della batteria
	if V > float(E["vmax"]):
		fx["esc_burn"] = V / float(E["vmax"]) - 1.0
		warnings.append({"level": "bad", "mount": esc, "mounts": [esc, bat],
			"text": "La batteria da %.1f V è troppo forte per la %s, che regge solo %.1f V: in gara può bruciarsi." % [V, E["name"], float(E["vmax"])],
			"fix": "Prendi una scheda che regga più volt (la 8 A Freno arriva a 12 V) o una batteria con meno volt."})
	elif V < float(E["vmin"]):
		res["power_scale"] *= 0.6
		fx["esc_weak"] = true
		warnings.append({"level": "bad", "mount": esc, "mounts": [esc, bat],
			"text": "La batteria da %.1f V è troppo debole per la %s (vuole almeno %.1f V): il motore andrà a singhiozzo." % [V, E["name"], float(E["vmin"])],
			"fix": "Usa una batteria con più volt o una scheda più piccola."})
	# motore e tensione
	if V > float(M["vmax"]):
		res["overvolt"] = true
		fx["motor_burn"] = V / float(M["vmax"]) - 1.0
		warnings.append({"level": "bad", "mount": "motor", "mounts": ["motor", bat],
			"text": "%.1f V sono troppi per il %s (al massimo %.1f V): va fortissimo, ma rischia di bruciarsi e fermarsi in gara." % [V, M["name"], float(M["vmax"])],
			"fix": "Con questa batteria serve un motore da 6 o 7 V. Oppure tieni il motore e usa pile stilo o una LiPo 1S."})
	elif V < float(M["vnom"]) * 0.7:
		res["power_scale"] *= 0.8
		warnings.append({"level": "warn", "mount": "motor", "mounts": ["motor", bat],
			"text": "Il %s vorrebbe circa %.1f V, la batteria ne dà %.1f: girerà piano." % [M["name"], float(M["vnom"]), V],
			"fix": "Abbinalo a una LiPo 2S, oppure scegli un motore da 3 V."})
	# corrente: scheda, interruttore, batteria
	if run_current > float(E["imax"]):
		fx["esc_heat"] = run_current / float(E["imax"])
		warnings.append({"level": "bad" if fx["esc_heat"] > 1.6 else "warn", "mount": esc, "mounts": [esc, "motor"],
			"text": "Il motore chiede troppa corrente alla %s (%.1f A, ma lei ne regge %.1f): in gara si scalda e perde forza." % [E["name"], run_current, float(E["imax"])],
			"fix": "Monta una scheda più forte o un motore che consumi meno."})
	if sw != "" and run_current > float(part(build["mounts"][sw])["imax"]):
		res["power_scale"] *= 0.95
		warnings.append({"level": "warn", "mount": sw, "mounts": [sw],
			"text": "L'interruttore regge poca corrente per questo motore: scalda e fa perdere un po' di potenza.",
			"fix": "Monta l'interruttore a levetta, che regge 10 A."})
	if run_current > float(B["imax"]):
		fx["sag"] = run_current / float(B["imax"])
		warnings.append({"level": "warn", "mount": bat, "mounts": [bat, "motor"],
			"text": "La batteria fa fatica a dare tutta la corrente che serve (%.1f A): parte bene ma si stanca presto." % run_current,
			"fix": "Le pile ricaricabili e le LiPo danno molta più corrente delle alcaline."})
	# chip
	var has5: bool = E.get("reg5", false)
	if not has5:
		if V > float(C["vmax"]):
			fx["chip_glitch"] = 1.0
			warnings.append({"level": "bad", "mount": "chip", "mounts": ["chip", esc],
				"text": "La scheda non ha l'uscita 5 V, così il chip prende %.1f V dalla batteria, ma ne regge %.1f: ogni tanto si blocca." % [V, float(C["vmax"])],
				"fix": "Monta una scheda con l'uscita 5 V o il Chip Radio, che regge fino a 12 V."})
		elif V < float(C["vmin"]):
			fx["chip_glitch"] = 0.6
			warnings.append({"level": "bad", "mount": "chip", "mounts": ["chip", bat],
				"text": "Il chip riceve solo %.1f V, ma gliene servono %.1f: si spegne e riaccende, e i comandi arrivano in ritardo." % [V, float(C["vmin"])],
				"fix": "Monta una scheda con l'uscita 5 V."})
	# sensori
	var sensors := []
	for m in build["mounts"]:
		var p := part(build["mounts"][m])
		if p.get("cat", "") != "sensore":
			continue
		var feed := 5.0 if has5 else V
		if feed > float(p["vmax"]):
			warnings.append({"level": "warn", "mount": m, "mounts": [m, esc],
				"text": "%s riceve %.1f V e non funziona (regge %.1f V)." % [p["name"], feed, float(p["vmax"])],
				"fix": "Con una scheda con uscita 5 V i sensori sono alimentati bene."})
		elif feed < float(p["vmin"]):
			warnings.append({"level": "warn", "mount": m, "mounts": [m, bat],
				"text": "%s riceve solo %.1f V e non funziona." % [p["name"], feed],
				"fix": "Con una scheda con uscita 5 V i sensori sono alimentati bene."})
		else:
			sensors.append(m)
	active_sensors.append_array(sensors)
	if sensors.size() >= 2 and float(C["react"]) < 30.0:
		res["sensor_mult"] = 0.5
		warnings.append({"level": "warn", "mount": "chip", "mounts": ["chip"] + sensors,
			"text": "Il %s è lento a leggere due sensori insieme: ne sfrutti solo metà." % C["name"],
			"fix": "Un chip a 32 bit legge tutti i sensori al massimo."})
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

	# Frenata: il motore frena poco da solo; i pattini del freno e una scheda con freno aiutano.
	# Le gomme che tengono fermano prima, il peso allunga la frenata.
	var brk := 0.25
	var FR := mounted(build, "brake")
	if not FR.is_empty():
		brk += float(FR["power"])
	var E := mounted(build, "esc")
	if E.get("brake", false):
		brk += 0.15
	brk *= (0.6 + 0.4 * mu) * clampf(150.0 / maxf(mass, 60.0), 0.7, 1.3)

	var stats := {
		"top": clampf((v_top - 1.5) / 5.0 * 100.0, 0, 100),
		"accel": clampf((accel - 0.5) / 4.0 * 100.0, 0, 100),
		"grip": clampf(grip, 0, 100),
		"stab": clampf(stab, 0, 100),
		"autonomy": clampf((run_time / 30.0 - 25.0) / 90.0 * 100.0, 0, 100),
		"react": clampf(react, 0, 100),
		"rob": clampf(rob, 0, 100),
		"brake": clampf(brk * 80.0, 0, 100),
	}
	for m in circuit["sensors"]:
		var sb: Dictionary = mounted(build, m).get("bonus", {})
		var smul: float = circuit.get("sensor_mult", 1.0)
		for k in sb:
			stats[k] = clampf(stats[k] + float(sb[k]) * smul, 0, 100)
		stats["react"] = clampf(stats["react"] + 5, 0, 100)

	return {
		"stats": stats, "weight": mass, "draw": 1.0, "style": _style_of(stats),
		"cog": cog, "rear_frac": rear_frac,
		"v_top": v_top, "accel": accel, "rpm0": rpm0, "volt": V, "current": i_run,
		"run_time": run_time, "drag": drag_cd, "downforce": downforce, "ratio": ratio, "fit_ratio": fit_ratio,
		"r_wheel": r_rear, "torque0": kt * V * ps, "eff": eff,
		"effects": circuit.get("effects", {}), "warnings": circuit.get("warnings", []),
	}


static func _style_of(s: Dictionary) -> String:
	var best := "freccia"
	var best_v: float = s["top"]
	for pair in [["artiglio", "grip"], ["montagna", "stab"], ["maratona", "autonomy"]]:
		if float(s[pair[1]]) > best_v:
			best_v = s[pair[1]]
			best = pair[0]
	return best


## Peso massimo della macchina: 200 g di regola, ma un evento può cambiarlo (es. SUPER PESO: 500 g).
static func weight_limit() -> float:
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		var g = (ml as SceneTree).root.get_node_or_null("Game")
		if g != null and g.mode == "event":
			return float(g.mode_data.get("weight_limit", Catalog.WEIGHT_LIMIT))
	return Catalog.WEIGHT_LIMIT


## Pronta per la gara: tutto montato, circuito senza errori, peso nel limite.
static func ready_info(build: Dictionary) -> Dictionary:
	var miss := missing(build)
	var circ := check_circuit(build) if miss.is_empty() else {"errors": [], "warnings": []}
	var info := compute(build, circ) if not chassis(build).is_empty() and miss.is_empty() else {}
	var over := not info.is_empty() and float(info["weight"]) > weight_limit()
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
