extends Control

## Uma partida de truco paulista: mano a mano ou em duplas, contra bots ou em rede.
##
## O ciclo da vez: **jogue uma carta, ou peça truco**. Quando pedem truco a você,
## a mão apaga e aparecem as três respostas — aceitar, correr ou aumentar. Na mão
## de onze, antes da primeira carta, o time de onze decide se joga.
##
## O desenho é o do Uno (`uno_match.gd`), que já resolveu as partes difíceis:
##
## - cada aparelho é um assento (`Game.local_seat`), e só quem age manda o lance;
## - os lances de rede entram numa fila e são conferidos contra as regras daqui
##   (`TrucoRules.validate`) — todos derivam todas as mãos da semente;
## - as cadeiras vazias viram bot, e um aparelho só os dirige (`Net.bot_driver`);
## - a reconexão repete o histórico sobre a mesma semente.

const TAG_SIZE := Vector2(132, PlayerTag.HEIGHT_TAG)

## O bot pensando. Um pouco mais que no Uno: a vez aqui é uma carta só, e sem a
## pausa a vaza inteira dos bots passa num piscar.
const BOT_THINK := 0.85
## Respiro depois de uma carta.
const AFTER_MOVE := 0.3
## Quanto a vaza fechada fica à vista, com a vencedora destacada.
const SHOW_TRICK := 1.2
## Quanto o resultado de uma mão fica à vista antes de a próxima ser dada.
const SHOW_HAND := 1.1
## O tempo de ler um grito de truco antes de alguém responder.
const READ_SHOUT := 0.9

var _rules := TrucoRules.new()
var _state: MatchState
var _result_header: ResultHeader = null
var _busy := false
var _abandoned := false
var _link_down := false
var _incoming: Array[Dictionary] = []
var _draining := false
var _bot_seats := PackedInt32Array()
var _bot_pending := false
var _tags: Array[PlayerTag] = []
var _actions := {}
var _chance := RandomNumberGenerator.new()
## O botão de sinal ao parceiro. Só existe na mesa de quatro, para quem joga.
var _signal_button: Button = null
## O que a tela mostrou de sinais, na ordem: a prova para os testes.
var shown_signals: Array[String] = []
## Quanto o sinal fica à vista sobre a etiqueta.
const SIGNAL_TIME := 2.2
var _heard_hand := -1
var _heard_signals := {}
## A última mão em que os bots já fizeram sinal.
var _bots_signalled := -1

@onready var _table: TrucoView = %Table
@onready var _hand: TrucoHand = %Hand
@onready var _score: TrucoScore = %Score
@onready var _banner: Banner = %Bar.notice


func _ready() -> void:
	theme = AppTheme.shared()
	_chance.randomize()
	_adopt_rules()
	_state = _rules.initial_state()

	_hand.card_tapped.connect(_on_card_tapped)
	_build_actions()
	%Bar.leave_confirmed.connect(_leave)
	_table.resized.connect(_place_tags)
	%AgainButton.pressed.connect(_restart)
	GameLock.guard(%AgainButton, Game.TRUCO)
	%OverlayLeaveButton.pressed.connect(_leave)
	%Overlay.visible = false

	Game.begin_match()
	%Bar.bind()
	%Bar.status.counts_rounds = false
	if Game.mode == Game.Mode.SOLO:
		Game.local_seat = 0
		for seat in range(1, _rules.players()):
			_bot_seats.append(seat)
	if Game.mode == Game.Mode.ONLINE:
		Game.local_seat = Net.local_seat
		_bot_seats = Net.bot_seats
		Net.move_received.connect(_on_remote_move)
		Net.opponent_left.connect(_on_opponent_left)
		Net.seat_left.connect(_on_seat_left)
		Net.seat_returned.connect(_on_seat_returned)
		Net.link_lost.connect(_on_link_lost)
		Net.link_restored.connect(_on_link_restored)
		Net.sync_received.connect(_apply_sync)
		Net.names_changed.connect(_refresh)
		Net.bots_changed.connect(_adopt_bot_seats)
		Net.truco_signal_received.connect(_on_signal)
		# Revanche é de dois; numa mesa de quatro, quem quer jogar de novo abre
		# outra sala — a mesma decisão do Uno.
		%AgainButton.visible = false

	_table.local_seat = Game.local_seat
	_score.local_team = TrucoRules.team_of(Game.local_seat)
	_score.duo = _rules.players() == 4
	_build_tags()
	_refresh()
	Net.claim_sync()


