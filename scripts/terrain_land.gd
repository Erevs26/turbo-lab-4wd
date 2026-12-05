extends RefCounted
## Paesaggio vero intorno alla pista con Terrain3D (addons/terrain_3d): la pista corre in una valle
## spianata e intorno salgono montagne, pareti di canyon o un vulcano, con laghi o lava nelle conche.
## Si usa per le piste il cui tema ha "t3d" (vedi tracks.gd). Se Terrain3D non c'è, torna null e la
## vista usa il terreno piatto di sempre.
##
## t3d: {"seed", "h" altezza dei monti, "near" piano intorno alla pista, "far" quanto dura la salita,
##       "flat", "slope", "top" colori (piano, pareti, cime), "snow" quota della neve (0 = niente),
##       "basin" "lake"/"lava"/"" , "basin_k" quante conche, "volcano" true, "ridge" pareti a strati}

const CELL := 1.0          # metri (unità 3D) tra due punti del terreno


var ox := 0.0              # angolo della griglia (unità 3D)
var oz := 0.0
var nx := 0
var nz := 0
var hmap := PackedFloat32Array()
var water := -100.0        # quota di laghi o lava (-100 = niente)
var crater := Vector4.ZERO   # vulcano: centro del cratere (x, quota, z) e raggio (0 = niente)
var node: Node3D = null
var dist := PackedFloat32Array()   # distanza (celle) dalla pista


static func available() -> bool:
	return ClassDB.class_exists("Terrain3D")


## Costruisce il paesaggio sotto parent. pts: punti della pista sul piano (unità 3D).
func build(parent: Node3D, pts: PackedVector2Array, center: Vector2, half: Vector2, cfg: Dictionary) -> bool:
	if not available():
		return false
	var margin := float(cfg.get("margin", 130.0))
	ox = floorf(center.x - half.x - margin)
	oz = floorf(center.y - half.y - margin)
	nx = int(ceilf((half.x + margin) * 2.0 / CELL)) + 1
	nz = int(ceilf((half.y + margin) * 2.0 / CELL)) + 1
	dist = _distance(pts)
	_heights(dist, cfg)
	var t := ClassDB.instantiate("Terrain3D") as Node3D
	t.name = "Paesaggio"
	t.set("free_editor_textures", false)   # le trame sono fatte qui, non salvate su file
	parent.add_child(t)
	node = t
	t.set("vertex_spacing", CELL)
	var mat = t.get("material")
	mat.set("world_background", 0)          # NONE: fuori dalla mappa niente terreno finto
	mat.set("auto_shader_enabled", true)
	mat.call("set_shader_param", "auto_slope", float(cfg.get("auto_slope", 1.6)))
	mat.call("set_shader_param", "auto_height_reduction", 0.0)
	mat.call("set_shader_param", "blend_sharpness", 0.85)
	var assets = t.get("assets")
	assets.call("set_texture_asset", 0, _tex_asset("piano", cfg.get("flat", Color("5d7a3a")), 0.07, 11))
	assets.call("set_texture_asset", 1, _tex_asset("roccia", cfg.get("slope", Color("6e655c")), 0.05, 23, bool(cfg.get("ridge", false))))
	# immagine delle quote e dei colori (neve in cima, terra bruciata vicino alla lava...)
	var img := Image.create_empty(nx, nz, false, Image.FORMAT_RF)
	var col := Image.create_empty(nx, nz, false, Image.FORMAT_RGBA8)
	var snow := float(cfg.get("snow", 0.0))
	var top: Color = cfg.get("top", Color.WHITE)
	var basin_col: Color = cfg.get("shore", Color(0.55, 0.5, 0.45))
	for z in nz:
		for x in nx:
			var h := hmap[z * nx + x]
			img.set_pixel(x, z, Color(h, 0, 0, 1))
			var c := Color.WHITE
			if snow > 0.0 and h > snow:
				c = Color.WHITE.lerp(top, clampf((h - snow) / 6.0, 0.0, 1.0))
			if water > -50.0 and h < water + 1.2:
				c = c.lerp(basin_col, clampf((water + 1.2 - h) / 1.2, 0.0, 1.0))
			col.set_pixel(x, z, c)
	t.set("region_size", 256)
	t.get("data").call("import_images", [img, null, col], Vector3(ox, 0, oz), 0.0, 1.0)
	return true


