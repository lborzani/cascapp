class_name KartBot
extends RefCounted

## Quem dirige um kart da máquina: lê a linha central e escreve o mesmo que o
## controle na tela ([member steer], [member gas], [member brake], [member drift]).
##
## Mira um ponto da linha central um pouco à frente, deslocado de lado pela
## faixa que escolheu ([member lane], que muda de tempos em tempos), e freia
## pelo quanto a pista vira mais adiante. Desvia de quem está logo à frente e,
## preso (parado com o pé no acelerador), dá ré um pouco e tenta de novo.
##
## O nível muda a velocidade máxima, o quanto a faixa varia, o quanto ele
## alivia nas curvas e se usa o drift. O sorteio é por semente: a mesma
## corrida com as mesmas sementes é a mesma corrida.

## Por nível (o índice de `Bot.LEVELS`: Fácil, Médio, Difícil).
## `speed`: a máxima, em fração da do jogador. `wander`: até quantos metros a
## faixa sai do meio, numa pista de 10 m; na mais larga, na mesma proporção.
## `corner`: a fração da máxima na curva mais fechada.
const LEVELS := [
	{"speed": 0.86, "wander": 2.6, "corner": 0.55, "drift": false},
	{"speed": 0.93, "wander": 1.6, "corner": 0.62, "drift": true},
	# O Difícil a 99% era difícil demais no celular (1º teste, 2026-12-12).
	{"speed": 0.955, "wander": 1.1, "corner": 0.65, "drift": true},
]
## A margem da faixa até a mureta (m).
const EDGE := 1.6
## Quanto tempo parado (s) até achar que está preso, e quanto tempo de ré.
const STUCK_AFTER := 1.0
const REVERSE_FOR := 1.0
## O item na mão: espera pelo menos `ITEM_WAIT` s (sorteado) e a boa hora, mas não mais que
## `ITEM_LIMIT`.
const ITEM_WAIT := [0.6, 2.5]
const ITEM_LIMIT := 8.0

var steer := 0.0
var gas := false
var brake := false
var drift := false
## O deslocamento de lado da linha central (m; positivo à direita de quem corre).
var lane := 0.0

var _level: Dictionary = {}
var _half := 5.0
var _rng := RandomNumberGenerator.new()
var _lane_goal := 0.0
var _lane_timer := 0.0
var _dodge := 0.0
var _slow := 0.0
var _reverse := 0.0
var _item_age := 0.0
var _item_wait := 0.0
## O Cafezinho que ele tomou: enquanto dura, não freia por estar acima da máxima (s).
var _rush := 0.0


## `level`: índice em [constant LEVELS]. `half_width`: meia largura da pista (m).
func _init(level: int, half_width: float, seed_value: int) -> void:
	_level = LEVELS[clampi(level, 0, LEVELS.size() - 1)]
	_half = half_width
	_rng.seed = seed_value


## A fração da velocidade máxima deste bot (sem a ajuda de quem está atrás).
func top_speed() -> float:
	return float(_level["speed"])


## Um tick. `at`: onde o kart está; `offset`: o ponto dele na linha central;
## `others`: onde estão os outros karts.
func think(at: Vector3, physics: KartPhysics, curve: Curve3D, offset: float, others: Array[Vector3]) -> void:
	var dt := KartPhysics.DT
	var forward := physics.forward()
	var speed := physics.speed
	_pick_lane(dt)
	_avoid(at, forward, others, dt)
	var limit := _half - EDGE
	lane = move_toward(lane, clampf(_lane_goal + _dodge, -limit, limit), 2.0 * dt)

	var look := 5.0 + absf(speed) * 0.45
	var target := _point(curve, offset + look, lane)
	var to_target := target - at
	to_target.y = 0.0
	var angle := forward.signed_angle_to(to_target, Vector3.UP)

	# Preso: devagar demais com o pé no acelerador. Dá ré virando o nariz para o alvo.
	if _reverse > 0.0:
		_reverse -= dt
		steer = -signf(angle)
		gas = false
		brake = true
		drift = false
		return
	_slow = _slow + dt if absf(speed) < 1.0 else 0.0
	if _slow > STUCK_AFTER:
		_slow = 0.0
		_reverse = REVERSE_FOR

	steer = clampf(angle * 2.5, -1.0, 1.0)
	# O quanto a pista vira mais adiante: dá a velocidade da curva.
	var bend := _bend(curve, offset, 8.0 + absf(speed) * 1.2)
	var sharp := clampf(bend / 1.4, 0.0, 1.0)
	var wanted := KartPhysics.MAX_SPEED * physics.tune.top * physics.top_scale * physics.pace() * lerpf(1.0, float(_level["corner"]), sharp)
	if _rush > 0.0:
		_rush -= dt
		wanted *= KartPhysics.BOOST_SPEED / KartPhysics.MAX_SPEED
	gas = speed < wanted
	brake = speed > wanted + 3.0

	if not _level["drift"]:
		drift = false
	elif drift:
		# Segura enquanto a curva continua logo à frente.
		drift = _bend(curve, offset, 10.0) > 0.25 and absf(angle) < 1.2
	else:
		drift = bend > 0.7 and speed > 10.0 and absf(steer) > 0.5
	# O drift também acelera, como no controle da tela.
	gas = gas or drift


