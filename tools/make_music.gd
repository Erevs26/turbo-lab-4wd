extends SceneTree
## Genera la musica della gara (brano originale, sintetizzato da zero): disco elettronica in stile spaziale.
## 124 BPM, La minore, giro Lam - Fa - Do - Sol. Cassa dritta, basso a ottave, arpeggi, pad, melodia ed effetti.
## Uso: godot --headless -s res://tools/make_music.gd   →  scrive res://audio/race_music.wav
## Il brano ha 4 battute di introduzione; poi 32 battute che si ripetono all'infinito.

const SR := 32000
const BPM := 124.0
const INTRO_BARS := 4
const LOOP_BARS := 32
const OUT_PATH := "res://audio/race_music.wav"

var beat := 60.0 / BPM
var bar := beat * 4.0
var total := 0
var mus_l := PackedFloat32Array()
var mus_r := PackedFloat32Array()
var drm_l := PackedFloat32Array()
var drm_r := PackedFloat32Array()
var fx_l := PackedFloat32Array()   # mandata al delay spaziale
var fx_r := PackedFloat32Array()
var rng := RandomNumberGenerator.new()

# Lam, Fa, Do, Sol (note MIDI)
const CHORDS := [[57, 60, 64], [53, 57, 60], [48, 52, 55], [55, 59, 62]]
const BASS := [45, 41, 48, 43]

# Melodia di 8 battute: [battito d'inizio, durata in battiti, nota]
const MELODY := [
	[0.0, 1.0, 76], [1.0, 0.5, 81], [1.5, 0.5, 79], [2.0, 1.0, 76], [3.0, 0.5, 74], [3.5, 0.5, 72],
	[4.0, 1.5, 69], [5.5, 0.5, 72], [6.0, 1.0, 74], [7.0, 0.5, 72], [7.5, 0.5, 69],
	[8.0, 1.0, 67], [9.0, 0.5, 72], [9.5, 0.5, 76], [10.0, 1.5, 79], [11.5, 0.5, 76],
	[12.0, 2.0, 74], [14.0, 1.0, 71], [15.0, 1.0, 74],
	[16.0, 0.5, 76], [16.5, 0.5, 81], [17.0, 1.0, 84], [18.0, 0.5, 83], [18.5, 0.5, 81], [19.0, 1.0, 79],
	[20.0, 1.5, 81], [21.5, 0.5, 77], [22.0, 1.0, 76], [23.0, 1.0, 72],
	[24.0, 0.5, 76], [24.5, 0.5, 79], [25.0, 1.0, 84], [26.0, 1.0, 79], [27.0, 1.0, 76],
	[28.0, 1.5, 74], [29.5, 0.5, 76], [30.0, 0.5, 74], [30.5, 0.5, 71], [31.0, 1.0, 67],
]


func _init() -> void:
	rng.seed = 2026
	var bars := INTRO_BARS + LOOP_BARS
	total = int(bars * bar * SR) + 1
	for a in [mus_l, mus_r, drm_l, drm_r, fx_l, fx_r]:
		a.resize(total)
		a.fill(0.0)
	for b in bars:
		_bar(b)
	_space_delay()
	_write()
	quit()


func hz(m: float) -> float:
	return 440.0 * pow(2.0, (m - 69.0) / 12.0)


## Sezione della battuta b: intro, A, B (melodia), pausa, ripresa forte, chiusura.
func _section(b: int) -> String:
	if b < INTRO_BARS:
		return "intro"
	var l := (b - INTRO_BARS) % LOOP_BARS
	if l < 8:
		return "a"
	if l < 16:
		return "b"
	if l < 20:
		return "break"
	if l < 28:
		return "drop"
	return "outro"