## Maschera per il prato vicino alla pista: bianco dove la pista corre in piano (d < r metri).
## Torna [texture, rect (x, z, larghezza, profondità)].
func clip_mask(r: float) -> Array:
	var im := Image.create_empty(nx, nz, false, Image.FORMAT_L8)
	for z in nz:
		for x in nx:
			var v := 1.0 - smoothstep(r - 1.5, r, dist[z * nx + x] * CELL)
			im.set_pixel(x, z, Color(v, v, v))
	return [ImageTexture.create_from_image(im), Vector4(ox, oz, nx * CELL, nz * CELL)]


## Quota del terreno nel punto p (unità 3D), per mettere alberi e rocce.
func height_at(p: Vector2) -> float:
	if node != null:
		var hh = node.get("data").call("get_height", Vector3(p.x, 0, p.y))
		if typeof(hh) == TYPE_FLOAT and not is_nan(hh):
			return hh
	var fx := (p.x - ox) / CELL
	var fz := (p.y - oz) / CELL
	var x0 := clampi(floori(fx), 0, nx - 2)
	var z0 := clampi(floori(fz), 0, nz - 2)
	var ax := clampf(fx - x0, 0.0, 1.0)
	var az := clampf(fz - z0, 0.0, 1.0)
	var a := lerpf(hmap[z0 * nx + x0], hmap[z0 * nx + x0 + 1], ax)
	var b := lerpf(hmap[(z0 + 1) * nx + x0], hmap[(z0 + 1) * nx + x0 + 1], ax)
	return lerpf(a, b, az)


## Distanza (in celle) di ogni punto dalla pista: si segnano i punti della pista e poi due passate.
func _distance(pts: PackedVector2Array) -> PackedFloat32Array:
	var d := PackedFloat32Array()
	d.resize(nx * nz)
	d.fill(1e6)
	for p in pts:
		var x := roundi((p.x - ox) / CELL)
		var z := roundi((p.y - oz) / CELL)
		if x >= 0 and x < nx and z >= 0 and z < nz:
			d[z * nx + x] = 0.0
	var D := 1.4142
	for z in nz:
		for x in nx:
			var i := z * nx + x
			var v := d[i]
			if x > 0:
				v = minf(v, d[i - 1] + 1.0)
			if z > 0:
				v = minf(v, d[i - nx] + 1.0)
				if x > 0:
					v = minf(v, d[i - nx - 1] + D)
				if x < nx - 1:
					v = minf(v, d[i - nx + 1] + D)
			d[i] = v
	for z in range(nz - 1, -1, -1):
		for x in range(nx - 1, -1, -1):
			var i := z * nx + x
			var v := d[i]
			if x < nx - 1:
				v = minf(v, d[i + 1] + 1.0)
			if z < nz - 1:
				v = minf(v, d[i + nx] + 1.0)
				if x < nx - 1:
					v = minf(v, d[i + nx + 1] + D)
				if x > 0:
					v = minf(v, d[i + nx - 1] + D)
			d[i] = v
	return d


