extends Node2D
## Pista a tre corsie. Il tracciato è descritto in pianta (2D), ma la pista ha anche un profilo 3D vero:
## salite, ponti, il giro della morte e le curve sopraelevate. Fisica e grafica usano gli stessi dati.
##
## Tratti: "S" dritto, "A" dritto che si allunga o accorcia da solo per chiudere il giro,
## "R"/"L" curva a destra/sinistra [gradi, raggio], "O" giro della morte [lato dello spostamento].
## Le zone sono [tipo, inizio nel tratto, lunghezza] (per le curve sono il quarto elemento).
## Dove il tracciato si incrocia con se stesso la pista lo trova da sola: def["cross"] dice per ogni
## incrocio (in ordine di percorso) se è "level" (incrocio a raso), "over" (il secondo passaggio
## passa sopra con un ponte) o "under" (il primo passaggio passa sopra).
##
## Oltre alle zone ci sono gli "strati", che si possono sovrapporre alle zone:
## galleria, ghiaccio, sabbia, frecce turbo, dossi, parabolica e bivio.
## [GHIACCIO/SABBIA/FRECCE, inizio, lunghezza, corsia] (corsia -1 o assente = tutte),
## [BIVIO, inizio, lunghezza, corsia (0 o 2), distanza]: quella corsia si stacca e fa un altro percorso.
## Lo smistatore è una zona [SWITCH, inizio, lunghezza, verso]: verso +1 = la corsia di sinistra
## passa sopra le altre e finisce a destra, mentre le altre due scalano di una a sinistra.

enum Zone { NONE, JUMP, CHANGER, UP, DOWN, BRIDGE, LOOP, SWITCH }
# strati (nelle definizioni delle piste)
const TUNNEL := 20
const ICE := 21
const SAND := 22
const ARROWS := 23
const BUMPS := 24
const BANKED := 25
const SPLIT := 26
const HIGH := 27     # pista in alto sopra la strada [HIGH, inizio, lunghezza]: ci si arriva solo saltando
const KICK := 28     # rampa di lancio sul rettilineo [KICK, inizio, lunghezza]

enum Surf { ROAD, ICE, SAND, ARROWS }

const STEP := 6.0
const LANE_OFFSETS := [-38.0, 0.0, 38.0]
const LANE_W := 38.0
const EDGE := LANE_W * 1.5 + 3.0
const STRAIGHT_R := 100000.0

const UP_SLOPE := 0.22
const CHANGER_H := 30.0
const BRIDGE_H := 82.0
const BRIDGE_LEN := 640.0
const RAMP_N := 6
const RAMP_H := 11.7
const BANK_DEG := 14.0
const LOOP_R := 80.0
const LOOP_L := 300.0
const LOOP_JOG := 190.0
const SWITCH_H := 46.0      # altezza del ponticello dello smistatore
const BUMP_H := 9.0         # altezza dei dossi
const BUMP_EVERY := 15      # campioni tra un dosso e l'altro
const BANK_PARA := 30.0     # inclinazione della parabolica (gradi)
const SPLIT_RAMP := 0.3     # parte del bivio in cui la corsia si stacca (e poi rientra)
const KICK_H := 14.0        # altezza della rampa di lancio
const DECK_H := 56.0        # altezza della pista in alto sopra la strada

# Tracciato di riserva (se build() non riceve una definizione)
const SEGMENTS := [
	["S", 1000.0, [[Zone.JUMP, 560.0, 120.0]]],
	["R", 180.0, 220.0],
	["S", 1000.0],
	["R", 180.0, 220.0],
]

var center := PackedVector2Array()
var normals := PackedVector2Array()
var lanes: Array = []        # PackedVector2Array per corsia
var lane_seg: Array = []     # PackedFloat32Array: distanza dal punto i al successivo
var lane_radius: Array = []  # PackedFloat32Array: raggio di curvatura nel punto i
var curv_sign := PackedFloat32Array()  # >0 curva a destra
var zones := PackedByteArray()
var tunnel := PackedByteArray()   # 1 = in galleria
var cross := PackedByteArray()    # 1 = incrocio a raso (niente pareti, attenzione alle altre macchine)
var crest := PackedByteArray()    # 1 = cima del ponte, 2 = cima del giro della morte, 3 = cima di un dosso
var surf: Array = []              # per corsia: PackedByteArray con Surf (asfalto, ghiaccio, sabbia, frecce)
var banked := PackedByteArray()   # 1 = parabolica
var bumpy := PackedByteArray()    # 1 = dossi
var split_ex: Array = []          # per corsia: PackedFloat32Array, quanto la corsia si stacca di lato (bivio)
var splits: Array = []            # {lane, start, end, dist, best ("split" o "main")}
var switches: Array = []          # {start, end, dir}
var kicks: Array = []             # rampe di lancio: {start, lip}
var decks: Array = []             # piste in alto: {start, end}
var lip := PackedByteArray()      # 1 = bordo di una rampa di lancio, 2 = bordo del salto sul canyon
var deck := PackedByteArray()     # 1 = sopra la strada c'è la pista in alto
var gaps: Array = []              # varchi nel muro tra due corsie: {start, end, pair} (pair 0 = tra 0 e 1)
var gap_pair := PackedInt32Array()   # per campione: -1 niente varco, altrimenti la coppia di corsie
var n := 0
var length := 0.0

