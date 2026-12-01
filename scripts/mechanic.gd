extends RefCounted
## Mastro Volt, il meccanico dell'officina: guarda la macchina e dà consigli.
## I problemi non bloccano mai la gara (tranne pezzi mancanti o peso oltre il limite):
## diventano consigli qui e effetti veri in pista.

const BL = preload("res://scripts/build_logic.gd")
const Catalog = preload("res://scripts/catalog.gd")

const NAME := "Mastro Volt"
const ORDER := {"bad": 0, "warn": 1, "ok": 2}


## Consigli sulla macchina: [{level, text, fix, mounts}], dal più grave.
static func tips(build: Dictionary) -> Array:
	var out := []
	if BL.chassis(build).is_empty():
		return out
	var miss := BL.missing(build)
	var circ := BL.check_circuit(build)
	for w in circ["warnings"]:
		out.append({"level": w.get("level", "warn"), "text": w["text"], "fix": w.get("fix", ""), "mounts": w.get("mounts", [w.get("mount", "")])})
	if not miss.is_empty():
		_sort(out)
		return out
	var info := BL.compute(build, circ)
	var st: Dictionary = info["stats"]
	var bat := BL.find_mount_of_type(build, "battery")
	var weight: float = info["weight"]
	if weight > Catalog.WEIGHT_LIMIT:
		out.append({"level": "bad", "mounts": [bat, "body"],
			"text": "Pesa %d g: il regolamento ne permette %d. Così non ti fanno correre." % [int(weight), int(Catalog.WEIGHT_LIMIT)],
			"fix": "Togli qualcosa di pesante: le pile stilo pesano molto più di una LiPo."})
	elif weight > Catalog.WEIGHT_LIMIT * 0.93:
		out.append({"level": "warn", "mounts": [bat],
			"text": "Sei quasi al limite di peso (%d g su %d): ogni grammo rallenta in accelerazione." % [int(weight), int(Catalog.WEIGHT_LIMIT)],
			"fix": "Una batteria più leggera ti dà spinta gratis."})
	var rf: float = info["rear_frac"]
	if rf < 0.45:
		out.append({"level": "warn", "mounts": [bat],
			"text": "Troppo peso davanti: le ruote dietro spingono poco e in curva la macchina tira dritto.",
			"fix": "Sposta la batteria al centro o dietro."})
	elif rf > 0.65:
		out.append({"level": "warn", "mounts": [bat, "motor"],
			"text": "Troppo peso dietro: sui salti la macchina si impenna e atterra male.",
			"fix": "Sposta la batteria più avanti."})
	if float(st["top"]) - float(st["grip"]) > 35.0:
		out.append({"level": "warn", "mounts": ["wheel_rl", "roller_fl", "wing"],
			"text": "Tanta velocità e poca tenuta: nelle curve strette rischi di volare fuori.",
			"fix": "Gomme più morbide, rullini su cuscinetto o un alettone che schiacci a terra."})
	if float(st["stab"]) < 30.0:
		out.append({"level": "warn", "mounts": ["damper_l", "body"],
			"text": "Poco stabile: sui salti e sui dossi balla parecchio.",
			"fix": "Monta gli smorzatori e tieni i pezzi pesanti in basso."})
	if float(st["autonomy"]) < 25.0:
		out.append({"level": "warn", "mounts": [bat, "motor"],
			"text": "La batteria è piccola per questo motore: arriverai al traguardo quasi scarico.",
			"fix": "Più mAh, oppure usa meno la spinta."})
	var M := BL.mounted(build, "motor")
	var G := BL.mounted(build, "gear")
	if not M.is_empty() and not G.is_empty():
		if float(M["kv"]) >= 5200.0 and float(G["ratio"]) >= 5.0:
			out.append({"level": "ok", "mounts": ["gear", "motor"],
				"text": "Motore da tanti giri con un rapporto corto: scatta, ma arriva subito al limite in rettilineo.",
				"fix": "Prova un rapporto più lungo (3,5:1)."})
		elif float(M["kv"]) <= 2700.0 and float(G["ratio"]) <= 3.6:
			out.append({"level": "ok", "mounts": ["gear", "motor"],
				"text": "Motore tranquillo con un rapporto lungo: in uscita di curva fatica a riprendere.",
				"fix": "Un rapporto più corto (5:1) gli dà più spinta."})
	if float(info["fit_ratio"]) > 1.05:
		out.append({"level": "ok", "mounts": ["body"],
			"text": "La carrozzeria si è gonfiata per coprire pezzi alti: offre più resistenza all'aria.",
			"fix": "Pezzi più bassi o una carrozzeria più larga."})
	if circ["sensors"].is_empty():
		out.append({"level": "ok", "mounts": ["sensor_front"],
			"text": "Nessun sensore: il chip guida alla cieca.",
			"fix": "Un sensore di curva o un giroscopio aiutano in gara."})
	if out.is_empty():
		out.append({"level": "ok", "mounts": [], "text": "La macchina è equilibrata. Bel lavoro, pilota!", "fix": ""})
	_sort(out)
	return out


