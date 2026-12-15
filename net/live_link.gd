class_name LiveLink
extends Node

## A sessão deste aparelho no canal UDP (`live/`, o servidor em Go).
##
## Entra com o bilhete que o relay mandou, prova o endereço, mantém a sessão viva
## e diz quem da sala também está no canal. Não decide nada sobre o jogo: quem
## usa é o `Net` (`send_live`), que manda pelo relay quando isto não basta.
##
## O formato dos pacotes está em `live/server.go`.

signal received(seat: int, kind: int, stamp: int, body: PackedByteArray)

const HELLO := 1
const WELCOME := 2
const PING := 3
const PONG := 4
const DATA := 5

## Entrando, o pedido se repete até a resposta.
const HELLO_EVERY := 250
const PING_EVERY := 500
## Sem resposta há tanto tempo, o canal não serve, e o `Net` usa o relay.
const STALE_AFTER := 1500
## Sem resposta há mais tempo, o servidor pode ter voltado sem a sessão: entra de
## novo com o mesmo bilhete, que vale enquanto a sala existir.
const REJOIN_AFTER := 3000
const AUDIENCE := 255

var _udp := PacketPeerUDP.new()
var _ticket := PackedByteArray()
var _session := PackedByteArray()
var _proof := PackedByteArray()
var _proved := false
var _last_pong := -1_000_000
var _next_send := 0
var _seats := 0
var _audience := 0


## `ticket` vem em base64 de URL, como o relay manda.
func open(host: String, port: int, ticket: String) -> void:
	var text := ticket.replace("-", "+").replace("_", "/")
	_ticket = Marshalls.base64_to_raw(text + "=".repeat((4 - text.length() % 4) % 4))
	_udp.close()
	_udp.connect_to_host(host, port)
	_session = PackedByteArray()
	_proved = false
	_next_send = 0


func close() -> void:
	_udp.close()
	_ticket = PackedByteArray()


## O canal responde agora, com este endereço provado.
func working() -> bool:
	return _proved and Time.get_ticks_msec() - _last_pong < STALE_AFTER


## Quem da sala está no canal, pela última resposta: o assento `seat` (ou a
## plateia inteira, com `AUDIENCE`) recebe o que vai por aqui.
func reaches(seat: int, watchers: int) -> bool:
	if seat == AUDIENCE:
		return _audience >= watchers
	return _seats & (1 << seat) != 0


func send(kind: int, stamp: int, body: PackedByteArray) -> void:
	if not working():
		return
	var head := PackedByteArray([DATA])
	head.append_array(_session)
	head.append_array(PackedByteArray([kind, 0, 0, 0, 0]))
	head.encode_u32(10, stamp)
	head.append_array(body)
	_udp.put_packet(head)


func _process(_delta: float) -> void:
	if _ticket.is_empty():
		return
	while _udp.get_available_packet_count() > 0:
		_read(_udp.get_packet())
	var now := Time.get_ticks_msec()
	if not _session.is_empty() and now - _last_pong > REJOIN_AFTER:
		_session = PackedByteArray()
		_proved = false
	if now < _next_send:
		return
	if _session.is_empty():
		_next_send = now + HELLO_EVERY
		_udp.put_packet(PackedByteArray([HELLO]) + _ticket)
	else:
		_ping()


func _read(packet: PackedByteArray) -> void:
	if packet.is_empty():
		return
	match packet[0]:
		WELCOME:
			if packet.size() == 17:
				_session = packet.slice(1, 9)
				_proof = packet.slice(9, 17)
				# Conta como resposta: é daqui que corre a espera para entrar de novo.
				_last_pong = Time.get_ticks_msec()
				_ping()
		PONG:
			if packet.size() != 15:
				return
			_last_pong = Time.get_ticks_msec()
			_seats = packet[13]
			_audience = packet[14]
			var proof := packet.slice(1, 9)
			if proof == _proof:
				_proved = true
			else:
				# Endereço novo (do Wi-Fi para o 4G): a prova dele volta na hora.
				_proof = proof
				_proved = false
				_ping()
		DATA:
			if packet.size() >= 7:
				received.emit(packet[1], packet[2], packet.decode_u32(3), packet.slice(7))


func _ping() -> void:
	# O "relógio" do protocolo vai zerado: o servidor só o devolve.
	_next_send = Time.get_ticks_msec() + PING_EVERY
	_udp.put_packet(PackedByteArray([PING]) + _session + _proof + PackedByteArray([0, 0, 0, 0]))
