extends Control

## Drives one game. Both devices run the identical ruleset, so a move that
## arrives over the network is only accepted if it is also legal locally.

## Piso de espera antes de o bot jogar, mesmo que ele já tenha decidido. Sem ele
## o nível fácil responde antes de o próprio lance do jogador terminar de andar,
## e a partida vira um pingue-pongue em que ninguém vê o que aconteceu.
const BOT_MIN_THINK := 0.45
const PROMOTION_NAMES := {
	Board.Kind.QUEEN: "Dama",
	Board.Kind.ROOK: "Torre",
	Board.Kind.BISHOP: "Bispo",
	Board.Kind.KNIGHT: "Cavalo",
}

var _ruleset: Ruleset
var _state: MatchState
var _legal: Array[Move] = []
var _selection := PackedInt32Array()
var _pending_promotions: Array[Move] = []
var _outcome := Ruleset.Outcome.ONGOING
## Transient explanation for the last tap, shown instead of the usual status.
var _hint := ""
## Lado para o qual o xeque já foi anunciado, para o aviso não repetir a cada toque.
var _announced_check := -1
## Verdadeiro quando o oponente abandonou: o tabuleiro para de aceitar toques
## mesmo com a partida sem desfecho pelas regras.
var _abandoned := false
## Lances em notação, na ordem jogada. Derivado, não autoritativo: `_state.history`
## continua sendo a verdade, e isto é a leitura dela — por isso é reconstruído
## inteiro quando o resync reconstrói a partida.
var _notation := PackedStringArray()
## Lado → peças que ele capturou (inteiros de `Board.piece`).
var _captured := {}
## Lado → segundos restantes. Vazio quando a partida não tem relógio.
var _clock := {}
## Lado que perdeu no tempo, ou -1. Como o abandono, é um fim que as regras do
## tabuleiro não conhecem: `Ruleset.outcome` continua dizendo ONGOING.
var _flagged := -1
## Lado que desistiu, ou -1. A partida acaba, mas a mesa fica: quem desiste
## continua na sala para a revanche.
var _conceded := -1
## Os dois combinaram o empate.
var _agreed := false
## O lance em que propusemos empate, esperando a resposta; -1 sem proposta.
var _draw_offered := -1
## O cartão com a proposta do oponente, enquanto ela está na tela.
var _draw_card: InviteCard = null
## Último segundo desenhado, para o cartão não ser redesenhado 60 vezes por
## segundo mostrando o mesmo texto.
var _clock_shown := -1
## Aparelho deitado na mesa entre os dois jogadores, cada peça apontando para o
## dono. Só no jogo no mesmo aparelho.
var _table_mode := false

## Corrente de lances planejados, achatada em pares `[origem, destino, …]`, e a
## casa erguida enquanto o elo seguinte é montado.
##
## Guardada em casas e não como `Move`: o lance ainda não existe na posição atual,
## e só vai existir — ou não — depois que o oponente jogar. Um elo sai por vez, e
## o que falhar leva o resto junto. Ver [method _run_premove].
var _premove := PackedInt32Array()
var _premove_pick := Board.NO_SQUARE

## Teto de elos na corrente.
##
## Não é limite de memória — são oito inteiros. É limite de duas outras coisas: do
## que cabe legível no tabuleiro (quatro elos já são oito casas marcadas, com o
## número da ordem em cada destino) e do que vale a pena planejar sobre uma
## hipótese que ignora o oponente. O quinto elo pressupõe quatro lances seguidos
## do adversário sem consequência nenhuma, e a chance de ele ainda ser jogável
## quando chegar a vez dele é baixa o bastante para o plano atrapalhar mais que
## ajudar.
const PREMOVE_MAX_LINKS := 4

## O adversário local. Existe sempre; só é acionado no modo solo.
var _bot := Bot.new()
## A partida como foi para o histórico; vazio até ela acabar. Cheio, ela não é
## gravada de novo — o painel de resultado reabre por convite de revanche e por
## oponente que sai. A revisão leva junto para saber de quem são os erros que
## vão para o treino.
var _recorded_game := {}
## O desfecho desta partida já foi contado ao relay, para o Elo.
var _reported := false
## O que o relay disse do Elo desta partida, para o painel; vazio até lá.
var _rating_text := ""
## O Elo novo e a variação, quando o relay os mandou. Zero é "ainda não".
var _rating_elo := 0
var _rating_delta := 0
## Selo e números do topo do fim de partida, e o confete por cima dele.
var _result_header: ResultHeader = null
## "Ver resultado": traz de volta o cartão de fim recolhido pelo "Ver tabuleiro".
var _peek_back: Button = null
## "Bia quer revanche": a linha com a bolacha de quem pediu, acima do botão.
var _invite_row: PanelContainer = null
var _invite_coaster: Coaster = null
var _invite_label: Label = null
## A faixa de lances embaixo do tabuleiro e a fileira "Propor empate · Desistir".
var _moves_strip: MoveStrip = null
var _end_row: HBoxContainer = null
## Na tela larga, a coluna da direita com os lances e a fileira de encerrar, e
## `true` enquanto ela está na tela (`_fit_wide`).
var _aside: MatchAside = null
var _wide := false
## A volta que a tela mostra ao andar pelos lances com as setas (`_browse`): o
## número de lances jogados até ela. -1 é a posição de agora, a de jogar.
var _view_ply := -1
## O botão que pede um segundo toque para confirmar, e quando o pedido vence.
var _armed: Button = null
var _armed_until := 0
var _review: ReviewPanel = null
## Avaliação ao vivo; só existe para quem assiste xadrez.
var _live: LiveReview = null
## Um lance do bot foi pedido e ainda não foi jogado.
var _bot_pending := false
## Só no treino: volta lances.
var _undo_button: Button = null
## Treino de abertura: a linha que o bot segue enquanto a partida estiver nela.
var _book := PackedStringArray()
## O lance do livro que o bot vai jogar, no lugar da busca.
var _book_move: Move = null
## A nota da barra sem o nome da abertura, que muda a cada lance.
var _base_note := ""
var _bot_wait := 0.0

## Estado do convite de revanche. `ASKED` = pedimos e esperamos; `INVITED` = o
## oponente pediu e a resposta é nossa.
enum Rematch { IDLE, ASKED, INVITED }
var _rematch := Rematch.IDLE

## Quem perdeu cede o lugar ao primeiro da fila depois desta contagem: tempo de
## ver o resultado, curto o bastante para a mesa não esfriar.
const YIELD_SECONDS := 5
## Partida encerrada sem desfecho de tabuleiro: em andamento, ou alguém saiu.
const NO_RESULT := -2
## Lado que venceu a partida que acabou; -1 é empate. Decide quem cede o lugar.
var _winner := NO_RESULT
## Invalida a contagem em curso: troca, fila que esvaziou, partida nova.
var _yield_token := 0
var _counting := false
## Este aparelho tinha assento antes da última troca pela fila.
var _seated := true

@onready var _board: BoardView = %Board
var _match_status: MatchStatus = null
@onready var _banner: Banner = %Bar.notice
## A moeda do sorteio de cor, enquanto está na tela.
var _coin_toss: CoinToss = null
@onready var _top_last_move: LastMoveLine = %TopLastMove
@onready var _bottom_last_move: LastMoveLine = %BottomLastMove


func _ready() -> void:
	# Window.theme não desce para os Controls; o tema entra pela raiz da cena.
	theme = AppTheme.shared()
	var column: VBoxContainer = %Board.get_parent().get_parent()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	%Board.get_parent().size_flags_vertical = Control.SIZE_FILL
	column.resized.connect(_fit_board)
	_ruleset = Game.make_ruleset()
	if Game.mode == Game.Mode.ONLINE:
		# Quem assiste não tem cor: vê as brancas embaixo, como num tabuleiro de
		# transmissão, e os dois cartões com o nome de quem joga.
		Game.local_side = Board.Side.WHITE if Net.is_spectator else Net.local_side
		Net.watcher_joined.connect(_send_watch_state)
		Net.watchers_changed.connect(func(count: int) -> void: _match_status.watchers = count)
		Net.move_received.connect(_on_remote_move)
		Net.opponent_left.connect(_on_opponent_left)
		Net.rated.connect(_on_rated)
		Net.rematch_requested.connect(_on_rematch_requested)
		Net.rematch_accepted.connect(_on_rematch_accepted)
		Net.rematch_declined.connect(_on_rematch_declined)
		Net.resigned.connect(_on_resigned)
		Net.draw_message.connect(_on_draw_message)
		Net.link_lost.connect(_on_link_lost)
		Net.link_restored.connect(_on_link_restored)
		Net.sync_received.connect(_apply_sync)
		# Os nomes chegam **depois** da tela: quem entra se apresenta no `ready` e
		# quem volta no `resumed`, e os dois caem no meio de uma partida já
		# desenhada. Sem isto o cartão só se corrigia no lance seguinte.
		Net.names_changed.connect(_refresh)
		Net.queue_changed.connect(_refresh_next_up)
		Net.seat_swapped.connect(_on_seat_swapped)
		# A foto do outro chega depois do nome: é um download à parte.
		Account.remote_avatar_loaded.connect(_refresh)
		# Orientação decidida pelo lado que se joga, e não por botão: em rede as
		# pretas veem o tabuleiro do lado delas, e é o único arranjo certo.
		_board.flipped = Game.local_side == Board.Side.BLACK
		_seated = not Net.is_spectator
		_attach_live()
	elif Game.mode == Game.Mode.SOLO:
		# Contra o bot vale a mesma regra: quem escolheu jogar de pretas vê o
		# tabuleiro do lado das pretas.
		_board.flipped = Game.local_side == Board.Side.BLACK
	if Game.training:
		_attach_live()

	# Modo mesa é o jogo no mesmo aparelho: cada peça e o cartão de cima apontam
	# para o dono, e o aparelho fica parado sobre a mesa. Em rede cada um vê a
	# própria tela e nada disso faz sentido.
	# No computador nunca: lá não há mesa (`Game.desktop`), e o treino sozinho,
	# que joga os dois lados no mesmo modo, fica de pé para quem está sentado.
	_table_mode = Game.mode == Game.Mode.HOTSEAT and not Game.training and not Game.desktop
	_board.table_mode = _table_mode
	%TopTag.upside_down = _table_mode
	_top_last_move.upside_down = _table_mode

	_board.ruleset = _ruleset
	_board.square_tapped.connect(_on_square_tapped)
	_board.outside_tapped.connect(_on_outside_tapped)
	%Bar.leave_confirmed.connect(_exit)
	%Bar.leave.extras = _end_options
	%RematchButton.pressed.connect(_request_rematch)
	if Game.mode == Game.Mode.ONLINE:
		%RematchDeclineButton.add_sibling(ShopPanel.offer(%RematchButton, self))
	Account.games_changed.connect(_refresh_rematch)
	Account.games_changed.connect(_refresh_next_up)
	%RematchDeclineButton.pressed.connect(_decline_rematch)
	%ResultExitButton.pressed.connect(_exit)
	%ReviewButton.pressed.connect(_open_review)
	%QueueButton.pressed.connect(_on_next_up_pressed)
	%NextUpButton.pressed.connect(_on_next_up_pressed)
	%PromotionLayer.visible = false
	%ResultLayer.visible = false
	_build_result_header()
	_build_move_strip()
	get_viewport().size_changed.connect(_fit_wide)
	# Adiado: no `_ready` a cena ainda está montando os filhos, e a engine recusa
	# mudar de pai no meio disso.
	_fit_wide.call_deferred()

	# A barra sabe o nome do jogo, o relógio da partida e o código da sala, mas só
	# depois de `begin_match()`: é ele que decide se esta partida começa agora ou
	# se é a de antes, retomada.
	Game.begin_match()
	%Bar.bind()
	_match_status = %Bar.status
	_match_status.round_word = "Lance"
	if Game.mode == Game.Mode.SOLO:
		_match_status.note = "contra o bot %s" % Bot.level_label(Game.game_id, Game.current_bot_level())
	if Game.training:
		_match_status.note = "treino" + ("" if _match_status.note.is_empty() else ", " + _match_status.note)
		_base_note = _match_status.note
		_book = Game.training_line
		_undo_button = Button.new()
		_undo_button.text = "Desfazer lance"
		_undo_button.theme_type_variation = &"GhostButton"
		_undo_button.custom_minimum_size.y = 48
		_undo_button.focus_mode = Control.FOCUS_NONE
		_undo_button.pressed.connect(_undo)
		%QueueButton.add_sibling(_undo_button)
	_match_status.watchers = Net.watcher_count if Game.mode == Game.Mode.ONLINE else 0

	_new_game()
	# Depois de montar a partida: quem entrou numa que já estava em curso recebeu o
	# histórico antes desta cena existir, e ele ficou guardado esperando.
	Net.claim_sync()

	# A cor saiu na moeda (`pairing.gd`): mostra o sorteio na primeira partida da
	# sala. A revanche troca as cores sem moeda, e quem volta de uma queda já sabia
	# a sua.
	if (
		Game.mode == Game.Mode.ONLINE and not Net.is_spectator and not Game.match_resumed
		and Game.entry_of(Game.game_id).get("coin_toss", false)
	):
		_coin_toss = CoinToss.play(
			self, Game.local_side, Board.Kind.PAWN if _ruleset is ChessRules else Board.Kind.MAN
		)