## Mesa e semente. No solo saem do menu e de um sorteio local; em rede, de quem
## abriu a sala (`Net.seats` e `Net.option`).
func _adopt_rules() -> void:
	if Game.mode == Game.Mode.ONLINE:
		_rules.seats = TrucoRules.clamp_seats(Net.seats)
		_rules.match_seed = Game.truco_seed_of(Net.option)
		return
	_rules.seats = TrucoRules.clamp_seats(Game.players_of(Game.TRUCO))
	_rules.match_seed = randi() | 1


# --- ciclo da vez -------------------------------------------------------------


func _can_act() -> bool:
	return _my_turn() and not _busy and not _link_down and not _abandoned


func _on_card_tapped(card: int) -> void:
	if not _can_act():
		return
	for move in _rules.generate_moves(_state):
		if TrucoRules.kind_of(move) == TrucoRules.PLAY and TrucoRules.card_of(move) == card:
			Sound.play(Sound.Cue.TAP)
			_play(move)
			return


func _on_action(kind: int) -> void:
	if not _can_act():
		return
	var move := _move_of_kind(kind)
	if move == null:
		return
	Sound.play(Sound.Cue.TAP)
	_play(move)


## Aplica o lance e mostra o que ele causou.
##
## A vaza que fecha é mostrada **congelada** por um instante: as regras já
## limparam a mesa (e, se a mão acabou, já deram as cartas da próxima), então a
## tela segura uma cópia de antes com a última carta na mesa até todo mundo ver
## quem levou.
func _play(move: Move, from_network := false) -> void:
	var seat := TrucoRules.turn_of(_state)
	var kind := TrucoRules.kind_of(move)
	var before := _state.clone()

	_busy = true
	_hand.enabled = false
	_refresh_actions()

	if not from_network and Game.mode == Game.Mode.ONLINE:
		Net.send_move({"p": move.path, "pr": 0}, _state.ply)

	_rules.apply_move(_state, move)
	var hand_over := TrucoRules.hand_number(_state) != TrucoRules.hand_number(before)
	var trick_closed := kind == TrucoRules.PLAY and (
		hand_over or TrucoRules.rounds_of(_state).size() != TrucoRules.rounds_of(before).size()
	)

	var pause := _announce(seat, move, before)
	if trick_closed:
		Sound.play(Sound.Cue.CARD)
		var shown := before.clone()
		var hand := TrucoRules.hand_of(shown, seat)
		hand.remove_at(hand.find(TrucoRules.card_of(move)))
		shown.meta[TrucoRules.hand_key(seat)] = hand
		var rounds := TrucoRules.rounds_of(shown)
		rounds.append(TrucoRules.last_result(_state))
		shown.meta[TrucoRules.ROUNDS] = rounds
		_table.frozen_winner = TrucoRules.last_trick_seat(_state)
		_table.frozen = TrucoRules.last_trick(_state)
		_table.state = shown
		_score.state = shown
		_show_hand(shown)
		await _wait(SHOW_TRICK)
		if not _alive():
			return
		_table.frozen = PackedInt32Array()
	elif kind == TrucoRules.PLAY:
		Sound.play(Sound.Cue.CARD)
		_refresh_view()
		pause = maxf(pause, AFTER_MOVE)
	else:
		_refresh_view()

	if hand_over:
		_announce_hand()
		_refresh_view()
		pause = maxf(pause, SHOW_HAND)
	await _wait(pause)
	if not _alive():
		return

	_busy = false
	var team := _rules.winner(_state)
	if team >= 0:
		_finish(team)
		return
	_refresh()


