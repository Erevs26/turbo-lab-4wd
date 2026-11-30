extends RefCounted
## Manuale di montaggio: passi, spiegazioni e controlli.

const BL = preload("res://scripts/build_logic.gd")

# tab: dove si svolge il passo. cat: categoria del vassoio. keys: terminali da evidenziare.
const STEPS := [
	{"id": "chassis", "tab": "montaggio", "cat": "telaio", "title": "Scegli il telaio",
		"why": "Il telaio è lo scheletro della macchina: decide dove stanno motore e batteria, il passo e il peso di base. Corto = agile, centrale = bilanciato, lungo = stabile. Tocca un telaio nel vassoio."},
	{"id": "motor", "tab": "montaggio", "cat": "motore", "title": "Monta il motore",
		"why": "Ogni motore ha giri e coppia diversi. Tanti giri = velocità in rettilineo; tanta coppia = spinta in uscita di curva e in salita. Guarda anche la tensione: i motori da 3 V vogliono 2 pile stilo o una LiPo 1S, quelli da 6–7 V una LiPo 2S. Tocca un motore, poi l'aggancio verde."},
	{"id": "gear", "tab": "montaggio", "cat": "ingranaggi", "title": "Monta gli ingranaggi",
		"why": "Il rapporto moltiplica la coppia e divide i giri. 5:1 spinge forte ma arriva presto al limite; 3,5:1 allunga in rettilineo. Con un motore coppioso puoi permetterti un rapporto lungo."},
	{"id": "tires", "tab": "montaggio", "cat": "gomme", "title": "Monta le 4 gomme",
		"why": "Gomme grandi = più velocità ma baricentro più alto. Mescole morbide = più presa in curva. Puoi anche mettere gomme diverse davanti e dietro: la velocità dipende da quelle posteriori."},
	{"id": "rollers", "tab": "montaggio", "cat": "rullini", "title": "Monta i 4 rullini",
		"why": "I rullini toccano le pareti della pista e guidano la macchina in curva. Su cuscinetto girano liberi e fanno perdere meno velocità. Senza rullini la macchina striscia e vola fuori."},
	{"id": "battery", "tab": "montaggio", "cat": "batteria", "title": "Monta la batteria",
		"why": "La batteria è il pezzo più pesante: dove la metti sposta il baricentro. Dietro = più trazione, ma sui salti la macchina si impenna; davanti = stabile ma meno spinta. Controlla che la tensione vada bene per il motore."},
	{"id": "switch", "tab": "montaggio", "cat": "interruttore", "title": "Monta l'interruttore",
		"why": "Serve ad accendere e spegnere la macchina interrompendo il + della batteria. Controlla quanti ampere regge: i motori potenti ne chiedono tanti."},
	{"id": "esc", "tab": "montaggio", "cat": "scheda", "title": "Monta la scheda motore",
		"why": "Il chip non ha la forza di far girare il motore: la scheda motore è l'amplificatore che prende corrente dalla batteria e la dosa secondo i comandi del chip. Deve reggere la tensione della batteria e la corrente del motore."},
	{"id": "chip", "tab": "montaggio", "cat": "chip", "title": "Monta il chip",
		"why": "Il chip è il cervello: riceve i tuoi comandi e li manda alla scheda motore. Più è veloce, meno ritardo hanno spinta e freno in gara."},
	{"id": "sensors", "tab": "montaggio", "cat": "sensore", "title": "Sensori (facoltativo)", "optional": true,
		"why": "I sensori danno informazioni al chip: velocità delle ruote, salti, curve in arrivo. Ogni sensore collegato bene aiuta in gara. Puoi saltare questo passo."},
	{"id": "w_bat_sw", "tab": "cablaggio", "keys": ["$bat.p", "$sw.a"], "title": "Cavo: batteria + → interruttore IN",
		"why": "La corrente esce dal polo + della batteria e passa per l'interruttore. Trascina dal morsetto + della batteria al morsetto IN dell'interruttore."},
	{"id": "w_sw_vin", "tab": "cablaggio", "keys": ["$sw.b", "$esc.vin"], "title": "Cavo: interruttore OUT → VIN scheda",
		"why": "Dall'interruttore la corrente va all'ingresso VIN della scheda motore. Così, spegnendo l'interruttore, si spegne tutto."},
	{"id": "w_gnd", "tab": "cablaggio", "keys": ["$bat.n", "$esc.gnd"], "title": "Cavo: batteria − → GND scheda",
		"why": "Ogni circuito deve chiudersi: il negativo della batteria va al GND (massa) della scheda. Senza, la corrente non circola."},
	{"id": "w_motor", "tab": "cablaggio", "keys": ["$esc.mp", "motor.mp", "$esc.mn", "motor.mn"], "title": "Cavi: scheda M+/M− → motore",
		"why": "Le uscite M+ e M− della scheda alimentano il motore. Se le inverti il motore gira al contrario e la macchina va in retromarcia!"},
	{"id": "w_chip_pwr", "tab": "cablaggio", "keys": ["chip.vcc", "$esc.v5", "chip.gnd", "$esc.gnd"], "title": "Cavi: alimenta il chip",
		"why": "Il chip vuole 3–5 V. Se la scheda motore ha l'uscita 5V collega VCC lì; altrimenti al + della batteria, ma solo se la tensione è adatta. Poi GND del chip al GND: le masse devono essere in comune."},
	{"id": "w_pwm", "tab": "cablaggio", "keys": ["chip.pwm", "$esc.sig"], "title": "Cavo: PWM chip → SIG scheda",
		"why": "Il PWM è il segnale di comando: il chip accende e spegne velocissimo l'uscita e la scheda dosa la potenza del motore di conseguenza."},
	{"id": "w_sensors", "tab": "cablaggio", "keys": [], "title": "Cavi dei sensori (facoltativo)", "optional": true,
		"why": "Ogni sensore ha VCC (alimentazione 5 V), GND (massa) e OUT (segnale) da portare a S1 o S2 del chip."},
	{"id": "verify", "tab": "cablaggio", "keys": [], "title": "Verifica il circuito",
		"why": "Premi «Verifica circuito»: il tester controlla polarità, tensioni e correnti. Se qualcosa non va ti dice cosa e dove."},
	{"id": "body", "tab": "carrozzeria", "cat": "carrozzeria", "title": "Monta la carrozzeria",
		"why": "La carrozzeria decide l'aerodinamica: una forma affilata va più forte in rettilineo, una con carico (e magari un alettone) tiene meglio in curva. Puoi scegliere anche il colore."},
	{"id": "bench", "tab": "analisi", "keys": [], "title": "Prova al banco a rulli",
		"why": "Metti la macchina sui rulli e guarda velocità, accelerazione e consumo prima di andare in pista. Apri «Banco a rulli» e premi «Avvia prova»."},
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
