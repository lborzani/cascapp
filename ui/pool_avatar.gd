class_name PoolAvatar
extends TextureRect

## O avatar de um jogador na faixa da sinuca, em 3D, reagindo ao jogo: espera,
## estuda a mesa na vez dele, vibra e lamenta.
##
## Nada tem animação gravada, como no vôlei: cada estado é uma pose montada aqui
## (`AvatarModel.pose`), e o corpo vai de uma à outra suavizado. Parado, ele é
## redesenhado poucas vezes por segundo; só a reação roda em todo quadro.

enum Mood { WAIT, STUDY, CHEER, LAMENT }

## Quanto dura uma reação (s), antes de voltar a esperar.
const REACTION := 2.4
## Quadros por segundo de quem só respira.
const CALM_FPS := 15.0
## Rapidez com que o corpo e a câmera chegam ao lugar (1/s).
const RATE := 9.0
const FOV := 30.0
## A altura do peito para cima, com o avatar perto; vibrando, a câmera recua para
## os braços caberem. [distância, altura].
const NEAR := Vector2(1.42, 1.27)
const FAR := Vector2(2.1, 1.36)
## O quanto ele se vira para a mesa (rad).
const TURN := 0.38

const SHADER := preload("res://ui/pool_avatar.gdshader")

## O visual (`Cosmetics`) que ele veste.
var look := {}:
	set(value):
		if value == look and _dressed:
			return
		look = value
		if _model != null:
			_dressed = true
			_model.dress(look, Color(Cosmetics.COLORS[Cosmetics.TOP_COLOR][0]))
## É a vez dele: sem reação em curso, estuda a mesa em vez de esperar.
var active := false
## 1 com a mesa à direita dele na tela, -1 à esquerda.
var side := 1.0

var _model: AvatarModel = null
var _viewport: SubViewport = null
var _camera: Camera3D = null
var _dressed := false
var _reaction := Mood.WAIT
var _left := 0.0
var _time := 0.0
var _since := 0.0
var _turns := {}
var _shift := Vector3.ZERO
var _shot := NEAR


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	expand_mode = EXPAND_IGNORE_SIZE
	material = ShaderMaterial.new()
	(material as ShaderMaterial).shader = SHADER
	resized.connect(_on_resized)


func _ready() -> void:
	_viewport = SubViewport.new()
	_viewport.transparent_bg = true
	_viewport.own_world_3d = true
	_viewport.msaa_3d = Viewport.MSAA_4X
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_viewport)
	AvatarModel.light_rig(_viewport, Vector3(0.0, NEAR.y, 0.0))
	_camera = Camera3D.new()
	_camera.fov = FOV
	_viewport.add_child(_camera)
	_model = AvatarModel.new()
	_viewport.add_child(_model)
	texture = _viewport.get_texture()
	look = look
	# Cada um no seu compasso: os dois respirando juntos pareceriam um espelho.
	_time = 1.7 if side < 0.0 else 0.0
	_on_resized()
	_step(10.0)


## Reage ao que aconteceu na mesa, por `seconds`; `INF` segura até [method settle].
func react(mood: Mood, seconds := REACTION) -> void:
	_reaction = mood
	_left = seconds


## Volta a esperar, sem reação.
func settle() -> void:
	_left = 0.0


func mood() -> Mood:
	if _left > 0.0:
		return _reaction
	return Mood.STUDY if active else Mood.WAIT


## O raio da bolacha que corta o avatar embaixo, em relação ao lado deste controle.
func clip_to(radius: float) -> void:
	(material as ShaderMaterial).set_shader_parameter("radius", radius)


func _on_resized() -> void:
	if _viewport == null or size.x < 1.0:
		return
	# Na densidade da tela, como a mesa: no tamanho lógico ele sairia borrado.
	var density := get_viewport().get_final_transform().get_scale().x
	_viewport.size = Vector2i((size * density).round())
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _process(delta: float) -> void:
	_since += delta
	_left = maxf(0.0, _left - delta)
	var calm := _left <= 0.0 and _shot.distance_to(NEAR) < 0.01
	if not is_visible_in_tree() or (calm and _since < 1.0 / CALM_FPS):
		return
	_step(_since)
	_since = 0.0


