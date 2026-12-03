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


## Grafica di serie stampata sulla scocca: una per stile, proiettata dall'alto (top) e di fianco (side).
## A = colore di contrasto, B = nero, C = accento. Tela 256x384 (muso in alto) e 384x96 (muso a sinistra).
const NUM7 := "<circle cx='%d' cy='%d' r='%d' fill='white'/><path transform='translate(%d %d) rotate(%d) scale(%f)' d='M-14 -20 L14 -20 L14 -11 L0 21 L-11 21 L3 -9 L-14 -9 Z' fill='#111'/>"
const GRAPHICS := {
	"bo_wedge": ["<path d='M116 0H140V384H116Z' fill='A'/><path d='M146 0H152V384H146Z M104 0H110V384H104Z' fill='C'/><path d='M0 120L70 60V84L0 150Z M256 120L186 60V84L256 150Z' fill='B'/><path d='M0 300L80 250V384H0Z M256 300L176 250V384H256Z' fill='B'/><path d='M0 290L80 240V247L0 297Z M256 290L176 240V247L256 297Z' fill='C'/>", "<path d='M120 60L300 36V52L120 76Z' fill='C'/>"],
	"bo_classic": ["<path d='M96 0H118V384H96Z M138 0H160V384H138Z' fill='A'/><path d='M0 0H256V26H0Z' fill='A'/>", "<path d='M0 62H384V72H0Z' fill='A'/>"],
	"bo_drop": ["<path d='M128 10L170 190L128 384L86 190Z' fill='A'/><path d='M128 40L156 190L128 360L100 190Z' fill='C'/>", "<path d='M40 70Q200 30 380 64V70Q200 44 40 78Z' fill='A'/>"],
	"bo_formula": ["<path d='M118 0H138V384H118Z' fill='A'/><path d='M0 200L90 170V210L0 250Z M256 200L166 170V210L256 250Z' fill='C'/><path d='M20 300H236V384H20Z' fill='B'/>", "<path d='M110 50H330V64H110Z' fill='A'/>"],
	"bo_shield": ["<path d='M0 0H256V70L128 110L0 70Z' fill='B'/><path d='M0 74L128 114L256 74V84L128 124L0 84Z' fill='C'/><path d='M0 300H256V318H0Z' fill='A'/>", "<path d='M0 52L384 40V96H0Z' fill='B'/><path d='M0 46L384 34V40L0 52Z' fill='C'/>"],
	"bo_diffuser": ["<path d='M0 0H110L60 384H0Z' fill='A'/><path d='M112 0H122L72 384H62Z' fill='C'/><path d='M200 230L256 190V384H180Z' fill='B'/>", "<path d='M90 70L384 30V60L90 80Z' fill='C'/>"],
}

const PAINT_SHADER := """
shader_type spatial;
render_mode cull_disabled;
uniform vec3 base : source_color;
uniform float metal = 0.0;
uniform float rough = 0.2;
uniform float coat = 1.0;
uniform float flakes = 0.0;
uniform float pearl = 0.0;
uniform float gfx = 1.0;
uniform sampler2D top_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D side_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
varying vec3 lp;
varying vec3 ln;
void vertex() { lp = VERTEX; ln = NORMAL; }
float h3(vec3 p) { return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453); }
void fragment() {
	vec3 c = base;
	vec3 n = normalize(ln);
	// disegni stampati: dall'alto sulle superfici che guardano in su, di fianco sulle fiancate
	vec4 t = texture(top_tex, vec2(lp.x / 1.06 + 0.5, lp.z / 1.48 + 0.5));
	vec4 s = texture(side_tex, vec2(lp.z / 1.48 + 0.5, 1.0 - (lp.y - 0.02) / 0.22));
	float side = smoothstep(0.62, 0.74, abs(n.x));
	vec4 g = mix(t, s, side);
	float printed = g.a * gfx * step(abs(n.z), 0.9);
	c = mix(c, g.rgb, printed);
	float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	c = mix(c, c.brg * 0.6 + vec3(0.25), pearl * pow(1.0 - ndv, 2.5));
	float fl = h3(floor(lp * 420.0));
	float near = clamp(1.5 / max(-VERTEX.z, 0.01) - 0.2, 0.0, 1.0);
	c *= 1.0 + (fl - 0.5) * 0.5 * flakes * near;
	ALBEDO = c * COLOR.r;
	AO = COLOR.r;
	METALLIC = metal * (1.0 - printed * 0.8);
	ROUGHNESS = rough;
	SPECULAR = 0.55;
	CLEARCOAT = coat;
	CLEARCOAT_ROUGHNESS = 0.03;
}
"""
static var _paint_sh: Shader
static var _gfx_tex := {}


