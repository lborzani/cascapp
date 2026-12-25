class_name KartItems
extends RefCounted

## Os itens da corrida de kart, sem nó: as caixas na pista, o sorteio pela posição, o
## efeito de cada item e o caminho do que foi lançado.
##
## Tudo anda em coordenadas da pista: a distância na linha central (m) e o lado (m,
## positivo à direita de quem corre). O lugar da bola de boliche sai só do lançamento e do
## tempo, sem física: quem souber o lançamento vê o mesmo caminho.
##
## A cada tick a cena chama [method step] com a conta e o lugar de cada kart; quem usa o
## item da mão chama [method use]. O que aconteceu sai em [member events], para o desenho,
## o som e os avisos.
##
## Em rede cada aparelho cuida só dos karts que calcula ([member mine]): são eles que pegam
## caixa, usam item e levam golpe aqui. O que os outros aparelhos precisam saber sai em
## [member news], e o que eles contam entra em [member heard]. A mão e o que cada kart sente
## vão em toda pose dele ([KartNet]) e entram por [method mirror].

enum Kind { COFFEE, DOMINO, BOWL, ROOK, CARD, EIGHT, DICE, PAWN }
const NONE := -1
## O que viaja: uma caixa pega, um lançamento, o que saiu da pista por bater em alguém, um
## golpe, um golpe que a Torre segurou e a Bola 8 que acendeu.
enum News { BOX, LAUNCH, GONE, HIT, BLOCK, LOCK }
## Os que ficam na pista depois de usados.
const THROWN := [Kind.DOMINO, Kind.BOWL, Kind.EIGHT]
## O nome de cada item no modelo (`assets/kart/items.glb`) e no ícone, e na tela.
const NAMES := ["coffee", "domino", "bowl", "rook", "card", "eight", "dice", "pawn"]
const LABELS := ["Cafezinho", "Dominó", "Bola de boliche", "Torre", "Carta +4", "Bola 8", "Dado", "Peão"]

## A chance de cada item (linha) por posição (coluna, do 1º ao 6º): o que atrapalha quem
## vem atrás e o que protege saem na frente; o que acelera e o que derruba os da
## frente, atrás. Mudou um peso? Meça de novo com `kart_items_probe.gd -- rende` e `-- caos`.
const WEIGHTS := [
	[1, 2, 3, 4, 5, 6],
	[6, 4, 2, 1, 0, 0],
	[1, 3, 4, 4, 2, 1],
	[3, 3, 3, 2, 0, 0],
	[0, 0, 1, 2, 3, 3],
	[0, 0, 1, 3, 3, 3],
	[1, 3, 4, 4, 2, 1],
	[0, 0, 0, 2, 3, 4],
]

## As fileiras de caixas: de quanto em quanto (m), o lugar de cada caixa nela (o lado, em
## fração da meia pista, e quantos metros adiante: são duas linhas desencontradas, para
## sobrar caixa quando o bando passa junto), a que distância o kart a pega e quanto ela leva
## para voltar (s).
const ROW_EVERY := 250.0
const BOX_SPOTS := [[-0.66, 0.0], [-0.22, 0.0], [0.22, 0.0], [0.66, 0.0], [-0.44, 6.0], [0.0, 6.0], [0.44, 6.0]]
const BOX_REACH := Vector2(0.9, 1.2)
const BOX_BACK := 3.0

## Depois de rodar, quanto tempo ninguém o derruba de novo (s).
const GUARD := 2.0
const SHIELD_TIME := 8.0
const COFFEE_TIME := 1.6
const CARD_TIME := 2.0
const QUEEN_TIME := 3.0
## O alcance do que derruba encostando: ao longo da pista e de lado (m).
const REACH := Vector2(1.5, 1.2)
const QUEEN_REACH := Vector2(2.1, 1.5)
const DOMINO_BACK := 2.4
const DOMINO_LIFE := 45.0
const BOWL_SPEED := 32.0
const BOWL_LIFE := 5.0
## A Bola 8: a velocidade na pista, a que distância do líder ela acende, quanto tempo ele
## tem para se proteger e até onde a queda dela alcança, ao longo da pista.
const EIGHT_SPEED := 42.0
const EIGHT_NEAR := 10.0
const EIGHT_FUSE := 2.0
const EIGHT_BLAST := 6.0
## Em rede quem acende a Bola 8 é o aparelho do líder; sem resposta por isto (s), ela some.
const EIGHT_WAIT := 3.0
## Mais que isto na pista só de um aparelho com defeito.
const THINGS_MAX := 64