func _new_game() -> void:
	# Uma busca em andamento pertence à partida que acabou. Abandonar antes de
	# trocar o estado é o que impede o lance dela de cair no tabuleiro novo.
	_bot.abandon()
	_bot_pending = false
	_book_move = null
	_recorded_game = {}
	_reported = false
	_rating_text = ""
	_rating_elo = 0
	_rating_delta = 0
	_state = _ruleset.initial_state()
	_selection.clear()
	_hint = ""
	_announced_check = -1
	_abandoned = false
	_board.cancel_animation()
	_pending_promotions.clear()
	_outcome = Ruleset.Outcome.ONGOING
	_board.last_move = PackedInt32Array()
	_notation = PackedStringArray()
	_captured = _empty_captured()
	_clock = _fresh_clock()
	_flagged = -1
	_conceded = -1
	_agreed = false
	_clear_draw_offer()
	_clock_shown = -1
	_clear_premove()
	_rematch = Rematch.IDLE
	_refresh_rematch()
	_winner = NO_RESULT
	_cancel_yield()
	set_process(Game.has_clock() or Game.mode == Game.Mode.SOLO)
	%PromotionLayer.visible = false
	%ResultLayer.visible = false
	_peek(false)
	_refresh_next_up()
	_banner.hide_message()
	_recompute()


func _empty_captured() -> Dictionary:
	return {Board.Side.WHITE: [], Board.Side.BLACK: []}


func _fresh_clock() -> Dictionary:
	var initial := Game.clock_initial()
	return {Board.Side.WHITE: initial, Board.Side.BLACK: initial}


## Anota o lance e recolhe o que ele capturou. Tem de rodar **antes** de aplicar:
## depois, a peça capturada já saiu do tabuleiro, a de origem já se moveu, e a
## desambiguação da notação (quais outras peças alcançavam a mesma casa) deixa de
## ser respondível.
##
## `into` é mutado; a notação volta pelo retorno, porque `PackedStringArray` é
## valor em GDScript e um `append` dentro daqui não sairia daqui.
func _record(state: MatchState, move: Move, into: Dictionary) -> String:
	var mover := state.side_to_move
	for square in move.captured:
		into[mover].append(state.squares[square])
	return _ruleset.notation(state, move)


# --- relógio -----------------------------------------------------------------


## Só o lado da vez consome tempo, e só enquanto a partida está de fato correndo.
##
## A pausa durante uma reconexão não é detalhe: sem ela, quem trocasse de Wi-Fi
## para 4G no meio da partida voltaria já derrotado no relógio — e o relay foi
## construído justamente para essa troca não custar a partida.
func _process(delta: float) -> void:
	_tick_bot(delta)
	if not _clock_running():
		return

	var side: int = _state.side_to_move
	_clock[side] = maxf(0.0, float(_clock[side]) - delta)
	if _clock[side] <= 0.0:
		_flag(side)
		return

	var whole := int(ceilf(float(_clock[side])))
	if whole != _clock_shown:
		_clock_shown = whole
		_refresh_cards()


func _clock_running() -> bool:
	if not Game.has_clock() or _flagged >= 0 or _abandoned:
		return false
	if _outcome != Ruleset.Outcome.ONGOING or %PromotionLayer.visible:
		return false
	# A moeda do sorteio cobre a mesa por quase três segundos, e quem sai de
	# brancas ainda está lendo a própria cor. O relógio só anda depois que ela some.
	if is_instance_valid(_coin_toss):
		return false
	return Game.mode != Game.Mode.ONLINE or Net.connected


## Cair no tempo é derrota, mesmo com a posição ganha — mas não quando o outro
## lado não tem com que dar mate. Aí é empate, e ignorar isso transformaria um
## empate teórico numa derrota inventada pelo cronômetro.
func _flag(side: int) -> void:
	_flagged = side
	_clock[side] = 0.0
	_board.cancel_animation()
	set_process(false)

	var winner := Board.opponent(side)
	var title := "Tempo esgotado"
	var detail := "%s ficaram sem tempo." % ("Brancas" if side == Board.Side.WHITE else "Pretas")
	if Game.mode != Game.Mode.HOTSEAT and not Net.is_spectator:
		detail = "Você perdeu no tempo." if side == Game.local_side else "O oponente perdeu no tempo."
	if _ruleset is ChessRules and not (_ruleset as ChessRules).can_mate(_state, winner):
		title = "Empate"
		detail = "Tempo esgotado, mas o outro lado não tem material para dar mate."
		winner = -1
	_report_result(winner)
	_show_overlay(title, detail, true)
	_refresh()


func _clock_text(side: int) -> String:
	if not Game.has_clock():
		return ""
	var remaining := float(_clock.get(side, 0.0))
	# Abaixo de 20s os décimos aparecem: é quando a diferença entre "dá tempo" e
	# "não dá" deixa de ser medida em minutos.
	if remaining < 20.0:
		return "%0.1f" % remaining
	return "%d:%02d" % [int(remaining) / 60, int(remaining) % 60]


# --- input -------------------------------------------------------------------


func _on_square_tapped(square: int) -> void:
	# Olhando um lance passado, o toque traz a posição de agora de volta, e não
	# joga: a peça ali talvez nem esteja mais naquela casa.
	if _view_ply >= 0:
		_browse(_state.history.size())
		return
	# Quem assiste olha. Sem esta linha o toque selecionaria peça — e, com a cor
	# de mentira que o espectador recebe, até jogaria um lance só no aparelho dele.
	if Net.is_spectator:
		return
	if _abandoned or _flagged >= 0 or _outcome != Ruleset.Outcome.ONGOING:
		return
	if %PromotionLayer.visible:
		return
	# Fora da nossa vez o toque ainda serve para alguma coisa: planejar o lance
	# seguinte. Onde o pré-movimento não vale, `_on_premove_tapped` não faz nada,
	# e o tabuleiro segue mudo como antes.
	if not _is_local_turn():
		_on_premove_tapped(square)
		return

	if _selection.is_empty():
		_try_select(square)
		_refresh()
		return

	var alias := _castling_alias(square)
	if alias != Board.NO_SQUARE:
		square = alias

	var extended := _selection.duplicate()
	extended.append(square)
	var matches := _moves_with_prefix(extended)
	if matches.is_empty():
		# Tapping elsewhere either picks another piece or clears the selection.
		_selection.clear()
		_try_select(square)
		_refresh()
		return

	_selection = extended
	var complete: Array[Move] = []
	var has_continuation := false
	for move in matches:
		if move.path.size() == extended.size():
			complete.append(move)
		else:
			has_continuation = true

	# Um único lance ainda casando com o prefixo significa que **não sobrou
	# escolha**: os saltos que faltam são forçados. Pedir mais toques aí não é
	# oferecer uma decisão, é esconder o lance atrás de uma pergunta sem
	# alternativa — e era o que fazia uma captura dupla parecer recusada, porque
	# tocar na casa de destino não movia nada e a tela não dizia por quê.
	if matches.size() == 1 and has_continuation:
		_play(matches[0], true)
		_refresh()
		return

	if not has_continuation and not complete.is_empty():
		# More than one "complete" move means identical paths differing only by
		# the promotion piece — a chess pawn reaching the last rank. Anything
		# else is a single move to play.
		var promotions := {}
		for move in complete:
			promotions[move.promotion] = move
		if promotions.size() > 1:
			_ask_promotion(complete)
		else:
			_play(complete[0], true)
	elif has_continuation:
		# Sobrou rota a escolher. Sem uma palavra aqui, o jogador fica olhando
		# uma peça que não andou, sem saber que o lance ainda não terminou.
		_hint = "A captura continua: toque na próxima casa."
		_banner.show_message(_hint, Banner.Kind.INFO)
	_refresh()


## With the king selected, tapping your own rook means "castle" — that is how
## most people do it, and how the big chess sites accept it. Without this the
## tap lands on a square with no move attached, the selection is dropped, and
## castling looks broken even though the move was generated.
func _castling_alias(square: int) -> int:
	if _selection.size() != 1:
		return Board.NO_SQUARE
	var piece := _state.squares[square]
	if piece == 0 or Board.side_of(piece) != _state.side_to_move:
		return Board.NO_SQUARE
	if Board.kind_of(piece) != Board.Kind.ROOK:
		return Board.NO_SQUARE

	for move in _moves_with_prefix(_selection):
		if _castle_rook(move, _state.side_to_move) == square:
			return move.to_square()
	return Board.NO_SQUARE


## A casa da torre que o roque move, ou nenhuma se o lance não é roque.
static func _castle_rook(move: Move, side: int) -> int:
	if not move.tags.has("castle"):
		return Board.NO_SQUARE
	var home := 0 if side == Board.Side.WHITE else 56
	return home + 7 if move.tags["castle"] == "king" else home


## A tap that selects nothing used to be indistinguishable from a frozen board.
## In check that is most of the army — you are down to the handful of pieces that
## can answer it — so the board has to say why instead of going quiet.
func _try_select(square: int) -> void:
	var start := PackedInt32Array([square])
	if not _moves_with_prefix(start).is_empty():
		_selection = start
		_hint = ""
		Sound.play(Sound.Cue.TAP)
		return
	var piece := _state.squares[square]
	if piece == 0 or Board.side_of(piece) != _state.side_to_move:
		# Toque no vazio não faz som: quem errou o alvo por um dedo não precisa de
		# uma notificação disso, e num tabuleiro de 64 casas isso acontece o tempo
		# todo.
		_hint = ""
		return
	_hint = "Essa peça não tem lance legal agora."
	if _ruleset is CheckersRules and not _legal.is_empty() and _legal[0].is_capture():
		_hint = "Captura obrigatória: jogue a peça que come mais peças."
	elif _check_square() != Board.NO_SQUARE:
		_hint = "Você está em xeque: só valem lances que respondam ao xeque."
	Sound.play(Sound.Cue.ALERT)
	_banner.show_message(_hint, Banner.Kind.ALERT)


func _moves_with_prefix(prefix: PackedInt32Array) -> Array[Move]:
	var found: Array[Move] = []
	for move in _legal:
		if move.starts_with(prefix):
			found.append(move)
	return found


func _ask_promotion(options: Array[Move]) -> void:
	_pending_promotions = options
	for child in %PromotionRow.get_children():
		child.queue_free()
	for move in options:
		var button := Button.new()
		button.text = PROMOTION_NAMES.get(move.promotion, "Promover")
		button.custom_minimum_size = Vector2(0, 56)
		button.pressed.connect(_choose_promotion.bind(move))
		%PromotionRow.add_child(button)
	%PromotionLayer.visible = true


func _choose_promotion(move: Move) -> void:
	%PromotionLayer.visible = false
	_pending_promotions.clear()
	_play(move, true)
	_refresh()


# --- bot ---------------------------------------------------------------------


## Põe o bot a pensar quando a vez virar dele. Chamado no fim de `_recompute()`,
## que é o único lugar por onde toda mudança de posição passa — o lance do
## jogador, a partida nova e a revanche entram todos por ali.
func _maybe_think() -> void:
	if _bot_pending or not Game.bot_turn(_state.side_to_move):
		return
	if _outcome != Ruleset.Outcome.ONGOING or _flagged >= 0:
		return
	_bot_pending = true
	_bot_wait = BOT_MIN_THINK
	var book := _book_next()
	if not book.is_empty():
		_book_move = (_ruleset as ChessRules).move_from_uci(_state, book)
		return
	# Começa junto com a animação do lance do jogador, e não depois dela: o tempo
	# que a peça leva para andar é tempo de busca de graça.
	_bot.think(Game.game_id, _state, Game.current_bot_level(), _bot_budget())


## Teto de reflexão vindo do relógio do próprio bot. Um vigésimo do que resta dá
## cerca de vinte lances de folga a qualquer altura da partida, e é o que impede
## que ele perca no tempo num ritmo curto — a busca não olha o cronômetro, então
## quem olha por ela é a partida.
##
## Zero quer dizer "sem teto": é o caso sem relógio, e aí o nível manda sozinho.
func _bot_budget() -> int:
	if not Game.has_clock():
		return 0
	return maxi(80, int(float(_clock[Game.bot_side]) * 1000.0 / 20.0))


