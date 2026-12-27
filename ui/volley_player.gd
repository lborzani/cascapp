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
## A passada: quantos metros ela anda de frente e de costas, e que parte dela cada pé passa
## no chão. Parado no chão, o pé recua o que o corpo avança, e por isso não escorrega.
const STRIDE := 2.0
const STRIDE_BACK := 1.25
const GROUNDED := 0.45
## Correndo para longe da rede por mais que isto (s), o avatar se vira; menos, vai de costas.
const TURN_AWAY := 0.4
## Quanto dura o amortecer da queda (s).
const CUSHION := 0.34

## As reações ao ponto: pular, puxar o punho, girar de braços abertos e dançar; ou baixar a
## cabeça, levar as mãos a ela e apoiá-las nos joelhos.
enum Cheer {HOP, PUMP, SPIN, DANCE}
enum Lament {SLUMP, HEAD, KNEES}

## Maior que a vida: na quadra inteira vista de longe, o avatar de 1,5 m sumia.
const SIZE := 1.3

var avatar: AvatarModel = null
## O nome de quem joga, em cima do avatar. Vazio some.
var tag := NameTag.new()
## Depois do ponto: 1 comemora, -1 lamenta, 0 joga; e qual das reações (`Cheer` ou `Lament`).
var mood := 0
var act := 0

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
## A velocidade com atraso: a diferença para a de agora é o arranque e a freada.
var _drift := Vector3.ZERO
## Há quanto tempo corre para longe da rede.
var _away := 0.0
## A rapidez da queda, o tranco dela (0 a 1) e há quanto tempo os pés bateram no chão.
var _fall := 0.0
var _impact := 0.0
var _landed := 99.0
var _was_air := false
## Onde estão os tornozelos e para onde vão, no espaço do esqueleto; com os pés no ar, as
## pernas são ângulos, e o destino fica vazio.
var _feet := {}
var _feet_to := {}
## Quanto o bico de cada pé aponta para baixo (rad, negativo), e para onde isso vai.
var _pitch := {"l": 0.0, "r": 0.0}
var _toes := {"l": 0.0, "r": 0.0}
var _playing := false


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


## O ponto acabou: `turn` escolhe a reação, e vizinhos dão reações diferentes.
func react(to: int, turn := 0) -> void:
	mood = to
	act = posmod(turn, Cheer.size() if to > 0 else Lament.size())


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
	# Cada um no seu compasso.
	if _time == 0.0:
		_time = index * 1.9
	_time += delta * (0.88 + 0.08 * index)
	_playing = view.live or view.phase == VolleySim.Phase.SERVE
	_struck += delta
	var flat := Vector3(a.vel.x, 0.0, a.vel.z)
	var speed := flat.length()
	var lying := a.dive > 0.0 or a.down > 0.0
	_plan(view, index, at, ball)
	var touching := _struck < CONTACT + delta
	_land(a, lying, delta)
	var forward := _face(a, at, flat, lying, touching, delta)
	_place(a, at, forward, lying, touching, delta)
	# A corrida vista pelo avatar: para onde ele vai e quanto está mudando.
	var turn := basis.inverse()
	var going := turn * flat
	var tip := (going * 0.3 + turn * (flat - _drift) * 0.24) / VolleySim.RUN_SPEED
	_drift = _drift.lerp(flat, 1.0 - exp(-delta * 8.0))
	_phase += speed / _stride(going) * delta

	# Primeiro o corpo, já suavizado; os braços partem de onde os ombros ficaram.
	var target := {}
	var shift := _body(target, a, going, tip, lying)
	var into := avatar.skeleton.global_transform.affine_inverse()
	_look(target, into * ball, lying)
	var rate := CONTACT_RATE if touching else POSE_RATE
	_blend(target, 1.0 - exp(-delta * rate))
	_shift = _shift.lerp(shift, 1.0 - exp(-delta * rate))
	_plant((at.y + _tilt.position.y) / SIZE, lying, delta)
	var arms := {"chest": _turns["chest"]}
	_arms(arms, into, into * ball, a, going, lying)
	arms.erase("chest")
	if _gesture == Gesture.SPIKE and _since >= 0.0:
		rate = maxf(rate, 50.0)
	elif _gesture == Gesture.NONE:
		# Os braços da corrida vão e voltam depressa: devagar, eles mal balançavam.
		rate = maxf(rate, 45.0 * _effort(speed))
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

