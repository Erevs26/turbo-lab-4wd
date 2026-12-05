extends RefCounted
## Luci e ambiente "fotografici" per gara, garage e banco dell'officina.
## Leggeri per il renderer Mobile: niente GI, cielo procedurale a basso costo, nebbia di profondità,
## ombre morbide del sole, tonemap AgX con esposizione e saturazione tenute basse (meno "cartone").
## Tutte le funzioni sono idempotenti: si possono chiamare più volte sullo stesso Environment.
##
## Uso:
##   EnvLook.apply_garage(env)      dopo Look.polish_env/Look.studio in garage.gd
##   EnvLook.apply_workshop(env)    dopo Look.polish_env/Look.studio in workshop.gd
##   EnvLook.apply_race(env, th)    (lo chiama già race_view3d.gd)

const SKY_SHADER := """
shader_type sky;
render_mode use_debanding;
uniform vec3 c_top = vec3(0.12, 0.3, 0.7);
uniform vec3 c_hor = vec3(0.6, 0.7, 0.8);
uniform vec3 c_ground = vec3(0.2, 0.2, 0.2);
uniform float clouds = 0.6;
uniform float night = 0.0;
uniform float energy = 1.0;
float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vn(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) { float r = 0.0; float a = 0.5; for (int i = 0; i < 5; i++) { r += a * vn(p); p = p * 2.03 + 7.1; a *= 0.5; } return r; }
void sky() {
	vec3 d = EYEDIR;
	float y = d.y;
	// gradiente fisico: cielo più chiaro e lattiginoso vicino all'orizzonte
	vec3 c = mix(c_hor, c_top, pow(clamp(y, 0.0, 1.0), 0.5));
	c = mix(c, c_hor * 1.08, exp(-max(y, 0.0) * 14.0) * 0.55);
	float sd = 0.0;
	vec3 sc = vec3(1.0);
	if (LIGHT0_ENABLED) {
		sd = max(dot(d, LIGHT0_DIRECTION), 0.0);
		sc = LIGHT0_COLOR;
		// alone del sole (Mie) e disco
		c += sc * (pow(sd, 6.0) * 0.18 + pow(sd, 60.0) * 0.35) * (1.0 - night);
		c += sc * smoothstep(0.9994, 0.9997, sd) * 18.0 * (1.0 - night);
	}
	// nuvole: strato piatto proiettato sul cielo, più fitto all'orizzonte
	if (y > 0.0 && clouds > 0.0) {
		vec2 p = d.xz / (y + 0.12) * 0.9;
		float n = fbm(p + vec2(4.0, 1.3));
		float th = 1.02 - clouds * 0.5;
		float cov = smoothstep(th, th + 0.22, n);
		float lit = 0.72 + 0.28 * smoothstep(0.35, 0.9, fbm(p * 1.7 + 3.0)) + pow(sd, 3.0) * 0.35;
		vec3 cc = mix(c_hor * 0.85, vec3(1.0), 0.55) * lit;
		c = mix(c, cc, cov * smoothstep(0.0, 0.12, y) * 0.92);
	}
	// sotto l'orizzonte: terreno lontano velato dalla foschia
	if (y < 0.0) {
		c = mix(c_hor * 0.92, c_ground, smoothstep(0.0, 0.25, -y));
	}
	// stelle di notte
	if (night > 0.5 && y > 0.0) {
		vec2 sp = d.xz / (y + 0.4) * 160.0;
		float st = step(0.9965, h(floor(sp))) * smoothstep(0.0, 0.3, y);
		c += vec3(st) * 1.5;
	}
	COLOR = c * energy;
}
"""


static func _lin3(c: Color) -> Vector3:
	var l := c.srgb_to_linear()
	return Vector3(l.r, l.g, l.b)


## Colore meno saturo (e un filo più scuro): i colori "pieni" sono quelli che fanno cartone animato.
static func mute(c: Color, sat := 0.75, val := 0.95) -> Color:
	return Color.from_hsv(c.h, c.s * sat, c.v * val, c.a)


static func _mobile() -> bool:
	return OS.has_feature("mobile") or RenderingServer.get_current_rendering_method() == "mobile"


## Comune a tutte le scene: AgX con contrasto morbido, niente saturazione spinta, glow leggero.
static func _base(e: Environment, exposure: float, sat: float) -> void:
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	e.tonemap_exposure = exposure
	e.tonemap_agx_contrast = 1.18
	e.adjustment_enabled = true
	e.adjustment_saturation = sat
	e.adjustment_contrast = 1.02
	e.adjustment_brightness = 1.0
	e.glow_bloom = 0.0
	e.glow_hdr_threshold = maxf(e.glow_hdr_threshold, 1.2)
	# SSAO solo dove c'è (Forward+): sul telefono ci sono le ombre cotte nei vertici
	e.ssao_radius = 0.9
	e.ssao_intensity = 1.4
	e.ssao_power = 1.3
	e.ssao_detail = 0.6
	e.ssao_light_affect = 0.15


