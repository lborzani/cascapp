class_name VolleyPlayer
extends Node3D

## Um jogador do vôlei na tela: o avatar, na pose do que o [VolleySim.Athlete]
## está fazendo.
##
## Nada tem animação gravada: correr, esperar, passe, levantamento, cortada e
## mergulho são poses montadas aqui (`AvatarModel.pose`), e o corpo vai de uma à
## outra suavizado. No esqueleto, +Y é para cima e -Z a frente do avatar.
##
## O golpe da conta é instantâneo e alcança mais que o braço. A tela resolve as duas
## coisas sem mexer nela: a bola segue uma parábola, então dá para saber antes onde ela
## vai ficar ao alcance ([method _plan]), e o corpo se prepara para lá; no contato
## ([method strike]), o braço vai até a bola e o corpo dá o passo que falta.

enum Gesture { NONE, DIG, SET, SPIKE, BLOCK, HOLD, SERVE }

## Rapidez com que o corpo chega à pose, no contato e no resto, e com que vira (1/s).
const POSE_RATE := 22.0
const CONTACT_RATE := 200.0
const TURN_RATE := 14.0
## Quanto o gesto do golpe fica, quanto disso é a mão parada na bola, e com quanta
## antecedência ele se arma (s).
const SWING_SHOWN := 0.32
const CONTACT := 0.05
const PREPARE := 0.5
const BLOCK_LEAD := 0.25
## O passo que só a tela dá até a bola (m).
const STEP := 0.6
## Deitado, os ombros ficam a isto dos pés, e a bola um pouco adiante deles (m).
const LYING_REACH := 1.85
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
## O gesto da vez, onde a bola está nele (no mundo), o quanto ele já está armado (0 a 1) e
## há quanto tempo o braço saiu; negativo, ainda não saiu.
var _gesture := Gesture.NONE
var _goal := Vector3.ZERO
var _ready_for := 0.0
var _since := -1.0
## Há quanto tempo a bola foi tocada.
var _struck := 99.0
## O passo até a bola, e, no mergulho, onde o corpo cai em volta do jogador.
var _step := Vector3.ZERO
var _lie := Vector3.ZERO
var _was_lying := false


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


## O golpe acertou a bola, que estava em `ball`.
func strike(kind: VolleySim.Kind, ball: Vector3) -> void:
	_struck = 0.0
	_goal = ball
	_gesture = _gesture_of(kind, ball.y - position.y)


## Bola baixa é manchete; o passe aceita uma mais alta antes de virar toque.
static func _gesture_of(kind: VolleySim.Kind, height: float) -> Gesture:
	match kind:
		VolleySim.Kind.SPIKE:
			return Gesture.SPIKE
		VolleySim.Kind.BLOCK:
			return Gesture.BLOCK
		VolleySim.Kind.SERVE:
			return Gesture.SERVE
		VolleySim.Kind.PASS:
			return Gesture.DIG if height < 1.6 else Gesture.SET
	return Gesture.DIG if height < 0.95 else Gesture.SET


## Um quadro do jogador `index` de `view`: `at` e `ball` são ele e a bola entre os dois
## últimos ticks da conta.
func follow(view: VolleySim, index: int, at: Vector3, ball: Vector3, delta: float) -> void:
	var a := view.athletes[index]
	position = at
	_time += delta
	_struck += delta
	var flat := Vector3(a.vel.x, 0.0, a.vel.z)
	var speed := flat.length()
	var lying := a.dive > 0.0 or a.down > 0.0
	_plan(view, index, at, ball)
	var touching := _struck < CONTACT + delta
	var forward := _face(a, at, flat, lying, touching, delta)
	_place(a, at, forward, lying, touching, delta)
	_phase += speed * STRIDE * delta

	# Primeiro o corpo, já suavizado; os braços partem de onde os ombros ficaram.
	var target := {}
	var shift := _body(target, a, speed, lying)
	var into := avatar.skeleton.global_transform.affine_inverse()
	_look(target, into * ball, view.live or view.phase == VolleySim.Phase.SERVE, lying)
	var rate := CONTACT_RATE if touching else POSE_RATE
	_blend(target, 1.0 - exp(-delta * rate))
	_shift = _shift.lerp(shift, 1.0 - exp(-delta * rate))
	var arms := {"chest": _turns["chest"]}
	_arms(arms, into, into * ball, a, speed, lying)
	arms.erase("chest")
	if _gesture == Gesture.SPIKE and _since >= 0.0:
		rate = maxf(rate, 50.0)
	_blend(arms, 1.0 - exp(-delta * rate))
	avatar.pose(_turns, _shift)