# Profilo 3D (in pixel della pianta; la grafica lo scala)
var hgt := PackedFloat32Array()       # altezza della pista (senza il giro della morte)
var bank := PackedFloat32Array()      # inclinazione laterale in curva (radianti)
var p3 := PackedVector3Array()        # centro della pista: x, altezza, y della pianta
var r3 := PackedVector3Array()        # verso destra (direzione delle corsie)
var u3 := PackedVector3Array()        # verso l'alto della pista
var t3 := PackedVector3Array()        # direzione di marcia
var slope := PackedFloat32Array()     # seno della pendenza (>0 in salita)
var stretch := PackedFloat32Array()   # lunghezza vera / lunghezza in pianta
var features: Array = []              # ponti e giri della morte: {type, start, end, top}
var crossings: Array = []             # {i, j, kind}
var jump_runs: Array = []
var warnings: Array = []

var lane_colors: Array[Color] = [Color("44566c"), Color("3d4e63"), Color("44566c")]

var segments: Array = SEGMENTS
var cross_kinds: Array = []
var track_name := "Prato Verde"
var closure_info := ""
var _loops: Array = []   # [inizio in pianta, direzione]


## Costruisce la pista; def è una voce di tracks.gd (vuoto = pista di riserva).
func build(def: Dictionary = {}) -> void:
	if def.has("segments"):
		segments = def["segments"].duplicate(true)
		track_name = def.get("name", "")
		cross_kinds = def.get("cross", [])
	_close_loop()
	var tr := _trace(segments)
	var raw: PackedVector2Array = tr["raw"]
	_loops = tr["loops"]
	raw.remove_at(raw.size() - 1)  # l'ultimo punto coincide con il primo
	_resample(raw)
	_finish(tr["zones"], tr["tunnels"])


## Percorre i tratti e restituisce i punti, le zone, il punto d'arrivo e le direzioni dei tratti "A".
func _trace(segs: Array) -> Dictionary:
	var raw := PackedVector2Array()
	var zone_iv: Array = []
	var tun_iv: Array = []
	var adj: Array = []
	var loops: Array = []
	var pos := Vector2.ZERO
	var h := 0.0
	var s := 0.0
	raw.append(pos)
	for si in segs.size():
		var seg: Array = segs[si]
		var zl_idx := 2
		var seg_len := 0.0
		var s0 := s
		match seg[0]:
			"S", "A":
				var ls: float = seg[1]
				var steps := maxi(ceili(ls / 20.0), 1)
				var dir := Vector2.from_angle(h)
				if seg[0] == "A":
					adj.append([si, dir])
				for i in steps:
					pos += dir * (ls / steps)
					raw.append(pos)
				seg_len = ls
			"R", "L":
				zl_idx = 3
				var sgn := 1.0 if seg[0] == "R" else -1.0
				var deg: float = seg[1]
				var r: float = seg[2]
				var steps := ceili(deg / 3.0)
				var da := deg_to_rad(deg) / steps
				for i in steps:
					var d := Vector2.from_angle(h + sgn * da * 0.5) * (2.0 * r * sin(da * 0.5))
					seg_len += d.length()
					pos += d
					h += sgn * da
					raw.append(pos)
			"O":
				zl_idx = 2
				var side: float = seg[1] if seg.size() > 1 else 1.0
				var dir := Vector2.from_angle(h)
				var nrm := Vector2(-dir.y, dir.x) * side
				var start := pos
				var steps := 30
				var prev := pos
				for i in steps:
					var u := float(i + 1) / steps
					var p := start + dir * LOOP_L * u + nrm * LOOP_JOG * (u * u * (3.0 - 2.0 * u))
					seg_len += p.distance_to(prev)
					prev = p
					raw.append(p)
				pos = prev
				zone_iv.append([Zone.LOOP, s0, s0 + seg_len])
				loops.append([s0, dir])
		if seg.size() > zl_idx and seg[zl_idx] is Array:
			for z in seg[zl_idx]:
				var z0: float = z[1]
				var zl: float = z[2]
				var extra: Array = (z as Array).slice(3)
				if int(z[0]) >= TUNNEL:
					tun_iv.append([int(z[0]), s0 + z0, s0 + z0 + zl, extra])
				else:
					zone_iv.append([z[0], s0 + z0, s0 + z0 + zl, extra])
		s += seg_len
	return {"raw": raw, "zones": zone_iv, "tunnels": tun_iv, "end": pos, "adj": adj, "loops": loops}


