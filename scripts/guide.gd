extends RefCounted
## Manuale di montaggio: passi, spiegazioni e controlli.

const BL = preload("res://scripts/build_logic.gd")

# tab: dove si svolge il passo. cat: categoria del vassoio. say: frase breve di Mastro Volt nel fumetto.
const STEPS := [
	{"id": "chassis", "tab": "montaggio", "cat": "telaio", "title": "Scegli il telaio",
		"say": "Ciao pilota! Io sono Mastro Volt. Cominciamo dal telaio: sceglilo dal vassoio a sinistra.",
		"why": "Il telaio è lo scheletro della macchina. Corto = agile, centrale = equilibrato, lungo = stabile."},
	{"id": "motor", "tab": "montaggio", "cat": "motore", "title": "Monta il motore",
		"say": "Ora il motore! Toccane uno, poi tocca il cerchio verde sulla macchina.",
		"why": "Ogni motore ha velocità e forza diverse. Guarda i volt: i motori da 3 V vogliono pile stilo o una LiPo 1S, quelli da 6–7 V una LiPo 2S."},
	{"id": "gear", "tab": "montaggio", "cat": "ingranaggi", "title": "Monta gli ingranaggi",
		"say": "Gli ingranaggi passano la forza dal motore alle ruote. Scegline uno!",
		"why": "Ingranaggi corti (5:1) = tanta spinta. Lunghi (3,5:1) = più velocità in rettilineo."},
	{"id": "tires", "tab": "montaggio", "cat": "gomme", "title": "Monta le 4 gomme",
		"say": "Servono 4 gomme! Scegli il tipo e tocca le 4 ruote, una alla volta.",
		"why": "Gomme grandi = più velocità. Gomme morbide = più presa in curva."},
	{"id": "rollers", "tab": "montaggio", "cat": "rullini", "title": "Monta i 4 rullini",
		"say": "I rullini sono le rotelline che toccano i bordi della pista. Ne servono 4.",
		"why": "Guidano la macchina in curva. Senza rullini vola fuori pista. Quelli su cuscinetto frenano meno."},
	{"id": "battery", "tab": "montaggio", "cat": "batteria", "title": "Monta la batteria",
		"say": "La batteria è il pezzo più pesante: dove la metti cambia tutto!",
		"why": "Dietro = più spinta, ma sui salti si impenna. Davanti = stabile ma meno spinta. Controlla che i volt vadano bene per il motore."},
	{"id": "switch", "tab": "montaggio", "cat": "interruttore", "title": "Monta l'interruttore",
		"say": "L'interruttore accende e spegne la macchina. Facile!",
		"why": "Con i motori potenti serve un interruttore robusto."},
	{"id": "esc", "tab": "montaggio", "cat": "scheda", "title": "Monta la scheda motore",
		"say": "La scheda motore dà la corrente al motore. I cavi li collego io!",
		"why": "La scheda deve reggere i volt della batteria e la corrente del motore. Se ha l'uscita 5 V, il chip è alimentato meglio."},
	{"id": "chip", "tab": "montaggio", "cat": "chip", "title": "Monta il chip",
		"say": "Il chip è il cervello della macchina. Più è veloce, prima risponde ai tuoi comandi.",
		"why": "Il chip riceve i tuoi comandi (spinta e freno) e li passa alla scheda motore."},
	{"id": "sensors", "tab": "montaggio", "cat": "sensore", "title": "Sensori (facoltativo)", "optional": true,
		"say": "I sensori sono come occhi e orecchie per il chip. Puoi anche saltarli.",
		"why": "Ogni sensore aiuta in qualcosa: partenze, salti o curve. Puoi saltare questo passo."},
	{"id": "brake", "tab": "montaggio", "cat": "freno", "title": "Freno (facoltativo)", "optional": true,
		"say": "Il freno è un pattino sotto la coda: quando premi FRENO striscia sulla pista.",
		"why": "Senza freno la macchina frena solo col motore, cioè poco. Un freno forte pesa di più. Puoi saltare questo passo."},
	{"id": "body", "tab": "carrozzeria", "cat": "carrozzeria", "title": "Monta la carrozzeria",
		"say": "Ora la parte più bella: la carrozzeria! Scegli la forma; il colore lo darai nella cabina di verniciatura.",
		"why": "Una forma affilata va più forte in rettilineo. Una forma con alettone tiene meglio in curva."},
	{"id": "bench", "tab": "analisi", "keys": [], "title": "Prova sul rullo",
		"say": "Proviamola! Apri ANALISI (il grafico in alto), scegli Prova sul rullo e premi PROVA SUL RULLO.",
		"why": "Sul rullo la macchina gira sul posto: vedi la velocità, il calore della scheda e la batteria. Se qualcosa non va, lo scopri qui e non in gara."},
]


