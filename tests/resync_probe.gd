extends Node

## A volta da rede no meio da partida, em todas as cenas com lances, contra uma
## ponte de mentira que só anota o que sai.
##
##   godot --headless --path . res://tests/resync_probe.tscn
##
## - **quem volta manda o histórico**, e quem recebe um mais curto que o seu
##   responde: o mais curto é o pedido de quem perdeu um lance;
## - **um histórico mais curto não volta a mesa atrás**;
## - **o lance final que chega pelo histórico acaba a partida** na tela também;
## - **na Metrópole**, um lance adiantado pede o que falta, um histórico no meio da
##   animação não aplica o lance duas vezes, e a carta de quem saiu é tirada;
## - **na batalha naval**, quem reabre o app encontra a frota que tinha confirmado;
## - **a cadeira de quem sai vira máquina e volta a ser dele**, com o aviso certo;
## - **quem volta para uma mesa vazia não espera para sempre**.

const NetLink := preload("res://autoload/net_link.gd")

## A ponte que não fala com ninguém.
class Wire extends RelayBridge:
	var sent: Array[Dictionary] = []
	var seated_now := PackedInt32Array([0, 1, 2, 3])

	func send(message: Dictionary) -> void:
		sent.append(message)

	func present_seats() -> PackedInt32Array:
		return seated_now

	func is_configured() -> bool:
		return true

	func leave() -> void:
		pass

	func syncs() -> Array:
		return sent.filter(func(message: Dictionary) -> bool: return message.get("t") == "sync")


var _wire := Wire.new()
var _failures := 0