## Allunga o accorcia due tratti "A" non paralleli perché il giro si chiuda esattamente.
func _close_loop() -> void:
	var tr := _trace(segments)
	var err: Vector2 = tr["end"]
	var adj: Array = tr["adj"]
	if err.length() < 0.01 or adj.size() < 2:
		closure_info = "chiusura %.1f px" % err.length()
		if err.length() > 2.0:
			warnings.append("il giro non si chiude (%.0f px)" % err.length())
		return
	var best := [-1, -1]
	var best_c := 0.0
	for a in adj.size():
		for b in range(a + 1, adj.size()):
			var c := absf((adj[a][1] as Vector2).cross(adj[b][1]))
			if c > best_c:
				best_c = c
				best = [a, b]
	if best_c < 0.2:
		warnings.append("i tratti A sono paralleli: il giro non si chiude")
		return
	var d1: Vector2 = adj[best[0]][1]
	var d2: Vector2 = adj[best[1]][1]
	# x*d1 + y*d2 = -err
	var det := d1.cross(d2)
	var x := (-err).cross(d2) / det
	var y := d1.cross(-err) / det
	var s1: int = adj[best[0]][0]
	var s2: int = adj[best[1]][0]
	segments[s1][1] = float(segments[s1][1]) + x
	segments[s2][1] = float(segments[s2][1]) + y
	closure_info = "tratto %d %+.0f px, tratto %d %+.0f px" % [s1, x, s2, y]
	if segments[s1][1] < 40.0 or segments[s2][1] < 40.0:
		warnings.append("tratto troppo corto dopo la chiusura (%s)" % closure_info)


func _finish(zone_iv: Array, tun_iv: Array) -> void:
	normals.resize(n)
	curv_sign.resize(n)
	zones.resize(n)
	tunnel.resize(n)
	cross.resize(n)
	crest.resize(n)
	banked.resize(n)
	bumpy.resize(n)
	surf.clear()
	split_ex.clear()
	for L in 3:
		var sf := PackedByteArray()
		sf.resize(n)
		sf.fill(Surf.ROAD)
		surf.append(sf)
		var ex := PackedFloat32Array()
		ex.resize(n)
		ex.fill(0.0)
		split_ex.append(ex)
	banked.fill(0)
	bumpy.fill(0)
	lip.resize(n)
	lip.fill(0)
	deck.resize(n)
	deck.fill(0)
	kicks.clear()
	decks.clear()
	splits.clear()
	switches.clear()
	var step := length / n
	for k in n:
		var t := (center[(k + 1) % n] - center[(k - 1 + n) % n]).normalized()
		normals[k] = Vector2(-t.y, t.x)
		var a := center[(k - 3 + n) % n]
		var b := center[k]
		var c := center[(k + 3) % n]
		curv_sign[k] = signf((b - a).cross(c - b))
		var sk := k * step
		zones[k] = Zone.NONE
		tunnel[k] = 0
		cross[k] = 0
		crest[k] = 0
		for iv in zone_iv:
			if sk >= iv[1] and sk < iv[2]:
				zones[k] = iv[0]
	# strati: galleria, fondo speciale, dossi, parabolica, bivio
	for iv in tun_iv:
		var k0 := ceili(iv[1] / step)
		var k1 := ceili(iv[2] / step) - 1
		var extra: Array = iv[3]
		var lane_f: int = int(extra[0]) if extra.size() > 0 else -1
		for kk in range(k0, k1 + 1):
			var k := posmod(kk, n)
			match int(iv[0]):
				TUNNEL:
					tunnel[k] = 1
				ICE, SAND, ARROWS:
					var sv: int = {ICE: Surf.ICE, SAND: Surf.SAND, ARROWS: Surf.ARROWS}[int(iv[0])]
					for L in 3:
						if lane_f < 0 or lane_f == L:
							surf[L][k] = sv
				BUMPS:
					bumpy[k] = 1
					if posmod(kk - k0, BUMP_EVERY) == BUMP_EVERY / 2:
						crest[k] = 3
				BANKED:
					banked[k] = 1
				HIGH:
					deck[k] = 1
		if int(iv[0]) == KICK:
			lip[posmod(k1, n)] = 1
			kicks.append({"start": posmod(k0, n), "lip": posmod(k1, n)})
		if int(iv[0]) == HIGH:
			decks.append({"start": posmod(k0, n), "end": posmod(k1, n)})
		if int(iv[0]) == SPLIT:
			var sl: int = int(extra[0]) if extra.size() > 0 else 2
			var dist: float = float(extra[1]) if extra.size() > 1 else 220.0
			var side := -1.0 if sl == 0 else 1.0
			for kk in range(k0, k1 + 1):
				var p := float(kk - k0) / maxf(k1 - k0, 1)
				var f := _smoother(clampf(p / SPLIT_RAMP, 0.0, 1.0)) * _smoother(clampf((1.0 - p) / SPLIT_RAMP, 0.0, 1.0))
				split_ex[sl][posmod(kk, n)] = side * dist * f
			splits.append({"lane": sl, "start": posmod(k0, n), "end": posmod(k1, n), "dist": dist, "best": "main"})
	# nel giro della morte la pianta fa una piccola esse, ma non è una curva
	for k in n:
		if zones[k] == Zone.LOOP:
			curv_sign[k] = 0.0
			tunnel[k] = 0
	for run in _runs(Zone.SWITCH):
		var dir := 1
		for iv in zone_iv:
			if int(iv[0]) == Zone.SWITCH and iv.size() > 3 and (iv[3] as Array).size() > 0:
				var k0 := ceili(iv[1] / step)
				if posmod(k0 - run[0], n) < 3 or posmod(run[0] - k0, n) < 3:
					dir = int(iv[3][0])
		switches.append({"start": posmod(run[0], n), "end": posmod(run[1], n), "dir": dir})
	_find_crossings()

	for L in 3:
		var off: float = LANE_OFFSETS[L]
		var ex: PackedFloat32Array = split_ex[L]
		var pts := PackedVector2Array()
		pts.resize(n)
		for k in n:
			pts[k] = center[k] + normals[k] * (off + ex[k])
		var segs := PackedFloat32Array()
		segs.resize(n)
		for k in n:
			segs[k] = pts[k].distance_to(pts[(k + 1) % n])
		var rad := PackedFloat32Array()
		rad.resize(n)
		for k in n:
			rad[k] = _circum_r(pts[(k - 4 + n) % n], pts[k], pts[(k + 4) % n])
		# prudente: prendi il raggio minimo nei dintorni
		var rad2 := PackedFloat32Array()
		rad2.resize(n)
		for k in n:
			var m := rad[k]
			for d in range(-2, 3):
				m = minf(m, rad[(k + d + n) % n])
			rad2[k] = m
			if zones[k] == Zone.LOOP or zones[(k + 3) % n] == Zone.LOOP or zones[(k - 3 + n) % n] == Zone.LOOP:
				rad2[k] = STRAIGHT_R
		lanes.append(pts)
		lane_seg.append(segs)
		lane_radius.append(rad2)
	_profile()
	_frames()
	_check_splits()
	queue_redraw()