## O lance do bot entra quando três coisas coincidem: ele decidiu, o piso de
## espera passou, e o lance anterior terminou de andar. As duas últimas não são
## enfeite — um lance que aparece antes de o anterior pousar apaga o anterior da
## tela, e o jogador nunca vê o que ele mesmo jogou.
func _tick_bot(delta: float) -> void:
	if not _bot_pending:
		return
	_bot_wait -= delta
	if _bot_wait > 0.0 or _board.remaining_animation() > 0.0:
		return
	var chosen := _book_move if _book_move != null else _bot.take_move()
	_book_move = null
	if chosen == null:
		return
	_bot_pending = false

	# Revalidado contra a própria lista legal, como um lance que chega pela rede.
	# A busca trabalhou sobre um clone, e um clone é uma posição paralela: ela
	# *deveria* ser a mesma, e "deveria" não é o que se aplica no tabuleiro.
	for candidate in _legal:
		if candidate.same_as(chosen):
			_play(candidate, false)
			_refresh()
			return
	push_error("Lance do bot recusado: %s" % chosen)


# --- lance planejado ---------------------------------------------------------


## Pré-movimento: escolher o lance enquanto o oponente pensa, para ele sair no
## instante em que a vez chega. Num ritmo curto é o que separa um final jogável
## de uma corrida de toque.
##
## Só em rede e só no xadrez. No mesmo aparelho não existe espera — a vez do
## outro é o outro jogador ali do lado, com o mesmo tabuleiro na frente. E nas
## damas a captura é obrigatória: o lance do oponente decide qual pedra *tem* de
## mover, então quase todo plano nasceria ilegal, e um recurso que falha na
## maioria das vezes atrapalha mais do que ajuda.
func _premove_allowed() -> bool:
	# Aba Você › "Planejar lance (premove)".
	if not Prefs.premove_on():
		return false
	# Com a moeda na tela a cor ainda está saindo: quem planeja antes de ver o
	# resultado planeja às cegas.
	if is_instance_valid(_coin_toss):
		return false
	return (
		Game.mode == Game.Mode.ONLINE
		and Net.connected
		and _ruleset is ChessRules
		and _state.side_to_move != Game.local_side
	)


func _on_premove_tapped(square: int) -> void:
	if not _premove_allowed():
		return
	var planned := _premove_state()
	if _premove_pick == Board.NO_SQUARE:
		if _premove_owns(planned, square):
			# Corrente cheia: o toque na própria peça não pode virar um elo, e
			# também não pode apagar um — apagar aqui faria o jogador perder o
			# quarto lance por tentar montar o quinto. Ele é recusado em voz alta.
			if _premove_links() >= PREMOVE_MAX_LINKS:
				_banner.show_message(
					"A sequência planejada já tem %d lances." % PREMOVE_MAX_LINKS,
					Banner.Kind.ALERT
				)
				return
			_premove_pick = square
		elif _premove_origin_link(square) >= 0:
			# Tocar de novo na peça planejada — ela continua desenhada na origem —
			# desfaz o plano **dela**: o elo e os que vieram depois, que foram
			# escolhidos numa posição que pressupunha este.
			_premove.resize(_premove_origin_link(square) * 2)
		elif not _premove.is_empty():
			# O toque que não continua a corrente **apaga o último elo**, e não a
			# corrente inteira.
			#
			# Com um lance só, os dois são a mesma coisa — e era o gesto documentado:
			# qualquer toque fora cancela, sem gastar um botão numa tela que não tem
			# espaço para ele. Encadeando, apagar tudo passa a ser caro demais para um
			# toque errado: quatro decisões perdidas de uma vez. Voltando um elo por
			# toque, cancelar tudo continua possível (são N toques) e desfazer um
			# engano custa um só.
			_premove = _premove.slice(0, _premove.size() - 2)
		_refresh()
		return
	# O destino vem **antes** da troca de peça: na recaptura o destino é uma casa
	# com peça nossa, e o toque nela tem de armar o lance, não erguer a outra
	# peça. É a ordem do chessground, pelo mesmo motivo.
	var target := _premove_castle_target(planned, square)
	if square == _premove_pick:
		_premove_pick = Board.NO_SQUARE
	elif _premove_find(planned, _premove_pick, target, true) != null:
		_premove.append(_premove_pick)
		_premove.append(target)
		_premove_pick = Board.NO_SQUARE
	elif _premove_owns(planned, square):
		_premove_pick = square
	else:
		# Destino que a hipótese não oferece: o elo não nasce. Sem isto, o toque
		# armava um lance que a revalidação recusaria depois — e o jogador só
		# descobriria na vez seguinte, quando o plano inteiro fosse descartado.
		_premove_pick = Board.NO_SQUARE
	_refresh()


## Com o rei erguido, tocar na torre é rocar — como na vez de verdade
## ([method _castling_alias]). Devolve a casa de destino do rei, ou a própria
## casa tocada quando não há roque com aquela torre.
func _premove_castle_target(state: MatchState, square: int) -> int:
	for move in _premove_moves_in(state, _premove_pick):
		if _castle_rook(move, Game.local_side) == square:
			return move.to_square()
	return square


## A peça é nossa **na hipótese**, que não é a posição de verdade: com elos já
## planejados, a peça de d2 está em d4, e é d4 que o dedo precisa achar.
func _premove_owns(state: MatchState, square: int) -> bool:
	var piece := state.squares[square]
	return piece != 0 and Board.side_of(piece) == Game.local_side


func _clear_premove() -> void:
	_premove = PackedInt32Array()
	_premove_pick = Board.NO_SQUARE


## O primeiro elo que sai de `square`, ou -1.
func _premove_origin_link(square: int) -> int:
	for index in range(0, _premove.size(), 2):
		if _premove[index] == square:
			return index / 2
	return -1


## Tocar fora das casas desfaz o plano inteiro, de uma vez: é o gesto do Lichess
## e do Chess.com. Num celular em pé sobra uma faixa vazia acima e abaixo da
## grade, e antes ela não respondia — o plano parecia preso.
func _on_outside_tapped() -> void:
	if _premove.is_empty() and _premove_pick == Board.NO_SQUARE:
		return
	_clear_premove()
	_refresh()


## Quantos elos a corrente tem.
func _premove_links() -> int:
	return _premove.size() / 2


## A posição hipotética sobre a qual o **próximo** elo é escolhido: a de agora com
## a vez trocada, e com todos os elos já planejados aplicados por cima.
##
## É hipótese em dois níveis, e os dois são assumidos:
##
## - a vez é nossa, quando na verdade é do oponente;
## - o oponente **não joga** entre um elo e o seguinte.
##
## A segunda é grosseira e é justamente o que torna a corrente barata: simular o
## que o oponente faria exigiria uma busca por elo, e a resposta dela seria um
## chute de qualquer forma. O preço é pago na hora certa — cada elo é revalidado
## contra a lista legal de verdade no instante em que sai, e o primeiro que não
## existir mais leva a corrente inteira junto.
##
## O `ep` é zerado a cada elo pelo mesmo motivo que no primeiro: o direito de
## *en passant* pertence a quem joga na posição real, e aqui ninguém jogou.
func _premove_state() -> MatchState:
	var hypothetical := _state.clone()
	_premove_take_turn(hypothetical)
	for index in range(0, _premove.size(), 2):
		var link := _premove_find(hypothetical, _premove[index], _premove[index + 1], true)
		if link == null:
			break
		_ruleset.apply_move(hypothetical, link)
		_premove_take_turn(hypothetical)
	return hypothetical


## Devolve a vez a nós e apaga o *en passant*. Ver [method _premove_state].
func _premove_take_turn(state: MatchState) -> void:
	state.side_to_move = Game.local_side
	state.meta["ep"] = Board.NO_SQUARE


## O lance desta posição que vai de `from` a `to`, ou nulo se ele não existe.
##
## Promoção planejada vira dama: é a escolha em quase toda partida, e a única que
## dá para assumir sem perguntar. Perguntar aqui pararia o lance justamente para
## gastar o tempo que o plano existia para economizar.
##
## `planning` procura entre os lances **planejáveis** da hipótese
## ([method ChessRules.premove_candidates]); sem ele, entre os legais — que é a
## conferência da hora de jogar.
func _premove_find(state: MatchState, from: int, to: int, planning := false) -> Move:
	var fallback: Move = null
	var moves := _premove_moves_in(state, from) if planning else _ruleset.generate_moves(state)
	for move in moves:
		if move.from_square() != from or move.to_square() != to:
			continue
		if move.promotion == Board.Kind.QUEEN:
			return move
		if fallback == null:
			fallback = move
	return fallback


## Os lances que a peça teria se a vez já fosse nossa, na posição em que os elos
## anteriores já aconteceram. Serve para o jogador ver para onde a peça pode ir;
## sem isso, planejar seria adivinhar.
func _premove_moves(from: int) -> Array[Move]:
	return _premove_moves_in(_premove_state(), from)


func _premove_moves_in(state: MatchState, from: int) -> Array[Move]:
	if from == Board.NO_SQUARE:
		return []
	return (_ruleset as ChessRules).premove_candidates(state, from)


## O primeiro elo sai assim que a vez chega — mas depois de o lance do oponente
## terminar de andar. É o lance dele que o jogador está esperando ver, e cortá-lo
## pela metade esconderia justamente a informação que motivou o plano.
##
## Sai **um** elo por vez, e o resto da corrente fica esperando a vez seguinte. O
## que não pode acontecer é a corrente sobreviver ao elo que falhou: os elos
## seguintes foram escolhidos numa posição que pressupunha o anterior, e jogar o
## segundo sem o primeiro é jogar um lance que ninguém planejou.
func _run_premove() -> void:
	if _premove.size() < 2:
		return
	var wait := _board.remaining_animation()
	if wait > 0.0:
		var expected := _state.ply
		var clock_before := float(_clock[Game.local_side])
		await get_tree().create_timer(wait).timeout
		if _state.ply != expected or _premove.size() < 2:
			return
		# A espera é para o jogador **ver** o lance do oponente, e não pode custar
		# relógio: o premove existe para sair em tempo zero. Devolvido aqui, antes
		# de `_play`, ele viaja certo no lance para o outro aparelho.
		#
		# O valor de antes, e não a duração da espera: o relógio pode ter ficado
		# parado nela (moeda na tela, link caído), e somar `wait` daria tempo que
		# ninguém gastou.
		if Game.has_clock():
			_clock[Game.local_side] = maxf(float(_clock[Game.local_side]), clock_before)
	# Link caído na espera: a corrente fica. A vez continua nossa e o oponente não
	# tem como jogar; quando o link volta, [method _on_link_restored] a solta.
	if Game.mode == Game.Mode.ONLINE and not Net.connected and not _abandoned:
		return
	if not _is_local_turn() or _outcome != Ruleset.Outcome.ONGOING or _abandoned or _flagged >= 0:
		_clear_premove()
		_refresh()
		return

	var head := _premove_find(_state, _premove[0], _premove[1])
	if head == null:
		# Acontece o tempo todo e não é erro: o lance do oponente tornou o plano
		# impossível. O aviso existe para o jogador não concluir que o toque dele
		# se perdeu no caminho.
		var lost := _premove_links()
		_clear_premove()
		_banner.show_message(
			"O lance planejado deixou de ser possível."
			if lost == 1
			else "O lance planejado deixou de ser possível — a sequência inteira saiu.",
			Banner.Kind.ALERT
		)
		_refresh()
		return
	_premove = _premove.slice(2)
	_premove_pick = Board.NO_SQUARE
	_play(head, true)
	_refresh()


# --- game flow ---------------------------------------------------------------


## As peças tomadas voam do tabuleiro até a fileira da etiqueta de quem
## capturou, saindo quando a peça que captura chega na casa.
func _fly_captures(taken: Array, mover: int) -> void:
	if taken.is_empty():
		return
	var card: PlayerTag = %BottomTag if _bottom_side() == mover else %TopTag
	if not card.is_visible_in_tree():
		return
	var land := card.get_global_transform() * Vector2(
		card.size.x * 0.55, card.size.y * 0.5 + PlayerTag.CAPTURED_Y
	)
	var board_to_screen := _board.get_global_transform()
	for entry in taken:
		var rect := _board.rect_of(int(entry[0]))
		PieceFlight.launch(
			self, int(entry[1]), board_to_screen * rect.get_center(), land,
			rect.size.x, PlayerTag.CAPTURED_SIZE, _board.remaining_animation() * 0.7
		)