## Vira o avatar e devolve para onde ele olha: armando a manchete ou o toque, para a bola;
## no resto, para a rede. Correndo, ele só se vira em parte para onde vai, e as pernas
## cruzam ou recuam; de costas para a rede, só numa corrida longa.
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
	elif speed > 1.5 and _since < 0.0 and not a.airborne():
		var angle := facing.signed_angle_to(flat, Vector3.UP)
		_away = _away + delta if absf(angle) > 1.9 else 0.0
		if _away > TURN_AWAY:
			facing = flat / speed
		else:
			facing = facing.rotated(Vector3.UP, signf(angle) * 0.65 * minf(absf(angle), PI - absf(angle)))
	else:
		_away = 0.0
		if _reacting(speed) and not a.airborne():
			# Meio de frente para a câmera, que vê a quadra de lado.
			facing = (facing + Vector3(0.0, 0.0, 0.9)).normalized()
			if mood > 0 and act == Cheer.SPIN:
				facing = facing.rotated(Vector3.UP, _time * 7.0)
	var rate := 40.0 if lying or touching else TURN_RATE
	rotation.y = lerp_angle(rotation.y, atan2(-facing.x, -facing.z), 1.0 - exp(-delta * rate))
	return -basis.z


## Onde o corpo fica em volta do jogador: o passo até a bola, e o mergulho.
func _place(a: VolleySim.Athlete, at: Vector3, forward: Vector3, lying: bool, touching: bool, delta: float) -> void:
	var to := Vector3(_goal.x - at.x, 0.0, _goal.z - at.z)
	var right := forward.cross(Vector3.UP)
	var step := Vector3.ZERO
	var height := 0.0
	var lean := 0.0
	if lying:
		if not _was_lying:
			_lie = -forward * 1.1
		if a.dive > 0.0 and _gesture != Gesture.NONE:
			# O corpo voa de modo que os braços cheguem à bola.
			_lie = forward * clampf(to.dot(forward) - LYING_REACH, -1.7, -0.6) + right * clampf(to.dot(right), -0.5, 0.5)
		# Levantando, o corpo volta para cima dos pés.
		var rise := _rising(a)
		step = _lie.lerp(-forward * 0.5, rise)
		height = clampf(_goal.y - at.y - 0.3, 0.16, 0.75) if a.dive > 0.0 and _gesture != Gesture.NONE else 0.16 * (1.0 - rise)
		lean = lerpf(-1.42, -0.6, rise)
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
	_tilt.rotation.x = lerpf(_tilt.rotation.x, lean, 1.0 - exp(-delta * 16.0))
	# Estica ao subir e achata ao cair, sem mudar de volume.
	var tall := 1.0
	if a.airborne():
		tall += 0.07 * clampf(a.vel.y / VolleySim.JUMP_SPEED, 0.0, 1.0)
	elif not lying:
		tall -= 0.1 * _cushion()
	tall = lerpf(_tilt.scale.y / SIZE, tall, 1.0 - exp(-delta * 18.0))
	_tilt.scale = SIZE * Vector3(1.0 / sqrt(tall), tall, 1.0 / sqrt(tall))
	var local := basis.inverse() * _step
	_tilt.position = Vector3(local.x, lerpf(_tilt.position.y, height, weight), local.z)


## Os pés tocaram o chão, do pulo ou do mergulho: guarda o tranco para o corpo amortecer.
func _land(a: VolleySim.Athlete, lying: bool, delta: float) -> void:
	_landed += delta
	if a.airborne():
		_fall = a.vel.y
	elif _was_air:
		_impact = clampf(-_fall / VolleySim.JUMP_SPEED, 0.0, 1.0)
		_landed = 0.0
	if _was_lying and not lying:
		_impact = 0.9
		_landed = 0.0
	_was_air = a.airborne()


## Quanto da queda ainda falta amortecer, de 0 a 1.
func _cushion() -> float:
	return _impact * (1.0 - smoothstep(0.05, CUSHION, _landed))


## No fim do mergulho, o quanto ele já se levantou, de 0 a 1.
func _rising(a: VolleySim.Athlete) -> float:
	return 0.0 if a.dive > 0.0 else 1.0 - smoothstep(0.02, 0.26, a.down)


