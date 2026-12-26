extends SceneTree

## Os itens da corrida de kart (`KartItems`): o sorteio, cada efeito, a proteção, dois
## aparelhos contando um ao outro o que aconteceu, e corridas inteiras de bots.
##
##   godot --headless --fixed-fps 60 --path . --script res://tests/kart_items_probe.gd
##
## Com o nome de uma pista depois de `--`, corre só nela: 6 bots com itens, no Médio.
## Todos chegam, ninguém é derrubado duas vezes em menos de 2 s e a Torre segura.
##
## A medida do caos não roda sozinha, porque leva minutos: `-- caos <pista> <semente>
## <corridas> [sem]` conta quantas vezes quem lidera na metade vence. Nas seis pistas, com
## 10 corridas em cada, a meta é de 25% a 50%.
##
## Nem a do balanço: `-- rende <pista> <semente> [item...]` dá um item só a um kart no meio de uma
## corrida sem caixas, e compara com a mesma corrida sem ele. Uma linha por item e lugar:
## quanto tempo quem o usou ganhou, quanto cada um dos outros perdeu e quantos lugares
## rendeu. A Torre e o Dado ficam de fora: um só vale contra os outros, e o Dado é a média
## deles.

const RACE_LIMIT := 300.0
## A medida do balanço: quando o item chega à mão e até quando se compara (s de prova).
const GIVE_AT := 25.0
const WORTH_UNTIL := 50.0
const K := KartItems.Kind

var _failures := 0


## Guarda o que aconteceu na corrida, além de o desenhar.
class Log extends KartItemView:
	var seen: Array[Array] = []

	func _init(items: KartItems, curve: Curve3D, karts: Array[Kart], paint: Material) -> void:
		super(items, curve, karts, paint)

	func show_event(event: Array) -> void:
		super(event)
		seen.append(event + [_items.race.time])


## Seis karts numa volta redonda de 600 m, sem cena: a prova põe cada um onde quer.
class Ring:
	var curve := Curve3D.new()
	var race: KartRace = null
	var items: KartItems = null
	var bodies: Array[KartPhysics] = []
	var offsets: Array[float] = []
	var sides: Array[float] = []

	func _init(seed_value := 1) -> void:
		for i in 25:
			var a := TAU * i / 24.0
			var out := Vector3(-sin(a), 0.0, -cos(a)) * 600.0 / TAU * TAU / 24.0 / 3.0
			curve.add_point(Vector3(cos(a), 0.0, -sin(a)) * 600.0 / TAU, -out, out)
		race = KartRace.new(curve.get_baked_length(), 6)
		items = KartItems.new(race, curve, 5.0, seed_value)
		items.boxes.clear()
		for i in 6:
			bodies.append(KartPhysics.new())
			sides.append(0.0)
			offsets.append(0.0)
			put(i, 300.0 - i * 40.0)
		items.step(bodies, offsets, sides)

	## O kart `i` a `at` m da linha, na 1ª volta, olhando para a frente.
	func put(i: int, at: float, side := 0.0) -> void:
		offsets[i] = at
		sides[i] = side
		race.racers[i].lap = 1
		race.racers[i].distance = race.length + at
		var ahead := KartBot._heading(curve, at)
		bodies[i].yaw = atan2(-ahead.x, -ahead.z)

	func run(seconds: float) -> void:
		for tick in roundi(seconds / KartPhysics.DT):
			items.step(bodies, offsets, sides)

	func give(i: int, kind: int) -> void:
		items.held[i] = kind
		items.step(bodies, offsets, sides)
		items.use(i)

	func said(what: StringName) -> Array:
		return items.events.filter(func(e: Array) -> bool: return e[0] == what).map(func(e: Array) -> int: return e[1])


