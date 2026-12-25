class_name KartHazards
extends RefCounted

## As peças da pista de fliperama, sem nó: rampas de salto, placas de turbo, bumpers e bolas
## de aço. As outras pistas não têm nenhuma, e nelas a cena nem cria este objeto.
##
## Tudo anda nas coordenadas da pista, como em [KartItems]: a distância na linha central (m)
## e o lado (m, positivo à direita de quem corre). O lugar da bola de aço sai só do tempo de
## prova: em rede todos os aparelhos têm o mesmo, e nenhuma mensagem nova viaja.
##
## A rampa é uma cunha por cima do asfalto, que continua embaixo dela: quem chega devagar cai
## na pista e segue. A malha vem do Blender (`fliperama` em `build_tracks.py`), com a mesma
## parábola de [method climb].

## A placa: metade do comprimento e da largura, com a folga do kart (m).
const PAD_REACH := Vector2(2.0, 2.0)
## O quanto o kart passa do próprio centro para encostar num bumper ou numa bola (m).
const BODY := 0.9
const BALL_R := 1.0
## Acima disto do chão (m) o kart está no ar, e passa por cima do que está na pista.
const ALOFT := 0.6
## Quanto antes de uma rampa e depois do fim dela não cabe caixa de item (m).
const CLEAR := Vector2(12.0, 40.0)
## Em volta de um bumper ou de uma bola, idem.
const CLEAR_POST := 8.0


## Um trecho de subida: onde começa, o comprimento e a altura no fim (m).
class Ramp:
	var from := 0.0
	var length := 0.0
	var height := 0.0


class Ball:
	var offset := 0.0
	## Os segundos de um lado ao outro, e de onde ela parte (0 a 1).
	var every := 1.0
	var phase := 0.0


var ramps: Array[Ramp] = []
## `(distância, lado)` das placas e `(distância, lado, raio)` dos bumpers.
var pads: Array[Vector2] = []
var bumpers: Array[Vector3] = []
var balls: Array[Ball] = []
## A proteção de cada kart depois de uma bola de aço (s).
var guard: Array[float] = []

var _curve: Curve3D = null
var _length := 0.0
var _half := 5.0


## `data` é o `.json` da pista: `points` e `pieces`, com cada peça na amostra dela.
func _init(data: Dictionary, curve: Curve3D, count: int) -> void:
	_curve = curve
	_length = curve.get_baked_length()
	_half = float(data["width"]) * 0.5
	guard.resize(count)
	var pieces: Dictionary = data["pieces"]
	var at := func(piece: Array) -> float:
		var p: Array = data["points"][int(piece[0])]
		return curve.get_closest_offset(Vector3(p[0], p[1], p[2]))
	for piece: Array in pieces["ramps"]:
		var ramp := Ramp.new()
		ramp.from = at.call(piece)
		ramp.length = piece[1]
		ramp.height = piece[2]
		ramps.append(ramp)
	for piece: Array in pieces["pads"]:
		pads.append(Vector2(at.call(piece), piece[1]))
	for piece: Array in pieces["bumpers"]:
		bumpers.append(Vector3(at.call(piece), piece[1], piece[2]))
	for piece: Array in pieces["balls"]:
		var ball := Ball.new()
		ball.offset = at.call(piece)
		ball.every = piece[1]
		ball.phase = piece[2]
		balls.append(ball)


## A altura da rampa em cima do asfalto (m).
func climb(offset: float) -> float:
	var ramp := _under(offset)
	return 0.0 if ramp == null else ramp.height * pow(_gap(offset, ramp.from) / ramp.length, 2.0)


## O quanto a rampa sobe por metro ali.
func slope(offset: float) -> float:
	var ramp := _under(offset)
	return 0.0 if ramp == null else 2.0 * ramp.height * _gap(offset, ramp.from) / (ramp.length * ramp.length)


## A altura, em cima do asfalto, de um kart que estava a `height` m dele em `offset`, a
## `speed` m/s, e andou `ahead` m: sobe a rampa, faz o arco do salto e pousa. É a conta do
## kart que outro aparelho calcula, entre um pacote e outro.
func fly(offset: float, height: float, ahead: float, speed: float) -> float:
	var there := offset + ahead
	var pace := maxf(speed, 1.0)
	var ramp := _under(offset)
	var ground := climb(there)
	if height > climb(offset) + ALOFT * 0.5:
		ramp = _behind(offset)
		var rise := _leap(ramp, speed) - KartPhysics.FALL * _gap(offset, ramp.from + ramp.length) / pace
		return maxf(ground, _arc(height, rise, ahead / pace))
	if ramp == null or _under(there) == ramp:
		return ground
	var past := _gap(there, ramp.from + ramp.length)
	return maxf(ground, _arc(ramp.height, _leap(ramp, speed), past / pace))