func _blend(target: Dictionary, weight: float) -> void:
	for bone: String in target:
		_turns[bone] = (_turns.get(bone, Quaternion.IDENTITY) as Quaternion).slerp(target[bone], weight)


# --- o que fazer -----------------------------------------------------------------

## Escolhe o gesto deste quadro: o do golpe que acabou de sair, o de quem segura a bola do
## saque, ou o que se arma para a bola que vem.
func _plan(view: VolleySim, index: int, at: Vector3, ball: Vector3) -> void:
	if _struck < SWING_SHOWN:
		_since = _struck
		_ready_for = 1.0
		return
	var a := view.athletes[index]
	_gesture = Gesture.NONE
	_ready_for = 0.0
	_since = -1.0
	if view.phase == VolleySim.Phase.SERVE:
		if index == view.server:
			_gesture = Gesture.HOLD
			_goal = ball
			_ready_for = 1.0
		return
	var lying := a.dive > 0.0 or a.down > 0.0
	var ahead := Vector3(-a.side(), 0.0, 0.0)
	var left := INF
	if view.live and view.may_touch(index) and a.down <= 0.0:
		left = _meet(view, a, at, ball)
	if a.airborne():
		var theirs := view.last >= 0 and view.athletes[view.last].team != a.team
		if theirs and ball.x * a.side() < 0.0 and absf(at.x) < VolleySim.BLOCK_X:
			_gesture = Gesture.BLOCK
			# Os braços vão para onde a bola cruza a rede, se ela já vem.
			var t := -ball.x / view.ball_vel.x if view.ball_vel.x * a.side() > 0.0 else INF
			if t < BLOCK_LEAD:
				_goal = ball + view.ball_vel * t - Vector3(0.0, 0.5 * VolleySim.BALL_GRAVITY * t * t, 0.0)
				_ready_for = 1.0 - t / BLOCK_LEAD
			return
		elif view.last != index:
			_gesture = Gesture.SPIKE
		if left == INF:
			_goal = at + ahead * 0.4 + Vector3.UP * 2.25
		_ready_for = 1.0
	elif left < INF:
		_ready_for = 1.0 - left / PREPARE
		_gesture = _gesture_of(view._ground_kind(), _goal.y - at.y)
	# Apertou e não havia bola: o gesto sai no vazio. Com ela chegando, ele espera armado.
	if a.swing_time < SWING_SHOWN and not lying and not (a.buffer > 0.0 and left < INF):
		_since = a.swing_time
		_ready_for = 1.0
		if left == INF:
			var high := {VolleySim.Kind.PASS: 0.9, VolleySim.Kind.SPIKE: 2.2}
			_goal = at + ahead * 0.45 + Vector3.UP * float(high.get(a.swing, 1.9))
		_gesture = _gesture_of(a.swing, _goal.y - at.y)


## Em quanto tempo a bola fica ao alcance de `a`, seguindo os dois como vão (s), e põe em
## [member _goal] onde ela vai estar. Infinito se não fica antes de [constant PREPARE].
func _meet(view: VolleySim, a: VolleySim.Athlete, at: Vector3, ball: Vector3) -> float:
	var reach := VolleySim.REACH
	# No chão, o passe espera a bola descer à altura da manchete.
	var low := VolleySim.REACH_LOW
	var high := 1.25 if view.touches == 0 else 1.9
	if a.dive > 0.0:
		reach = VolleySim.DIVE_REACH
		low = -1.0
		high = VolleySim.DIVE_HIGH
	elif a.airborne():
		reach = VolleySim.AIR_REACH
		low = VolleySim.AIR_LOW
		high = VolleySim.AIR_HIGH
	for i in 16:
		var t := PREPARE * i / 15.0
		var there := ball + view.ball_vel * t - Vector3(0.0, 0.5 * VolleySim.BALL_GRAVITY * t * t, 0.0)
		if there.y < VolleySim.BALL_R * 0.5:
			break
		if there.x * a.side() < 0.0:
			continue
		var me := at + a.vel * t
		if a.airborne():
			me.y -= 0.5 * VolleySim.GRAVITY * t * t
		var height := there.y - me.y
		if height >= low and height <= high and Vector2(there.x - me.x, there.z - me.z).length() <= reach:
			_goal = there
			return t
	return INF