## Pegou turbo na pista: por `time` s não freia por estar acima da máxima.
func rush(time: float) -> void:
	_rush = maxf(_rush, time)


## É a hora de `i` (este bot) usar o item da mão?
func wants_item(items: KartItems, i: int, curve: Curve3D, offset: float) -> bool:
	var kind := items.held[i]
	if kind == KartItems.NONE:
		_item_age = 0.0
		return false
	if _item_age == 0.0:
		_item_wait = _rng.randf_range(ITEM_WAIT[0], ITEM_WAIT[1])
	_item_age += KartPhysics.DT
	if _item_age < _item_wait:
		return false
	var good := true
	match kind:
		KartItems.Kind.COFFEE:
			good = _bend(curve, offset, 30.0) < 0.5
		KartItems.Kind.DOMINO:
			good = items.near(i, -15.0, 3.0)
		KartItems.Kind.BOWL:
			good = items.near(i, 30.0, 2.0)
		KartItems.Kind.CARD, KartItems.Kind.EIGHT:
			good = items.race.place_of(i) > 1
	if not good and _item_age < ITEM_LIMIT:
		return false
	if kind == KartItems.Kind.COFFEE:
		_rush = KartItems.COFFEE_TIME
	return true


func _pick_lane(dt: float) -> void:
	_lane_timer -= dt
	if _lane_timer <= 0.0:
		_lane_timer = _rng.randf_range(2.0, 5.0)
		var wander: float = _level["wander"] * _half / 5.0
		_lane_goal = _rng.randf_range(-wander, wander)


## Quem está logo à frente, na mesma faixa, empurra a faixa para o outro lado.
func _avoid(at: Vector3, forward: Vector3, others: Array[Vector3], dt: float) -> void:
	var right := forward.cross(Vector3.UP)
	var push := 0.0
	for other in others:
		var rel := other - at
		var ahead := rel.dot(forward)
		var side := rel.dot(right)
		if ahead > 0.5 and ahead < 7.0 and absf(side) < 1.8:
			push = -signf(side) * 2.2 if side != 0.0 else (2.2 if _rng.randf() < 0.5 else -2.2)
	_dodge = push if push != 0.0 else move_toward(_dodge, 0.0, 1.5 * dt)


## O ponto da linha central em `offset`, `side` metros para a direita.
static func _point(curve: Curve3D, offset: float, side: float) -> Vector3:
	var length := curve.get_baked_length()
	var at := curve.sample_baked(fposmod(offset, length), true)
	var ahead := curve.sample_baked(fposmod(offset + 0.5, length), true)
	var right := (ahead - at).normalized().cross(Vector3.UP).normalized()
	return at + right * side


## O quanto a direção da linha central muda de `offset` até `distance` à frente
## (rad, sem sinal).
static func _bend(curve: Curve3D, offset: float, distance: float) -> float:
	var length := curve.get_baked_length()
	var a := _heading(curve, fposmod(offset, length))
	var b := _heading(curve, fposmod(offset + distance, length))
	return absf(a.signed_angle_to(b, Vector3.UP))


static func _heading(curve: Curve3D, offset: float) -> Vector3:
	var length := curve.get_baked_length()
	var d := curve.sample_baked(fposmod(offset + 1.0, length), true) - curve.sample_baked(offset, true)
	d.y = 0.0
	return d.normalized()