## Os gritos e avisos do lance. Devolve quanto a mesa fica parada para lê-los.
func _announce(seat: int, move: Move, before: MatchState) -> float:
	var who := _seat_name(seat)
	match TrucoRules.kind_of(move):
		TrucoRules.RAISE:
			var asked := TrucoRules.proposed_of(_state)
			Sound.play(Sound.Cue.ALERT)
			_table.shout(seat, "%s!" % TrucoRules.raise_name(asked).to_upper())
			if _my_turn_for(TrucoRules.turn_of(_state)):
				_banner.show_message("%s pediu %s!" % [who, TrucoRules.raise_name(asked).to_lower()], Banner.Kind.ALERT)
			return READ_SHOUT
		TrucoRules.ACCEPT:
			_table.shout(seat, "DESCE!", false)
			_banner.show_message("%s aceitou. A mão vale %d." % [who, TrucoRules.value_of(_state)], Banner.Kind.INFO)
			return READ_SHOUT * 0.7
		TrucoRules.RUN:
			_table.shout(seat, "CORRO!", false)
			return READ_SHOUT * 0.7
		TrucoRules.ELEVEN_PLAY:
			_banner.show_message("%s vai jogar a mão de onze. Vale %d." % [who, TrucoRules.ELEVEN_VALUE], Banner.Kind.ALERT)
			return READ_SHOUT
		TrucoRules.ELEVEN_RUN:
			_table.shout(seat, "CORRO!", false)
			return READ_SHOUT * 0.7
	return 0.0


## O que a mão que acabou rendeu, dito do ponto de vista de quem olha.
func _announce_hand() -> void:
	var summary := TrucoRules.last_hand(_state)
	if summary.size() < 3:
		return
	var team := summary[0]
	var points := summary[1]
	if team < 0:
		_banner.show_message("Três empates: ninguém pontua.", Banner.Kind.INFO)
		return
	var ours := team == TrucoRules.team_of(Game.local_seat)
	var verb := "levou"
	if _rules.players() == 4:
		verb = "levamos" if ours else "levaram"
	var plural := "ponto" if points == 1 else "pontos"
	var why := ""
	match summary[2]:
		TrucoRules.End.RAN:
			why = " (o outro lado correu)"
		TrucoRules.End.ELEVEN_RAN:
			why = " (correram da mão de onze)"
	_banner.show_message(
		"%s %s %d %s%s." % [_team_name(team), verb, points, plural, why],
		Banner.Kind.INFO if ours else Banner.Kind.ALERT
	)


## "Você" ou o nome do outro no mano a mano; "Nós" e "Eles" em duplas. Com dois,
## o assento de cada time é o próprio número do time.
func _team_name(team: int) -> String:
	var ours := team == TrucoRules.team_of(Game.local_seat)
	if _rules.players() == 2:
		return _seat_name(team)
	return "Nós" if ours else "Eles"


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _alive() -> bool:
	return is_inside_tree() and not _abandoned


# --- bots ---------------------------------------------------------------------


func _my_turn() -> bool:
	return _my_turn_for(TrucoRules.turn_of(_state))


func _my_turn_for(seat: int) -> bool:
	return not _is_bot(seat) and seat == Game.local_seat


func _is_local_team(seat: int) -> bool:
	return TrucoRules.team_of(seat) == TrucoRules.team_of(Game.local_seat)


func _is_bot(seat: int) -> bool:
	return _bot_seats.has(seat)


func _drives_bots() -> bool:
	if Game.mode != Game.Mode.ONLINE:
		return true
	return Net.drives_bots()


func _sender_for(seat: int) -> int:
	return Net.bot_driver() if _is_bot(seat) else seat


func _run_bot() -> void:
	_bot_pending = true
	await _wait(BOT_THINK)
	if not _alive() or _busy:
		_bot_pending = false
		return
	var seat := TrucoRules.turn_of(_state)
	if not _is_bot(seat) or not _drives_bots():
		_bot_pending = false
		return
	var choice := _rules.best_move(
		_state, _rules.generate_moves(_state), _chance.randf(), partner_signal(seat)
	)
	_bot_pending = false
	if choice != null:
		_play(choice)


# --- rede ---------------------------------------------------------------------


func _on_remote_move(data: Dictionary) -> void:
	if _abandoned:
		return
	_incoming.append({
		"n": int(data.get("n", -1)),
		"p": PackedInt32Array(data.get("p", [])),
		"seat": int(data.get("seat", -1)),
	})
	_drain_incoming()


