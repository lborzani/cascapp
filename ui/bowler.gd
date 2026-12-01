class_name Bowler
extends AvatarModel

## O avatar que arremessa no boliche.
##
## Nada tem animação gravada. O braço direito aponta, a cada quadro, para onde a
## bola está ([method reach]), e a bola é o pêndulo do balanço de `BowlingView`;
## por isso o pivô do pêndulo é o ombro, e `REACH` (do ombro ao centro da bola na
## mão, com o braço esticado) é o braço do pêndulo. As pernas ficam no passo do
## arremesso, com o joelho da frente dobrado ([method crouch]), e o resto do corpo
## segue [method animate]: respira, olha em volta, gira o tronco com o balanço e
## se ergue depois de soltar.

## Do ombro ao centro da bola na mão, com o braço esticado: o número que o
## `build_avatar.py` imprime ("alcance do ombro à bola").
const REACH := 0.5427
## O centro da bola na mão, a partir do pulso: ao longo dos dedos (o `GRIP` vezes
## o `bulk` do `build_avatar.py`) e afastado da palma (o raio da bola e um pouco).
const GRIP_ALONG := 0.099
const GRIP_OFF := 0.121
## O passo do arremesso (destro), no espaço do esqueleto: o quadril desce e vai à
## frente; o tornozelo esquerdo fica à frente, com o joelho dobrado, e o direito
## atrás, apoiado no bico (`BACK_TOE` rad). Fundo assim porque o braço do avatar é
## curto para a altura dele: é o que deixa a bola encostar na pista no fundo do
## balanço sem o tronco deitar.
const HIPS_SHIFT := Vector3(0.0, -0.33, -0.10)
const FRONT_ANKLE := Vector3(-0.10, 0.0, -0.45)
const BACK_ANKLE := Vector3(0.13, 0.03, 0.46)
const BACK_TOE := 0.61
## O ombro direito caído, como no arremesso de verdade (rad).
const ROLL := 0.21
## O giro do tronco (rad) com a bola no fim do recuo. Em volta do eixo de pé, ele
## não muda a altura do ombro, e por isso a bola continua tocando a pista no fundo
## do balanço.
const TWIST := 0.22
## Quanto da inclinação o tronco desfaz depois de soltar (ele se ergue).
const RISE := 0.45

## As pernas no passo (giros de `leg_to`) e a inclinação do tronco que põe o
## ombro na altura pedida ([method crouch]).
var _legs := {}
var _lean := 0.0
## Os giros do braço direito esticado e pendurado, com a palma para a pista, e o
## do cotovelo que estica o antebraço.
var _hang := Quaternion.IDENTITY
var _straight := Quaternion.IDENTITY
## O centro da bola no espaço da mão em repouso.
var _ball_in_hand := Vector3.ZERO
var _shoulder := -1
var _hand := -1


func _ready() -> void:
	super()
	_shoulder = skeleton.find_bone("upper_arm_r")
	_hand = skeleton.find_bone("hand_r")
	var shoulder := _bone_rest_origin("upper_arm_r")
	var elbow := _bone_rest_origin("forearm_r")
	var wrist := _bone_rest_origin("hand_r")
	var upper := (elbow - shoulder).normalized()
	var fore := (wrist - elbow).normalized()
	# A palma olha para a coxa em repouso: para dentro, perpendicular ao antebraço.
	var palm := -(Vector3.RIGHT - fore * fore.x).normalized()
	var ball := wrist + fore * GRIP_ALONG + palm * GRIP_OFF
	_ball_in_hand = skeleton.get_bone_global_rest(_hand).affine_inverse() * ball
	_straight = Quaternion(fore, upper)
	var offset := elbow + _straight * (ball - elbow) - shoulder
	# Pendurado: a bola reta abaixo do ombro, e a palma virada para a pista.
	var drop := Quaternion(offset.normalized(), Vector3.DOWN)
	var facing := drop * (_straight * palm)
	var level := Vector3(facing.x, 0.0, facing.z).normalized()
	_hang = Quaternion(Vector3.DOWN, level.signed_angle_to(Vector3.FORWARD, Vector3.DOWN)) * drop


