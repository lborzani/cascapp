extends SceneTree

## Uma partida de truco em rede, quatro `net_link.gd` no mesmo processo.
##
##   cd relay && npm start
##   CHESS_RELAY_URL=ws://127.0.0.1:8080/ws godot --headless --path . --script res://tests/truco_net_smoke.gd
##
## O que viaja no truco é a semente (em `Net.option`) e os lances `[kind, card]`.
## Este teste vai além de um lance: os quatro aparelhos jogam **vários** — cada um
## só na própria vez, os outros conferem pelas regras locais e aplicam —, passando
## por pedidos de truco, respostas e mãos novas, que é onde a vez muda de dono sem
## carta nenhuma ir à mesa. No fim, as quatro cópias têm de ser a mesma partida.

const NetLink := preload("res://autoload/net_link.gd")
const FakeBle := preload("res://tests/fake_ble.gd")
const CODE := "TRUCO4"
const SEATS := 4
const MOVES := 40
const TIMEOUT_SECONDS := 40.0
const SEED := 0x7C0C0

var _links: Array[Node] = []
var _url := ""
var _air := {}
var _failures := 0
var _elapsed := 0.0
var _phase := 0
var _rules := TrucoRules.new()
var _states := {}
var _ready_seats := {}
var _options := {}
var _sent := 0
var _bad_sender := 0
var _kinds := {}
## Por aparelho, os sinais recebidos: `[assento, id]`.
var _signals := {}
var _signal_sent_at := 0.0
var _second_signal := true


func _initialize() -> void:
	_url = OS.get_environment("CHESS_RELAY_URL")
	if _url.is_empty():
		print("CHESS_RELAY_URL não definida — pulando o teste do truco em rede.")
		quit(0)
	_rules.seats = SEATS


func _host_option() -> int:
	return (SEED & 0x3FFFFFFF) | 1


func _spawn(index: int) -> Node:
	var branch := Node.new()
	branch.name = "Seat%d" % index
	root.add_child(branch)
	set_multiplayer(SceneMultiplayer.new(), NodePath("/root/Seat%d" % index))
	var link := NetLink.new()
	link.name = "Net"
	var bridge := RelayBridge.new()
	bridge.name = "RelayBridge"
	bridge.url = _url
	FakeBle.wire(bridge, _url, _air)
	link.add_child(bridge)
	branch.add_child(link)
	# Quem abre começa assim que a mesa enche; `start_table` recusa antes disso.
	bridge.peer_present.connect(func(_seat: int): link.start_table())
	link.table_ready.connect(func(_seats: int):
		_ready_seats[index] = true
		_options[index] = link.option
	)
	link.move_received.connect(func(data: Dictionary): _apply(index, data))
	_signals[index] = []
	link.truco_signal_received.connect(func(seat: int, id: int): _signals[index].append([seat, id]))
	_links.append(link)
	return link


## O lance recebido, com o remetente conferido como `truco_match.gd` confere.
func _apply(index: int, data: Dictionary) -> void:
	var state: MatchState = _states[index]
	if int(data.get("seat", -1)) != TrucoRules.turn_of(state):
		_bad_sender += 1
	var move := _rules.validate(state, PackedInt32Array(data.get("p", [])))
	if move == null:
		_failures += 1
		printerr("  FAIL o assento %d recusou um lance legal: %s" % [index, data.get("p")])
		return
	_rules.apply_move(state, move)