static func _sort(arr: Array) -> void:
	arr.sort_custom(func(a, b): return ORDER[a["level"]] < ORDER[b["level"]])


static func icon(level: String) -> String:
	match level:
		"bad":
			return "[color=#d43c3c]●[/color]"
		"warn":
			return "[color=#e0a000]●[/color]"
	return "[color=#1f9d4a]●[/color]"


## Testo dei consigli per il pannello dell'officina, secondo il livello.
static func bbcode(tip_list: Array, level: String, max_n := 4) -> String:
	if level == "ingegnere":
		return "[color=#6b7a8c]Mastro Volt ti guarda lavorare in silenzio: ti dirà cosa pensa dopo la gara.[/color]"
	var s := ""
	var n := 0
	for i in tip_list.size():
		if n >= max_n:
			break
		var t: Dictionary = tip_list[i]
		if level == "tecnico":
			s += "%s %s\n" % [icon(t["level"]), _hint(t)]
		else:
			s += "%s %s" % [icon(t["level"]), t["text"]]
			if t["fix"] != "":
				s += "\n   [i]%s[/i]" % t["fix"]
			s += "\n"
		if not (t["mounts"] as Array).is_empty():
			s += "   [url=tip_%d][color=#2a6fb0]Mostrami ►[/color][/url]\n" % i
		n += 1
	return s


static func _hint(t: Dictionary) -> String:
	match t["level"]:
		"bad":
			return "Qui c'è qualcosa di serio… " + _first_sentence(t["text"])
		"warn":
			return "Occhio: " + _first_sentence(t["text"]).to_lower()
	return _first_sentence(t["text"])


static func _first_sentence(s: String) -> String:
	var i := s.find(":")
	return s.substr(0, i) + "." if i > 0 else s


## Commento dopo la gara, in base a quello che è successo alla macchina del giocatore.
static func debrief(car, place: int, total: int) -> String:
	var lines := []
	var ev: Dictionary = car.events
	if ev.get("motor_burned", false):
		lines.append("Il motore si è bruciato: troppa tensione per lui. Abbina motore e batteria con gli stessi volt.")
	if ev.get("esc_burned", false):
		lines.append("La scheda motore è bruciata: la batteria era troppo forte per lei.")
	if int(ev.get("overheat", 0)) > 0:
		lines.append("La scheda è andata in protezione per il caldo %d volte: le serve più corrente, monta una scheda più forte." % int(ev["overheat"]))
	if int(ev.get("glitch", 0)) > 0:
		lines.append("Il chip si è bloccato %d volte: senza uscita 5 V non è alimentato bene." % int(ev["glitch"]))
	if int(ev.get("out_curve", 0)) > 0:
		var nc := int(ev["out_curve"])
		lines.append("Sei uscito in curva %s: frena prima quando la barra del rischio diventa gialla, o monta gomme più morbide." % ("una volta" if nc == 1 else "%d volte" % nc))
	if int(ev.get("out_jump", 0)) > 0:
		lines.append("Atterraggi sbagliati: %d. Rallenta prima dei salti o monta gli smorzatori." % int(ev["out_jump"]))
	if car.battery < 0.12 and car.finish_time > 0.0:
		lines.append("Sei arrivato con la batteria quasi a zero: più mAh o meno spinta.")
	elif car.battery > 0.6 and car.finish_time > 0.0 and place > 1:
		lines.append("Ti è avanzata tanta batteria: potevi usare di più la spinta.")
	if lines.is_empty():
		if place == 1:
			lines.append("Gara perfetta! La macchina ha girato come un orologio.")
		else:
			lines.append("Macchina a posto, nessun guasto. Per guadagnare posizioni lavora sulla velocità in rettilineo.")
	return "\n".join(lines.slice(0, 3))