func _initialize() -> void:
	var words := OS.get_cmdline_user_args()
	if words.size() > 3 and words[0] == "caos":
		await _chaos(words[1], int(words[2]), int(words[3]), not "sem" in words)
	elif words.size() > 2 and words[0] == "rende":
		await _worth(words[1], int(words[2]), words.slice(3))
	elif words.is_empty():
		_draws()
		_boxes()
		_effects()
		_eight()
		_dice()
		_protection()
		_cost()
		_shared()
	else:
		await _race(words[0])
	if _failures == 0:
		print("OK — itens do kart.")
	else:
		printerr("%d teste(s) falharam." % _failures)
	quit(1 if _failures > 0 else 0)


func _draws() -> void:
	print("o sorteio por posição")
	var ring := Ring.new()
	var seen := []
	for place in range(1, 7):
		var count := {}
		for n in 3000:
			var kind := ring.items.draw(place)
			count[kind] = count.get(kind, 0) + 1
		seen.append(count)
	_check(K.values().all(func(kind: int) -> bool: return seen.any(func(c: Dictionary) -> bool: return c.has(kind))), "os oito saem")
	_check([K.CARD, K.EIGHT, K.PAWN].all(func(kind: int) -> bool: return not seen[0].has(kind) and seen[5].has(kind)), "quem lidera não tira Carta +4, Bola 8 nem Peão; o último tira")
	_check([K.DOMINO, K.ROOK].all(func(kind: int) -> bool: return seen[0].has(kind) and not seen[5].has(kind)), "e o último não tira Dominó nem Torre")
	_check(range(6).all(func(p: int) -> bool: return seen[p].has(K.COFFEE)), "o Cafezinho sai em todas as posições")


func _boxes() -> void:
	print("as caixas")
	var ring := Ring.new()
	var box := KartItems.Box.new()
	box.offset = 100.0
	ring.items.boxes.append(box)
	ring.put(2, 100.0)
	ring.run(KartPhysics.DT)
	var got := ring.items.held[2]
	_check(got != KartItems.NONE and box.wait == KartItems.BOX_BACK, "encostar dá um item e tira a caixa")
	ring.run(2.9)
	_check(box.wait > 0.0, "que ainda não voltou em 2,9 s")
	ring.run(0.2)
	_check(box.wait > 2.8 and ring.items.held[2] == got, "volta em 3 s, e de mão cheia ela quebra sem trocar o item")


func _effects() -> void:
	print("cada item")
	var ring := Ring.new()
	ring.give(1, K.COFFEE)
	_check(is_equal_approx(ring.bodies[1].boost_time, KartItems.COFFEE_TIME) and ring.items.held[1] == KartItems.NONE, "Cafezinho: turbo na hora, e a mão fica vazia")

	ring = Ring.new()
	ring.give(1, K.DOMINO)
	ring.run(1.0)
	_check(ring.said(&"hit").is_empty() and ring.items.things.size() == 1, "Dominó: fica na pista atrás de quem o soltou")
	ring.put(2, ring.offsets[1] - KartItems.DOMINO_BACK)
	ring.run(KartPhysics.DT)
	_check(ring.said(&"hit") == [2] and ring.bodies[2].spin_time > 0.0 and ring.items.things.is_empty(), "quem bate nele roda, e ele some")
	ring = Ring.new()
	ring.give(1, K.DOMINO)
	ring.run(KartItems.DOMINO_LIFE + 0.1)
	_check(ring.items.things.is_empty(), "sem ninguém bater, sai sozinho em %d s" % KartItems.DOMINO_LIFE)

	ring = Ring.new()
	ring.give(3, K.BOWL)
	ring.run(3.0)
	_check(ring.said(&"hit") == [2] and ring.items.things.is_empty(), "Bola de boliche: derruba só o primeiro da frente")
	ring = Ring.new()
	for i in range(1, 6):
		ring.put(i, 10.0 + i)
	ring.bodies[0].yaw += 0.6
	ring.give(0, K.BOWL)
	var widest := 0.0
	var turns := 0
	var before := 0.0
	var side := 0.0
	for tick in 240:
		ring.run(KartPhysics.DT)
		if ring.items.things.is_empty():
			break
		var now := ring.items.spot(ring.items.things[0]).y
		turns += int(signf(now - side) != signf(side - before) and tick > 1)
		before = side
		side = now
		widest = maxf(widest, absf(now))
	_check(widest > 4.0 and widest <= 4.5 and turns >= 3, "lançada de lado, quica nas muretas (%d vezes, até %.1f m do meio)" % [turns, widest])

	ring = Ring.new()
	ring.give(3, K.CARD)
	_check(ring.said(&"hit") == [0, 1, 2] and range(6).all(func(i: int) -> bool: return (ring.bodies[i].slow_time > 0.0) == (i < 3)), "Carta +4: só os da frente ficam lentos")

	ring = Ring.new()
	ring.give(5, K.PAWN)
	_check(ring.bodies[5].queen_time == KartItems.QUEEN_TIME, "Peão: vira rainha")
	ring.items.strike(5, K.BOWL, 0)
	ring.items.strike(5, K.CARD, 0)
	ring.put(4, ring.offsets[5] + 1.0)
	ring.run(KartPhysics.DT)
	_check(ring.said(&"hit") == [4] and ring.bodies[5].spin_time == 0.0 and ring.bodies[5].slow_time == 0.0, "que nada atinge e que derruba quem encosta")
	var fast := KartPhysics.new()
	fast.queen_time = 99.0
	for tick in 600:
		fast.step(0.0, true, false, false)
	_check(absf(fast.speed / KartPhysics.MAX_SPEED - KartPhysics.QUEEN_SCALE) < 0.01, "e corre mais (%.1f m/s)" % fast.speed)


