class_name VolleySim
extends RefCounted

## O vôlei de praia, sem nó: a quadra, a bola, os jogadores e os golpes (plano
## "Cascapp vôlei de praia arcade").
##
## Um passo por tick fixo ([constant DT]), só com aritmética sobre o estado e as
## entradas do tick, como o `KartPhysics`: a prova e os bots rodam sem cena, e o
## mesmo estado com as mesmas entradas dá o mesmo resultado.
##
## Eixos: `x` ao longo da quadra, com a rede em 0 e o time 0 em `x < 0`; `z` de
## lado a lado, com +z para a câmera; `y` para cima. Metros; o avatar, aumentado pela tela, tem 1,95 m.
##
## A bola não recebe força: cada golpe escolhe **onde ela cai** e a altura do
## arco (ou a velocidade, na cortada), e a conta dá a velocidade inicial. Sem
## arrasto, ela segue uma parábola exata, e o lugar da queda ([method landing])
## é conhecido no instante do golpe: é ele que a tela mostra na areia.
##
## Um botão bate, e o golpe sai do contexto: no ar é cortada; no chão, conforme
## os toques do time, passe, levantamento ou bola para o outro lado; com a bola
## caindo longe, mergulho. O direcional na hora do contato mira.

enum Kind { NONE, PASS, SET, OVER, SPIKE }

const DT := 1.0 / 60.0

## Meia quadra: do meio à linha de fundo, e do meio à lateral.
const HALF_X := 6.0
const HALF_Z := 3.0
const NET_H := 2.0
## Quanto o jogador pode sair da quadra pelo fundo e pela lateral.
const APRON_X := 1.0
const APRON_Z := 0.9
## O jogador não encosta na rede.
const NET_GAP := 0.4

const BALL_R := 0.2
const BALL_GRAVITY := 14.0

const RUN_SPEED := 6.5
const RUN_ACCEL := 70.0
## No ar o direcional só corrige.
const AIR_ACCEL := 14.0
const GRAVITY := 22.0
const JUMP_SPEED := 8.0

## Até onde se alcança a bola: na horizontal, e a faixa de altura, contada do pé.
const REACH := 1.1
const REACH_LOW := 0.1
const REACH_HIGH := 2.0
const AIR_REACH := 1.2
const AIR_LOW := 0.8
const AIR_HIGH := 2.3
const DIVE_REACH := 1.0
const DIVE_HIGH := 1.3
## Quanto o aperto espera pela bola (s): perdoa apertar um pouco antes.
const BUFFER := 0.12
## Quem tocou não toca de novo antes disto (s): o golpe não sai duas vezes.
const RETOUCH := 0.25

## O mergulho: só com a bola a menos de `DIVE_TIME` s da areia e até `DIVE_MAX` m.
const DIVE_TIME := 0.6
const DIVE_MAX := 4.4
const DIVE_SPEED := 9.5
const DIVE_AIR := 0.36
const DIVE_DOWN := 0.45

## Alturas dos arcos e a velocidade da cortada (do contato mais baixo ao mais alto).
const PASS_PEAK := 4.3
const OVER_PEAK := 3.6
const SPIKE_SLOW := 13.0
const SPIKE_FAST := 19.0
## A folga da bola sobre a fita.
const NET_CLEAR := 0.1


class Athlete extends RefCounted:
	var team := 0
	var pos := Vector3.ZERO
	var vel := Vector3.ZERO
	## Entradas do tick: o direcional (x da quadra, y é o z) e os dois apertos.
	var stick := Vector2.ZERO
	var hit := false
	var jump := false
	## Quanto o aperto de bater ainda espera pela bola.
	var buffer := 0.0
	## O mergulho que falta (voando) e o tempo que falta no chão.
	var dive := 0.0
	var down := 0.0
	## O último golpe (acertado ou no vazio) e há quanto tempo: é o que a tela anima.
	var swing := Kind.NONE
	var swing_time := 99.0

	## -1 no time 0, 1 no time 1: o lado da quadra.
	func side() -> float:
		return -1.0 if team == 0 else 1.0

	func airborne() -> bool:
		return pos.y > 0.0

	func snapshot() -> Array:
		return [pos, vel, buffer, dive, down, swing, swing_time]


var athletes: Array[Athlete] = []
var ball := Vector3(0.0, BALL_R, 0.0)
var ball_vel := Vector3.ZERO
## A bola está em jogo: do lançamento até tocar a areia.
var live := false
## Quem tocou por último (índice, -1 ninguém), há quanto tempo, e os toques do
## time que está com a bola.
var last := -1
var since_touch := 99.0
var touches := 0
## O que aconteceu neste tick, para a tela e as provas:
## `{"type": "hit", "who", "kind", "dive"}` ou `{"type": "land", "at"}`.
var events: Array[Dictionary] = []


