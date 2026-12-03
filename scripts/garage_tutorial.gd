extends Node
## Tutorial nel garage con Mastro Volt in 3D:
##  1. "garage": il garage è abbandonato, Mastro Volt è triste ma crede nel giocatore; giro delle postazioni;
##  2. regalo del PC, che il giocatore deve toccare: spiegazione del negozio (Game.tut_step = "pc");
##  3. "build": si va al banco dei componenti a costruire la prima macchina (poi pensa l'officina).

const GP = preload("res://scripts/garage_props.gd")
const GD = preload("res://scripts/garage_data.gd")
const Mech3D = preload("res://scripts/mechanic3d.gd")
const Overlay = preload("res://scripts/tutorial_overlay.gd")

const SCALE := 1.0 / 3.0        # nel garage 1 unità = 3 m
const START := Vector3(0.9, 0, 2.9)
const BENCH_ZONE := Vector3(-4.65, 0, -3.55)

var g                           # la schermata del garage
var mech: Mech3D
var ov: Overlay
var _hide_ui := true


func _ready() -> void:
	mech = Mech3D.new()
	mech.scale = Vector3.ONE * SCALE
	mech.speed = 4.2
	g.world.add_child(mech)
	ov = Overlay.new()
	add_child(ov)
	ov.skipped.connect(_skip)
	ov.finished.connect(func():
		if Game.tut_step == "race":
			g._go_race())
	g.pc_opened.connect(_on_pc_opened)
	g.pc_closed.connect(_on_pc_closed)
	match Game.tut_step:
		"garage":
			mech.position = START
			mech.rotation.y = 0.0
			ov.run(_tour_steps())
		"pc":
			mech.position = Vector3(-4.3, 0, 2.5)
			mech.face(GP.PC)
			ov.run(_gift_steps(true))
		"build":
			mech.position = Vector3(-3.7, 0, -2.4)
			mech.face(BENCH_ZONE)
			ov.run(_build_steps())
		"race":
			mech.position = Vector3(1.05, 0, 2.3)
			mech.face(GP.LIFT)
			ov.run(_race_steps())


func _process(_delta: float) -> void:
	if _hide_ui:
		g.top_bar.visible = false
		g.bottom_bar.visible = false
		g.hint.visible = false


# ---------------------------------------------------------------- telecamera e movimenti

func _cam(look: Vector3, off: Vector3) -> void:
	g.tour_on = true
	g.tour_look = look
	g.tour_off = off


func _cam_mech(close := true) -> void:
	var p := mech.position
	_cam(p + Vector3(0, 0.62 if close else 0.5, 0), Vector3(0.3, 0.2, 1.75) if close else Vector3(0.4, 1.4, 2.6))


func _walk(to: Vector3, look_at: Vector3, anim := "point") -> void:
	mech.walk_to(to, anim)
	if mech.arrived.is_connected(_on_arrived):
		mech.arrived.disconnect(_on_arrived)
	mech.arrived.connect(_on_arrived.bind(look_at), CONNECT_ONE_SHOT)


func _on_arrived(look_at: Vector3) -> void:
	mech.face(look_at)


func _anchor() -> Vector2:
	return g.screen_point(mech.head_top())


func _say(text: String, anim: String, mood: String, enter: Callable = Callable(), extra := {}) -> Dictionary:
	var st := {"text": text, "mood": mood, "anchor": _anchor, "dim": 0.12,
		"enter": func():
			if mech.is_walking():
				mech._after = anim
			else:
				mech.play(anim)
			if enter.is_valid():
				enter.call()}
	st.merge(extra, true)
	return st


# ---------------------------------------------------------------- passi

