class_name KartTune
extends RefCounted

## As peças do kart e o que cada uma muda na conta de [KartPhysics].
##
## São três encaixes com três peças cada. A primeira de cada encaixe é a Padrão, que
## não muda nada: com as três, a conta é a de sempre, bit a bit. As outras dão num
## atributo e tiram de outro. As peças são grátis, então nenhuma montagem pode ser a
## melhor em tudo: quem cobra é `tests/kart_tune_probe.gd`, que mede as voltas.

## Por encaixe, as peças. Cada número multiplica o atributo de mesmo nome abaixo.
const SLOTS := [
	{"label": "Motor", "parts": [
		{"label": "Padrão"},
		{"label": "Estrada", "top": 1.01, "accel": 0.67},
		{"label": "Arranque", "accel": 1.3, "top": 0.995},
	]},
	{"label": "Pneu", "parts": [
		{"label": "Padrão"},
		{"label": "Aderente", "turn": 1.12, "charge": 0.95},
		{"label": "Liso", "charge": 1.04, "turn": 0.9},
	]},
	{"label": "Aerofólio", "parts": [
		{"label": "Padrão"},
		{"label": "Baixo", "boost": 1.2, "crash": 1.15},
		{"label": "Alto", "crash": 0.82, "boost": 0.72},
	]},
]

## O nome de cada atributo na garagem.
const NAMES := {
	"top": "Velocidade máxima", "accel": "Aceleração", "turn": "Curva",
	"charge": "Carga do drift", "boost": "Duração do turbo", "crash": "Firmeza na batida",
}

## A velocidade máxima, com e sem turbo.
var top := 1.0
## A força do motor.
var accel := 1.0
## O giro do volante fora do drift.
var turn := 1.0
## A rapidez com que o drift carrega o turbo.
var charge := 1.0
## Quanto dura o turbo.
var boost := 1.0
## Quanta velocidade a batida na mureta tira.
var crash := 1.0


## A montagem com a peça `picks[i]` no encaixe `i` de [constant SLOTS].
static func of(picks: Array) -> KartTune:
	var tune := KartTune.new()
	for i in picks.size():
		var part: Dictionary = SLOTS[i]["parts"][picks[i]]
		for key: String in part:
			if key != "label":
				tune.set(key, part[key])
	return tune


## As peças escritas num visual (`Cosmetics.KART_PARTS`): um dígito por encaixe, na ordem
## de [constant SLOTS]. O que não serve (vazio, inventado, de outra versão) vale a Padrão.
static func picks(text: String) -> Array[int]:
	var out: Array[int] = []
	for i in SLOTS.size():
		var pick := text.unicode_at(i) - 48 if text.length() == SLOTS.size() else 0
		out.append(pick if pick >= 0 and pick < SLOTS[i]["parts"].size() else 0)
	return out


## O contrário de [method picks].
static func text_of(chosen: Array) -> String:
	return "".join(chosen.map(func(pick: int) -> String: return str(pick)))


## Uma montagem sorteada, para as máquinas: a mesma para a mesma semente, em todo aparelho.
static func draw(seed_value: int) -> String:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 104729 + 7
	return text_of(SLOTS.map(func(slot: Dictionary) -> int: return rng.randi_range(0, slot["parts"].size() - 1)))


## Quanto a peça `pick` do encaixe `slot` melhora (ou piora, negativo) `attribute`. Na
## batida o número da conta é o que se perde, então o menor é o melhor.
static func gain(slot: int, pick: int, attribute: String) -> float:
	var change := float(SLOTS[slot]["parts"][pick].get(attribute, 1.0)) - 1.0
	return -change if attribute == "crash" else change