## Tronco e pernas; devolve o deslocamento do quadril. `going` é a velocidade e `tip` o quanto
## o corpo pende (rad), os dois vistos pelo avatar.
func _body(target: Dictionary, a: VolleySim.Athlete, going: Vector3, tip: Vector3, lying: bool) -> Vector3:
	_feet_to = {}
	if lying:
		return _stretch(target, a)
	# Quanto do golpe já passou, de 0 a 1; antes dele, 0.
	var after := smoothstep(CONTACT, 0.2, _since)
	if a.airborne():
		match _gesture:
			Gesture.SPIKE:
				# Arqueado, com o ombro da mão que bate atrás; e o corpo inteiro fecha.
				_trunk(target, lerpf(-0.3 if _since < 0.0 else -0.05, 0.6, after), -0.6 if _since < 0.0 else lerpf(0.1, 0.55, after))
				_legs_air(target, a, after)
			Gesture.BLOCK:
				_trunk(target, lerpf(0.05, 0.3, after))
				_leg(target, "l", 0.1, -0.15)
				_leg(target, "r", 0.05, -0.25)
			_:
				_trunk(target, 0.16)
				_legs_air(target, a, 0.0)
		return Vector3.ZERO
	var speed := going.length()
	if _reacting(speed):
		return _body_react(target, going)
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
			return _legs_ground(0.0, going, 0.16)
	crouch = lerpf(crouch, -0.08, after)
	# A queda dobra os joelhos e joga o tronco à frente, por cima de qualquer gesto.
	var soft := _cushion()
	crouch = maxf(crouch, 0.2 * soft)
	# O peito gira contra as pernas.
	var twist := -0.22 * _foot_path(_phase).x * _effort(speed) if _gesture == Gesture.NONE else 0.0
	_trunk(target, 0.14 + 0.8 * maxf(crouch, 0.0) * (0.4 if _gesture == Gesture.SET else 1.0), twist, tip)
	return _legs_ground(crouch, going)


## Reagindo ao ponto, e já parado.
func _reacting(speed: float) -> bool:
	return mood != 0 and speed < 1.0


## Tronco e pernas da reação; devolve o deslocamento do quadril.
func _body_react(target: Dictionary, going: Vector3) -> Vector3:
	if mood < 0:
		match act:
			Lament.HEAD:
				_trunk(target, -0.12)
				return _legs_ground(-0.04, going)
			Lament.KNEES:
				_trunk(target, 0.85)
				return _legs_ground(0.1, going)
		_trunk(target, 0.32)
		return _legs_ground(0.0, going)
	match act:
		Cheer.PUMP:
			var pull := _pull()
			_trunk(target, 0.05 + 0.3 * pull, -0.35 * pull)
			return _legs_ground(0.16 * pull, going, 0.16)
		Cheer.DANCE:
			var sway := sin(_time * 7.0)
			_trunk(target, 0.05, 0.25 * sway, Vector3(0.22 * sway, 0.0, 0.0))
			return _legs_ground(0.06 * absf(sway), going) + Vector3(0.09 * sway, 0.0, 0.0)
	# Pulinhos no lugar; girando, mais baixos.
	var hop := absf(sin(_time * 7.0 + position.z))
	_trunk(target, 0.05 if act == Cheer.SPIN else 0.16)
	_leg(target, "l", 0.5 * (1.0 - hop), -0.5 * (1.0 - hop))
	_leg(target, "r", 0.5 * (1.0 - hop), -0.5 * (1.0 - hop))
	return Vector3(0.0, (0.14 if act == Cheer.SPIN else 0.32) * hop - 0.06, 0.0)


## O punho que desce de uma vez e sobe devagar, de 0 (no alto) a 1.
func _pull() -> float:
	var at := fposmod(_time * 1.5, 1.0)
	return smoothstep(0.0, 0.18, at) * (1.0 - smoothstep(0.55, 1.0, at))


