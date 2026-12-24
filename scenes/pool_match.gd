extends TableMatch

## Uma partida de sinuca: a mesa, a mira, e a tacada acontecendo.
##
## A mesa vista de cima na altura toda da tela, sem barra no topo. De cada lado,
## uma faixa: os botões, o jogador ([PoolSeat]) e os controles, que moram em
## [PoolView] junto com a mesa.
##
## ## O que viaja é a tacada, não a mesa
##
## Como em todos os outros jogos, o que sai pela rede é o `Move` — aqui, a
## velocidade inicial da branca em dois inteiros e o ponto de batida em mais
## dois. Os dois aparelhos rodam a mesma simulação de [PoolRules] e chegam à
## mesma mesa, e repetir o histórico reconstrói a partida. Mandar as posições
## finais seria mais curto e pediria confiar no resultado que o outro lado
## calculou, que é uma porta que este app não abre em jogo nenhum.
##
## ## A tacada é assistida antes de ser resolvida
##
## `apply_move` já devolve a mesa parada, mas a tela reproduz os retratos que a
## própria simulação gravou antes de contar o que aconteceu. Uma bola que entra
## sem ser vista entrando é um ponto que aparece do nada no placar.
##
## A da máquina e a de outro aparelho começam antes: o taco delas aponta, puxa e
## empurra na mesa ([method PoolView.strike]). Em rede, a mira de quem joga também
## vai aos outros enquanto muda ([method TableMatch._send_aim]).

## Respiro depois de a mesa parar, antes de a vez seguinte começar.
const AFTER_SHOT := 0.35
## O mesmo depois da última tacada: quem ganhou vibra antes de o painel cobrir a mesa.
const AFTER_LAST := 1.6
## O mínimo que a máquina espera antes de tacar: num aparelho rápido a conta dela
## acaba antes de o jogador ver que a vez mudou.
const BOT_THINK := 0.7
## Os botões das faixas, na base de 432 de altura, e o topo deles na régua dos
## controles da [PoolView].
const BUTTON := 34.0
const BUTTON_TOP := 12.0
## A faixa de altura de cada jogador, na mesma régua: entre os botões e a roda.
const SEAT_TOP := 84.0
const SEAT_BOTTOM := SEAT_TOP + PoolSeat.TALL

## O chão e o balcão vistos de cima (`art/pool/build_pool.py`, `build_bar`), e
## quanto a imagem cobre, em unidades de mesa.
const BAR := preload("res://assets/pool/bar.jpg")
const BAR_SPAN := Vector2(3.7, 2.4)

var _rules := PoolRules.new()
## Quem escolhe a tacada da máquina, numa thread.
var _bot := Bot.new()

var _view: PoolView = null
var _bar := TextureRect.new()
## Os dois jogadores, o assento 0 à esquerda.
var _seats: Array[PoolSeat] = []
## Os botões de cada faixa: sair e relatar à esquerda, conversa e regras à direita.
var _corners: Array[HBoxContainer] = []
var _leave_button: LeaveButton = null
## A conversa fala por cima do pano, longe do meio, onde a partida fala.
var _talk: Banner = null
var _overlay: Control = null
var _overlay_title: Label = null
var _result_header: ResultHeader = null
var _again: Button = null


func _ready() -> void:
	theme = AppTheme.shared()
	# Deitada como Ludo, Uno e Metrópole, e aqui pelo motivo mais
	# literal de todos: a mesa é duas vezes mais larga que alta. Em retrato ela
	# ocuparia um terço da tela com faixa preta em cima e embaixo.
	Orientation.to_landscape(get_tree())

	_adopt_rules()
	_state = _rules.initial_state()
	_build()

	Game.begin_match()
	_take_seats(2)
	_open_aim()

	_refresh()
	Net.claim_sync()


func _exit_tree() -> void:
	_bot.abandon()
	Orientation.reset(get_tree())


## O formato vem do menu e, em rede, do `welcome` — um número por jogo, como o
## limite de rodadas de Metrópole e a regra da casa do Uno. Duas mesas com
## formatos diferentes não seriam a mesma partida, e o erro só apareceria na
## primeira bola encaçapada.
func _adopt_rules() -> void:
	_rules.format = Game.pool_format
	if Game.mode == Game.Mode.ONLINE and Net.option >= 0:
		_rules.format = Net.option
		Game.pool_format = _rules.format
	# A fita dos retratos só existe aqui: é a tela que assiste à tacada.
	_rules.trace_every = PoolRules.TRACE_EVERY


# --- montagem -----------------------------------------------------------------