## O passo do arremesso, com o ombro direito a `shoulder_height` do chão: as
## pernas no passo e o tronco inclinado o quanto precisa.
func crouch(shoulder_height: float) -> void:
	var ankle := Vector3(0.0, _bone_rest_origin("foot_l").y, 0.0)
	var front := leg_to("l", HIPS_SHIFT, FRONT_ANKLE + ankle)
	var back := leg_to("r", HIPS_SHIFT, BACK_ANKLE + ankle)
	_legs = {
		"thigh_l": front[0], "shin_l": front[1], "foot_l": Quaternion.IDENTITY,
		"thigh_r": back[0], "shin_r": back[1], "foot_r": Quaternion(Vector3.RIGHT, -BACK_TOE),
	}
	# Quanto mais inclinado, mais baixo o ombro: a inclinação certa, por bisseção.
	var low := 0.0
	var high := 1.45
	for i in 40:
		_lean = (low + high) / 2.0
		animate(0.0, 0.0, 0.0)
		if skeleton.get_bone_global_pose(_shoulder).origin.y > shoulder_height:
			low = _lean
		else:
			high = _lean
	_lean = (low + high) / 2.0
	animate(0.0, 0.0, 0.0)


## O corpo num instante. `time` em segundos (respiração e olhar), `swing` de -1
## (bola toda à frente) a 1 (bola toda atrás) e `rise` de 0 (agachado) a 1
## (erguido, depois de soltar). Com `time` 0, `swing` 0 e `rise` 0 o ombro fica
## exatamente na altura de [method crouch]. O braço da bola fica pendurado até
## [method reach] apontá-lo.
func animate(time: float, swing: float, rise: float) -> void:
	var breath := sin(time * 2.2)
	var hold := 1.0 - rise
	var lean := _lean * (1.0 - RISE * rise) + 0.012 * breath
	# Bola atrás: o ombro direito vai junto para trás. Depois de soltar, ele termina
	# à frente, para onde a bola foi.
	var twist := -TWIST * swing * hold + 0.15 * rise
	var turns := _legs.duplicate()
	var trunk := Quaternion(Vector3.UP, twist) * Quaternion(Vector3.FORWARD, ROLL * hold) \
		* Quaternion(Vector3.RIGHT, -lean)
	turns["spine"] = trunk
	turns["chest"] = trunk
	# Pescoço e cabeça desfazem quase toda a inclinação e parte do giro, para
	# continuar olhando a pista, e o olhar passeia de leve.
	turns["neck"] = Quaternion(Vector3.UP, twist * 0.6) * Quaternion(Vector3.RIGHT, -lean * 0.5)
	turns["head"] = Quaternion(Vector3.UP, twist * 0.3 + 0.07 * sin(time * 0.6)) \
		* Quaternion(Vector3.RIGHT, -lean * 0.15 + 0.03 * sin(time * 0.9 + 1.0))
	# O braço livre: aberto para o equilíbrio, mais aberto com a bola atrás, e para
	# trás no fim do arremesso.
	var open := Vector3(-0.8 - 0.25 * maxf(swing, 0.0) * hold, -0.5 + 0.04 * sin(time * 1.3), -0.3 + 0.6 * rise)
	turns["upper_arm_l"] = aim("upper_arm_l", trunk, open)
	turns["forearm_l"] = aim("forearm_l", turns["upper_arm_l"], open + Vector3(0.1, 0.25, -0.3))
	turns["upper_arm_r"] = _hang
	turns["forearm_r"] = _hang * _straight
	pose(turns, HIPS_SHIFT)


## Onde está o ombro direito (o pivô do braço), no mundo.
func shoulder() -> Vector3:
	return skeleton.global_transform * skeleton.get_bone_global_pose(_shoulder).origin


## Leva o avatar para o ombro direito ficar em `pivot`.
func place(pivot: Vector3) -> void:
	global_position += pivot - shoulder()


## Aponta o braço direito, esticado, para o centro da bola ficar em `point` (no mundo).
func reach(point: Vector3) -> void:
	var to := skeleton.global_transform.affine_inverse() * point - skeleton.get_bone_global_pose(_shoulder).origin
	if to.length() < 0.001:
		return
	var arm := Quaternion(Vector3.DOWN, to.normalized()) * _hang
	_turns["upper_arm_r"] = arm
	_turns["forearm_r"] = arm * _straight
	_apply()


## Onde fica o centro da bola na mão direita, no mundo; para os testes.
func grip() -> Vector3:
	return skeleton.global_transform * (skeleton.get_bone_global_pose(_hand) * _ball_in_hand)