# ---------------------------------------------------------------- incroci

## Trova dove il tracciato passa sopra se stesso e prepara ponti o incroci a raso.
func _find_crossings() -> void:
	var cell := 64.0
	var grid := {}
	for k in n:
		var key := Vector2i(floori(center[k].x / cell), floori(center[k].y / cell))
		if not grid.has(key):
			grid[key] = []
		grid[key].append(k)
	var pairs: Array = []
	for k in n:
		var key := Vector2i(floori(center[k].x / cell), floori(center[k].y / cell))
		for dx in range(-2, 3):
			for dy in range(-2, 3):
				var kk := key + Vector2i(dx, dy)
				if not grid.has(kk):
					continue
				for j in grid[kk]:
					if j <= k:
						continue
					var along := mini(j - k, n - (j - k))
					if along * STEP < 400.0:
						continue
					var d := center[k].distance_to(center[j])
					if d < EDGE * 2.0 + 20.0:
						pairs.append([k, j, d])
	# raggruppa le coppie vicine: ogni gruppo è un incrocio (o due tratti troppo vicini)
	var groups: Array = []
	for p in pairs:
		var placed := false
		for g in groups:
			if absi(p[0] - g["i"]) < 40 and absi(p[1] - g["j"]) < 40:
				if p[2] < g["d"]:
					g["i"] = p[0]
					g["j"] = p[1]
					g["d"] = p[2]
				placed = true
				break
		if not placed:
			groups.append({"i": p[0], "j": p[1], "d": p[2]})
	groups.sort_custom(func(a, b): return a["i"] < b["i"])
	for gi in groups.size():
		var g: Dictionary = groups[gi]
		var ti := (center[(g["i"] + 1) % n] - center[g["i"]]).normalized()
		var tj := (center[(g["j"] + 1) % n] - center[g["j"]]).normalized()
		var ang := rad_to_deg(absf(ti.angle_to(tj)))
		if ang > 90.0:
			ang = 180.0 - ang
		if ang < 35.0 or g["d"] > 30.0:
			warnings.append("tratti troppo vicini ai campioni %d e %d (%.0f px, %.0f°)" % [g["i"], g["j"], g["d"], ang])
			continue
		var kind: String = cross_kinds[crossings.size()] if crossings.size() < cross_kinds.size() else "level"
		crossings.append({"i": g["i"], "j": g["j"], "kind": kind})
		match kind:
			"over", "under":
				var top: int = g["j"] if kind == "over" else g["i"]
				var low: int = g["i"] if kind == "over" else g["j"]
				var half := int(BRIDGE_LEN / STEP * 0.5)
				for d in range(-half, half + 1):
					var k := posmod(top + d, n)
					if zones[k] != Zone.NONE and zones[k] != Zone.BRIDGE:
						warnings.append("il ponte dell'incrocio %d copre un'altra zona (campione %d)" % [crossings.size(), k])
						break
				for d in range(-half, half + 1):
					zones[posmod(top + d, n)] = Zone.BRIDGE
				for d in range(-20, 21):
					if zones[posmod(low + d, n)] != Zone.NONE:
						warnings.append("sotto il ponte %d c'è una zona speciale" % crossings.size())
						break
			_:
				var w := int((EDGE + 18.0) / STEP)
				for base in [g["i"], g["j"]]:
					for d in range(-w, w + 1):
						cross[posmod(base + d, n)] = 1


# ---------------------------------------------------------------- profilo 3D