func _bar(b: int) -> void:
	var sec := _section(b)
	var t0 := b * bar
	var ci := b % 4
	var l := (b - INTRO_BARS) % LOOP_BARS
	var drums := sec in ["a", "b", "drop", "outro"]
	# pad sempre, più aperto nella pausa
	_pad(t0, bar, CHORDS[ci], 0.11 if sec != "break" else 0.15, 900.0 if sec == "intro" else 1500.0)
	# arpeggio a sedicesimi, filtro che si apre lentamente
	var open := 0.35
	match sec:
		"intro":
			open = 0.15 + 0.2 * float(b) / INTRO_BARS
		"break":
			open = 0.3 + 0.5 * float(l - 16) / 4.0
		"drop":
			open = 0.9
		"b":
			open = 0.6
		_:
			open = 0.45
	for s in 16:
		var notes: Array = CHORDS[ci]
		var pat := [0, 1, 2, 1, 0, 2, 1, 2, 0, 1, 2, 1, 0, 2, 1, 2]
		var oct := 12 if (s / 4) % 2 == 1 else 0
		var m: int = notes[pat[s]] + 12 + oct
		_arp(t0 + s * beat * 0.25, beat * 0.22, hz(m), open, 0.07, -0.5 if s % 2 == 0 else 0.5)
	if drums:
		for q in 4:
			var tb := t0 + q * beat
			_kick(tb)
			if q % 2 == 1:
				_clap(tb)
			_hat(tb + beat * 0.5, true)
			for s in 4:
				if s != 2:
					_hat(tb + s * beat * 0.25, false)
		# basso disco a ottave (ottavi)
		for e in 8:
			var m2: int = BASS[ci] + (12 if e % 2 == 1 else 0)
			_bass(t0 + e * beat * 0.5, beat * 0.42, hz(m2), 0.32)
		if sec == "outro" and l == LOOP_BARS - 1:
			_fill(t0)
	elif sec == "intro" and b == INTRO_BARS - 1:
		_riser(t0, bar)
	if sec == "break":
		if l == 19:
			_riser(t0, bar)
		_bass(t0, bar * 0.95, hz(BASS[ci]), 0.22)
	if sec in ["b", "drop"]:
		var start: int = (l - (8 if sec == "b" else 20)) * 4
		var shift := 12 if sec == "drop" and l >= 24 else 0
		for nt in MELODY:
			var nb: float = nt[0]
			if nb >= start and nb < start + 4:
				var tt: float = t0 + (nb - start) * beat
				_lead(tt, float(nt[1]) * beat * 0.92, hz(float(nt[2]) + shift - 12), 0.13)
	if sec == "drop" and l == 20:
		_zap(t0)


# ---------------------------------------------------------------- strumenti

func _add(arr_l: PackedFloat32Array, arr_r: PackedFloat32Array, i: int, v: float, pan: float) -> void:
	if i < 0 or i >= total:
		return
	var a := (pan + 1.0) * PI * 0.25
	arr_l[i] += v * cos(a)
	arr_r[i] += v * sin(a)


func _kick(t: float) -> void:
	var i0 := int(t * SR)
	var n := int(0.38 * SR)
	var ph := 0.0
	for k in n:
		var tt := float(k) / SR
		var f := 46.0 + 120.0 * exp(-tt * 32.0)
		ph += TAU * f / SR
		var v := sin(ph) * exp(-tt * 6.5) * 0.9
		if tt < 0.004:
			v += (rng.randf() * 2.0 - 1.0) * 0.3 * (1.0 - tt / 0.004)
		_add(drm_l, drm_r, i0 + k, v, 0.0)


func _clap(t: float) -> void:
	var i0 := int(t * SR)
	var n := int(0.22 * SR)
	var lp1 := 0.0
	var lp2 := 0.0
	for k in n:
		var tt := float(k) / SR
		var x := rng.randf() * 2.0 - 1.0
		lp1 += 0.45 * (x - lp1)
		lp2 += 0.08 * (x - lp2)
		var bp := lp1 - lp2
		var env := exp(-tt * 18.0)
		for off in [0.0, 0.011, 0.022]:
			if tt >= off and tt < off + 0.008:
				env = maxf(env, 1.0 - (tt - off) / 0.008)
		_add(drm_l, drm_r, i0 + k, bp * env * 0.55, 0.1)


func _hat(t: float, open: bool) -> void:
	var i0 := int(t * SR)
	var dur := 0.2 if open else 0.045
	var n := int(dur * SR)
	var lp := 0.0
	for k in n:
		var tt := float(k) / SR
		var x := rng.randf() * 2.0 - 1.0
		lp += 0.55 * (x - lp)
		var hp := x - lp
		var v := hp * exp(-tt * (14.0 if open else 70.0)) * (0.16 if open else 0.09)
		_add(drm_l, drm_r, i0 + k, v, 0.35 if open else -0.3)


func _fill(t0: float) -> void:
	# rullata di clap nell'ultimo battito prima di ripartire
	for s in 4:
		_clap(t0 + beat * 3.0 + s * beat * 0.25)