# --- o corpo ---------------------------------------------------------------------

## Vira o avatar e devolve para onde ele olha: correndo, para onde vai; armando a manchete
## ou o toque, para a bola; no resto, para a rede.
func _face(a: VolleySim.Athlete, at: Vector3, flat: Vector3, lying: bool, touching: bool, delta: float) -> Vector3:
	var speed := flat.length()
	var facing := Vector3(-a.side(), 0.0, 0.0)
	var to := Vector3(_goal.x - at.x, 0.0, _goal.z - at.z)
	if lying:
		if speed <= 0.5:
			return -basis.z
		facing = flat / speed
	elif _gesture in [Gesture.DIG, Gesture.SET] and _ready_for > 0.3 and to.length() > 0.35:
		facing = to.normalized()
	elif speed > 2.0 and _since < 0.0 and not a.airborne():
		facing = flat / speed
	var rate := 40.0 if lying or touching else TURN_RATE
	rotation.y = lerp_angle(rotation.y, atan2(-facing.x, -facing.z), 1.0 - exp(-delta * rate))
	return -basis.z


## Onde o corpo fica em volta do jogador: o passo até a bola, e o mergulho.
func _place(a: VolleySim.Athlete, at: Vector3, forward: Vector3, lying: bool, touching: bool, delta: float) -> void:
	var to := Vector3(_goal.x - at.x, 0.0, _goal.z - at.z)
	var right := forward.cross(Vector3.UP)
	var step := Vector3.ZERO
	var height := 0.0
	if lying:
		if not _was_lying:
			_lie = -forward * 1.1
		if a.dive > 0.0 and _gesture != Gesture.NONE:
			# O corpo voa de modo que os braços cheguem à bola.
			_lie = forward * clampf(to.dot(forward) - LYING_REACH, -1.7, -0.6) + right * clampf(to.dot(right), -0.5, 0.5)
		step = _lie
		height = clampf(_goal.y - at.y - 0.3, 0.16, 0.75) if a.dive > 0.0 and _gesture != Gesture.NONE else 0.16
	else:
		match _gesture:
			Gesture.DIG:
				step = to - forward * 0.52
			Gesture.SET:
				step = to - forward * 0.3
			Gesture.SPIKE:
				if _since >= 0.0:
					step = to - forward * 0.35 - right * 0.2
			Gesture.BLOCK:
				step = to - forward * 0.3
		step = step.limit_length(STEP) * _ready_for
		# Nunca por dentro da rede.
		step.x = a.side() * maxf((at.x + step.x) * a.side(), 0.35) - at.x
	_was_lying = lying
	var weight := 1.0 - exp(-delta * (60.0 if touching else 14.0))
	_step = _step.lerp(step, weight)
	_tilt.rotation.x = lerpf(_tilt.rotation.x, -1.42 if lying else 0.0, 1.0 - exp(-delta * 16.0))
	var local := basis.inverse() * _step
	_tilt.position = Vector3(local.x, lerpf(_tilt.position.y, height, weight), local.z)


