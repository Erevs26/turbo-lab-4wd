extends RefCounted
## Mastro Volt, il meccanico dell'officina: guarda la macchina e dà consigli con parole semplici.
## I problemi non bloccano mai la gara (tranne pezzi mancanti o peso oltre il limite):
## diventano consigli qui e effetti veri in pista.

const G = preload("res://scripts/game.gd")
const BL = preload("res://scripts/build_logic.gd")
const Catalog = preload("res://scripts/catalog.gd")
const Tracks = preload("res://scripts/tracks.gd")

const NAME := "Mastro Volt"
const ORDER := {"bad": 0, "warn": 1, "ok": 2}


## Consigli sulla macchina: [{level, text, fix, mounts}], dal più grave.
## track: pista scelta ("random" = a sorpresa, "" = non considerare la pista).
static func tips(build: Dictionary, track := "") -> Array:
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
			"text": "Pesa %d grammi, ma il massimo è %d. Così non puoi correre!" % [int(weight), int(Catalog.WEIGHT_LIMIT)],
			"fix": "Togli qualcosa di pesante: le pile stilo pesano molto più di una LiPo."})
	elif weight > Catalog.WEIGHT_LIMIT * 0.93:
		out.append({"level": "warn", "mounts": [bat],
			"text": "Sei quasi al peso massimo (%d grammi su %d): una macchina pesante parte piano." % [int(weight), int(Catalog.WEIGHT_LIMIT)],
			"fix": "Una batteria più leggera ti fa scattare di più."})
	var rf: float = info["rear_frac"]
	if rf < 0.45:
		out.append({"level": "warn", "mounts": [bat],
			"text": "Troppo peso davanti: in curva la macchina tira dritto.",
			"fix": "Sposta la batteria al centro o dietro."})
	elif rf > 0.65:
		out.append({"level": "warn", "mounts": [bat, "motor"],
			"text": "Troppo peso dietro: sui salti si impenna come un cavallo.",
			"fix": "Sposta la batteria più avanti."})
	if float(st["top"]) - float(st["grip"]) > 35.0:
		out.append({"level": "warn", "mounts": ["wheel_rl", "roller_fl", "wing"],
			"text": "Va velocissima ma tiene poco in curva: rischi di volare fuori.",
			"fix": "Gomme morbide, rullini più grandi o un alettone."})
	if float(st["stab"]) < 30.0:
		out.append({"level": "warn", "mounts": ["damper_l", "body"],
			"text": "Balla parecchio sui salti e sui dossi.",
			"fix": "Monta gli smorzatori e tieni i pezzi pesanti in basso."})
	if float(st["autonomy"]) < 25.0:
		out.append({"level": "warn", "mounts": [bat, "motor"],
			"text": "La batteria è piccola per questo motore: arriverai al traguardo quasi scarico.",
			"fix": "Una batteria con più mAh, oppure usa meno la spinta."})
	var M := BL.mounted(build, "motor")
	var G := BL.mounted(build, "gear")
	if not M.is_empty() and not G.is_empty():
		if float(M["kv"]) >= 5200.0 and float(G["ratio"]) >= 5.0:
			out.append({"level": "ok", "mounts": ["gear", "motor"],
				"text": "Motore veloce con ingranaggi corti: parte a razzo, ma in rettilineo non va oltre.",
				"fix": "Prova il rapporto 3,5:1."})
		elif float(M["kv"]) <= 2700.0 and float(G["ratio"]) <= 3.6:
			out.append({"level": "ok", "mounts": ["gear", "motor"],
				"text": "Motore tranquillo con ingranaggi lunghi: dopo le curve fatica a ripartire.",
				"fix": "Il rapporto 5:1 gli dà più spinta."})
	if float(info["fit_ratio"]) > 1.05:
		out.append({"level": "ok", "mounts": ["body"],
			"text": "La carrozzeria si è gonfiata per coprire pezzi alti: frena un po' l'aria.",
			"fix": "Usa pezzi più bassi o una carrozzeria più larga."})
	if circ["sensors"].is_empty():
		out.append({"level": "ok", "mounts": ["sensor_front"],
			"text": "Non hai sensori: il chip guida a occhi chiusi.",
			"fix": "Un sensore di curva o un giroscopio aiutano in gara."})
	if track != "":
		out.append_array(track_tips(st, track))
	if out.is_empty():
		out.append({"level": "ok", "mounts": [], "text": "La macchina è equilibrata. Bel lavoro, pilota!", "fix": ""})
	_sort(out)
	return out