func _play(move: Move, broadcast: bool) -> void:
	# As peças capturadas somem do estado ao aplicar o lance; a animação precisa
	# saber o que havia ali para poder mostrá-las desaparecendo.
	var taken := []
	for square in move.captured:
		taken.append([square, _state.squares[square]])

	# Índice do lance na partida, capturado antes de aplicá-lo. Vai junto na
	# mensagem para que um lance que chegue duas vezes — o que uma reconexão
	# torna comum — seja reconhecido como repetido em vez de recusado.
	var index := _state.history.size()
	var mover := _state.side_to_move
	# Um lance novo (o do outro lado, quase sempre) volta a tela para a posição de
	# agora antes de animar: a animação sai da posição de agora.
	if _view_ply >= 0:
		_view_ply = -1
		_board.state = _state
		_board.refresh()
	var off_book := _off_book(move)
	_notation.append(_record(_state, move, _captured))
	# Antes de aplicar: `is_capture()` lê o lance, não o tabuleiro, mas o som tem
	# de sair junto com a animação, e ela começa duas linhas abaixo.
	Sound.play(Sound.Cue.CAPTURE if move.is_capture() else Sound.Cue.MOVE)
	_ruleset.apply_move(_state, move)
	# A proposta de empate valia para a posição de antes.
	_clear_draw_offer()
	_board.last_move = move.path.duplicate()
	_board.play_move(move.path, taken, move.promotion != 0)
	_fly_captures(taken, mover)
	_selection.clear()
	# A peça erguida para o plano era da posição de antes. Sobrevivendo ao lance
	# do oponente, a marca ficava na casa mesmo com ele capturando ali — e o
	# tabuleiro acendia os destinos da peça **dele**. A corrente já armada fica:
	# ela é revalidada elo a elo quando sai.
	_premove_pick = Board.NO_SQUARE
	_hint = ""
	# O incremento entra depois do lance, para quem jogou. É o que torna partida
	# curta jogável num celular: sem ele os últimos lances viram corrida de toque.
	if Game.has_clock():
		_clock[mover] = float(_clock[mover]) + Game.clock_increment()
		_clock_shown = -1
	if broadcast and Game.mode == Game.Mode.ONLINE:
		Net.send_move(move.to_dict(), index, _clock_pair())
	_recompute()
	if not off_book.is_empty():
		_banner.show_message("Fora do livro: a linha joga %s" % off_book, Banner.Kind.ALERT)


## `[brancas, pretas]` em segundos, ou vazio sem relógio.
func _clock_pair() -> Array:
	if not Game.has_clock():
		return []
	return [float(_clock[Board.Side.WHITE]), float(_clock[Board.Side.BLACK])]


## O outro aparelho é a autoridade sobre o próprio relógio, então o que chega
## substitui o que temos em vez de ser mediado — a deriva entre dois cronômetros
## livres cresce a partida inteira, e um lance é a oportunidade natural de zerá-la.
func _adopt_clocks(clocks: Array) -> void:
	if not Game.has_clock() or clocks.size() != 2:
		return
	_clock[Board.Side.WHITE] = float(clocks[0])
	_clock[Board.Side.BLACK] = float(clocks[1])
	_clock_shown = -1


func _recompute() -> void:
	_legal = _ruleset.generate_moves(_state)
	_outcome = _ruleset.outcome(_state)
	# Desistência e empate combinado não estão na posição: são decisões de quem
	# joga, e valem por cima dela.
	if _outcome == Ruleset.Outcome.ONGOING and _conceded >= 0:
		_outcome = Ruleset.Outcome.BLACK_WINS if _conceded == Board.Side.WHITE else Ruleset.Outcome.WHITE_WINS
	elif _outcome == Ruleset.Outcome.ONGOING and _agreed:
		_outcome = Ruleset.Outcome.DRAW
	if _live != null:
		_live.follow(_state.history)
	if Game.training and _match_status != null:
		var opening := Openings.name_for(_played_uci())
		_match_status.note = _base_note if opening.is_empty() else "%s · %s" % [_base_note, opening]
	if _outcome != Ruleset.Outcome.ONGOING:
		_show_result()
	_refresh()
	_maybe_think()


## Espera o lance terminar de andar antes de cobrir o tabuleiro. O lance que
## decide a partida é o que o jogador mais quer ver, e é justamente o que um
## painel imediato esconderia.
func _show_result() -> void:
	# No treino o empate é só um aviso; o mate ganha o cartão, e o "Ver tabuleiro"
	# dele devolve a mesa para desfazer.
	if Game.training and _outcome == Ruleset.Outcome.DRAW:
		_banner.show_message(_ruleset.outcome_text(_outcome), Banner.Kind.ALERT, true)
		return
	# Na hora, e não depois da animação: quem fecha o app no lance do mate não
	# pode levar o relato junto.
	match _outcome:
		Ruleset.Outcome.WHITE_WINS:
			_report_result(Board.Side.WHITE)
		Ruleset.Outcome.BLACK_WINS:
			_report_result(Board.Side.BLACK)
		Ruleset.Outcome.DRAW:
			_report_result(-1)
	var wait := _board.remaining_animation()
	if wait > 0.0:
		var expected := _state.ply
		await get_tree().create_timer(wait).timeout
		if _abandoned or _outcome == Ruleset.Outcome.ONGOING or _state.ply != expected:
			return
	_show_overlay(_ruleset.outcome_text(_outcome), _result_detail(), not Game.training)


## Um único painel para todo fim de partida — vitória, empate ou abandono. Sair
## no meio é um desfecho como qualquer outro, e merece o mesmo tratamento: quem
## ficou precisa saber por que o tabuleiro parou de responder.
func _show_overlay(title: String, detail: String, allow_rematch: bool) -> void:
	# Todo fim de partida passa aqui. Sem isto, aceitar um cartão que sobrou na tela
	# trocaria por empate uma partida já decidida no tempo ou por abandono.
	_clear_draw_offer()
	_peek(false)
	%ResultTitle.text = title
	# O painel reabre (convite de revanche, oponente que sai); o Elo que já
	# chegou não pode sumir dele.
	%ResultDetail.text = detail
	# Abandono e saída não têm vencedor decidido no tabuleiro: o cartão fica só
	# com o texto, sem selo nem números.
	_result_header.visible = _winner != NO_RESULT
	_result_header.show_result(_result_mood(), _result_stats())
	# O treino desfaz lances: a partida não é uma que aconteceu.
	if not Game.training:
		_record_game(title, detail)
	# Quem assiste não pede revanche: ele segue a dos jogadores, se ela vier.
	allow_rematch = allow_rematch and not Net.is_spectator
	%RematchButton.visible = allow_rematch
	# Só xadrez: a revisão é do Stockfish, e ele não joga damas. Nem para quem
	# assiste: a partida não é dele, e a revanche dos jogadores pode trocar o
	# histórico por baixo do painel aberto.
	%ReviewButton.visible = (
		_ruleset is ChessRules and not _state.history.is_empty() and not Net.is_spectator
	)
	# Só quando o painel **abre**. Ele é reaberto por convite de revanche e por
	# oponente que saiu, e tocar a fanfarra de novo em cada um faria a partida
	# parecer que acabou três vezes.
	if not %ResultLayer.visible:
		Sound.play(Sound.Cue.WIN)
		if _winner != NO_RESULT and _result_mood() == ResultHeader.Mood.WIN:
			_result_header.confetti.burst()
	%ResultLayer.visible = true
	_banner.hide_message()
	# Depois do texto: um convite que chegou enquanto a animação do último lance
	# rodava já mudou o estado, e é ele que manda no rótulo do botão.
	if allow_rematch:
		_refresh_rematch()
	_refresh_next_up()

	var panel: Control = %ResultLayer.get_node("Center/Panel")
	%ResultLayer.modulate.a = 0.0
	var tween := create_tween()
	tween.tween_property(%ResultLayer, "modulate:a", 1.0, 0.16)
	if panel.size != Vector2.ZERO:
		panel.pivot_offset = panel.size * 0.5
		panel.scale = Vector2(0.93, 0.93)
		tween.parallel().tween_property(panel, "scale", Vector2.ONE, 0.24) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Por cima de tudo, inclusive do painel de resultado — que continua lá embaixo
## para quando a revisão fechar.
func _open_review() -> void:
	_review = ReviewPanel.new()
	add_child(_review)
	_review.open(_state.history, Game.local_side if Game.mode != Game.Mode.HOTSEAT else -1, _recorded_game)


# --- desistir e propor empate --------------------------------------------------


## O que o diálogo do botão de sair oferece além de sair. Só com a partida em
## curso, e só para quem joga: quem assiste não tem o que encerrar.
func _end_options() -> Array:
	if Game.training:
		return []
	if Net.is_spectator or _outcome != Ruleset.Outcome.ONGOING or _abandoned or _flagged >= 0:
		return []
	if Game.mode == Game.Mode.ONLINE and not Net.connected:
		return []
	var options := []
	if _draw_offered < 0:
		options.append(["Empatar" if Game.mode == Game.Mode.HOTSEAT else "Propor empate", _offer_draw])
	var resign_label := "Desistir"
	if Game.mode == Game.Mode.HOTSEAT:
		resign_label = "As %s desistem" % ("brancas" if _state.side_to_move == Board.Side.WHITE else "pretas")
	options.append([resign_label, _resign])
	return options


## No mesmo aparelho desiste quem tem a vez; nos outros modos, sempre quem segura
## o aparelho.
func _resign() -> void:
	var side := _state.side_to_move if Game.mode == Game.Mode.HOTSEAT else Game.local_side
	if Game.mode == Game.Mode.ONLINE:
		Net.send_resign(_state.ply)
	_conceded = side
	_recompute()


## No mesmo aparelho os dois estão ali, e o diálogo já foi a confirmação. Contra o
## bot, ele aceita quando a avaliação não está a favor dele. Em rede, a proposta
## vai para o outro e espera a resposta.
func _offer_draw() -> void:
	match Game.mode:
		Game.Mode.HOTSEAT:
			_agree_draw()
		Game.Mode.SOLO:
			var for_bot := _ruleset.evaluate(_state) * (1.0 if Game.bot_side == Board.Side.WHITE else -1.0)
			if for_bot <= 0.0:
				_banner.show_message("O bot aceitou o empate.", Banner.Kind.INFO)
				_agree_draw()
			else:
				_banner.show_message("O bot recusou o empate.", Banner.Kind.ALERT)
		Game.Mode.ONLINE:
			_draw_offered = _state.ply
			Net.send_draw("draw", _state.ply)
			_banner.show_message("Empate proposto. Esperando a resposta.", Banner.Kind.INFO)


func _agree_draw() -> void:
	_clear_draw_offer()
	_agreed = true
	_recompute()


## A proposta da vez sai de cena: um lance foi jogado, a partida acabou ou outra
## começou.
func _clear_draw_offer() -> void:
	_draw_offered = -1
	if is_instance_valid(_draw_card):
		_draw_card.queue_free()
	_draw_card = null


func _on_resigned(seat: int, _ply: int) -> void:
	if _outcome != Ruleset.Outcome.ONGOING or _abandoned or _flagged >= 0:
		return
	_conceded = Board.Side.WHITE if seat == _seat_of(Board.Side.WHITE) else Board.Side.BLACK
	_recompute()


## A proposta e a resposta valem para o lance `ply`: se um lance cruzou com
## elas, a posição já é outra e a mensagem é ignorada.
func _on_draw_message(kind: String, ply: int, _seat: int) -> void:
	if _outcome != Ruleset.Outcome.ONGOING or _abandoned or _flagged >= 0 or ply != _state.ply:
		return
	match kind:
		"draw":
			# Quem assiste só vê o resultado, se ele vier.
			if Net.is_spectator or is_instance_valid(_draw_card):
				return
			_draw_card = InviteCard.new()
			_draw_card.friend_name = _opponent_name()
			_draw_card.text = "%s propõe empate" % _opponent_name()
			_draw_card.accept_text = "Aceitar"
			_draw_card.decline_text = "Recusar"
			_draw_card.accepted.connect(func() -> void:
				Net.send_draw("draw_ok", ply)
				_agree_draw()
			)
			_draw_card.declined.connect(func() -> void:
				Net.send_draw("draw_no", ply)
				_clear_draw_offer()
			)
			add_child(_draw_card)
		"draw_ok":
			# Quem assiste também recebe o aceite, e é assim que o empate chega a ele.
			if Net.is_spectator or _draw_offered == ply:
				_agree_draw()
		"draw_no":
			if _draw_offered == ply:
				_draw_offered = -1
				_banner.show_message("O oponente recusou o empate.", Banner.Kind.ALERT)


## Conta ao relay como a partida acabou, para o Elo (`relay/src/ratings.ts`).
## `winner_side` -1 é empate. Só xadrez online e só de quem joga; uma vez por
## partida. O relay só aceita quando o outro aparelho conta a mesma coisa.
func _report_result(winner_side: int) -> void:
	# Antes das guardas: quem cede o lugar à fila sai daqui também fora do Elo.
	_winner = winner_side
	if _reported or Game.mode != Game.Mode.ONLINE or Net.is_spectator or not _ruleset is ChessRules:
		return
	_reported = true
	var winner_seat := -1 if winner_side < 0 else _seat_of(winner_side)
	Net.send_result(winner_seat, _seat_of(Board.Side.WHITE), _state.ply, moves_hash(_state.history))