## O tronco inclinado `lean` para a frente, com o ombro direito `twist` à frente (rad), e
## pendendo `tip` para onde ele aponta.
func _trunk(target: Dictionary, lean: float, twist := 0.0, tip := Vector3.ZERO) -> void:
	lean += 0.015 * sin(_time * 2.4)
	target["hips"] = Quaternion.IDENTITY
	var pend := Quaternion.IDENTITY if tip.length() < 0.001 else Quaternion(Vector3.UP.cross(tip).normalized(), tip.length())
	target["spine"] = pend * Quaternion(Vector3.UP, twist * 0.4) * Quaternion(Vector3.RIGHT, -lean)
	target["chest"] = pend * Quaternion(Vector3.UP, twist) * Quaternion(Vector3.RIGHT, -lean)


## A cabeça: segue a bola em jogo, até onde o pescoço vai. `ball` no espaço do esqueleto.
func _look(target: Dictionary, ball: Vector3, lying: bool) -> void:
	if lying:
		return
	if not _playing:
		# Quem perdeu o ponto fica de cabeça baixa.
		var up := 0.12
		var turn := 0.0
		if mood < 0:
			up = 0.4 if act == Lament.HEAD else -0.75
			# "Não": a cabeça vai de um lado ao outro.
			turn = 0.0 if act == Lament.SLUMP else 0.3 * sin(_time * 5.0)
		target["neck"] = Quaternion(Vector3.RIGHT, up * 0.6)
		target["head"] = Quaternion(Vector3.UP, turn) * Quaternion(Vector3.RIGHT, up)
		return
	var to := ball - avatar.joint("head", _turns, _shift)
	var yaw := clampf(atan2(-to.x, -to.z), -1.1, 1.1)
	var pitch := clampf(atan2(to.y, Vector2(to.x, to.z).length()), -0.6, 0.8)
	target["neck"] = Quaternion(Vector3.UP, yaw * 0.5) * Quaternion(Vector3.RIGHT, pitch * 0.4)
	target["head"] = Quaternion(Vector3.UP, yaw) * Quaternion(Vector3.RIGHT, pitch)


# --- os braços -------------------------------------------------------------------

func _arms(target: Dictionary, into: Transform3D, ball: Vector3, a: VolleySim.Athlete, going: Vector3, lying: bool) -> void:
	var goal := into * _goal
	var after := smoothstep(CONTACT, 0.2, _since)
	if lying:
		if _rising(a) > 0.0:
			# As mãos no chão, embaixo dos ombros, empurram o corpo.
			for side: float in [-1.0, 1.0]:
				var floor_at := into.affine_inverse() * avatar.joint("upper_arm_l" if side < 0.0 else "upper_arm_r", _turns, _shift)
				floor_at.y = position.y + 0.08
				_hand_to(target, side, into * floor_at, Vector3(side, 0.3, 0.5), 0.9)
			return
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
			_arms_free(target, a, going)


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
func _arms_free(target: Dictionary, a: VolleySim.Athlete, going: Vector3) -> void:
	var speed := going.length()
	if a.airborne():
		_arm(target, "l", Vector3(-0.75, -0.4, -0.2), Vector3(-0.4, -0.3, -0.8))
		_arm(target, "r", Vector3(0.75, -0.4, -0.2), Vector3(0.4, -0.3, -0.8))
	elif _reacting(speed):
		for side: float in [-1.0, 1.0]:
			_arm_react(target, side)
	else:
		# À espera, as mãos soltas à frente da cintura; correndo de frente, cada braço vai com
		# a perna do outro lado. Na queda e na freada, eles abrem para equilibrar.
		var run := _effort(speed) * lerpf(0.35, 1.0, clampf(-going.z / maxf(speed, 0.1), 0.0, 1.0))
		var open := 0.5 * _cushion()
		var sway := 0.06 * sin(_time * 2.4)
		for side: float in [-1.0, 1.0]:
			var back := _foot_path(_phase + (0.0 if side < 0.0 else 0.5)).x
			var upper := Vector3((0.36 + open) * side, -0.9, -0.12 + sway).lerp(Vector3((0.28 + open) * side, -0.75, 1.0 * back), run)
			var fore := Vector3((-0.12 + open) * side, -0.3 + sway, -0.9).lerp(Vector3(-0.15 * side, 0.15 - 0.75 * back, -0.75), run)
			_arm(target, "l" if side < 0.0 else "r", upper, fore)