## Consigli per la pista scelta: ogni pista chiede qualcosa di diverso.
static func track_tips(st: Dictionary, track: String) -> Array:
	var out := []
	var needs: Array = Tracks.NEEDS.get(track, [])
	var tname := Tracks.track_name(track)
	var all_ok := true
	for nd in needs:
		var have := int(st.get(nd[0], 0))
		if have < int(nd[1]):
			all_ok = false
			out.append({"level": "warn", "mounts": [], "track": true,
				"text": "%s: %s, serve più %s (ne hai %d, ne servono %d)." % [tname, nd[2], G.STAT_NAMES[nd[0]], have, int(nd[1])],
				"fix": "Prova con " + nd[3] + "."})
	if all_ok and not needs.is_empty():
		out.append({"level": "ok", "mounts": [], "track": true, "text": "Per %s la macchina è adatta!" % tname, "fix": ""})
	return out


static func _sort(arr: Array) -> void:
	arr.sort_custom(func(a, b): return ORDER[a["level"]] < ORDER[b["level"]])


static func worst(tip_list: Array) -> String:
	var w := "ok"
	for tp in tip_list:
		if tp["level"] == "bad" or (tp["level"] == "warn" and w == "ok"):
			w = tp["level"]
	return w


static func icon(level: String) -> String:
	match level:
		"bad":
			return "[color=#d43c3c]● GRAVE[/color]"
		"warn":
			return "[color=#e0a000]● ATTENZIONE[/color]"
	return "[color=#1f9d4a]● IDEA[/color]"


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
			s += "%s\n%s" % [icon(t["level"]), t["text"]]
			if t["fix"] != "":
				s += "\n[i]► %s[/i]" % t["fix"]
			s += "\n"
		if not (t["mounts"] as Array).is_empty() and t["level"] != "ok":
			s += "[url=tip_%d][color=#2a6fb0][u]Mostrami dove[/u][/color][/url]\n" % i
		s += "\n"
		n += 1
	return G.it(s)


## Frase breve per il fumetto.
static func short(t: Dictionary) -> String:
	if t["fix"] != "" and t["level"] != "ok":
		return G.it(t["text"] + " " + t["fix"])
	return G.it(t["text"])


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


## Confronto prima/dopo per il pezzo che il giocatore sta guardando.
## Ritorna {deltas: [[statistica, prima, dopo]], weight: [prima, dopo], new_bad: [consigli], fixed: [consigli], mood, say}.
static func compare(before: Dictionary, after: Dictionary, part: Dictionary) -> Dictionary:
	var res := {"deltas": [], "weight": [0.0, 0.0], "new_bad": [], "fixed": [], "mood": "think", "say": ""}
	if BL.chassis(after).is_empty():
		return res
	var full_b := BL.missing(before).is_empty()
	var full_a := BL.missing(after).is_empty()
	var ib := BL.compute(before)
	var ia := BL.compute(after)
	res["weight"] = [float(ib["weight"]), float(ia["weight"])]
	if full_a:
		for k in G.STAT_KEYS:
			var a := int(ia["stats"][k])
			var b := int(ib["stats"][k]) if full_b else a
			res["deltas"].append([k, b, a])
	var tb := tips(before)
	var ta := tips(after)
	var tb_texts := []
	for t in tb:
		tb_texts.append(t["text"])
	var ta_texts := []
	for t in ta:
		ta_texts.append(t["text"])
		if t["level"] != "ok" and not tb_texts.has(t["text"]):
			res["new_bad"].append(t)
	for t in tb:
		if t["level"] != "ok" and not ta_texts.has(t["text"]):
			res["fixed"].append(t)
	var nm: String = part["name"]
	if not res["new_bad"].is_empty():
		var nb: Dictionary = res["new_bad"][0]
		res["mood"] = "bad" if nb["level"] == "bad" else "warn"
		res["say"] = G.it("Aspetta! Con il pezzo «%s»: %s" % [nm, nb["text"]])
	elif not res["fixed"].is_empty():
		res["mood"] = "happy"
		res["say"] = "Ottima idea! Il pezzo «%s» risolve un problema." % nm
	else:
		var best := ""
		var best_d := 0
		var worst_k := ""
		var worst_d := 0
		for d in res["deltas"]:
			var dd: int = d[2] - d[1]
			if dd > best_d:
				best_d = dd
				best = d[0]
			if dd < worst_d:
				worst_d = dd
				worst_k = d[0]
		if best != "" and worst_k != "":
			res["say"] = "Con questo pezzo guadagni %s ma perdi %s. Scegli tu!" % [G.STAT_NAMES[best], G.STAT_NAMES[worst_k]]
		elif best != "":
			res["mood"] = "happy"
			res["say"] = "Buona scelta: più %s!" % G.STAT_NAMES[best]
		elif worst_k != "":
			res["mood"] = "warn"
			res["say"] = "Mmh, con questo pezzo perdi %s." % G.STAT_NAMES[worst_k]
		else:
			res["say"] = "Tocca il cerchio verde sulla macchina per montarlo."
	return res


