extends SceneTree

## Duas partidas de sinuca em rede, do começo ao fim, dois `net_link.gd` no mesmo
## processo: a Bola 8 e o mata-mata.
##
##   cd relay && npm start
##   CHESS_RELAY_URL=ws://127.0.0.1:8080/ws godot --headless --path . --script res://tests/pool_net_smoke.gd
##
## Na sinuca só a tacada viaja, e cada aparelho refaz a física. O teste prova que
## as duas mesas terminam iguais, bola por bola, e que continuam iguais quando a
## rede cai com uma tacada no ar: ela se perde, e volta pelo histórico, como em
## `table_match.gd`. Cai uma vez cada lado.
##
## No fim, a versão antiga: quem recebe um convite sem o carimbo das regras não
## entra, e o convite novo é "Código incorreto" para quem não conhece o carimbo.

const NetLink := preload("res://autoload/net_link.gd")
const FakeBle := preload("res://tests/fake_ble.gd")
const CODES := ["PULNT8", "PULNTM"]
const FORMATS := [PoolRules.Format.EIGHT_BALL, PoolRules.Format.KNOCKOUT]
const NAMES := ["Bola 8", "mata-mata"]
const TIMEOUT_SECONDS := 100.0
## Em que tacada cada lado cai: a tacada sai com a rede já no chão.
const DROPS := {4: 0, 7: 1}

var _url := ""
var _air := {}
var _failures := 0
var _elapsed := 0.0
var _game := 0
var _phase := 0
var _links: Array[Node] = []
var _rules: Array[PoolRules] = []
var _states: Array[MatchState] = []
var _begun := {}
var _restored := 0
var _dropped := {}
var _rng := RandomNumberGenerator.new()


func _initialize() -> void:
	_url = OS.get_environment("CHESS_RELAY_URL")
	if _url.is_empty():
		print("CHESS_RELAY_URL não definida — pulando o teste da sinuca em rede.")
		print("  cd relay && npm start")
		print("  CHESS_RELAY_URL=ws://127.0.0.1:8080/ws godot --headless --path . --script res://tests/pool_net_smoke.gd")
		quit(0)
	_rng.seed = 8


func _spawn(seat: int) -> Node:
	var branch := Node.new()
	branch.name = "Seat%d_%d" % [_game, seat]
	root.add_child(branch)
	set_multiplayer(SceneMultiplayer.new(), branch.get_path())
	var link := NetLink.new()
	link.name = "Net"
	var bridge := RelayBridge.new()
	bridge.name = "RelayBridge"
	bridge.url = _url
	FakeBle.wire(bridge, _url, _air)
	link.add_child(bridge)
	branch.add_child(link)
	bridge.peer_present.connect(func(_seat: int): link.start_table())
	link.opponent_joined.connect(func(_side: int): _begin(seat))
	link.move_received.connect(func(data: Dictionary): _apply(seat, data))
	link.link_restored.connect(func():
		_restored += 1
		link.send_sync(_states[seat].history))
	link.sync_received.connect(func(moves: Array, _clocks: Array): _adopt(seat, moves))
	_links.append(link)
	return link


func _begin(seat: int) -> void:
	# O formato vem do convite, como na partida.
	_rules[seat].format = _links[seat].option
	_states[seat] = _rules[seat].initial_state()
	_begun[seat] = true


func _apply(seat: int, data: Dictionary) -> void:
	var state := _states[seat]
	# Um lance adiantado é o que vem depois do que se perdeu: o histórico traz os dois.
	if int(data["n"]) != state.ply:
		return
	var move := _rules[seat].validate(state, PackedInt32Array(data["p"]))
	_check(move != null and int(data["seat"]) == PoolRules.turn_of(state), "tacada %d aceita no assento %d" % [state.ply, seat], true)
	if move != null:
		_rules[seat].apply_move(state, move)


## O histórico de quem ficou à frente, refeito do começo.
func _adopt(seat: int, moves: Array) -> void:
	if not _links[seat].sync_is_news(moves, _states[seat].history):
		return
	var state := _rules[seat].initial_state()
	for data: Dictionary in moves:
		var move := _rules[seat].validate(state, Move.from_dict(data).path)
		_check(move != null, "o histórico passa nas regras do assento %d" % seat, true)
		if move == null:
			return
		_rules[seat].apply_move(state, move)
	_states[seat] = state