## A mesma em dois aparelhos que jogaram os mesmos lances. Só inteiros entram: o
## lance que chegou pela rede veio de JSON, e `str()` de um float ("12.0") não
## bateria com o do lance jogado aqui ("12").
static func moves_hash(history: Array) -> String:
	var text := PackedStringArray()
	for move: Dictionary in history:
		var squares := PackedStringArray()
		for square in move.get("p", []):
			squares.append(str(int(square)))
		text.append("%s=%d" % ["-".join(squares), int(move.get("pr", 0))])
	return " ".join(text).sha256_text()


## O relay gravou o Elo: o painel de resultado ganha a linha do nosso.
func _on_rated(ratings: Array) -> void:
	if Net.is_spectator:
		return
	for entry in ratings:
		if entry is Dictionary and int(entry.get("seat", -1)) == Net.local_seat:
			var elo := int(entry.get("elo", 0))
			var delta := int(entry.get("delta", 0))
			Account.elo = elo
			_rating_text = "Elo %d (%s%d)" % [elo, "+" if delta >= 0 else "", delta]
			_rating_elo = elo
			_rating_delta = delta
			_result_header.set_stats(_result_stats())


## O selo e a fileira de números entram no cartão de fim que a cena já tem: o
## selo no topo, os números logo depois do texto. O confete cobre a camada toda.
func _build_result_header() -> void:
	_result_header = ResultHeader.attach(%ResultTitle, %ResultDetail, %ResultLayer)
	_build_invite_row()
	_build_peek()


## A linha do pedido de revanche, como no protótipo: a bolacha de quem pediu e
## "Bia quer revanche". Escondida até o pedido chegar.
func _build_invite_row() -> void:
	_invite_row = PanelContainer.new()
	var plate := AppTheme.box(AppTheme.BACKGROUND, 16)
	plate.content_margin_left = 12
	plate.content_margin_right = 12
	plate.content_margin_top = 8
	plate.content_margin_bottom = 8
	_invite_row.add_theme_stylebox_override("panel", plate)
	_invite_row.visible = false
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 10)
	_invite_row.add_child(line)
	_invite_coaster = Coaster.new()
	_invite_coaster.custom_minimum_size = Vector2(32, 32)
	_invite_coaster.fill = AppTheme.GAME_COLORS.get(String(Game.game_id), AppTheme.SURFACE_TOP)
	_invite_coaster.ring = Color(0, 0, 0, 0)
	line.add_child(_invite_coaster)
	_invite_label = Label.new()
	_invite_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_invite_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_invite_label.add_theme_font_override("font", AppTheme.font(800))
	_invite_label.add_theme_font_size_override("font_size", 14)
	_invite_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	line.add_child(_invite_label)
	var column: Control = %RematchButton.get_parent()
	column.add_child(_invite_row)
	column.move_child(_invite_row, %RematchButton.get_index())


## "Ver tabuleiro" no cartão de fim e, com o cartão recolhido, "Ver resultado"
## embaixo da faixa de lances para trazê-lo de volta.
func _build_peek() -> void:
	var view := Button.new()
	view.text = "Ver tabuleiro"
	view.theme_type_variation = &"GhostButton"
	view.custom_minimum_size.y = 52
	view.pressed.connect(_peek.bind(true))
	var foot: Control = %ResultExitButton.get_parent()
	foot.get_parent().add_child(view)
	foot.get_parent().move_child(view, foot.get_index())
	_peek_back = Button.new()
	_peek_back.text = "Ver resultado"
	_peek_back.theme_type_variation = &"PrimaryButton"
	_peek_back.custom_minimum_size.y = 52
	_peek_back.visible = false
	_peek_back.pressed.connect(_peek.bind(false))


## Recolhe o cartão sem encerrar o fim de partida: a camada continua "visível"
## (é ela que diz que a partida acabou), só some o desenho e deixa os toques
## passarem para a mesa.
func _peek(on: bool) -> void:
	if _peek_back == null:
		return
	if on:
		Sound.play(Sound.Cue.TAP)
	%ResultLayer.mouse_filter = Control.MOUSE_FILTER_IGNORE if on else Control.MOUSE_FILTER_STOP
	%ResultLayer.get_node("Dim").visible = not on
	%ResultLayer.get_node("Center").visible = not on
	_peek_back.visible = on


## Para quem é a festa. Quem assiste e quem joga no mesmo celular sempre vê o
## troféu: alguém da mesa venceu. Contra o bot e online, depende do lado.
func _result_mood() -> ResultHeader.Mood:
	if _winner == -1:
		return ResultHeader.Mood.DRAW
	if Net.is_spectator or Game.mode == Game.Mode.HOTSEAT:
		return ResultHeader.Mood.WIN
	return ResultHeader.Mood.WIN if _winner == Game.local_side else ResultHeader.Mood.LOSS


## Duração, lances e — quando o relay já mandou — o Elo, com a variação acesa.
func _result_stats() -> Array:
	var stats: Array = [
		[ResultHeader.duration_since(Game.match_started_at), "duração"],
		[str(ceili(_state.ply / 2.0)), "lances"],
	]
	if _rating_elo > 0:
		stats.push_front([
			str(_rating_elo), "Elo %s%d" % ["+" if _rating_delta >= 0 else "", _rating_delta],
			_rating_delta >= 0,
		])
	return stats


## A faixa de lances logo embaixo do tabuleiro, e embaixo do cartão de baixo a
## fileira com o que encerra a partida — as mesmas opções do diálogo de sair.
func _build_move_strip() -> void:
	var column: Control = %Board.get_parent().get_parent()
	_moves_strip = MoveStrip.new()
	column.add_child(_moves_strip)
	column.move_child(_moves_strip, %Board.get_parent().get_index() + 1)
	column.add_child(_peek_back)
	column.move_child(_peek_back, _moves_strip.get_index() + 1)
	_end_row = HBoxContainer.new()
	_end_row.add_theme_constant_override("separation", AppTheme.SPACE_S)
	column.add_child(_end_row)
	column.move_child(_end_row, %QueueButton.get_index())


## Um botão por opção do diálogo de sair (`_end_options`), com o mesmo rótulo e a
## mesma ação. Somem quando a partida não tem mais o que encerrar.
func _refresh_end_row() -> void:
	if _end_row == null:
		return
	for child in _end_row.get_children():
		_end_row.remove_child(child)
		child.queue_free()
	_armed = null
	var options := _end_options()
	_end_row.visible = not options.is_empty()
	for option: Array in options:
		var button := Button.new()
		button.text = str(option[0])
		button.theme_type_variation = &"GhostButton"
		button.custom_minimum_size.y = 52
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.focus_mode = Control.FOCUS_NONE
		var danger := button.text.contains("esist")
		if danger:
			for state: String in ["font_color", "font_hover_color", "font_pressed_color"]:
				button.add_theme_color_override(state, AppTheme.DANGER_LIGHT)
		button.pressed.connect(_confirm_then.bind(button, option[1]))
		_end_row.add_child(button)


## Desistir e empatar encerram a partida, e o botão fica a um dedo do cartão:
## o primeiro toque pede o segundo ("Toque de novo"), que vale por 3 s.
func _confirm_then(button: Button, action: Callable) -> void:
	var now := Time.get_ticks_msec()
	if _armed == button and now <= _armed_until:
		_armed = null
		action.call()
		_refresh_end_row()
		return
	if _armed != null and is_instance_valid(_armed):
		_armed.text = str(_armed.get_meta(&"label", _armed.text))
	button.set_meta(&"label", button.text)
	button.text = "Toque de novo"
	_armed = button
	_armed_until = now + 3000
	get_tree().create_timer(3.0).timeout.connect(func() -> void:
		if is_instance_valid(button) and _armed == button:
			button.text = str(button.get_meta(&"label"))
			_armed = null
	)


## Xadrez e damas entram no histórico (`Game.record_result`); só o xadrez leva
## os lances, que é o que a revisão sabe abrir.
func _record_game(title: String, detail: String) -> void:
	if not _recorded_game.is_empty() or _state.history.is_empty():
		return
	var mood := _result_mood() if _winner != NO_RESULT else -1
	if not _ruleset is ChessRules:
		_recorded_game = Game.record_result(mood, _result_stats(), {"title": title})
		return
	_recorded_game = Game.record_result(mood, _result_stats(), {
		"moves": _state.history.duplicate(),
		"side": Game.local_side if Game.mode != Game.Mode.HOTSEAT else Board.Side.WHITE,
		# Para a revisão saber que os dois lados eram de quem revisa.
		"hotseat": Game.mode == Game.Mode.HOTSEAT,
		"title": title,
		"detail": detail,
		# Ainda não subiu para a revisão no servidor (`Account.push_reviews`).
		"uploaded": false,
	})
	if not _recorded_game.is_empty():
		Account.push_reviews()


func _result_detail() -> String:
	if _conceded >= 0:
		if Game.mode != Game.Mode.HOTSEAT and not Net.is_spectator:
			return "Você desistiu." if _conceded == Game.local_side else "O oponente desistiu."
		return "%s desistiram." % ("As brancas" if _conceded == Board.Side.WHITE else "As pretas")
	if _agreed:
		return "Empate combinado em %d lances." % _state.ply
	if _outcome == Ruleset.Outcome.DRAW:
		var reason := (_ruleset as ChessRules).draw_reason(_state) if _ruleset is ChessRules else ""
		if reason.is_empty() and _ruleset is ChessRules:
			reason = "afogamento"
		return "Empate por %s em %d lances." % [reason, _state.ply] if not reason.is_empty() \
			else "Empate em %d lances." % _state.ply
	if Game.mode != Game.Mode.HOTSEAT and not Net.is_spectator:
		var won := (_outcome == Ruleset.Outcome.WHITE_WINS) == (Game.local_side == Board.Side.WHITE)
		return "Você venceu em %d lances." % _state.ply if won else "Você perdeu em %d lances." % _state.ply
	# Em 'xadrez' a única forma de terminar com o lado a jogar em xeque é o mate.
	if _ruleset is ChessRules and (_ruleset as ChessRules).is_in_check(_state, _state.side_to_move):
		return "Xeque-mate em %d lances." % _state.ply
	return "Partida encerrada em %d lances." % _state.ply


func _on_remote_move(data: Dictionary) -> void:
	var index := int(data.get("n", -1))
	if index >= 0 and index < _state.history.size():
		# Já temos esse lance. Uma reconexão reenvia o que estava em voo, e sem
		# esta guarda ele seria julgado ilegal — que é o mesmo sintoma de um
		# pacote adulterado, com um alarme que assusta à toa.
		return
	if index > _state.history.size():
		# Falta lance no meio. Pedir o histórico é mais barato que adivinhar.
		_send_sync()
		return
	# Quem mandou tem de ser quem tinha a vez.
	#
	# Numa mesa de dois só existe um remetente possível, então isto parece sobra —
	# e não é: sem ele o oponente pode mandar um lance **das nossas peças**, que é
	# legal olhando só o tabuleiro e passaria pela conferência abaixo. A
	# legalidade responde "este lance existe", não "este lance é seu".
	var sender := int(data.get("seat", -1))
	if sender != _seat_of(_state.side_to_move):
		push_warning("Lance do assento %d recusado: não é a vez dele." % sender)
		return

	var incoming := Move.from_dict(data)
	for move in _legal:
		if move.same_as(incoming):
			_play(move, false)
			# Depois de aplicar: `_play` soma o incremento local ao lado que
			# jogou, e o valor que veio do dono do relógio é que vale.
			_adopt_clocks(Array(data.get("c", [])))
			_refresh()
			# A vez é nossa de novo: se havia plano, é agora.
			_run_premove()
			return
	# Desync or a tampered packet: refuse it rather than corrupting the board.
	_banner.show_message("Lance inválido recebido do oponente", Banner.Kind.DANGER)
	push_error("Rejected illegal remote move: %s" % incoming)


## Assento de uma cor, numa sala de dois. A conta mora aqui e não em
## `net_link.gd` porque cor é conceito de jogo de dois, e aquele arquivo serve
## mesas de seis.
##
## Sai do **nosso** assento e da **nossa** cor, e não de "quem abriu joga de
## brancas". Essa regra vale só na primeira partida: a revanche troca as cores,
## e com a conta fixa o primeiro lance de brancas da revanche — vindo do assento
## 1 — era recusado como "não é a vez dele", e o cartão mostrava o próprio nome
## no lugar do oponente.
##
## Quem assiste não tem assento nem cor: ouve do relay qual assento joga de
## brancas e troca junto com a revanche.
func _seat_of(side: int) -> int:
	if Net.is_spectator:
		return Net.white_seat if side == Board.Side.WHITE else 1 - Net.white_seat
	return Net.local_seat if side == Game.local_side else 1 - Net.local_seat


