class_name VolleyBot
extends RefCounted

## Quem joga vôlei pela máquina: parceiro e adversários, com os mesmos botões de
## quem está na tela ([VolleySim.Athlete]: direcional, bater e pular).
##
## A cada golpe a bola segue um voo conhecido, e o bot decide uma vez por voo
## (`flight`): quanto demora a reagir, quanto erra o lugar, se corta, se mergulha.
## O nível só mexe nisso; a conta da bola é a mesma para todos.
##
## De quem é a bola: do mais perto da queda, no primeiro toque, e do outro nos
## seguintes. Vale também para o parceiro de quem joga: o bot só pega a bola que
## era da pessoa quando ela já não chega.

## [atraso para reagir (s), erro de lugar (m), corta, mergulha, bloqueia, mira longe
## de quem defende, corrida]
const LEVELS := [
	[0.36, 0.85, 0.35, 0.15, 0.0, 0.2, 0.82],
	[0.22, 0.50, 0.70, 0.45, 0.3, 0.5, 0.93],
	[0.10, 0.22, 0.95, 0.85, 0.6, 0.85, 1.0],
]
## A altura em que a cortada pega a bola, e quanto antes disso ele pula (s).
const CONTACT := 3.15
const JUMP_LEAD := 0.27
## O cansaço: depois de tantos golpes no rali, cada um a mais aumenta o atraso e o
## erro nesta fração. É o que acaba com o rali entre dois times que não erram.
const FRESH := 8
const TIRE := 0.09

var delay := 0.0
var error := 0.0
var smash := 0.0
var dive := 0.0
var block := 0.0
var wit := 0.0
var pace := 1.0

var _rng := RandomNumberGenerator.new()
var _flight := -1
## O que foi decidido para este voo.
var _wait := 0.0
var _miss := Vector2.ZERO
var _smashes := false
var _dives := false
var _blocks := false
var _aim := Vector2.ZERO
var _claim := -1
var _serve_wait := 0.0
var _serving := false
## O voo em que o rali começou; -1 até o primeiro que ele vê, que pode ser no meio.
var _start := -1


func _init(level: int, seed_value: int) -> void:
	var row: Array = LEVELS[clampi(level, 0, LEVELS.size() - 1)]
	delay = row[0]
	error = row[1]
	smash = row[2]
	dive = row[3]
	block = row[4]
	wit = row[5]
	pace = row[6]
	_rng.seed = seed_value


## As entradas de `index` para este tick.
func think(sim: VolleySim, index: int) -> void:
	var a := sim.athletes[index]
	a.stick = Vector2.ZERO
	a.hit = false
	a.jump = false
	a.pace = pace
	if sim.phase == VolleySim.Phase.SERVE:
		_at_serve(sim, index)
		return
	_serving = false
	if sim.phase != VolleySim.Phase.RALLY or not sim.live:
		return
	if sim.flight != _flight:
		_decide(sim, index)
	if sim.since_touch < _wait:
		return
	if sim.landing().x * a.side() < 0.0:
		_defend(sim, index)
	elif _mine(sim, index):
		_play(sim, index)
	else:
		_support(sim, index)


func _decide(sim: VolleySim, index: int) -> void:
	_flight = sim.flight
	if _start < 0:
		_start = _flight
	var tired := 1.0 + TIRE * maxi(0, sim.flight - _start - FRESH)
	_wait = delay * tired * _rng.randf_range(0.6, 1.4)
	_miss = Vector2.from_angle(_rng.randf() * TAU) * error * tired * sqrt(_rng.randf())
	_smashes = _rng.randf() < smash
	_dives = _rng.randf() < dive / tired
	_blocks = _rng.randf() < block
	_claim = _first(sim, index)
	_aim = Vector2(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-1.0, 1.0))
	if _rng.randf() < wit:
		_aim.y = _open_side(sim, index)


## O lado (z) mais longe de quem defende: -1 ou 1.
func _open_side(sim: VolleySim, index: int) -> float:
	var best := 0.0
	var side := 1.0
	for z: float in [-2.6, 2.6]:
		var nearest := 99.0
		for other in sim.athletes:
			if other.team != sim.athletes[index].team:
				nearest = minf(nearest, absf(other.pos.z - z))
		if nearest > best:
			best = nearest
			side = signf(z)
	return side


func _at_serve(sim: VolleySim, index: int) -> void:
	_start = sim.flight
	if sim.server != index:
		_go(sim.athletes[index], sim.home(index))
		return
	if not _serving:
		_serving = true
		_serve_wait = _rng.randf_range(0.7, 1.3)
		_aim = Vector2(_rng.randf_range(-0.6, 1.0), _rng.randf_range(-1.0, 1.0))
	_serve_wait -= VolleySim.DT
	if _serve_wait <= 0.0:
		_strike_at(sim.athletes[index], _aim)


# --- de quem é a bola ------------------------------------------------------------

func _mate(sim: VolleySim, index: int) -> int:
	for i in sim.athletes.size():
		if i != index and sim.athletes[i].team == sim.athletes[index].team:
			return i
	return index


## De quem é este voo: do que não tocou por último, ou do mais perto da queda.
func _first(sim: VolleySim, index: int) -> int:
	var mate := _mate(sim, index)
	if sim.last == index:
		return mate
	if sim.last == mate:
		return index
	var mine := _distance(sim, index)
	var his := _distance(sim, mate)
	if is_equal_approx(mine, his):
		return mini(index, mate)
	return index if mine < his else mate