class Box:
	var offset := 0.0
	var side := 0.0
	## Quanto falta para ela voltar (s); 0 na pista.
	var wait := 0.0


## O que foi lançado e está na pista.
class Thing:
	## O mesmo em todos os aparelhos.
	var id := 0
	var kind := NONE
	var owner := 0
	## O lançamento: de onde, e a velocidade ao longo da pista e de lado. Na Bola 8, `from`
	## é a distância de corrida (`KartRace.Racer.distance`) em que ela está.
	var from := 0.0
	var side := 0.0
	var pace := 0.0
	var aside := 0.0
	var age := 0.0
	## Só a Bola 8: em quem ela vai cair, e quanto falta (s).
	var target := NONE
	var fuse := 0.0


var race: KartRace = null
## O item na mão de cada um, ou [constant NONE].
var held: Array[int] = []
## Quanto falta do escudo da Torre e da proteção depois de um golpe (s).
var shield: Array[float] = []
var guard: Array[float] = []
var boxes: Array[Box] = []
var things: Array[Thing] = []
## O que aconteceu desde que a cena leu: `[o quê, assento, item, de quem]`. `pick`, `use`,
## `dice` (o item que saiu, NONE no azar), `hit`, `block` (a Torre segurou) e `alert` (a
## Bola 8 acendeu em cima dele).
var events: Array[Array] = []
## Os karts que este aparelho calcula. Fora de rede, todos.
var mine: Array[bool] = []
## Quem está no ar, num salto: passa por cima do dominó e da bola de boliche.
var aloft: Array[bool] = []
## O que contar aos outros aparelhos e o que eles contaram, em ordem:
## `[News, assento, item, de quem, número, from, side, pace, aside]`. O número é o da caixa
## ou o do que foi lançado.
var news: Array[Array] = []
var heard: Array[Array] = []

var _curve: Curve3D = null
var _half := 5.0
var _rng := RandomNumberGenerator.new()
var _bodies: Array[KartPhysics] = []
var _offsets: Array[float] = []
var _sides: Array[float] = []


func _init(of_race: KartRace, curve: Curve3D, half_width: float, seed_value: int, hazards: KartHazards = null) -> void:
	race = of_race
	_curve = curve
	_half = half_width
	_rng.seed = seed_value
	var count := race.racers.size()
	held.resize(count)
	held.fill(NONE)
	shield.resize(count)
	guard.resize(count)
	mine.resize(count)
	mine.fill(true)
	aloft.resize(count)
	for at in rows(curve, hazards):
		for spot_of: Array in BOX_SPOTS:
			var box := Box.new()
			box.offset = fposmod(at + spot_of[1], race.length)
			box.side = spot_of[0] * half_width
			boxes.append(box)


## Onde ficam as fileiras: espalhadas por igual, cada uma no trecho mais reto por perto, longe
## das peças da pista.
static func rows(curve: Curve3D, hazards: KartHazards = null) -> Array[float]:
	var length := curve.get_baked_length()
	var every := length / roundi(length / ROW_EVERY)
	var all: Array[float] = []
	for k in roundi(length / ROW_EVERY):
		var best := 0.0
		var least := INF
		for step in 13:
			# Do meio para fora: no empate fica a mais perto do lugar certo.
			var at := (k + 0.5) * every + (step + 1) / 2 * (1 if step % 2 else -1) * every * 0.05
			var bend := KartBot._bend(curve, fposmod(at - 12.0, length), 36.0)
			if hazards != null and not hazards.clear(at):
				bend += 10.0
			if bend < least - 0.01:
				least = bend
				best = at
		all.append(best)
	return all


## A chance de `kind` para quem está em `place` (1 é o primeiro) entre `count`.
static func weight(kind: int, place: int, count: int) -> int:
	var column := 0 if count < 2 else roundi((place - 1.0) / (count - 1) * 5.0)
	return WEIGHTS[kind][column]