## Online, cada cor tem o visual de quem joga com ela (o `look` do aperto de
## mão): a metade dele do tabuleiro e o acabamento das peças dele. Segue o
## `_seat_of`, então troca junto na revanche e vale para quem assiste.
## Com "Mostrar tabuleiro do oponente" desligado, quem joga vê o próprio
## tabuleiro nas duas metades; as peças do outro continuam as dele.
func _board_looks() -> Array:
	var looks := [Net.look_of(_seat_of(Board.Side.WHITE)), Net.look_of(_seat_of(Board.Side.BLACK))]
	if Prefs.opponent_board_on() or Net.is_spectator:
		return looks
	var mine: Dictionary = looks[Game.local_side]
	var theirs: Dictionary = looks[Board.opponent(Game.local_side)].duplicate()
	theirs.erase(Cosmetics.BOARD)
	if mine.has(Cosmetics.BOARD):
		theirs[Cosmetics.BOARD] = mine[Cosmetics.BOARD]
	looks[Board.opponent(Game.local_side)] = theirs
	return looks


## O transporte caiu mas a sessão ainda pode voltar. `Net.connected` já é falso,
## então o tabuleiro para de aceitar toques sozinho; o que falta é dizer por quê,
## porque um tabuleiro mudo é indistinguível de um jogo travado.
func _on_link_lost() -> void:
	if _outcome != Ruleset.Outcome.ONGOING or _abandoned or _flagged >= 0:
		return
	_board.cancel_animation()
	_selection.clear()
	# Persistente: a condição continua verdadeira enquanto durar, e um aviso que
	# some sozinho deixaria o tabuleiro travado sem explicação na tela.
	_banner.show_message("Conexão instável. Tentando reconectar…", Banner.Kind.ALERT, true)
	_refresh()


## Voltamos. Nenhum dos dois lados sabe quantos lances o outro jogou enquanto o
## link estava fora, então os dois mandam o histórico inteiro e quem estiver
## atrás reconstrói a posição — os dois rodam o mesmo ruleset determinístico, e
## a lista de lances é a única coisa que precisa atravessar.
func _on_link_restored() -> void:
	_banner.show_message("Reconectado.", Banner.Kind.INFO)
	_send_sync()
	_refresh()
	# Plano que esperava o link: a vez é nossa e nada mudou. Se mudou, o histórico
	# do outro lado chega pelo resync e a reconstrução descarta a corrente. Na vez
	# do oponente não há o que soltar — e `_run_premove` apagaria o plano.
	if _is_local_turn():
		_run_premove()


## Reconstrói do zero em vez de aplicar a diferença: replay é a mesma operação
## que o jogo já faz a cada lance, e recomeçar do estado inicial não depende de
## a posição local estar correta — que é justamente o que está em dúvida aqui.
func _apply_sync(moves: Array, clocks: Array = []) -> void:
	if Net.sync_white >= 0 and Net.sync_white != _seat_of(Board.Side.WHITE) and not _catch_up(Net.sync_white):
		return
	# Para quem assiste, quem manda é o histórico que chega, mesmo mais curto: é a
	# revanche que ele não viu acontecer (caiu bem na hora), e não um jogador atrás.
	if moves.size() < _state.history.size() and not Net.is_spectator:
		# O outro lado está atrás. Um histórico mais curto é o pedido.
		_send_sync()
		return
	if moves.size() == _state.history.size():
		return

	var bad := _replay(moves)
	if bad >= 0:
		_show_desync(bad)
	else:
		_adopt_clocks(clocks)
		_recompute()


## O histórico, com a cor e se a partida acabou: é o que diz ao outro lado de
## qual partida ele é (ver [member NetLink.sync_white]).
func _send_sync() -> void:
	Net.send_sync(_state.history, _clock_pair(), _seat_of(Board.Side.WHITE), _game_over())


func _game_over() -> bool:
	return _outcome != Ruleset.Outcome.ONGOING or _flagged >= 0 or _abandoned


## O `sync` é de outra partida, com outra cor. Quem ficou na partida acabada
## enquanto o outro já joga é quem perdeu o aceite da revanche: entra nela com a
## cor que veio e segue o replay. Quem já está na revanche responde com a dele,
## para o outro se acertar. Os dois na mesma situação não se resolvem por aqui, e
## ninguém responde — senão os dois se mandariam o histórico para sempre.
func _catch_up(white: int) -> bool:
	if Net.is_spectator:
		_follow_rematch(white)
		return true
	if _game_over() and not Net.sync_done:
		_start_rematch(white)
		return true
	if not _game_over() and Net.sync_done:
		_send_sync()
	return false


## Refaz a partida do zero com `moves` (formato de `Move.to_dict`) e põe o
## resultado na tela, sem recalcular. Devolve -1, ou o índice do primeiro lance
## ilegal — e aí a partida atual fica intacta.
func _replay(moves: Array) -> int:
	# Tudo em variáveis locais até o replay terminar: um histórico inválido tem
	# de deixar a partida atual intacta, não meio reconstruída.
	var rebuilt := _ruleset.initial_state()
	var notation := PackedStringArray()
	var captured := _empty_captured()
	for entry in moves:
		if entry is not Dictionary:
			return rebuilt.history.size()
		var wanted := Move.from_dict(entry)
		var applied := false
		for candidate in _ruleset.generate_moves(rebuilt):
			if candidate.same_as(wanted):
				notation.append(_record(rebuilt, candidate, captured))
				_ruleset.apply_move(rebuilt, candidate)
				applied = true
				break
		if not applied:
			return rebuilt.history.size()

	_state = rebuilt
	_notation = notation
	_captured = captured
	_selection.clear()
	# A posição foi reconstruída de outro histórico: um plano montado sobre a
	# anterior não descreve mais nada que se possa jogar.
	_clear_premove()
	_hint = ""
	_announced_check = -1
	_board.cancel_animation()
	_board.last_move = PackedInt32Array()
	if not _state.history.is_empty():
		var last: Dictionary = _state.history[_state.history.size() - 1]
		_board.last_move = PackedInt32Array(last.get("p", []))
	return -1


## Os lances da partida em UCI, a língua do livro.
func _played_uci() -> PackedStringArray:
	return (_ruleset as ChessRules).uci_line(_state.history).split(" ", false) if _ruleset is ChessRules else PackedStringArray()


func _book_next() -> String:
	return "" if _book.is_empty() else Openings.next_in(_book, _played_uci())


## O lance do livro, em notação, quando `move` — meu, ainda não aplicado — sai da
## linha. Vazio se está nela, se ela já acabou ou se quem joga é o bot.
func _off_book(move: Move) -> String:
	var expected := _book_next()
	if expected.is_empty() or Game.bot_turn(_state.side_to_move):
		return ""
	var rules := _ruleset as ChessRules
	if rules.uci(move) == expected:
		return ""
	return rules.notation(_state, rules.move_from_uci(_state, expected))


## Treino: volta até ser a vez de quem segura o aparelho — contra o bot, o lance
## dele sai junto com o seu. Desfazer o lance que deu mate reabre a partida.
func _undo() -> void:
	var count := _state.history.size()
	if count == 0:
		return
	var target := count - 1
	# Xadrez: a vez nos lances pares é das brancas.
	while target > 0 and Game.bot_turn(Board.Side.WHITE if target % 2 == 0 else Board.Side.BLACK):
		target -= 1
	_bot.abandon()
	_bot_pending = false
	_book_move = null
	_conceded = -1
	_agreed = false
	_banner.hide_message()
	# Desfazer o mate reabre a partida: o cartão dele sai junto.
	%ResultLayer.visible = false
	_peek(false)
	_winner = NO_RESULT
	_replay(_state.history.slice(0, target))
	Sound.play(Sound.Cue.MOVE)
	_recompute()


func _show_desync(at_ply: int) -> void:
	_banner.show_message("Não foi possível sincronizar a partida", Banner.Kind.DANGER)
	push_error("Sync rejeitado: lance %d não é legal na posição reconstruída." % at_ply)


func _on_opponent_left() -> void:
	# Saiu com a partida em curso: é abandono, e quem ficou venceu.
	if _outcome == Ruleset.Outcome.ONGOING and _flagged < 0:
		_report_result(Game.local_side)
	_abandoned = true
	_board.cancel_animation()
	_show_overlay(
		"Um jogador saiu" if Net.is_spectator else "O oponente saiu",
		"A partida foi encerrada no lance %d." % _state.ply,
		false
	)


## Quem acabou de chegar para assistir recebe a partida inteira. O `Net` escolhe
## qual aparelho responde; o histórico mora aqui.
func _send_watch_state() -> void:
	Net.send_watch_state(_state.history, _clock_pair(), _seat_of(Board.Side.WHITE))


# --- revanche ----------------------------------------------------------------


## No mesmo aparelho a revanche é imediata: os dois jogadores estão ali, e pedir
## confirmação a quem está do outro lado da mesa seria pedir duas vezes.
##
## Em rede é convite. Quem pede espera; quem recebe decide. E as cores trocam —
## sem isso o mesmo jogador começa de brancas partida após partida, que é meia
## vantagem repetida para sempre.
func _request_rematch() -> void:
	if Game.mode != Game.Mode.ONLINE:
		_start_rematch()
		return
	# Os dois clicaram quase juntos: o convite dele já chegou, então isto é um
	# acordo, não um pedido novo.
	if _rematch == Rematch.INVITED:
		_accept_rematch()
		return
	_rematch = Rematch.ASKED
	Net.send_rematch()
	_refresh_rematch()


func _on_rematch_requested() -> void:
	if Net.is_spectator:
		return
	# Pedidos cruzados: já tínhamos pedido, e agora sabemos que ele também quer.
	if _rematch == Rematch.ASKED:
		_accept_rematch()
		return
	_rematch = Rematch.INVITED
	_refresh_rematch()


## Quem aceita decide a cor da revanche e a diz no aceite: o assento que joga de
## pretas agora joga de brancas.
func _accept_rematch() -> void:
	var white := _seat_of(Board.Side.BLACK)
	Net.send_rematch_accept(white)
	_start_rematch(white)


func _decline_rematch() -> void:
	Net.send_rematch_decline()
	_rematch = Rematch.IDLE
	_refresh_rematch()


func _on_rematch_accepted(white := -1) -> void:
	if Net.is_spectator:
		_follow_rematch(white)
		return
	if _rematch != Rematch.ASKED:
		return
	_start_rematch(white)


## Os jogadores combinaram revanche: quem assiste vai junto, com as cores
## trocadas como as deles.
##
## Num pedido cruzado os **dois** mandam o aceite, e o segundo chega com a
## revanche já começada. Com a cor no aceite, o segundo diz a mesma que já temos e
## não recomeça nada. Sem ela (versão antiga), só com a partida encerrada — senão
## o espectador trocaria as cores duas vezes e veria os nomes do lado errado.
##
## Com a cor, recomeça mesmo sem ter visto o fim: o relógio de quem assiste anda
## atrasado e pode não ter caído ainda, e os jogadores já estão na outra partida.
func _follow_rematch(white := -1) -> void:
	if white >= 0:
		if white == Net.white_seat:
			return
		Net.white_seat = white
	elif _outcome == Ruleset.Outcome.ONGOING and _flagged < 0 and not _abandoned:
		return
	else:
		Net.white_seat = 1 - Net.white_seat
	Game.restart_match()
	_match_status.started_at = Game.match_started_at
	_new_game()


func _on_rematch_declined() -> void:
	if Net.is_spectator:
		return
	_rematch = Rematch.IDLE
	_refresh_rematch()
	_banner.show_message("O oponente não quis revanche.", Banner.Kind.ALERT)


## `white`: o assento das brancas da revanche, quando quem aceitou o disse. Sem
## ele (fila, versão antiga) inverte a própria cor.
func _start_rematch(white := -1) -> void:
	if Game.mode == Game.Mode.ONLINE:
		# Quem jogou de brancas joga de pretas. `Net.local_side` acompanha porque
		# é dele que a próxima reconexão lê o lado.
		if white >= 0:
			Game.local_side = Board.Side.WHITE if Net.local_seat == white else Board.Side.BLACK
		else:
			Game.local_side = Board.opponent(Game.local_side)
		Net.local_side = Game.local_side
		_board.flipped = Game.local_side == Board.Side.BLACK
	elif Game.mode == Game.Mode.SOLO:
		# Mesma troca, e pelo mesmo motivo: começar sempre de brancas contra o bot
		# é jogar sempre a mesma metade do jogo.
		Game.bot_side = Board.opponent(Game.bot_side)
		Game.local_side = Board.opponent(Game.bot_side)
		_board.flipped = Game.local_side == Board.Side.BLACK
	_rematch = Rematch.IDLE
	# A sala é a mesma e a partida é outra: sem isto o relógio da faixa continuaria
	# contando o tempo da anterior.
	Game.restart_match()
	_match_status.started_at = Game.match_started_at
	_new_game()