func _drain_incoming() -> void:
	if _draining or _busy or _abandoned or _incoming.is_empty():
		return
	_draining = true
	while not _incoming.is_empty() and not _abandoned and is_inside_tree():
		var entry: Dictionary = _incoming.pop_front()
		var index := int(entry["n"])
		if index >= 0 and index < _state.ply:
			continue
		if index > _state.ply:
			Net.send_sync(_state.history, [])
			break
		var sender := int(entry["seat"])
		var allowed := _sender_for(TrucoRules.turn_of(_state))
		if sender != allowed:
			push_warning("Lance do assento %d recusado: a vez é de quem o assento %d joga." % [sender, allowed])
			continue
		var move := _rules.validate(_state, entry["p"])
		if move == null:
			push_warning("Lance de rede recusado pelas regras locais: %s" % [entry["p"]])
			continue
		await _play(move, true)
	_draining = false


func _apply_sync(moves: Array, _clocks: Array) -> void:
	if not Net.sync_is_news(moves, _state.history):
		return
	var rebuilt := _rules.initial_state()
	for data in moves:
		var checked := _rules.validate(rebuilt, Move.from_dict(data).path)
		if checked == null:
			push_warning("Histórico recebido não bate com as regras; ignorado.")
			return
		_rules.apply_move(rebuilt, checked)
	_state = rebuilt
	_busy = false
	_incoming.clear()
	_table.frozen = PackedInt32Array()
	_refresh()
	var team := _rules.winner(_state)
	if team >= 0:
		_finish(team)


func _on_link_lost() -> void:
	_link_down = true
	_refresh()


func _on_link_restored() -> void:
	_link_down = false
	Net.send_sync(_state.history, [])
	_refresh()


func _on_opponent_left() -> void:
	_abandoned = true
	_hand.enabled = false
	_refresh_actions()
	%OverlayTitle.text = "A partida acabou"
	%OverlaySubtitle.text = "Um dos jogadores saiu."
	%Overlay.visible = true


func _on_seat_left(seat: int) -> void:
	if _abandoned:
		return
	var who := _seat_name(seat)
	_bot_seats = Net.bot_seats
	_link_down = false
	_banner.show_message("%s saiu. Um bot joga até a volta." % who, Banner.Kind.ALERT)
	_refresh()


func _on_seat_returned(seat: int) -> void:
	if _abandoned:
		return
	_bot_seats = Net.bot_seats
	_banner.show_message("%s assumiu o lugar do bot." % _seat_name(seat), Banner.Kind.INFO)
	_refresh()


func _adopt_bot_seats() -> void:
	_bot_seats = Net.bot_seats
	_refresh()


# --- tela ---------------------------------------------------------------------


func _refresh() -> void:
	_refresh_view()
	_refresh_actions()
	_refresh_status()
	_drain_incoming()
	if not _busy:
		_bots_signal()
	if (
		_is_bot(TrucoRules.turn_of(_state)) and _drives_bots() and not _bot_pending
		and not _busy and not _link_down and not _abandoned
		and _rules.winner(_state) < 0
	):
		_run_bot()


func _refresh_view() -> void:
	_table.state = _state
	_score.state = _state
	_show_hand(_state)
	# Na mão de onze, o time de onze vê as cartas do parceiro — é a regra.
	_table.reveal_seat = -1
	if (
		_rules.players() == 4 and TrucoRules.phase_of(_state) == TrucoRules.Phase.ELEVEN
		and _is_local_team(TrucoRules.turn_of(_state))
	):
		_table.reveal_seat = (Game.local_seat + 2) % 4
	_refresh_tags()


func _show_hand(state: MatchState) -> void:
	_hand.cards = TrucoRules.hand_of(state, Game.local_seat).duplicate()
	_hand.manilha = TrucoRules.manilha_of(state)
	_hand.enabled = (
		_can_act() and TrucoRules.phase_of(_state) == TrucoRules.Phase.PLAY and state == _state
	)


