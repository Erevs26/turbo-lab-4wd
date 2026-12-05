extends Node
## Stato globale: macchina costruita, livello di difficoltà, salvataggio, tema e comandi.

const BL = preload("res://scripts/build_logic.gd")
const Profile = preload("res://scripts/profile.gd")
const Challenges = preload("res://scripts/challenges.gd")
const GD = preload("res://scripts/garage_data.gd")
const Skills = preload("res://scripts/skills.gd")

## Nome speciale per le prove: chi si registra così ha tutto sbloccato (maiuscole esatte).
const ADMIN_NAME := "ItacaLite"

const SAVE_PATH := "user://save_v2.json"
const SLOT_COUNT := 4
const STAT_KEYS := ["top", "accel", "grip", "stab", "autonomy", "react", "rob", "brake"]
const STAT_NAMES := {
	"top": "Velocità",
	"accel": "Scatto",
	"grip": "Curve",
	"stab": "Stabilità",
	"autonomy": "Batteria",
	"react": "Riflessi",
	"rob": "Robustezza",
	"brake": "Frenata",
}
const STYLES := {
	"freccia": {"name": "Freccia", "short": "FULMINE", "special": "SCIA FULMINE", "desc": "Velocità pura sui rettilinei",
		"move": "Scatto lampo: velocissima per 3 secondi"},
	"artiglio": {"name": "Artiglio", "short": "MORSA", "special": "MORSA", "desc": "Re delle curve",
		"move": "Le gomme si aggrappano: curve a tutta per 4 secondi"},
	"montagna": {"name": "Montagna", "short": "FALCO", "special": "SALTO DEL FALCO", "desc": "Stabile su salti, ponti e salite",
		"move": "Balzo sopra le altre macchine, poi ponti e giri sicuri"},
	"maratona": {"name": "Maratona", "short": "RICARICA", "special": "SECONDA CARICA", "desc": "Non si scarica mai",
		"move": "Batteria ricaricata e niente consumo per 4 secondi"},
}
const LEVELS := {
	"apprendista": {"name": "Apprendista", "desc": "Manuale guidato passo per passo"},
	"tecnico": {"name": "Tecnico", "desc": "Montaggio libero con controlli"},
	"ingegnere": {"name": "Ingegnere", "desc": "Nessun aiuto: scopri gli errori al banco"},
}