## O painel de fim de partida muda de papel conforme o estado do convite: pedir,
## esperar, ou responder.
func _refresh_rematch() -> void:
	var online := Game.mode == Game.Mode.ONLINE
	if _invite_row != null:
		_invite_row.visible = _rematch == Rematch.INVITED
		var who := _opponent_name()
		_invite_coaster.player_name = who
		_invite_label.text = "%s quer revanche" % who
	%RematchDeclineButton.visible = online and _rematch == Rematch.INVITED
	match _rematch:
		Rematch.ASKED:
			%RematchButton.text = "Aguardando o oponente…"
			%RematchButton.disabled = true
		Rematch.INVITED:
			%RematchButton.text = "Aceitar revanche"
			%RematchButton.disabled = false
		_:
			%RematchButton.text = "Jogar de novo"
			%RematchButton.disabled = false
	GameLock.apply(%RematchButton, Game.game_id)


# --- fila de quem joga a próxima ----------------------------------------------


## A barra da avaliação ao vivo, só para quem assiste xadrez. Também na troca
## pela fila: quem cedeu o lugar passa a ver a avaliação, quem sentou deixa de ver.
func _attach_live() -> void:
	# Quem assiste, e quem treina: os dois querem a nota de cada lance.
	if _live != null or not (Net.is_spectator or Game.training) or _ruleset is not ChessRules:
		return
	_live = LiveReview.new()
	_live.board = _board
	_live.judged.connect(func() -> void:
		_moves_strip.verdicts = _live.verdicts.duplicate()
		if _aside != null:
			_aside.moves.verdicts = _live.verdicts.duplicate()
	)
	add_child(_live)
	# A barra vai logo abaixo do cartão de cima, antes do último lance.
	var column := %TopLastMoveSlot.get_parent()
	column.add_child(_live.bar)
	column.move_child(_live.bar, %TopLastMoveSlot.get_index())


func _detach_live() -> void:
	if _live == null:
		return
	_live.bar.queue_free()
	_live.queue_free()
	_live = null


## A fila na tela: o botão de quem assiste, a legenda da barra e, com a partida
## encerrada, quem cede o lugar. Quem perdeu cede (com a contagem); no empate os
## dois podem ceder, e cede quem tocar primeiro.
func _refresh_next_up() -> void:
	if Game.mode != Game.Mode.ONLINE or _match_status == null:
		return
	var names := Net.queue_names
	var next := names[0] if not names.is_empty() else ""
	_match_status.queue = (
		"" if names.is_empty()
		else ("Próximo: %s" if names.size() == 1 else "Próximos: %s") % ", ".join(names)
	)
	var label := (
		"Quero jogar a próxima" if Net.queue_position < 0
		else "Sair da fila (você é o %dº)" % (Net.queue_position + 1)
	)
	%QueueButton.visible = Net.is_spectator
	%QueueButton.text = label

	if Game.is_off():
		# A próxima não começa, e a contagem para ceder o lugar para também.
		_cancel_yield()
		%NextUpLabel.visible = false
		%NextUpButton.visible = false
		return
	var finished: bool = %ResultLayer.visible and _winner != NO_RESULT and not _abandoned
	var playing := finished and not Net.is_spectator
	var lost := playing and _winner >= 0 and _winner != Game.local_side
	var draw := playing and _winner == -1
	%NextUpLabel.visible = finished and not next.is_empty()
	%NextUpButton.visible = finished and (Net.is_spectator or ((lost or draw) and not next.is_empty()))
	if Net.is_spectator:
		%NextUpButton.text = label
		%NextUpLabel.text = "Você joga a próxima." if Net.queue_position == 0 else "%s joga a próxima." % next
		return
	if not playing:
		return
	if next.is_empty():
		# A fila esvaziou (quem ia jogar saiu): volta a revanche de sempre.
		_cancel_yield()
		%RematchButton.visible = true
		_refresh_rematch()
		return
	if draw:
		%RematchButton.visible = true
		%NextUpLabel.text = "%s quer jogar a próxima." % next
		if not %NextUpButton.disabled:
			%NextUpButton.text = "Dar lugar para %s" % next
		return
	# Com vencedor, a próxima é dele contra o primeiro da fila: revanche não cabe.
	%RematchButton.visible = false
	%RematchDeclineButton.visible = false
	if lost:
		%NextUpLabel.text = "%s joga a próxima. Você vai assistir." % next
		_count_down_yield()
	else:
		%NextUpLabel.text = "%s joga a próxima contra você." % next


func _on_next_up_pressed() -> void:
	if Net.is_spectator:
		Net.request_next(Net.queue_position < 0)
		return
	_yield_now()


func _count_down_yield() -> void:
	if _counting:
		return
	_counting = true
	var token := _yield_token
	for left in range(YIELD_SECONDS, 0, -1):
		%NextUpButton.text = "Ceder agora (%d)" % left
		await get_tree().create_timer(1.0).timeout
		if token != _yield_token:
			return
	_yield_now()


func _yield_now() -> void:
	_cancel_yield()
	%NextUpButton.text = "Cedendo o lugar…"
	%NextUpButton.disabled = true
	Net.yield_seat()


func _cancel_yield() -> void:
	_yield_token += 1
	_counting = false


## O assento trocou de dono pela fila. `Net` já trocou os papéis com as cores da
## partida que acabou; aqui a próxima começa como uma revanche, com as cores
## trocadas — para os jogadores pelo `local_side`, para quem assiste pelo
## `white_seat`.
##
## Em todos os aparelhos da sala, e não só nos dois que trocaram: quem venceu e
## quem só assistia também começam a partida nova.
func _on_seat_swapped(_seat: int) -> void:
	_cancel_yield()
	%NextUpButton.disabled = false
	var was_seated := _seated
	_seated = not Net.is_spectator
	if Net.is_spectator:
		# A chave em disco era do assento que foi cedido: um app reaberto com ela
		# sentaria no primeiro assento livre de uma partida que não é mais dele.
		if was_seated:
			Prefs.forget_rejoin()
		Game.local_side = Board.Side.WHITE
		_board.flipped = false
		_attach_live()
		Net.white_seat = 1 - Net.white_seat
		Game.restart_match()
		_match_status.started_at = Game.match_started_at
		_new_game()
		return
	_detach_live()
	if not was_seated:
		Game.local_side = Net.local_side
		Prefs.remember_rejoin(
			Net.room_code(), Game.game_id, Net.seat_key(), int(Time.get_unix_time_from_system())
		)
	_start_rematch()


## O gesto de voltar é o botão "Sair" da barra — e, sendo o mesmo botão, faz a
## mesma pergunta. Sair de uma partida em andamento é o toque mais caro da tela, e
## um gesto de borda é o mais fácil de disparar sem querer: era a única porta do
## app em que a decisão passava direto.
##
## Com o painel de fim aberto, sai sem perguntar: ali "Voltar ao menu" já é a
## única saída, e o painel não é uma camada para desfazer — a partida acabou atrás
## dele.
## O teclado do computador na partida:
##
## - **← →** andam um lance para trás e para a frente; **↑ / Home** vão ao começo e
##   **↓ / End** à posição de agora. Só a tela anda: a partida e o relógio seguem.
## - **Enter** abre a conversa da coluna, com o cursor no campo (só pela rede, na
##   tela larga).
## - **Esc** é o voltar de sempre (`Nav`), que aqui pergunta antes de sair.
##
## `_unhandled_key_input`, e não `_input`: com o cursor no campo da conversa, as
## setas e o Enter são do campo, e nem chegam aqui.
func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed:
		return
	if key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER:
		if not key.echo and _aside != null and _aside.chat != null:
			_aside.show_chat(true)
			get_viewport().set_input_as_handled()
		return
	if is_instance_valid(_review) or %PromotionLayer.visible:
		return
	var count := _state.history.size()
	var at := count if _view_ply < 0 else _view_ply
	var target := at
	match key.keycode:
		KEY_LEFT:
			target = at - 1
		KEY_RIGHT:
			target = at + 1
		KEY_UP, KEY_HOME:
			target = 0
		KEY_DOWN, KEY_END:
			target = count
		_:
			return
	get_viewport().set_input_as_handled()
	_browse(clampi(target, 0, count))


## Mostra a posição depois de `ply` lances, ou a de agora com `ply` igual ao total.
func _browse(ply: int) -> void:
	var live := ply >= _state.history.size()
	var next := -1 if live else maxi(ply, 0)
	if next == _view_ply:
		return
	_view_ply = next
	_selection.clear()
	_board.cancel_animation()
	if live:
		_board.last_move = _last_path(_state.history.size())
	_refresh()


## O tabuleiro na posição de `ply` lances: as peças, o lance que levou a ela e o
## xeque dela. Nada selecionável — olhar não é jogar.
func _show_ply(ply: int) -> void:
	var rebuilt := _ruleset.initial_state()
	for index in ply:
		var wanted := Move.from_dict(_state.history[index])
		for candidate in _ruleset.generate_moves(rebuilt):
			if candidate.same_as(wanted):
				_ruleset.apply_move(rebuilt, candidate)
				break
	_board.state = rebuilt
	_board.last_move = _last_path(ply)
	_board.selection = PackedInt32Array()
	_board.targets = PackedInt32Array()
	_board.capture_targets = PackedInt32Array()
	_board.premove = PackedInt32Array()
	_board.premove_pick = Board.NO_SQUARE
	_board.check_square = Board.NO_SQUARE
	if _ruleset is ChessRules and (_ruleset as ChessRules).is_in_check(rebuilt, rebuilt.side_to_move):
		_board.check_square = rebuilt.find_piece(rebuilt.side_to_move, Board.Kind.KING)


## As casas do lance número `ply` (contando de 1), ou nada antes do primeiro.
func _last_path(ply: int) -> PackedInt32Array:
	if ply <= 0 or ply > _state.history.size():
		return PackedInt32Array()
	return PackedInt32Array(_state.history[ply - 1].get("p", []))


func go_back() -> void:
	if is_instance_valid(_review):
		_review.close()
		return
	if %ResultLayer.visible:
		_exit()
		return
	%Bar.leave.ask()


func _exit() -> void:
	# Sair no meio é desistir. O relato vai antes do `bye`, pelo mesmo socket.
	if _outcome == Ruleset.Outcome.ONGOING and _flagged < 0 and not _abandoned:
		_report_result(Board.opponent(Game.local_side))
	Game.reset_to_menu()
	get_tree().change_scene_to_file(Nav.GAME_SCENE)


## Sair da cena com a busca viva derruba o processo, e é uma queda que só aparece
## em quem fecha a partida no segundo em que o bot está pensando — ou seja, quase
## nunca em teste e sempre em uso.
func _exit_tree() -> void:
	_bot.abandon()


# --- presentation ------------------------------------------------------------


func _is_local_turn() -> bool:
	if Game.mode == Game.Mode.HOTSEAT:
		return true
	if Game.mode == Game.Mode.SOLO:
		return not Game.bot_turn(_state.side_to_move)
	if Net.is_spectator:
		return false
	return Net.connected and _state.side_to_move == Game.local_side


func _refresh() -> void:
	_board.state = _state
	if Game.mode == Game.Mode.ONLINE:
		_board.looks = _board_looks()
	if _undo_button != null:
		_undo_button.disabled = _state.history.is_empty()
	_board.selection = _selection
	_board.check_square = _check_square()
	if _match_status != null:
		_match_status.rounds = _ruleset.rounds_played(_state)

	var targets := PackedInt32Array()
	var captures := PackedInt32Array()
	var candidates := _moves_with_prefix(_selection)
	for move in candidates:
		if _selection.is_empty() or move.path.size() <= _selection.size():
			continue
		var next := move.path[_selection.size()]
		if move.is_capture():
			if not captures.has(next):
				captures.append(next)
		elif not targets.has(next):
			targets.append(next)

	# Os destinos do plano entram na mesma lista: para o jogador é a mesma
	# pergunta ("para onde essa peça vai?"), e a cor da marcação nas casas de
	# origem e destino é que diz que ainda não é lance.
	if _premove_pick != Board.NO_SQUARE:
		for planned in _premove_moves(_premove_pick):
			var landing := planned.to_square()
			if planned.is_capture():
				if not captures.has(landing):
					captures.append(landing)
			elif not targets.has(landing):
				targets.append(landing)

	_board.premove = _premove
	_board.premove_pick = _premove_pick
	_board.targets = targets
	_board.capture_targets = captures
	_update_preview(candidates)
	if _view_ply >= 0:
		_show_ply(_view_ply)
	_board.refresh()

	_refresh_cards()
	_refresh_last_move()
	_refresh_banner()