static func _svg_tex(body: String, w: int, h: int, scale: float) -> Texture2D:
	var img := Image.new()
	var svg := "<svg xmlns='http://www.w3.org/2000/svg' width='%d' height='%d' viewBox='0 0 %d %d'>%s</svg>" % [w, h, w, h, body]
	if img.load_svg_from_string(svg, scale) != OK:
		img = Image.create(4, 4, false, Image.FORMAT_RGBA8)
	img.fix_alpha_edges()
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func paint_shader(finish: String, col: Color, body_id: String, gfx := true) -> ShaderMaterial:
	var f: Dictionary = FINISHES.get(finish, FINISHES["lucido"])
	if _paint_sh == null:
		_paint_sh = Shader.new()
		_paint_sh.code = PAINT_SHADER
	var m := ShaderMaterial.new()
	m.shader = _paint_sh
	m.set_shader_parameter("base", col)
	m.set_shader_parameter("metal", f["metal"])
	m.set_shader_parameter("rough", f["rough"])
	m.set_shader_parameter("coat", f["coat"])
	m.set_shader_parameter("flakes", 1.0 if finish == "metal" else (0.5 if finish == "perla" else 0.0))
	m.set_shader_parameter("pearl", 0.7 if finish == "perla" else 0.0)
	m.set_shader_parameter("gfx", 1.0 if gfx and GRAPHICS.has(body_id) else 0.0)
	if gfx and GRAPHICS.has(body_id):
		var light := col.get_luminance() > 0.55
		var key := "%s_%s_%s" % [body_id, light, col.to_html(false)]
		if not _gfx_tex.has(key):
			var acc := Color.from_hsv(fposmod(col.h + 0.5, 1.0), 0.85, 0.95) if col.s > 0.25 else Color("e53935")
			var out := []
			for i in 2:
				var d: String = GRAPHICS[body_id][i]
				d = d.replace("'A'", "'#16181c'" if light else "'#f4f4f0'").replace("'B'", "'#111318'").replace("'C'", "'#%s'" % acc.to_html(false))
				out.append(d)
			# numero di gara sul cofano, leggibile da davanti
			out[0] += NUM7 % [128, 68, 24, 128, 68, 180, 0.75]
			_gfx_tex[key] = [_svg_tex(out[0], 256, 384, 2.0), _svg_tex(out[1], 384, 96, 2.0)]
		m.set_shader_parameter("top_tex", _gfx_tex[key][0])
		m.set_shader_parameter("side_tex", _gfx_tex[key][1])
	return m


# ---------------------------------------------------------------- riflessi da studio

## Cielo "da studio fotografico" usato solo per i riflessi: pannelli luminosi su fondo scuro.
static func studio(e: Environment, energy := 1.0) -> void:
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """
shader_type sky;
uniform float energy = 1.0;
float panel(vec2 p, vec2 c, vec2 s) {
	vec2 d = abs(p - c) - s;
	return 1.0 - smoothstep(-0.02, 0.05, max(d.x, d.y));
}
void sky() {
	vec3 d = EYEDIR;
	vec3 c = mix(vec3(0.07, 0.075, 0.085), vec3(0.2, 0.22, 0.25), smoothstep(-0.2, 0.9, d.y));
	if (d.y > 0.05) {
		vec2 p = d.xz / (d.y + 0.15);
		for (int i = -1; i <= 1; i++) { c += vec3(1.0, 0.98, 0.94) * 2.6 * panel(p, vec2(float(i) * 1.15, 0.0), vec2(0.16, 1.5)); }
	}
	c += vec3(0.75, 0.87, 1.0) * 0.9 * panel(vec2(atan(d.x, d.z), d.y), vec2(1.3, 0.3), vec2(0.5, 0.12));
	c += vec3(1.0, 0.85, 0.7) * 0.7 * panel(vec2(atan(d.x, d.z), d.y), vec2(-1.7, 0.28), vec2(0.45, 0.12));
	COLOR = c * energy;
}
"""
	sm.shader = sh
	sm.set_shader_parameter("energy", energy)
	var sky := Sky.new()
	sky.sky_material = sm
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	e.sky = sky
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY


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