func _mine(sim: VolleySim, index: int) -> bool:
	if _claim == index:
		return true
	# Era do outro: só se ele já não chega, e eu sim. Quem acabou de tocar não toca de novo.
	return sim.last != index and not _arrives(sim, _claim) and _arrives(sim, index)


func _distance(sim: VolleySim, index: int) -> float:
	var a := sim.athletes[index]
	return sim.landing().distance_to(Vector2(a.pos.x, a.pos.z))


func _arrives(sim: VolleySim, index: int) -> bool:
	var a := sim.athletes[index]
	var run := maxf(0.0, _distance(sim, index) - VolleySim.REACH * 0.9) / (VolleySim.RUN_SPEED * a.pace)
	return run + maxf(0.0, a.down) + maxf(0.0, a.dive) <= sim.time_to_land()


# --- as jogadas ------------------------------------------------------------------

func _play(sim: VolleySim, index: int) -> void:
	var a := sim.athletes[index]
	var side := a.side()
	if sim.touches == 2 and _smashes and _spike(sim, a):
		return
	var spot := sim.landing()
	var left := sim.time_to_land()
	var ready := sim.reaches(a) and sim.ball.y < (1.7 if sim.hard else 1.2) and sim.ball_vel.y < 0.0
	if ready:
		var aim := _aim
		if sim.touches == 0:
			# O passe vai para o meio, perto da rede.
			aim = Vector2.ZERO
		elif sim.touches == 1:
			# O levantamento vai para onde o parceiro está.
			aim = Vector2(0.0, clampf(sim.athletes[_mate(sim, index)].pos.z / 2.4, -1.0, 1.0))
		_strike_at(a, aim)
		return
	var gap := spot.distance_to(Vector2(a.pos.x, a.pos.z))
	if _dives and left < 0.3 and gap > VolleySim.REACH and gap < VolleySim.DIVE_MAX - 0.3:
		_go(a, spot)
		a.hit = a.dive <= 0.0 and a.down <= 0.0
		return
	# Espera um passo atrás da bola, de frente para a rede.
	_go(a, spot + _miss + Vector2(side * 0.25, 0.0))


## Corre para baixo do ponto de contato, pula e corta. Falso se não dá mais.
func _spike(sim: VolleySim, a: VolleySim.Athlete) -> bool:
	if a.airborne():
		if sim.reaches(a) and sim.ball.y <= CONTACT + 0.1:
			_strike_at(a, _aim)
		return true
	var g := VolleySim.BALL_GRAVITY
	var room := sim.ball_vel.y * sim.ball_vel.y + 2.0 * g * (sim.ball.y - CONTACT)
	if room < 0.0:
		return false
	var left := (sim.ball_vel.y + sqrt(room)) / g
	var at := Vector2(sim.ball.x + sim.ball_vel.x * left, sim.ball.z + sim.ball_vel.z * left)
	if left <= 0.0 or at.x * a.side() < 0.0 or absf(at.x) > 4.0:
		return false
	var spot := at + Vector2(a.side() * 0.4, 0.0) + _miss * 0.5
	_go(a, spot)
	if left <= JUMP_LEAD:
		if spot.distance_to(Vector2(a.pos.x, a.pos.z)) > 0.9:
			return false
		a.jump = true
	return true


## A bola é do outro: fica onde a próxima deve vir.
func _support(sim: VolleySim, index: int) -> void:
	var a := sim.athletes[index]
	var lane := signf(sim.home(index).y)
	if sim.touches == 0:
		# Ele passa para perto da rede, e o levantamento é meu.
		_go(a, Vector2(a.side() * 2.2, lane * 0.7))
	else:
		_go(a, Vector2(a.side() * 2.8, lane * 1.3))


## A bola é deles: um vai à rede bloquear, se for o caso, e o resto cobre a quadra.
func _defend(sim: VolleySim, index: int) -> void:
	var a := sim.athletes[index]
	if a.airborne():
		return
	var side := a.side()
	var lane := signf(sim.home(index).y)
	var set_near_net := sim.touches == 2 and sim.last >= 0 and sim.athletes[sim.last].team != a.team \
		and sim.ball.x * side < 0.0 and absf(sim.landing().x) < 2.5
	if set_near_net and _blocks and _distance(sim, index) <= _distance(sim, _mate(sim, index)):
		_go(a, Vector2(side * 0.6, sim.landing().y))
		for other in sim.athletes:
			if other.team != a.team and other.pos.y > 0.7 and absf(a.pos.x) < VolleySim.BLOCK_X:
				a.jump = true
		return
	_go(a, Vector2(side * VolleySim.HOME_X, lane * VolleySim.HOME_Z))


func _go(a: VolleySim.Athlete, spot: Vector2) -> void:
	var to := spot - Vector2(a.pos.x, a.pos.z)
	a.stick = (to / 0.35).limit_length(1.0) if to.length() > 0.06 else Vector2.ZERO


## Bate mirando: `aim.x` 1 é para a rede (fundo, na quadra deles), `aim.y` é o z.
func _strike_at(a: VolleySim.Athlete, aim: Vector2) -> void:
	a.stick = Vector2(-a.side() * aim.x, aim.y)
	a.hit = true
