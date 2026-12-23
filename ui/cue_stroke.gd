class_name CueStroke
extends RefCounted

## O gesto do taco: puxa para baixo, empurra para cima, e a força é a velocidade
## do dedo no instante em que ele volta ao ponto de partida — o contato.
##
## Só depende de tempo e posição do dedo, nunca do quadro: a mesma tacada dá a
## mesma força num aparelho de 60 e num de 120 Hz (`tests/pool_scene_probe.gd`).
## Quem chama injeta o tempo, e é isso que deixa testar sem dedo.
##
## Medidas em 1/720 da altura da tela, a mesma régua do desenho da [PoolView], e
## tempo em milissegundos.

## Até onde o taco recua, e quanto precisa recuar para o empurrão valer.
const REACH := 210.0
const ARM := 22.0
## A velocidade que ainda não é tacada e a que já é força cheia, em 1/720 da
## altura por segundo. **É aqui que se calibra a mão**: [constant FULL_SPEED]
## menor deixa a tacada mais leve de dar, maior deixa mais firme.
const DEAD_SPEED := 220.0
const FULL_SPEED := 3600.0
const CURVE := 0.85
## Soltar no meio do empurrão também taca, se o dedo vinha rápido.
const FLICK_SPEED := 500.0
## Puxada curta limita a força: com o taco encostado na bola sobra isto dela, e o
## teto sobe até 1 na puxada inteira. Em 1.0 só a velocidade conta.
const SHORT_PULL := 0.25
## Quanto do passado entra na conta da velocidade.
const WINDOW := 70.0
const MAX_SAMPLES := 60

## O que [method move] e [method lift] respondem quando não é força (0 a 1).
const WAITING := -2.0
const GAVE_UP := -1.0

## Quanto o taco está recuado agora, e o máximo deste gesto.
var pull := 0.0
var deepest := 0.0

var _top := 0.0
var _start := 0.0
## (ms desde o começo, y). Relativo ao começo porque o relógio inteiro não cabe
## com precisão num [Vector2].
var _samples: Array[Vector2] = []


func _init(y: float, ms: float) -> void:
	_top = y
	_start = ms
	_samples.append(Vector2(0.0, y))


## O taco já recuou o bastante para o empurrão valer.
func armed() -> bool:
	return deepest >= ARM


## O dedo andou. Devolve a força se ele chegou ao contato, [constant GAVE_UP] se
## chegou devagar demais para ser tacada, e [constant WAITING] no resto.
func move(y: float, ms: float) -> float:
	var at := maxf(ms - _start, _samples[-1].x + 0.01)
	_samples.append(Vector2(at, y))
	if _samples.size() > MAX_SAMPLES:
		_samples.pop_front()
	# Antes de armar, o ponto de partida acompanha o dedo que sobe; e puxar além
	# do curso arrasta o ponto junto, para o empurrão responder na hora.
	if y < _top and not armed():
		_top = y
	pull = clampf(y - _top, 0.0, REACH)
	deepest = maxf(deepest, pull)
	_top = maxf(_top, y - REACH)
	if armed() and pull <= 2.0:
		var speed := _speed()
		return _power(speed) if speed > DEAD_SPEED else GAVE_UP
	return WAITING


## O dedo saiu da tela. Parado ou devagar é desistir.
func lift() -> float:
	var speed := _speed()
	return _power(speed) if armed() and pull > 2.0 and speed > FLICK_SPEED else GAVE_UP


func _power(speed: float) -> float:
	var power := pow(clampf((speed - DEAD_SPEED) / (FULL_SPEED - DEAD_SPEED), 0.0, 1.0), CURVE)
	return minf(power, lerpf(SHORT_PULL, 1.0, deepest / REACH))


## A velocidade da subida, por mínimos quadrados: um ponto torto do sensor não
## muda a força, como mudaria na conta de dois pontos.
func _speed() -> float:
	var rise: Array[Vector2] = []
	for sample in _samples:
		if _samples[-1].x - sample.x > WINDOW:
			continue
		# A subida começa no ponto mais baixo (o y maior).
		if not rise.is_empty() and sample.y >= rise[0].y:
			rise.clear()
		rise.append(sample)
	# O primeiro ainda é do dedo parado.
	if rise.size() > 2:
		rise.pop_front()
	if rise.size() < 2:
		return 0.0
	var middle := Vector2.ZERO
	for sample in rise:
		middle += sample / rise.size()
	var along := 0.0
	var spread := 0.0
	for sample in rise:
		along += (sample.x - middle.x) * (sample.y - middle.y)
		spread += (sample.x - middle.x) * (sample.x - middle.x)
	return maxf(0.0, -along / spread * 1000.0) if spread > 0.0 else 0.0