func _build() -> void:
	var background := ColorRect.new()
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	background.color = AppTheme.BACKGROUND
	add_child(background)

	# O boteco em volta da mesa, atrás de tudo: vai até a borda do vidro, fora da
	# área segura.
	_bar.texture = BAR
	_bar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bar)

	var safe := SafeAreaMargin.new()
	safe.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(safe)

	var stage := Control.new()
	safe.add_child(stage)

	_view = PoolView.new()
	_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_view.state = _state
	_view.shot_aimed.connect(_on_shot_aimed)
	stage.add_child(_view)

	for seat in 2:
		var player := PoolSeat.new()
		player.avatar.side = 1.0 if seat == 0 else -1.0
		_seats.append(player)
		stage.add_child(player)
		var corner := HBoxContainer.new()
		corner.alignment = BoxContainer.ALIGNMENT_CENTER
		corner.add_theme_constant_override("separation", 3)
		_corners.append(corner)
		stage.add_child(corner)

	_banner = Banner.new()
	stage.add_child(_banner)
	_talk = Banner.new()
	stage.add_child(_talk)

	_leave_button = LeaveButton.new()
	_leave_button.confirmed.connect(_leave)
	_corners[0].add_child(_leave_button)
	_corners[0].add_child(ReportButton.new())
	if Game.mode == Game.Mode.ONLINE:
		var chat := ChatButton.new()
		chat.notice = _talk
		_corners[1].add_child(chat)
	_corners[1].add_child(MatchBar.help_button())
	for corner in _corners:
		for button: Button in corner.get_children():
			button.custom_minimum_size = Vector2(BUTTON, BUTTON)

	# Depois da vista: ela mede as faixas no mesmo sinal, e ligou primeiro.
	_view.resized.connect(_lay_out)
	_lay_out()

	_build_overlay()


func _lay_out() -> void:
	for side in 2:
		_place(_seats[side], _view.lane_rect(side, SEAT_TOP, SEAT_BOTTOM))
		var corner := _view.lane_rect(side, BUTTON_TOP, SEAT_TOP)
		_place(_corners[side], Rect2(corner.position, Vector2(corner.size.x, BUTTON)))
	var span := BAR_SPAN * _view.unit()
	_place(_bar, Rect2(_view.global_position - global_position + (_view.size - span) * 0.5, span))
	var table := _view.lane_rect(0, 0.0, PoolView.STAGE)
	var cloth := Rect2(table.size.x, 0.0, _view.size.x - table.size.x * 2.0, 46.0)
	_place(_banner, Rect2(Vector2(cloth.position.x, _view.size.y * 0.5 - 23.0), cloth.size))
	_place(_talk, Rect2(Vector2(cloth.position.x, _view.size.y * 0.14), cloth.size))


static func _place(control: Control, rect: Rect2) -> void:
	control.position = rect.position
	control.size = rect.size


func _build_overlay() -> void:
	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.visible = false
	add_child(_overlay)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(AppTheme.BACKGROUND, 0.82)
	_overlay.add_child(dim)

	# Fim de partida em papel, como nos outros jogos.
	var panel := PaperCard.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.custom_minimum_size = Vector2(320, 0)
	_overlay.add_child(panel)

	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	panel.add_child(margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", AppTheme.SPACE_M)
	margin.add_child(column)

	_overlay_title = Label.new()
	_overlay_title.theme_type_variation = &"Display"
	_overlay_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_overlay_title)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", AppTheme.SPACE_S)
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(buttons)

	var out := Button.new()
	out.text = "Sair"
	out.theme_type_variation = &"GhostButton"
	out.pressed.connect(_leave)
	buttons.add_child(out)

	_again = Button.new()
	_again.text = "Jogar de novo"
	_again.theme_type_variation = &"PrimaryButton"
	_again.pressed.connect(_restart)
	GameLock.guard(_again, Game.POOL)
	# Revanche é conversa de dois no mesmo aparelho. Em rede, quem quer jogar de
	# novo abre outra sala — mesma decisão do Ludo e de Metrópole.
	_again.visible = Game.mode != Game.Mode.ONLINE
	buttons.add_child(_again)


# --- a vez --------------------------------------------------------------------


## O visual (`Cosmetics`) de um assento, para o taco. Como no boliche: online, o
## que cada aparelho disse no aperto de mão; aqui, o do dono do aparelho no
## assento 0. Máquinas e o segundo jogador do mesmo aparelho ficam no padrão.
func seat_look(seat: int) -> Dictionary:
	return Game.seat_look(seat)