## Basso: dente di sega con filtro risonante che si chiude.
func _bass(t: float, dur: float, f: float, amp: float) -> void:
	var i0 := int(t * SR)
	var n := int(dur * SR)
	var ph1 := 0.0
	var ph2 := 0.0
	var low := 0.0
	var band := 0.0
	for k in n:
		var tt := float(k) / SR
		ph1 = fmod(ph1 + f / SR, 1.0)
		ph2 = fmod(ph2 + f * 1.004 / SR, 1.0)
		var x := (ph1 * 2.0 - 1.0) * 0.6 + (ph2 * 2.0 - 1.0) * 0.4
		var fc := 180.0 + 1400.0 * exp(-tt * 18.0)
		var ff := 2.0 * sin(PI * minf(fc, SR * 0.2) / SR)
		low += ff * band
		var high := x - low - 0.35 * band
		band += ff * high
		var env := minf(1.0, tt / 0.004) * (1.0 if tt < dur - 0.01 else maxf(0.0, (dur - tt) / 0.01))
		_add(mus_l, mus_r, i0 + k, low * env * amp, 0.0)


## Arpeggio: onda quadra con filtro, va anche al delay spaziale.
func _arp(t: float, dur: float, f: float, open: float, amp: float, pan: float) -> void:
	var i0 := int(t * SR)
	var n := int(dur * SR)
	var ph := 0.0
	var low := 0.0
	var band := 0.0
	for k in n:
		var tt := float(k) / SR
		ph = fmod(ph + f / SR, 1.0)
		var x := 1.0 if ph < 0.42 else -1.0
		var fc := 300.0 + 4200.0 * open * exp(-tt * 14.0)
		var ff := 2.0 * sin(PI * minf(fc, SR * 0.2) / SR)
		low += ff * band
		var high := x - low - 0.25 * band
		band += ff * high
		var env := minf(1.0, tt / 0.002) * exp(-tt * 9.0)
		var v := low * env * amp
		_add(mus_l, mus_r, i0 + k, v, pan)
		_add(fx_l, fx_r, i0 + k, v * 0.6, pan)


## Pad: tre denti di sega leggermente stonati per nota, larghi in stereo.
func _pad(t: float, dur: float, notes: Array, amp: float, cutoff: float) -> void:
	var i0 := int(t * SR)
	var n := int(dur * SR)
	var fs: Array[float] = []
	for m in notes:
		for d in [-0.08, 0.0, 0.09]:
			fs.append(hz(float(m) + d))
	var ph: Array[float] = []
	for f in fs:
		ph.append(rng.randf())
	var lp_l := 0.0
	var lp_r := 0.0
	var a := 1.0 - exp(-TAU * cutoff / SR)
	for k in n:
		var tt := float(k) / SR
		var sl := 0.0
		var sr := 0.0
		for j in fs.size():
			ph[j] = fmod(ph[j] + fs[j] / SR, 1.0)
			var s := ph[j] * 2.0 - 1.0
			if j % 3 == 0:
				sl += s
			elif j % 3 == 2:
				sr += s
			else:
				sl += s * 0.5
				sr += s * 0.5
		lp_l += a * (sl - lp_l)
		lp_r += a * (sr - lp_r)
		var env := minf(1.0, tt / 0.25) * minf(1.0, (dur - tt) / 0.2)
		var i := i0 + k
		if i < total:
			mus_l[i] += lp_l * env * amp * 0.25
			mus_r[i] += lp_r * env * amp * 0.25


## Melodia: dente di sega e quadra con vibrato, va al delay.
func _lead(t: float, dur: float, f: float, amp: float) -> void:
	var i0 := int(t * SR)
	var n := int((dur + 0.05) * SR)
	var ph1 := 0.0
	var ph2 := 0.0
	var lp := 0.0
	for k in n:
		var tt := float(k) / SR
		var vib := 1.0 + 0.006 * sin(TAU * 5.5 * tt) * minf(1.0, tt / 0.25)
		ph1 = fmod(ph1 + f * vib / SR, 1.0)
		ph2 = fmod(ph2 + f * 2.0 * vib * 1.002 / SR, 1.0)
		var x := (ph1 * 2.0 - 1.0) * 0.6 + (1.0 if ph2 < 0.5 else -1.0) * 0.25
		lp += 0.22 * (x - lp)
		var env := minf(1.0, tt / 0.01) * (0.8 + 0.2 * exp(-tt * 6.0))
		if tt > dur:
			env *= maxf(0.0, 1.0 - (tt - dur) / 0.05)
		var v := lp * env * amp
		_add(mus_l, mus_r, i0 + k, v, 0.0)
		_add(fx_l, fx_r, i0 + k, v * 0.7, 0.0)


