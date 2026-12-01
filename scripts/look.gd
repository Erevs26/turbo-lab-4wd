extends RefCounted
## Aspetto della macchina: vernici (finiture), adesivi della livrea e ambienti luminosi condivisi.
##
## Livrea salvata per ogni macchina: [{"id", "p": [x,y,z], "n": [x,y,z], "rot", "size", "col"}]
## con posizione e normale nel sistema della macchina (lo stesso dei pezzi).

const BODY_LAYER := 2          # strato 2: solo la scocca riceve gli adesivi

const FINISHES := {
	"lucido": {"name": "Lucido", "metal": 0.0, "rough": 0.22, "coat": 1.0},
	"metal": {"name": "Metallizzato", "metal": 0.65, "rough": 0.3, "coat": 1.0},
	"perla": {"name": "Perlato", "metal": 0.3, "rough": 0.18, "coat": 1.0, "rim": 0.6},
	"opaco": {"name": "Opaco", "metal": 0.0, "rough": 0.75, "coat": 0.0},
	"cromo": {"name": "Cromato", "metal": 1.0, "rough": 0.06, "coat": 0.4},
}

## Adesivi: disegni bianchi (prendono il colore scelto), viewBox 0 0 128 128.
const STICKERS := {
	"stella": {"name": "Stella", "svg": "<path d='M64 6 L80 46 L123 48 L89 75 L101 118 L64 93 L27 118 L39 75 L5 48 L48 46 Z'/>"},
	"fulmine": {"name": "Fulmine", "svg": "<path d='M74 4 L22 72 L58 72 L44 124 L106 50 L68 50 L86 4 Z'/>"},
	"fiamme": {"name": "Fiamme", "svg": "<path d='M4 100 C30 96 40 80 46 64 C50 82 60 88 70 86 C66 70 74 52 90 44 C86 62 96 74 110 74 C104 62 112 48 124 42 C122 74 108 104 76 114 C52 122 24 118 4 100 Z'/>"},
	"striscia": {"name": "Strisce", "svg": "<rect x='30' y='0' width='26' height='128'/><rect x='72' y='0' width='26' height='128'/>"},
	"scacchi": {"name": "Scacchi", "svg": "<rect x='0' y='0' width='32' height='32'/><rect x='64' y='0' width='32' height='32'/><rect x='32' y='32' width='32' height='32'/><rect x='96' y='32' width='32' height='32'/><rect x='0' y='64' width='32' height='32'/><rect x='64' y='64' width='32' height='32'/><rect x='32' y='96' width='32' height='32'/><rect x='96' y='96' width='32' height='32'/>"},
	"cerchio": {"name": "Bersaglio", "svg": "<path fill-rule='evenodd' d='M64 4 A60 60 0 1 0 64.01 4 Z M64 26 A38 38 0 1 1 63.99 26 Z'/><circle cx='64' cy='64' r='22'/>"},
	"freccia": {"name": "Freccia", "svg": "<path d='M4 50 L76 50 L76 20 L124 64 L76 108 L76 78 L4 78 Z'/>"},
	"cuore": {"name": "Cuore", "svg": "<path d='M64 118 C20 84 4 62 4 38 C4 18 20 6 38 6 C50 6 60 14 64 24 C68 14 78 6 90 6 C108 6 124 18 124 38 C124 62 108 84 64 118 Z'/>"},
	"artiglio": {"name": "Artiglio", "svg": "<path d='M20 6 L36 6 L48 122 L40 122 Z'/><path d='M56 2 L72 2 L76 126 L68 126 Z'/><path d='M92 6 L108 6 L96 122 L88 122 Z'/>"},
	"onda": {"name": "Onda", "svg": "<path d='M0 70 C20 40 40 40 64 64 C88 88 108 88 128 58 L128 92 C108 122 88 122 64 98 C40 74 20 74 0 104 Z'/>"},
	"ala": {"name": "Ali", "svg": "<path d='M64 60 C50 30 24 20 2 22 C14 30 18 38 16 46 C26 46 34 52 36 58 C26 58 18 62 14 70 C34 68 50 72 64 86 C78 72 94 68 114 70 C110 62 102 58 92 58 C94 52 102 46 112 46 C110 38 114 30 126 22 C104 20 78 30 64 60 Z'/>"},
	"numero": {"name": "Numero 7", "svg": "<path fill-rule='evenodd' d='M64 2 A62 62 0 1 0 64.01 2 Z M38 32 L94 32 L94 44 L66 102 L50 102 L76 46 L38 46 Z'/>"},
}

static var _tex := {}