func _process(delta: float) -> bool:
	_elapsed += delta
	if _elapsed > TIMEOUT_SECONDS:
		printerr("Tempo esgotado na fase %d da partida %d — o relay está rodando em %s?" % [_phase, _game, _url])
		quit(1)
		return true
	match _phase:
		0:
			_links.clear()
			_begun = {}
			_dropped = {}
			_restored = 0
			_rules = [PoolRules.new(), PoolRules.new()]
			_states = [null, null]
			var host := _spawn(0)
			host.option = FORMATS[_game]
			host.host_relay(&"pool", CODES[_game])
			_phase = 1
		1:
			if _bridge(0).state() == RelayBridge.State.WAITING:
				_spawn(1).join_relay(CODES[_game], &"pool")
				_phase = 2
		2:
			if _begun.size() == 2:
				_phase = 3
		3:
			# Uma tacada por vez, e a próxima só com as duas mesas no mesmo ponto.
			if not _links.all(func(link: Node) -> bool: return link.connected) or _states[0].ply != _states[1].ply:
				return false
			if PoolRules.winner_of(_states[0]) != -1 or _states[0].ply > 200:
				_report()
				return _next_game()
			_shoot()
	return false


func _shoot() -> void:
	var seat := PoolRules.turn_of(_states[0])
	var state := _states[seat]
	var ply := state.ply
	var move := _rules[seat].validate(state, PoolBot.choose(state, 1, _rng).path)
	if DROPS.has(ply) and not _dropped.has(ply):
		_dropped[ply] = true
		_bridge(seat if DROPS[ply] == 0 else 1 - seat)._drop("queda de teste.")
	_rules[seat].apply_move(state, move)
	_links[seat].send_move({"p": move.path, "pr": 0}, ply)


func _report() -> void:
	print("%s em rede (%s): %d lances" % [NAMES[_game], _url, _states[0].ply])
	for seat in 2:
		_equals(_rules[seat].format, FORMATS[_game], "o assento %d joga o formato do convite" % seat)
	_check(PoolRules.winner_of(_states[0]) != -1, "a partida chegou ao fim")
	_equals(_dropped.size(), DROPS.size(), "a rede caiu uma vez de cada lado")
	_check(_restored >= DROPS.size(), "e voltou")
	_equals(_states[1].history, _states[0].history, "os dois têm os mesmos lances")
	_equals(_states[1].meta, _states[0].meta, "e a mesma mesa, bola por bola")

	# A versão antiga de cada lado do convite.
	var guest: Node = _links[1]
	var refusals: Array[String] = []
	guest.join_failed.connect(func(reason: String): refusals.append(reason))
	var invite: Dictionary = _links[0]._welcome()
	_check(str(invite["code"]) != CODES[_game], "a versão antiga não aceita o convite novo")
	invite["code"] = CODES[_game]
	guest._on_welcome(invite)
	_equals(refusals, ["Os dois aparelhos precisam da mesma versão do app."] as Array[String], "e a nova recusa o convite antigo")
	for link in _links:
		link.leave()


func _next_game() -> bool:
	_game += 1
	_phase = 0
	if _game < FORMATS.size():
		return false
	if _failures == 0:
		print("OK — sinuca em rede funcionando.")
	else:
		printerr("%d teste(s) falharam." % _failures)
	quit(1 if _failures > 0 else 0)
	return true


func _bridge(seat: int) -> RelayBridge:
	return _links[seat].get_node("RelayBridge") as RelayBridge


func _equals(actual: Variant, expected: Variant, label: String) -> void:
	_check(actual == expected, label if actual == expected else "%s (esperado %s, obtido %s)" % [label, expected, actual])


func _check(condition: bool, label: String, quiet := false) -> void:
	if not condition:
		_failures += 1
		printerr("  FAIL %s" % label)
	elif not quiet:
		print("  ok   %s" % label)