func _process(delta: float) -> bool:
	_elapsed += delta
	if _elapsed > TIMEOUT_SECONDS:
		printerr("Tempo esgotado na fase %d — o relay está rodando em %s?" % [_phase, _url])
		quit(1)
		return true
	match _phase:
		0:
			var host := _spawn(0)
			host.option = _host_option()
			host.host_relay(&"truco", CODE, false, SEATS)
			_phase = 1
		1:
			if _bridge(0).state() == RelayBridge.State.WAITING:
				_spawn(1).join_relay(CODE, &"truco")
				_phase = 2
		2:
			if _bridge(1).seat() == 1:
				_spawn(2).join_relay(CODE, &"truco")
				_phase = 3
		3:
			if _bridge(2).seat() == 2:
				_spawn(3).join_relay(CODE, &"truco")
				_phase = 4
		4:
			if _ready_seats.size() == SEATS:
				for index in SEATS:
					# A mesma conta de `Game.truco_seed_of`, que este teste roda sem o autoload.
					_rules.match_seed = (int(_options[index]) & 0x3FFFFFFF) | 1
					_states[index] = _rules.initial_state()
				_phase = 5
		5:
			# Todos alcançaram o último lance: quem tem a vez joga o próximo.
			for index in SEATS:
				if _states[index].ply != _sent:
					return false
			var game_over := _rules.winner(_states[0]) >= 0
			if _sent >= MOVES or game_over:
				# Sinais: um de verdade, um bot falso (o 1 não dirige bots e não há
				# bot) e um índice que não é número. Só o primeiro pode chegar.
				_links[0].send_truco_signal(0)
				_second_signal = _links[0].send_truco_signal(1)
				_links[1]._send({"t": "sinal", "g": 2, "b": 3})
				_links[2]._send({"t": "sinal", "g": "x"})
				_signal_sent_at = _elapsed
				_phase = 6
				return false
			var owner := TrucoRules.turn_of(_states[0])
			var state: MatchState = _states[owner]
			var move := _rules.best_move(state, _rules.generate_moves(state), 0.3)
			_kinds[TrucoRules.kind_of(move)] = true
			var ply := state.ply
			_rules.apply_move(state, move)
			_links[owner].send_move({"p": move.path, "pr": 0}, ply)
			_sent += 1
		6:
			if _elapsed - _signal_sent_at >= 1.5:
				_report()
				return true
	return false


func _bridge(index: int) -> RelayBridge:
	return _links[index].get_node("RelayBridge") as RelayBridge


func _snapshot(state: MatchState) -> Array:
	var all := [TrucoRules.hand_number(state), state.meta[TrucoRules.SCORE], TrucoRules.vira_of(state), TrucoRules.turn_of(state)]
	for seat in SEATS:
		all.append(TrucoRules.hand_of(state, seat))
	all.append(TrucoRules.table_of(state))
	return all


func _report() -> void:
	print("Truco em rede (%s)" % _url)
	for index in range(1, SEATS):
		_check(_options.get(index, -1) == _host_option(), "o assento %d recebeu a semente do anfitrião" % index)
	var seats := []
	for link in _links:
		seats.append(link.local_seat)
	_check(seats == [0, 1, 2, 3], "cada aparelho é um assento diferente")
	_check(_sent > 0, "foram jogados %d lances, cada um do seu dono" % _sent)
	_check(_kinds.has(TrucoRules.PLAY), "cartas foram jogadas")
	var first := _snapshot(_states[0])
	for index in range(1, SEATS):
		_check(_snapshot(_states[index]) == first, "o assento %d chegou à mesma partida (mãos, placar, vira, vez)" % index)
	_check(_bad_sender == 0, "todo lance chegou carimbado com o assento da vez")
	_check(_signals[0].is_empty(), "quem fez o sinal não o recebe de volta")
	for index in range(1, SEATS):
		_check(_signals[index] == [[0, 0]], "o assento %d recebeu só o sinal de verdade: %s" % [index, _signals[index]])
	_check(not _second_signal, "o segundo sinal seguido espera")
	_check(TrucoRules.hand_number(_states[0]) >= 1, "a partida passou de uma mão para outra")
	for link in _links:
		link.leave()
	if _failures == 0:
		print("OK — truco em rede funcionando.")
	else:
		printerr("%d teste(s) falharam." % _failures)
	quit(1 if _failures > 0 else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   %s" % label)
	else:
		_failures += 1
		printerr("  FAIL %s" % label)