func _eight() -> void:
	print("a Bola 8")
	var ring := Ring.new()
	ring.put(1, 296.0)
	ring.give(5, K.EIGHT)
	var warned := -1.0
	var fell := -1.0
	for tick in 1200:
		ring.run(KartPhysics.DT)
		if warned < 0.0 and ring.said(&"alert") == [0]:
			warned = tick * KartPhysics.DT
		if fell < 0.0 and not ring.said(&"hit").is_empty():
			fell = tick * KartPhysics.DT
	_check(warned > 3.0 and absf(fell - warned - KartItems.EIGHT_FUSE) < 0.05, "corre até o líder, avisa e cai %.2f s depois" % (fell - warned))
	_check(ring.said(&"hit") == [0, 1], "derruba ele e quem está perto, e mais ninguém: %s" % [ring.said(&"hit")])
	ring = Ring.new()
	ring.give(1, K.EIGHT)
	ring.items.shield[0] = 99.0
	ring.run(6.0)
	_check(ring.said(&"block") == [0] and ring.said(&"hit").is_empty(), "a Torre a segura")
	ring = Ring.new()
	ring.give(0, K.EIGHT)
	ring.run(6.0)
	_check(ring.said(&"hit") == [1], "de quem já lidera, ela volta para o segundo")
	ring = Ring.new()
	ring.race.racers[0].finish = 100.0
	ring.give(3, K.EIGHT)
	ring.run(6.0)
	_check(ring.said(&"hit") == [1], "quem já chegou não é alvo")


func _dice() -> void:
	print("o Dado")
	var faces := {}
	var broke := 0
	for n in 1200:
		var ring := Ring.new(n)
		ring.give(3, K.DICE)
		var face: Array = ring.items.events.filter(func(e: Array) -> bool: return e[0] == &"dice")[0]
		faces[face[2]] = faces.get(face[2], 0) + 1
		broke += int((face[2] == KartItems.NONE) != (ring.said(&"hit").has(3)))
	_check(faces.size() == 8 and not faces.has(K.DICE), "vale por qualquer um dos outros sete, ou por azar")
	_check(broke == 0 and absf(faces[KartItems.NONE] / 1200.0 - 1.0 / 6.0) < 0.04, "o azar, uma vez em seis (%.0f%%), derruba quem jogou" % (faces[KartItems.NONE] / 12.0))