## Commento dopo la prova sul rullo. Ritorna [testo, umore].
static func bench_comment(r: Dictionary) -> Array:
	if r.get("motor_burned", false):
		return ["Fumo! Il motore si è bruciato: la batteria ha troppi volt per lui. Per fortuna era solo una prova: in gara la macchina si sarebbe fermata.", "bad"]
	if r.get("esc_burned", false):
		return ["La scheda motore si è bruciata! La batteria è troppo forte per lei: scegline una che regga più volt.", "bad"]
	var lines := []
	var mood := "happy"
	if int(r.get("overheat", 0)) > 0:
		lines.append("La scheda si è scaldata troppo ed è andata in protezione: serve una scheda più forte.")
		mood = "warn"
	if int(r.get("glitch", 0)) > 0:
		lines.append("Il chip si è bloccato %d volte: gli serve una scheda con uscita 5 V." % int(r["glitch"]))
		mood = "warn"
	if float(r.get("batt_end", 1.0)) < 0.15:
		lines.append("A fine gara la batteria sarebbe quasi vuota.")
		mood = "warn"
	var head := "Velocità massima: %d km orari." % roundi(float(r.get("vmax", 0.0)))
	if lines.is_empty():
		return [head + " Tutto perfetto: nessun guasto. Si va in pista!", "happy"]
	return [head + " " + " ".join(lines), mood]


## Commento dopo la gara, in base a quello che è successo alla macchina del giocatore.
static func debrief(car, place: int, total: int) -> String:
	var lines := []
	var ev: Dictionary = car.events
	if ev.get("motor_burned", false):
		lines.append("Il motore si è bruciato: troppi volt per lui. Motore e batteria devono avere gli stessi volt.")
	if ev.get("esc_burned", false):
		lines.append("La scheda motore si è bruciata: la batteria era troppo forte per lei.")
	if int(ev.get("overheat", 0)) > 0:
		lines.append("La scheda si è scaldata troppo %d volte: monta una scheda più forte." % int(ev["overheat"]))
	if int(ev.get("glitch", 0)) > 0:
		lines.append("Il chip si è bloccato %d volte: gli serve una scheda con uscita 5 V." % int(ev["glitch"]))
	if int(ev.get("out_curve", 0)) > 0:
		var nc := int(ev["out_curve"])
		lines.append("Sei uscito in curva %s: frena quando la barra del rischio diventa gialla, o monta gomme più morbide." % ("una volta" if nc == 1 else "%d volte" % nc))
	if int(ev.get("out_jump", 0)) > 0:
		lines.append("Atterraggi sbagliati: %d. Rallenta prima dei salti o monta gli smorzatori." % int(ev["out_jump"]))
	if int(ev.get("out_loop", 0)) > 0:
		lines.append("Sei caduto nel giro della morte: arrivaci col TURBO, senza frenare. Un motore con più giri aiuta.")
	if int(ev.get("out_bridge_slow", 0)) + int(ev.get("out_slow", 0)) > 0:
		lines.append("Sul ponte eri troppo piano: non frenare in salita.")
	if int(ev.get("out_gap", 0)) > 0:
		lines.append("Hai sbattuto in un varco %d volte: aspetta di essere sulle strisce verdi e bianche, poi scorri il dito." % int(ev["out_gap"]))
	if int(ev.get("out_bridge_fast", 0)) > 0:
		lines.append("Sul ponte eri troppo forte e sei volato via: frena un po' prima della salita, o monta gli smorzatori.")
	if int(ev.get("out_wobble", 0)) > 0:
		lines.append("La macchina ha perso la stabilità: non cambiare corsia due volte di fila e non sbattere contro i muri.")
	elif int(ev.get("wall", 0)) >= 2:
		lines.append("Hai sbattuto contro il muro %d volte: si cambia corsia solo nella zona arancione senza muri." % int(ev["wall"]))
	if int(ev.get("bump", 0)) >= 2:
		lines.append("Sui dossi andavi troppo forte e la macchina saltellava: lascia il TURBO prima dei dossi, o monta gli smorzatori.")
	if int(ev.get("crash", 0)) > 0:
		lines.append("Scontro all'incrocio: quando vedi il cartello, guarda se arriva qualcuno e frena.")
	if car.battery < 0.12 and car.finish_time > 0.0:
		lines.append("Sei arrivato con la batteria quasi a zero: serve una batteria più grande o meno spinta.")
	elif car.battery > 0.6 and car.finish_time > 0.0 and place > 1:
		lines.append("Ti è avanzata tanta batteria: potevi usare di più la spinta.")
	if lines.is_empty():
		if place == 1:
			lines.append("Gara perfetta! La macchina ha girato come un orologio.")
		else:
			lines.append("Macchina a posto, nessun guasto. Per arrivare primo serve più velocità in rettilineo.")
	return G.it("\n".join(lines.slice(0, 3)))