func _my_turn() -> bool:
	if Game.mode == Game.Mode.HOTSEAT:
		return true
	return PoolRules.turn_of(_state) == Game.local_seat


func _can_act() -> bool:
	return (
		_my_turn() and not _busy and not _link_down and not _abandoned
		and PoolRules.winner_of(_state) < 0
		and not _is_bot(PoolRules.turn_of(_state))
	)


func _on_shot_aimed(
	ball: int, direction: Vector2, power: float, spin := Vector2.ZERO, pocket := -1,
	spot := Vector2.INF
) -> void:
	if not _can_act():
		return
	if PoolRules.needs_call(_state) and pocket < 0:
		_banner.show_message("Toque na caçapa em que a 8 vai cair.", Banner.Kind.ALERT)
		_view.shake()
		return
	# A branca que estava na mão é posta no mesmo gesto da tacada: dois lances.
	if spot.is_finite() and not _submit(PoolRules.placement(spot)):
		return
	_submit(PoolRules.shot(ball, direction, power, spin, pocket))


## Todo lance daqui passa por aqui, e passa pela **mesma porta** que um lance de
## rede: `validate`. Um lance montado pela tela não é mais confiável que um que
## chegou pelo fio — ele só foi montado mais perto.
##
## `unseen` é a tacada que ninguém viu ser dada aqui: a da máquina.
func _submit(move: Move, unseen := false) -> bool:
	var checked := _rules.validate(_state, move.path)
	if checked == null:
		return false
	if Game.mode == Game.Mode.ONLINE:
		Net.send_move({"p": checked.path, "pr": 0}, _state.ply)
	_play(checked, unseen)
	return true


func _physics_process(_delta: float) -> void:
	if _view.enabled:
		_send_aim(_view.aim_state())


func _show_aim(at: float, aim: PackedFloat32Array) -> void:
	_view.show_aim(at, aim)


## Pôr a branca é na hora. A tacada segura a mesa até a animação acabar; com
## `unseen`, o taco de quem a deu aparece antes.
func _play(move: Move, unseen := false) -> void:
	var table := _state
	if PoolRules.kind_of(move) == PoolRules.PLACE:
		_rules.apply_move(table, move)
		Sound.play(Sound.Cue.TAP)
		_view.state = table
		return
	_busy = true
	_view.enabled = false
	_view.hint = ""
	var seat := PoolRules.turn_of(table)
	var before := PoolRules.seat_group(table, seat)
	var had := [PoolRules.trophies(table, 0).size(), PoolRules.trophies(table, 1).size()]

	var power := PoolRules.power_of(move)
	# O lance entra na partida já, e não depois do taco: uma queda de rede no meio
	# da batida mandaria um histórico sem ele. Até o contato, a tela fica com a mesa
	# de antes.
	if unseen:
		_view.state = table.clone()
	_rules.apply_move(table, move)
	if unseen:
		await _view.strike(
			PoolRules.ball_of(move), PoolRules.velocity_of(move).normalized(), power,
			PoolRules.spin_of(move), PoolRules.called_pocket_of(move)
		)
		if not is_inside_tree() or _state != table:
			return
		_view.state = table
	Sound.play(Sound.Cue.STROKE, lerpf(0.35, 1.0, power))
	_view.play(_rules.trace_spots, _rules.trace_live, _rules.trace_events)
	while is_inside_tree() and _state == table and _view.remaining_animation() > 0.0:
		await get_tree().process_frame
	# A mesa pode ter sido trocada no caminho (revanche, histórico da rede): o fim
	# desta tacada não fala mais da partida que está na tela.
	if not is_inside_tree() or _state != table:
		return
	_view.state = table
	_react(seat, had)
	_announce(seat, before)
	await _wait(AFTER_SHOT if _champion() == -1 else AFTER_LAST)
	if not is_inside_tree() or _state != table:
		return

	_busy = false
	_refresh()
	if _champion() != -1:
		_finish(_champion())


## Os avatares reagem ao que a tacada de `seat` causou; `had` são as bolas que cada
## um tinha tirado antes dela.
func _react(seat: int, had: Array) -> void:
	if _champion() != -1:
		_celebrate(_champion())
		return
	var rival := 1 - seat
	var gave := PoolRules.trophies(_state, rival).size() > int(had[rival])
	if int(_state.meta.get(PoolRules.HAND, 0)) == PoolRules.HAND_ANYWHERE or gave:
		_seats[seat].avatar.react(PoolAvatar.Mood.LAMENT)
	elif PoolRules.trophies(_state, seat).size() > int(had[seat]):
		_seats[seat].avatar.react(PoolAvatar.Mood.CHEER)
	if gave:
		_seats[rival].avatar.react(PoolAvatar.Mood.CHEER)


