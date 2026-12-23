class_name VolleyPlayer
extends Node3D

## Um jogador do vôlei na tela: o avatar, na pose do que o [VolleySim.Athlete]
## está fazendo.
##
## Nada tem animação gravada: correr, esperar, passe, levantamento, cortada e
## mergulho são poses montadas aqui (`AvatarModel.pose`), e o corpo vai de uma à
## outra suavizado. No esqueleto, +Y é para cima e -Z a frente do avatar.

## Rapidez com que o corpo chega à pose, e com que vira (1/s).
const POSE_RATE := 22.0
const TURN_RATE := 14.0
## Quanto o gesto do golpe fica (s).
const SWING_SHOWN := 0.32
## Passadas: radianos por metro corrido.
const STRIDE := 3.4

## Maior que a vida: na quadra inteira vista de longe, o avatar de 1,5 m sumia.
const SIZE := 1.3

var avatar: AvatarModel = null
## O nome de quem joga, em cima do avatar. Vazio some.
var tag := NameTag.new()
## Depois do ponto: 1 comemora, -1 lamenta, 0 joga.
var mood := 0

## O avatar deita no mergulho em volta dos pés; este nó é quem inclina.
var _tilt: Node3D = null
var _turns := {}
var _shift := Vector3.ZERO
var _phase := 0.0
var _time := 0.0


func _ready() -> void:
	_tilt = Node3D.new()
	_tilt.scale = Vector3.ONE * SIZE
	add_child(_tilt)
	avatar = AvatarModel.new()
	_tilt.add_child(avatar)
	tag.position.y = 2.35
	# A câmera daqui é longe: no tamanho do kart não se lia.
	tag.pixel_size = 0.011
	add_child(tag)


func dress(look: Dictionary, color: Color) -> void:
	avatar.dress(look, color)


## Um quadro: `at` é o jogador entre os dois últimos ticks da conta.
func follow(a: VolleySim.Athlete, at: Vector3, delta: float) -> void:
	position = at
	_time += delta
	var flat := Vector3(a.vel.x, 0.0, a.vel.z)
	var speed := flat.length()
	var swinging := a.swing_time < SWING_SHOWN
	var lying := a.dive > 0.0 or a.down > 0.0
	# Correndo, olha para onde vai; batendo, no ar ou parado, para a rede.
	var facing := Vector3(-a.side(), 0.0, 0.0)
	if (lying and speed > 0.5) or (speed > 2.0 and not swinging and not a.airborne()):
		facing = flat / speed
	if not (lying and speed <= 0.5):
		var yaw := atan2(-facing.x, -facing.z)
		rotation.y = lerp_angle(rotation.y, yaw, 1.0 - exp(-delta * (40.0 if lying else TURN_RATE)))
	var flatness := 1.0 if lying else 0.0
	_tilt.rotation.x = lerpf(_tilt.rotation.x, -1.42 * flatness, 1.0 - exp(-delta * 16.0))
	_tilt.position.y = lerpf(_tilt.position.y, 0.16 * flatness, 1.0 - exp(-delta * 16.0))
	_phase += speed * STRIDE * delta

	var target := {}
	var shift := Vector3.ZERO
	if lying:
		_stretch(target)
	elif a.airborne():
		_legs_air(target)
	elif speed > 1.0:
		shift = _legs_run(target, clampf(speed / VolleySim.RUN_SPEED, 0.0, 1.0))
	elif mood > 0:
		# Pulinhos no lugar, com os braços para cima; cada um no seu compasso.
		var hop := absf(sin(_time * 7.0 + position.z))
		_leg(target, "l", 0.5 * (1.0 - hop), -0.5 * (1.0 - hop))
		_leg(target, "r", 0.5 * (1.0 - hop), -0.5 * (1.0 - hop))
		shift = Vector3(0.0, 0.32 * hop - 0.06, 0.0)
	else:
		shift = _legs_wait(target)
	if not lying:
		_trunk(target, 0.3 if speed > 1.0 and not a.airborne() else 0.16)
		if swinging:
			_arms_swing(target, a.swing, a.swing_time)
		elif a.airborne():
			_arms_cocked(target)
		elif speed > 1.0:
			_arms_run(target)
		elif mood > 0:
			var wave := 0.25 * sin(_time * 14.0)
			_arm(target, "l", Vector3(-0.5, 0.9, -0.1), Vector3(-0.2 + wave, 1.0, -0.1))
			_arm(target, "r", Vector3(0.5, 0.9, -0.1), Vector3(0.2 + wave, 1.0, -0.1))
		elif mood < 0:
			# Cabeça baixa e braços caídos.
			target["neck"] = Quaternion(Vector3.RIGHT, -0.5)
			target["head"] = Quaternion(Vector3.RIGHT, -0.75)
			_arm(target, "l", Vector3(-0.15, -1.0, -0.25), Vector3(-0.05, -1.0, -0.3))
			_arm(target, "r", Vector3(0.15, -1.0, -0.25), Vector3(0.05, -1.0, -0.3))
		else:
			_arm(target, "l", Vector3(-0.35, -0.8, -0.45), Vector3(0.15, 0.0, -1.0))
			_arm(target, "r", Vector3(0.35, -0.8, -0.45), Vector3(-0.15, 0.0, -1.0))
	var k := 1.0 - exp(-delta * POSE_RATE)
	for bone: String in target:
		_turns[bone] = (_turns.get(bone, Quaternion.IDENTITY) as Quaternion).slerp(target[bone], k)
	_shift = _shift.lerp(shift, k)
	avatar.pose(_turns, _shift)