## A peça mostrada é a que está **agora** na casa de destino, e não a que saiu:
## depois de uma promoção quem chegou lá é a dama nova, que é o que a notação
## também diz.
##
## No modo mesa a linha é desenhada **duas vezes**, uma de cada lado do
## tabuleiro, com o mesmo conteúdo: quem acabou de jogar sabe o que jogou, quem
## precisa da informação é o outro. Mostrar só do lado de quem moveu deixava a
## resposta de cabeça para baixo justamente para quem tinha a pergunta.
##
## Em rede só a de cima existe: lá cada jogador tem a própria tela, e não há um
## segundo par de olhos do outro lado do aparelho para atender.
func _refresh_last_move() -> void:
	var piece := 0
	var notation := ""
	if not _notation.is_empty() and not _state.history.is_empty():
		var last: Dictionary = _state.history[_state.history.size() - 1]
		var path := PackedInt32Array(last.get("p", []))
		if not path.is_empty():
			piece = _state.squares[path[path.size() - 1]]
			notation = _notation[_notation.size() - 1]

	_top_last_move.piece = piece
	_top_last_move.notation = notation
	_bottom_last_move.piece = piece if _table_mode else 0
	_bottom_last_move.notation = notation if _table_mode else ""

	# Quem some é o Control que contém a linha, e não a linha: um filho invisível
	# de `VBoxContainer` deixa de contar altura, e é a altura que precisa sumir.
	# Fora do modo mesa a faixa de lances responde a mesma pergunta, e mais: a linha
	# de cima só fica para o tabuleiro dividido, onde cada lado precisa da dele.
	%TopLastMoveSlot.visible = _top_last_move.has_move() and _table_mode
	%BottomLastMoveSlot.visible = _bottom_last_move.has_move()
	_moves_strip.visible = not _table_mode and not _wide
	_moves_strip.moves = _notation
	_moves_strip.verdicts = _live.verdicts.duplicate() if _live != null else {}
	_moves_strip.check = _board.check_square != Board.NO_SQUARE
	if _aside != null:
		_aside.moves.moves = _notation
		_aside.moves.verdicts = _moves_strip.verdicts
		_aside.moves.check = _moves_strip.check
		_aside.show_viewing(_view_ply)
	_refresh_end_row()
	_fit_board()


## A área do tabuleiro do tamanho do tabuleiro, e a coluna inteira centrada.
##
## A área esticava até o fim da coluna e o tabuleiro ficava no meio dela: a sobra
## virava dois vãos grandes em volta do tabuleiro, e a linha do último lance ficava
## solta, grudada no cartão de cima. Com a área do tamanho do tabuleiro, cartão,
## linha e tabuleiro ficam todos a um `separation` um do outro, e a sobra vai para
## as pontas da tela.
func _fit_board() -> void:
	# Os `resized` da coluna e da área disparam no meio de uma troca de pai
	# (`_fit_wide`), quando o `%Board` ainda não voltou a ser achável pelo nome. A
	# troca chama esta função de novo no fim, já com tudo no lugar.
	var board := get_node_or_null(^"%Board")
	if board == null:
		return
	var area: Control = board.get_parent()
	var column: VBoxContainer = area.get_parent()
	var used := 0.0
	var shown := 0
	for child in column.get_children():
		if child is Control and child.visible:
			shown += 1
			if child != area:
				used += child.get_combined_minimum_size().y
	used += column.get_theme_constant("separation") * (shown - 1)
	var floor_height := 300.0
	var room := maxf(floor_height, column.size.y - used)
	if _wide:
		# Na tela larga quem manda é a altura: o tabuleiro fica com a altura que
		# sobra, e a coluna (cartões, faixas) com a largura dele, no meio da área.
		var pad: MarginContainer = column.get_parent()
		var across := pad.size.x - pad.get_theme_constant("margin_left") - pad.get_theme_constant("margin_right")
		var side := clampf(room, floor_height, maxf(floor_height, across))
		area.custom_minimum_size.y = side
		column.custom_minimum_size.x = side
		return
	area.custom_minimum_size.y = clampf(column.size.x, floor_height, room)


## Na tela larga (computador, navegador, tablet deitado: `AppTabs.is_wide`), os
## lances e a fileira de encerrar saem de baixo do tabuleiro e vão para uma coluna
## à direita (`MatchAside`), e o tabuleiro fica com a altura toda.
##
## `Shell/Pad` vira `Shell/Wide[Pad, MatchAside]`, e desfaz ao estreitar. Como na
## barra de abas do menu, a cena não muda: quem rearruma é a tela, pelo tamanho.
func _fit_wide() -> void:
	if not is_inside_tree():
		return
	var wide := AppTabs.is_wide(get_viewport_rect().size)
	if wide == _wide:
		return
	_wide = wide
	var column: VBoxContainer = %Board.get_parent().get_parent()
	var pad: MarginContainer = column.get_parent()
	if wide:
		var shell := pad.get_parent()
		var row := HBoxContainer.new()
		row.name = "Wide"
		row.size_flags_vertical = Control.SIZE_EXPAND_FILL
		row.add_theme_constant_override("separation", 0)
		shell.add_child(row)
		shell.move_child(row, pad.get_index())
		pad.reparent(row, false)
		pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if not pad.resized.is_connected(_fit_board):
			pad.resized.connect(_fit_board)
		_aside = MatchAside.new()
		row.add_child(_aside)
		_aside.hold_end_row(_end_row)
		_aside.move_picked.connect(_browse)
		var chat: ChatButton = %Bar.chat
		if chat != null:
			chat.close()
			_aside.hold_chat()
			chat.docked = _aside.chat_shown
			chat.visible = false
		column.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	else:
		var row := pad.get_parent()
		_end_row.reparent(column, false)
		column.move_child(_end_row, %QueueButton.get_index())
		pad.reparent(row.get_parent(), false)
		row.get_parent().move_child(pad, row.get_index())
		row.queue_free()
		_aside = null
		var chat: ChatButton = %Bar.chat
		if chat != null:
			chat.docked = Callable()
			chat.visible = true
		column.size_flags_horizontal = Control.SIZE_FILL
		column.custom_minimum_size.x = 0.0
	_refresh_last_move()


## Onde existe um "eu" — rede ou bot — o cartão de baixo é o meu. No mesmo
## aparelho é sempre o das brancas, para "embaixo sou eu" não mudar de
## significado a cada lance quando os dois "eus" estão na mesma cadeira.
func _bottom_side() -> int:
	return Board.Side.WHITE if Game.mode == Game.Mode.HOTSEAT else Game.local_side


func _refresh_cards() -> void:
	var bottom_side := _bottom_side()
	var top_side := Board.opponent(bottom_side)
	var in_check := _check_square() != Board.NO_SQUARE
	var over := _outcome != Ruleset.Outcome.ONGOING or _flagged >= 0 or _abandoned

	var side_names := ["Brancas", "Pretas"]
	for card in [[%TopTag, top_side], [%BottomTag, bottom_side]]:
		var view: PlayerTag = card[0]
		var card_side: int = card[1]
		# A peça do lado dentro da bolacha: o mesmo desenho do tabuleiro, e a peça
		# do jogo em curso — um rei de xadrez numa etiqueta de damas era um resto
		# do tempo em que só o xadrez tinha desenho.
		view.piece = Board.piece(card_side, Board.kind_of(Game.piece_of(Game.game_id)))
		view.active = not over and _state.side_to_move == card_side
		view.alert = not over and in_check and _state.side_to_move == card_side
		view.alert_text = "Em xeque"
		view.clock_text = _clock_text(card_side)
		view.clock_urgent = view.active and float(_clock.get(card_side, 0.0)) < 20.0
		_refresh_captured(view, card_side)
		if Game.mode == Game.Mode.HOTSEAT:
			# Repetir "Brancas / Brancas" não informa nada; no mesmo aparelho a
			# cor já é o nome do jogador.
			view.title = side_names[card_side]
			view.subtitle = ""
		elif Net.is_spectator:
			var seated := Net.name_of(_seat_of(card_side))
			view.title = seated if not seated.is_empty() else side_names[card_side]
			view.subtitle = side_names[card_side]
		else:
			var them := "Bot (%s)" % Bot.level_label(Game.game_id, Game.current_bot_level()) \
				if Game.mode == Game.Mode.SOLO else _opponent_name()
			view.title = Prefs.player_name() if card_side == Game.local_side else them
			view.subtitle = side_names[card_side]
		_apply_profile(view, card_side)


## Foto e Elo de quem tem conta, nas partidas em rede. Os nossos vêm da própria
## conta; os do outro, do que o relay confirmou para o assento dele. Sem conta
## confirmada, a etiqueta fica como sempre foi.
func _apply_profile(view: PlayerTag, side: int) -> void:
	view.photo = null
	# A moldura e a cor do nome da loja: as minhas na minha etiqueta, e online as
	# de quem está sentado do outro lado. O bot e o segundo jogador do aparelho
	# ficam sem.
	if side == Game.local_side and not Net.is_spectator:
		view.look = Account.look
	elif Game.mode == Game.Mode.ONLINE:
		view.look = Net.look_of(_seat_of(side))
	else:
		view.look = {}
	if Game.mode != Game.Mode.ONLINE:
		return
	var elo := 0
	if side == Game.local_side and not Net.is_spectator:
		view.photo = Account.local_portrait()
		elo = Account.elo if Account.signed_in() else 0
	else:
		var profile := Net.profile_of(_seat_of(side))
		view.photo = Account.portrait(str(profile.get("user", "")), str(profile.get("avatar", "")), Net.look_of(_seat_of(side)))
		elo = int(profile.get("elo", 0))
	# O Elo é do xadrez: nas damas ele não diria nada.
	if _ruleset is ChessRules and elo > 0:
		view.subtitle = "%s · %d" % [view.subtitle, elo]


## Como o outro se chama, ou "Oponente" enquanto ele não se apresentou.
##
## O nome vem do aperto de mão e é do aparelho dele, então ele pode faltar — uma
## reconexão que caia antes do `resume`, ou uma versão antiga do outro lado. O
## rótulo genérico continua sendo a resposta certa nesse caso: ele diz "não sei
## quem é" sem inventar um nome.
func _opponent_name() -> String:
	var them := Net.name_of(_seat_of(Board.opponent(Game.local_side)))
	return them if not them.is_empty() else "Oponente"


## Cada cartão mostra o que **aquele** lado comeu, e o saldo aparece só do lado
## que está na frente: dois números obrigariam a comparar para descobrir quem
## está ganhando, que é a pergunta inteira.
func _refresh_captured(card: PlayerTag, side: int) -> void:
	var mine: Array = _captured[side]
	var theirs: Array = _captured[Board.opponent(side)]
	card.captured = mine
	card.advantage = PlayerTag.material(mine) - PlayerTag.material(theirs)


## O xeque é anunciado uma vez, quando começa. Um banner permanente cobriria a
## fileira de trás justamente quando ela mais importa; o estado contínuo fica no
## cartão, que já vira vermelho e escreve "Em xeque".
func _refresh_banner() -> void:
	if _outcome != Ruleset.Outcome.ONGOING or _check_square() == Board.NO_SQUARE:
		_announced_check = -1
		return
	if _announced_check == _state.side_to_move:
		return
	_announced_check = _state.side_to_move
	_banner.show_message(_check_message(), Banner.Kind.DANGER)


func _check_message() -> String:
	if Game.mode == Game.Mode.HOTSEAT or Net.is_spectator:
		return "Xeque nas brancas!" if _state.side_to_move == Board.Side.WHITE else "Xeque nas pretas!"
	return "Você está em xeque!" if _is_local_turn() else "Xeque no oponente!"


## Shows the jump already committed in the current sequence: the piece drawn on
## the square it has reached so far, and a cross over each piece it has taken.
## Every candidate shares the selected prefix, so any of them describes it.
func _update_preview(candidates: Array[Move]) -> void:
	_board.preview_from = Board.NO_SQUARE
	_board.preview_to = Board.NO_SQUARE
	_board.doomed = PackedInt32Array()
	if _selection.size() < 2 or candidates.is_empty():
		return
	_board.preview_from = _selection[0]
	_board.preview_to = _selection[_selection.size() - 1]
	var steps_taken := _selection.size() - 1
	var reference := candidates[0]
	if reference.is_capture():
		_board.doomed = reference.captured.slice(0, mini(steps_taken, reference.captured.size()))


func _check_square() -> int:
	if _ruleset is not ChessRules:
		return Board.NO_SQUARE
	var chess := _ruleset as ChessRules
	if not chess.is_in_check(_state, _state.side_to_move):
		return Board.NO_SQUARE
	return _state.find_piece(_state.side_to_move, Board.Kind.KING)


## Onde a reação do chat de `seat` aparece: a etiqueta da cor dele (ver
## `ChatButton`). Embaixo fica o lado de quem joga neste aparelho.
func chat_spot(seat: int) -> Rect2:
	var side := Board.Side.WHITE if _seat_of(Board.Side.WHITE) == seat else Board.Side.BLACK
	var tag: PlayerTag = %BottomTag if side == _bottom_side() else %TopTag
	return ChatButton.spot_of(tag)