func _protection() -> void:
	print("a Torre e a proteção")
	for kind: int in [K.DOMINO, K.BOWL, K.CARD, K.EIGHT, K.DICE, K.PAWN]:
		var ring := Ring.new()
		ring.give(2, K.ROOK)
		ring.items.strike(2, kind, 0)
		var safe: bool = ring.bodies[2].spin_time == 0.0 and ring.bodies[2].slow_time == 0.0 and ring.said(&"block") == [2]
		ring.run(KartItems.GUARD + 0.1)
		ring.items.strike(2, kind, 0)
		_check(safe and ring.said(&"hit") == [2], "segura um golpe só de %s" % KartItems.LABELS[kind])
	var ring := Ring.new()
	ring.give(2, K.ROOK)
	ring.run(KartItems.SHIELD_TIME + 0.1)
	ring.items.strike(2, K.BOWL, 0)
	_check(ring.said(&"hit") == [2], "e acaba em %d s" % KartItems.SHIELD_TIME)
	var times := []
	ring = Ring.new()
	for tick in 1200:
		ring.items.strike(2, K.BOWL, 0)
		if not ring.items.events.is_empty():
			times.append(tick * KartPhysics.DT)
			ring.items.events.clear()
		ring.run(KartPhysics.DT)
	_check(times.size() > 3 and times[1] - times[0] >= KartPhysics.SPIN_TIME + 2.0 - 0.02, "apanhando sem parar, roda uma vez a cada %.1f s" % (times[1] - times[0]))
	ring = Ring.new()
	ring.items.strike(2, K.BOWL, 0)
	ring.bodies[2].spin_time = KartPhysics.SPIN_TIME
	ring.give(2, K.COFFEE)
	_check(ring.items.held[2] == K.COFFEE, "rodando, não dá para usar o item")


## O tempo que um golpe tira: o que ele deixa de andar, na velocidade máxima.
func _cost() -> void:
	print("o preço de um golpe")
	for kind: StringName in [&"spin", &"slow"]:
		var plain := KartPhysics.new()
		var struck := KartPhysics.new()
		var lost := 0.0
		for tick in 1200:
			if tick == 600 and kind == &"spin":
				struck.knock()
			elif tick == 600:
				struck.slow_time = KartItems.CARD_TIME
			plain.step(0.0, true, false, false)
			struck.step(0.0, true, false, false)
			lost += (plain.speed - struck.speed) * KartPhysics.DT
		var cost := lost / KartPhysics.MAX_SPEED
		var fair := Vector2(0.8, 1.2) if kind == &"spin" else Vector2(0.4, 0.8)
		_check(cost > fair.x and cost < fair.y, "%s custa %.2f s" % ["rodar" if kind == &"spin" else "a Carta +4", cost])


## Dois aparelhos com a mesma corrida: o primeiro calcula os karts 0 a 2, e o outro, o resto.
class Pair:
	var ends: Array[Ring] = []

	func _init() -> void:
		for d in 2:
			ends.append(Ring.new(d + 1))
			for i in 6:
				ends[d].items.mine[i] = (i < 3) == (d == 0)
			ends[d].items.news.clear()

	func put(i: int, at: float, side := 0.0) -> void:
		for ring in ends:
			ring.put(i, at, side)

	## Um tick nos dois, com o que cada um contou chegando ao outro no seguinte.
	func run(seconds: float) -> void:
		for tick in roundi(seconds / KartPhysics.DT):
			for ring in ends:
				ring.run(KartPhysics.DT)
			for d in 2:
				var body := KartNet.pack_news(ends[d].items.news)
				ends[d].items.news.clear()
				ends[1 - d].items.heard.append_array(KartNet.unpack_news(body))

	func give(i: int, kind: int) -> void:
		ends[int(i >= 3)].give(i, kind)

	func said(what: StringName) -> Array:
		return ends.map(func(ring: Ring) -> Array: return ring.said(what))

	func left() -> Array:
		return ends.map(func(ring: Ring) -> int: return ring.items.things.size())


