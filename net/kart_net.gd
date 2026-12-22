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

## Os `kind` do canal (`Net.send_live`): as poses, "carreguei a pista" e a largada.
const POSE := 3
const LOADED := 4
const GO := 5

## Ticks entre dois pacotes: 15 por segundo, longe do teto de 40 do relay.
const EVERY := 4
const SIZE := 30
## O quanto a pose pode andar para a frente do que chegou (s).
const LEAD_MAX := 0.25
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


## A pose do kart `i`: 30 bytes.
static func pack(i: int, kart: Kart, racer: KartRace.Racer) -> PackedByteArray:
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
		poses.append({
			"seat": body[from],
			"at": at,
			"yaw": body.decode_s16(from + 14) / 32767.0 * PI,
			"speed": clampf(speed, -KartPhysics.REVERSE_SPEED, KartPhysics.BOOST_SPEED * 1.2),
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
		})
	return poses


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