## Sostituisce i segnaposto ($bat, $sw, $esc) con gli agganci reali della build.
static func resolve_key(build: Dictionary, key: String) -> String:
	if key.begins_with("$bat"):
		return BL.find_mount_of_type(build, "battery") + key.substr(4)
	if key.begins_with("$sw"):
		return BL.find_mount_of_type(build, "switch") + key.substr(3)
	if key.begins_with("$esc"):
		return BL.find_mount_of_type(build, "esc") + key.substr(4)
	return key


static func step_done(step: Dictionary, build: Dictionary, bench_done: bool, verified: bool) -> bool:
	var mounts: Dictionary = build["mounts"]
	var on = BL._nets(build, false)
	match step["id"]:
		"chassis":
			return mounts.has("chassis")
		"motor":
			return mounts.has("motor")
		"gear":
			return mounts.has("gear")
		"tires":
			return mounts.has("wheel_fl") and mounts.has("wheel_fr") and mounts.has("wheel_rl") and mounts.has("wheel_rr")
		"rollers":
			return mounts.has("roller_fl") and mounts.has("roller_fr") and mounts.has("roller_rl") and mounts.has("roller_rr")
		"battery":
			return BL.find_mount_of_type(build, "battery") != ""
		"switch":
			return mounts.has("switch")
		"esc":
			return mounts.has("esc")
		"chip":
			return mounts.has("chip")
		"sensors":
			return BL.find_mount_of_type(build, "sensor") != ""
		"brake":
			return mounts.has("brake")
		"w_bat_sw":
			return _wired(build, on, "$bat.p", "$sw.a") or _wired(build, on, "$bat.p", "$sw.b")
		"w_sw_vin":
			return _wired(build, on, "$sw.b", "$esc.vin") or _wired(build, on, "$sw.a", "$esc.vin")
		"w_gnd":
			return _wired(build, on, "$bat.n", "$esc.gnd")
		"w_motor":
			return (_wired(build, on, "$esc.mp", "motor.mp") and _wired(build, on, "$esc.mn", "motor.mn"))
		"w_chip_pwr":
			var esc := BL.find_mount_of_type(build, "esc")
			var bat := BL.find_mount_of_type(build, "battery")
			var vcc_ok: bool = on.same("chip.vcc", esc + ".v5") or on.same("chip.vcc", bat + ".p") or on.same("chip.vcc", esc + ".vin")
			return BL._any_wire(build, "chip.vcc") and vcc_ok and on.same("chip.gnd", bat + ".n")
		"w_pwm":
			return _wired(build, on, "chip.pwm", "$esc.sig")
		"w_sensors":
			for m in mounts:
				if BL.part(mounts[m]).get("cat", "") == "sensore" and not BL._any_wire(build, m + ".out"):
					return false
			return BL.find_mount_of_type(build, "sensor") != ""
		"verify":
			return verified
		"body":
			return mounts.has("body")
		"bench":
			return bench_done
	return false


static func _wired(build: Dictionary, nets, a: String, b: String) -> bool:
	var ka := resolve_key(build, a)
	var kb := resolve_key(build, b)
	if ka.begins_with(".") or kb.begins_with("."):
		return false
	return nets.same(ka, kb) and BL._any_wire(build, ka)


## Primo passo da fare (saltando quelli facoltativi già saltati o fatti).
static func current_step(build: Dictionary, bench_done: bool, verified: bool, skipped: Array) -> int:
	for i in STEPS.size():
		var s: Dictionary = STEPS[i]
		if s.get("optional", false) and skipped.has(s["id"]):
			continue
		if s["id"] == "w_sensors" and BL.find_mount_of_type(build, "sensor") == "":
			continue
		if not step_done(s, build, bench_done, verified):
			return i
	return STEPS.size()
