extends RefCounted
## Animazioni di una macchina costruita con PM.build_car: ruote che girano, assetto molleggiato
## (accelerazione, frenata, curva), fiamme del turbo con bagliore, scia azzurra, fumo delle gomme,
## scintille, luci di stop e fari. Usato in gara, nel menu e nel garage.

const BL = preload("res://scripts/build_logic.gd")

var sprung: Node3D
var wheels: Array = []
var radius := 0.13
var tail: StandardMaterial3D
var head: StandardMaterial3D
var sparks: CPUParticles3D
var trail: CPUParticles3D
var smoke: CPUParticles3D
var flames: Array = []
var glow: OmniLight3D
var spin := 0.0
var pitch := 0.0
var roll := 0.0
var flick := 0.0
var _t := 0.0


## inner = nodo in cui è stata costruita la macchina.
static func attach(inner: Node3D, build: Dictionary, night := false, with_light := false) -> RefCounted:
	var f = load("res://scripts/car_fx.gd").new()
	f._setup(inner, build, night, with_light)
	return f


func _setup(inner: Node3D, build: Dictionary, night: bool, with_light: bool) -> void:
	# la parte "sospesa" (scocca, alettone, luci, adesivi) si inclina sulle sospensioni
	sprung = Node3D.new()
	sprung.name = "sprung"
	inner.add_child(sprung)
	for nm in ["body", "wing", "fx", "livery"]:
		var nd := inner.get_node_or_null(nm)
		if nd:
			nd.reparent(sprung, false)
	for w in ["wheel_fl", "wheel_fr", "wheel_rl", "wheel_rr"]:
		var sp := inner.get_node_or_null(w + "/spin")
		if sp:
			wheels.append(sp)
	if not BL.chassis(build).is_empty():
		radius = maxf(BL.tire_radius(build, "wheel_rl"), 0.08)
	var fxn := sprung.get_node_or_null("fx")
	var ex_z := 0.75
	var ex_y := 0.15
	if fxn:
		tail = fxn.get_meta("tail_mat")
		head = fxn.get_meta("head_mat")
		ex_z = fxn.get_meta("exhaust_z")
		ex_y = fxn.get_meta("exhaust_y")
	if night and head:
		head.emission_energy_multiplier = 5.0
		if with_light:
			var spot := SpotLight3D.new()
			spot.light_color = Color("fff3d6")
			spot.light_energy = 6.0
			spot.spot_range = 9.0
			spot.spot_angle = 32.0
			spot.position = Vector3(0, 0.3, -0.8)
			spot.rotation_degrees = Vector3(-8, 0, 0)
			sprung.add_child(spot)
	sparks = _particles(sprung, 24, 0.35, Vector3(0, 1, 1), 50.0, 2.0, 4.5, Vector3(0, -14, 0),
		_fx_mat(Color(1.0, 0.75, 0.2), 4.0), 0.035)
	sparks.position = Vector3(0, 0.05, 0.55)
	trail = _particles(sprung, 40, 0.35, Vector3(0, 0.2, 1), 6.0, 0.4, 0.9, Vector3.ZERO,
		_fx_mat(Color(0.35, 0.7, 1.0, 0.22), 1.6, true), 0.045)
	trail.position = Vector3(0, ex_y + 0.05, ex_z + 0.05)
	_shrink(trail)
	for sx in [-1.0, 1.0]:
		var fl := _particles(sprung, 30, 0.13, Vector3(0, 0.05, 1), 6.0, 2.2, 3.4, Vector3(0, 0.4, 0), _flame_mat(), 0.04)
		fl.local_coords = true
		fl.position = Vector3(sx * 0.16, ex_y, ex_z)
		_shrink(fl)
		var grad := Gradient.new()
		grad.set_color(0, Color(0.5, 0.75, 1.0, 1.0))
		grad.add_point(0.2, Color(0.35, 0.55, 1.0, 0.9))
		grad.add_point(0.45, Color(1.0, 0.6, 0.15, 0.8))
		grad.set_color(grad.get_point_count() - 1, Color(0.9, 0.15, 0.02, 0.0))
		fl.color_ramp = grad
		flames.append(fl)
	if with_light:
		glow = OmniLight3D.new()
		glow.light_color = Color("ff9a3c")
		glow.light_energy = 0.0
		glow.omni_range = 1.6
		glow.position = Vector3(0, ex_y + 0.05, ex_z + 0.15)
		sprung.add_child(glow)
	smoke = _particles(inner, 40, 0.9, Vector3(0, 0.6, 1), 35.0, 0.4, 1.2, Vector3(0, 0.5, 0),
		_fx_mat(Color(0.85, 0.85, 0.85, 0.35), 0.0, true), 0.12)
	smoke.position = Vector3(0, 0.08, 0.45)
	smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	smoke.emission_box_extents = Vector3(0.45, 0.02, 0.05)
	var grow := Curve.new()
	grow.add_point(Vector2(0, 0.6))
	grow.add_point(Vector2(1, 2.2))
	smoke.scale_amount_curve = grow