## O braço `side` (-1 é o esquerdo) na reação ao ponto.
func _arm_react(target: Dictionary, side: float) -> void:
	var name := "l" if side < 0.0 else "r"
	if mood < 0:
		match act:
			Lament.HEAD:
				_hand_to(target, side, avatar.joint("head", _turns, _shift) + Vector3(0.13 * side, 0.17, -0.02), Vector3(side, 0.5, -0.3))
			Lament.KNEES:
				_hand_to(target, side, avatar.joint("shin_" + name, _turns, _shift) + Vector3(0.02 * side, 0.08, -0.07), Vector3(side, 0.0, 0.3))
			_:
				_arm(target, name, Vector3(0.15 * side, -1.0, -0.25), Vector3(0.05 * side, -1.0, -0.3))
		return
	match act:
		Cheer.PUMP:
			if side < 0.0:
				_arm(target, name, Vector3(-0.5, -0.8, 0.2), Vector3(0.1, 0.0, -1.0))
				return
			var pull := _pull()
			_arm(target, name, Vector3(0.35, 0.9, -0.3).lerp(Vector3(0.45, -0.8, 0.35), pull), Vector3(0.0, 1.0, -0.2).lerp(Vector3(0.0, 0.6, -0.9), pull))
		Cheer.SPIN:
			_arm(target, name, Vector3(side, 0.25, 0.0), Vector3(side, 0.45, 0.0))
		Cheer.DANCE:
			var raised := 0.5 + 0.5 * side * sin(_time * 7.0)
			_arm(target, name, Vector3(0.6 * side, -0.6, -0.2).lerp(Vector3(0.45 * side, 0.9, -0.1), raised), Vector3(0.1 * side, 0.2, -0.9).lerp(Vector3(0.1 * side, 1.0, -0.1), raised))
		_:
			var wave := 0.25 * sin(_time * 14.0)
			_arm(target, name, Vector3(0.5 * side, 0.9, -0.1), Vector3(0.2 * side + wave, 1.0, -0.1))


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
	_toes[side] = shin * 0.6


## Quanto da passada já se vê a esta rapidez, de 0 (parado) a 1.
static func _effort(speed: float) -> float:
	return smoothstep(0.3, 2.2, speed)


## Quantos metros a passada anda, para onde o avatar está indo.
static func _stride(going: Vector3) -> float:
	return lerpf(STRIDE, STRIDE_BACK, clampf(going.z / maxf(going.length(), 0.1), 0.0, 1.0))


## Um pé na altura `turn` da passada (1 é ela inteira): `x`, de 1 (à frente) a -1 (atrás), e
## `y`, o quanto está levantado. No chão ele recua sempre igual; no ar, volta para a frente.
static func _foot_path(turn: float) -> Vector2:
	var at := fposmod(turn, 1.0)
	if at < GROUNDED:
		return Vector2(1.0 - 2.0 * at / GROUNDED, 0.0)
	var swing := (at - GROUNDED) / (1.0 - GROUNDED)
	return Vector2(-1.0 + 2.0 * smoothstep(0.0, 1.0, swing), sin(PI * swing))


## No ar: estica as pernas ao subir, encolhe no alto e procura o chão na descida. `after`, de
## 0 a 1, fecha o corpo depois da cortada.
func _legs_air(target: Dictionary, a: VolleySim.Athlete, after: float) -> void:
	var climb := clampf(a.vel.y / VolleySim.JUMP_SPEED, -1.0, 1.0)
	var tuck := 1.0 - climb * climb
	var fall := smoothstep(0.3, 1.0, -climb)
	var left := Vector2(-0.1, -0.2).lerp(Vector2(0.1, -1.1), tuck).lerp(Vector2(0.6, 0.1), after)
	var right := Vector2(-0.15, -0.35).lerp(Vector2(-0.25, -1.5), tuck).lerp(Vector2(0.3, -0.2), after)
	left = left.lerp(Vector2(0.3, -0.1), fall)
	right = right.lerp(Vector2(0.15, -0.3), fall)
	_leg(target, "l", left.x, left.y)
	_leg(target, "r", right.x, right.y)