## O item que sai da caixa para quem está em `place`.
func draw(place: int) -> int:
	var count := race.racers.size()
	var total := 0
	for kind in WEIGHTS.size():
		total += weight(kind, place, count)
	var ticket := _rng.randi_range(1, total)
	for kind in WEIGHTS.size():
		ticket -= weight(kind, place, count)
		if ticket <= 0:
			return kind
	return Kind.COFFEE


## Um tick: a conta de cada kart, o ponto dele na linha central e o lado.
func step(bodies: Array[KartPhysics], offsets: Array[float], sides: Array[float]) -> void:
	_bodies = bodies
	_offsets = offsets
	_sides = sides
	for record in heard:
		_obey(record)
	heard.clear()
	for i in bodies.size():
		guard[i] = maxf(0.0, guard[i] - KartPhysics.DT)
		if mine[i]:
			shield[i] = maxf(0.0, shield[i] - KartPhysics.DT)
	for box in boxes:
		box.wait = maxf(0.0, box.wait - KartPhysics.DT)
	for i in bodies.size():
		if not race.finished(i):
			if mine[i]:
				_pick(i)
			if bodies[i].queen_time > 0.0:
				for j in _touching(offsets[i], sides[i], QUEEN_REACH):
					if j != i:
						strike(j, Kind.PAWN, i)
	things = things.filter(_run)


## A caixa some com quem encosta nela, também de mão cheia; o item é só de quem não tem um.
func _pick(i: int) -> void:
	for k in boxes.size():
		var box := boxes[k]
		if box.wait > 0.0 or absf(_gap(box.offset, _offsets[i])) > BOX_REACH.x or absf(box.side - _sides[i]) > BOX_REACH.y:
			continue
		box.wait = BOX_BACK
		if held[i] == NONE:
			held[i] = draw(race.place_of(i))
			events.append([&"pick", i, held[i], i])
		_report(News.BOX, i, 0, i, k)


## Usa o item da mão. Rodando ninguém usa nada.
func use(i: int) -> void:
	var kind := held[i]
	if kind == NONE or race.finished(i) or _bodies[i].spin_time > 0.0:
		return
	held[i] = NONE
	events.append([&"use", i, kind, i])
	if kind == Kind.DICE:
		# A face 1 é o azar de quem jogou; as outras valem por um dos outros sete itens.
		if _rng.randi_range(1, 6) == 1:
			events.append([&"dice", i, NONE, i])
			strike(i, Kind.DICE, i)
			return
		var others := range(Kind.size())
		others.erase(Kind.DICE)
		kind = others[_rng.randi_range(0, others.size() - 1)]
		events.append([&"dice", i, kind, i])
	_fire(i, kind)


func _fire(i: int, kind: int) -> void:
	var body := _bodies[i]
	match kind:
		Kind.COFFEE:
			body.boost_time = maxf(body.boost_time, COFFEE_TIME * body.tune.boost)
		Kind.DOMINO:
			_launch(kind, i, _offsets[i] - DOMINO_BACK, _sides[i])
		Kind.BOWL:
			# Para onde o kart aponta, em relação à pista; atravessado, ela ainda sai andando.
			var angle := KartBot._heading(_curve, fposmod(_offsets[i], race.length)).signed_angle_to(body.forward(), Vector3.UP)
			var pace := BOWL_SPEED * (maxf(cos(angle), 0.5) if absf(angle) < PI * 0.5 else minf(cos(angle), -0.5))
			_launch(kind, i, _offsets[i] + 2.0, _sides[i], pace, -BOWL_SPEED * sin(angle))
		Kind.ROOK:
			shield[i] = SHIELD_TIME
		Kind.CARD:
			_deal(i)
			_report(News.LAUNCH, i, kind, i)
		Kind.EIGHT:
			_launch(kind, i, race.racers[i].distance, 0.0)
		Kind.PAWN:
			body.queen_time = QUEEN_TIME
			body.slow_time = 0.0


