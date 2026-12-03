extends Node
## Effetti sonori sintetizzati al volo (nessun file audio): officina (clic, avvitatore, "fatto!")
## e gara: motorino elettrico che fischia con i giri, spazzole, ingranaggi sotto sforzo, gomme
## sulla pista (sabbia, ghiaccio), freni, avversari vicini, pubblico, botte, salti e schianti.

const RATE := 22050

static var _cache := {}

var players: Array[AudioStreamPlayer] = []
var motor: AudioStreamPlayer
var _gen_pb: AudioStreamGeneratorPlayback
var _phase := 0.0
var _phase2 := 0.0
var motor_speed := 0.0      # 0..1
var motor_on := false
var motor_rough := 0.0      # 0..1 rumore di guasto
var motor_boost := 0.0      # 0..1 TURBO premuto: il motore urla di più
var brake := 0.0            # 0..1 freni tirati: stridio
var _boost_s := 0.0
var _brake_s := 0.0
var _phase3 := 0.0
var _phase4 := 0.0
var _phase5 := 0.0
var _hp := 0.0
var motor_load := 0.0       # 0..1 sforzo (partenza, salita): gli ingranaggi fischiano di più
var air := 0.0              # 0..1 in volo: niente gomme, giri che salgono
var surface := 0            # 0 asfalto, 1 sabbia, 2 ghiaccio
var others := 0.0           # 0..1 avversari vicini
var crowd := 0.0            # 0..1 vicino alle tribune
var _spd_s := 0.0
var _air_s := 0.0
var _others_s := 0.0
var _crowd_s := 0.0
var _lp1 := 0.0
var _lp2 := 0.0
var _lp3 := 0.0
var _vib := 0.0
var _vib2 := 0.0
var enabled := true


func _ready() -> void:
	for i in 4:
		var p := AudioStreamPlayer.new()
		p.volume_db = -6.0
		p.bus = "Effetti"
		add_child(p)
		players.append(p)
	motor = AudioStreamPlayer.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = RATE
	gen.buffer_length = 0.15
	motor.stream = gen
	motor.volume_db = -14.0
	motor.bus = "Effetti"
	add_child(motor)
	enabled = DisplayServer.get_name() != "headless"


func play(name: String, pitch := 1.0) -> void:
	if not enabled:
		return
	var st := _stream(name)
	if st == null:
		return
	for p in players:
		if not p.playing:
			p.stream = st
			p.pitch_scale = pitch
			p.play()
			return
	players[0].stream = st
	players[0].pitch_scale = pitch
	players[0].play()


func start_motor() -> void:
	motor_on = true
	if enabled and not motor.playing:
		motor.play()
		_gen_pb = motor.get_stream_playback()


func stop_motor() -> void:
	motor_on = false
	motor.stop()
	_gen_pb = null