## Tronco e pernas; devolve o deslocamento do quadril.
func _body(target: Dictionary, a: VolleySim.Athlete, speed: float, lying: bool) -> Vector3:
	if lying:
		_stretch(target)
		return Vector3.ZERO
	# Quanto do golpe já passou, de 0 a 1; antes dele, 0.
	var after := smoothstep(CONTACT, 0.2, _since)
	if a.airborne():
		match _gesture:
			Gesture.SPIKE:
				# Arqueado, com o ombro da mão que bate atrás; e o corpo inteiro fecha.
				_trunk(target, lerpf(-0.3 if _since < 0.0 else -0.05, 0.6, after), -0.6 if _since < 0.0 else lerpf(0.1, 0.55, after))
				_leg(target, "l", lerpf(-0.05, 0.6, after), lerpf(-1.1, 0.1, after))
				_leg(target, "r", lerpf(-0.3, 0.3, after), lerpf(-1.5, -0.2, after))
			Gesture.BLOCK:
				_trunk(target, lerpf(0.05, 0.3, after))
				_leg(target, "l", 0.1, -0.2)
				_leg(target, "r", 0.1, -0.3)
			_:
				_trunk(target, 0.16)
				_legs_air(target)
		return Vector3.ZERO
	if speed > 1.0:
		_trunk(target, 0.3)
		return _legs_run(target, clampf(speed / VolleySim.RUN_SPEED, 0.0, 1.0))
	if mood > 0:
		# Pulinhos no lugar, com os braços para cima; cada um no seu compasso.
		var hop := absf(sin(_time * 7.0 + position.z))
		_trunk(target, 0.16)
		_leg(target, "l", 0.5 * (1.0 - hop), -0.5 * (1.0 - hop))
		_leg(target, "r", 0.5 * (1.0 - hop), -0.5 * (1.0 - hop))
		return Vector3(0.0, 0.32 * hop - 0.06, 0.0)
	# Abaixa para a bola baixa e estica as pernas depois do contato.
	var height := _goal.y - position.y
	var crouch := 0.0
	match _gesture:
		Gesture.DIG:
			crouch = clampf((1.2 - height) * 0.5, 0.06, 0.3) * _ready_for
		Gesture.SET:
			crouch = clampf((1.8 - height) * 0.6, 0.02, 0.32) * _ready_for
		Gesture.HOLD, Gesture.SERVE:
			_trunk(target, 0.2, -0.35 if _gesture == Gesture.HOLD else 0.2)
			return _legs_wait(target, 0.0, 0.16)
	crouch = lerpf(crouch, -0.08, after)
	_trunk(target, 0.16 + 0.8 * maxf(crouch, 0.0) * (0.4 if _gesture == Gesture.SET else 1.0))
	return _legs_wait(target, crouch)


## O tronco inclinado `lean` para a frente, com o ombro direito `twist` à frente (rad).
func _trunk(target: Dictionary, lean: float, twist := 0.0) -> void:
	lean += 0.015 * sin(_time * 2.4)
	target["hips"] = Quaternion.IDENTITY
	target["spine"] = Quaternion(Vector3.UP, twist * 0.4) * Quaternion(Vector3.RIGHT, -lean)
	target["chest"] = Quaternion(Vector3.UP, twist) * Quaternion(Vector3.RIGHT, -lean)


## A cabeça: segue a bola em jogo, até onde o pescoço vai. `ball` no espaço do esqueleto.
func _look(target: Dictionary, ball: Vector3, playing: bool, lying: bool) -> void:
	if lying:
		return
	if not playing:
		# Quem perdeu o ponto fica de cabeça baixa.
		target["neck"] = Quaternion(Vector3.RIGHT, -0.5 if mood < 0 else -0.06)
		target["head"] = Quaternion(Vector3.RIGHT, -0.75 if mood < 0 else 0.12)
		return
	var to := ball - avatar.joint("head", _turns, _shift)
	var yaw := clampf(atan2(-to.x, -to.z), -1.1, 1.1)
	var pitch := clampf(atan2(to.y, Vector2(to.x, to.z).length()), -0.6, 0.8)
	target["neck"] = Quaternion(Vector3.UP, yaw * 0.5) * Quaternion(Vector3.RIGHT, pitch * 0.4)
	target["head"] = Quaternion(Vector3.UP, yaw) * Quaternion(Vector3.RIGHT, pitch)


# --- os braços -------------------------------------------------------------------