func _runs(zone: int) -> Array:
	var out := []
	var k := 0
	# parti da un punto fuori dalla zona, così una zona a cavallo del traguardo resta intera
	var start := 0
	while start < n and zones[start] == zone:
		start += 1
	if start >= n:
		return [[0, n - 1]]
	k = 0
	while k < n:
		var kk := (start + k) % n
		if zones[kk] == zone:
			var s := kk
			var len := 0
			while k < n and zones[(start + k) % n] == zone:
				k += 1
				len += 1
			out.append([s, s + len - 1])   # la fine può superare n: usare posmod
		else:
			k += 1
	return out


func _profile() -> void:
	var step := length / n
	hgt.resize(n)
	bank.resize(n)
	var raw := PackedFloat32Array()
	raw.resize(n)
	# salita e discesa: la discesa riporta a zero
	var up_total := 0.0
	var down_len := 0
	for k in n:
		if zones[k] == Zone.UP:
			up_total += UP_SLOPE * step
		elif zones[k] == Zone.DOWN:
			down_len += 1
	var down_slope := up_total / maxf(down_len * step, 0.001)
	var h := 0.0
	for k in n:
		raw[k] = h
		match zones[k]:
			Zone.UP:
				h += UP_SLOPE * step
			Zone.DOWN:
				h = maxf(0.0, h - down_slope * step)
	# dosso del cambio corsia
	for run in _runs(Zone.CHANGER):
		var a: int = run[0]
		var b: int = run[1]
		for k in range(a, b + 1):
			var p := float(k - a) / maxf(b - a, 1)
			raw[k % n] += CHANGER_H * sin(PI * p)
	# ponti: rampa, tratto in piano, rampa
	features.clear()
	for run in _runs(Zone.BRIDGE):
		var a: int = run[0]
		var b: int = run[1]
		# rampe lunghe al massimo 245 px: i ponti lunghi (sopraelevate) hanno un lungo tratto in piano
		var rf := clampf(245.0 / maxf((b - a) * step, 1.0), 0.1, 0.38)
		for k in range(a, b + 1):
			var p := float(k - a) / maxf(b - a, 1)
			var f := 1.0
			if p < rf:
				f = smoothstep(0.0, rf, p)
			elif p > 1.0 - rf:
				f = smoothstep(1.0, 1.0 - rf, p)
			raw[k % n] += BRIDGE_H * f
		# si controlla la velocità appena finita la salita del ponte
		var top := a + roundi((rf + 0.02) * (b - a))
		crest[top % n] = 1
		features.append({"type": Zone.BRIDGE, "start": a % n, "end": b % n, "top": top % n})
	for run in _runs(Zone.LOOP):
		var top: int = (run[0] + run[1] + 1) / 2
		crest[top % n] = 2
		features.append({"type": Zone.LOOP, "start": run[0] % n, "end": run[1] % n, "top": top % n})
	features.sort_custom(func(x, y): return x["start"] < y["start"])
	# rampe del salto: sale prima, scende dopo
	jump_runs = _runs(Zone.JUMP)
	for run in jump_runs:
		for j in RAMP_N:
			var f := float(j + 1) / RAMP_N
			raw[(run[0] - RAMP_N + j + n) % n] += RAMP_H * f
			raw[(run[1] + 1 + j) % n] += RAMP_H * 0.75 * (1.0 - float(j) / RAMP_N)
	# smussa (tranne le rampe, che restano nette)
	for k in n:
		var acc := 0.0
		for d in range(-3, 4):
			acc += raw[(k + d + n) % n]
		hgt[k] = acc / 7.0
	for run in jump_runs:
		for j in RAMP_N:
			var a: int = (run[0] - RAMP_N + j + n) % n
			var b: int = (run[1] + 1 + j) % n
			hgt[a] = raw[a]
			hgt[b] = raw[b]
	# rampe di lancio: salgono dritte fino al bordo, poi la strada torna giù di colpo
	for kc in kicks:
		var len := posmod(int(kc["lip"]) - int(kc["start"]), n)
		for j in len + 1:
			var kk := posmod(int(kc["start"]) + j, n)
			hgt[kk] = raw[kk] + KICK_H * float(j) / maxf(len, 1)
	# bordo del salto sul canyon: da qui si vola
	for run in jump_runs:
		lip[posmod(run[0] - 1, n)] = 2
	# dossi: piccole gobbe una dietro l'altra (dopo lo smussamento, se no sparirebbero)
	var run_k := 0
	for k in n:
		if bumpy[k] == 1:
			var ph := float(posmod(run_k, BUMP_EVERY)) / BUMP_EVERY
			hgt[k] += BUMP_H * pow(sin(PI * ph), 2.0)
			run_k += 1
		else:
			run_k = 0
	# curve sopraelevate: il lato interno più basso
	var rawb := PackedFloat32Array()
	rawb.resize(n)
	for k in n:
		var r := radius_at(1.0, k)
		var amt := clampf(240.0 / maxf(r, 1.0), 0.0, 1.0)
		var deg := BANK_DEG
		if banked[k] == 1:
			amt = 1.0
			deg = BANK_PARA
		if zones[k] != Zone.NONE or cross[k] == 1 or _split_any(k):
			amt = 0.0
		rawb[k] = curv_sign[k] * deg_to_rad(deg) * amt
	for k in n:
		var acc := 0.0
		for d in range(-8, 9):
			acc += rawb[(k + d + n) % n]
		bank[k] = acc / 17.0


