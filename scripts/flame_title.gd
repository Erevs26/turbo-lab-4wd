extends Control
## Titolo del gioco con le fiamme: le lettere vengono disegnate in una SubViewport
## e uno shader ci fa salire sopra il fuoco, poi le colora col bordo scuro e un riflesso.

const SS := 2                 # disegna a doppia risoluzione: resta nitido anche su schermi grandi
const ROOM_TOP := 64          # spazio sopra le lettere per le fiamme
const PAD := 16

@export var text := "TURBO RIAL"
@export var font_size := 66

var _vp: SubViewport
var _rect: TextureRect

const SHADER := """
shader_type canvas_item;
uniform sampler2D tex : filter_linear;
uniform float text_top = 0.35;
uniform float text_bot = 0.95;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * noise(p);
		p *= 2.03;
		a *= 0.5;
	}
	return v;
}
float mask(vec2 uv) {
	if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) return 0.0;
	return texture(tex, uv).a;
}

void fragment() {
	vec2 px = TEXTURE_PIXEL_SIZE;
	vec2 uv = UV;
	float t = TIME;

	// fuoco: quanto manca, scendendo lungo una strada che ondeggia, per toccare una lettera
	float wob = fbm(vec2(uv.x * 10.0, uv.y * 3.0 + t * 1.8)) - 0.5;
	float jit = hash(uv * 913.0 + fract(t)) * 3.0;
	float d = 999.0;
	for (int i = 0; i < 44; i++) {
		float s = float(i) * 3.0 + jit;
		if (mask(uv + vec2(wob * s * 0.55, s) * px) > 0.5) {
			d = s;
			break;
		}
	}
	// lingue di fuoco: rumore che sale, alto a tratti e basso a tratti
	float n = fbm(vec2(uv.x * 26.0, uv.y * 5.0 + t * 2.6));
	float n2 = fbm(vec2(uv.x * 55.0 + 3.0, uv.y * 9.0 + t * 4.1));
	float reach = 120.0 * (0.25 + 1.1 * n * n + 0.25 * n2);
	float flame = clamp(1.0 - d / reach, 0.0, 1.0);
	flame = smoothstep(0.0, 1.0, flame) * (0.75 + 0.35 * n2);
	vec3 fc = mix(vec3(0.55, 0.04, 0.02), vec3(1.0, 0.36, 0.03), smoothstep(0.0, 0.45, flame));
	fc = mix(fc, vec3(1.0, 0.86, 0.3), smoothstep(0.45, 0.85, flame));
	fc = mix(fc, vec3(1.0, 0.98, 0.85), smoothstep(0.85, 1.0, flame));
	vec4 col = vec4(fc, smoothstep(0.03, 0.35, flame) * 0.95);

	// bordo scuro attorno alle lettere
	float a = mask(uv);
	float o = 0.0;
	for (int k = 0; k < 12; k++) {
		float ang = float(k) * 0.5236;
		o = max(o, mask(uv + vec2(cos(ang), sin(ang)) * 7.0 * px));
	}
	o = max(o, mask(uv + vec2(0.0, -9.0) * px));
	vec4 edge = vec4(0.16, 0.04, 0.02, 1.0);
	col = mix(col, edge, o * (1.0 - col.a * 0.25));
	col.a = max(col.a, o);

	// lettere: dal giallo chiaro in alto all'arancio in basso, con un riflesso che passa
	float g = smoothstep(text_top, text_bot, uv.y);
	vec3 fill = mix(vec3(1.0, 0.97, 0.72), vec3(1.0, 0.62, 0.08), g);
	fill = mix(fill, vec3(0.95, 0.3, 0.05), smoothstep(0.65, 1.0, g));
	float band = uv.x - (uv.y - text_top) * 0.35;
	float sweep = fract(t * 0.22) * 2.2 - 0.6;
	fill += vec3(1.0, 1.0, 0.9) * smoothstep(0.06, 0.0, abs(band - sweep)) * 0.6;
	// linea lucida in alto alle lettere
	float top_l = mask(uv - vec2(0.0, 4.0) * px);
	fill = mix(fill, vec3(1.0, 1.0, 0.95), (a - top_l * a) * 0.5);
	col = mix(col, vec4(fill, 1.0), a);
	COLOR = col;
}
"""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var font := FontVariation.new()
	font.base_font = ThemeDB.fallback_font
	font.variation_embolden = 1.1
	font.variation_transform = Transform2D(Vector2(1, 0), Vector2(-0.22, 1), Vector2.ZERO)
	font.spacing_glyph = 2
	var fs := font_size * SS
	var tsz := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	var asc := font.get_ascent(fs)
	var desc := font.get_descent(fs)
	var w := int(tsz.x) + (PAD * 2 + 20) * SS
	var h := int(asc + desc) + (ROOM_TOP + PAD) * SS

	_vp = SubViewport.new()
	_vp.size = Vector2i(w, h)
	_vp.transparent_bg = true
	_vp.disable_3d = true
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_vp)
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_override("font", font)
	lbl.add_theme_font_size_override("font_size", fs)
	lbl.add_theme_color_override("font_color", Color.WHITE)
	lbl.position = Vector2((PAD + 14) * SS, ROOM_TOP * SS)
	_vp.add_child(lbl)

	_rect = TextureRect.new()
	_rect.texture = _vp.get_texture()
	_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = SHADER
	sm.shader = sh
	# dove stanno le lettere in altezza (0 in alto, 1 in basso), per la sfumatura
	var top := float(ROOM_TOP * SS + asc * 0.28) / h
	var bot := float(ROOM_TOP * SS + asc) / h
	sm.set_shader_parameter("tex", _vp.get_texture())
	sm.set_shader_parameter("text_top", top)
	sm.set_shader_parameter("text_bot", bot)
	_rect.material = sm
	add_child(_rect)

	var size_px := Vector2(w, h) / SS
	# le fiamme possono salire sopra il bordo: il titolo occupa solo lo spazio delle lettere
	custom_minimum_size = size_px - Vector2(0, ROOM_TOP - 14)
	_rect.size = size_px
	_rect.position = Vector2(-PAD - 14, -(ROOM_TOP - 14))
	# le lettere non cambiano: basta disegnarle una volta (di nuovo dopo il primo frame, a impaginazione fatta)
	await get_tree().process_frame
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