func _step(delta: float) -> void:
	_time += delta
	var target := {}
	var shift := Vector3.ZERO
	var shot := NEAR
	var yaw := TURN * side
	match mood():
		Mood.WAIT:
			_trunk(target, 0.02 + 0.012 * sin(_time * 1.9), 0.04, 0.10 * sin(_time * 0.55))
			_arm(target, "l", Vector3(-0.16, -1.0, 0.05), Vector3(-0.05, -1.0, -0.2))
			_arm(target, "r", Vector3(0.16, -1.0, 0.05), Vector3(0.05, -1.0, -0.2))
		Mood.STUDY:
			# Inclinado para a mesa, com a mão no queixo.
			_trunk(target, 0.13 + 0.012 * sin(_time * 1.9), 0.10, 0.12 * sin(_time * 0.8))
			_arm(target, "l", Vector3(-0.1, -0.85, -0.55), Vector3(0.95, 0.1, -0.35))
			_arm(target, "r", Vector3(0.10, -0.92, -0.50), Vector3(-0.45, 0.85, -0.12))
		Mood.CHEER:
			# Pulinhos com os braços para cima.
			var hop := absf(sin(_time * 7.0))
			var wave := 0.22 * sin(_time * 14.0)
			_trunk(target, -0.06, -0.14, 0.0)
			_arm(target, "l", Vector3(-0.55, 0.85, -0.1), Vector3(-0.25 + wave, 1.0, -0.1))
			_arm(target, "r", Vector3(0.55, 0.85, -0.1), Vector3(0.25 + wave, 1.0, -0.1))
			shift.y = 0.13 * hop - 0.03
			shot = FAR
			yaw *= 0.4
		Mood.LAMENT:
			# Mãos na cabeça baixa, balançando que não.
			_trunk(target, 0.18, 0.46, 0.22 * sin(_time * 4.0))
			_arm(target, "l", Vector3(-0.85, 0.50, -0.45), Vector3(0.66, 0.62, -0.05))
			_arm(target, "r", Vector3(0.85, 0.50, -0.45), Vector3(-0.66, 0.62, -0.05))
			shift.y = -0.03
			yaw *= 0.4
	var k := 1.0 - exp(-delta * RATE)
	for bone: String in target:
		_turns[bone] = (_turns.get(bone, Quaternion.IDENTITY) as Quaternion).slerp(target[bone], k)
	_shift = _shift.lerp(shift, k)
	_shot = _shot.lerp(shot, k)
	_model.rotation.y = lerpf(_model.rotation.y, yaw, k)
	_model.pose(_turns, _shift)
	_camera.position = Vector3(0.0, _shot.y, -_shot.x)
	_camera.rotation.y = PI
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


## O tronco inclinado para a frente, a cabeça baixa de `nod` e virada de `gaze`.
func _trunk(target: Dictionary, lean: float, nod: float, gaze: float) -> void:
	var trunk := Quaternion(Vector3.RIGHT, -lean)
	target["spine"] = trunk
	target["chest"] = trunk
	target["neck"] = Quaternion(Vector3.UP, gaze * 0.4) * Quaternion(Vector3.RIGHT, -nod * 0.5)
	target["head"] = Quaternion(Vector3.UP, gaze) * Quaternion(Vector3.RIGHT, -nod)


func _arm(target: Dictionary, which: String, upper: Vector3, fore: Vector3) -> void:
	target["upper_arm_" + which] = _model.aim("upper_arm_" + which, target["chest"], upper)
	target["forearm_" + which] = _model.aim("forearm_" + which, target["upper_arm_" + which], fore)
	target["hand_" + which] = target["forearm_" + which]