static func _arc(from: float, rise: float, time: float) -> float:
	return from + rise * time - KartPhysics.FALL * time * time * 0.5


static func _leap(ramp: Ramp, speed: float) -> float:
	return KartPhysics.leap(2.0 * ramp.height / ramp.length, speed)


## A rampa embaixo de `offset`, ou nulo.
func _under(offset: float) -> Ramp:
	for ramp in ramps:
		var into := _gap(offset, ramp.from)
		if into >= 0.0 and into <= ramp.length:
			return ramp
	return null


## A última rampa que ficou para trás.
func _behind(offset: float) -> Ramp:
	var best := ramps[0]
	for ramp in ramps:
		if fposmod(offset - ramp.from, _length) < fposmod(offset - best.from, _length):
			best = ramp
	return best


## O lado em que a bola está aos `time` s de prova: vai e volta de mureta a mureta.
func ball_side(ball: Ball, time: float) -> float:
	var limit := _half - BALL_R
	return pingpong((time / ball.every + ball.phase) * limit * 2.0, limit * 2.0) - limit


## Onde uma peça está no mundo, na altura do asfalto.
func point(offset: float, side: float) -> Vector3:
	return KartBot._point(_curve, offset, side)


## O que um bot vê no caminho e desvia.
func posts(time: float) -> Array[Vector3]:
	var all: Array[Vector3] = []
	for bumper in bumpers:
		all.append(point(bumper.x, bumper.y))
	for ball in balls:
		all.append(point(ball.offset, ball_side(ball, time)))
	return all


## Se uma caixa de item fica bem ali: longe de rampa, de pouso e do que derruba.
func clear(offset: float) -> bool:
	for ramp in ramps:
		var gap := _gap(offset, ramp.from)
		if gap > -CLEAR.x and gap < ramp.length + CLEAR.y:
			return false
	return (bumpers.all(func(b: Vector3) -> bool: return absf(_gap(offset, b.x)) > CLEAR_POST)
		and balls.all(func(b: Ball) -> bool: return absf(_gap(offset, b.offset)) > CLEAR_POST))


## Um tick do kart `i`, que este aparelho calcula e que está a `height` m do chão. Devolve o
## que aconteceu: `pad`, `bump`, `ball` ou vazio. O turbo e o empurrão já saem daqui; o golpe
## da bola é de quem chama, que sabe se a corrida tem itens.
func step(i: int, body: KartPhysics, offset: float, side: float, height: float, time: float) -> StringName:
	guard[i] = maxf(0.0, guard[i] - KartPhysics.DT)
	if height > ALOFT:
		return &""
	for ball in balls:
		var gap := Vector2(_gap(offset, ball.offset), side - ball_side(ball, time))
		if guard[i] == 0.0 and gap.length() < BALL_R + BODY:
			guard[i] = KartPhysics.SPIN_TIME + KartItems.GUARD
			return &"ball"
	for bumper in bumpers:
		if absf(_gap(offset, bumper.x)) > bumper.z + BODY:
			continue
		var forward := KartBot._heading(_curve, fposmod(offset, _length))
		var away := forward * _gap(offset, bumper.x) + forward.cross(Vector3.UP) * (side - bumper.y)
		# Quem já se afasta não leva outro empurrão.
		if away.length() < bumper.z + BODY and body.velocity().dot(away) < 0.0:
			body.bounce(away.normalized())
			return &"bump"
	for pad in pads:
		if absf(_gap(offset, pad.x)) < PAD_REACH.x and absf(side - pad.y) < PAD_REACH.y:
			var fresh := body.boost_time <= 0.0
			body.boost_time = maxf(body.boost_time, KartPhysics.BOOST_TIME[2] * body.tune.boost)
			return &"pad" if fresh else &""
	return &""


## De `b` até `a` pelo lado mais curto da volta (m).
func _gap(a: float, b: float) -> float:
	return wrapf(a - b, -_length * 0.5, _length * 0.5)