func _shared() -> void:
	print("em dois aparelhos")
	var pair := Pair.new()
	pair.give(1, K.DOMINO)
	pair.run(0.1)
	_check(pair.left() == [1, 1] and pair.ends[0].items.things[0].id == pair.ends[1].items.things[0].id, "o Dominó de um aparece no outro")
	var at := pair.ends[1].items.spot(pair.ends[1].items.things[0])
	pair.put(4, at.x, at.y)
	pair.run(0.1)
	_check(pair.said(&"hit") == [[4], [4]] and pair.left() == [0, 0], "quem calcula o kart que bate conta o golpe, e ele some dos dois")
	_check(pair.ends[1].bodies[4].spin_time > 0.0 and pair.ends[0].bodies[4].spin_time == 0.0, "só lá o kart roda")

	pair = Pair.new()
	pair.give(5, K.CARD)
	pair.run(0.1)
	_check(pair.ends[0].bodies.slice(0, 3).all(func(b: KartPhysics) -> bool: return b.slow_time > 0.0) and pair.ends[1].bodies[3].slow_time > 0.0 and pair.ends[1].bodies[5].slow_time == 0.0, "a Carta +4 pega os da frente, cada um no seu aparelho")
	_check(pair.said(&"hit").map(func(all: Array) -> Array: all.sort(); return all) == [[0, 1, 2, 3, 4], [0, 1, 2, 3, 4]], "e os dois sabem de todos os golpes")

	pair = Pair.new()
	pair.put(1, 296.0)
	pair.give(5, K.EIGHT)
	pair.run(10.0)
	_check(pair.said(&"alert") == [[0], []] and pair.said(&"hit") == [[0, 1], [0, 1]] and pair.left() == [0, 0], "a Bola 8 acende no aparelho do líder e cai nos dois")
	pair = Pair.new()
	pair.give(5, K.EIGHT)
	pair.run(0.1)
	for d in 2:
		pair.ends[d].race.racers[[2, 4][d]].distance = 2000.0
		pair.ends[d].items.things[0].from = 1995.0
	pair.run(0.2)
	_check(pair.ends.map(func(ring: Ring) -> int: return ring.items.things[0].target) == [2, 2], "dois líderes ao mesmo tempo: os dois ficam com o de menor assento")

	pair = Pair.new()
	pair.give(5, K.EIGHT)
	pair.ends[1].items.mine[0] = false
	for tick in 900:
		pair.ends[1].run(KartPhysics.DT)
	_check(pair.ends[1].items.things.is_empty() and pair.ends[1].said(&"hit").is_empty(), "sem resposta do aparelho do líder, ela some")

	print("quem entra no meio")
	pair = Pair.new()
	pair.give(1, K.DOMINO)
	pair.give(2, K.BOWL)
	pair.run(0.5)
	var from := pair.ends[0].items
	from.boxes.append(KartItems.Box.new())
	from.boxes[0].wait = 1.5
	var late := Ring.new(9)
	late.items.boxes.append(KartItems.Box.new())
	late.items.heard.append([KartItems.News.LAUNCH, 1, K.DOMINO, 1, 7, 0.0, 0.0, 0.0, 0.0])
	var body := KartNet.pack_items(from)
	KartNet.take_items(late.items, body)
	_check(late.items.things.size() == 2 and range(2).all(func(k: int) -> bool: return late.items.spot(late.items.things[k]).distance_to(from.spot(from.things[k])) < 0.01 and late.items.things[k].id == from.things[k].id), "vê o que está na pista, no mesmo lugar (%d bytes)" % body.size())
	_check(absf(late.items.boxes[0].wait - 1.5) < 0.02 and late.items.heard.is_empty(), "e as caixas, sem contar nada duas vezes")
	KartNet.take_items(late.items, body.slice(1))
	KartNet.take_items(late.items, PackedByteArray())
	_check(late.items.things.size() == 2, "pacote cortado não entra")

	print("notícia que não presta")
	var news: Array[Array] = [[1, 9, K.BOWL, 0, 1, 0.0, 0.0, 0.0, 0.0], [1, 0, 99, 0, 1, 0.0, 0.0, 0.0, 0.0], [1, 0, K.ROOK, 0, 1, 0.0, 0.0, 0.0, 0.0], [0, 0, 0, 0, 9999, 0.0, 0.0, 0.0, 0.0], [77, 0, 0, 0, 0, 0.0, 0.0, 0.0, 0.0]]
	late.items.heard.append_array(KartNet.unpack_news(KartNet.pack_news(news)))
	late.run(KartPhysics.DT)
	_check(late.items.things.size() == 2, "assento, item e caixa que não existem não entram")
	news = [[1, 0, K.BOWL, 0, 1, NAN, 0.0, 0.0, 0.0]]
	_check(KartNet.unpack_news(KartNet.pack_news(news)).is_empty() and KartNet.unpack_news(PackedByteArray([1, 2, 3])).is_empty(), "nem número que não é número, nem pacote cortado")
	for n in 200:
		late.items.heard.append([KartItems.News.LAUNCH, 1, K.DOMINO, 1, n, 0.0, 9.0, 0.0, 0.0])
	late.run(KartPhysics.DT)
	_check(late.items.things.size() == KartItems.THINGS_MAX, "e a pista não enche sem fim")