func _tour_steps() -> Array:
	var s := []
	s.append(_say("Ciao {name}... benvenuto nel mio vecchio garage. O meglio, in quello che ne resta.", "sad", "bad",
		func(): _cam_mech()))
	s.append(_say("Una volta qui dentro era un via vai di macchinine da corsa. Poi tutti se ne sono andati e il garage è rimasto abbandonato: polvere, ruggine, luci che sfarfallano...", "sad", "bad",
		func(): _cam(Vector3(-0.3, 0, 0.4), Vector3(0, 8.2, 5.2))))
	s.append(_say("Ma quando ti ho visto entrare ho pensato: ecco chi può riportarlo in vita! Io credo in te. Insieme lo renderemo bello, curato ed efficiente come non è mai stato.", "present", "happy",
		func(): _cam_mech()))
	s.append(_say("Facciamo un giro. Questo è il ponte sollevatore: qui si ferma la macchina che stai usando. Toccala e puoi cambiarle i pezzi.", "point", "point",
		func():
			_walk(Vector3(1.05, 0, 2.3), GP.LIFT)
			_cam(GP.LIFT + Vector3(0.2, 0, 0.6), Vector3(0.6, 2.8, 3.4))))
	s.append(_say("Il banco dei componenti: qui si montano motore, gomme, batteria e tutto il resto. Più lo migliori, più ricambi trovi.", "point", "point",
		func():
			_walk(Vector3(-3.6, 0, -2.5), BENCH_ZONE)
			_cam(Vector3(-3.9, 0, -2.9), Vector3(0.8, 2.6, 3.2))))
	s.append(_say("Il gommista: qui cambi le gomme in base alla pista. Morbide per tenere in curva, dure per durare di più.", "point", "point",
		func():
			_walk(Vector3(2.0, 0, 1.7), GP.TIRES)
			_cam(GP.TIRES + Vector3(-0.4, 0, 0.5), Vector3(-0.4, 2.7, 3.3))))
	s.append(_say("La cabina di verniciatura: colori, finiture lucide o opache e adesivi messi dove vuoi tu. Per ora è chiusa: si apre finendo il primo capitolo della Storia.", "point", "point",
		func():
			_walk(Vector3(-2.5, 0, 1.7), GP.PAINT)
			_cam(GP.PAINT + Vector3(0.4, 0, 0.5), Vector3(0.4, 2.7, 3.3))))
	s.append(_say("E qui ci sono i posti auto: ci parcheggi le altre macchine che costruirai. Andando avanti se ne aprono altri.", "point", "point",
		func():
			_walk(Vector3(-0.6, 0, -1.7), GP.BAYS[1])
			_cam(Vector3(-0.6, 0, -2.6), Vector3(0, 3.0, 3.6))))
	s.append(_say("Ogni postazione si può migliorare: da \"Da sistemare\" fino a \"Futuristica\". Servono crediti e un po' di tempo di lavoro, ma vedrai che spettacolo.", "think", "think",
		func(): _cam(Vector3(-0.3, 0, 0.3), Vector3(0, 8.6, 5.0))))
	s.append_array(_gift_steps(false))
	return s


func _gift_steps(given: bool) -> Array:
	var s := []
	if not given:
		s.append(_say("Ah, quasi dimenticavo! Un'officina moderna non può stare senza un computer. Tieni: questo è il mio regalo per te!", "present", "happy",
			func():
				_walk(Vector3(-4.3, 0, 2.5), GP.PC, "present")
				_cam(GP.PC + Vector3(0.7, 0, 0.0), Vector3(0.9, 2.2, 2.6))
				get_tree().create_timer(1.6).timeout.connect(_give_pc)))
	s.append(_say("Dai, accendilo: tocca il PC!", "point", "point",
		func():
			if Game.tut_step == "garage":
				_give_pc()
			_cam(GP.PC + Vector3(0.7, 0, 0.0), Vector3(0.9, 2.2, 2.6)),
		{"tap": true, "hole": func(): return g.screen_rect(GP.PC + Vector3(0.08, 0, 0), 0.42, 0.48, 0.55)}))
	return s


func _give_pc() -> void:
	if Game.tut_step != "garage":
		return
	Game.tut_step = "pc"
	Game.save_game()
	g._world_changed()
	var desk: Node3D = g.props_root.get_node_or_null("pc_desk")
	if desk:
		desk.scale = Vector3.ONE * 0.01
		var tw := create_tween()
		tw.tween_property(desk, "scale", Vector3.ONE, 0.7).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_sparkle(desk.position + Vector3(0, 0.35, 0))
	g.sfx.play("ok")
	mech.play("happy")


func _sparkle(at: Vector3) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = 40
	p.lifetime = 1.1
	p.explosiveness = 0.9
	p.direction = Vector3.UP
	p.spread = 70
	p.initial_velocity_min = 0.6
	p.initial_velocity_max = 1.4
	p.gravity = Vector3(0, -1.2, 0)
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.0
	var q := QuadMesh.new()
	q.size = Vector2(0.05, 0.05)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.albedo_color = Color("ffd23f")
	m.emission_enabled = true
	m.emission = Color("ffd23f")
	q.material = m
	p.mesh = q
	p.position = at
	g.world.add_child(p)
	p.emitting = true
	get_tree().create_timer(2.0).timeout.connect(p.queue_free)