## speed: velocità in unità 3D al secondo; pitch_t / roll_t: assetto voluto (radianti).
func update(delta: float, speed: float, pitch_t: float, roll_t: float, turbo: bool, braking: bool,
		smoking: bool, sparking: bool, trailing: bool) -> void:
	_t += delta
	spin = fmod(spin - speed / radius * delta, TAU)
	for sp in wheels:
		(sp as Node3D).rotation.x = spin
	var k := 1.0 - exp(-7.0 * delta)
	pitch = lerpf(pitch, pitch_t, k)
	roll = lerpf(roll, roll_t, k)
	var vib: float = 0.004 * sin(_t * 90.0) * clampf(absf(speed) / 12.0, 0.0, 1.0)
	if turbo:
		vib += 0.003 * sin(_t * 140.0)
	sprung.transform = Transform3D(Basis(Vector3.FORWARD, roll) * Basis(Vector3.RIGHT, pitch + vib), Vector3(0, absf(vib) * 1.5, 0))
	flick = lerpf(flick, 1.0 if turbo else 0.0, 1.0 - exp(-12.0 * delta))
	for fl in flames:
		(fl as CPUParticles3D).emitting = turbo
	if glow:
		glow.light_energy = flick * (1.6 + 0.6 * sin(_t * 50.0))
	trail.emitting = trailing
	sparks.emitting = sparking
	smoke.emitting = smoking
	if tail:
		tail.emission_energy_multiplier = 5.0 if braking else 0.8


func stop_all() -> void:
	for p in [trail, sparks, smoke] + flames:
		(p as CPUParticles3D).emitting = false


func _particles(parent: Node3D, amount: int, life: float, dir: Vector3, spread: float, v0: float, v1: float,
		grav: Vector3, mat: Material, size: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.emitting = false
	p.local_coords = false
	p.direction = dir
	p.spread = spread
	p.initial_velocity_min = v0
	p.initial_velocity_max = v1
	p.gravity = grav
	var m := SphereMesh.new()
	m.radius = size
	m.height = size * 2.0
	m.radial_segments = 6
	m.rings = 3
	m.material = mat
	p.mesh = m
	parent.add_child(p)
	return p


func _shrink(p: CPUParticles3D) -> void:
	var curve := Curve.new()
	curve.add_point(Vector2(0, 1))
	curve.add_point(Vector2(1, 0))
	p.scale_amount_curve = curve


func _fx_mat(col: Color, emit := 0.0, alpha := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col
	m.vertex_color_use_as_albedo = true
	if alpha:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if emit > 0.0:
		m.albedo_color = Color(col.r * emit, col.g * emit, col.b * emit, col.a)
	m.disable_receive_shadows = true
	return m


func _flame_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.albedo_color = Color(1.6, 1.6, 1.6, 1.0)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.disable_receive_shadows = true
	return m