func _process(_d: float) -> void:
	if _gen_pb == null:
		return
	var n := _gen_pb.get_frames_available()
	# motorino elettrico: gira a decine di migliaia di giri, quindi fischia (non brontola)
	var load_k := clampf(motor_load, 0.0, 1.0)
	for i in n:
		_spd_s = lerpf(_spd_s, motor_speed, 0.0009)
		_boost_s = lerpf(_boost_s, motor_boost, 0.0015)
		_brake_s = lerpf(_brake_s, brake, 0.002)
		_air_s = lerpf(_air_s, air, 0.003)
		_others_s = lerpf(_others_s, others, 0.001)
		_crowd_s = lerpf(_crowd_s, crowd, 0.0005)
		# in volo le ruote girano a vuoto: i giri salgono
		var rev := clampf(_spd_s * (1.0 + 0.18 * _air_s) + 0.08 * _boost_s, 0.0, 1.3)
		var fm := 150.0 + rev * 1050.0
		_phase = fmod(_phase + fm / RATE, 1.0)
		var w := sin(_phase * TAU)
		var mot := w + 0.25 * sin(_phase * TAU * 2.0) + 0.1 * sin(_phase * TAU * 3.0)
		mot = mot / (1.0 + absf(mot) * 0.6)                       # un po' di saturazione morbida
		# spazzole e collettore: fruscio a scatti (3 lamelle per giro)
		var nz := randf_range(-1.0, 1.0)
		_phase2 = fmod(_phase2 + fm * 3.0 / RATE, 1.0)
		var brush := nz * (0.55 + 0.45 * sin(_phase2 * TAU)) * 0.22
		# ingranaggi: fischio più acuto che si sente sotto sforzo (TURBO, partenze, salite)
		_vib = fmod(_vib + 5.3 / RATE, 1.0)
		_phase3 = fmod(_phase3 + fm * 2.62 * (1.0 + 0.004 * sin(_vib * TAU)) / RATE, 1.0)
		var gear := sin(_phase3 * TAU) * (0.10 + 0.22 * _boost_s + 0.12 * load_k)
		var v := (mot * 0.42 + brush + gear) * (0.18 + 0.55 * rev + 0.2 * _boost_s)
		v += nz * motor_rough * 0.3 * (0.3 + rev)
		# gomme sulla pista: fruscio basso (sabbia più ruvida, ghiaccio quasi niente, in volo niente)
		_lp1 = lerpf(_lp1, nz, 0.06)
		_lp2 = lerpf(_lp2, _lp1, 0.06)
		var tire_k := (1.0 - _air_s) * _spd_s * (0.6 if surface == 2 else (1.5 if surface == 1 else 1.0))
		v += _lp2 * 2.2 * tire_k * 0.5
		if surface == 1:
			v += (nz - _lp1) * 0.08 * tire_k
		# freni: stridio che vibra in modo irregolare, più il fruscio del pattino
		if _brake_s > 0.01:
			_phase4 = fmod(_phase4 + (2100.0 + 260.0 * sin(_vib * TAU * 3.0) + 90.0 * nz) / RATE, 1.0)
			_hp = lerpf(_hp, nz, 0.5)
			v += (sin(_phase4 * TAU) * 0.28 * (0.6 + 0.4 * sin(_phase2 * TAU)) + (nz - _hp) * 0.32) * _brake_s * (0.3 + _spd_s)
		# avversari vicini: un altro fischio, un po' più basso o più alto
		if _others_s > 0.01:
			_phase5 = fmod(_phase5 + (fm * 0.87 + 40.0) / RATE, 1.0)
			v += sin(_phase5 * TAU) * 0.16 * _others_s
		# pubblico vicino alle tribune: brusio che va e viene
		if _crowd_s > 0.01:
			_lp3 = lerpf(_lp3, nz, 0.25)
			_vib2 = fmod(_vib2 + 0.7 / RATE, 1.0)
			v += _lp3 * 0.35 * _crowd_s * (0.7 + 0.3 * sin(_vib2 * TAU))
		v = v / sqrt(1.0 + v * v)    # limitatore morbido: niente gracchiare quando tutto suona insieme
		_gen_pb.push_frame(Vector2(v, v) * 0.9)


static func _stream(name: String) -> AudioStreamWAV:
	if _cache.has(name):
		return _cache[name]
	var data := PackedFloat32Array()
	match name:
		"click":
			data = _tone([[1800.0, 0.012], [900.0, 0.03]], 0.6, true)
		"drill":
			data = _drill(0.32)
		"pop":
			data = _sweep(700.0, 300.0, 0.09, 0.5)
		"ok":
			data = _tone([[880.0, 0.09], [1320.0, 0.16]], 0.35, false)
		"bad":
			data = _tone([[300.0, 0.14], [220.0, 0.22]], 0.4, false, true)
		"blip":
			data = _sweep(900.0, 1200.0, 0.035, 0.18)
		"tap":
			data = _sweep(1200.0, 900.0, 0.03, 0.3)
		"burn":
			data = _noise(0.7, 0.5)
		"cheer":
			data = _tone([[660.0, 0.08], [880.0, 0.08], [1100.0, 0.08], [1320.0, 0.25]], 0.3, false)
		"hit":
			data = _thump(0.12, 900.0, 0.7)
		"thud":
			data = _thump(0.22, 260.0, 0.9)
		"crash":
			data = _crash(0.6)
		"whoosh":
			data = _whoosh(0.45)
	var st := _to_wav(data)
	_cache[name] = st
	return st