func _launch(kind: int, owner: int, from: float, side: float, pace := 0.0, aside := 0.0) -> Thing:
	var id := randi()
	_report(News.LAUNCH, owner, kind, owner, id, [from, side, pace, aside])
	return put(id, kind, owner, [from, side, pace, aside])


## Põe na pista o que foi lançado, daqui ou de outro aparelho.
func put(id: int, kind: int, owner: int, path: Array) -> Thing:
	var thing := Thing.new()
	thing.id = id
	thing.kind = kind
	thing.owner = owner
	thing.from = path[0]
	thing.side = path[1]
	thing.pace = path[2]
	thing.aside = path[3]
	things.append(thing)
	return thing


## A Carta +4 de `by`: todos os que estão à frente dele.
func _deal(by: int) -> void:
	for i in race.order():
		if i == by:
			break
		strike(i, Kind.CARD, by)


func _report(what: News, seat: int, kind := 0, by := 0, id := 0, path := [0.0, 0.0, 0.0, 0.0]) -> void:
	news.append([what, seat, kind, by, id] + path)


## O que outro aparelho contou. Vem de fora: o que não faz sentido fica de fora.
func _obey(record: Array) -> void:
	var seat: int = record[1]
	var kind: int = record[2]
	var by: int = record[3]
	var id: int = record[4]
	if maxi(seat, by) >= held.size() or kind >= Kind.size():
		return
	match record[0]:
		News.BOX:
			if id < boxes.size():
				boxes[id].wait = BOX_BACK
				events.append([&"pick", seat, kind, by])
		News.LAUNCH:
			if kind == Kind.CARD:
				_deal(seat)
			elif kind in THROWN and things.size() < THINGS_MAX:
				put(id, kind, seat, record.slice(5))
		News.GONE:
			things = things.filter(func(thing: Thing) -> bool: return thing.id != id)
		News.HIT:
			events.append([&"hit", seat, kind, by])
		News.BLOCK:
			events.append([&"block", seat, kind, by])
		News.LOCK:
			for thing in things:
				# Dois líderes ao mesmo tempo, cada um na própria tela: fica o de menor assento.
				if thing.id == id and (thing.target == NONE or seat < thing.target):
					thing.target = seat
					thing.fuse = EIGHT_FUSE


## O kart `i` como outro aparelho o calcula: o item na mão e o que ele sente. A pose diz só
## se dura; o tempo que falta é contado aqui, para quem assumir o kart seguir dali.
func mirror(i: int, pose: Dictionary, body: KartPhysics) -> void:
	held[i] = pose["held"]
	shield[i] = _ebb(shield[i], pose["shield"], SHIELD_TIME)
	body.spin_time = _ebb(body.spin_time, pose["spin"], KartPhysics.SPIN_TIME)
	body.slow_time = _ebb(body.slow_time, pose["slow"], CARD_TIME)
	body.queen_time = _ebb(body.queen_time, pose["queen"], QUEEN_TIME)
	if body.spin_time > 0.0:
		guard[i] = body.spin_time + GUARD
	elif body.slow_time > 0.0:
		guard[i] = body.slow_time


static func _ebb(left: float, on: bool, full: float) -> float:
	if not on:
		return 0.0
	return full if left == 0.0 else maxf(left - KartPhysics.DT, KartPhysics.DT)


## Atinge `i`, se é daqui: quem calcula o kart decide se ele foi atingido. A rainha e quem
## acabou de levar um golpe não sentem; a Torre gasta o escudo.
func strike(i: int, kind: int, by: int) -> void:
	if not mine[i] or race.finished(i) or guard[i] > 0.0 or _bodies[i].queen_time > 0.0:
		return
	if shield[i] > 0.0:
		shield[i] = 0.0
		guard[i] = GUARD
		events.append([&"block", i, kind, by])
		_report(News.BLOCK, i, kind, by)
		return
	if kind == Kind.CARD:
		_bodies[i].slow_time = CARD_TIME
		guard[i] = CARD_TIME
	else:
		_bodies[i].knock()
		guard[i] = KartPhysics.SPIN_TIME + GUARD
	events.append([&"hit", i, kind, by])
	_report(News.HIT, i, kind, by)