func add(team: int, at: Vector2) -> Athlete:
	var athlete := Athlete.new()
	athlete.team = team
	athlete.pos = Vector3(at.x, 0.0, at.y)
	athletes.append(athlete)
	return athlete


func step() -> void:
	events.clear()
	since_touch += DT
	for athlete in athletes:
		_move(athlete)
	_fly()
	for i in athletes.size():
		_strike(i)


# --- a bola --------------------------------------------------------------------

## Põe a bola em jogo de `from`, caindo em `target` com o alto do arco em `peak`.
func throw_ball(from: Vector3, target: Vector2, peak: float) -> void:
	_send(from, arc(from, target, peak))


## O mesmo, de cima para baixo, como uma cortada.
func throw_spike(from: Vector3, target: Vector2, speed: float) -> void:
	_send(from, drive(from, target, speed))


func _send(from: Vector3, velocity: Vector3) -> void:
	ball = from
	ball_vel = velocity
	live = true
	last = -1
	touches = 0
	since_touch = 99.0


func _fly() -> void:
	var was := signf(ball.x)
	ball += ball_vel * DT - Vector3(0.0, 0.5 * BALL_GRAVITY * DT * DT, 0.0)
	ball_vel.y -= BALL_GRAVITY * DT
	if signf(ball.x) != was:
		touches = 0
	if ball.y > BALL_R:
		return
	ball.y = BALL_R
	if live:
		live = false
		events.append({"type": "land", "at": Vector2(ball.x, ball.z)})
	# Morta, ela quica pouco na areia e para.
	ball_vel = Vector3(ball_vel.x * 0.4, -ball_vel.y * 0.3, ball_vel.z * 0.4)
	if ball_vel.length() < 0.6:
		ball_vel = Vector3.ZERO


## Quanto falta para a bola tocar a areia (s).
func time_to_land() -> float:
	return fall_time(ball.y, ball_vel.y)


## Onde ela vai cair (x, z).
func landing() -> Vector2:
	var t := time_to_land()
	return Vector2(ball.x + ball_vel.x * t, ball.z + ball_vel.z * t)


## O tempo de `y`, subindo a `vy`, até o centro da bola ficar a um raio da areia.
static func fall_time(y: float, vy: float) -> float:
	return (vy + sqrt(vy * vy + 2.0 * BALL_GRAVITY * maxf(0.0, y - BALL_R))) / BALL_GRAVITY


static func inside(at: Vector2) -> bool:
	return absf(at.x) <= HALF_X + BALL_R and absf(at.y) <= HALF_Z + BALL_R


## A velocidade para ir de `from` a `target` com o alto do arco em `peak`. Se for
## passar para o outro lado sem folga na fita, o arco sobe até ter.
static func arc(from: Vector3, target: Vector2, peak: float) -> Vector3:
	peak = maxf(peak, from.y + 0.2)
	var velocity := Vector3.ZERO
	for i in 40:
		var vy := sqrt(2.0 * BALL_GRAVITY * (peak - from.y))
		var t := fall_time(from.y, vy)
		velocity = Vector3((target.x - from.x) / t, vy, (target.y - from.z) / t)
		if clears_net(from, velocity):
			break
		peak += 0.25
	return velocity


## A velocidade da cortada de `from` a `target`: reta e a `speed`. Perto demais da
## fita, ela perde velocidade até o arco passar.
static func drive(from: Vector3, target: Vector2, speed: float) -> Vector3:
	var flat := Vector2(target.x - from.x, target.y - from.z)
	var velocity := Vector3.ZERO
	for i in 60:
		var t := maxf(flat.length() / speed, 0.05)
		var vy := (BALL_R - from.y) / t + 0.5 * BALL_GRAVITY * t
		velocity = Vector3(flat.x / t, vy, flat.y / t)
		if clears_net(from, velocity):
			break
		speed *= 0.94
	return velocity


## A altura com que a bola cruza a rede tem folga (ou ela não cruza).
static func clears_net(from: Vector3, velocity: Vector3) -> bool:
	if is_zero_approx(velocity.x):
		return true
	var t := -from.x / velocity.x
	if t <= 0.0 or t >= fall_time(from.y, velocity.y):
		return true
	return from.y + velocity.y * t - 0.5 * BALL_GRAVITY * t * t >= NET_H + BALL_R + NET_CLEAR


# --- os jogadores ----------------------------------------------------------------