const _ACTION_KINDS := [
	TrucoRules.ELEVEN_PLAY, TrucoRules.ELEVEN_RUN,
	TrucoRules.ACCEPT, TrucoRules.RUN, TrucoRules.RAISE,
]


func _build_actions() -> void:
	var row: HBoxContainer = %Actions
	for kind: int in _ACTION_KINDS:
		var button := Button.new()
		button.custom_minimum_size = Vector2(0, 50)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.visible = false
		button.clip_text = true
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(_on_action.bind(kind))
		match kind:
			TrucoRules.RAISE:
				_dress_shout(button)
			TrucoRules.ACCEPT, TrucoRules.ELEVEN_PLAY:
				button.theme_type_variation = &"PrimaryButton"
			_:
				button.theme_type_variation = &"Button"
		row.add_child(button)
		_actions[kind] = button
	if _rules.players() == 4 and not (Game.mode == Game.Mode.ONLINE and Net.is_spectator):
		_build_signal_button(row)


## O botão "Sinal" abre a lista dos seis. Um `MenuButton`, porque o menu nativo
## já resolve posição, toque fora e fechamento.
func _build_signal_button(row: HBoxContainer) -> void:
	var button := MenuButton.new()
	button.text = "Sinal"
	button.custom_minimum_size = Vector2(92, 50)
	button.focus_mode = Control.FOCUS_NONE
	button.flat = false
	button.theme_type_variation = &"Button"
	var menu := button.get_popup()
	for id in TrucoRules.SIGNALS.size():
		menu.add_item("%s  %s" % TrucoRules.SIGNALS[id], id)
	menu.id_pressed.connect(_send_signal)
	row.add_child(button)
	_signal_button = button


func _send_signal(id: int) -> void:
	if not TrucoRules.is_signal(id) or _abandoned or _rules.winner(_state) >= 0:
		return
	if Game.mode == Game.Mode.ONLINE and not Net.send_truco_signal(id):
		return
	Sound.play(Sound.Cue.TAP)
	_heard()[Game.local_seat] = id
	_pop_signal(Game.local_seat, "%s %s" % TrucoRules.SIGNALS[id])


## Os sinais desta mão, por assento. Zera quando a mão muda.
##
## ponytail: a mão é a do estado local. Um sinal que chega enquanto este aparelho
## ainda não aplicou o último lance da mão anterior cai na mão velha e se perde;
## o sinal é feito no começo da mão, então a janela é curta.
func _heard() -> Dictionary:
	var hand := TrucoRules.hand_number(_state)
	if hand != _heard_hand:
		_heard_hand = hand
		_heard_signals = {}
	return _heard_signals


## O sinal que o parceiro de `seat` fez nesta mão, ou `TrucoRules.NO_SIGNAL`.
func partner_signal(seat: int) -> int:
	if _rules.players() != 4:
		return TrucoRules.NO_SIGNAL
	return int(_heard().get((seat + 2) % 4, TrucoRules.NO_SIGNAL))


## No começo de cada mão, cada bot faz o sinal honesto da mão dele. Só quem
## dirige os bots manda; a tela daqui mostra pelo mesmo caminho de quem recebe.
func _bots_signal() -> void:
	if _rules.players() != 4 or _bot_seats.is_empty() or not _drives_bots():
		return
	if _abandoned or _link_down or _rules.winner(_state) >= 0:
		return
	var hand := TrucoRules.hand_number(_state)
	if hand == _bots_signalled:
		return
	_bots_signalled = hand
	for bot in _bot_seats:
		var id := TrucoRules.signal_for(_state, bot)
		if Game.mode == Game.Mode.ONLINE:
			Net.send_truco_signal(id, bot)
		_on_signal(bot, id)


## Sinal de outro assento. O parceiro vê sempre; o adversário só se pegar
## ([constant TrucoRules.SIGNAL_CATCH]), num sorteio deste aparelho.
func _on_signal(seat: int, id: int) -> void:
	if not TrucoRules.is_signal(id) or _rules.players() != 4 or seat < 0 or seat >= 4:
		return
	_heard()[seat] = id
	var text := "%s %s" % TrucoRules.SIGNALS[id]
	if seat == (Game.local_seat + 2) % 4:
		_pop_signal(seat, text)
	elif not _is_local_team(seat) and _chance.randf() < TrucoRules.SIGNAL_CATCH:
		_pop_signal(seat, "Pegou! %s" % text)