## O fim: quem ganhou vibra e quem perdeu lamenta, até a revanche.
func _celebrate(champion: int) -> void:
	for seat in _seats.size():
		var won := champion == seat or champion == -2
		_seats[seat].avatar.react(PoolAvatar.Mood.CHEER if won else PoolAvatar.Mood.LAMENT, INF)


## O que a tacada causou, e só quando ele não está à vista.
##
## Uma bola que entra é vista entrando; a falta não é vista nunca — a mesa
## simplesmente para e a vez troca. Sem o aviso, quem levou a falta descobre pelo
## placar, e quem a cometeu não descobre.
func _announce(seat: int, before: int) -> void:
	if int(_state.meta.get(PoolRules.HAND, 0)) == PoolRules.HAND_ANYWHERE:
		_banner.show_message(
			"%s fez falta. Branca na mão!" % _seat_name(seat), Banner.Kind.ALERT
		)
		return
	# Na Bola 8, a mesa aberta fechou: de quem é cada grupo.
	var group := PoolRules.seat_group(_state, seat)
	if PoolRules.has_cue_ball(_state) and before < 0 and group >= 0:
		_banner.show_message(
			"%s fica com as %s." % [_seat_name(seat), PoolRules.EIGHT_GROUP_NAMES[group]],
			Banner.Kind.INFO
		)


# --- bot ----------------------------------------------------------------------


## Pensa numa thread, e a mesa continua viva enquanto isso. Uma partida nova no meio
## da conta tem outra mesa e outra chamada desta função: a antiga só sai.
func _run_bot() -> void:
	_bot_pending = true
	var table := _state
	_bot.think(Game.POOL, table, Game.bot_level)
	await _wait(BOT_THINK)
	while is_inside_tree() and _state == table and _bot.thinking():
		await get_tree().process_frame
	if not is_inside_tree() or _state != table:
		return
	var choice := _bot.take_move()
	_bot_pending = false
	if not _bot_is_due():
		return
	if choice != null and _submit(choice, true) and not _busy:
		# Só pôs a branca: a vez continua dele.
		_refresh()


# --- rede ---------------------------------------------------------------------


func _ruleset() -> Ruleset:
	return _rules


func _actor() -> int:
	return PoolRules.turn_of(_state)


func _champion() -> int:
	return PoolRules.winner_of(_state)


func _on_sync_refused() -> void:
	_banner.show_message("Histórico recusado: a mesa não bate.", Banner.Kind.DANGER)


func _play_remote(move: Move) -> void:
	await _play(move, true)
	if PoolRules.kind_of(move) == PoolRules.PLACE:
		# Um instante para se ver onde ela foi posta.
		_refresh()
		await _wait(AFTER_SHOT)


## Outra mesa no lugar da de agora: a revanche, ou a volta de uma queda.
func _clear_view() -> void:
	_bot.abandon()
	_bot_pending = false
	_view.enabled = false
	_view.play([], [])
	for player in _seats:
		player.avatar.settle()


func _on_opponent_left() -> void:
	_abandoned = true
	_view.enabled = false
	_view.watching = false
	_banner.show_message("O outro jogador saiu.", Banner.Kind.ALERT)


# --- tela ---------------------------------------------------------------------


func _refresh() -> void:
	# Com a tacada na tela, a partida já é a de depois dela: a mesa, o taco e as
	# bolas caídas esperam, e o fim da tacada chama de novo.
	if _busy:
		return
	_view.state = _state
	_view.cue_look = seat_look(PoolRules.turn_of(_state))
	_view.enabled = _can_act()
	_view.watching = not _view.enabled and _champion() == -1 and not _link_down and not _abandoned
	_view.hint = _hint_text()
	var turn := PoolRules.turn_of(_state)
	for seat in _seats.size():
		var player := _seats[seat]
		player.title = _seat_name(seat)
		player.detail = _seat_detail(seat)
		player.look = {} if _is_bot(seat) else seat_look(seat)
		player.avatar.look = _outfit(seat)
		player.tint = _seat_color(seat)
		player.active = seat == turn and _champion() == -1
		player.slots = 7 if PoolRules.has_cue_ball(_state) else PoolRules.KNOCKOUT_PER_GROUP
		player.taken = _taken(seat)
	if _bot_is_due():
		_run_bot()
	_drain_incoming()