## Posizione, direzione e "alto" della pista in ogni campione (anche capovolta nel giro della morte).
func _frames() -> void:
	p3.resize(n)
	r3.resize(n)
	u3.resize(n)
	t3.resize(n)
	slope.resize(n)
	stretch.resize(n)
	var is_loop := PackedByteArray()
	is_loop.resize(n)
	var loop_up := PackedVector3Array()
	loop_up.resize(n)
	for k in n:
		var c := center[k]
		var b := bank[k]
		var lift := EDGE * absf(sin(b))
		p3[k] = Vector3(c.x, hgt[k] + lift, c.y)
		var nr := Vector3(normals[k].x, 0, normals[k].y)
		r3[k] = nr * cos(b) + Vector3(0, -sin(b), 0)
		is_loop[k] = 0
	# giri della morte: la pista sale in cerchio e si sposta di lato per non toccarsi
	var li := 0
	for run in _runs(Zone.LOOP):
		var a: int = run[0]
		var b: int = run[1] + 1
		var dir: Vector2 = _loops[li][1] if li < _loops.size() else Vector2.from_angle((center[(a + 1) % n] - center[a % n]).angle())
		li += 1
		var f := Vector3(dir.x, 0, dir.y)
		var base_h := hgt[a % n]
		for k in range(a, b):
			var u := float(k - a) / float(b - a)
			var th := TAU * u
			var c := center[k % n]
			p3[k % n] = Vector3(c.x, base_h, c.y) + f * LOOP_R * sin(th) + Vector3.UP * LOOP_R * (1.0 - cos(th))
			loop_up[k % n] = Vector3.UP * cos(th) - f * sin(th)
			is_loop[k % n] = 1
	for k in n:
		var d := p3[(k + 1) % n] - p3[(k - 1 + n) % n]
		var t := d.normalized()
		t3[k] = t
		if is_loop[k] == 1:
			var up := loop_up[k]
			var r := t.cross(up).normalized()
			r3[k] = r
			u3[k] = r.cross(t).normalized()
		else:
			var r := r3[k]
			var up := r.cross(t).normalized()
			r3[k] = t.cross(up).normalized()
			u3[k] = up
		# pendenza vera della strada (senza il piccolo sollevamento delle curve sopraelevate)
		if is_loop[k] == 1:
			slope[k] = t.y
		else:
			var dh := hgt[(k + 1) % n] - hgt[(k - 1 + n) % n]
			var ds := center[(k + 1) % n].distance_to(center[(k - 1 + n) % n])
			slope[k] = dh / sqrt(dh * dh + ds * ds + 0.0001)
		var flat := center[k].distance_to(center[(k + 1) % n])
		stretch[k] = p3[k].distance_to(p3[(k + 1) % n]) / maxf(flat, 0.001)


func _resample(raw: PackedVector2Array) -> void:
	var pts := raw.duplicate()
	pts.append(raw[0])
	var total := 0.0
	for i in pts.size() - 1:
		total += pts[i].distance_to(pts[i + 1])
	n = roundi(total / STEP)
	var step := total / n
	center.resize(n)
	var si := 0
	var s0 := 0.0
	var sl := pts[0].distance_to(pts[1])
	for k in n:
		var d := k * step
		while d > s0 + sl and si < pts.size() - 2:
			s0 += sl
			si += 1
			sl = pts[si].distance_to(pts[si + 1])
		center[k] = pts[si].lerp(pts[si + 1], clampf((d - s0) / maxf(sl, 0.0001), 0.0, 1.0))
	length = total


func _circum_r(a: Vector2, b: Vector2, c: Vector2) -> float:
	var cr := absf((b - a).cross(c - a))
	if cr < 0.5:
		return STRAIGHT_R
	return minf(a.distance_to(b) * b.distance_to(c) * c.distance_to(a) / (2.0 * cr), STRAIGHT_R)


# ---------------------------------------------------------------- interrogazioni

## Spostamento laterale di una corsia (anche a metà tra due corsie); con idx conta anche il bivio.
func lane_offset(lane_f: float, idx := -1.0) -> float:
	var i0 := clampi(floori(lane_f), 0, 2)
	var i1 := clampi(i0 + 1, 0, 2)
	var off0: float = LANE_OFFSETS[i0]
	var off1: float = LANE_OFFSETS[i1]
	if idx >= 0.0 and not split_ex.is_empty():
		off0 += _lerp_ex(i0, idx)
		off1 += _lerp_ex(i1, idx)
	return lerpf(off0, off1, lane_f - i0)


func _lerp_ex(L: int, idx: float) -> float:
	var ex: PackedFloat32Array = split_ex[L]
	var i := posmod(floori(idx), n)
	return lerpf(ex[i], ex[(i + 1) % n], idx - floorf(idx))


func pos_at(lane_f: float, idx: float) -> Vector2:
	var i := posmod(floori(idx), n)
	var j := (i + 1) % n
	var t := idx - floorf(idx)
	var c := center[i].lerp(center[j], t)
	var nr := normals[i].lerp(normals[j], t).normalized()
	return c + nr * lane_offset(lane_f, idx)


