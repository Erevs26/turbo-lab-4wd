extends Node3D
## Mastro Volt in 3D (models/mechanic/mastro_volt.glb, fatto da tools/blender/make_mechanic.py).
## Animazioni: idle, talk, wave, point, present, sad, happy, think, walk, thumbs.
## Cammina fino a un punto (walk_to), si gira verso un punto (face) e dice dove ha la testa
## (per attaccarci il fumetto). Se il modello manca usa un segnaposto semplice.

signal arrived

const PATH := "res://models/mechanic/mastro_volt.glb"
const HEIGHT := 1.78          # metri, cappellino compreso

var model: Node3D
var anim: AnimationPlayer
var cur := ""
var speed := 1.1              # metri al secondo (scalati con il nodo)
const STRIDE := 1.3           # metri percorsi in un ciclo della camminata (due passi) a velocità normale
const WALK_CYCLE := 32.0 / 30.0
var _target := Vector3.INF
var _after := "idle"
var _yaw_to := NAN
var _bob := 0.0              # solo segnaposto


static func available() -> bool:
	return ResourceLoader.exists(PATH)


func _ready() -> void:
	if available():
		model = (load(PATH) as PackedScene).instantiate()
		add_child(model)
		var aps := model.find_children("*", "AnimationPlayer", true, false)
		if not aps.is_empty():
			anim = aps[0]
			for n in anim.get_animation_list():
				anim.get_animation(n).loop_mode = Animation.LOOP_LINEAR
		_polish(model)
	else:
		model = _placeholder()
		add_child(model)
	play("idle", 0.0)


## Colori di Blender con le ombre cotte nei vertici; occhi lucidi, pelle un po' morbida.
static func _polish(n: Node) -> void:
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var m3 := mi as MeshInstance3D
		var mesh: Mesh = m3.mesh
		for i in mesh.get_surface_count():
			var src := mesh.surface_get_material(i) as StandardMaterial3D
			if src == null:
				continue
			var m := src.duplicate() as StandardMaterial3D
			m.vertex_color_use_as_albedo = true
			match src.resource_name:
				"eye_white", "iris", "pupil":
					m.roughness = 0.08
					m.metallic_specular = 0.8
				"skin", "lips":
					m.rim_enabled = true
					m.rim = 0.25
					m.rim_tint = 0.6
				"metal", "zip":
					m.metallic = 0.9
					m.roughness = 0.25
				"hair", "mustache":
					m.roughness = 0.95
					m.metallic_specular = 0.2
			m3.set_surface_override_material(i, m)


func play(name: String, blend := 0.3) -> void:
	if name == cur:
		return
	cur = name
	if anim and anim.has_animation(name):
		# la camminata va a tempo con la velocità: i piedi non scivolano sul pavimento
		var spd := (speed / (STRIDE / WALK_CYCLE)) if name == "walk" else 1.0
		anim.play(name, blend, spd)


## Cammina fino a p (coordinate del genitore) e poi fa l'animazione after.
func walk_to(p: Vector3, after := "idle") -> void:
	_target = Vector3(p.x, position.y, p.z)
	_after = after
	if position.distance_to(_target) < 0.01:
		_target = Vector3.INF
		play(after)
		arrived.emit()
		return
	play("walk", 0.2)


func is_walking() -> bool:
	return _target != Vector3.INF


## Si gira (con calma) verso un punto.
func face(p: Vector3) -> void:
	var d := p - position
	if Vector2(d.x, d.z).length() > 0.001:
		_yaw_to = atan2(d.x, d.z)


## Punto sopra la testa, in coordinate globali (per il fumetto).
func head_top() -> Vector3:
	return global_transform * Vector3(0, HEIGHT + 0.12, 0)


func _process(delta: float) -> void:
	if _target != Vector3.INF:
		var d := _target - position
		var step := speed * scale.x * delta
		if d.length() <= step:
			position = _target
			_target = Vector3.INF
			play(_after)
			arrived.emit()
		else:
			position += d.normalized() * step
			_yaw_to = atan2(d.x, d.z)
	if not is_nan(_yaw_to):
		rotation.y = lerp_angle(rotation.y, _yaw_to, 1.0 - exp(-8.0 * delta))
	if anim == null and model:
		# segnaposto: un dondolio al posto delle animazioni
		_bob += delta * (9.0 if cur == "walk" else 2.0)
		model.position.y = absf(sin(_bob)) * 0.03 if cur in ["walk", "happy"] else 0.0
		model.rotation.z = sin(_bob) * (0.05 if cur == "talk" else 0.015)


func _placeholder() -> Node3D:
	var root := Node3D.new()
	# mesh di base alte 1 m (capsula) o larghe 1 m (sfere), poi scalate
	var cap := CapsuleMesh.new()
	cap.radius = 0.5
	cap.height = 1.0
	var sph := SphereMesh.new()
	sph.radius = 0.5
	sph.height = 1.0
	var parts := [[cap, Vector3(0, 0.72, 0), Color("1f5bab"), Vector3(0.4, 1.44, 0.3)],
		[sph, Vector3(0, 1.58, 0), Color("e0ab8b"), Vector3(0.2, 0.25, 0.22)],
		[sph, Vector3(0, 1.69, 0), Color("ff8a1f"), Vector3(0.22, 0.12, 0.24)]]
	for p in parts:
		var mi := MeshInstance3D.new()
		mi.mesh = p[0]
		mi.position = p[1]
		mi.scale = p[3]
		var m := StandardMaterial3D.new()
		m.albedo_color = p[2]
		mi.material_override = m
		root.add_child(mi)
	return root
