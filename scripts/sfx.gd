extends Node
## Effetti sonori dell'officina, sintetizzati al volo (nessun file audio):
## clic di montaggio, avvitatore, pezzo tolto, "fatto!", "attenzione", vocina del meccanico
## e il ronzio del motore sul rullo (che cambia tono con la velocità).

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
var motor_boost := 0.0      # 0..1 SPINTA premuta: il motore urla di più
var brake := 0.0            # 0..1 freni tirati: stridio
var _boost_s := 0.0
var _brake_s := 0.0
var _phase3 := 0.0
var _phase4 := 0.0
var _hp := 0.0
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
	var f1 := 70.0 + motor_speed * 520.0
	for i in n:
		_boost_s = lerpf(_boost_s, motor_boost, 0.0015)
		_brake_s = lerpf(_brake_s, brake, 0.002)
		var f := f1 * (1.0 + 0.12 * _boost_s)
		_phase = fmod(_phase + f / RATE, 1.0)
		_phase2 = fmod(_phase2 + f * 2.01 / RATE, 1.0)
		var saw := _phase * 2.0 - 1.0
		var sq := 1.0 if _phase2 < 0.5 else -1.0
		var v := saw * 0.45 + sq * 0.15 + randf_range(-1.0, 1.0) * (0.05 + motor_rough * 0.35)
		v *= 0.35 + motor_speed * 0.4 + _boost_s * 0.25
		# con la SPINTA si sente anche il fischio degli ingranaggi
		_phase3 = fmod(_phase3 + f * 3.0 / RATE, 1.0)
		v += sin(_phase3 * TAU) * 0.18 * _boost_s * (0.4 + motor_speed)
		# freni: stridio acuto che vibra, più un fruscio
		if _brake_s > 0.01:
			_phase4 = fmod(_phase4 + (2300.0 + 140.0 * sin(_phase * TAU)) / RATE, 1.0)
			var nz := randf_range(-1.0, 1.0)
			_hp = lerpf(_hp, nz, 0.5)
			v += (sin(_phase4 * TAU) * 0.35 + (nz - _hp) * 0.4) * _brake_s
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