## O sinal sobe da etiqueta de quem fez e some, como a reação do chat.
func _pop_signal(seat: int, text: String) -> void:
	shown_signals.append(text)
	var spot := chat_spot(seat)
	if not spot.has_area():
		return
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", AppTheme.font(700))
	label.add_theme_font_size_override("font_size", 22)
	label.add_theme_constant_override("outline_size", 8)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	label.z_index = 85
	add_child(label)
	label.reset_size()
	label.global_position = Vector2(spot.get_center().x - label.size.x * 0.5, spot.position.y - label.size.y)
	var tween := label.create_tween()
	tween.tween_property(label, "position:y", label.position.y - 24.0, SIGNAL_TIME).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(label, "modulate:a", 0.0, SIGNAL_TIME * 0.4).set_delay(SIGNAL_TIME * 0.6)
	tween.tween_callback(label.queue_free)


## O botão de truco: a placa coral do "UNO!", porque é o grito do jogo.
func _dress_shout(button: Button) -> void:
	button.add_theme_font_size_override("font_size", 22)
	button.add_theme_stylebox_override("normal", AppTheme.plate(AppTheme.DANGER, Color("c22452")))
	button.add_theme_stylebox_override("hover", AppTheme.plate(AppTheme.DANGER.lightened(0.08), Color("c22452")))
	button.add_theme_stylebox_override("pressed", AppTheme.plate(AppTheme.DANGER.darkened(0.08), Color("c22452"), true))
	for state: String in ["font_color", "font_hover_color", "font_pressed_color"]:
		button.add_theme_color_override(state, AppTheme.ACCENT_INK)


func _refresh_actions() -> void:
	for kind: int in _actions:
		var button: Button = _actions[kind]
		var move := _move_of_kind(kind)
		button.visible = _can_act() and move != null
		if button.visible:
			button.text = _action_label(kind)
	if _signal_button != null:
		_signal_button.visible = not _abandoned and _rules.winner(_state) < 0


func _action_label(kind: int) -> String:
	match kind:
		TrucoRules.RAISE:
			var base := TrucoRules.proposed_of(_state) \
				if TrucoRules.phase_of(_state) == TrucoRules.Phase.RAISE else TrucoRules.value_of(_state)
			return "%s!" % TrucoRules.raise_name(TrucoRules.next_value(base))
		TrucoRules.ACCEPT:
			return "Aceitar"
		TrucoRules.ELEVEN_PLAY:
			return "Jogar"
	return "Correr"


func _refresh_status() -> void:
	_table.hint_lit = false
	if _link_down:
		_table.hint = "Reconectando…"
		return
	var seat := TrucoRules.turn_of(_state)
	var phase := TrucoRules.phase_of(_state)
	if not _my_turn():
		match phase:
			TrucoRules.Phase.RAISE:
				_table.hint = "%s responde ao %s" % [_seat_name(seat), TrucoRules.raise_name(TrucoRules.proposed_of(_state)).to_lower()]
			TrucoRules.Phase.ELEVEN:
				_table.hint = "%s decide a mão de onze" % _seat_name(seat)
			_:
				_table.hint = "Vez de %s" % _seat_name(seat)
		return
	_table.hint_lit = true
	match phase:
		TrucoRules.Phase.RAISE:
			_table.hint = "%s! Aceita, corre ou aumenta?" % TrucoRules.raise_name(TrucoRules.proposed_of(_state))
		TrucoRules.Phase.ELEVEN:
			_table.hint = "Mão de onze: joga valendo 3 ou corre?"
		_:
			_table.hint = "Sua vez: jogue uma carta"