## Punto 3D della pista (in pixel): idx lungo la pista, o = spostamento laterale.
func pos3_at(idx: float, o: float) -> Vector3:
	var i := posmod(floori(idx), n)
	var j := (i + 1) % n
	var t := idx - floorf(idx)
	return p3[i].lerp(p3[j], t) + r3[i].lerp(r3[j], t).normalized() * o


func up_at(idx: float) -> Vector3:
	var i := posmod(floori(idx), n)
	return u3[i].lerp(u3[(i + 1) % n], idx - floorf(idx)).normalized()


func fwd_at(idx: float) -> Vector3:
	var i := posmod(floori(idx), n)
	return t3[i].lerp(t3[(i + 1) % n], idx - floorf(idx)).normalized()


func angle_at(idx: float) -> float:
	var i := posmod(floori(idx), n)
	return (center[(i + 2) % n] - center[(i - 1 + n) % n]).angle()


func seg_len(lane_f: float, i: int) -> float:
	var ii := posmod(i, n)
	var l0: PackedFloat32Array = lane_seg[clampi(floori(lane_f), 0, 2)]
	var l1: PackedFloat32Array = lane_seg[clampi(ceili(lane_f), 0, 2)]
	var base := lerpf(l0[ii], l1[ii], lane_f - floorf(lane_f))
	if zones[ii] == Zone.LOOP:
		return STEP * stretch[ii]
	return base * stretch[ii]


func radius_at(lane_f: float, i: int) -> float:
	var r: PackedFloat32Array = lane_radius[clampi(roundi(lane_f), 0, 2)]
	return r[posmod(i, n)]


func zone_at(i: int) -> int:
	return zones[posmod(i, n)]


func slope_at(i: int) -> float:
	return slope[posmod(i, n)]


func has_walls(i: int) -> bool:
	var ii := posmod(i, n)
	return zones[ii] != Zone.CHANGER and cross[ii] == 0


## Fondo della corsia nel campione i (asfalto, ghiaccio, sabbia, frecce turbo).
func surf_at(lane_f: float, i: int) -> int:
	if surf.is_empty():
		return Surf.ROAD
	return surf[clampi(roundi(lane_f), 0, 2)][posmod(i, n)]


## Vero se nel campione i una corsia del bivio è staccata dalle altre.
func _split_any(i: int) -> bool:
	if split_ex.is_empty():
		return false
	var ii := posmod(i, n)
	return absf(split_ex[0][ii]) > 0.01 or absf(split_ex[2][ii]) > 0.01


## Lo smistatore che comincia nel campione i (o vuoto).
## Varchi: in pochi punti a caso manca un pezzo di muro tra due corsie e ci si può passare.
## Solo su rettilinei piani con le pareti, lontano da ponti, bivi, smistatori e cambi corsia.
const GAP_LEN := 44        # campioni (il cambio di corsia ne usa 26)
const GAP_WARN := 30       # segni sulla strada prima del varco

func make_gaps(rng: RandomNumberGenerator, count: int) -> void:
	gaps.clear()
	gap_pair = PackedInt32Array()
	gap_pair.resize(n)
	gap_pair.fill(-1)
	var ok := PackedByteArray()
	ok.resize(n)
	for k in n:
		var good := zones[k] == Zone.NONE and cross[k] == 0 and tunnel[k] == 0 and crest[k] == 0 			and absf(curv_sign[k]) == 0.0 and absf(slope[k]) < 0.03 and hgt[k] < 2.0 and not _split_any(k) 			and bumpy[k] == 0 and banked[k] == 0
		ok[k] = 1 if good and deck[k] == 0 else 0
	for kc in kicks:
		for m in range(-10, posmod(int(kc["lip"]) - int(kc["start"]), n) + 90):
			ok[posmod(int(kc["start"]) + m, n)] = 0
	var cands: Array = []
	var span := GAP_LEN + GAP_WARN + 40
	for k in range(0, n, 6):
		var all := true
		for m in range(-GAP_WARN - 70, GAP_LEN + 50):
			if ok[posmod(k + m, n)] == 0:
				all = false
				break
		if all and k > 60:
			cands.append(k)
	var taken: Array = []
	var tries := 0
	while gaps.size() < count and not cands.is_empty() and tries < 200:
		tries += 1
		var k: int = cands[rng.randi() % cands.size()]
		var far := true
		for t in taken:
			if absi(posmod(k - t + n / 2, n) - n / 2) < span * 2:
				far = false
		if not far:
			continue
		taken.append(k)
		var pair := rng.randi() % 2
		gaps.append({"start": k, "end": k + GAP_LEN, "pair": pair})
		for m in GAP_LEN + 1:
			gap_pair[posmod(k + m, n)] = pair


## Varco vicino per chi è nella corsia L e vuole spostarsi verso dir: {} se non ce n'è.
## "into" = quanti campioni dopo l'inizio del varco (negativo se il varco deve ancora arrivare).
func gap_near(i: int, L: int, dir: int) -> Dictionary:
	var pair := L if dir > 0 else L - 1
	if pair < 0 or pair > 1:
		return {}
	for g in gaps:
		if g["pair"] != pair:
			continue
		var into := posmod(i - int(g["start"]) + n / 2, n) - n / 2
		if into >= -GAP_WARN and into <= GAP_LEN:
			return {"start": g["start"], "end": g["end"], "pair": pair, "into": into}
	return {}