static func _to_wav(data: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(data.size() * 2)
	for i in data.size():
		bytes.encode_s16(i * 2, int(clampf(data[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = bytes
	return w


## Note in sequenza [[frequenza, durata]]; click = timbro secco, buzz = onda quadra.
static func _tone(notes: Array, vol: float, click: bool, buzz := false) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for nt in notes:
		var f: float = nt[0]
		var n := int(float(nt[1]) * RATE)
		for i in n:
			var tt := float(i) / RATE
			var env := minf(1.0, i / 60.0) * (1.0 - float(i) / n)
			if click:
				env = exp(-tt * 120.0)
			var ph := fmod(tt * f, 1.0)
			var v := sin(ph * TAU) if not buzz else (0.6 if ph < 0.5 else -0.6)
			if click:
				v += randf_range(-0.6, 0.6)
			out.append(v * env * vol)
	return out


static func _sweep(f0: float, f1: float, dur: float, vol: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var n := int(dur * RATE)
	var ph := 0.0
	for i in n:
		var u := float(i) / n
		ph += lerpf(f0, f1, u) / RATE
		out.append(sin(ph * TAU) * (1.0 - u) * minf(1.0, i / 40.0) * vol)
	return out


static func _drill(dur: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var n := int(dur * RATE)
	var ph := 0.0
	for i in n:
		var u := float(i) / n
		var f := 180.0 + 140.0 * sin(u * PI)
		ph += f / RATE
		var saw := fmod(ph, 1.0) * 2.0 - 1.0
		var env := minf(1.0, i / 300.0) * minf(1.0, (n - i) / 600.0)
		out.append((saw * 0.5 + randf_range(-0.2, 0.2)) * env * 0.45)
	return out


static func _noise(dur: float, vol: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var n := int(dur * RATE)
	var lp := 0.0
	for i in n:
		lp = lerpf(lp, randf_range(-1.0, 1.0), 0.15)
		out.append(lp * (1.0 - float(i) / n) * vol * 2.0)
	return out


## Colpo secco (muro, atterraggio): un tonfo che si spegne subito, con un po' di plastica che vibra.
static func _thump(dur: float, f: float, vol: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var n := int(dur * RATE)
	var ph := 0.0
	var lp := 0.0
	for i in n:
		var tt := float(i) / RATE
		ph += f * (1.0 - tt / dur * 0.6) / RATE
		lp = lerpf(lp, randf_range(-1.0, 1.0), 0.3)
		var env := exp(-tt * 28.0)
		out.append((sin(ph * TAU) * 0.6 + lp * 0.8 + sin(ph * TAU * 3.7) * 0.15) * env * vol)
	return out


## Schianto: botta forte, plastica che rimbalza e rotola.
static func _crash(dur: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var n := int(dur * RATE)
	var lp := 0.0
	for i in n:
		var tt := float(i) / RATE
		lp = lerpf(lp, randf_range(-1.0, 1.0), 0.4)
		var env := exp(-tt * 9.0)
		# piccoli rimbalzi
		for b in [0.12, 0.24, 0.33]:
			if tt > b:
				env += exp(-(tt - b) * 40.0) * 0.4
		out.append((lp + randf_range(-0.3, 0.3)) * env * 0.6)
	return out


## Fruscio d'aria al decollo.
static func _whoosh(dur: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var n := int(dur * RATE)
	var lp := 0.0
	for i in n:
		var u := float(i) / n
		lp = lerpf(lp, randf_range(-1.0, 1.0), 0.05 + 0.25 * u)
		out.append(lp * sin(u * PI) * 0.9)
	return out
