class_name KartPhysics
extends RefCounted

## A conta do kart, sem nó: acelerar, frear, dar ré, esterçar, derrapar e o turbo.
##
## Um passo por tick fixo ([constant DT]), só com aritmética sobre o estado e as
## entradas do tick. O mesmo estado com as mesmas entradas dá o mesmo resultado,
## bit a bit; é o que a corrida online vai precisar (servidor que manda e
## predição no aparelho), como a física da sinuca.
##
## O nó (`Kart`) só aplica o resultado: anda com [method velocity] por
## `move_and_slide`, que trata o chão, a rampa e a mureta, e devolve a batida por
## [method bump].
##
## Eixos da Godot: y para cima e a frente do kart em -z. `yaw` cresce virando
## para a esquerda (anti-horário visto de cima), e `steer` 1 é virar para a esquerda.
##
## O drift: segurar o botão numa curva, com velocidade, prende o kart nessa
## curva. O volante só a abre ou a fecha. Quanto mais tempo derrapando, mais
## carga ([method charge_level]: 1 e 2); soltar o botão dispara o turbo da carga.
## Enquanto derrapa, a traseira escorrega para fora ([member slip]): o kart
## aponta para dentro da curva e anda um pouco para fora dela.

const DT := 1.0 / 60.0

## Velocidades em m/s; o kart tem 1,6 m e o piloto 1,1 m sentado.
const MAX_SPEED := 16.0
const BOOST_SPEED := 22.0
const REVERSE_SPEED := 5.0
## Aceleração com o pedal no fundo; ela cai perto da velocidade máxima.
const ACCEL := 13.0
const BRAKE := 26.0
## O kart solto perde velocidade devagar.
const COAST := 4.0
## Turbo: empurra acima do máximo e, depois, o excesso cai com `OVERSPEED_DECAY`.
const BOOST_ACCEL := 30.0
const OVERSPEED_DECAY := 6.0

## Giro do volante, em rad/s, na velocidade em que ele é mais forte.
const TURN_RATE := 2.3
## Abaixo disto (m/s) o kart quase não esterça; parado não gira.
const TURN_RAMP := 4.0
## No máximo, o giro cai esta fração (curva mais aberta em alta).
const TURN_HIGH_SPEED_LOSS := 0.3

## O drift: só começa com o volante virado além de `DRIFT_MIN_STEER` e acima de
## `DRIFT_MIN_SPEED`. Giro base para o lado do drift e quanto o volante muda.
const DRIFT_MIN_STEER := 0.3
const DRIFT_MIN_SPEED := 7.0
const DRIFT_TURN := 1.5
const DRIFT_TURN_RANGE := 0.9
## A traseira escorrega até `DRIFT_SLIP` rad, e chega lá com `SLIP_RATE` por s.
const DRIFT_SLIP := 0.32
const SLIP_RATE := 3.0
## A carga do turbo, em segundos de drift: nível 1 e nível 2. Virar para
## dentro do drift carrega mais rápido.
const CHARGE_1 := 0.9
const CHARGE_2 := 1.8
const CHARGE_INTO := 0.5
## Quanto dura o turbo de cada nível (s).
const BOOST_TIME := [0.0, 0.6, 1.1]
## Cair abaixo disto (m/s) no meio do drift o desfaz sem turbo.
const DRIFT_STALL := 4.0

## Os itens (`KartItems`): quem é derrubado roda sem comando por `SPIN_TIME` s, freando;
## a Carta +4 e a rainha mudam a velocidade máxima. Rodar custa perto de 1 s; a
## carta, pouco mais de meio.
const SPIN_TIME := 0.9
const SPIN_BRAKE := 16.0
const SLOW_SCALE := 0.7
const QUEEN_SCALE := 1.25

## O salto e o bumper, só na pista que os tem (`KartHazards`). No ar o motor não empurra e o
## volante vira `AIR_TURN` rad/s; o kart cai com `FALL` m/s² e sai da rampa a no máximo
## `LEAP_MAX` m/s para cima, para o maior salto ainda pousar na reta.
const AIR_TURN := 0.4
const FALL := 16.0
const LEAP_MAX := 8.0
## O bumper empurra a `SHOVE` m/s, que somem com `SHOVE_FADE` por s, e de frente come esta
## fração da velocidade.
const SHOVE := 10.0
const SHOVE_FADE := 20.0
const BOUNCE_LOSS := 0.7

## O rumo do kart (rad), a velocidade ao longo dele (m/s; negativa é ré) e o
## quanto o movimento sai do rumo no drift (rad).
var yaw := 0.0
var speed := 0.0
var slip := 0.0
## -1, 0 ou 1: o lado do drift (1 para a esquerda), e há quanto tempo dura.
var drift_dir := 0
var drift_time := 0.0
## O turbo que falta (s).
var boost_time := 0.0
## O que falta (s) de rodar, da Carta +4 e da rainha. Sem itens ficam sempre em zero.
var spin_time := 0.0
var slow_time := 0.0
var queen_time := 0.0
## No ar, depois de uma rampa; e o empurrão de um bumper, em m/s no chão.
var airborne := false
var shove := Vector3.ZERO
## A velocidade máxima e a do turbo multiplicadas por isto: o nível do bot e a
## ajuda a quem está atrás (`KartRace.assist`). Quem corre manda a cada tick.
var top_scale := 1.0
## As peças do kart. Não mudam durante a corrida.
var tune: KartTune


func _init(parts := KartTune.new()) -> void:
	tune = parts


