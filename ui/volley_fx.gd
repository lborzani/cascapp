class_name VolleyFx
extends Node3D

## O que se vê em volta da bola do vôlei: o rastro quando ela vai forte, a areia que
## levanta, o estalo da cortada e o tremor curto da câmera.
##
## Só desenho: a conta (`VolleySim`) não sabe que isto existe.

## Quantos quadros de bola o rastro guarda, e a partir de que rapidez (m/s) aparece.
const TRAIL := 12
const TRAIL_SPEED := 11.0
## O tremor: metros na borda da câmera, e quanto dura.
const SHAKE := 0.16
const SHAKE_TIME := 0.22
const FLASH_TIME := 0.18
## Quanto a bola leva para voltar a ser redonda, e quanto ela achata no golpe mais forte.
const SQUASH_TIME := 0.14
const SQUASH := 0.45

var camera: Camera3D = null

var _path: Array[Vector3] = []
var _trail := ImmediateMesh.new()
var _sand: Array[CPUParticles3D] = []
## A cor do que levanta do chão, uma para as quatro nuvens.
var _dust := StandardMaterial3D.new()
var _next := 0
var _flash: MeshInstance3D = null
var _flash_left := 0.0
var _shake_left := 0.0
var _squash_left := 0.0
var _squash_axis := Vector3.UP
var _squash_power := 0.0


func _ready() -> void:
	_dust.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var ribbon := MeshInstance3D.new()
	ribbon.mesh = _trail
	ribbon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ribbon.material_override = _glow()
	add_child(ribbon)
	# Quatro nuvens em rodízio: dois mergulhos e uma queda cabem no mesmo instante.
	for i in 4:
		_sand.append(_cloud())
	_flash = MeshInstance3D.new()
	var star := ImmediateMesh.new()
	star.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 8:
		var a := TAU * k / 8.0
		var tip := 1.0 if k % 2 == 0 else 0.6
		star.surface_set_color(Color(1.0, 0.95, 0.6))
		star.surface_add_vertex(Vector3(cos(a - 0.22), sin(a - 0.22), 0.0) * 0.28)
		star.surface_add_vertex(Vector3(cos(a), sin(a), 0.0) * tip)
		star.surface_add_vertex(Vector3(cos(a + 0.22), sin(a + 0.22), 0.0) * 0.28)
	star.surface_end()
	_flash.mesh = star
	_flash.material_override = _glow()
	_flash.visible = false
	add_child(_flash)


static func _glow() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material


func _cloud() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = 22
	p.lifetime = 0.5
	p.direction = Vector3.UP
	p.spread = 62.0
	p.gravity = Vector3(0.0, -9.0, 0.0)
	var mesh := BoxMesh.new()
	mesh.size = Vector3.ONE * 0.12
	mesh.material = _dust
	p.mesh = mesh
	var shrink := Curve.new()
	shrink.add_point(Vector2(0.0, 1.0))
	shrink.add_point(Vector2(1.0, 0.0))
	p.scale_amount_curve = shrink
	add_child(p)
	return p


## O chão do cenário: areia, neve ou o pó da quadra dura.
func dust(color: Color) -> void:
	_dust.albedo_color = color


## Areia para cima em `at`; `power` 1 é a queda de uma bola cortada.
func sand(at: Vector3, power: float) -> void:
	var p := _sand[_next]
	_next = (_next + 1) % _sand.size()
	p.position = Vector3(at.x, 0.05, at.z)
	p.initial_velocity_min = 1.2 + 1.2 * power
	p.initial_velocity_max = 2.0 + 3.0 * power
	p.restart()


## A cortada e o bloqueio: um estalo na bola e a câmera treme.
func smash(at: Vector3) -> void:
	_flash.position = at
	_flash.basis = camera.basis.rotated(camera.basis.z, randf() * TAU)
	_flash_left = FLASH_TIME
	_shake_left = SHAKE_TIME


## A bola achata ao longo de `axis`; `power` vai de 0 a 1.
func squash(axis: Vector3, power: float) -> void:
	if axis.length() < 0.001:
		return
	_squash_axis = axis.normalized()
	_squash_power = clampf(power, 0.0, 1.0)
	_squash_left = SQUASH_TIME


## A forma da bola agora, por cima do giro dela: fica achatada um instante, passa um pouco
## do ponto e volta.
func ball_shape() -> Basis:
	if _squash_left <= 0.0:
		return Basis.IDENTITY
	var back := clampf((1.0 - _squash_left / SQUASH_TIME - 0.35) / 0.65, 0.0, 1.0)
	var along := 1.0 - SQUASH * _squash_power * (1.0 - back) * cos(back * PI * 1.5)
	var side := 1.0 / sqrt(along)
	# `side` em todas as direções e `along` só na do eixo.
	var pull := _squash_axis * (along - side)
	return Basis(Vector3(side, 0.0, 0.0) + pull * _squash_axis.x, Vector3(0.0, side, 0.0) + pull * _squash_axis.y, Vector3(0.0, 0.0, side) + pull * _squash_axis.z)


## Um quadro, com a bola onde ela é desenhada e a rapidez dela na conta.
func follow(ball: Vector3, speed: float, delta: float) -> void:
	# Um salto da bola (o saque voltou à mão) não vira risco na tela.
	if not _path.is_empty() and _path[0].distance_to(ball) > 1.5:
		_path.clear()
	_path.push_front(ball)
	if _path.size() > TRAIL:
		_path.pop_back()
	_draw_trail(speed)
	_flash_left = maxf(0.0, _flash_left - delta)
	_flash.visible = _flash_left > 0.0
	if _flash.visible:
		_flash.scale = Vector3.ONE * lerpf(1.25, 0.5, _flash_left / FLASH_TIME)
	_squash_left = maxf(0.0, _squash_left - delta)
	_shake_left = maxf(0.0, _shake_left - delta)
	var force := SHAKE * _shake_left / SHAKE_TIME
	camera.h_offset = randf_range(-force, force)
	camera.v_offset = randf_range(-force, force)


func _draw_trail(speed: float) -> void:
	_trail.clear_surfaces()
	if speed < TRAIL_SPEED or _path.size() < 3:
		return
	_trail.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in _path.size():
		var along := _path[maxi(i - 1, 0)] - _path[mini(i + 1, _path.size() - 1)]
		var side := along.cross(camera.position - _path[i]).normalized()
		var fade := 1.0 - float(i) / (_path.size() - 1)
		for s: float in [-1.0, 1.0]:
			_trail.surface_set_color(Color(1.0, 0.45, 0.2, 0.8 * fade))
			_trail.surface_add_vertex(_path[i] + side * s * VolleySim.BALL_R * fade)
	_trail.surface_end()