func _trunk(target: Dictionary, lean: float) -> void:
	var trunk := Quaternion(Vector3.RIGHT, -lean - 0.015 * sin(_time * 2.4))
	target["hips"] = Quaternion.IDENTITY
	target["spine"] = trunk
	target["chest"] = trunk
	target["neck"] = Quaternion(Vector3.RIGHT, -lean * 0.4)
	target["head"] = Quaternion(Vector3.RIGHT, 0.12)


func _arm(target: Dictionary, side: String, upper: Vector3, fore: Vector3) -> void:
	var parent: Quaternion = target.get("chest", Quaternion.IDENTITY)
	target["upper_arm_" + side] = avatar.aim("upper_arm_" + side, parent, upper)
	target["forearm_" + side] = avatar.aim("forearm_" + side, target["upper_arm_" + side], fore)
	target["hand_" + side] = target["forearm_" + side]


func _arms_run(target: Dictionary) -> void:
	var swing := sin(_phase)
	_arm(target, "l", Vector3(-0.3, -0.8, 0.8 * swing), Vector3(-0.05, 0.1 - 0.4 * swing, -1.0))
	_arm(target, "r", Vector3(0.3, -0.8, -0.8 * swing), Vector3(0.05, 0.1 + 0.4 * swing, -1.0))


## No ar, antes de bater: o braço esquerdo aponta a bola e o direito arma.
func _arms_cocked(target: Dictionary) -> void:
	_arm(target, "l", Vector3(-0.25, 0.7, -0.7), Vector3(-0.1, 0.9, -0.5))
	_arm(target, "r", Vector3(0.75, 0.35, 0.5), Vector3(0.1, 1.0, 0.35))


func _arms_swing(target: Dictionary, kind: int, time: float) -> void:
	var after := clampf(time / SWING_SHOWN, 0.0, 1.0)
	match kind:
		VolleySim.Kind.PASS, VolleySim.Kind.SERVE:
			# Manchete: os dois braços esticados e juntos, subindo com o golpe.
			var rise := -0.75 + 0.7 * after
			_arm(target, "l", Vector3(0.18, rise, -1.0), Vector3(0.22, rise + 0.1, -1.0))
			_arm(target, "r", Vector3(-0.18, rise, -1.0), Vector3(-0.22, rise + 0.1, -1.0))
		VolleySim.Kind.SPIKE:
			_arm(target, "l", Vector3(-0.5, -0.3, -0.5), Vector3(-0.1, -0.2, -1.0))
			if after < 0.35:
				_arm(target, "r", Vector3(0.15, 1.0, -0.35), Vector3(0.05, 0.9, -0.7))
			else:
				_arm(target, "r", Vector3(-0.1, -0.35, -1.0), Vector3(-0.2, -0.8, -0.7))
		_:
			# Os dois braços para cima: levantar, mandar à outra quadra e bloquear.
			_arm(target, "l", Vector3(-0.4, 0.8, -0.4), Vector3(0.2, 1.0, -0.25))
			_arm(target, "r", Vector3(0.4, 0.8, -0.4), Vector3(-0.2, 1.0, -0.25))


## Coxa e canela pelos ângulos para a frente (rad).
func _leg(target: Dictionary, side: String, thigh: float, shin: float) -> void:
	target["thigh_" + side] = avatar.aim("thigh_" + side, Quaternion.IDENTITY, Vector3(0.0, -cos(thigh), -sin(thigh)))
	target["shin_" + side] = avatar.aim("shin_" + side, target["thigh_" + side], Vector3(0.0, -cos(shin), -sin(shin)))
	target["foot_" + side] = Quaternion(Vector3.RIGHT, shin * 0.6)


func _legs_run(target: Dictionary, effort: float) -> Vector3:
	for side: String in ["l", "r"]:
		var phase := _phase + (0.0 if side == "l" else PI)
		var thigh := (0.15 + 0.85 * sin(phase)) * effort
		_leg(target, side, thigh, thigh - (0.35 + 0.95 * maxf(0.0, cos(phase))) * effort)
	return Vector3(0.0, -0.05 + 0.04 * absf(cos(_phase)), 0.0) * effort


func _legs_air(target: Dictionary) -> void:
	_leg(target, "l", 0.25, -0.75)
	_leg(target, "r", 0.0, -1.1)


## Esperando a bola: joelhos dobrados e pés afastados, pronto para sair.
func _legs_wait(target: Dictionary) -> Vector3:
	var shift := Vector3(0.0, -0.10 + 0.012 * sin(_time * 5.0), 0.05)
	for side: String in ["l", "r"]:
		var ankle := avatar._bone_rest_origin("foot_" + side) + Vector3(-0.09 if side == "l" else 0.09, 0.0, 0.0)
		var leg := avatar.leg_to(side, shift, ankle)
		target["thigh_" + side] = leg[0]
		target["shin_" + side] = leg[1]
		target["foot_" + side] = Quaternion.IDENTITY
	return shift


## Mergulhando: o corpo esticado, com os braços à frente da cabeça.
func _stretch(target: Dictionary) -> void:
	for bone: String in ["hips", "spine", "chest"]:
		target[bone] = Quaternion.IDENTITY
	target["neck"] = Quaternion(Vector3.RIGHT, 0.35)
	target["head"] = Quaternion(Vector3.RIGHT, 0.8)
	_arm(target, "l", Vector3(-0.1, 1.0, -0.25), Vector3(0.15, 1.0, -0.2))
	_arm(target, "r", Vector3(0.1, 1.0, -0.25), Vector3(-0.15, 1.0, -0.2))
	_leg(target, "l", 0.0, -0.3)
	_leg(target, "r", -0.2, -0.6)