var build: Dictionary = BL.new_build()
var body_color := Color("ff8a1f")
var level := "apprendista"
var tutorial_done := false   # montaggio guidato del manuale finito
## Tutorial con Mastro Volt: "garage" giro del garage, "pc" regalo del PC e negozio,
## "build" prima macchina in officina, "race" pista di prova, "menu" torneo e amici, "done" finito.
var tut_step := "done"
var bench_done := false
var skipped_steps: Array = []
var credits := 0
var slots: Array = []        # 4 posti auto (si sbloccano piano piano, vedi garage_data.gd): {"build", "color", "finish", "livery"}
var body_finish := "lucido"
var body_gfx := true         # grafica di serie stampata sulla scocca
var livery: Array = []       # adesivi della macchina in uso (vedi look.gd)
var story_done := 0          # capitoli della Storia completati
# profilo del giocatore
var player_name := ""        # vuoto: al primo avvio si chiede il nome
var avatar := 0              # icona del profilo (colore del casco)
var xp := 0                  # esperienza totale (il livello si calcola da qui)
var tier := 0                # grado del torneo (0 = Legno ... 8 = CAMPIONE)
var trophies := 0            # trofei del torneo
# stagioni del torneo (una al mese, vedi seasons.gd)
var season := ""             # stagione in corso "AAAA-MM"
var season_races := 0        # tornei corsi in questa stagione
var cups := {}               # trofei di fine stagione: {id del grado: quante volte}
var season_log: Array = []   # stagioni finite: [{"season", "tier", "rank"}]
var season_prize := {}       # premio appena dato (il menu lo mostra una volta)
var best_times := {}         # record per pista: {id: {"race": secondi gara intera, "lap": secondi giro migliore}}
var stats := {}              # gare, vittorie, podi... per obiettivi e sfide
var daily := {}              # sfide del giorno: {"key", "prog", "claimed"}
var weekly := {}             # sfide della settimana
var ach_claimed: Array = []  # obiettivi già riscossi
var owned: Array = []        # oggetti comprati al negozio
var garage := {}             # officina: livelli, lavori, boost, ricambi, arredi, skin (garage_data.gd)
var track_skin := ""         # skin delle piste in uso ("" = originale)
var news_seen := ""          # ultima versione di cui si sono lette le novità (megafono del menu)
var skills := {"lv": {}, "sel": ["ricarica"]}   # mosse speciali: livelli e mossa scelta (skills.gd)
var events_won: Array = []   # eventi già vinti (il premio speciale si prende una volta sola)
var mode := "free"           # "free" amichevole, "story", "ranked" torneo a gradi
var mode_data := {}          # stato della modalità (capitolo, gare del torneo, punti)
var active_slot := 0
var track_choice := "random"  # id della pista o "random"
var race_track := ""          # pista della gara in corso
var music_on := true
var sfx_on := true
var notify_on := false       # notifiche sul telefono (fine lavori in officina): le accende il giocatore
var music_vol := 0.8         # 0..1
var sfx_vol := 0.8
# grafica: "alta", "media", "bassa" o "custom" (scelte una per una)
var gfx_preset := "alta"
var gfx := GFX_PRESETS["alta"].duplicate()

const GFX_PRESETS := {
	"alta": {"shadows": true, "reflections": true, "ssao": true, "glow": true, "aa": true, "scale": 1.0},
	"media": {"shadows": true, "reflections": false, "ssao": true, "glow": true, "aa": true, "scale": 0.85},
	"bassa": {"shadows": false, "reflections": false, "ssao": false, "glow": false, "aa": false, "scale": 0.7},
}
const GFX_NAMES := {
	"shadows": ["Ombre", "Ombre di macchine e oggetti"],
	"reflections": ["Riflessi", "Riflessi sul pavimento lucido"],
	"ssao": ["Ombre di contatto", "Angoli e fessure più profondi"],
	"glow": ["Bagliore", "Luci, fari e fiamme che brillano"],
	"aa": ["Bordi lisci", "Antialiasing: niente scalette"],
}

var body_colors: Array[Color] = [
	Color("ff8a1f"), Color("ffd23f"), Color("e53935"), Color("8e44ad"),
	Color("1e88e5"), Color("2ecc71"), Color("f5f5f5"), Color("263238"),
]
var _theme: Theme
var _light_theme: Theme

const DragScroll = preload("res://scripts/drag_scroll.gd")


func _ready() -> void:
	_setup_input()
	load_game()
	GD.notify_sync.call_deferred()   # rimette la notifica dei lavori (es. dopo un aggiornamento)
	season_prize = load("res://scripts/seasons.gd").check()
	apply_audio()
	get_tree().node_added.connect(_on_node_added)
	apply_gfx.call_deferred()
	_build_cover()
	# Foto di prova: -- --shot=C:/percorso/foto.png [--shot-delay=3]
	var shot := ""
	var delay := 2.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot = a.substr(7)
		elif a.begins_with("--shot-delay="):
			delay = float(a.substr(13))
	if shot != "":
		_take_shot.call_deferred(shot, delay)


## Canali audio separati per musica ed effetti, regolati dalle impostazioni del menu.
func apply_audio() -> void:
	for q in [["Musica", music_on, music_vol], ["Effetti", sfx_on, sfx_vol]]:
		var i := AudioServer.get_bus_index(q[0])
		if i < 0:
			AudioServer.add_bus()
			i = AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, q[0])
		AudioServer.set_bus_mute(i, not q[1] or q[2] <= 0.0)
		AudioServer.set_bus_volume_db(i, linear_to_db(maxf(q[2], 0.001) / 0.8))