## Um tick do que está na pista. Devolve se continua nela.
func _run(thing: Thing) -> bool:
	thing.age += KartPhysics.DT
	if thing.kind == Kind.EIGHT:
		return _chase(thing)
	if thing.age > (DOMINO_LIFE if thing.kind == Kind.DOMINO else BOWL_LIFE):
		return false
	var at := spot(thing)
	for i in _touching(at.x, at.y, REACH):
		# Quem lançou não leva a própria bola; no dominó dele, uma volta depois, cai.
		if not mine[i] or aloft[i] or guard[i] > 0.0 or (i == thing.owner and thing.kind == Kind.BOWL):
			continue
		strike(i, thing.kind, thing.owner)
		_report(News.GONE, i, thing.kind, thing.owner, thing.id)
		return false
	return true


## A Bola 8: corre a pista até o líder, acende em cima dele e cai quando o pavio acaba. Se
## quem a jogou já lidera, ela volta para o segundo.
func _chase(ball: Thing) -> bool:
	if ball.target == NONE:
		var ahead := race.order().filter(func(i: int) -> bool: return i != ball.owner and not race.finished(i))
		if ahead.is_empty():
			return false
		var gap := race.racers[ahead[0]].distance - ball.from
		if absf(gap) > EIGHT_NEAR:
			ball.pace = signf(gap) * EIGHT_SPEED
			ball.from += ball.pace * KartPhysics.DT
			return true
		if not mine[ahead[0]]:
			ball.from += clampf(gap, -EIGHT_SPEED * KartPhysics.DT, EIGHT_SPEED * KartPhysics.DT)
			ball.fuse += KartPhysics.DT
			return ball.fuse < EIGHT_WAIT
		ball.target = ahead[0]
		ball.fuse = EIGHT_FUSE
		events.append([&"alert", ball.target, ball.kind, ball.owner])
		_report(News.LOCK, ball.target, ball.kind, ball.owner, ball.id)
	if race.finished(ball.target):
		return false
	ball.from = race.racers[ball.target].distance
	ball.fuse -= KartPhysics.DT
	if ball.fuse > 0.0:
		return true
	for i in _touching(_offsets[ball.target], 0.0, Vector2(EIGHT_BLAST, INF)):
		strike(i, ball.kind, ball.owner)
	return false


## Onde `thing` está: a distância na linha central e o lado. `lead` adianta o tempo (s),
## para o desenho entre dois ticks.
func spot(thing: Thing, lead := 0.0) -> Vector2:
	if thing.kind == Kind.EIGHT:
		if thing.target != NONE:
			return Vector2(fposmod(thing.from, race.length), _sides[thing.target])
		return Vector2(fposmod(thing.from + thing.pace * lead, race.length), 0.0)
	var time := thing.age + lead
	var limit := _half - 0.5
	return Vector2(fposmod(thing.from + thing.pace * time, race.length), pingpong(thing.side + thing.aside * time + limit, limit * 2.0) - limit)


## Os dominós na pista, para quem quiser desviar.
func traps() -> Array[Vector3]:
	var all: Array[Vector3] = []
	for thing in things:
		if thing.kind == Kind.DOMINO:
			var at := spot(thing)
			all.append(KartBot._point(_curve, at.x, at.y))
	return all


## Alguém a até `reach` m de `i` (negativo é atrás), a até `width` de lado?
func near(i: int, reach: float, width: float) -> bool:
	for j in _offsets.size():
		var gap := _gap(_offsets[j], _offsets[i]) * signf(reach)
		if j != i and not race.finished(j) and gap > 2.0 and gap < absf(reach) and absf(_sides[j] - _sides[i]) < width:
			return true
	return false


## Quem ainda corre e está a até `reach` de um ponto da pista.
func _touching(offset: float, side: float, reach: Vector2) -> Array[int]:
	var all: Array[int] = []
	for i in _offsets.size():
		if not race.finished(i) and absf(_gap(_offsets[i], offset)) < reach.x and absf(_sides[i] - side) < reach.y:
			all.append(i)
	return all


## De `b` até `a` pelo lado mais curto da volta (m).
func _gap(a: float, b: float) -> float:
	return wrapf(a - b, -race.length * 0.5, race.length * 0.5)