func _build_tags() -> void:
	for tag in _tags:
		if tag.get_parent() != null:
			tag.get_parent().remove_child(tag)
		tag.queue_free()
	_tags.clear()
	for seat in _rules.players():
		var tag := PlayerTag.new()
		tag.shape = PlayerTag.Shape.STRIP if seat == Game.local_seat else PlayerTag.Shape.TAG
		tag.seat_color = AppTheme.SUCCESS if _is_local_team(seat) else AppTheme.DANGER
		if seat == Game.local_seat:
			%LocalSlot.add_child(tag)
		else:
			tag.size = TAG_SIZE
			_table.add_child(tag)
		_tags.append(tag)
	_place_tags()


func _place_tags() -> void:
	for seat in _tags.size():
		if seat == Game.local_seat or _table.state == null:
			continue
		var tag: PlayerTag = _tags[seat]
		tag.size = TAG_SIZE
		tag.position = _table.seat_tag_spot(seat, TAG_SIZE)


func _refresh_tags() -> void:
	var turn := TrucoRules.turn_of(_state)
	for seat in _tags.size():
		var tag: PlayerTag = _tags[seat]
		tag.title = _seat_name(seat)
		tag.look = {} if _is_bot(seat) else Game.seat_look(seat)
		var theirs := Cosmetics.deck_of(tag.look)
		_table.seat_decks[seat] = theirs if not theirs.is_empty() else UnoCardArt.STANDARD
		tag.active = seat == turn
		if seat == Game.local_seat:
			# Na vez, a etiqueta escreve "Sua vez" sozinha; com mais texto ao lado ele
			# não cabe na faixa e sai cortado.
			var held := TrucoRules.hand_of(_state, seat).size()
			tag.subtitle = "" if seat == turn else ("1 carta" if held == 1 else "%d cartas" % held)
		else:
			tag.subtitle = ""
	_place_tags()


func _seat_name(seat: int) -> String:
	if seat == Game.local_seat:
		return "Você"
	if Game.mode == Game.Mode.ONLINE:
		if _is_bot(seat):
			return "Jogador %d (bot)" % (seat + 1)
		var theirs := Net.name_of(seat)
		if not theirs.is_empty():
			return theirs
	if _rules.players() == 4 and _is_local_team(seat):
		return "Parceiro"
	return "Jogador %d" % (seat + 1)


func _move_of_kind(kind: int) -> Move:
	for move in _rules.generate_moves(_state):
		if TrucoRules.kind_of(move) == kind:
			return move
	return null


# --- fim ----------------------------------------------------------------------


func _finish(team: int) -> void:
	Sound.play(Sound.Cue.WIN)
	_hand.enabled = false
	_refresh_actions()
	var mine := team == TrucoRules.team_of(Game.local_seat)
	var duo := _rules.players() == 4
	if mine:
		%OverlayTitle.text = "Vocês venceram" if duo else "Você venceu"
	else:
		%OverlayTitle.text = "Eles venceram" if duo else "%s venceu" % _seat_name(team)
	%OverlaySubtitle.text = "%d a %d." % [
		TrucoRules.score_of(_state, team), TrucoRules.score_of(_state, 1 - team)
	]
	if _result_header == null:
		_result_header = ResultHeader.attach(%OverlayTitle, %OverlaySubtitle, %Overlay)
	%Overlay.visible = true
	var mood := ResultHeader.Mood.WIN if mine else ResultHeader.Mood.LOSS
	var stats := [
		[ResultHeader.duration_since(Game.match_started_at), "duração"],
		[str(TrucoRules.hand_number(_state)), "mãos"],
	]
	_result_header.celebrate(mood, stats)
	Game.record_result(mood, stats)


func _restart() -> void:
	Game.restart_match()
	_rules.match_seed = randi() | 1
	_state = _rules.initial_state()
	_busy = false
	_bot_pending = false
	_bots_signalled = -1
	_heard_hand = -1
	_table.frozen = PackedInt32Array()
	%Overlay.visible = false
	_refresh()


func go_back() -> void:
	%Bar.leave.ask()


func _leave() -> void:
	Game.reset_to_menu()
	get_tree().change_scene_to_file(Nav.GAME_SCENE)


## Onde a reação do chat de `seat` aparece (ver `ChatButton`): a etiqueta dele.
func chat_spot(seat: int) -> Rect2:
	return ChatButton.spot_of(_tags[seat]) if seat >= 0 and seat < _tags.size() else Rect2()