# ---------------------------------------------------------------- grafica

## Sceglie un livello di grafica già pronto (alta, media, bassa).
func set_gfx_preset(id: String) -> void:
	if not GFX_PRESETS.has(id):
		return
	gfx_preset = id
	gfx = GFX_PRESETS[id].duplicate()
	apply_gfx()


## Cambia una sola voce della grafica: il livello diventa "personalizzata".
func set_gfx(key: String, value) -> void:
	gfx[key] = value
	gfx_preset = "custom"
	for id in GFX_PRESETS:
		if GFX_PRESETS[id] == gfx:
			gfx_preset = id
	apply_gfx()


## Riapplica la grafica a tutto quello che c'è già in scena.
func apply_gfx() -> void:
	_tune_tree(get_tree().root)


func _tune_tree(n: Node) -> void:
	_tune(n)
	for c in n.get_children():
		_tune_tree(c)


## Ogni viewport, luce e ambiente che entra in scena prende le impostazioni grafiche:
## così le schermate non devono saperne niente.
func _on_node_added(n: Node) -> void:
	if n is ScrollContainer and not n.has_meta("drag_scroll"):
		# tutte le liste scorrono col dito, anche sopra i pulsanti
		n.set_meta("drag_scroll", true)
		n.add_child(DragScroll.new(), false, Node.INTERNAL_MODE_BACK)
		return
	if n is SubViewport or n is Light3D or n is WorldEnvironment:
		# rimandato: le schermate impostano le proprietà anche dopo add_child
		_tune.call_deferred(n)


func _tune(n) -> void:
	if not is_instance_valid(n):
		return
	if n is SubViewport:
		var vp := n as SubViewport
		if not vp.has_meta("msaa0"):
			vp.set_meta("msaa0", vp.msaa_3d)
		vp.msaa_3d = vp.get_meta("msaa0") if gfx["aa"] else Viewport.MSAA_DISABLED
		vp.scaling_3d_scale = float(gfx["scale"])
	elif n is Light3D:
		var l := n as Light3D
		if not l.has_meta("shadow0"):
			l.set_meta("shadow0", l.shadow_enabled)
		l.shadow_enabled = bool(l.get_meta("shadow0")) and gfx["shadows"]
	elif n is WorldEnvironment:
		var e: Environment = (n as WorldEnvironment).environment
		if e == null:
			return
		if not e.has_meta("ssr0"):
			e.set_meta("ssr0", e.ssr_enabled)
			e.set_meta("ssao0", e.ssao_enabled)
			e.set_meta("glow0", e.glow_enabled)
		e.ssr_enabled = bool(e.get_meta("ssr0")) and gfx["reflections"]
		e.ssao_enabled = bool(e.get_meta("ssao0")) and gfx["ssao"]
		e.glow_enabled = bool(e.get_meta("glow0")) and gfx["glow"]
	elif n == get_tree().root:
		var w := n as Window
		if not w.has_meta("msaa0"):
			w.set_meta("msaa0", w.msaa_3d)
		w.msaa_3d = w.get_meta("msaa0") if gfx["aa"] else Viewport.MSAA_DISABLED
		w.scaling_3d_scale = float(gfx["scale"])


# ---------------------------------------------------------------- cambio di schermata

var _cover: ColorRect
var _going := false


## Velo scuro sopra tutto: copre il caricamento e i primi fotogrammi delle viste 3D, che
## nascono nere (una SubViewport si disegna solo dal fotogramma dopo).
func _build_cover() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	_cover = ColorRect.new()
	_cover.color = Color("0b0e13")
	_cover.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_cover)
	_uncover()


func _uncover() -> void:
	for i in 4:
		await get_tree().process_frame
	var tw := create_tween()
	tw.tween_property(_cover, "modulate:a", 0.0, 0.22)
	await tw.finished
	_cover.visible = false
	_going = false