## Cielo con nuvole e foschia, nebbia di profondità, luce ambiente dal cielo.
static func apply_race(e: Environment, th: Dictionary) -> void:
	var night: bool = th.get("lamps", false)
	var ground: Array = th["ground"]
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = SKY_SHADER
	sm.shader = sh
	var top: Color = mute(th["sky_top"], 0.78, 0.92)
	var hor: Color = mute(th["sky_hor"], 0.7, 1.0)
	sm.set_shader_parameter("c_top", _lin3(top))
	sm.set_shader_parameter("c_hor", _lin3(hor))
	sm.set_shader_parameter("c_ground", _lin3(mute(ground[0], 0.6, 0.7).lerp(hor, 0.35)))
	sm.set_shader_parameter("clouds", float(th.get("clouds", 0.5)) * 0.85)
	sm.set_shader_parameter("night", 1.0 if night else 0.0)
	sm.set_shader_parameter("energy", 0.55 if night else 1.0)
	var sky := Sky.new()
	sky.sky_material = sm
	sky.radiance_size = Sky.RADIANCE_SIZE_64 if _mobile() else Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_sky_contribution = 1.0
	e.ambient_light_energy = float(th.get("ambient", 0.6)) * 0.85
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	_base(e, 1.05, 0.92)
	# nebbia di profondità: lo sfondo si stacca, le montagne diventano azzurrine
	e.fog_enabled = true
	e.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	e.fog_light_color = mute(th["fog"], 0.6, 0.95)
	e.fog_light_energy = 1.0
	e.fog_sun_scatter = 0.12
	e.fog_density = 0.0024 if not night else 0.005
	e.fog_aerial_perspective = 0.55
	e.fog_sky_affect = 0.15
	e.fog_height = -2.0
	e.fog_height_density = 0.0
	if night:
		e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		e.ambient_light_color = Color("3c4870")
		e.ambient_light_energy = 0.75
		e.glow_intensity = 0.7
		e.glow_hdr_threshold = 0.9
		e.tonemap_exposure = 1.15


## Sole con penombra morbida; meno spezzoni d'ombra sul telefono.
static func race_sun(parent: Node3D, th: Dictionary) -> DirectionalLight3D:
	var night: bool = th.get("lamps", false)
	var s := DirectionalLight3D.new()
	s.rotation_degrees = th["sun_rot"]
	s.light_color = (th["sun"] as Color).lerp(Color("fff4e2"), 0.0 if night else 0.35)
	s.light_energy = float(th["sun_energy"]) * (1.0 if night else 1.45)
	s.light_angular_distance = 1.2
	s.shadow_enabled = true
	s.shadow_blur = 1.8
	s.shadow_bias = 0.04
	s.shadow_normal_bias = 1.2
	s.shadow_opacity = 0.92
	s.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if _mobile() else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	s.directional_shadow_max_distance = 30.0
	s.directional_shadow_blend_splits = not _mobile()
	parent.add_child(s)
	return s


## Garage: capannone illuminato da plafoniere, luce un po' fredda, ombre di contatto,
## niente colori sparati.
static func apply_garage(e: Environment) -> void:
	_base(e, 1.0, 0.9)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("b9c3d0")
	e.ambient_light_energy = 0.32
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY if e.sky else Environment.REFLECTION_SOURCE_BG
	e.ssao_radius = 0.35
	e.ssao_intensity = 2.0
	e.ssao_power = 1.5
	e.fog_enabled = true
	e.fog_mode = Environment.FOG_MODE_DEPTH
	e.fog_light_color = Color("2e2924")
	e.fog_light_energy = 1.0
	e.fog_density = 0.6
	e.fog_depth_begin = 18.0
	e.fog_depth_end = 70.0
	e.fog_depth_curve = 1.4
	e.fog_sky_affect = 0.0
	e.fog_aerial_perspective = 0.0
	e.glow_intensity = minf(e.glow_intensity, 0.3)


## Banco dell'officina: lampada calda, luce diffusa da finestra, ombre di contatto strette.
static func apply_workshop(e: Environment) -> void:
	_base(e, 1.0, 0.9)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("c3cad4")
	e.ambient_light_energy = 0.45
	e.ssao_radius = 0.25
	e.ssao_intensity = 1.8
	e.ssao_power = 1.4
	e.fog_enabled = true
	e.fog_mode = Environment.FOG_MODE_DEPTH
	e.fog_light_color = Color("2a2c30")
	e.fog_density = 0.5
	e.fog_depth_begin = 9.0
	e.fog_depth_end = 30.0
	e.fog_depth_curve = 1.3
	e.fog_sky_affect = 0.0
	e.fog_aerial_perspective = 0.0
	e.glow_intensity = minf(e.glow_intensity, 0.25)


## Cerca il WorldEnvironment che sta accanto (o sopra) a un nodo: serve a garage_props e bench_scene
## per sistemare la luce senza toccare garage.gd e workshop.gd.
static func find_env(n: Node) -> Environment:
	var p := n
	while p != null:
		for c in p.get_children():
			if c is WorldEnvironment and (c as WorldEnvironment).environment != null:
				return (c as WorldEnvironment).environment
		p = p.get_parent()
	return null