func _arms(target: Dictionary, into: Transform3D, ball: Vector3, a: VolleySim.Athlete, speed: float, lying: bool) -> void:
	var goal := into * _goal
	var after := smoothstep(CONTACT, 0.2, _since)
	if lying:
		if _gesture == Gesture.NONE:
			_arm(target, "l", Vector3(-0.1, 1.0, -0.25), Vector3(0.15, 1.0, -0.2))
			_arm(target, "r", Vector3(0.1, 1.0, -0.25), Vector3(-0.15, 1.0, -0.2))
			return
		# Deitado, o chão é a frente do esqueleto: as mãos entram por baixo da bola.
		for side: float in [-1.0, 1.0]:
			_hand_to(target, side, goal + Vector3(0.04 * side, -0.05, -0.1), Vector3(side, 0.0, -0.5))
		return
	match _gesture:
		Gesture.DIG:
			# Manchete: os antebraços juntos por baixo da bola, subindo com o golpe.
			var plate := (Vector3(0.0, 0.62, -0.42) + _shift).lerp(goal + Vector3(0.0, -0.12, 0.04), smoothstep(0.0, 1.0, _ready_for))
			plate += Vector3(0.0, 0.3, -0.05) * after
			for side: float in [-1.0, 1.0]:
				_hand_to(target, side, plate + Vector3(0.035 * side, 0.0, 0.0), Vector3(0.3 * side, -1.0, 0.2))
		Gesture.SET:
			# Toque: as mãos abertas em volta da bola, acima da testa, e os braços esticam.
			var cup := (Vector3(0.0, 1.34, -0.24) + _shift).lerp(goal + Vector3(0.0, -0.06, 0.07), smoothstep(0.0, 1.0, _ready_for))
			cup += Vector3(0.0, 0.24, -0.06) * after
			for side: float in [-1.0, 1.0]:
				_hand_to(target, side, cup + Vector3(0.11 * side, 0.0, 0.0), Vector3(side, -0.6, -0.2), 0.5)
		Gesture.SPIKE:
			_arms_spike(target, goal, ball)
		Gesture.BLOCK:
			for side: float in [-1.0, 1.0]:
				# Os dois braços esticados para o alto, e as mãos fecham na bola que vem.
				var high := Vector3(0.0, 1.56, -0.1) + _shift
				var wall := high.lerp(goal + Vector3(0.0, 0.0, 0.08), smoothstep(0.0, 1.0, _ready_for))
				_hand_to(target, side, wall + Vector3(0.09 * side, -0.12 * after, -0.12 * after), Vector3(side, 0.0, 0.2))
		Gesture.HOLD:
			_hand_to(target, -1.0, goal + Vector3(0.0, -0.14, 0.02), Vector3(-0.6, -1.0, 0.2))
			_arm(target, "r", Vector3(0.25, -0.75, 0.65), Vector3(0.1, -0.85, 0.45))
		Gesture.SERVE:
			# Saque por baixo: a direita passa pela bola e termina no alto.
			_arm(target, "l", Vector3(-0.4, -0.8, -0.3), Vector3(-0.1, -0.5, -0.9))
			if _since < CONTACT:
				_hand_to(target, 1.0, goal + Vector3(0.0, -0.08, 0.1), Vector3(0.4, -1.0, 0.3))
			else:
				var rise := lerpf(-0.2, 0.95, after)
				_arm(target, "r", Vector3(-0.05, sin(rise), -cos(rise)), Vector3(-0.15, sin(rise + 0.2), -cos(rise + 0.2)))
		_:
			_arms_free(target, a, speed)


func _arms_spike(target: Dictionary, goal: Vector3, ball: Vector3) -> void:
	if _since < 0.0:
		# A esquerda aponta a bola e a direita arma, com o cotovelo alto e atrás.
		var to := (ball - avatar.joint("upper_arm_l", _turns, _shift)).normalized()
		to = Vector3(clampf(to.x, -0.6, 0.4), maxf(to.y, 0.4), minf(to.z, -0.2))
		_arm(target, "l", to, to)
		_arm(target, "r", Vector3(0.8, 0.2, 0.55), Vector3(-0.35, 0.85, 0.3))
		return
	_arm(target, "l", Vector3(-0.45, -0.6, -0.4), Vector3(0.35, -0.1, -1.0))
	if _since < CONTACT:
		_hand_to(target, 1.0, goal + Vector3(0.0, 0.03, 0.12), Vector3(1.0, 0.0, 0.4))
		return
	# O chicote: do alto até o quadril do outro lado.
	var sweep := smoothstep(CONTACT, 0.18, _since)
	var angle := lerpf(1.3, -1.1, sweep)
	_arm(target, "r", Vector3(-0.35 * sweep, sin(angle), -cos(angle)), Vector3(-0.5 * sweep, sin(angle - 0.3), -cos(angle - 0.3)))


