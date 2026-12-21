extends Node

## A cena do truco, com autoloads e nós de verdade.
##
##   godot --headless --path . res://tests/truco_scene_probe.tscn
##
## As regras são de `truco_probe.gd`. Aqui se verifica o que trava sem falhar:
##
## - **a mão só aceita toque quando é carta que se joga** — com truco no ar ela
##   apaga e quem age são os botões de resposta;
## - **o truco devolve a vez**: o bot pede, você responde, e a mesa volta a andar;
## - **a partida anda até o fim sozinha**, pelos mesmos toques de um jogador, nas
##   duas mesas (mano a mano e duplas), e termina no painel de resultado.

const MATCH_SCENE := preload("res://scenes/truco_match.tscn")

var _failures := 0


func _ready() -> void:
	# As pausas da mesa (bot pensando, vaza congelada) passam trinta vezes mais
	# rápido. É o relógio delas que se acelera, e não a regra.
	Engine.time_scale = 30.0
	await _probe_opening(2)
	await _probe_opening(4)
	await _probe_bot_truco()
	await _probe_signals()
	await _probe_full_game(2)
	await _probe_full_game(4)
	Engine.time_scale = 1.0

	if _failures == 0:
		print("OK — cena do truco consistente.")
	else:
		printerr("%d teste(s) falharam." % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _open(seats: int) -> Node:
	Game.start_solo(Game.TRUCO)
	Game.table_size = seats
	var scene := MATCH_SCENE.instantiate()
	add_child(scene)
	await get_tree().process_frame
	return scene


func _close(scene: Node) -> void:
	scene.queue_free()
	await get_tree().process_frame


func _check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   %s" % label)
	else:
		_failures += 1
		printerr("  FALHA %s" % label)


## Espera até `condition` valer, ou desiste depois de `frames` quadros.
func _until(condition: Callable, frames := 600) -> bool:
	for _frame in frames:
		if condition.call():
			return true
		await get_tree().process_frame
	return condition.call()


func _probe_opening(seats: int) -> void:
	print("abertura, %d na mesa:" % seats)
	var scene := await _open(seats)
	var state: MatchState = scene._state
	_check(TrucoRules.seats_of(state) == seats, "a mesa tem %d assentos" % seats)
	_check(scene._hand.cards.size() == TrucoRules.HAND_SIZE, "a mão local tem três cartas")
	_check(scene._tags.size() == seats, "uma etiqueta por assento")
	_check(scene._score.duo == (seats == 4), "o placar fala de duplas só com quatro")
	# Quem começa sai da semente: espera a vez chegar ao local.
	# Sem bots: a abertura não pode depender de o bot pedir truco antes.
	scene._bot_seats = PackedInt32Array()
	scene._state.meta[TrucoRules.TURN] = 0
	scene._state.meta[TrucoRules.LEADER] = 0
	scene._refresh()
	var reached: bool = await _until(func() -> bool: return scene._can_act())
	_check(reached, "a vez chega ao jogador local")
	_check(scene._hand.enabled, "e a mão acende")
	var raise: Button = scene._actions[TrucoRules.RAISE]
	_check(raise.visible and raise.text == "Truco!", "o botão de truco aparece")
	_check(not scene._actions[TrucoRules.ACCEPT].visible, "aceitar não aparece sem pedido")
	_check(not scene.get_node("%Overlay").visible, "sem painel de fim")
	await _close(scene)


## O botão de sinal só na mesa de quatro; o parceiro vê sempre, o adversário às vezes.
func _probe_signals() -> void:
	print("sinais:")
	var duel := await _open(2)
	_check(duel._signal_button == null, "mano a mano: sem botão de sinal")
	await _close(duel)

	var scene := await _open(4)
	_check(scene._signal_button != null and scene._signal_button.visible, "duplas: o botão de sinal aparece")
	_check(scene._signal_button.get_popup().item_count == TrucoRules.SIGNALS.size(), "e lista os seis sinais")
	scene._send_signal(0)
	_check(scene.shown_signals.back() == "😉 Zap", "quem manda vê o próprio sinal")
	scene.shown_signals.clear()
	scene._on_signal(2, 1)
	_check(scene.shown_signals == ["🤨 Copas"], "o parceiro vê o sinal")
	scene.shown_signals.clear()
	scene._on_signal(2, 99)
	scene._on_signal(2, -1)
	_check(scene.shown_signals.is_empty(), "índice fora da lista não aparece")
	scene._chance.seed = 7
	for _try in 200:
		scene._on_signal(1, 4)
	var caught: int = scene.shown_signals.size()
	_check(caught > 25 and caught < 80, "o adversário pega uns 25%% (%d de 200)" % caught)
	_check(caught == 0 or scene.shown_signals[0] == "Pegou! 😬 Três", "e vê que pegou")
	await _close(scene)

	print("sinais do bot:")
	Game.start_solo(Game.TRUCO)
	Game.table_size = 4
	scene = MATCH_SCENE.instantiate()
	scene._chance.seed = 3
	add_child(scene)
	await get_tree().process_frame
	var state: MatchState = scene._state
	var honest := "%s %s" % TrucoRules.SIGNALS[TrucoRules.signal_for(state, 2)]
	_check(scene.shown_signals.has(honest), "o bot parceiro faz o sinal da mão dele: %s" % honest)
	var partner_count := 0
	for text: String in scene.shown_signals:
		if not text.begins_with("Pegou!"):
			partner_count += 1
	_check(partner_count == 1, "só o sinal do parceiro aparece sem ser pego")
	_check(scene._heard().size() == 3, "os três bots fizeram sinal nesta mão")
	var before: int = scene.shown_signals.size()
	scene._refresh()
	_check(scene.shown_signals.size() == before, "e não repetem na mesma mão")
	scene._send_signal(0)
	_check(scene.partner_signal(2) == 0, "o bot parceiro ouve o sinal do humano")
	_check(scene.partner_signal(0) == TrucoRules.signal_for(state, 2), "e o humano tem o do bot")
	scene._state.meta[TrucoRules.HAND_NO] = TrucoRules.hand_number(state) + 1
	_check(scene.partner_signal(2) == TrucoRules.NO_SIGNAL, "na mão seguinte o sinal zera")
	await _close(scene)


## O bot pede truco: a mão apaga, as respostas aparecem, e aceitar devolve a vez.
func _probe_bot_truco() -> void:
	print("truco do bot:")
	var scene := await _open(2)
	# Sem bots enquanto se arma a cena: ninguém joga sozinho no meio do teste.
	scene._bot_seats = PackedInt32Array()
	scene._state.meta[TrucoRules.TURN] = 0
	scene._state.meta[TrucoRules.LEADER] = 0
	scene._refresh()
	await _until(func() -> bool: return not scene._busy)
	# Joga a primeira carta: a vez passa ao assento 1, que vai pedir truco.
	scene._on_card_tapped(TrucoRules.hand_of(scene._state, 0)[0])
	await _until(func() -> bool: return not scene._busy)
	var ask := scene._move_of_kind(TrucoRules.RAISE) as Move
	_check(TrucoRules.turn_of(scene._state) == 1 and ask != null, "o assento 1 pode pedir truco")
	await scene._play(ask)
	scene._bot_seats = PackedInt32Array([1])
	_check(TrucoRules.phase_of(scene._state) == TrucoRules.Phase.RAISE, "o pedido está no ar")
	_check(scene._can_act(), "a vez de responder é do jogador local")
	_check(not scene._hand.enabled, "a mão apaga com truco no ar")
	_check(scene._actions[TrucoRules.ACCEPT].visible and scene._actions[TrucoRules.RUN].visible, "aceitar e correr aparecem")
	_check(scene._actions[TrucoRules.RAISE].text == "Seis!", "e aumentar diz seis")
	scene._on_action(TrucoRules.ACCEPT)
	await _until(func() -> bool: return not scene._busy)
	_check(TrucoRules.value_of(scene._state) == 3, "aceito: a mão vale três")
	_check(TrucoRules.turn_of(scene._state) == 1, "e a vez volta a quem pediu")
	await _close(scene)


## Uma partida inteira jogada pelos toques do jogador, com a cabeça do bot.
func _probe_full_game(seats: int) -> void:
	print("partida inteira, %d na mesa:" % seats)
	var scene := await _open(seats)
	var brain := TrucoRules.new()
	var chance := RandomNumberGenerator.new()
	chance.seed = 77
	var taps := 0
	for _step in 6000:
		if scene.get_node("%Overlay").visible:
			break
		if scene._can_act():
			var choice := brain.best_move(scene._state, brain.generate_moves(scene._state), chance.randf())
			if TrucoRules.kind_of(choice) == TrucoRules.PLAY:
				scene._on_card_tapped(TrucoRules.card_of(choice))
			else:
				scene._on_action(TrucoRules.kind_of(choice))
			taps += 1
		await get_tree().process_frame
	var state: MatchState = scene._state
	var team := TrucoRules.winner_team(state)
	_check(scene.get_node("%Overlay").visible, "a partida termina no painel de resultado (%d toques)" % taps)
	_check(team >= 0 and TrucoRules.score_of(state, team) == TrucoRules.TARGET, "com um time em doze")
	_check(not String(scene.get_node("%OverlayTitle").text).is_empty(), "e o título diz quem venceu")
	await _close(scene)