## Passa a un'altra schermata con una breve dissolvenza. Da usare al posto di change_scene_to_file.
func go(path: String) -> void:
	if _going:
		return
	_going = true
	_cover.visible = true
	_cover.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(_cover, "modulate:a", 1.0, 0.14)
	await tw.finished
	get_tree().change_scene_to_file(path)
	_uncover()


func _take_shot(path: String, delay: float) -> void:
	await get_tree().create_timer(delay).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("foto salvata: ", path)
	get_tree().quit()


func load_game() -> void:
	_init_slots()
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return
	var data = JSON.parse_string(f.get_as_text())
	if typeof(data) != TYPE_DICTIONARY:
		return
	var sl = data.get("slots", null)
	if typeof(sl) == TYPE_ARRAY:
		for i in mini(sl.size(), SLOT_COUNT):
			var s = sl[i]
			if typeof(s) != TYPE_DICTIONARY:
				continue
			var b = s.get("build", {})
			if typeof(b) == TYPE_DICTIONARY and b.has("mounts"):
				slots[i]["build"] = {"mounts": b["mounts"], "wires": b.get("wires", [])}
			slots[i]["color"] = str(s.get("color", slots[i]["color"]))
			slots[i]["finish"] = str(s.get("finish", "lucido"))
			slots[i]["gfx"] = bool(s.get("gfx", true))
			var lv = s.get("livery", [])
			slots[i]["livery"] = lv if typeof(lv) == TYPE_ARRAY else []
		active_slot = clampi(int(data.get("active_slot", 0)), 0, SLOT_COUNT - 1)
	else:
		# salvataggio vecchio con una sola macchina: diventa la macchina 1
		var b = data.get("build", {})
		if typeof(b) == TYPE_DICTIONARY and b.has("mounts"):
			slots[0]["build"] = {"mounts": b["mounts"], "wires": b.get("wires", [])}
		slots[0]["color"] = str(data.get("color", "ff8a1f"))
		active_slot = 0
	for s2 in slots:
		BL.auto_wire(s2["build"])
	_load_active()
	story_done = int(data.get("story_done", 0))
	tutorial_done = bool(data.get("tutorial_done", false))
	# niente più livelli di aiuto da scegliere: manuale guidato nel tutorial, poi montaggio libero
	# con Mastro Volt che parla solo quando lo chiami (i vecchi salvataggi "ingegnere" tornano qui)
	level = "tecnico" if tutorial_done else "apprendista"
	tut_step = str(data.get("tut", "done" if tutorial_done else "garage"))
	bench_done = bool(data.get("bench_done", false))
	skipped_steps = data.get("skipped", [])
	credits = int(data.get("credits", 0))
	player_name = str(data.get("name", ""))
	avatar = int(data.get("avatar", 0))
	xp = maxi(0, int(data.get("xp", 0)))
	tier = clampi(int(data.get("tier", 0)), 0, 8)
	trophies = maxi(0, int(data.get("trophies", 0)))
	season = str(data.get("season", ""))
	season_races = maxi(0, int(data.get("season_races", 0)))
	var cu = data.get("cups", {})
	cups = cu if typeof(cu) == TYPE_DICTIONARY else {}
	var sl2 = data.get("season_log", [])
	season_log = sl2 if typeof(sl2) == TYPE_ARRAY else []
	var bt = data.get("best_times", {})
	best_times = bt if typeof(bt) == TYPE_DICTIONARY else {}
	for k in ["stats", "daily", "weekly"]:
		var d = data.get(k, {})
		set(k, d if typeof(d) == TYPE_DICTIONARY else {})
	for k in ["ach_claimed", "owned"]:
		var a = data.get(k, [])
		set(k, a if typeof(a) == TYPE_ARRAY else [])
	var gg = data.get("garage", {})
	garage = GD.ensure(gg if typeof(gg) == TYPE_DICTIONARY else {})
	skills = Skills.ensure(data.get("skills", {}))
	GD.grant_mounted(slots)
	if not GD.slot_open(active_slot):
		_sync_active()
		active_slot = 0
		_load_active()
	track_skin = str(data.get("track_skin", ""))
	news_seen = str(data.get("news_seen", ""))
	events_won = data.get("events_won", [])
	track_choice = str(data.get("track", "random"))
	music_on = bool(data.get("music", true))
	sfx_on = bool(data.get("sfx", true))
	notify_on = bool(data.get("notify", false))
	music_vol = clampf(float(data.get("music_vol", 0.8)), 0.0, 1.0)
	sfx_vol = clampf(float(data.get("sfx_vol", 0.8)), 0.0, 1.0)
	gfx_preset = str(data.get("gfx_preset", "alta"))
	var g = data.get("gfx", {})
	if typeof(g) == TYPE_DICTIONARY:
		for k in gfx:
			if g.has(k):
				gfx[k] = float(g[k]) if k == "scale" else bool(g[k])
	if GFX_PRESETS.has(gfx_preset):
		gfx = GFX_PRESETS[gfx_preset].duplicate()
	if is_admin():
		apply_admin()



