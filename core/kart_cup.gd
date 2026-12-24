class_name KartCup
extends RefCounted

## O campeonato de kart, sem nó: as quatro pistas sorteadas, os pontos, o desempate, a
## grade de cada corrida e o que vai para o disco.
##
## Tudo sai da semente e de [member rounds], a ordem de chegada de cada corrida: quem
## tem os dois tem a mesma tabela.

const RACES := 4
## Os pontos do 1º ao último.
const POINTS := [10, 7, 5, 3, 2, 1]
## As pistas curtas e as grandes, pelo `value` de `Game.KART_TRACKS`. O campeonato tem
## duas de cada, na ordem curta, grande, curta, grande.
const SHORT := [0, 1, 2]
const BIG := [3, 4, 5]

var seed_value := 0
## O nível dos bots, o mesmo nas quatro corridas.
var level := 0
var tracks: Array[int] = []
## As corridas que já acabaram: os assentos do primeiro ao último, em cada uma.
var rounds: Array = []


func _init(cup_seed: int, bot_level: int) -> void:
	seed_value = cup_seed
	level = bot_level
	var rng := RandomNumberGenerator.new()
	rng.seed = cup_seed
	var pools := [SHORT.duplicate(), BIG.duplicate()]
	for i in RACES:
		var pool: Array = pools[i % 2]
		tracks.append(pool.pop_at(rng.randi_range(0, pool.size() - 1)))


## O campeonato guardado por [method save], ou nulo se não há um que dê para continuar.
static func restore(data: Dictionary) -> KartCup:
	var done: Variant = data.get("rounds")
	if not data.get("seed") is int or not data.get("level") is int or not done is Array or done.size() >= RACES:
		return null
	for order: Variant in done:
		if not order is Array:
			return null
		var seats: Array = order.duplicate()
		seats.sort()
		if seats != range(POINTS.size()):
			return null
	var cup := KartCup.new(data["seed"], clampi(data["level"], 0, KartBot.LEVELS.size() - 1))
	cup.rounds = done.duplicate(true)
	return cup


func save() -> Dictionary:
	return {"seed": seed_value, "level": level, "rounds": rounds.duplicate(true)}


func over() -> bool:
	return rounds.size() >= RACES


## A pista da corrida de agora (a que começa depois das que acabaram).
func track() -> int:
	return tracks[mini(rounds.size(), RACES - 1)]


## A semente da corrida de agora: quem a recomeça corre a mesma.
func race_seed() -> int:
	return seed_value + rounds.size()


## Fecha a corrida de agora com a ordem de chegada.
func finish(order: Array) -> void:
	rounds.append(Array(order))


func points_of(seat: int) -> int:
	var sum := 0
	for order: Array in rounds:
		sum += POINTS[order.find(seat)]
	return sum


## Os pontos da última corrida.
func gained(seat: int) -> int:
	return POINTS[rounds.back().find(seat)] if not rounds.is_empty() else 0


## Os assentos do primeiro ao último na tabela. No empate, quem chegou na frente na
## última corrida.
func standings() -> Array:
	var seats := range(POINTS.size())
	if rounds.is_empty():
		return seats
	var last: Array = rounds.back()
	seats.sort_custom(func(a: int, b: int) -> bool:
		var pa := points_of(a)
		var pb := points_of(b)
		return pa > pb if pa != pb else last.find(a) < last.find(b))
	return seats


## Quem larga em cada lugar: a primeira corrida é como a avulsa, e as outras largam na
## ordem inversa da tabela.
func grid() -> Array:
	var seats := standings()
	if not rounds.is_empty():
		seats.reverse()
	return seats
