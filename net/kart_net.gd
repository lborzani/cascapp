class_name KartNet
extends RefCounted

## O kart pela rede: a pose de cada um num pacote curto e, do outro lado, onde ele
## está agora.
##
## Cada aparelho calcula os próprios karts (o do jogador e, num deles, os dos bots)
## e manda a pose de todos num pacote só, [constant EVERY] ticks de um para o outro.
## Quem recebe guarda num [LiveBuffer] por kart e lê com [method sample].
##
## O buffer mostra o passado, e numa corrida lado a lado isso faria cada um se ver na
## frente. Por isso a pose lida anda para a frente, no rumo em que ia, o tanto que o
## buffer atrasa.
##
## Sem nó e sem relógio: quem usa passa o `now`, e a prova também.

## Os `kind` do canal (`Net.send_live`): as poses, "carreguei a pista", a largada e o que
## aconteceu com os itens (`KartItems.news`).
const POSE := 3
const LOADED := 4
const GO := 5
const ITEMS := 6

## Ticks entre dois pacotes: 15 por segundo, longe do teto de 40 do relay.
const EVERY := 4
const SIZE := 31
## As notícias dos itens saem na hora, mas nunca a menos ticks que isto da anterior: com as
## poses, 25 mensagens por segundo no pior caso.
const NEWS_EVERY := 6
const NEWS_SIZE := 24
## Na largada, o que está na pista leva também a idade, o pavio e o alvo.
const THING_SIZE := NEWS_SIZE + 8
## O quanto a pose pode andar para a frente do que chegou (s).
const LEAD_MAX := 0.25
## Mais depressa que isto ninguém anda: a rainha com turbo e a melhor peça de máxima.
const TOP_SPEED := KartPhysics.BOOST_SPEED * KartPhysics.QUEEN_SCALE * 1.05
## O carimbo leva a corrida nos bits de cima: a pose atrasada da anterior não entra
## na revanche.
const RACE_SHIFT := 24

var _buffers: Array[LiveBuffer] = []


func _init(count: int) -> void:
	for i in count:
		_buffers.append(LiveBuffer.new())


## O carimbo do pacote do tick `tick` da corrida `number`.
static func stamp(number: int, tick: int) -> int:
	return ((number & 0xFF) << RACE_SHIFT) | (tick & 0xFFFFFF)


## A pose do kart `i`: 31 bytes. O último é dos itens: o da mão e o que o kart sente.
static func pack(i: int, kart: Kart, racer: KartRace.Racer, items: KartItems = null) -> PackedByteArray:
	var p := kart.physics
	var body := PackedByteArray()
	body.resize(SIZE)
	body[0] = i
	body[1] = (p.drift_dir + 1) | (p.charge_level() << 2) | (int(p.boost_time > 0.0) << 4)
	var at := kart.global_position
	body.encode_float(2, at.x)
	body.encode_float(6, at.y)
	body.encode_float(10, at.z)
	body.encode_s16(14, roundi(wrapf(p.yaw, -PI, PI) / PI * 32767.0))
	body.encode_half(16, p.speed)
	body.encode_s8(18, roundi(clampf(p.slip, -1.0, 1.0) * 127.0))
	body.encode_s8(19, roundi(clampf(kart.steer, -1.0, 1.0) * 127.0))
	body[20] = racer.lap
	body[21] = racer.next
	body.encode_float(22, racer.distance)
	body.encode_float(26, racer.finish)
	if items != null:
		body[30] = ((items.held[i] + 1) | (int(items.shield[i] > 0.0) << 4) | (int(p.spin_time > 0.0) << 5)
			| (int(p.slow_time > 0.0) << 6) | (int(p.queen_time > 0.0) << 7))
	return body


## As poses de um pacote, ou vazio se ele não presta: vem de fora, e um número que
## não é número derrubaria a câmera e a física.
static func unpack(body: PackedByteArray) -> Array[Dictionary]:
	var poses: Array[Dictionary] = []
	if body.is_empty() or body.size() % SIZE != 0:
		return poses
	for from in range(0, body.size(), SIZE):
		var at := Vector3(body.decode_float(from + 2), body.decode_float(from + 6), body.decode_float(from + 10))
		var speed := body.decode_half(from + 16)
		var distance := body.decode_float(from + 22)
		var finish := body.decode_float(from + 26)
		if not (at.is_finite() and is_finite(speed) and is_finite(distance) and is_finite(finish)):
			return []
		var flags := body[from + 1]
		var state := body[from + 30]
		poses.append({
			"seat": body[from],
			"at": at,
			"yaw": body.decode_s16(from + 14) / 32767.0 * PI,
			"speed": clampf(speed, -KartPhysics.REVERSE_SPEED, TOP_SPEED),
			"slip": body.decode_s8(from + 18) / 127.0,
			"steer": body.decode_s8(from + 19) / 127.0,
			"drift": clampi((flags & 3) - 1, -1, 1),
			"charge": (flags >> 2) & 3,
			"boost": flags & 16 != 0,
			"lap": body[from + 20],
			"next": body[from + 21],
			"distance": distance,
			# Nos mesmos centésimos de quem mandou: o número perde casas no caminho.
			"finish": snappedf(finish, 0.01),
			"held": mini((state & 15) - 1, KartItems.Kind.size() - 1),
			"shield": state & 16 != 0,
			"spin": state & 32 != 0,
			"slow": state & 64 != 0,
			"queen": state & 128 != 0,
		})
	return poses