## Sem bola por perto: correndo, comemorando, lamentando, no ar depois do golpe ou à espera.
func _arms_free(target: Dictionary, a: VolleySim.Athlete, speed: float) -> void:
	if a.airborne():
		_arm(target, "l", Vector3(-0.75, -0.4, -0.2), Vector3(-0.4, -0.3, -0.8))
		_arm(target, "r", Vector3(0.75, -0.4, -0.2), Vector3(0.4, -0.3, -0.8))
	elif speed > 1.0:
		var swing := sin(_phase)
		_arm(target, "l", Vector3(-0.3, -0.8, 0.8 * swing), Vector3(-0.05, 0.1 - 0.4 * swing, -1.0))
		_arm(target, "r", Vector3(0.3, -0.8, -0.8 * swing), Vector3(0.05, 0.1 + 0.4 * swing, -1.0))
	elif mood > 0:
		var wave := 0.25 * sin(_time * 14.0)
		_arm(target, "l", Vector3(-0.5, 0.9, -0.1), Vector3(-0.2 + wave, 1.0, -0.1))
		_arm(target, "r", Vector3(0.5, 0.9, -0.1), Vector3(0.2 + wave, 1.0, -0.1))
	elif mood < 0:
		_arm(target, "l", Vector3(-0.15, -1.0, -0.25), Vector3(-0.05, -1.0, -0.3))
		_arm(target, "r", Vector3(0.15, -1.0, -0.25), Vector3(0.05, -1.0, -0.3))
	else:
		_arm(target, "l", Vector3(-0.35, -0.8, -0.45), Vector3(0.15, 0.0, -1.0))
		_arm(target, "r", Vector3(0.35, -0.8, -0.45), Vector3(-0.15, 0.0, -1.0))


## Braço e antebraço apontados para `upper` e `fore`.
func _arm(target: Dictionary, side: String, upper: Vector3, fore: Vector3) -> void:
	var parent: Quaternion = target.get("chest", Quaternion.IDENTITY)
	target["upper_arm_" + side] = avatar.aim("upper_arm_" + side, parent, upper)
	target["forearm_" + side] = avatar.aim("forearm_" + side, target["upper_arm_" + side], fore)
	target["hand_" + side] = target["forearm_" + side]


## Leva o pulso do lado `side` (-1 esquerdo, 1 direito) até `wrist`, no espaço do
## esqueleto; `bent` dobra a mão para trás (rad).
func _hand_to(target: Dictionary, side: float, wrist: Vector3, elbow: Vector3, bent := 0.0) -> void:
	var name := "l" if side < 0.0 else "r"
	var turns := avatar.arm_to(name, _turns, _shift, wrist, elbow)
	target["upper_arm_" + name] = turns[0]
	target["forearm_" + name] = turns[1]
	target["hand_" + name] = Quaternion(Vector3.RIGHT, bent) * (turns[1] as Quaternion)


# --- as pernas -------------------------------------------------------------------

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


## No lugar: joelhos dobrados e pés afastados, pronto para sair. `crouch` abaixa mais o
## quadril (negativo, estica as pernas) e `split` põe o pé esquerdo à frente.
func _legs_wait(target: Dictionary, crouch := 0.0, split := 0.0) -> Vector3:
	var shift := Vector3(0.0, -0.10 - crouch + 0.012 * sin(_time * 5.0), 0.05 + 0.4 * maxf(crouch, 0.0))
	for side: String in ["l", "r"]:
		var out := -1.0 if side == "l" else 1.0
		var ankle := avatar._bone_rest_origin("foot_" + side) + Vector3(0.09 * out, 0.0, split * out)
		var leg := avatar.leg_to(side, shift, ankle)
		target["thigh_" + side] = leg[0]
		target["shin_" + side] = leg[1]
		target["foot_" + side] = Quaternion.IDENTITY
	return shift


## Mergulhando: o corpo esticado e a cabeça erguida.
func _stretch(target: Dictionary) -> void:
	for bone: String in ["hips", "spine", "chest"]:
		target[bone] = Quaternion.IDENTITY
	target["neck"] = Quaternion(Vector3.RIGHT, 0.35)
	target["head"] = Quaternion(Vector3.RIGHT, 0.8)
	_leg(target, "l", 0.0, -0.3)
	_leg(target, "r", -0.2, -0.6)