## O que a placa diz: o que fazer, na vez de quem segura o aparelho, ou de quem é
## a vez. Com a mesa andando, nada.
func _hint_text() -> String:
	if _busy or _champion() != -1:
		return ""
	if _can_act():
		return _rules.status_hint(_state)
	var turn := PoolRules.turn_of(_state)
	return "Vez da máquina" if Game.mode == Game.Mode.SOLO else "Vez de %s" % _seat_name(turn)


## O que o avatar do assento veste. Máquinas e o segundo jogador do mesmo aparelho
## ganham um visual sorteado pelo assento, como no boliche.
func _outfit(seat: int) -> Dictionary:
	if _is_bot(seat) or (Game.mode != Game.Mode.ONLINE and seat != Game.local_seat):
		return Cosmetics.random_look(seat)
	return seat_look(seat)


## As bolas que o assento já tirou: o número na Bola 8, a cor no mata-mata.
func _taken(seat: int) -> Array:
	return Array(PoolRules.trophies(_state, seat)).map(func(ball: int) -> Variant:
		return (
			PoolRules.kind_of_ball(_state, ball) if PoolRules.has_cue_ball(_state)
			else PoolRules.color_of_ball(_state, ball)
		)
	)


## A cor do assento: no mata-mata é a das bolas dele — e essa **é** a informação
## principal da tela, porque ela diz com quais bolas ele taca e quais ele tem de
## matar. Na Bola 8 os dois tacam com a mesma branca, e a cor volta a ser só
## a da bolacha.
func _seat_color(seat: int) -> Color:
	if PoolRules.has_cue_ball(_state):
		return AppTheme.COASTER
	return PoolRules.GROUP_COLORS[PoolRules.group_of(seat) % PoolRules.GROUP_COLORS.size()]


## O que falta.
##
## No mata-mata, **ao adversário**: a conta que decide a partida é quantas bolas do
## outro ainda estão na mesa, e é isso que precisa chegar a zero. Na Bola 8, ao
## próprio assento: o grupo dele, ou que ele já está na 8.
func _seat_detail(seat: int) -> String:
	if PoolRules.has_cue_ball(_state):
		var group := PoolRules.seat_group(_state, seat)
		if group < 0:
			return "mesa aberta"
		if PoolRules.on_the_eight(_state, seat):
			return "na bola 8"
		return PoolRules.EIGHT_GROUP_NAMES[group]
	var hunting := PoolRules.group_of(1 - seat)
	return "faltam %d" % PoolRules.balls_left(_state, hunting)


func _seat_name(seat: int) -> String:
	if Game.mode == Game.Mode.ONLINE:
		# Vazio até o outro se apresentar — e quem volta depois de fechar o app só
		# reaprende os nomes no `resume`. Um cartão em branco parece defeito; um
		# numerado, só alguém que ainda não disse o nome.
		var theirs := Net.name_of(seat)
		if not theirs.is_empty():
			return theirs
	if Game.mode == Game.Mode.SOLO:
		return Prefs.player_name() if seat == 0 else "Máquina"
	return "Jogador %d" % (seat + 1)


func _finish(champion: int) -> void:
	Sound.play(Sound.Cue.WIN)
	# De novo, para quem volta da rede com a partida já acabada.
	_celebrate(champion)
	_view.enabled = false
	_view.hint = ""
	if champion == -2:
		_overlay_title.text = "Empate"
	else:
		_overlay_title.text = "%s venceu" % _seat_name(champion)
	if _result_header == null:
		_result_header = ResultHeader.attach(_overlay_title, _overlay_title, _overlay)
	_overlay.visible = true
	var mood := ResultHeader.Mood.DRAW
	if champion != -2:
		var mine := Game.mode == Game.Mode.HOTSEAT or champion == Game.local_seat
		mood = ResultHeader.Mood.WIN if mine else ResultHeader.Mood.LOSS
	var stats := [
		[ResultHeader.duration_since(Game.match_started_at), "duração"],
		[str(_state.ply), "tacadas"],
	]
	_result_header.celebrate(mood, stats)
	Game.record_result(mood, stats)


func _restart() -> void:
	Game.restart_match()
	_state = _rules.initial_state()
	_busy = false
	_clear_view()
	_overlay.visible = false
	_refresh()


## O gesto de voltar pergunta, como o botão da barra. Com o fim de partida na
## tela, sai direto: não há partida a proteger atrás do painel.
func go_back() -> void:
	if _overlay.visible:
		_leave()
		return
	_leave_button.ask()


## Onde a reação do chat de `seat` aparece (ver `ChatButton`): o retrato dele.
func chat_spot(seat: int) -> Rect2:
	return ChatButton.spot_of(_seats[seat].face()) if seat >= 0 and seat < _seats.size() else Rect2()