## Account per le prove (nome ADMIN_NAME, maiuscole esatte).
func is_admin() -> bool:
	return player_name == ADMIN_NAME


## Sblocca tutto: livelli, Storia, Torneo, officina al massimo, pezzi, arredi, skin, negozio e mosse al 5.
func apply_admin() -> void:
	var STORY: Array = load("res://scripts/modes.gd").STORY
	credits = maxi(credits, 999999)
	while Profile.level_of(xp) < 30:
		xp += Profile.need(Profile.level_of(xp))
	tier = 8
	story_done = maxi(story_done, STORY.size())
	tutorial_done = true
	tut_step = "done"
	level = "tecnico"
	garage = GD.ensure(garage)
	for id in GD.ORDER:
		garage["lv"][id] = GD.MAX_LV
	for cat in BL.Catalog.CATEGORIES:
		for p in BL.parts_in(str(cat["id"])):
			if not garage["parts"].has(p["id"]):
				garage["parts"].append(p["id"])
	for d in GD.DECOR:
		if not garage["decor"].has(d["id"]):
			garage["decor"].append(d["id"])
	for sk in GD.SKINS:
		if not garage["skins"].has(sk):
			garage["skins"].append(sk)
	garage["slot3"] = true
	garage["slot4"] = true
	var Shop = load("res://scripts/shop_items.gd")
	for it in Shop.ITEMS:
		if str(it["id"]) != "" and not owned.has(it["id"]):
			owned.append(it["id"])
	skills = Skills.ensure(skills)
	for id in Skills.ORDER:
		skills["lv"][id] = Skills.MAX_LV


func _init_slots() -> void:
	slots.clear()
	var defaults := ["ff8a1f", "1e88e5", "2ecc71", "e53935"]
	garage = GD.ensure({})
	for i in SLOT_COUNT:
		slots.append({"build": BL.new_build(), "color": defaults[i], "finish": "lucido", "livery": [], "gfx": true})
	active_slot = 0
	_load_active()


func _load_active() -> void:
	var s: Dictionary = slots[active_slot]
	build = s["build"]
	body_color = Color.html(s["color"])
	body_finish = str(s.get("finish", "lucido"))
	livery = s.get("livery", [])
	body_gfx = bool(s.get("gfx", true))


func _sync_active() -> void:
	if slots.is_empty():
		_init_slots()
	slots[active_slot]["build"] = build
	slots[active_slot]["color"] = body_color.to_html(false)
	slots[active_slot]["finish"] = body_finish
	slots[active_slot]["livery"] = livery
	slots[active_slot]["gfx"] = body_gfx