func _heights(dist: PackedFloat32Array, cfg: Dictionary) -> void:
	var H := float(cfg.get("h", 40.0))
	var near := float(cfg.get("near", 16.0))
	var far := float(cfg.get("far", 45.0))
	var ridge := bool(cfg.get("ridge", false))
	var n1 := FastNoiseLite.new()
	n1.seed = int(cfg.get("seed", 1))
	n1.frequency = float(cfg.get("freq", 0.012))
	n1.fractal_octaves = 5
	var n2 := FastNoiseLite.new()
	n2.seed = int(cfg.get("seed", 1)) + 7
	n2.frequency = 0.02
	var basin := str(cfg.get("basin", ""))
	if basin != "":
		water = float(cfg.get("water", -0.6))
	# vulcano: il punto più lontano dalla pista (dentro la mappa) diventa la cima
	var vpos := Vector2(-1, -1)
	var vr := 0.0
	if bool(cfg.get("volcano", false)):
		var best := 0.0
		# dentro il rettangolo della pista (così si vede dalla gara), lontano dalla strada
		var m := int(float(cfg.get("margin", 130.0)) / CELL)
		for z in range(m, nz - m, 2):
			for x in range(m, nx - m, 2):
				var dd := dist[z * nx + x]
				if dd > best:
					best = dd
					vpos = Vector2(x, z)
		vr = clampf(best * 2.2, 30.0, 140.0)
		var H0 := float(cfg.get("h", 40.0))
		crater = Vector4(ox + vpos.x * CELL, H0 * 1.9 * pow(0.86, 1.6) - H0 * 0.2, oz + vpos.y * CELL, vr * 0.12)
	hmap.resize(nx * nz)
	for z in nz:
		for x in nx:
			var i := z * nx + x
			var d := dist[i] * CELL
			var rise := smoothstep(near, near + far, d)
			var n := n1.get_noise_2d(x, z) * 0.5 + 0.5
			var h := 0.0
			if ridge:
				# pareti a gradoni: salgono a scalini come gli strati di roccia
				var raw := H * rise * (0.6 + 0.4 * n)
				var st := 4.0
				h = floorf(raw / st) * st + smoothstep(0.55, 1.0, fmod(raw, st) / st) * st
			else:
				h = H * rise * (0.35 + 0.65 * n * n)
			# piccole ondulazioni anche vicino alla pista (ma la pista resta in piano)
			h += smoothstep(near * 0.6, near, d) * n2.get_noise_2d(x, z) * 0.6
			if vr > 0.0:
				var r := Vector2(x, z).distance_to(vpos) * CELL
				if r < vr:
					var k := 1.0 - r / vr
					h = maxf(h, H * 1.9 * pow(k, 1.6) * smoothstep(near * 0.85, near * 0.85 + 8.0, d))
					if r < vr * 0.14:   # cratere
						h -= (1.0 - r / (vr * 0.14)) * H * 0.6
			if basin != "":
				h = maxf(h, water + 0.25)    # niente pozze per caso: l'acqua solo nelle conche
			if basin != "" and d > near + 8.0:
				var b := n2.get_noise_2d(x * 0.45 + 300.0, z * 0.45)
				var thr := float(cfg.get("basin_k", 0.15))
				if b > thr:
					var edge := float(mini(mini(x, nx - 1 - x), mini(z, nz - 1 - z))) * CELL
					var depth := smoothstep(thr, thr + 0.2, b) * smoothstep(20.0, 40.0, edge)
					h = lerpf(h, water - 2.0, depth * smoothstep(near + 8.0, near + 22.0, d))
			if d < near * 0.85:
				h = minf(h, -0.07)    # sotto la pista: appena più basso della strada
			hmap[i] = h


## Trama del terreno fatta a mano: rumore a due scale (con strati per le pareti del canyon).
func _tex_asset(nm: String, base: Color, uv: float, sd: int, strata := false) -> Resource:
	var n := FastNoiseLite.new()
	n.seed = sd
	n.frequency = 0.03
	n.fractal_octaves = 4
	var size := 256
	var im := n.get_seamless_image(size, size)
	im.convert(Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var v := im.get_pixel(x, y).r
			var c := base.darkened(0.22).lerp(base.lightened(0.14), v)
			if strata:
				var band := 0.5 + 0.5 * sin(float(y) / size * TAU * 9.0 + v * 2.0)
				c = c.lerp(base.darkened(0.35), band * 0.35)
			c.a = v
			im.set_pixel(x, y, c)
	im.generate_mipmaps()
	var ta: Resource = ClassDB.instantiate("Terrain3DTextureAsset")
	ta.set("name", nm)
	ta.set("albedo_texture", ImageTexture.create_from_image(im))
	ta.set("uv_scale", uv)
	return ta