func _move(a: Athlete) -> void:
	a.swing_time += DT
	a.buffer = maxf(0.0, a.buffer - DT)
	if a.hit:
		_press(a)
	if a.down > 0.0:
		a.down -= DT
		a.vel = a.vel.move_toward(Vector3.ZERO, 40.0 * DT)
	elif a.dive > 0.0:
		a.dive -= DT
		if a.dive <= 0.0:
			a.down = DIVE_DOWN
	else:
		var stick := a.stick.limit_length(1.0)
		var wanted := Vector3(stick.x, 0.0, stick.y) * RUN_SPEED
		var flat := Vector3(a.vel.x, 0.0, a.vel.z)
		if a.airborne():
			if stick != Vector2.ZERO:
				flat = flat.move_toward(wanted, AIR_ACCEL * DT)
		else:
			flat = flat.move_toward(wanted, RUN_ACCEL * DT)
		a.vel.x = flat.x
		a.vel.z = flat.z
		if a.jump and not a.airborne():
			a.vel.y = JUMP_SPEED
	a.hit = false
	a.jump = false
	a.pos += a.vel * DT
	if a.pos.y > 0.0:
		a.vel.y -= GRAVITY * DT
	else:
		a.pos.y = 0.0
		a.vel.y = 0.0
	var side := a.side()
	a.pos.x = side * clampf(a.pos.x * side, NET_GAP, HALF_X + APRON_X)
	a.pos.z = clampf(a.pos.z, -HALF_Z - APRON_Z, HALF_Z + APRON_Z)


## O aperto de bater: arma a espera curta pela bola, ou se joga nela.
func _press(a: Athlete) -> void:
	if a.dive > 0.0 or a.down > 0.0:
		return
	a.buffer = BUFFER
	a.swing = Kind.SPIKE if a.airborne() else _ground_kind()
	a.swing_time = 0.0
	if a.airborne() or not live or time_to_land() > DIVE_TIME:
		return
	var to := landing() - Vector2(a.pos.x, a.pos.z)
	if landing().x * a.side() < 0.0 or to.length() <= REACH or to.length() > DIVE_MAX:
		return
	# Só o quanto precisa: chega ao lugar da queda, e não passa dele.
	var speed := minf(DIVE_SPEED, to.length() / DIVE_AIR)
	a.vel = Vector3(to.x, 0.0, to.y).normalized() * speed
	a.dive = DIVE_AIR


func _ground_kind() -> Kind:
	return [Kind.PASS, Kind.SET, Kind.OVER][mini(touches, 2)]


## Bate, se o aperto ainda vale e a bola está ao alcance.
func _strike(index: int) -> void:
	var a := athletes[index]
	if not live or (a.buffer <= 0.0 and a.dive <= 0.0):
		return
	if (last == index and since_touch < RETOUCH) or not reaches(a):
		return
	var diving := a.dive > 0.0
	var kind := Kind.SPIKE if a.airborne() else _ground_kind()
	var side := a.side()
	# `ahead` é o direcional para a rede (1) ou para o fundo (-1); `across`, o lado.
	var ahead := clampf(-side * a.stick.x, -1.0, 1.0)
	var across := clampf(a.stick.y, -1.0, 1.0)
	match kind:
		Kind.PASS:
			ball_vel = arc(ball, Vector2(side * (2.0 - ahead), across * 2.0), PASS_PEAK)
		Kind.SET:
			ball_vel = arc(ball, Vector2(side * (1.3 - 0.5 * ahead), across * 2.4), PASS_PEAK)
		Kind.OVER:
			ball_vel = arc(ball, _aim(side, ahead, across), OVER_PEAK)
		Kind.SPIKE:
			var height := inverse_lerp(NET_H, NET_H + 1.2, ball.y)
			ball_vel = drive(ball, _aim(side, ahead, across), lerpf(SPIKE_SLOW, SPIKE_FAST, clampf(height, 0.0, 1.0)))
	a.buffer = 0.0
	a.swing = kind
	a.swing_time = 0.0
	last = index
	since_touch = 0.0
	touches += 1
	events.append({"type": "hit", "who": index, "kind": kind, "dive": diving})


## A mira no outro lado: solto vai ao meio, e o direcional leva até perto das linhas.
static func _aim(side: float, ahead: float, across: float) -> Vector2:
	return Vector2(-side * (3.6 + 2.0 * ahead), across * 2.6)


## A bola está ao alcance de `a` agora.
func reaches(a: Athlete) -> bool:
	# A bola do outro lado não é dele.
	if ball.x * a.side() < -0.2:
		return false
	var flat := Vector2(ball.x - a.pos.x, ball.z - a.pos.z).length()
	var height := ball.y - a.pos.y
	if a.dive > 0.0:
		return flat <= DIVE_REACH and height <= DIVE_HIGH
	if a.airborne():
		return flat <= AIR_REACH and height >= AIR_LOW and height <= AIR_HIGH
	return flat <= REACH and height >= REACH_LOW and height <= REACH_HIGH


func snapshot() -> Array:
	var all := [ball, ball_vel, live, last, since_touch, touches]
	for athlete in athletes:
		all.append(athlete.snapshot())
	return all