## O que aconteceu com os itens, 24 bytes por acontecimento (`KartItems.news`).
static func pack_news(news: Array[Array]) -> PackedByteArray:
	var body := PackedByteArray()
	for record in news:
		body.append_array(_record(record))
	return body


static func _record(record: Array) -> PackedByteArray:
	var body := PackedByteArray()
	body.resize(NEWS_SIZE)
	for k in 4:
		body[k] = record[k]
	body.encode_u32(4, record[4])
	for k in 4:
		body.encode_float(8 + k * 4, record[5 + k])
	return body


## Vazio se o pacote não presta.
static func unpack_news(body: PackedByteArray) -> Array[Array]:
	var news: Array[Array] = []
	if body.size() % NEWS_SIZE != 0:
		return news
	for from in range(0, body.size(), NEWS_SIZE):
		var path := range(4).map(func(k: int) -> float: return body.decode_float(from + 8 + k * 4))
		if not path.all(is_finite):
			return []
		news.append([body[from], body[from + 1], body[from + 2], body[from + 3], body.decode_u32(from + 4)] + path)
	return news


## As caixas e o que está na pista agora, para quem entra no meio da corrida.
static func pack_items(items: KartItems) -> PackedByteArray:
	var body := PackedByteArray()
	for box in items.boxes:
		body.append(roundi(box.wait / KartItems.BOX_BACK * 255.0))
	for thing in items.things:
		var one := _record([0, thing.owner, thing.kind, thing.target + 1, thing.id, thing.from, thing.side, thing.pace, thing.aside])
		one.append_array(PackedFloat32Array([thing.age, thing.fuse]).to_byte_array())
		body.append_array(one)
	return body


## Deixa em `items` as caixas e o que está na pista como outro aparelho os vê.
static func take_items(items: KartItems, body: PackedByteArray) -> void:
	var count := items.boxes.size()
	if body.size() < count or (body.size() - count) % THING_SIZE != 0:
		return
	for k in count:
		items.boxes[k].wait = body[k] / 255.0 * KartItems.BOX_BACK
	items.things.clear()
	# O que chegou antes já está contado aqui.
	items.heard.clear()
	for from in range(count, body.size(), THING_SIZE):
		var known := unpack_news(body.slice(from, from + NEWS_SIZE))
		var times := body.slice(from + NEWS_SIZE, from + THING_SIZE).to_float32_array()
		if known.is_empty() or not (is_finite(times[0]) and is_finite(times[1])):
			continue
		var record: Array = known[0]
		if maxi(record[1], record[3] - 1) >= items.held.size() or not record[2] in KartItems.THROWN:
			continue
		var thing := items.put(record[4], record[2], record[1], record.slice(5))
		thing.target = record[3] - 1
		thing.age = times[0]
		thing.fuse = times[1]


## Guarda a pose do kart dela, carimbada com o tick de quem mandou.
func push(pose: Dictionary, tick: int, now: float) -> void:
	_buffers[pose["seat"]].push(tick * KartPhysics.DT, pose, now)


## Esquece o que chegou do kart `i`: outro aparelho passou a mandar nele, com outro
## relógio.
func forget(i: int) -> void:
	_buffers[i] = LiveBuffer.new()


## Onde o kart `i` está em `now`, ou vazio se nada chegou dele. `ahead` é quanto ele
## andou além do que chegou (m).
func sample(i: int, now: float) -> Dictionary:
	var pair := _buffers[i].at(now)
	if pair.is_empty():
		return {}
	var from: Dictionary = pair[0]
	var to: Dictionary = pair[1]
	var f: float = pair[2]
	var pose := (to if f > 0.0 else from).duplicate()
	pose["at"] = (from["at"] as Vector3).lerp(to["at"], f)
	pose["yaw"] = lerp_angle(from["yaw"], to["yaw"], f)
	for key: String in ["speed", "slip", "steer", "distance"]:
		pose[key] = lerpf(from[key], to[key], f)
	var ahead: float = pose["speed"] * clampf(_buffers[i].delay(), 0.0, LEAD_MAX)
	var travel: float = pose["yaw"] - pose["slip"]
	pose["at"] += Vector3(-sin(travel), 0.0, -cos(travel)) * ahead
	pose["distance"] += ahead
	pose["ahead"] = ahead
	return pose