func save_game() -> void:
	_sync_active()
	if has_meta("no_save"):     # foto di prova: niente sul disco
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({
		"slots": slots, "active_slot": active_slot, "level": level,
		"tutorial_done": tutorial_done, "tut": tut_step, "bench_done": bench_done,
		"skipped": skipped_steps, "credits": credits, "track": track_choice, "music": music_on,
		"sfx": sfx_on, "notify": notify_on, "music_vol": music_vol, "sfx_vol": sfx_vol,
		"story_done": story_done, "gfx_preset": gfx_preset, "gfx": gfx,
		"name": player_name, "avatar": avatar, "xp": xp, "tier": tier, "trophies": trophies,
		"season": season, "season_races": season_races, "cups": cups, "season_log": season_log, "best_times": best_times,
		"stats": stats, "daily": daily, "weekly": weekly, "ach_claimed": ach_claimed,
		"owned": owned, "track_skin": track_skin, "garage": garage, "news_seen": news_seen,
		"events_won": events_won, "skills": skills,
	}))


## Macchina in uso: quella che si modifica in officina e che corre in gara.
func select_slot(i: int) -> void:
	_sync_active()
	active_slot = clampi(i, 0, SLOT_COUNT - 1)
	for s2 in slots:
		BL.auto_wire(s2["build"])
	_load_active()
	save_game()


## Ricomincia una macchina da capo: telaio vuoto, nessun pezzo e nessun cavo.
func reset_slot(i: int) -> void:
	_sync_active()
	slots[i]["build"] = BL.new_build()
	if i == active_slot:
		build = slots[i]["build"]
	save_game()


func slot_build(i: int) -> Dictionary:
	_sync_active()
	return slots[i]["build"]


## Aspetto della macchina in uso (finitura e adesivi) per PM.build_car.
func car_look() -> Dictionary:
	return {"finish": body_finish, "livery": livery, "gfx": body_gfx}


func slot_look(i: int) -> Dictionary:
	_sync_active()
	return {"finish": str(slots[i].get("finish", "lucido")), "livery": slots[i].get("livery", []), "gfx": bool(slots[i].get("gfx", true))}


func slot_color(i: int) -> Color:
	_sync_active()
	return Color.html(slots[i]["color"])


func add_credits(n: int) -> void:
	credits += n
	save_game()


func level_num() -> int:
	return Profile.level_of(xp)


## Fine di una gara: esperienza, statistiche e sfide. Restituisce {xp, level_before, level}.
func record_race(place: int, race_mode: String) -> Dictionary:
	var lv0 := level_num()
	var gain := Profile.xp_for_place(place)
	xp += gain
	Challenges.count("race")
	if place == 1:
		Challenges.count("win")
	if place <= 3:
		Challenges.count("podium")
	match race_mode:
		"ranked":
			Challenges.count("ranked")
		"story":
			Challenges.count("story")
		"free":
			Challenges.count("friendly")
	save_game()
	return {"xp": gain, "level_before": lv0, "level": level_num()}


## Aggiorna i record della pista. race_t < 0: gara non finita (o pista di prova, con meno giri).
## Restituisce cosa è migliorato: ["race", "lap"].
func record_times(track: String, race_t: float, lap_t: float) -> Array:
	var b: Dictionary = best_times.get(track, {})
	var out := []
	if race_t > 0.0 and (not b.has("race") or race_t < float(b["race"])):
		b["race"] = snappedf(race_t, 0.01)
		out.append("race")
	if lap_t > 0.0 and (not b.has("lap") or lap_t < float(b["lap"])):
		b["lap"] = snappedf(lap_t, 0.01)
		out.append("lap")
	best_times[track] = b
	return out


## Dove porta "vai in gara" da garage e officina: si torna alla modalità da cui si veniva
## (Storia o Torneo, che hanno i loro sblocchi); le amichevoli solo se sono già aperte.
func race_scene() -> String:
	match mode:
		"story":
			return "res://scenes/story.tscn"
		"ranked", "cup":
			if level_num() >= Profile.LV_TOURNEY:
				return "res://scenes/cup.tscn"
	if level_num() < Profile.LV_FRIENDLY:
		return "res://scenes/story.tscn"
	return "res://scenes/track_select.tscn"