## Vero se il muro tra la corsia L e L+1 è aperto nel campione k per un varco.
func gap_open(k: int, L: int) -> bool:
	return not gap_pair.is_empty() and gap_pair[posmod(k, n)] == L


func switch_at(i: int) -> Dictionary:
	var ii := posmod(i, n)
	for sw in switches:
		if posmod(ii - sw["start"], n) <= posmod(sw["end"] - sw["start"], n):
			return sw
	return {}


## Prossimo bivio entro max_k campioni: il bivio con "dist" (campioni) aggiunto, oppure vuoto.
func next_split(i: int, max_k: int) -> Dictionary:
	for sp in splits:
		var d := posmod(sp["start"] - i, n)
		if d <= max_k:
			var out: Dictionary = sp.duplicate()
			out["dist_k"] = d
			return out
	return {}


## Lo smistatore: dove si trova lateralmente (in corsie) e quanto è alta una macchina a metà (p da 0 a 1).
static func switch_lane(from: float, to: float, p: float, over: bool) -> float:
	if over:
		return lerpf(from, to, smoothstep(0.2, 0.8, p))
	return lerpf(from, to, smoothstep(0.3, 0.7, p))


static func switch_height(p: float) -> float:
	return SWITCH_H * smoothstep(0.0, 0.3, p) * smoothstep(1.0, 0.7, p)


static func _smoother(x: float) -> float:
	return x * x * x * (x * (x * 6.0 - 15.0) + 10.0)


## Controlla che la corsia del bivio non tocchi altre parti della pista e trova il percorso migliore.
func _check_splits() -> void:
	for sp in splits:
		var L: int = sp["lane"]
		var a: int = sp["start"]
		var len := posmod(sp["end"] - a, n)
		var pts: PackedVector2Array = lanes[L]
		for m in range(0, len + 1, 2):
			var k := posmod(a + m, n)
			for j in range(0, n, 2):
				if absi(posmod(j - k + n / 2, n) - n / 2) < 120:
					continue
				if pts[k].distance_to(center[j]) < EDGE * 2.0 + 10.0:
					warnings.append("il bivio al campione %d tocca la pista al campione %d" % [a, j])
					break
			if warnings.size() > 0 and str(warnings[-1]).begins_with("il bivio"):
				break
		# tempo stimato con una macchina media sulle due strade (corsia del bivio e corsia vicina)
		var other := 1
		var t_split := _route_time(L, a, len)
		var t_main := _route_time(other, a, len)
		sp["best"] = "split" if t_split < t_main else "main"
		sp["t_split"] = t_split
		sp["t_main"] = t_main


func _route_time(L: int, a: int, len: int) -> float:
	var t := 0.0
	var segs: PackedFloat32Array = lane_seg[L]
	var rad: PackedFloat32Array = lane_radius[L]
	for m in len:
		var k := posmod(a + m, n)
		var v := 480.0
		var lim := sqrt(945.0 * rad[k]) * (0.6 if surf[L][k] == Surf.ICE else 1.0)
		v = minf(v, lim)
		match surf[L][k]:
			Surf.SAND:
				v *= 0.7
			Surf.ARROWS:
				v *= 1.3
		t += segs[k] * stretch[k] / maxf(v, 1.0)
	return t


## Indice del primo campione di una zona dopo i (entro max_k campioni), oppure -1.
func next_zone(i: int, zone: int, max_k: int) -> int:
	for k in max_k:
		if zones[posmod(i + k, n)] == zone:
			return k
	return -1


## Prossimo ponte o giro della morte entro max_k campioni: {type, top, dist (campioni), climb (px)}.
func next_feature(i: int, max_k: int) -> Dictionary:
	for k in max_k:
		var j := posmod(i + k, n)
		if crest[j] == 1 or crest[j] == 2:
			var ii := posmod(i, n)
			return {"type": Zone.BRIDGE if crest[j] == 1 else Zone.LOOP, "top": j, "dist": k,
				"climb": p3[j].y - p3[ii].y}
	return {}


## Lunghezza di un tratto della pista da i a i+k (in pixel veri, contando salite e giri della morte).
func dist_px(i: int, k: int, lane_f := 1.0) -> float:
	var d := 0.0
	for m in k:
		d += seg_len(lane_f, i + m)
	return d


# ---------------------------------------------------------------- disegno (vista dall'alto, per le prove)

func _closed(p: PackedVector2Array) -> PackedVector2Array:
	var c := p.duplicate()
	c.append(p[0])
	return c


func _draw() -> void:
	if n == 0:
		return
	var half := EDGE + 5.0
	draw_polyline(_closed(center), Color("2b2b2b"), half * 2 + 16, false)
	draw_polyline(_closed(center), Color("eeeae0"), half * 2, false)
	for L in 3:
		draw_polyline(_closed(lanes[L]), lane_colors[L], LANE_W - 7, false)