func _ready() -> void:
	seed(20261222)
	Net.add_child(_wire)
	Net._relay = _wire
	for game: Array in [
		[Game.UNO, 4, 5], [Game.LUDO, 4, 0], [Game.TRUCO, 4, 5], [Game.MONOPOLY, 4, 0],
		[Game.POOL, 2, 0], [Game.BOWLING, 2, 0], [Game.BATTLESHIP, 2, 0],
	]:
		await _probe_shorter_history(game[0], game[1], game[2])
	for game: Array in [[Game.UNO, 4, 5], [Game.LUDO, 4, 0], [Game.TRUCO, 4, 5], [Game.POOL, 2, 0]]:
		await _probe_final_by_history(game[0], game[1], game[2])
	for game: Array in [
		[Game.UNO, 5], [Game.LUDO, 0], [Game.TRUCO, 5], [Game.MONOPOLY, 0], [Game.BOWLING, 0],
	]:
		await _probe_seat_left_and_back(game[0], game[1])
	await _probe_monopoly_gap()
	await _probe_monopoly_history_mid_roll()
	await _probe_monopoly_card_of_who_left()
	await _probe_fleet_after_restart()
	await _probe_empty_pair()
	await _probe_empty_table()

	if _failures == 0:
		print("OK — a volta da rede fecha em todos os jogos.")
	else:
		printerr("%d teste(s) falharam." % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


## A cena de `id` em rede, vista do assento `seat`, com a partida já aberta.
func _open(id: StringName, seats: int, seat: int, option: int, fleets := true) -> Node:
	Game.mode = Game.Mode.ONLINE
	Game.game_id = id
	Net.game_id = id
	Net.seats = seats
	Net.local_seat = seat
	Game.local_seat = seat
	Net.local_side = Board.Side.WHITE if seat == 0 else Board.Side.BLACK
	Game.local_side = Net.local_side
	Net.bot_seats = PackedInt32Array()
	Net.option = option
	Net.connected = true
	Net._session_started = true
	var scene: Node = load(Game.match_scene(id)).instantiate()
	add_child(scene)
	await get_tree().process_frame
	if id == Game.BATTLESHIP and fleets:
		_place_fleets(scene)
		_wire.sent.clear()
	elif id != Game.BATTLESHIP:
		_wire.sent.clear()
	return scene


func _close(scene: Node) -> void:
	scene.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame


func _place_fleets(scene: Node) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	scene._draft = BattleshipRules.random_fleet(rng)
	scene._enemy_fleet = BattleshipRules.random_fleet(rng)
	BattleshipRules.set_fleet(scene._state, Game.local_side, scene._draft)
	BattleshipRules.set_fleet(scene._state, Board.opponent(Game.local_side), scene._enemy_fleet)


## Joga `count` lances direto nas regras, sem a tela: é o que "já aconteceu".
func _advance(rules: Ruleset, state: MatchState, count: int) -> void:
	for step in count:
		if rules is BowlingRules:
			# O arremesso vem da física, e não de uma lista de lances.
			rules.apply_move(state, BowlingRules.roll(0))
			continue
		var moves: Array[Move] = (
			(rules as LudoRules).moves_for(state, randi_range(1, 6)) if rules is LudoRules
			else rules.generate_moves(state)
		)
		if moves.is_empty():
			return
		var move: Move = moves[0]
		if rules is PoolRules:
			move = PoolBot.choose(state, 1)
		elif rules.has_method(&"best_move"):
			move = rules.call(&"best_move", state, moves)
		if rules.has_method(&"validate"):
			move = rules.call(&"validate", state, move.path)
		rules.apply_move(state, move)


func _probe_shorter_history(id: StringName, seats: int, option: int) -> void:
	print(id)
	var scene := await _open(id, seats, 1, option)
	_advance(scene._rules, scene._state, 3)
	var full: Array = scene._state.history.duplicate(true)
	_equals(full.size(), 3, "três lances jogados")

	Net.sync_received.emit(full.slice(0, 1), [])
	await get_tree().process_frame
	_equals(scene._state.ply, 3, "um histórico mais curto não volta a mesa atrás")
	_equals(_wire.syncs().size(), 1, "e recebe o nosso de resposta")
	if not _wire.syncs().is_empty():
		_equals((_wire.syncs()[0]["m"] as Array).size(), 3, "com todos os lances")

	_wire.sent.clear()
	Net.sync_received.emit(full, [])
	await get_tree().process_frame
	_equals(_wire.syncs().size(), 0, "um igual não gera resposta")

	Net.link_lost.emit()
	Net.link_restored.emit()
	await get_tree().process_frame
	_equals(_wire.syncs().size(), 1, "quem volta manda o histórico")
	await _close(scene)


func _probe_final_by_history(id: StringName, seats: int, option: int) -> void:
	print("%s: o fim pelo histórico" % id)
	var scene := await _open(id, seats, 1, option)
	var played: MatchState = scene._rules.initial_state()
	while scene._rules.outcome(played) == Ruleset.Outcome.ONGOING and played.ply < 3000:
		_advance(scene._rules, played, 1)
	_check(scene._rules.outcome(played) != Ruleset.Outcome.ONGOING, "a partida de teste acaba")
	Net.sync_received.emit(played.history, [])
	await get_tree().process_frame
	_equals(scene._state.ply, played.ply, "o histórico inteiro entra")
	var overlay: Control = scene._overlay if id == Game.POOL else scene.get_node("%Overlay")
	_check(overlay.visible, "e a tela de fim aparece")
	await _close(scene)


func _probe_seat_left_and_back(id: StringName, option: int) -> void:
	print("%s: a cadeira de quem sai" % id)
	var scene := await _open(id, 4, 1, option)
	var who: String = scene._seat_name(3)
	var machine := "Uma máquina" if id == Game.BOWLING else "Um bot"
	Net.link_lost.emit()
	_check(scene._link_down, "a queda congela a mesa")
	Net._drop_seat(3)
	_check(scene._is_bot(3), "a cadeira vira máquina")
	_check(not scene._link_down, "e a mesa descongela")
	_equals(scene._banner._message, "%s saiu. %s joga até a volta." % [who, machine], "com o nome de gente")
	Net._release_bot_seat(3)
	_check(not scene._is_bot(3), "quem volta retoma a cadeira")
	_equals(
		scene._banner._message,
		"%s assumiu o lugar %s." % [who, "da máquina" if id == Game.BOWLING else "do bot"],
		"e o aviso diz quem"
	)
	await _close(scene)


func _roll(first: int, second: int) -> PackedInt32Array:
	return PackedInt32Array([MonopolyRules.Act.ROLL, first, second])


func _probe_monopoly_gap() -> void:
	print("metrópole: buraco")
	var scene := await _open(Game.MONOPOLY, 4, 1, 0)
	Net.move_received.emit({"p": _roll(1, 2), "pr": 0, "n": 5, "c": [], "seat": 0})
	await get_tree().create_timer(4.0).timeout
	_equals(scene._state.ply, 0, "um lance adiantado não é aplicado")
	_equals(_wire.syncs().size(), 1, "e o histórico é pedido")
	await _close(scene)


func _probe_monopoly_history_mid_roll() -> void:
	print("metrópole: histórico no meio do dado")
	var scene := await _open(Game.MONOPOLY, 4, 1, 0)
	Net.move_received.emit({"p": _roll(1, 2), "pr": 0, "n": 0, "c": [], "seat": 0})
	await get_tree().create_timer(0.2).timeout
	Net.sync_received.emit([{"p": Array(_roll(1, 2)), "pr": 0}], [])
	await get_tree().create_timer(5.0).timeout
	_equals(scene._state.ply, 1, "o lance vale uma vez")
	_equals(MonopolyRules.position_of(scene._state, 0), 3, "e o peão anda uma vez")
	_check(not scene._busy, "a mesa não fica ocupada")
	await _close(scene)


## Quem tirava a carta saiu com ela na frente: a cadeira vira máquina, e o
## aparelho que joga por ela tira a carta, senão a mesa para ali.
func _probe_monopoly_card_of_who_left() -> void:
	print("metrópole: a carta de quem saiu")
	var scene := await _open(Game.MONOPOLY, 4, 1, 0)
	# 3 + 4 leva da Partida a uma casa de Sorte.
	var chance := scene._rules.validate(scene._state, _roll(3, 4)) as Move
	scene._rules.apply_move(scene._state, chance)
	_equals(MonopolyRules.phase_of(scene._state), MonopolyRules.Phase.DRAW, "o assento 0 deve uma carta")
	Net._drop_seat(0)
	await get_tree().create_timer(2.5).timeout
	_check(scene._card.visible, "a carta é virada")
	scene._card.close()
	await get_tree().create_timer(1.0).timeout
	_check(MonopolyRules.phase_of(scene._state) != MonopolyRules.Phase.DRAW, "e a partida segue")
	var draws := _wire.sent.filter(func(message: Dictionary) -> bool:
		return message.get("t") == "move" and message["p"][0] == MonopolyRules.Act.DRAW
	)
	_equals(draws.size(), 1, "com uma carta só para os outros")
	await _close(scene)


## O processo morreu no meio da batalha naval. Na volta, a frota do outro e o
## histórico chegam antes da tela, e a frota daqui só existe no disco.
func _probe_fleet_after_restart() -> void:
	print("batalha naval: o app reaberto")
	Net._expected_code = "NAVAL7"
	var before := await _open(Game.BATTLESHIP, 2, 1, 0, false)
	_equals(before._phase, before.Phase.PLACING, "partida nova começa pelo posicionamento")
	before._shuffle()
	before._confirm_fleet()
	var fleet: PackedInt32Array = before._draft
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var theirs := BattleshipRules.random_fleet(rng)
	Net.fleet_received.emit(theirs)
	_advance(before._rules, before._state, 6)
	var history: Array = before._state.history.duplicate(true)
	_equals(history.size(), 6, "seis tiros dados")
	await _close(before)

	_wire.sent.clear()
	Net._handle_message({"t": "fleet", "f": Array(theirs)}, 0)
	Net._handle_message({"t": "sync", "m": history, "c": []}, 0)
	var after := await _open(Game.BATTLESHIP, 2, 1, 0, false)
	_equals(after._phase, after.Phase.FIRING, "quem volta cai direto na partida")
	_check(BattleshipRules.fleet_of(after._state, Game.local_side) == fleet, "com a frota que tinha posicionado")
	_equals(after._state.ply, 6, "e os seis tiros")
	_equals(
		_wire.sent.filter(func(message: Dictionary) -> bool: return message.get("t") == "fleet").size(), 1,
		"a frota vai de novo para o outro lado"
	)
	after._start_rematch()
	await _close(after)
	var rematch := await _open(Game.BATTLESHIP, 2, 1, 0, false)
	_equals(rematch._phase, rematch.Phase.PLACING, "a revanche não herda a frota")
	await _close(rematch)

	Prefs.remember_fleet("NAVAL7", fleet)
	Net._expected_code = "OUTRA2"
	var other := await _open(Game.BATTLESHIP, 2, 1, 0, false)
	_equals(other._phase, other.Phase.PLACING, "nem outra sala")
	await _close(other)
	Prefs.forget_rejoin()
	Net._expected_code = ""


## Um link com a partida em curso, cuja rede acabou de cair.
func _fallen_link(seats: int) -> Node:
	var link: Node = NetLink.new()
	add_child(link)
	var wire := Wire.new()
	link.add_child(wire)
	link._relay = wire
	link.seats = seats
	link.local_seat = 0
	link._session_started = true
	link.connected = false
	wire.seated_now = PackedInt32Array([0])
	return link


func _probe_empty_pair() -> void:
	print("mesa de dois vazia")
	var link := _fallen_link(2)
	var left := [0]
	link.opponent_left.connect(func() -> void: left[0] += 1)
	link._on_relay_seated(0, 2)
	Engine.time_scale = 50.0
	await get_tree().create_timer(NetLink.ABSENCE_LIMIT - 5.0).timeout
	_equals(left[0], 0, "dentro da carência ainda espera")
	await get_tree().create_timer(10.0).timeout
	_equals(left[0], 1, "depois dela a partida acaba")

	# O outro volta a tempo: nada acaba.
	var back := _fallen_link(2)
	var gone := [0]
	back.opponent_left.connect(func() -> void: gone[0] += 1)
	back._on_relay_seated(0, 2)
	await get_tree().create_timer(10.0).timeout
	back._on_relay_peer_present(1)
	await get_tree().create_timer(NetLink.ABSENCE_LIMIT + 5.0).timeout
	Engine.time_scale = 1.0
	_equals(gone[0], 0, "quem volta a tempo encontra a partida")
	link.queue_free()
	back.queue_free()


func _probe_empty_table() -> void:
	print("mesa de quatro vazia")
	var link := _fallen_link(4)
	var restored := [0]
	link.link_restored.connect(func() -> void: restored[0] += 1)
	link._on_relay_seated(0, 4)
	_check(link.connected, "quem voltou segue jogando")
	_equals(link.bot_seats.size(), 3, "com máquinas nas outras cadeiras")
	_equals(restored[0], 1, "e a tela descongela uma vez")
	link.queue_free()

	# Um ficou: é o `resume` dele que descongela, e não a volta.
	var greeted := _fallen_link(4)
	greeted.get_child(0).seated_now = PackedInt32Array([0, 2])
	var early := [0]
	greeted.link_restored.connect(func() -> void: early[0] += 1)
	greeted._on_relay_seated(0, 4)
	_check(not greeted.connected, "com alguém na mesa, espera ser recebido")
	# Outro sai antes de o `resume` chegar. Sozinho isso não religa ninguém.
	greeted._on_relay_peer_gone(3)
	_equals(early[0], 0, "a saída de um terceiro não descongela")
	greeted._handle_message({"t": "resume", "bots": [1, 3]}, 2)
	_equals(early[0], 1, "e o `resume` descongela")
	greeted.queue_free()
	await get_tree().process_frame


func _equals(actual: Variant, expected: Variant, label: String) -> void:
	_check(actual == expected, "%s (%s)" % [label, actual] if actual == expected else "%s: obtido %s, esperado %s" % [label, actual, expected])


func _check(condition: bool, label: String) -> void:
	if condition:
		print("  ok    ", label)
	else:
		_failures += 1
		print("  FALHOU ", label)