## Fruscio che sale prima delle ripartenze.
func _riser(t: float, dur: float) -> void:
	var i0 := int(t * SR)
	var n := int(dur * SR)
	var low := 0.0
	var band := 0.0
	var ph := 0.0
	for k in n:
		var p := float(k) / n
		var x := rng.randf() * 2.0 - 1.0
		var fc := 400.0 + 6000.0 * p * p
		var ff := 2.0 * sin(PI * minf(fc, SR * 0.2) / SR)
		low += ff * band
		var high := x - low - 0.3 * band
		band += ff * high
		ph += TAU * (200.0 + 1600.0 * p * p) / SR
		var v := (band * 0.12 + sin(ph) * 0.04) * p * p
		_add(mus_l, mus_r, i0 + k, v, sin(p * TAU * 2.0) * 0.6)


## Effetto laser spaziale all'inizio della parte forte.
func _zap(t: float) -> void:
	var i0 := int(t * SR)
	var n := int(0.9 * SR)
	var ph := 0.0
	for k in n:
		var tt := float(k) / SR
		ph += TAU * (2400.0 * exp(-tt * 5.0) + 120.0) / SR
		var v := sin(ph + 2.0 * sin(ph * 0.5)) * exp(-tt * 3.5) * 0.12
		_add(fx_l, fx_r, i0 + k, v, 0.0)
		_add(mus_l, mus_r, i0 + k, v, cos(tt * 9.0) * 0.8)


# ---------------------------------------------------------------- mix

## Delay a ping-pong con un po' di eco: dà profondità "spaziale" ad arpeggi e melodia.
func _space_delay() -> void:
	var dl := int(beat * 0.75 * SR)
	var dr := int(beat * 0.5 * SR)
	var bl := PackedFloat32Array()
	var br := PackedFloat32Array()
	bl.resize(total)
	br.resize(total)
	bl.fill(0.0)
	br.fill(0.0)
	var lp_l := 0.0
	var lp_r := 0.0
	for i in total:
		var in_l := fx_l[i] + (br[i - dl] * 0.42 if i >= dl else 0.0)
		var in_r := fx_r[i] + (bl[i - dr] * 0.42 if i >= dr else 0.0)
		lp_l += 0.35 * (in_l - lp_l)
		lp_r += 0.35 * (in_r - lp_r)
		bl[i] = lp_l
		br[i] = lp_r
	for i in total:
		var wl := bl[i - dl] if i >= dl else 0.0
		var wr := br[i - dr] if i >= dr else 0.0
		mus_l[i] += wl * 0.5
		mus_r[i] += wr * 0.5


func _write() -> void:
	# la musica "respira" con la cassa (sidechain), poi limitatore morbido
	var peak := 0.0
	var out_l := PackedFloat32Array()
	var out_r := PackedFloat32Array()
	out_l.resize(total)
	out_r.resize(total)
	for i in total:
		var tt := float(i) / SR
		var b := int(tt / bar)
		var sec := _section(b)
		var duck := 1.0
		if sec in ["a", "b", "drop", "outro"]:
			var since := fmod(tt, beat)
			duck = 1.0 - 0.5 * exp(-since * 9.0)
		var l := drm_l[i] + mus_l[i] * duck
		var r := drm_r[i] + mus_r[i] * duck
		l = l / (1.0 + absf(l) * 0.5)
		r = r / (1.0 + absf(r) * 0.5)
		out_l[i] = l
		out_r[i] = r
		peak = maxf(peak, maxf(absf(l), absf(r)))
	var g := 0.92 / maxf(peak, 0.001)
	var data := PackedByteArray()
	data.resize(total * 4)
	for i in total:
		data.encode_s16(i * 4, clampi(int(out_l[i] * g * 32767.0), -32768, 32767))
		data.encode_s16(i * 4 + 2, clampi(int(out_r[i] * g * 32767.0), -32768, 32767))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.stereo = true
	wav.mix_rate = SR
	wav.data = data
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://audio"))
	var err := wav.save_to_wav(OUT_PATH)
	print("Musica: %.1f s, ripetizione da %.2f s (campione %d), errore %d" % [
		float(total) / SR, INTRO_BARS * bar, int(INTRO_BARS * bar * SR), err])