## Um tick. `steer` de -1 (direita) a 1 (esquerda).
func step(steer: float, gas: bool, brake: bool, drift: bool) -> void:
	steer = clampf(steer, -1.0, 1.0)
	slow_time = maxf(0.0, slow_time - DT)
	queen_time = maxf(0.0, queen_time - DT)
	shove = shove.move_toward(Vector3.ZERO, SHOVE_FADE * DT)
	if spin_time > 0.0:
		spin_time = maxf(0.0, spin_time - DT)
		speed = move_toward(speed, 0.0, SPIN_BRAKE * DT)
		slip = move_toward(slip, 0.0, SLIP_RATE * DT)
		return
	if airborne:
		boost_time = maxf(0.0, boost_time - DT)
		yaw += AIR_TURN * steer * DT
		return
	_throttle(gas, brake)
	_drift(steer, drift)
	_turn(steer)
	var target := DRIFT_SLIP * drift_dir
	slip = move_toward(slip, target, SLIP_RATE * DT)


func _throttle(gas: bool, brake: bool) -> void:
	var scale := tune.top * top_scale * pace()
	var top := (BOOST_SPEED if boost_time > 0.0 else MAX_SPEED) * scale
	if boost_time > 0.0:
		boost_time = maxf(0.0, boost_time - DT)
		speed = minf(top, speed + BOOST_ACCEL * DT)
	elif speed > MAX_SPEED * scale:
		speed = maxf(MAX_SPEED * scale, speed - OVERSPEED_DECAY * DT)
	if brake and not gas:
		# Freia até parar e, parado, dá ré.
		speed = maxf(-REVERSE_SPEED, speed - (BRAKE if speed > 0.0 else ACCEL * 0.5) * DT)
	elif gas:
		if speed < 0.0:
			speed = minf(0.0, speed + BRAKE * DT)
		elif speed < top:
			# A força cai perto do máximo: arranca forte e chega devagar.
			speed = minf(top, speed + ACCEL * tune.accel * (1.0 - 0.7 * speed / top) * DT)
	else:
		speed = move_toward(speed, 0.0, COAST * DT)


func _drift(steer: float, held: bool) -> void:
	if drift_dir == 0:
		if held and absf(steer) > DRIFT_MIN_STEER and speed > DRIFT_MIN_SPEED:
			drift_dir = 1 if steer > 0.0 else -1
			drift_time = 0.0
		return
	if not held or speed < DRIFT_STALL:
		var level := charge_level() if speed >= DRIFT_STALL else 0
		drift_dir = 0
		drift_time = 0.0
		if level > 0:
			boost_time = maxf(boost_time, BOOST_TIME[level] * tune.boost)
		return
	drift_time += DT * tune.charge * (1.0 + CHARGE_INTO * maxf(0.0, steer * drift_dir))


func _turn(steer: float) -> void:
	var grip := clampf(absf(speed) / TURN_RAMP, 0.0, 1.0)
	grip *= 1.0 - TURN_HIGH_SPEED_LOSS * clampf(absf(speed) / MAX_SPEED, 0.0, 1.0)
	var rate := TURN_RATE * tune.turn * steer
	if drift_dir != 0:
		# Preso na curva: o volante para dentro fecha, para fora abre.
		rate = drift_dir * (DRIFT_TURN + DRIFT_TURN_RANGE * steer * drift_dir)
	# De ré, o volante inverte, como num carro.
	yaw += rate * grip * signf(speed) * DT


## 0 sem carga, 1 e 2 os níveis do turbo que soltar o drift agora dispara.
func charge_level() -> int:
	if drift_dir == 0:
		return 0
	if drift_time >= CHARGE_2:
		return 2
	return 1 if drift_time >= CHARGE_1 else 0


## Para onde o kart aponta (y 0).
func forward() -> Vector3:
	return Vector3(-sin(yaw), 0.0, -cos(yaw))


## A velocidade no chão: ao longo do rumo, menos o escorregão do drift, e o empurrão do
## bumper.
func velocity() -> Vector3:
	var travel := yaw - slip
	return Vector3(-sin(travel), 0.0, -cos(travel)) * speed + shove


## A velocidade para cima (m/s) de quem deixa a `speed` uma rampa que sobe `slope` por metro.
static func leap(slope: float, speed: float) -> float:
	return clampf(slope * speed, 0.0, LEAP_MAX)


## Um bumper: joga o kart para `away` (no chão, comprimento 1), sem rodar.
func bounce(away: Vector3) -> void:
	speed *= 1.0 - BOUNCE_LOSS * maxf(0.0, -forward().dot(away))
	shove = away * SHOVE
	drift_dir = 0
	drift_time = 0.0


## A batida na mureta, com a normal dela no chão: de frente para, de raspão
## só perde um pouco. Batida desfaz o drift, sem turbo.
func bump(normal: Vector3) -> void:
	var head_on := absf(forward().dot(Vector3(normal.x, 0.0, normal.z).normalized()))
	speed *= 1.0 - minf(1.0, 0.75 * tune.crash) * head_on
	if head_on > 0.5:
		drift_dir = 0
		drift_time = 0.0
		boost_time = 0.0


## O quanto os itens mudam a velocidade máxima agora.
func pace() -> float:
	if slow_time > 0.0:
		return SLOW_SCALE
	return QUEEN_SCALE if queen_time > 0.0 else 1.0


## Um golpe: o kart roda e perde o drift e o turbo.
func knock() -> void:
	spin_time = SPIN_TIME
	drift_dir = 0
	drift_time = 0.0
	boost_time = 0.0


## O estado inteiro, para comparar e para mandar pela rede depois.
func snapshot() -> Array:
	return [yaw, speed, slip, drift_dir, drift_time, boost_time, top_scale, spin_time, slow_time, queen_time, airborne, shove]