static func sticker_texture(id: String) -> Texture2D:
	if _tex.has(id):
		return _tex[id]
	var s: Dictionary = STICKERS.get(id, STICKERS["stella"])
	var svg := "<svg xmlns='http://www.w3.org/2000/svg' width='128' height='128' viewBox='0 0 128 128' fill='white'>%s</svg>" % s["svg"]
	var img := Image.new()
	var err := img.load_svg_from_string(svg, 2.0)
	if err != OK:
		img = Image.create(8, 8, false, Image.FORMAT_RGBA8)
		img.fill(Color.WHITE)
	img.generate_mipmaps()
	var t := ImageTexture.create_from_image(img)
	_tex[id] = t
	return t


# ---------------------------------------------------------------- vernice

## Materiale della scocca: il colore arriva dai vertici (strisce e fianchi più scuri).
static func paint_material(finish: String, alpha := 1.0) -> StandardMaterial3D:
	var f: Dictionary = FINISHES.get(finish, FINISHES["lucido"])
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.metallic = f["metal"]
	m.metallic_specular = 0.6
	m.roughness = f["rough"]
	if float(f["coat"]) > 0.0:
		m.clearcoat_enabled = true
		m.clearcoat = f["coat"]
		m.clearcoat_roughness = 0.04
	if f.has("rim"):
		m.rim_enabled = true
		m.rim = f["rim"]
		m.rim_tint = 0.8
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if alpha < 1.0:
		m.albedo_color = Color(1, 1, 1, alpha)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


# ---------------------------------------------------------------- livrea

## Base orientata per un adesivo: y lungo la normale, ruotato di rot attorno ad essa.
static func sticker_basis(n: Vector3, rot: float) -> Basis:
	n = n.normalized()
	var ref := Vector3(0, 0, 1)
	if absf(n.dot(ref)) > 0.95:
		ref = Vector3(1, 0, 0)
	var z := (ref - n * ref.dot(n)).normalized()
	var x := n.cross(z)
	return Basis(n, rot) * Basis(x, n, z)


static func make_decal(s: Dictionary) -> Decal:
	var d := Decal.new()
	var size := float(s.get("size", 0.25))
	d.size = Vector3(size, 0.22, size)
	d.texture_albedo = sticker_texture(str(s.get("id", "stella")))
	d.modulate = Color.html(str(s.get("col", "ffffff")))
	d.cull_mask = 1 << (BODY_LAYER - 1)
	d.upper_fade = 0.0
	d.lower_fade = 0.0
	d.normal_fade = 0.35
	d.albedo_mix = 1.0
	var p: Array = s.get("p", [0, 0, 0])
	var nn: Array = s.get("n", [0, 1, 0])
	var nv := Vector3(nn[0], nn[1], nn[2])
	d.transform = Transform3D(sticker_basis(nv, float(s.get("rot", 0.0))), Vector3(p[0], p[1], p[2]))
	return d


## Mette gli adesivi sulla macchina (root = nodo in cui è stata costruita).
static func apply_livery(root: Node3D, livery: Array) -> void:
	var old := root.find_child("livery", true, false)
	var parent: Node = root
	if old:
		parent = old.get_parent()
		parent.remove_child(old)
		old.free()
	var holder := Node3D.new()
	holder.name = "livery"
	parent.add_child(holder)
	for s in livery:
		if typeof(s) == TYPE_DICTIONARY:
			holder.add_child(make_decal(s))


# ---------------------------------------------------------------- ambiente

## Ritocchi comuni a tutti gli ambienti 3D: tonalità realistica, occlusione e bagliore.
static func polish_env(e: Environment, glow := 0.35) -> void:
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	e.tonemap_exposure = 1.0
	e.ssao_enabled = true
	e.ssao_radius = 0.6
	e.ssao_intensity = 1.6
	e.ssao_power = 1.4
	e.glow_enabled = glow > 0.0
	e.glow_intensity = glow
	e.glow_strength = 0.9
	e.glow_bloom = 0.04
	e.glow_hdr_threshold = 1.1
	e.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	e.adjustment_enabled = true
	e.adjustment_saturation = 1.08
	e.adjustment_contrast = 1.04


static func sun(parent: Node3D, rot: Vector3, energy := 1.0, col := Color.WHITE, dist := 30.0) -> DirectionalLight3D:
	var s := DirectionalLight3D.new()
	s.rotation_degrees = rot
	s.light_energy = energy
	s.light_color = col
	s.shadow_enabled = true
	s.shadow_blur = 1.5
	s.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	s.directional_shadow_max_distance = dist
	s.light_angular_distance = 0.8
	parent.add_child(s)
	return s