# ---------------------------------------------------------------- il negozio sul PC

func _on_pc_opened(screen: Control) -> void:
	if Game.tut_step != "pc":
		return
	_hide_ui = false
	var steps := []
	var side := func(id: String) -> Callable:
		return func() -> Rect2:
			var b: Control = screen.cat_btns.get(id)
			return b.get_global_rect() if b else Rect2()
	var page := func(id: String) -> Callable:
		return func(): screen.show_cat(id)
	steps.append({"text": "Questo è il negozio dell'officina. Qui spendi i crediti che vinci in gara: li vedi sempre qui in alto.", "mood": "happy",
		"hole": func(): return (screen.coins as Control).get_global_rect(), "count": "1/7"})
	steps.append({"text": "MIGLIORIE: rimetti a nuovo le postazioni, una alla volta. Ogni livello rende il garage più bello e sblocca cose nuove.", "mood": "point",
		"hole": side.call("migliorie"), "enter": page.call("migliorie"), "count": "2/7"})
	steps.append({"text": "BOOST: accorciano i lavori quando hai fretta di finire una miglioria.", "mood": "point",
		"hole": side.call("boost"), "enter": page.call("boost"), "count": "3/7"})
	steps.append({"text": "ARREDI: piante, divanetto, macchina del caffè, bacheca dei trofei... per un garage tutto tuo.", "mood": "happy",
		"hole": side.call("arredo"), "enter": page.call("arredo"), "count": "4/7"})
	steps.append({"text": "SKIN E INSEGNA: cambi i colori di pareti e pavimento e scrivi il nome della tua officina sul muro.", "mood": "point",
		"hole": side.call("skin"), "enter": page.call("skin"), "count": "5/7"})
	steps.append({"text": "POSTI AUTO e RICAMBI: più posti per più macchine, e tutti i pezzi da montare. Più migliori il banco, più ricambi trovi.", "mood": "point",
		"hole": side.call("motore"), "enter": page.call("motore"), "count": "6/7"})
	steps.append({"text": "Per ora chiudi pure il PC: ci torniamo quando avrai qualche credito in tasca.", "mood": "ok", "tap": true,
		"hole": func(): return screen.close_btn.get_global_rect() if is_instance_valid(screen) else Rect2(), "count": "7/7",
		"enter": page.call("migliorie")})
	ov.run(steps)


func _on_pc_closed() -> void:
	if Game.tut_step != "pc":
		return
	Game.tut_step = "build"
	Game.save_game()
	_hide_ui = true
	ov.run(_build_steps())


# ---------------------------------------------------------------- prima macchina

func _build_steps() -> Array:
	var s := []
	s.append(_say("E adesso la parte più bella: costruiamo la tua prima macchina! Ti ho messo da parte i pezzi per chi comincia.", "present", "happy",
		func():
			if mech.position.distance_to(Vector3(-3.7, 0, -2.4)) > 0.1:
				_walk(Vector3(-3.7, 0, -2.4), BENCH_ZONE, "present")
			_cam(Vector3(-3.9, 0, -2.8), Vector3(0.8, 2.6, 3.2))))
	s.append(_say("Tocca il banco dei componenti: ti guido io, pezzo per pezzo.", "point", "point",
		func(): mech.face(BENCH_ZONE),
		{"tap": true, "hole": func(): return g.screen_rect(BENCH_ZONE, 0.8, 0.4, 0.6)}))
	return s


func _race_steps() -> Array:
	if not Game.car_ready():
		return _build_steps()
	return [_say("Eccola sul ponte, la tua prima macchina! Adesso portiamola sulla pista di prova.", "thumbs", "happy",
		func(): _cam(GP.LIFT + Vector3(0.3, 0, 0.6), Vector3(0.6, 2.4, 3.0)),
		{"button": "IN PISTA ►"})]


# ---------------------------------------------------------------- salta

func _skip() -> void:
	Game.tut_step = "done"
	Game.save_game()
	_hide_ui = false
	g.tour_on = false
	g._world_changed()
	g._refresh_ui()
	g.top_bar.visible = true
	g.hint.visible = true
	mech.play("wave")