func car_ready() -> bool:
	return BL.ready_info(build)["ready"]


# ---------------------------------------------------------------- input e tema

func _setup_input() -> void:
	_add_action("boost", [KEY_RIGHT, KEY_D])
	_add_action("brake", [KEY_LEFT, KEY_A])
	_add_action("lane_left", [KEY_UP, KEY_Q])
	_add_action("lane_right", [KEY_DOWN, KEY_E])
	_add_action("special", [KEY_ENTER, KEY_W])


func _add_action(action: String, keys: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(action, ev)


func _box(col: Color, radius := 10, margin := 12) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = margin
	sb.content_margin_right = margin
	sb.content_margin_top = margin * 0.5
	sb.content_margin_bottom = margin * 0.5
	return sb


func get_theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font_size = 18
	t.set_stylebox("normal", "Button", _box(Color("ff8a1f")))
	t.set_stylebox("hover", "Button", _box(Color("ffa04d")))
	t.set_stylebox("pressed", "Button", _box(Color("e06f05")))
	t.set_stylebox("disabled", "Button", _box(Color("4a5868")))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		t.set_color(c, "Button", Color("1a1a1a"))
	t.set_color("font_disabled_color", "Button", Color("9aa7b5"))
	t.set_type_variation("CatButton", "Button")
	t.set_stylebox("normal", "CatButton", _box(Color("22344a"), 8, 8))
	t.set_stylebox("hover", "CatButton", _box(Color("2c4560"), 8, 8))
	t.set_stylebox("pressed", "CatButton", _box(Color("ff8a1f"), 8, 8))
	t.set_stylebox("hover_pressed", "CatButton", _box(Color("ffa04d"), 8, 8))
	t.set_stylebox("disabled", "CatButton", _box(Color("1a2533"), 8, 8))
	for c in ["font_color", "font_hover_color", "font_focus_color"]:
		t.set_color(c, "CatButton", Color("e8eef5"))
	t.set_color("font_pressed_color", "CatButton", Color("1a1a1a"))
	t.set_color("font_hover_pressed_color", "CatButton", Color("1a1a1a"))
	t.set_color("font_disabled_color", "CatButton", Color("5d6d7e"))
	t.set_stylebox("panel", "PanelContainer", _box(Color("1d2b3a"), 10, 12))
	t.set_color("font_color", "Label", Color("e8eef5"))
	t.set_stylebox("background", "ProgressBar", _box(Color("0f1822"), 6, 0))
	t.set_stylebox("fill", "ProgressBar", _box(Color("ff8a1f"), 6, 0))
	t.set_color("default_color", "RichTextLabel", Color("e8eef5"))
	_tooltip_style(t)
	_theme = t
	return t


func _lbox(col: Color, radius := 10, margin := 12, border := Color(0, 0, 0, 0)) -> StyleBoxFlat:
	var sb := _box(col, radius, margin)
	if border.a > 0.0:
		sb.border_color = border
		sb.set_border_width_all(1)
	return sb


## Tema chiaro e pulito per l'officina.
func get_light_theme() -> Theme:
	if _light_theme:
		return _light_theme
	var ink := Color("1f2d3d")
	var t := Theme.new()
	t.default_font_size = 18
	# pulsante principale: arancione pieno, testo bianco
	t.set_stylebox("normal", "Button", _lbox(Color("ff8a1f")))
	t.set_stylebox("hover", "Button", _lbox(Color("ff9d45")))
	t.set_stylebox("pressed", "Button", _lbox(Color("e8770c")))
	t.set_stylebox("disabled", "Button", _lbox(Color("e3e8ee")))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		t.set_color(c, "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color("a3afbc"))
	# pulsanti secondari e schede: grigio chiarissimo, selezionati in arancione
	t.set_type_variation("CatButton", "Button")
	t.set_stylebox("normal", "CatButton", _lbox(Color("f2f5f8"), 10, 10, Color("e1e6ec")))
	t.set_stylebox("hover", "CatButton", _lbox(Color("e8edf2"), 10, 10, Color("d5dce4")))
	t.set_stylebox("pressed", "CatButton", _lbox(Color("ff8a1f"), 10, 10))
	t.set_stylebox("hover_pressed", "CatButton", _lbox(Color("ff9d45"), 10, 10))
	t.set_stylebox("disabled", "CatButton", _lbox(Color("f7f9fb"), 10, 10, Color("eef1f4")))
	for c in ["font_color", "font_hover_color", "font_focus_color"]:
		t.set_color(c, "CatButton", ink)
	t.set_color("font_pressed_color", "CatButton", Color.WHITE)
	t.set_color("font_hover_pressed_color", "CatButton", Color.WHITE)
	t.set_color("font_disabled_color", "CatButton", Color("b8c2cc"))
	# pulsante per togliere
	t.set_type_variation("DangerButton", "Button")
	t.set_stylebox("normal", "DangerButton", _lbox(Color("fdecec"), 10, 8, Color("f5c9c9")))
	t.set_stylebox("hover", "DangerButton", _lbox(Color("fbd9d9"), 10, 8, Color("f0b0b0")))
	t.set_stylebox("pressed", "DangerButton", _lbox(Color("e53935"), 10, 8))
	for c in ["font_color", "font_hover_color", "font_focus_color"]:
		t.set_color(c, "DangerButton", Color("d32f2f"))
	t.set_color("font_pressed_color", "DangerButton", Color.WHITE)
	t.set_stylebox("panel", "PanelContainer", _lbox(Color.WHITE, 14, 14, Color("e3e8ee")))
	t.set_color("font_color", "Label", ink)
	t.set_color("default_color", "RichTextLabel", ink)
	t.set_stylebox("background", "ProgressBar", _lbox(Color("eef1f4"), 6, 0))
	t.set_stylebox("fill", "ProgressBar", _lbox(Color("ff8a1f"), 6, 0))
	var sg := StyleBoxFlat.new()
	sg.bg_color = Color("cfd6de")
	sg.set_corner_radius_all(4)
	sg.content_margin_left = 4
	t.set_stylebox("grabber", "VScrollBar", sg)
	t.set_stylebox("grabber_highlight", "VScrollBar", sg)
	t.set_stylebox("grabber_pressed", "VScrollBar", sg)
	var sbg := StyleBoxFlat.new()
	sbg.bg_color = Color(0, 0, 0, 0)
	sbg.content_margin_left = 6
	t.set_stylebox("scroll", "VScrollBar", sbg)
	_tooltip_style(t)
	_light_theme = t
	return t


## Fumetto dei suggerimenti al passaggio del mouse: scuro con il testo bianco. Senza questo
## il testo prendeva il colore delle Label del tema (scuro su scuro: non si vedeva).
static func _tooltip_style(t: Theme) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("1f2d3d")
	sb.set_corner_radius_all(8)
	sb.set_border_width_all(2)
	sb.border_color = Color("ff8a1f")
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	t.set_stylebox("panel", "TooltipPanel", sb)
	t.set_color("font_color", "TooltipLabel", Color.WHITE)
	t.set_color("font_outline_color", "TooltipLabel", Color(0, 0, 0, 0))
	t.set_font_size("font_size", "TooltipLabel", 16)


## Numeri all'italiana: "7.4 V" diventa "7,4 V" (solo tra due cifre).
static var _dec_re: RegEx

static func it(s: String) -> String:
	if _dec_re == null:
		_dec_re = RegEx.new()
		_dec_re.compile("([0-9])[.]([0-9])")
	return _dec_re.sub(s, "$1,$2", true)