func _open(track: String, race_seed: int, with_items := true) -> Node3D:
	var scene: Node3D = load("res://scenes/kart_match.tscn").instantiate()
	scene.track = track
	scene.autopilot = true
	scene.level = 1
	scene.race_seed = race_seed
	scene.with_items = with_items
	root.add_child(scene)
	return scene


func _log_of(scene: Node3D) -> Log:
	scene._items_view.free()
	var log := Log.new(scene.items, scene.curve, scene.karts, scene._paint)
	scene._items_view = log
	scene.add_child(log)
	return log


func _race(track: String) -> void:
	print("uma corrida com itens: %s" % track)
	var scene := _open(track, 1)
	await process_frame
	var log := _log_of(scene)
	var race: KartRace = scene.race
	var rows := KartItems.rows(scene.curve, scene.hazards)
	_check(rows.size() == roundi(race.length / KartItems.ROW_EVERY) and scene.items.boxes.size() == rows.size() * KartItems.BOX_SPOTS.size(), "%d fileiras em %.0f m" % [rows.size(), race.length])
	var bends := rows.map(func(at: float) -> float: return rad_to_deg(KartBot._bend(scene.curve, at - 8.0, 20.0)))
	_check(bends.max() < 25.0, "fora das curvas (a pista vira no máximo %.0f° nelas)" % bends.max())
	var stopped: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	var worst := 0.0
	var helped := false
	while race.time < RACE_LIMIT and not range(6).all(race.finished):
		await physics_frame
		for i in 6:
			helped = helped or (race.time > 0.0 and scene.karts[i].physics.top_scale != scene.bots[i].top_speed())
			stopped[i] = stopped[i] + KartPhysics.DT if race.time > 0.0 and not race.finished(i) and absf(scene.karts[i].physics.speed) < 0.5 else 0.0
			worst = maxf(worst, stopped[i])
	_check(range(6).all(race.finished), "os seis chegam, em %.0f s" % race.time)
	_check(worst <= 3.0, "ninguém fica parado mais de 3 s (%.1f)" % worst)
	_check(not helped, "quem está atrás só tem a ajuda dos itens")
	var last := {}
	var closest := INF
	var hits := 0
	var used := {}
	for event in log.seen:
		if event[0] == &"use":
			used[event[2]] = used.get(event[2], 0) + 1
		elif event[0] == &"hit":
			hits += 1
			closest = minf(closest, event[4] - last.get(event[1], -INF))
			last[event[1]] = event[4]
	# Um tick de folga: depois da Carta +4 a proteção é de 2 s exatos, e a soma dos ticks arredonda.
	_check(hits > 3 and closest >= KartItems.CARD_TIME - KartPhysics.DT, "%d golpes, e ninguém leva dois em menos de 2 s (%.1f)" % [hits, closest])
	_check(used.size() >= 6, "os bots usam: %s" % ", ".join(used.keys().map(func(kind: int) -> String: return "%s %d" % [KartItems.LABELS[kind], used[kind]])))
	scene.queue_free()
	await process_frame