## No chão, parado ou correndo: diz para onde vão os tornozelos e devolve o deslocamento do
## quadril. `crouch` o abaixa mais (negativo, estica as pernas) e `split` põe o pé esquerdo
## à frente.
func _legs_ground(crouch: float, going: Vector3, split := 0.0) -> Vector3:
	var speed := going.length()
	var effort := _effort(speed)
	var way := going / maxf(speed, 0.1)
	var ahead := clampf(-way.z, 0.0, 1.0)
	var reach := _stride(going) * GROUNDED / 2.0 / SIZE
	for side: String in ["l", "r"]:
		var out := -1.0 if side == "l" else 1.0
		var path := _foot_path(_phase + (0.0 if side == "l" else 0.5))
		var rest := avatar._bone_rest_origin("foot_" + side)
		var still := rest + Vector3(0.09 * out, 0.0, split * out)
		var moving := rest + Vector3(lerpf(0.06, 0.0, ahead) * out, 0.0, 0.0) + way * path.x * reach
		moving.y += path.y * lerpf(0.1, 0.25, ahead)
		_feet_to[side] = still.lerp(moving, effort)
		_toes[side] = -0.8 * path.y * ahead * effort
	# O quadril desce quando um pé apoia e sobe na troca; parado, o peso vai de um pé ao outro.
	var bob := -0.03 * cos(4.0 * PI * (_phase - GROUNDED / 2.0)) * effort
	var idle := 1.0 - effort
	var low := 0.1 if _playing else 0.05
	return Vector3(0.022 * sin(_time * 1.6) * idle, -low - crouch + bob + 0.01 * sin(_time * 4.2) * idle, 0.05 * idle + 0.4 * maxf(crouch, 0.0))


## Leva os pés para onde a passada pede, com o quadril onde ele ficou. As pernas saem do
## lugar dos pés, e não o contrário: assim eles nunca entram no chão, que está `up` abaixo
## da origem do esqueleto. Quem ainda se endireita do mergulho pisa reto do mesmo jeito.
func _plant(up: float, lying: bool, delta: float) -> void:
	var upright := Quaternion(Vector3.RIGHT, -_tilt.rotation.x)
	for side: String in ["l", "r"]:
		var floor_y := avatar._bone_rest_origin("foot_" + side).y - up
		var now := upright.inverse() * avatar.joint("foot_" + side, _turns, _shift)
		var ankle := now
		if not _feet_to.is_empty():
			ankle = (_feet.get(side, _feet_to[side]) as Vector3).lerp(_feet_to[side], 1.0 - exp(-delta * 45.0))
		if not lying:
			ankle.y = maxf(ankle.y, floor_y)
		_feet[side] = ankle
		_pitch[side] = lerpf(_pitch[side], _toes[side], 1.0 - exp(-delta * 30.0))
		if not lying:
			# O bico só desce o que o pé já subiu.
			_pitch[side] = clampf(_pitch[side], -asin(clampf((ankle.y - floor_y) / 0.15, 0.0, 1.0)), 0.0)
		if ankle != now:
			var leg := avatar.leg_to(side, _shift, upright * ankle)
			_turns["thigh_" + side] = leg[0]
			_turns["shin_" + side] = leg[1]
		_turns["foot_" + side] = Quaternion(Vector3.RIGHT, _pitch[side]) if lying else upright * Quaternion(Vector3.RIGHT, _pitch[side])


## O mergulho: voa arqueado, com as pernas para o alto; desliza de peito; e se levanta
## recolhendo os joelhos. Devolve o deslocamento do quadril.
func _stretch(target: Dictionary, a: VolleySim.Athlete) -> Vector3:
	var rise := _rising(a)
	var flying := 1.0 if a.dive > 0.0 else 0.0
	target["hips"] = Quaternion.IDENTITY
	target["spine"] = Quaternion(Vector3.RIGHT, lerpf(0.12, -0.2, rise))
	target["chest"] = Quaternion(Vector3.RIGHT, lerpf(0.3, -0.3, rise))
	target["neck"] = Quaternion(Vector3.RIGHT, lerpf(0.5, 0.0, rise))
	target["head"] = Quaternion(Vector3.RIGHT, lerpf(0.9, 0.2, rise))
	var left := Vector2(-0.05, -0.35).lerp(Vector2(-0.15, -0.7), flying).lerp(Vector2(1.2, -0.5), rise)
	var right := Vector2(-0.15, -0.7).lerp(Vector2(-0.35, -1.2), flying).lerp(Vector2(1.0, -0.7), rise)
	_leg(target, "l", left.x, left.y)
	_leg(target, "r", right.x, right.y)
	return Vector3(0.0, -0.26, 0.05) * rise