func _worth(track: String, race_seed: int, only: PackedStringArray) -> void:
	var base := await _stretch(track, race_seed, KartItems.NONE, 1)
	_check(await _stretch(track, race_seed, KartItems.NONE, 1) == base, "sem item, a mesma corrida duas vezes")
	for kind: int in [K.COFFEE, K.DOMINO, K.BOWL, K.CARD, K.EIGHT, K.PAWN]:
		for place in range(1, 7):
			if KartItems.weight(kind, place, 6) == 0 or not (only.is_empty() or KartItems.NAMES[kind] in only):
				continue
			var with := await _stretch(track, race_seed, kind, place)
			var user: int = with[0]
			var gains := range(6).map(func(i: int) -> float: return (with[1][i] - base[1][i]) / KartPhysics.MAX_SPEED)
			var others: float = (gains.reduce(func(a: float, b: float) -> float: return a + b) - gains[user]) / 5.0
			print("RENDE %d %d %d %.3f %.3f %d" % [kind, place, KartItems.weight(kind, place, 6), gains[user], -others, base[2].find(user) - with[2].find(user)])


## Corre até [constant WORTH_UNTIL] com `kind` na mão de quem está em `place` aos
## [constant GIVE_AT], que o usa quando quiser. Devolve quem foi, a distância de cada um e
## a ordem.
func _stretch(track: String, race_seed: int, kind: int, place: int) -> Array:
	var scene := _open(track, race_seed)
	await process_frame
	for box: KartItems.Box in scene.items.boxes:
		box.wait = INF
	var race: KartRace = scene.race
	var user := -1
	while race.time < WORTH_UNTIL:
		await physics_frame
		if user < 0 and race.time >= GIVE_AT:
			user = race.order()[place - 1]
			scene.items.held[user] = kind
	var result := [user, race.racers.map(func(racer: KartRace.Racer) -> float: return racer.distance), race.order()]
	scene.queue_free()
	await process_frame
	return result


func _chaos(track: String, first: int, races: int, with_items: bool) -> void:
	var won := 0
	var used := {}
	var hits := {}
	var blocks := {}
	for race_seed in range(first, first + races):
		var scene := _open(track, race_seed, with_items)
		await process_frame
		var log := _log_of(scene) if with_items else null
		var race: KartRace = scene.race
		var leader := -1
		while race.time < RACE_LIMIT and not range(6).all(race.finished):
			await physics_frame
			if leader < 0:
				var first_now := race.order()[0]
				if race.racers[first_now].distance > race.length * (1.0 + race.laps * 0.5):
					leader = first_now
		won += int(race.order()[0] == leader)
		for event: Array in log.seen if log != null else []:
			var count: Dictionary = {&"use": used, &"hit": hits, &"block": blocks}.get(event[0], {})
			var label: String = "azar" if event[2] == KartItems.NONE else KartItems.LABELS[event[2]]
			count[label] = count.get(label, 0) + 1
		scene.queue_free()
		await process_frame
	print("CAOS %s: quem liderava na metade venceu %d de %d; usados %s; golpes %s; a Torre segurou %s" % [track, won, races, used, hits, blocks])


func _check(condition: bool, label: String) -> void:
	if condition:
		print("  ok  ", label)
	else:
		_failures += 1
		printerr("  FALHOU  ", label)
