extends Node

## Teste da camada de cena, que o `test_runner.gd` não alcança: ele roda com
## `--script`, onde os autoloads não existem e portanto `match.tscn` nem carrega.
##
##   godot --headless --path . res://tests/scene_probe.tscn
##
## Existe por causa de um bug real: duas linhas de `_refresh()` foram parar
## dentro de outra função numa edição, e os rótulos pararam de acompanhar o
## estado. O tabuleiro continuava certo, então nada acusou — o jogador via "Vez
## das brancas" com as pretas em xeque e concluía que o jogo travou.

var _failures := 0


func _ready() -> void:
	Game.start_hotseat(Game.CHESS)
	var match_scene := preload("res://scenes/match.tscn").instantiate()
	add_child(match_scene)
	await get_tree().process_frame

	_test_initial_labels(match_scene)
	_test_check_position(match_scene)
	_test_castling(match_scene)
	await _test_history_and_captures(match_scene)
	_test_opponent_left(match_scene)
	await _test_clock(match_scene)
	_test_table_mode(match_scene)
	_test_drag(match_scene)
	await _test_checkers_capture_taps()
	await _test_repetition_draw()
	await _test_end_options()
	await _test_rematch()
	await _test_coin_toss()
	await _test_review()
	await _test_review_side()
	await _test_puzzle()
	_check(await _test_puzzle_disagreement() == true, "desafio com motor discordando rodou até o fim")
	await _test_match_history()
	await _test_training_collect()
	await _test_training_panel()
	_test_verified_names()
	await _test_spectator()
	await _test_opponent_board()
	_check(await _test_next_up() == true, "fila de quem joga a próxima rodou até o fim")
	_check(await _test_live_review() == true, "avaliação ao vivo rodou até o fim")
	await _test_rated_result()
	await _test_premove()
	await _test_premove_limit()
	await _test_premove_captures()
	await _test_bot()
	await _test_training_undo()
	await _test_opening_book()
	await _test_battleship()
	_test_back_navigation()
	await _test_scroll_drag()
	_test_server_search()
	_test_stockfish_license()
	await _test_manual_update()
	await _test_match_bar()
	_check(await _test_chat() == true, "conversa da partida rodou até o fim")
	await _test_looks_in_games()
	await _test_match_status()
	await _test_welcome()
	await _test_update_notice()
	_check(await _test_news() == true, "novidades rodou até o fim")
	await _test_friends()
	_check(await _test_friends_drawer() == true, "gaveta de amigos rodou até o fim")
	await _test_friend_requests()
	_check(await _test_coins_pill() == true, "moedas na tela inicial rodou até o fim")
	await _test_protect_nudge()

	if _failures == 0:
		print("OK — camada de cena consistente.")
	else:
		printerr("%d teste(s) falharam." % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


## No mesmo aparelho o cartão de baixo é sempre o das brancas, e o aceso é o de
## quem joga. Antes isto conferia um rótulo `%TurnLabel` que não existe mais na
## cena: `get_node` devolvia null, o acesso a `.text` abortava a função inteira
## antes de qualquer asserção rodar, e o arquivo terminava anunciando sucesso
## sem ter testado nada. Daí o `_node()` abaixo.
func _test_initial_labels(match_scene: Node) -> void:
	print("cena inicial")
	var top: PlayerTag = _node(match_scene, "%TopTag")
	var bottom: PlayerTag = _node(match_scene, "%BottomTag")
	_equals(bottom.title, "Brancas", "cartão de baixo é o das brancas")
	_equals(top.title, "Pretas", "cartão de cima é o das pretas")
	_check(bottom.active, "brancas começam com a vez")
	_check(not top.active, "pretas esperam")
	# O botão de revanche mora dentro do painel de fim de partida; o que precisa
	# estar escondido no começo é o painel.
	_equals(_node(match_scene, "%ResultLayer").visible, false, "painel de fim de partida escondido")
	_equals(_node(match_scene, "%TopLastMoveSlot").visible, false, "linha de último lance vazia no início")
	_equals(_node(match_scene, "%BottomLastMoveSlot").visible, false, "as duas")


## Bispo em b5 dando xeque no rei preto em e8, coluna d aberta para a dama
## branca. As pretas têm exatamente 4 respostas; as outras 12 peças não podem
## mover, e é justamente aí que a interface precisa falar.
func _test_check_position(match_scene: Node) -> void:
	print("posição de xeque")
	var state: MatchState = match_scene._state
	state.squares = Board.empty_squares()
	for square in ["a7", "b7", "c7", "e7", "f7", "g7", "h7"]:
		_put(state, square, Board.Side.BLACK, Board.Kind.PAWN)
	_put(state, "a8", Board.Side.BLACK, Board.Kind.ROOK)
	_put(state, "b8", Board.Side.BLACK, Board.Kind.KNIGHT)
	_put(state, "c8", Board.Side.BLACK, Board.Kind.BISHOP)
	_put(state, "e8", Board.Side.BLACK, Board.Kind.KING)
	_put(state, "f8", Board.Side.BLACK, Board.Kind.BISHOP)
	_put(state, "g8", Board.Side.BLACK, Board.Kind.KNIGHT)
	_put(state, "h8", Board.Side.BLACK, Board.Kind.ROOK)
	_put(state, "f4", Board.Side.BLACK, Board.Kind.QUEEN)
	for square in ["a2", "b2", "c2", "h2"]:
		_put(state, square, Board.Side.WHITE, Board.Kind.PAWN)
	_put(state, "a1", Board.Side.WHITE, Board.Kind.ROOK)
	_put(state, "b1", Board.Side.WHITE, Board.Kind.KNIGHT)
	_put(state, "c1", Board.Side.WHITE, Board.Kind.BISHOP)
	_put(state, "d1", Board.Side.WHITE, Board.Kind.QUEEN)
	_put(state, "e1", Board.Side.WHITE, Board.Kind.KING)
	_put(state, "g1", Board.Side.WHITE, Board.Kind.KNIGHT)
	_put(state, "h1", Board.Side.WHITE, Board.Kind.ROOK)
	_put(state, "b5", Board.Side.WHITE, Board.Kind.BISHOP)
	state.side_to_move = Board.Side.BLACK
	match_scene._recompute()

	var top: PlayerTag = _node(match_scene, "%TopTag")
	var bottom: PlayerTag = _node(match_scene, "%BottomTag")
	_check(top.active, "a vez passou para o cartão das pretas")
	_check(not bottom.active, "cartão das brancas apagou")
	_check(top.alert, "cartão das pretas anuncia o xeque")
	_equals(Board.square_name(match_scene._board.check_square), "e8", "rei em xeque destacado")
	_equals(match_scene._legal.size(), 4, "quatro respostas ao xeque")
	_equals(match_scene._outcome, Ruleset.Outcome.ONGOING, "partida em andamento")

	# Uma peça sem lance legal precisa dizer por quê, não ficar muda. A
	# explicação vai para o banner sobre o tabuleiro, e `_hint` é o que o
	# alimenta — a linha de status embaixo ficou só com o contexto da partida.
	match_scene._on_square_tapped(_square("f4"))
	_check(
		match_scene._hint.contains("xeque") or match_scene._hint.contains("lance legal"),
		"peça travada explica o motivo (obtido: '%s')" % match_scene._hint
	)
	_check(match_scene._selection.is_empty(), "peça sem lance não fica selecionada")

	# Uma que pode responder seleciona normalmente e limpa o aviso.
	match_scene._on_square_tapped(_square("c7"))
	_equals(match_scene._selection.size(), 1, "peça com lance é selecionada")
	_check(match_scene._hint.is_empty(), "aviso some ao selecionar uma peça válida")


## Roque pelo toque: o jogador toca no rei e depois na casa de destino. Muita
## gente toca na torre, então esse caminho também é verificado.
func _test_castling(match_scene: Node) -> void:
	print("roque")
	var state: MatchState = match_scene._state
	state.squares = Board.empty_squares()
	_put(state, "e1", Board.Side.WHITE, Board.Kind.KING)
	_put(state, "a1", Board.Side.WHITE, Board.Kind.ROOK)
	_put(state, "h1", Board.Side.WHITE, Board.Kind.ROOK)
	_put(state, "e8", Board.Side.BLACK, Board.Kind.KING)
	_put(state, "a8", Board.Side.BLACK, Board.Kind.ROOK)
	state.side_to_move = Board.Side.WHITE
	state.meta = {"castle": ChessRules.CASTLE_ALL, "ep": Board.NO_SQUARE, "halfmove": 0}
	match_scene._recompute()

	var castles := 0
	for move in match_scene._legal:
		if move.tags.has("castle"):
			castles += 1
	_equals(castles, 2, "dois roques gerados")

	# Toca no rei: g1 e c1 devem aparecer como destinos.
	match_scene._selection = PackedInt32Array()
	match_scene._on_square_tapped(_square("e1"))
	_equals(match_scene._selection.size(), 1, "rei selecionado")
	_check(match_scene._board.targets.has(_square("g1")), "g1 oferecido como destino")
	_check(match_scene._board.targets.has(_square("c1")), "c1 oferecido como destino")

	# Toca na torre em vez da casa de destino.
	match_scene._on_square_tapped(_square("h1"))
	_check(
		Board.kind_of(state.piece_at(_square("g1"))) == Board.Kind.KING,
		"tocar na torre também roca (rei em g1: %s)" % Board.square_name(
			state.find_piece(Board.Side.WHITE, Board.Kind.KING)
		)
	)

	# Mesma coisa do lado da dama, que usa a outra casa de torre.
	state.squares = Board.empty_squares()
	_put(state, "e1", Board.Side.WHITE, Board.Kind.KING)
	_put(state, "a1", Board.Side.WHITE, Board.Kind.ROOK)
	_put(state, "e8", Board.Side.BLACK, Board.Kind.KING)
	state.side_to_move = Board.Side.WHITE
	state.meta = {"castle": ChessRules.CASTLE_ALL, "ep": Board.NO_SQUARE, "halfmove": 0}
	match_scene._selection = PackedInt32Array()
	match_scene._recompute()
	match_scene._on_square_tapped(_square("e1"))
	match_scene._on_square_tapped(_square("a1"))
	_equals(
		Board.square_name(state.find_piece(Board.Side.WHITE, Board.Kind.KING)),
		"c1",
		"roque grande pela torre"
	)

	# E o caminho canônico: rei e depois a casa de destino.
	state.squares = Board.empty_squares()
	_put(state, "e1", Board.Side.WHITE, Board.Kind.KING)
	_put(state, "h1", Board.Side.WHITE, Board.Kind.ROOK)
	_put(state, "e8", Board.Side.BLACK, Board.Kind.KING)
	state.side_to_move = Board.Side.WHITE
	state.meta = {"castle": ChessRules.CASTLE_ALL, "ep": Board.NO_SQUARE, "halfmove": 0}
	match_scene._selection = PackedInt32Array()
	match_scene._recompute()
	match_scene._on_square_tapped(_square("e1"))
	match_scene._on_square_tapped(_square("g1"))
	_equals(Board.square_name(state.find_piece(Board.Side.WHITE, Board.Kind.KING)), "g1", "rei foi para g1")
	_equals(Board.square_name(state.find_piece(Board.Side.WHITE, Board.Kind.ROOK)), "f1", "torre foi para f1")


## O histórico e as peças capturadas são derivados de `_state.history`, não
## guardados em paralelo — então o que precisa ser verificado é que a derivação
## acompanha o jogo, inclusive quando a partida é reconstruída por um resync.
func _test_history_and_captures(match_scene: Node) -> void:
	print("histórico e capturas")
	match_scene._new_game()

	# 1. e4 e5 2. Cf3 Cc6 3. Bb5 a6 — a espanhola até o lance que ganha material.
	for step in [["e2", "e4"], ["e7", "e5"], ["g1", "f3"], ["b8", "c6"], ["f1", "b5"], ["a7", "a6"]]:
		_play(match_scene, step[0], step[1])
	_equals(
		" ".join(match_scene._notation),
		"e4 e5 Cf3 Cc6 Bb5 a6",
		"abertura anotada em português"
	)

	var top: PlayerTag = _node(match_scene, "%TopTag")
	var bottom: PlayerTag = _node(match_scene, "%BottomTag")
	_check(top.captured.is_empty(), "nenhuma peça capturada no cartão de cima")
	_check(bottom.captured.is_empty(), "nem no de baixo")

	# 4. Bxc6: o bispo branco come o cavalo preto. No mesmo aparelho o cartão de
	# baixo é o das brancas, então é ele que ganha a peça.
	_play(match_scene, "b5", "c6")
	_equals(match_scene._notation[6], "Bxc6", "captura anotada com x")
	_equals(bottom.captured.size(), 1, "uma peça no cartão das brancas")
	_equals(Board.kind_of(bottom.captured[0]), Board.Kind.KNIGHT, "a peça capturada é o cavalo")
	_equals(bottom.advantage, 3, "cavalo vale 3 de vantagem")
	_check(top.captured.is_empty(), "as pretas ainda não comeram nada")

	# 4... dxc6 devolve o material: com o bispo valendo o mesmo, a vantagem zera
	# dos dois lados e nenhum "+N" deve sobrar na tela.
	_play(match_scene, "d7", "c6")
	_equals(match_scene._notation[7], "dxc6", "recaptura de peão leva a coluna")
	_equals(top.captured.size(), 1, "uma peça no cartão das pretas")
	_equals(top.advantage, 0, "material igual não mostra vantagem para as pretas")
	_equals(bottom.advantage, 0, "nem para as brancas")

	# A linha mostra o último lance e a peça que o fez — a de destino, não a de
	# origem: depois de uma promoção quem chegou lá é a peça nova, e é dela que a
	# notação fala. No mesmo aparelho ela aparece dos dois lados, com o mesmo
	# conteúdo: quem jogou já sabe o que jogou, quem precisa da informação é o
	# outro, e ele está do outro lado do aparelho.
	var top_line: LastMoveLine = _node(match_scene, "%TopLastMove")
	var bottom_line: LastMoveLine = _node(match_scene, "%BottomLastMove")
	var top_slot: Control = _node(match_scene, "%TopLastMoveSlot")
	var bottom_slot: Control = _node(match_scene, "%BottomLastMoveSlot")
	_check(top_slot.visible and bottom_slot.visible, "a linha aparece dos dois lados")
	_check(is_equal_approx(top_line.rotation, PI), "a de cima virada para o outro jogador")
	_equals(bottom_line.rotation, 0.0, "a de baixo em pé")
	_equals(top_line.notation, "dxc6", "linha mostra o lance mais recente")
	_equals(bottom_line.notation, "dxc6", "as duas com o mesmo lance")
	_equals(Board.side_of(top_line.piece), Board.Side.BLACK, "e a cor de quem jogou")
	_equals(Board.kind_of(top_line.piece), Board.Kind.PAWN, "com a peça que se moveu")

	# Lance das brancas: as duas linhas acompanham, nenhuma se apaga.
	_play(match_scene, "b1", "c3")
	_equals(top_line.notation, "Cc3", "lance das brancas atualiza a de cima")
	_equals(bottom_line.notation, "Cc3", "e a de baixo")
	_play(match_scene, "d8", "d7")
	var line := top_line

	# Resync: a partida é reconstruída do zero a partir da lista de lances, e o
	# histórico e as capturas têm de vir junto. Um `_notation` que só soubesse
	# crescer sobreviveria a isto descrevendo a partida errada.
	var played: Array = match_scene._state.history.duplicate(true)
	match_scene._new_game()
	_equals(match_scene._notation.size(), 0, "partida nova zera o histórico")
	_check(bottom.captured.is_empty(), "e as peças capturadas")
	match_scene._apply_sync(played)
	_equals(
		" ".join(match_scene._notation),
		"e4 e5 Cf3 Cc6 Bb5 a6 Bxc6 dxc6 Cc3 Dd7",
		"resync reconstrói o histórico inteiro"
	)
	_equals(bottom.captured.size(), 1, "resync reconstrói as capturas das brancas")
	_equals(top.captured.size(), 1, "e as das pretas")
	_equals(line.notation, "Dd7", "e a linha de último lance, do lado certo")
	await get_tree().process_frame


## Abandono é um desfecho: o painel tem que aparecer, sem oferecer revanche, e o
## tabuleiro tem que parar de aceitar toques. Antes isso era só um aviso
## flutuante, e o tabuleiro continuava respondendo a toques que não iam a lugar
## nenhum.
func _test_opponent_left(match_scene: Node) -> void:
	print("oponente saiu")
	match_scene._new_game()
	match_scene._on_opponent_left()

	_check(match_scene.get_node("%ResultLayer").visible, "painel de fim de partida aparece")
	_equals(match_scene.get_node("%ResultTitle").text, "O oponente saiu", "título do painel")
	_equals(match_scene.get_node("%RematchButton").visible, false, "sem revanche contra ninguém")

	match_scene._selection = PackedInt32Array()
	match_scene._on_square_tapped(_square("e2"))
	_check(match_scene._selection.is_empty(), "tabuleiro deixa de aceitar toques")

	match_scene._new_game()
	_equals(match_scene.get_node("%ResultLayer").visible, false, "revanche limpa o painel")


## Modo mesa: o aparelho fica deitado entre os dois jogadores, e o que gira é o
## que pertence a quem está do outro lado — as peças dele e o cartão dele. O
## tabuleiro, as coordenadas e os destaques ficam parados: girar tudo seria a
## mesma tela ao contrário, que resolve para um e quebra para o outro.
func _test_table_mode(match_scene: Node) -> void:
	print("modo mesa")
	var board: BoardView = match_scene._board
	_check(board.table_mode, "ligado no jogo no mesmo aparelho")
	var top_card: PlayerTag = _node(match_scene, "%TopTag")
	_check(top_card.upside_down, "o cartão de cima vira")
	_check(is_equal_approx(top_card.rotation, PI), "e a rotação chega ao nó (%f)" % top_card.rotation)
	_check(top_card.pivot_offset.x > 0.0, "com o pivô no centro (%s)" % top_card.pivot_offset)
	_check(not _node(match_scene, "%BottomTag").upside_down, "o de baixo não")

	_check(
		board._turned(Board.piece(Board.Side.BLACK, Board.Kind.PAWN)),
		"peça de quem está do outro lado gira"
	)
	_check(
		not board._turned(Board.piece(Board.Side.WHITE, Board.Kind.PAWN)),
		"peça de quem está deste lado fica em pé"
	)
	_check(not board._turned(0), "casa vazia não gira nada")

	# Em rede as pretas veem o tabuleiro do lado delas (`flipped`), e quem fica em
	# pé acompanha a orientação. Não há mais botão para girar, mas a regra
	# continua ligada à orientação e não à cor.
	board.flipped = true
	_check(
		board._turned(Board.piece(Board.Side.WHITE, Board.Kind.PAWN)),
		"com o tabuleiro girado quem vira é o outro lado"
	)
	board.flipped = false

	# Em rede cada um olha a própria tela: nada vira.
	board.table_mode = false
	_check(
		not board._turned(Board.piece(Board.Side.BLACK, Board.Kind.PAWN)),
		"fora do modo mesa nenhuma peça gira"
	)
	board.table_mode = true


## Arrastar a peça é o mesmo lance do toque duplo, feito num gesto só: a casa de
## origem sai na descida do dedo, a de destino na subida — e são exatamente as
## duas casas que os dois toques emitiriam. É por isso que as regras não sabem
## que o arrasto existe, e é isso que estes testes protegem.
func _test_drag(match_scene: Node) -> void:
	print("arrastar a peça")
	match_scene._new_game()
	var board: BoardView = match_scene._board
	board.layout()
	_check(board._cell > 0.0, "o tabuleiro tem tamanho (casa de %.1f px)" % board._cell)

	var from := board.rect_of(_square("e2")).get_center()
	var to := board.rect_of(_square("e4")).get_center()

	board._gui_input(_press(from))
	_equals(match_scene._selection.size(), 1, "a descida do dedo já seleciona, como o toque")
	_equals(board._drag_square, _square("e2"), "e arma o arrasto na peça pega")

	# Dedo nenhum fica parado. Abaixo do limiar continua sendo toque simples,
	# senão a peça sairia da casa por um tremor de dois pixels.
	board._input(_motion(board, from + Vector2(1.0, 1.0)))
	_check(not board.dragging, "um tremor não vira arrasto")
	board._input(_motion(board, to))
	_check(board.dragging, "andar além do limiar vira arrasto")

	board._input(_release(board, to))
	_equals(match_scene._state.ply, 1, "soltar no destino joga o lance")
	_equals(Board.square_name(match_scene._state.history[0]["p"][1]), "e4", "o peão foi para e4")
	_check(not board.dragging, "e o arrasto termina")
	_equals(board._pointer, "", "com o gesto liberado para o próximo")

	# Soltar de volta na origem não é lance: desistir de um arrasto não pode
	# custar a seleção, senão o jogador teria de recomeçar do zero.
	var origin := board.rect_of(_square("e7")).get_center()
	board._gui_input(_press(origin))
	board._input(_motion(board, origin + Vector2(0.0, board._cell)))
	board._input(_release(board, origin))
	_equals(match_scene._state.ply, 1, "voltar para a origem não joga nada")
	_equals(match_scene._selection.size(), 1, "e a peça continua selecionada")

	# O Android manda o toque e ainda a emulação de mouse do mesmo dedo. Sem a
	# trava de origem, um gesto só soltaria o lance duas vezes — e a segunda
	# cairia na casa de destino selecionando a peça que acabou de chegar.
	var target := board.rect_of(_square("e5")).get_center()
	board._gui_input(_press(origin))
	board._input(_mouse_motion(board, target))
	_check(not board.dragging, "o mouse emulado não entra num gesto de toque")
	board._input(_motion(board, target))
	_check(board.dragging, "mas o toque continua o gesto")
	board._input(_mouse_release(board, target))
	_equals(match_scene._state.ply, 1, "a soltura emulada não joga nada")
	board._input(_release(board, target))
	_equals(match_scene._state.ply, 2, "o lance sai uma vez só, no evento de toque")


## Captura encadeada pelo toque, que é onde a regra certa parecia um jogo
## quebrado: as regras geravam a sequência dupla, mas tocar na casa de destino
## não movia nada — a sequência ainda não tinha terminado — e a tela não dizia
## isso. Da cadeira do jogador, o lance tinha sido recusado.
func _test_checkers_capture_taps() -> void:
	print("damas captura pelo toque")
	Game.start_hotseat(Game.CHECKERS)
	var scene := preload("res://scenes/match.tscn").instantiate()
	add_child(scene)
	await get_tree().process_frame

	# Rota única: c3 come d4 caindo em e5, e de e5 só resta comer f6 até g7.
	# Sem escolha a fazer, um toque em e5 tem de resolver o lance inteiro.
	_lay_out(scene, ["c3"], ["d4", "f6"])
	scene._on_square_tapped(_square("c3"))
	_equals(scene._selection.size(), 1, "a pedra é selecionada")
	_check(scene._board.capture_targets.has(_square("e5")), "e5 é oferecido como captura")

	scene._on_square_tapped(_square("e5"))
	_equals(scene._state.ply, 1, "um toque no destino resolve a captura forçada")
	_equals(
		Board.kind_of(scene._state.squares[_square("g7")]),
		Board.Kind.MAN,
		"a pedra terminou em g7, no fim da sequência"
	)
	_equals(scene._notation[0], "c3xe5xg7", "e as duas capturas ficam na notação")

	# Rota dupla: de e5 dá para ir por d6 (até c7) ou por f6 (até g7). Aí existe
	# escolha de verdade, e o toque a mais é o jogador escolhendo — mas a tela
	# tem de dizer que a captura continua.
	_lay_out(scene, ["c3"], ["d4", "d6", "f6"])
	scene._on_square_tapped(_square("c3"))
	scene._on_square_tapped(_square("e5"))
	_equals(scene._state.ply, 0, "com duas rotas, o lance espera a escolha")
	_equals(scene._selection.size(), 2, "e a selecção guarda o caminho já andado")
	_check(scene._hint.contains("continua"), "a tela avisa que a captura continua")
	_check(scene._board.capture_targets.has(_square("c7")), "c7 é oferecido")
	_check(scene._board.capture_targets.has(_square("g7")), "g7 também")

	scene._on_square_tapped(_square("g7"))
	_equals(scene._state.ply, 1, "escolhida a rota, o lance acontece")

	# Captura obrigatória: com c3 podendo comer, a pedra de g3 não anda, e a tela
	# diz o motivo em vez de ficar muda.
	_lay_out(scene, ["c3", "g3"], ["d4"])
	scene._on_square_tapped(_square("g3"))
	_check(scene._selection.is_empty(), "a pedra sem captura não é selecionada")
	_check(scene._hint.contains("obrigatória"), "a tela avisa que a captura é obrigatória (obtido: '%s')" % scene._hint)

	scene.queue_free()
	await get_tree().process_frame


## Os cavalos vão e voltam duas vezes: a posição inicial aparece pela terceira
## vez, a partida acaba empatada e o painel diz por quê.
func _test_repetition_draw() -> void:
	print("empate por repetição")
	Game.start_hotseat(Game.CHESS)
	var scene := preload("res://scenes/match.tscn").instantiate()
	add_child(scene)
	await get_tree().process_frame
	for round in 2:
		for step in [["g1", "f3"], ["g8", "f6"], ["f3", "g1"], ["f6", "g8"]]:
			_play(scene, step[0], step[1])
	_equals(scene._outcome, Ruleset.Outcome.DRAW, "a terceira vez da mesma posição empata")
	_check(scene._result_detail().contains("repetição"), "e o painel diz o motivo (obtido: '%s')" % scene._result_detail())
	scene.queue_free()
	await get_tree().process_frame


## Desistir e propor empate pelo diálogo do botão de sair, sem sair da mesa: no
## mesmo aparelho, contra o bot e em rede.
func _test_end_options() -> void:
	print("desistir e propor empate")
	Game.start_hotseat(Game.CHESS)
	var scene := preload("res://scenes/match.tscn").instantiate()
	add_child(scene)
	await get_tree().process_frame
	var options: Array = scene._end_options()
	_equals(options.map(func(o): return o[0]), ["Empatar", "As brancas desistem"], "mesmo aparelho: empatar e a vez desiste")
	(options[0][1] as Callable).call()
	_equals(scene._outcome, Ruleset.Outcome.DRAW, "empatar encerra empatado")
	_check(scene._result_detail().contains("combinado"), "e o painel diz que foi combinado")
	_check((_node(scene, "%ResultLayer") as Control).visible, "o painel de fim abre")
	_check(scene._end_options().is_empty(), "partida encerrada não oferece mais nada")
	scene._new_game()
	_play(scene, "e2", "e4")
	options = scene._end_options()
	_equals(options[1][0], "As pretas desistem", "a desistência é de quem tem a vez")
	(options[1][1] as Callable).call()
	_equals(scene._outcome, Ruleset.Outcome.WHITE_WINS, "as pretas desistiram, as brancas vencem")
	_equals(scene._result_detail(), "As pretas desistiram.", "com o motivo no painel")
	scene._new_game()
	_equals(scene._outcome, Ruleset.Outcome.ONGOING, "a revanche começa do zero")
	scene.queue_free()
	await get_tree().process_frame

	Game.bot_side = Board.Side.BLACK
	Game.start_solo(Game.CHESS)
	scene = preload("res://scenes/match.tscn").instantiate()
	add_child(scene)
	await get_tree().process_frame
	scene._offer_draw()
	_equals(scene._outcome, Ruleset.Outcome.DRAW, "bot sem vantagem aceita o empate")
	scene._new_game()
	scene._state.set_piece(_square("d1"), 0)
	scene._recompute()
	scene._offer_draw()
	_equals(scene._outcome, Ruleset.Outcome.ONGOING, "bot com uma dama a mais recusa")
	scene._resign()
	_equals(scene._outcome, Ruleset.Outcome.BLACK_WINS, "desistir contra o bot dá a vitória a ele")
	_equals(scene._result_detail(), "Você desistiu.", "e o painel fala com quem desistiu")
	scene.queue_free()
	await get_tree().process_frame

	Game.mode = Game.Mode.ONLINE
	Game.game_id = Game.CHESS
	Game.local_side = Board.Side.WHITE
	Net.local_side = Board.Side.WHITE
	Net.local_seat = 0
	Net.connected = true
	scene = preload("res://scenes/match.tscn").instantiate()
	add_child(scene)
	await get_tree().process_frame
	scene._offer_draw()
	_equals(scene._draw_offered, 0, "em rede a proposta espera a resposta")
	_equals(scene._end_options().size(), 1, "e não dá para propor de novo enquanto isso")
	Net.draw_message.emit("draw_no", 0, 1)
	_equals(scene._draw_offered, -1, "recusada, a proposta acaba")
	_equals(scene._outcome, Ruleset.Outcome.ONGOING, "e a partida segue")
	scene._offer_draw()
	Net.draw_message.emit("draw_ok", 0, 1)
	_equals(scene._outcome, Ruleset.Outcome.DRAW, "aceita, é empate")
	_check(scene._reported, "e o empate vai para o relay")
	scene._new_game()
	Net.draw_message.emit("draw", 3, 1)
	_check(not is_instance_valid(scene._draw_card), "proposta de outro lance é ignorada")
	Net.draw_message.emit("draw", 0, 1)
	_check(is_instance_valid(scene._draw_card), "a proposta do oponente aparece num cartão")
	scene._draw_card.accepted.emit()
	_equals(scene._outcome, Ruleset.Outcome.DRAW, "aceitar a proposta empata")
	scene._new_game()
	Net.draw_message.emit("draw", 0, 1)
	_play(scene, "e2", "e4")
	_check(not is_instance_valid(scene._draw_card), "um lance jogado tira a proposta da tela")
	scene._new_game()
	Net.draw_message.emit("draw", 0, 1)
	scene._on_opponent_left()
	_check(not is_instance_valid(scene._draw_card), "o fim da partida tira a proposta da tela")
	scene._new_game()
	Net.resigned.emit(1, 0)
	_equals(scene._outcome, Ruleset.Outcome.WHITE_WINS, "o oponente desistiu, vencemos")
	_equals(scene._result_detail(), "O oponente desistiu.", "com o motivo no painel")
	_check((_node(scene, "%RematchButton") as Control).visible, "e a revanche continua possível")
	Net.connected = false
	scene.queue_free()
	await get_tree().process_frame


## Elo: o desfecho vai ao relay uma vez, o hash dos lances é o mesmo nos dois
## aparelhos, e o Elo que o relay devolve fica no painel mesmo quando ele reabre.
func _test_rated_result() -> void:
	var MatchScript: GDScript = preload("res://scenes/match.gd")
	print("Elo da partida online")
	_equals(
		MatchScript.moves_hash([{"p": PackedInt32Array([12, 28]), "pr": 0}]),
		MatchScript.moves_hash([{"p": [12.0, 28.0], "pr": 0.0}]),
		"lance jogado aqui e lance vindo de JSON dão o mesmo hash"
	)
	_check(
		MatchScript.moves_hash([{"p": [12, 28]}]) != MatchScript.moves_hash([{"p": [12, 20]}]),
		"lances diferentes, hash diferente"
	)

	Game.mode = Game.Mode.ONLINE
	Game.game_id = Game.CHESS
	Game.local_side = Board.Side.WHITE
	Net.local_side = Board.Side.WHITE
	Net.local_seat = 0
	var scene := preload("res://scenes/match.tscn").instantiate()
	add_child(scene)
	await get_tree().process_frame

	scene._on_opponent_left()
	_check(scene._reported, "o abandono do outro vai para o relay")
	scene._show_overlay("O oponente saiu", "A partida foi encerrada no lance 0.", false)
	Net.rated.emit([{"seat": 1, "elo": 1180, "delta": -20}, {"seat": 0, "elo": 1220, "delta": 20}])
	_check(str(scene._result_stats()).contains("1220"), "o painel mostra o nosso Elo novo")
	_check(str(scene._result_stats()).contains("Elo +20"), "com a variação")
	_equals(Account.elo, 1220, "e a conta fica com ele")
	scene._show_overlay("O oponente saiu", "De novo.", false)
	_check(str(scene._result_stats()).contains("1220"), "e ele continua lá quando o painel reabre")

	scene._new_game()
	_check(not scene._reported and scene._rating_text.is_empty(), "a revanche começa sem relato nem Elo")
	_check(not str(scene._result_stats()).contains("1220"), "e sem o bloco de Elo")
	Account.elo = 0
	scene.queue_free()
	await get_tree().process_frame


## Revanche em rede é convite: quem pede espera, quem recebe decide, e as cores
## trocam. Antes um toque reiniciava os dois lados na hora — o outro jogador era
## arrastado para um tabuleiro novo sem ter sido consultado, e quem começou de
## brancas começava de brancas para sempre.
## A moeda do sorteio de cor gira na primeira partida em rede de xadrez e damas,
## e só nela: não para quem assiste, nem no mesmo aparelho, nem na volta de uma
## queda.
func _test_coin_toss() -> void:
	print("moeda do sorteio de cor")
	_equals(CoinToss.face_at(0.0), Board.Side.WHITE, "a moeda começa na face branca")
	_equals(CoinToss.face_at(PI), Board.Side.BLACK, "meia volta mostra a preta")
	_equals(CoinToss.face_at(CoinToss.HALF_TURNS * PI), Board.Side.WHITE, "o giro par para na branca")
	_equals(CoinToss.face_at((CoinToss.HALF_TURNS + 1) * PI), Board.Side.BLACK, "e o ímpar na preta")

	Game.mode = Game.Mode.ONLINE
	Game.game_id = Game.CHESS
	Game.local_side = Board.Side.BLACK
	Net.local_side = Board.Side.BLACK
	Net.local_seat = 0
	Net.is_spectator = false
	# Com relógio e ligado: é o caso em que o tempo de brancas corria por baixo da moeda.
	var time_control := Game.time_control
	Game.time_control = 1
	Net.connected = true
	var scene := preload("res://scenes/match.tscn").instantiate()
	add_child(scene)
	await get_tree().process_frame
	var coin: CoinToss = scene._coin_toss
	_check(is_instance_valid(coin), "a primeira partida em rede mostra a moeda")
	_equals(coin._caption.text, "Você joga de pretas", "com a cor de quem vê")
	_equals(coin.kind, Board.Kind.PAWN, "e um peão nas faces do xadrez")
	_equals(coin.mouse_filter, Control.MOUSE_FILTER_IGNORE, "sem segurar o toque")
	_check(not scene._premove_allowed(), "com a moeda na tela não se planeja lance")
	await get_tree().create_timer(CoinToss.SPIN).timeout
	_equals(float(scene._clock[Board.Side.WHITE]), Game.clock_initial(), "o relógio não anda com a moeda na tela")
	await get_tree().create_timer(CoinToss.HOLD + CoinToss.FADE + 0.4).timeout
	_check(not is_instance_valid(coin), "e some sozinha")
	_equals(scene._premove_allowed(), Prefs.premove_on(), "sem a moeda o lance planejado volta")
	await get_tree().create_timer(0.3).timeout
	_check(float(scene._clock[Board.Side.WHITE]) < Game.clock_initial(), "e depois dela o relógio de brancas corre")
	scene.queue_free()
	Game.time_control = time_control
	Net.connected = false
	await get_tree().process_frame

	var cases := [
		["damas", Game.CHECKERS, Game.Mode.ONLINE, false, true],
		["quem assiste", Game.CHESS, Game.Mode.ONLINE, true, false],
		["mesmo aparelho", Game.CHESS, Game.Mode.HOTSEAT, false, false],
	]
	for case in cases:
		Game.game_id = case[1]
		Game.mode = case[2]
		Net.is_spectator = case[3]
		scene = preload("res://scenes/match.tscn").instantiate()
		add_child(scene)
		await get_tree().process_frame
		_equals(is_instance_valid(scene._coin_toss), case[4], "moeda em %s" % case[0])
		if case[1] == Game.CHECKERS:
			_equals(scene._coin_toss.kind, Board.Kind.MAN, "com a pedra de damas nas faces")
		scene.queue_free()
		await get_tree().process_frame
	Net.is_spectator = false

	# Volta de uma queda: a sala já tinha uma partida começada neste aparelho.
	Game.mode = Game.Mode.ONLINE
	Game.game_id = Game.CHESS
	Net._expected_code = "MOEDA1"
	Prefs.restart_match("MOEDA1", int(Time.get_unix_time_from_system()) - 60)
	scene = preload("res://scenes/match.tscn").instantiate()
	add_child(scene)
	await get_tree().process_frame
	_check(Game.match_resumed, "a partida reaberta é a mesma")
	_check(not is_instance_valid(scene._coin_toss), "e a moeda não gira de novo")
	scene.queue_free()
	await get_tree().process_frame
	Net._expected_code = ""
	Game.local_side = Board.Side.WHITE
	Net.local_side = Board.Side.WHITE


func _test_rematch() -> void:
	print("revanche")
	Game.mode = Game.Mode.ONLINE
	Game.local_side = Board.Side.WHITE
	Net.local_side = Board.Side.WHITE
	Game.game_id = Game.CHESS
	var scene := preload("res://scenes/match.tscn").instantiate()
	add_child(scene)
	await get_tree().process_frame

	var button: Button = _node(scene, "%RematchButton")
	var decline: Button = _node(scene, "%RematchDeclineButton")
	var dress: Button = scene.get_node("%ResultLayer").find_child("Dress", true, false)
	scene._on_opponent_left()
	_equals(button.visible, false, "sem revanche contra quem saiu")
	_equals(dress.visible, false, "nem visual para trocar")

	# Nós pedimos: o botão vira espera, e a partida não recomeça sozinha.
	scene._new_game()
	scene._show_overlay("Fim", "", true)
	_equals(dress.is_visible_in_tree(), true, "com revanche, dá para trocar o visual")
	dress.pressed.emit()
	var shop: Node = get_tree().get_first_node_in_group(&"back_layer")
	_check(shop is ShopPanel and shop.over_game == Game.CHESS, "que abre a loja do xadrez")
	scene._request_rematch()
	_equals(scene._rematch, scene.Rematch.ASKED, "o pedido fica pendente")
	_check(button.disabled, "o botão espera a resposta")
	_equals(scene._state.ply, 0, "e nada recomeça antes dela")
	_equals(Game.local_side, Board.Side.WHITE, "as cores só trocam quando aceitam")

	# Ele aceita: aí sim recomeça, com as cores trocadas.
	scene._on_rematch_accepted()
	_equals(scene._rematch, scene.Rematch.IDLE, "o convite se resolve")
	_equals(Game.local_side, Board.Side.BLACK, "quem era brancas joga de pretas")
	_equals(scene._board.flipped, true, "e o tabuleiro vira junto")
	_check(shop.is_queued_for_deletion(), "a loja aberta fecha com a partida nova")

	# Na revanche quem abriu (assento 0) joga de pretas, e o primeiro lance de
	# brancas vem do assento 1. Com a conta fixa "assento 0 é brancas" ele era
	# recusado como "não é a vez dele", e a revanche travava no primeiro lance.
	Net.local_seat = 0
	Net.player_names = {0: "Ana", 1: "Bia"}
	_equals(scene._opponent_name(), "Bia", "o cartão do oponente segue o assento dele")
	var e4 := {"p": [_square("e2"), _square("e4")], "pr": 0, "n": 0}
	scene._on_remote_move(e4.merged({"seat": 0}))
	_equals(scene._state.ply, 0, "lance de brancas vindo do nosso assento é recusado")
	scene._on_remote_move(e4.merged({"seat": 1}))
	_equals(scene._state.ply, 1, "e o do assento que joga de brancas entra")
	Net.player_names = {}

	# Ele pede: a resposta é nossa, e recusar não recomeça nada.
	scene._show_overlay("Fim", "", true)
	scene._on_rematch_requested()
	_equals(scene._rematch, scene.Rematch.INVITED, "o convite dele fica pendente")
	_check(decline.visible, "e aparece como pergunta, com recusa")
	scene._decline_rematch()
	_equals(scene._rematch, scene.Rematch.IDLE, "recusar encerra o convite")
	_equals(Game.local_side, Board.Side.BLACK, "sem trocar cor nenhuma")

	# Os dois clicam quase juntos: é acordo, não dois pedidos empacados.
	scene._show_overlay("Fim", "", true)
	scene._request_rematch()
	scene._on_rematch_requested()
	_equals(scene._rematch, scene.Rematch.IDLE, "pedidos cruzados viram acordo")
	_equals(Game.local_side, Board.Side.WHITE, "e a cor troca uma vez só")

	# A cor vem no aceite: quem recebe adota, não inverte por conta própria.
	scene._show_overlay("Fim", "", true)
	scene._request_rematch()
	scene._on_rematch_accepted(0)
	_equals(Game.local_side, Board.Side.WHITE, "a cor da revanche é a que o aceite diz")
	scene._show_overlay("Fim", "", true)
	scene._on_rematch_requested()
	scene._request_rematch()
	_equals(Game.local_side, Board.Side.BLACK, "quem aceita passa as brancas ao outro assento")

	# Caímos bem na hora do aceite: o outro já está na revanche, e o `sync` dele é
	# o que avisa. Entramos nela com a cor que veio, e não com a antiga.
	scene._resign()
	scene._request_rematch()
	Net.sync_white = 0
	Net.sync_done = false
	scene._apply_sync([{"p": [_square("e2"), _square("e4")], "pr": 0}])
	_equals(Game.local_side, Board.Side.WHITE, "quem perdeu o aceite entra na revanche com a cor dela")
	_equals(scene._state.ply, 1, "e com os lances que já houve")
	_equals(scene._rematch, scene.Rematch.IDLE, "e o pedido se resolve")
	# O contrário: o `sync` atrasado é da partida que acabou. Quem já está na
	# revanche não volta a ela.
	Net.sync_white = 1
	Net.sync_done = true
	scene._apply_sync([{"p": [_square("d2"), _square("d4")], "pr": 0}, {"p": [_square("d7"), _square("d5")], "pr": 0}])
	_equals(scene._state.ply, 1, "o histórico da partida de antes não substitui a revanche")
	_equals(Game.local_side, Board.Side.WHITE, "nem a cor dela")
	Net.sync_white = -1
	Net.sync_done = false

	scene.queue_free()
	await get_tree().process_frame
	Game.mode = Game.Mode.HOTSEAT


## Mate do louco, e a revisão por cima do resultado. Sem Stockfish (a CI roda
## esta suíte antes de instalar o motor) o replay funciona e a tela diz por que
## não há marcas; com ele, o mate sai como o melhor lance.
func _test_review() -> void:
	print("revisão")
	Game.start_hotseat(Game.CHESS)
	var scene := preload("res://scenes/match.tscn").instantiate()
	add_child(scene)
	await get_tree().process_frame
	for step in [["f2", "f3"], ["e7", "e5"], ["g2", "g4"], ["d8", "h4"]]:
		_play(scene, step[0], step[1])
	scene._board.cancel_animation()
	scene._show_overlay("Fim", "", true)
	var review_button: Button = _node(scene, "%ReviewButton")
	_check(review_button.visible, "xadrez terminado oferece a revisão")

	review_button.pressed.emit()
	var panel: ReviewPanel = scene.get_child(scene.get_child_count() - 1)
	_equals(panel._moves.get_child_count(), 4, "um botão por meio-lance")
	panel._show(4)
	_equals(panel._board.state.squares, scene._state.squares, "o fim do replay é a posição final")
	panel._show(-3)
	_equals(panel._ply, 0, "voltar além do começo para na posição inicial")

	for _i in 300:
		if panel._thread == null:
			break
		await get_tree().process_frame
		OS.delay_msec(20)
	_check(panel._thread == null, "a análise termina")
	if panel._entries.is_empty():
		_check(panel._status.text.begins_with("Não foi possível analisar"), "sem motor, a tela diz por quê")
		_check(not panel._graph.visible and not panel._bar.visible, "e não há gráfico nem barra")
	else:
		panel._show(4)
		_check(panel._status.text.contains("Dh4#"), "o mate aparece na revisão (%s)" % panel._status.text)
		_equals(panel._entries[3]["verdict"], GameReview.Verdict.BEST, "o mate é o melhor lance")
		# Erro ou erro grave: a nota exata depende da versão do motor e do tempo
		# de busca (o Stockfish da CI é outro), e o que importa é não passar batido.
		_check(panel._entries[2]["verdict"] >= GameReview.Verdict.MISTAKE, "2.g4 é marcado como erro")
		panel._show(0)
		_check(panel._status.text.begins_with("Precisão: brancas"), "a revisão abre com a precisão (%s)" % panel._status.text)
		_check(panel._graph.visible, "o gráfico aparece com a análise")
		_equals(panel._curve.size(), 5, "um ponto por posição")
		_equals(panel._curve[4], 0.0, "o mate das pretas leva a curva a zero")
		_check(panel._graph.dots.has(3), "o erro grave vira ponto no gráfico")
		panel._graph.seek.emit(2)
		_equals(panel._ply, 2, "tocar no gráfico leva ao lance")
		_check(panel._bar.visible, "a barra mostra quem está na frente")
		_equals(panel._bar.white, panel._curve[2], "com a nota da posição na tela")

	panel.close()
	await get_tree().process_frame
	_check(not is_instance_valid(panel), "fechar a revisão a remove")
	_check(_node(scene, "%ResultLayer").visible, "e o resultado continua lá embaixo")
	scene.queue_free()
	await get_tree().process_frame


## Na revisão só a cor de quem jogou se mexe: o desafio sai dos erros dela, e
## não dos do oponente — que abririam com a vez dele. A análise é injetada, para
## o teste valer com ou sem Stockfish.
func _test_review_side() -> void:
	print("revisão: só a cor de quem jogou")
	var history := []
	var rules := ChessRules.new()
	var state := rules.initial_state()
	for uci in ["f2f3", "e7e5", "g2g4", "d8h4"]:
		var move := rules.move_from_uci(state, uci)
		history.append(move.to_dict())
		rules.apply_move(state, move)
	var panel := ReviewPanel.new()
	add_child(panel)
	panel.open(history, Board.Side.WHITE)
	await _settle(panel, "_thread")
	_check(not panel._board.flipped, "de brancas, brancas embaixo")
	var fake := func(side: int, verdict: int, best: String) -> Dictionary:
		return {"san": "x", "side": side, "verdict": verdict, "missed_mate": false, "best": best, "best_san": "x", "score": 50.0}
	panel._entries = [
		fake.call(Board.Side.WHITE, GameReview.Verdict.GOOD, ""),
		fake.call(Board.Side.BLACK, GameReview.Verdict.MISTAKE, "e7e6"),
		fake.call(Board.Side.WHITE, GameReview.Verdict.BLUNDER, "e2e4"),
		fake.call(Board.Side.BLACK, GameReview.Verdict.BEST, ""),
	]

	panel._show(2)
	_check(not panel._retry.visible, "erro do oponente não vira desafio")
	_equals(panel._detail.text, "Havia um lance melhor.", "mas a revisão ainda aponta o erro")
	panel._show(3)
	_check(panel._retry.visible, "erro de quem jogou vira desafio")
	panel._retry.pressed.emit()
	var challenge: ChallengeView = panel._challenge
	_equals(challenge._state.side_to_move, Board.Side.WHITE, "com a vez das brancas")
	challenge._on_tap(_square("e7"))
	_equals(challenge._pick, Board.NO_SQUARE, "peça preta não se ergue")
	challenge._on_tap(_square("e2"))
	_equals(challenge._pick, _square("e2"), "peça branca sim")
	challenge._action.pressed.emit()
	_check(not challenge.visible, "desistir volta à revisão")

	# No mesmo aparelho os dois lados eram de quem revisa.
	panel._side = -1
	panel._show(2)
	_check(panel._retry.visible, "no mesmo aparelho o erro das pretas também vira desafio")
	panel.close()
	await get_tree().process_frame

	panel = ReviewPanel.new()
	add_child(panel)
	panel.open(history, Board.Side.BLACK)
	_check(panel._board.flipped, "de pretas, o tabuleiro vira")
	panel.close()
	await get_tree().process_frame


## 4.d3 deixa passar o Dxf7#: a revisão oferece o desafio, três erros trazem a
## dica, e o mate resolve. Sem Stockfish não há análise e nem desafio.
func _test_puzzle() -> void:
	print("desafio do mate")
	Game.start_hotseat(Game.CHESS)
	var scene := preload("res://scenes/match.tscn").instantiate()
	add_child(scene)
	await get_tree().process_frame
	Prefs.forget_training()
	for step in [["e2", "e4"], ["e7", "e5"], ["f1", "c4"], ["b8", "c6"], ["d1", "h5"], ["g8", "f6"], ["d2", "d3"]]:
		_play(scene, step[0], step[1])
	scene._board.cancel_animation()
	scene._show_overlay("Fim", "", true)
	(_node(scene, "%ReviewButton") as Button).pressed.emit()
	var panel: ReviewPanel = scene.get_child(scene.get_child_count() - 1)
	await _settle(panel, "_thread")
	var played := Prefs.training().map(func(card): return card["played"])
	Prefs.forget_training()
	Prefs.forget_history()
	if not panel._entries.is_empty():
		# No mesmo aparelho os dois lados são do jogador: os dois erros entram.
		_check("g8f6" in played and "d2d3" in played, "a revisão manda 3...Cf6 e 4.d3 para o treino (%s)" % [played])
	if panel._entries.is_empty():
		panel._show(7)
		_check(not panel._retry.visible, "sem análise, sem desafio")
		panel.close()
		scene.queue_free()
		await get_tree().process_frame
		return

	var challenge: ChallengeView = panel._challenge
	panel._show(1)
	_check(not panel._retry.visible, "lance bom não oferece desafio")

	# 3...Cf6?? deixa o mate: o desafio é achar um lance que segure. a6 não
	# segura (Dxf7# continua), e depois de três erros a dica aponta a peça.
	panel._show(6)
	_check(panel._retry.visible, "erro grave oferece o desafio")
	panel._retry.pressed.emit()
	_check(challenge._status.text.begins_with("Ache um lance melhor! Jogam as pretas"), "o desafio do erro começa (%s)" % challenge._status.text)
	for attempt in 3:
		challenge._on_tap(_square("a7"))
		challenge._on_tap(_square("a6"))
		await _settle(challenge, "_checker")
		_check(challenge._status.text.contains("ainda perde muito"), "a6 é recusado (%d)" % (attempt + 1))
	var best := ChessRules.new().move_from_uci(challenge._state, str(panel._entries[5]["best"]))
	_equals(challenge._pick, best.from_square(), "a dica aponta a peça do melhor lance")
	# Vale qualquer lance que segure, não só o do motor: g6 e De7 tapam o f7.
	var other := "d8e7" if panel._entries[5]["best"] != "d8e7" else "g7g6"
	challenge._on_tap(Board.square(other.unicode_at(0) - 97, int(other[1]) - 1))
	challenge._on_tap(Board.square(other.unicode_at(2) - 97, int(other[3]) - 1))
	await _settle(challenge, "_checker")
	_check(challenge._solved, "outro lance bom também resolve (%s)" % challenge._status.text)
	challenge._action.pressed.emit()

	panel._show(7)
	_check(panel._retry.visible, "o mate perdido oferece o desafio")
	_check(not panel._detail.text.contains("Dxf7") and not panel._status.text.contains("Dxf7"), "sem entregar a resposta (%s)" % panel._detail.text)
	panel._retry.pressed.emit()
	_check(challenge._status.text.begins_with("Encontre o mate"), "o desafio começa (%s)" % challenge._status.text)
	_equals(challenge._board.state.squares, panel._states[6].squares, "na posição de antes do 4.d3")
	_check(not panel._nav.visible, "a navegação some durante o desafio")
	_check(not panel._graph.visible and not panel._bar.visible, "gráfico e barra também, para não entregar a resposta")

	for attempt in 3:
		challenge._on_tap(_square("a2"))
		challenge._on_tap(_square("a3"))
		await _settle(challenge, "_checker")
		_check(challenge._status.text.contains("escapar"), "a3 é recusado (%d)" % (attempt + 1))
	_equals(challenge._pick, _square("h5"), "depois de três erros a dama vira a dica")

	challenge._on_tap(_square("f7"))
	await _settle(challenge, "_checker")
	_check(challenge._solved, "Dxf7# resolve o desafio")
	_check(challenge._status.text.contains("xeque-mate"), "e a tela comemora (%s)" % challenge._status.text)
	challenge._action.pressed.emit()
	_check(panel._puzzle < 0 and panel._nav.visible, "voltar devolve a revisão")
	_check(panel._graph.visible and panel._bar.visible, "com gráfico e barra de volta")

	panel.close()
	await get_tree().process_frame
	_check(not is_instance_valid(panel), "fechar no meio de tudo não trava")
	scene.queue_free()
	await get_tree().process_frame


## Motor que vê sempre a mesma nota para quem tem a vez, sem mate.
class FixedEngine extends Stockfish:
	var wdl := [0, 1000, 0]

	func search(_fen: String, _ms: int, _moves := PackedStringArray(), _nodes := 0) -> Dictionary:
		return {"best": "(none)", "cp": 0, "mate": 0, "wdl": wdl}


## Quem confere o desafio discorda da análise que escolheu o melhor lance: o
## lance da dica continua valendo, e a subpromoção dele dá para jogar.
func _test_puzzle_disagreement() -> bool:
	print("desafio: motor que confere discorda da análise")
	var challenge := ChallengeView.new()
	add_child(challenge)
	var engine := FixedEngine.new()
	challenge._engine = engine
	var start := ChessRules.new().initial_state()
	for mate in [false, true]:
		# Para o motor, qualquer lance deixa 50%; a análise dizia 90%.
		challenge.start(start, "e2e4", "e4", 90.0, mate)
		challenge._on_tap(_square("e2"))
		challenge._on_tap(_square("e4"))
		await _settle(challenge, "_checker")
		_check(challenge._solved, "o melhor lance resolve (mate: %s)" % mate)

	challenge.start(start, "e2e4", "e4", 90.0, false)
	challenge._on_tap(_square("d2"))
	challenge._on_tap(_square("d4"))
	await _settle(challenge, "_checker")
	_check(challenge._solved, "lance tão bom quanto o melhor também resolve")

	var state := ChessRules.new().initial_state()
	state.squares.fill(0)
	state.set_piece(_square("a1"), Board.piece(Board.Side.WHITE, Board.Kind.KING))
	state.set_piece(_square("h3"), Board.piece(Board.Side.BLACK, Board.Kind.KING))
	state.set_piece(_square("b7"), Board.piece(Board.Side.WHITE, Board.Kind.PAWN))
	state.meta["castle"] = 0
	for pair in [["b7b8n", Board.Kind.KNIGHT], ["a1a2", Board.Kind.QUEEN]]:
		challenge.start(state, pair[0], "", 50.0, false)
		challenge._on_tap(_square("b7"))
		_equals(challenge._move_to(_square("b8")).promotion, pair[1], "promoção com %s de melhor lance" % pair[0])
	challenge.queue_free()
	await get_tree().process_frame
	return true


## A partida que termina vai para o histórico uma vez só, e o histórico abre a
## revisão dela. O voltar do sistema fecha as camadas de cima para baixo.
func _test_match_history() -> void:
	print("histórico de partidas")
	Prefs.forget_history()
	Game.start_hotseat(Game.CHESS)
	var scene := preload("res://scenes/match.tscn").instantiate()
	add_child(scene)
	await get_tree().process_frame
	for step in [["f2", "f3"], ["e7", "e5"], ["g2", "g4"], ["d8", "h4"]]:
		_play(scene, step[0], step[1])
	scene._board.cancel_animation()
	scene._show_overlay("Pretas venceram", "Xeque-mate em 4 lances.", true)
	scene._show_overlay("Pretas venceram", "Xeque-mate em 4 lances.", true)
	var games := Prefs.history()
	_equals(games.size(), 1, "a partida entra uma vez só, mesmo com o painel reaberto")
	if not games.is_empty():
		_equals(games[0]["against"], "No mesmo aparelho", "com o modo")
		_equals((games[0]["moves"] as Array).size(), 4, "e os lances")
		_equals(games[0]["game"], "chess", "e o jogo")
	scene.queue_free()
	await get_tree().process_frame

	# Os outros jogos entram pelo mesmo `Game.record_result`, sem lances.
	for mood in [ResultHeader.Mood.WIN, ResultHeader.Mood.DRAW, ResultHeader.Mood.LOSS]:
		_equals(MatchLog.result_of(mood), MatchLog.MOODS[mood], "MatchLog.MOODS segue a ordem do ResultHeader.Mood")
	Game.mode = Game.Mode.SOLO
	Game.game_id = &"uno"
	Game.match_started_at = 12345
	var uno := Game.record_result(ResultHeader.Mood.WIN, [["2:00", "duração"]])
	Game.record_result(ResultHeader.Mood.WIN, [["2:00", "duração"]])
	_equals(Prefs.history().size(), 2, "o Uno entra uma vez só")
	_equals(uno.get("result"), MatchLog.WIN, "com o resultado")
	_check(str(uno.get("against", "")).begins_with("Contra o bot"), "e contra quem")
	_equals(HistoryPanel.headline(uno), "Uno · Vitória", "a linha diz o jogo e o resultado")
	Game.match_started_at = 0
	Game.start_hotseat(Game.CHESS)

	var settings := preload("res://scenes/settings.tscn").instantiate()
	add_child(settings)
	await get_tree().process_frame
	var button: Button = settings.get_node("%HistoryButton")
	_equals(button.get_meta(&"detail"), "2 partidas", "a tela Você conta as partidas de todos os jogos")
	button.pressed.emit()
	var panel: HistoryPanel = settings._history
	_check(panel != null, "o botão abre o histórico")
	var review_buttons := panel.find_children("*", "Button", true, false).filter(func(b): return b.text == "Revisar")
	_equals(review_buttons.size(), 1, "só a partida de xadrez tem Revisar")
	var lines := panel.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)
	_check(lines.has("Uno · Vitória"), "a partida de Uno aparece na lista")
	review_buttons[0].pressed.emit()
	_check(is_instance_valid(panel._review), "Revisar abre a revisão da partida")
	_equals(panel._review._moves.get_child_count(), 4, "com os lances dela")
	_equals(panel._review._side, -1, "partida no mesmo aparelho revisa os dois lados")
	settings.go_back()
	await get_tree().process_frame
	_check(not is_instance_valid(panel._review) and is_instance_valid(panel), "voltar fecha a revisão primeiro")
	settings.go_back()
	await get_tree().process_frame
	_check(not is_instance_valid(panel), "e depois o histórico")
	settings.queue_free()
	await get_tree().process_frame
	Prefs.forget_history()


## A análise que chega à revisão enche o baralho do treino. Entradas de
## mentira no lugar do motor: o que se testa é a ligação, não o Stockfish.
func _test_training_collect() -> void:
	print("treino — coleta pela revisão")
	Prefs.forget_training()
	Prefs.forget_history()
	var line := ["e2e4", "e7e5", "f1c4", "b8c6", "d1h5", "g8f6", "d2d3"]
	var rules := ChessRules.new()
	var state := rules.initial_state()
	var moves := []
	for uci in line:
		var move := rules.move_from_uci(state, uci)
		moves.append(move.to_dict())
		rules.apply_move(state, move)
	var entries := []
	for i in line.size():
		var bad := i >= 5
		entries.append({
			"san": line[i], "uci": line[i], "side": Board.Side.WHITE if i % 2 == 0 else Board.Side.BLACK,
			"fen": "", "best": "h5f7" if i == 6 else "g7g6", "best_san": "", "score": 60.0,
			"after": 10.0 if bad else 58.0, "mate": 1 if i == 6 else 0, "missed_mate": i == 6,
			"verdict": GameReview.Verdict.BLUNDER if i == 5 else GameReview.Verdict.GOOD,
		})

	var bot_game := {"at": 11, "moves": moves, "against": "Contra o bot (Avançado)", "side": Board.Side.BLACK}
	Prefs.record_game(bot_game)
	var panel := await _analysed_panel(bot_game, entries)
	var deck := Prefs.training()
	_equals(deck.size(), 1, "contra o bot só o erro do jogador entra")
	if not deck.is_empty():
		_equals(deck[0]["played"], "g8f6", "o das pretas, que eram dele")
	_check(Prefs.history()[0].get("analysed", false), "a partida fica marcada como analisada")
	panel._analysed(entries)
	_equals(Prefs.training().size(), 1, "revisar de novo não duplica")
	panel.close()

	var hotseat := {"at": 12, "moves": moves, "against": "No mesmo aparelho", "side": Board.Side.WHITE, "hotseat": true}
	Prefs.record_game(hotseat)
	panel = await _analysed_panel(hotseat, entries.slice(0, 6))
	_equals(Prefs.training().size(), 1, "análise cortada antes do mate perdido rende só o que achou")
	_check(not Prefs.history()[0].get("analysed", false), "e a partida não fica marcada")
	panel._analysed(entries)
	_equals(Prefs.training().size(), 2, "no mesmo aparelho os dois lados entram")
	panel.close()

	panel = await _analysed_panel({}, entries)
	_equals(Prefs.training().size(), 2, "revisão sem registro no histórico não mexe no treino")
	panel.close()
	await get_tree().process_frame
	Prefs.forget_training()
	Prefs.forget_history()


## A tela de treino: serve o que venceu, dá nota, mostra quando volta, e
## analisa as partidas que nunca foram revisadas. O desafio de mate é conferido
## pelo motor quando há; sem ele, só o lance apontado vale — Dxf7# nos dois.
func _test_training_panel() -> void:
	print("treino — tela")
	Prefs.forget_training()
	Prefs.forget_history()
	var settings := preload("res://scenes/settings.tscn").instantiate()
	add_child(settings)
	await get_tree().process_frame
	var button: Button = settings.get_node("%TrainingButton")
	_equals(button.get_meta(&"detail"), "Nada para hoje", "sem desafio vencido, o botão não conta nada")
	button.pressed.emit()
	var panel: TrainingPanel = settings._training
	_check(not panel._challenge.visible and panel._empty.visible, "baralho vazio mostra o aviso")
	_check(panel._empty.status.text.begins_with("Nenhum erro"), "que explica de onde vêm os desafios")
	_check(not panel._analyse.visible, "sem partida nova, sem botão de analisar")
	settings.go_back()
	await get_tree().process_frame

	var now := int(Time.get_unix_time_from_system())
	var mate := {
		"prefix": "e2e4 e7e5 f1c4 b8c6 d1h5 g8f6", "played": "d2d3", "best": "h5f7", "best_san": "Dxf7#",
		"score": 100.0, "mate": true, "box": 0, "due": 0, "at": now,
	}
	var later := mate.duplicate()
	later["played"] = "a2a3"
	later["due"] = now + 3 * Training.DAY
	var broken := mate.duplicate()
	broken["prefix"] = "e2e5"
	broken["due"] = -1
	Prefs.set_training([mate, later, broken])
	settings._refresh_games()
	_equals(button.get_meta(&"detail"), "2 desafios hoje", "o botão conta o que vence hoje")
	button.pressed.emit()
	panel = settings._training
	_equals(Prefs.training().size(), 2, "cartão que não se refaz sai do baralho")
	_check(panel._challenge.visible, "o desafio vencido está na tela")
	_check(panel._challenge._status.text.begins_with("Encontre o mate"), "e é o de mate (%s)" % panel._challenge._status.text)
	_check(panel._context.text.begins_with("Da partida de"), "com a partida de onde saiu")
	panel._challenge._on_tap(_square("h5"))
	panel._challenge._on_tap(_square("f7"))
	await _settle(panel._challenge, "_checker")
	_check(panel._challenge._solved, "Dxf7# resolve (%s)" % panel._challenge._status.text)
	_equals(panel._challenge._action.text, "Próximo", "e o botão leva ao próximo")
	panel._challenge._action.pressed.emit()
	var deck := Prefs.training()
	_equals(deck[0]["box"], 1, "de primeira, o cartão sobe")
	_check(int(deck[0]["due"]) > now, "e sai de hoje")
	_check(panel._empty.visible and panel._empty.status.text == "Nada para hoje.", "acabou o de hoje: nada mais")
	_equals(panel._empty.detail.text, "O próximo desafio volta amanhã.", "e diz quando volta")
	settings.go_back()
	await get_tree().process_frame
	_check(not is_instance_valid(panel), "voltar fecha o treino")
	_equals(button.get_meta(&"detail"), "Nada para hoje", "e o botão é recontado")

	mate["due"] = 0
	Prefs.set_training([mate])
	button.pressed.emit()
	panel = settings._training
	panel._challenge._action.pressed.emit()
	_equals(Prefs.training()[0]["box"], 0, "desistir volta ao começo")
	_check(int(Prefs.training()[0]["due"]) - now >= Training.DAY - 5, "e o desafio volta amanhã")
	settings.go_back()
	await get_tree().process_frame

	var rules := ChessRules.new()
	var state := rules.initial_state()
	var moves := []
	for uci in ["e2e4", "e7e5", "f1c4", "b8c6", "d1h5", "g8f6", "d2d3"]:
		var move := rules.move_from_uci(state, uci)
		moves.append(move.to_dict())
		rules.apply_move(state, move)
	Prefs.forget_training()
	Prefs.record_game({"at": now, "moves": moves, "against": "No mesmo aparelho", "side": Board.Side.WHITE, "hotseat": true})
	button.pressed.emit()
	panel = settings._training
	_check(panel._analyse.visible, "partida nunca revisada oferece a análise")
	_equals(panel._analyse.text, "Analisar 1 partida nova", "com a contagem")
	panel._analyse.pressed.emit()
	await _settle(panel, "_thread")
	if Prefs.history()[0].get("analysed", false):
		_check(Prefs.training().size() >= 2, "a análise enche o baralho (%d)" % Prefs.training().size())
		_check(panel._challenge.visible, "e o primeiro desafio já entra")
		_check(not panel._analyse.visible, "sem mais nada a analisar, o botão some")
	else:
		_check(panel._analyse.text.begins_with("Não foi possível"), "sem motor, o botão diz por quê")
	settings.go_back()
	await get_tree().process_frame

	button.pressed.emit()
	panel = settings._training
	if not Prefs.history()[0].get("analysed", false):
		panel._analyse.pressed.emit()
		settings.go_back()
		await get_tree().process_frame
		_check(not is_instance_valid(panel), "fechar no meio da análise não trava")
	else:
		settings.go_back()
		await get_tree().process_frame
	settings.queue_free()
	await get_tree().process_frame
	Prefs.forget_training()
	Prefs.forget_history()


func _analysed_panel(game: Dictionary, entries: Array) -> ReviewPanel:
	var panel := ReviewPanel.new()
	add_child(panel)
	# Sem registro até a thread terminar: com motor, a análise de verdade não
	# toca no treino, e quem conta é só a de mentira.
	panel.open(game.get("moves", []), Training.played(game))
	await _settle(panel, "_thread")
	panel._game = game
	panel._analysed(entries)
	return panel


## O nome que o relay conferiu na conta vale por cima do apelido que o aparelho
## do outro manda; quando o assento troca de dono, a confirmação vai embora.
func _test_verified_names() -> void:
	print("nome confirmado pela conta")
	Net.player_names = {}
	Net.verified_seats = {}
	Net._remember_name(1, "Apelido")
	_equals(Net.name_of(1), "Apelido", "sem conta, vale o apelido do aparelho")
	Net._on_relay_identity(1, "Ana")
	_equals(Net.name_of(1), "Ana", "a confirmação do relay troca pelo nome da conta")
	Net._remember_name(1, "Forjado")
	_equals(Net.name_of(1), "Ana", "e um apelido depois não passa por cima")
	Net._on_relay_peer_arrived(1)
	Net._remember_name(1, "Outra pessoa")
	_equals(Net.name_of(1), "Outra pessoa", "assento com dono novo volta a aceitar apelido")
	Net._on_relay_identity(1, "Ana", {"user": "anaanaanaana123", "avatar": "a.webp", "elo": 1350})
	_equals(Net.profile_of(1).get("elo"), 1350, "o perfil confirmado fica com o assento")
	Net._on_relay_peer_arrived(1)
	_equals(Net.profile_of(1), {}, "e sai com o dono do assento")
	Net.player_names = {}
	Net.verified_seats = {}


## Espera a thread `field` do painel terminar, quadro a quadro — é o `_process`
## dele que recolhe o resultado.
func _settle(panel: Object, field: String) -> void:
	for _i in 400:
		if panel.get(field) == null:
			return
		await get_tree().process_frame
		OS.delay_msec(20)
	_check(false, "a thread %s terminou" % field)


## "Tabuleiro do oponente" desligado: quem joga vê o próprio tabuleiro nas duas
## metades, e as peças do outro continuam as dele. Quem assiste não muda.
func _test_opponent_board() -> void:
	print("tabuleiro do oponente")
	Game.mode = Game.Mode.ONLINE
	Game.game_id = Game.CHESS
	Game.local_side = Board.Side.WHITE
	Net.local_side = Board.Side.WHITE
	Net.local_seat = 0
	Net.white_seat = 0
	Net.connected = true
	Net.player_names = {0: "Ana", 1: "Bia"}
	Net.looks = {0: {"board": "board_wood"}, 1: {"board": "board_neon", "finish": "finish_gems"}}
	var scene := preload("res://scenes/match.tscn").instantiate()
	add_child(scene)
	await get_tree().process_frame
	var wood := Cosmetics.board_skin({"board": "board_wood"})
	var neon := Cosmetics.board_skin({"board": "board_neon"})
	_equals(scene._board.skins, [wood, neon], "ligado: cada metade com a skin de quem joga")
	Prefs.set_opponent_board(false)
	scene._refresh()
	_equals(scene._board.skins, [wood, wood], "desligado: o meu tabuleiro nas duas metades")
	_equals(Cosmetics.finish_of(scene._board.looks[Board.Side.BLACK]), "finish_gems", "e as peças do outro continuam as dele")
	Net.looks = {0: {}, 1: {"board": "board_neon"}}
	scene._refresh()
	_equals(scene._board.skins, [Cosmetics.DEFAULT_BOARD, Cosmetics.DEFAULT_BOARD], "sem skin minha, o padrão nas duas")
	Net.looks = {0: {"board": "board_wood"}, 1: {"board": "board_neon"}}
	Net.is_spectator = true
	scene._refresh()
	_equals(scene._board.skins, [wood, neon], "quem assiste vê as duas metades")
	Net.is_spectator = false
	Prefs.set_opponent_board(true)
	scene.queue_free()
	await get_tree().process_frame
	Net.connected = false
	Net.player_names = {}
	Net.looks = {}
	Game.mode = Game.Mode.HOTSEAT


## Quem assiste: o tabuleiro não responde ao toque, os cartões têm o nome de
## quem joga, e a revanche dos jogadores é seguida com as cores trocadas — uma
## vez só, mesmo quando os dois mandam o aceite.
func _test_spectator() -> void:
	print("espectador")
	Game.mode = Game.Mode.ONLINE
	Game.game_id = Game.CHESS
	Net.is_spectator = true
	Net.connected = true
	Net.white_seat = 1
	Net.player_names = {0: "Ana", 1: "Bia"}
	Net.looks = {0: {"board": "board_wood", "finish": "finish_neon"}, 1: {"board": "board_neon", "finish": "finish_gems", "frame": "frame_neon", "name_color": "name_gold"}}
	var scene := preload("res://scenes/match.tscn").instantiate()
	add_child(scene)
	await get_tree().process_frame

	_equals(scene._board.flipped, false, "brancas embaixo")
	var wood := Cosmetics.board_skin({"board": "board_wood"})
	var neon := Cosmetics.board_skin({"board": "board_neon"})
	_equals(scene._board.skins, [neon, wood], "cada metade do tabuleiro tem a skin de quem joga com aquela cor")
	_equals(scene._board.skin_of(_square("e2")), neon, "a metade das brancas é a de quem joga de brancas")
	_equals(scene._board.skin_of(_square("e7")), wood, "e a das pretas, a do outro")
	_equals(scene._board.looks.map(Cosmetics.finish_of), ["finish_gems", "finish_neon"], "as peças de cada cor têm o acabamento de quem joga com ela")
	_equals(_node(scene, "%BottomTag")._coaster.frame, "neon", "a etiqueta de quem joga de brancas tem a moldura dele")
	_equals(_node(scene, "%TopTag")._coaster.frame, "", "e a do outro, sem moldura")
	_check(_node(scene, "%BottomTag")._cover == null, "sem capa no visual, a etiqueta fica como era")
	# Um visual novo, como o da rede (o `Cosmetics.clean` sempre faz outro).
	Net.looks[1] = Net.looks[1].merged({"banner": "banner_aurora"})
	scene._refresh_cards()
	_check(_node(scene, "%BottomTag")._cover != null, "com capa, ela aparece atrás da etiqueta")
	scene._on_square_tapped(_square("e2"))
	_check(
		scene._selection.is_empty() and scene._premove_pick == Board.NO_SQUARE,
		"o toque não seleciona nem planeja nada"
	)
	_equals(_node(scene, "%BottomTag").title, "Bia", "o cartão de baixo é de quem joga de brancas")
	_equals(_node(scene, "%TopTag").title, "Ana", "e o de cima, de quem joga de pretas")

	# Perfil confirmado pelo relay: Elo no subtítulo, foto na bolacha.
	var photo := ImageTexture.create_from_image(Image.create(8, 8, false, Image.FORMAT_RGB8))
	Account._remote["bia.webp"] = photo
	Net._on_relay_identity(0, "Ana", {"user": "anaanaanaana123", "avatar": "", "elo": 1350})
	Net._on_relay_identity(1, "Bia", {"user": "biabiabiabia123", "avatar": "bia.webp", "elo": 0})
	_equals(_node(scene, "%TopTag").subtitle, "Pretas · 1350", "Elo confirmado aparece ao lado do lado")
	_check(_node(scene, "%TopTag").photo == AvatarBust.texture(Net.look_of(0)), "conta sem foto mostra o busto do avatar")
	_equals(_node(scene, "%BottomTag").photo, photo, "conta com foto mostra a foto")
	_equals(_node(scene, "%BottomTag").subtitle, "Brancas", "e sem Elo, nada de número")
	Account._remote.erase("bia.webp")
	Net.verified_seats = {}

	var e4 := {"p": [_square("e2"), _square("e4")], "pr": 0, "n": 0}
	scene._on_remote_move(e4.merged({"seat": 0}))
	_equals(scene._state.ply, 0, "lance de brancas vindo de quem joga de pretas é recusado")
	scene._on_remote_move(e4.merged({"seat": 1}))
	_equals(scene._state.ply, 1, "e o de quem joga de brancas entra")

	scene._on_rematch_accepted()
	_equals(scene._state.ply, 1, "aceite de revanche com a partida em curso é ignorado")

	scene._flag(Board.Side.BLACK)
	_check(not _node(scene, "%RematchButton").visible, "sem botão de revanche para quem assiste")
	_check(not _node(scene, "%ReviewButton").visible, "nem de revisão")
	_check(
		_node(scene, "%ResultDetail").text.begins_with("Pretas"),
		"o resultado é contado pelas cores, e não por 'você'"
	)
	scene._on_rematch_accepted()
	_equals(Net.white_seat, 0, "a revanche dos jogadores troca as cores de quem assiste")
	_equals(scene._board.skins, [wood, neon], "e as metades do tabuleiro trocam junto")
	_equals(scene._board.looks.map(Cosmetics.finish_of), ["finish_neon", "finish_gems"], "e os acabamentos das peças também")
	_equals(scene._state.ply, 0, "e começa a partida nova")
	_equals(_node(scene, "%BottomTag").title, "Ana", "com os nomes no lado certo")
	scene._on_rematch_accepted()
	_equals(Net.white_seat, 0, "o segundo aceite de um pedido cruzado não troca de novo")
	scene._on_rematch_accepted(0)
	_equals(Net.white_seat, 0, "o aceite que diz a cor que já temos não troca nada")
	scene._on_remote_move(e4.merged({"seat": 0}))
	_equals(scene._state.ply, 1, "nem recomeça a partida")
	# O relógio de quem assiste atrasou e não viu a queda: com a cor no aceite ele
	# segue os jogadores mesmo assim, e quem sentar depois pela fila sabe a cor.
	scene._on_rematch_accepted(1)
	_equals(Net.white_seat, 1, "quem assiste segue a revanche sem ter visto o fim")
	_equals(scene._state.ply, 0, "e começa a partida nova")
	scene._on_rematch_accepted(0)

	# A revanche que ele não viu (caiu bem na hora): o histórico mais curto manda.
	scene._apply_sync([{"p": [12, 28], "pr": 0}, {"p": [52, 36], "pr": 0}])
	_equals(scene._state.ply, 2, "o histórico de quem joga é adotado")
	scene._apply_sync([])
	_equals(scene._state.ply, 0, "mesmo quando é mais curto que o de quem assiste")

	# O contador da barra, que é o que os jogadores veem.
	Net.watchers_changed.emit(2)
	var caption: Label = scene._match_status._watchers
	_check(caption.visible and caption.text == "2 assistindo", "a barra conta quem assiste")
	Net.watchers_changed.emit(0)
	_check(not caption.visible, "e some quando ninguém assiste")

	scene.queue_free()
	await get_tree().process_frame
	Net.is_spectator = false
	Net.white_seat = 0
	Net.player_names = {}
	Net.looks = {}
	Game.mode = Game.Mode.HOTSEAT


## Fila de quem joga a próxima, do lado da tela: quem perdeu vê a contagem e
## cede, vira espectador e a partida nova começa com as cores trocadas; depois,
## como espectador, pede a vez e senta. Os sinais do `Net` são disparados à mão,
## como o relay faria.
func _test_next_up() -> bool:
	print("fila de quem joga a próxima")
	Game.mode = Game.Mode.ONLINE
	Game.game_id = Game.CHESS
	Net.is_spectator = false
	Net.connected = true
	Net.local_seat = 1
	Net.local_side = Board.Side.BLACK
	Net.player_names = {0: "Ana", 1: "Bia"}
	var scene := preload("res://scenes/match.tscn").instantiate()
	add_child(scene)
	await get_tree().process_frame
	var queue_button: Button = _node(scene, "%QueueButton")
	var next_button: Button = _node(scene, "%NextUpButton")
	var next_label: Label = _node(scene, "%NextUpLabel")
	var rematch: Button = _node(scene, "%RematchButton")

	_check(not queue_button.visible, "jogador não vê o botão de entrar na fila")
	Net._on_relay_queue(PackedStringArray(["Caio", "Dani"]), -1)
	var caption: Label = scene._match_status._queue
	_check(caption.visible and caption.text == "Próximos: Caio, Dani", "a barra mostra a fila (%s)" % caption.text)

	# Pretas (nós) perdem no tempo: quem perdeu cede.
	scene._flag(Board.Side.BLACK)
	_check(not rematch.visible, "com fila e vencedor, revanche some")
	_check(next_button.visible and next_button.text == "Ceder agora (5)", "quem perdeu vê a contagem (%s)" % next_button.text)
	_equals(next_label.text, "Caio joga a próxima. Você vai assistir.", "e quem senta")

	# A fila esvazia (Caio e Dani saíram): a contagem para e a revanche volta.
	Net._on_relay_queue(PackedStringArray(), -1)
	_check(rematch.visible and not next_button.visible, "fila vazia devolve a revanche")
	_check(not scene._counting, "e para a contagem")
	Net._on_relay_queue(PackedStringArray(["Caio"]), -1)

	# O relay trocou: cedemos o assento 1.
	Net._on_relay_swapped(1, "Caio", "", 1)
	_check(Net.is_spectator, "quem cedeu virou espectador")
	_equals(Net.white_seat, 1, "a partida nova troca as cores (quem venceu de brancas joga de pretas)")
	_equals(scene._state.ply, 0, "e começa do zero")
	_check(not _node(scene, "%ResultLayer").visible, "sem o painel da anterior")
	_equals(scene._board.flipped, false, "brancas embaixo, como quem assiste")
	_check(scene._live != null, "com a avaliação ao vivo")
	_equals(_node(scene, "%BottomTag").title, "Caio", "o cartão de brancas é de quem sentou")
	_check(queue_button.visible and queue_button.text == "Quero jogar a próxima", "e o botão de pedir a vez aparece")

	# Como espectador: pede a vez e, na próxima troca, senta no assento 0.
	Net._on_relay_queue(PackedStringArray(["Bia"]), 0)
	_equals(queue_button.text, "Sair da fila (você é o 1º)", "o botão diz a posição")
	scene._flag(Board.Side.BLACK)
	_check(next_button.visible and next_label.text == "Você joga a próxima.", "no fim, quem assiste vê que é o próximo")
	Net._on_relay_swapped(0, "Bia", "chave", 2)
	_check(not Net.is_spectator and Net.local_seat == 0, "quem pediu sentou no assento 0")
	_equals(Game.local_side, Board.Side.WHITE, "e joga de brancas (o assento 0 jogava de pretas)")
	_equals(scene._seat_of(Board.Side.WHITE), 0, "a conta das cores bate com o assento")
	_check(scene._live == null, "a avaliação ao vivo sai de quem joga")
	_check(not queue_button.visible, "e o botão de pedir a vez também")
	_equals(scene._match_status.watchers, 2, "quem sentou passa a ver o contador")

	# Vencedor com fila: não cede e não pede revanche.
	Net._on_relay_queue(PackedStringArray(["Ana"]), -1)
	scene._flag(Board.Side.BLACK)
	_check(not rematch.visible and not next_button.visible, "quem venceu nem cede nem pede revanche")
	_equals(next_label.text, "Ana joga a próxima contra você.", "e sabe quem vem")

	# Empate com fila: os dois podem dar o lugar.
	scene._winner = -1
	scene._refresh_next_up()
	_check(next_button.visible and next_button.text == "Dar lugar para Ana", "no empate, dar lugar (%s)" % next_button.text)
	_check(rematch.visible, "ao lado da revanche")

	scene.queue_free()
	await get_tree().process_frame
	Prefs.forget_rejoin()
	Net.is_spectator = false
	Net.local_seat = 0
	Net.local_side = Board.Side.WHITE
	Net.white_seat = 0
	Net.watcher_count = 0
	Net.queue_names = PackedStringArray()
	Net.queue_position = -1
	Net.player_names = {}
	Net.verified_seats = {}
	Game.mode = Game.Mode.HOTSEAT
	return true


## Avaliação ao vivo de quem assiste xadrez: só o último lance é julgado, e um
## histórico que muda no meio da busca descarta o resultado. Sem Stockfish, o
## teste confere só que nada aparece e nada trava.
func _test_live_review() -> bool:
	print("avaliação ao vivo")
	_check(not _has_live(Game.Mode.HOTSEAT, false, Game.CHESS), "no mesmo aparelho não há avaliação")
	_check(not _has_live(Game.Mode.SOLO, false, Game.CHESS), "nem contra o bot")
	_check(not _has_live(Game.Mode.ONLINE, false, Game.CHESS), "nem para quem joga online")
	_check(not _has_live(Game.Mode.ONLINE, true, Game.CHECKERS), "nem para quem assiste damas")

	Game.mode = Game.Mode.ONLINE
	Game.game_id = Game.CHESS
	Net.is_spectator = true
	Net.connected = true
	Net.white_seat = 0
	var scene := preload("res://scenes/match.tscn").instantiate()
	add_child(scene)
	await get_tree().process_frame
	var live: LiveReview = scene._live
	_check(live != null, "quem assiste xadrez tem a avaliação")
	var board: BoardView = scene._board
	_check(live.bar.get_parent() == _node(scene, "%TopLastMoveSlot").get_parent(), "a barra está na coluna da partida")
	_equals(live.bar.get_index(), _node(scene, "%TopLastMoveSlot").get_index() - 1, "logo acima da linha do último lance")
	_check(not live.bar.visible, "e escondida antes do primeiro lance")

	# Dois lances seguidos: o primeiro ainda está na busca quando o segundo chega.
	var fools := [["f2", "f3"], ["e7", "e5"], ["g2", "g4"], ["d8", "h4"]]
	for i in 2:
		_remote(scene, fools[i], i)
	await _settle_live(live)
	if live._no_engine:
		_check(live.entry.is_empty(), "sem motor, nenhum veredito")
		_check(not live.bar.visible and board.badge_square == Board.NO_SQUARE, "nem barra, nem selo")
	else:
		_equals(live.entry.get("uci"), "e7e5", "o veredito é o do último lance")
		_remote(scene, fools[2], 2)
		_check(live.entry.is_empty(), "o lance novo apaga o veredito do anterior")
		_equals(board.badge_square, Board.NO_SQUARE, "e o selo dele some na hora")
		_check(live.bar.visible, "a barra fica com a nota anterior até a nova chegar")
		await _settle_live(live)
		_check(live.entry.get("verdict", -1) >= GameReview.Verdict.MISTAKE, "2.g4 é erro (%s)" % live.entry)
		_equals(board.badge_square, _square("g4"), "o selo vai na casa de destino")
		_check(board.badge_text.begins_with("?"), "com o símbolo do erro (%s)" % board.badge_text)
		_equals(board.badge_color, AppTheme.DANGER, "na cor do erro")
		_remote(scene, fools[3], 3)
		await _settle_live(live)
		_equals(live.entry.get("verdict"), GameReview.Verdict.BEST, "o mate é o melhor lance")
		_equals(GameReview.white_curve([live.entry])[1], 0.0, "e a posição é das pretas")
		_equals(board.badge_text, "!", "o selo do mate é o do melhor lance")
		_equals(live.bar.white, 0.0, "e a barra dá a partida às pretas")

		# Quem entra no meio recebe o histórico inteiro de uma vez.
		var history := []
		for i in 3:
			history.append({"p": [_square(fools[i][0]), _square(fools[i][1])], "pr": 0})
		scene._apply_sync(history)
		await _settle_live(live)
		_equals(live.entry.get("uci"), "g2g4", "entrando no meio, sai o veredito do último lance")

	scene._apply_sync([])
	await _settle_live(live)
	_check(live.entry.is_empty(), "revanche: nada da partida anterior fica")
	_check(not live.bar.visible and board.badge_square == Board.NO_SQUARE, "nem barra, nem selo")

	scene.queue_free()
	await get_tree().process_frame
	Net.is_spectator = false
	Game.mode = Game.Mode.HOTSEAT
	Game.game_id = Game.CHESS
	return true


func _has_live(mode: int, spectator: bool, game: StringName) -> bool:
	Game.mode = mode
	Game.game_id = game
	Net.is_spectator = spectator
	var scene := preload("res://scenes/match.tscn").instantiate()
	add_child(scene)
	var live: bool = scene._live != null
	scene.free()
	Net.is_spectator = false
	Game.mode = Game.Mode.HOTSEAT
	Game.game_id = Game.CHESS
	return live


func _remote(scene: Node, step: Array, index: int) -> void:
	var seat := 0 if index % 2 == 0 else 1
	scene._on_remote_move({"p": [_square(step[0]), _square(step[1])], "pr": 0, "n": index, "seat": seat})


## Espera a busca em andamento e as que ela encadear.
func _settle_live(live: LiveReview) -> void:
	for _i in 300:
		if live._thread == null and (live._no_engine or live._history.is_empty() or live._history == live._judged):
			return
		await get_tree().process_frame
		OS.delay_msec(20)


## Pré-movimento: o lance escolhido enquanto o oponente pensa, que sai sozinho no
## instante em que a vez chega. O que importa aqui é que ele seja um *plano* e
## não um lance adiantado — o tabuleiro não pode mexer antes da hora, e o plano
## tem de ser revalidado contra a posição que o oponente deixou, não contra a que
## havia quando foi montado.
func _test_premove() -> void:
	print("lance planejado")
	Game.mode = Game.Mode.ONLINE
	Game.local_side = Board.Side.WHITE
	Net.local_side = Board.Side.WHITE
	Net.connected = true
	Game.game_id = Game.CHESS
	var scene := preload("res://scenes/match.tscn").instantiate()
	add_child(scene)
	_past_coin(scene)
	await get_tree().process_frame

	_check(not scene._premove_allowed(), "na própria vez não há o que planejar")
	_play(scene, "e2", "e4")
	_check(scene._premove_allowed(), "na vez do oponente sim")

	scene._on_square_tapped(_square("d7"))
	_equals(scene._premove_pick, Board.NO_SQUARE, "peça do oponente não é nossa para planejar")
	scene._on_square_tapped(_square("d2"))
	_equals(scene._premove_pick, _square("d2"), "peça nossa é erguida")
	_check(scene._board.targets.has(_square("d4")), "com os destinos que ela teria na nossa vez")
	# E **sem** o *en passant* do nosso próprio avanço duplo.
	#
	# O plano é montado numa cópia do estado com a vez trocada, e o `ep` que está
	# escrito ali veio do lance anterior — que é nosso, porque agora é a vez do
	# outro. Com o campo intacto, o peão de d2 ganhava um lance *en passant* para
	# e3 que come o **nosso** peão de e4.
	#
	# A diagonal e3 continua oferecida, e com razão: é a captura antecipada, para
	# o caso de uma peça do oponente pousar lá. O que não pode é ela ser o *en
	# passant* fantasma.
	var planned: Array = scene._premove_moves(_square("d2"))
	_check(
		planned.all(func(move: Move) -> bool: return not move.tags.has("en_passant")),
		"e sem o en passant fantasma do nosso próprio avanço duplo"
	)
	_check(scene._board.capture_targets.has(_square("e3")), "a diagonal vazia vira captura antecipada")

	scene._on_square_tapped(_square("d4"))
	_equals(scene._premove_pick, Board.NO_SQUARE, "escolhido o destino, a peça baixa")
	_equals(scene._premove.size(), 2, "e o plano fica armado")
	_equals(scene._state.ply, 1, "sem mexer no tabuleiro, que ainda é do oponente")
	_check(scene._board.premove.has(_square("d2")), "a casa de origem fica marcada")
	_check(scene._board.premove.has(_square("d4")), "e a de destino")

	# Um toque fora de peça nossa apaga o último elo — com um elo só, é o gesto de
	# sempre: cancelar o plano.
	scene._on_square_tapped(_square("h5"))
	_check(scene._premove.is_empty(), "tocar em outro lugar cancela o plano")
	scene._on_square_tapped(_square("d2"))
	scene._on_square_tapped(_square("d4"))
	# A peça continua desenhada em d2, e é lá que o dedo volta para desistir.
	scene._on_square_tapped(_square("d2"))
	_check(scene._premove.is_empty(), "tocar de novo na peça desfaz o plano")

	# Tocar fora das casas desfaz tudo, inclusive a peça erguida. O evento passa
	# pelo gesto de verdade: o topo do controle é moldura, não casa.
	scene._on_square_tapped(_square("d2"))
	scene._on_square_tapped(_square("d4"))
	scene._on_square_tapped(_square("d4"))
	_equals(scene._premove_pick, _square("d4"), "o destino é erguido para o elo seguinte")
	var outside := InputEventMouseButton.new()
	outside.button_index = MOUSE_BUTTON_LEFT
	outside.pressed = true
	outside.position = Vector2(scene._board.size.x * 0.5, 1.0)
	_equals(scene._board.square_at(outside.position), Board.NO_SQUARE, "o toque é mesmo fora das casas")
	scene._board._gui_input(outside)
	_check(
		scene._premove.is_empty() and scene._premove_pick == Board.NO_SQUARE,
		"tocar fora do tabuleiro desfaz o plano e baixa a peça"
	)
	_check(scene._board.premove.is_empty(), "e a marcação some")
	scene._on_square_tapped(_square("d2"))
	scene._on_square_tapped(_square("d4"))

	# Chega o lance do oponente e a vez volta.
	#
	# `seat` vai junto porque é o que a rede entrega: o servidor carimba o
	# remetente, e a tela recusa um lance que não venha de quem tem a vez. Um
	# lance de teste sem assento é indistinguível de um adulterado — que é
	# exatamente o que a conferência existe para pegar.
	scene._on_remote_move({"p": [_square("e7"), _square("e5")], "pr": 0, "n": 1, "seat": 1})
	await get_tree().create_timer(scene._board.remaining_animation() + 0.2).timeout
	_equals(scene._state.ply, 3, "o plano sai assim que a vez chega")
	_equals(
		Board.square_name(scene._state.history[2]["p"][1]), "d4", "e é o lance que foi planejado"
	)
	_check(scene._premove.is_empty(), "o plano se consome ao sair")

	await _test_premove_chain(scene)

	Game.mode = Game.Mode.HOTSEAT
	_check(not scene._premove_allowed(), "no mesmo aparelho não se planeja: não há espera")
	Game.mode = Game.Mode.ONLINE

	# Plano que o lance do oponente inviabiliza — aqui ele come a própria peça
	# planejada. O aviso existe para o jogador não concluir que o toque dele se
	# perdeu no caminho.
	var state: MatchState = scene._state
	state.squares = Board.empty_squares()
	_put(state, "g1", Board.Side.WHITE, Board.Kind.KING)
	_put(state, "f3", Board.Side.WHITE, Board.Kind.KNIGHT)
	_put(state, "a2", Board.Side.WHITE, Board.Kind.PAWN)
	_put(state, "e8", Board.Side.BLACK, Board.Kind.KING)
	_put(state, "g4", Board.Side.BLACK, Board.Kind.BISHOP)
	state.side_to_move = Board.Side.BLACK
	state.meta = {"castle": 0, "ep": Board.NO_SQUARE, "halfmove": 0}
	state.history.clear()
	state.ply = 0
	scene._clear_premove()
	scene._recompute()

	scene._on_square_tapped(_square("f3"))
	scene._on_square_tapped(_square("e5"))
	_equals(scene._premove.size(), 2, "plano armado para o cavalo")

	scene._on_remote_move({"p": [_square("g4"), _square("f3")], "pr": 0, "n": 0, "seat": 1})
	await get_tree().create_timer(scene._board.remaining_animation() + 0.2).timeout
	_equals(scene._state.ply, 1, "o cavalo foi capturado, então o plano não sai")
	_check(scene._premove.is_empty(), "e é descartado")
	_check(
		scene._banner._message.contains("planejado"),
		"com aviso, para o toque não parecer perdido (obtido: '%s')" % scene._banner._message
	)

	scene.queue_free()
	await get_tree().process_frame

	# Nas damas a captura é obrigatória: o lance do oponente decide qual pedra
	# *tem* de mover, então quase todo plano nasceria ilegal.
	Game.game_id = Game.CHECKERS
	var checkers := preload("res://scenes/match.tscn").instantiate()
	add_child(checkers)
	await get_tree().process_frame
	checkers._state.side_to_move = Board.Side.BLACK
	checkers._recompute()
	_check(not checkers._premove_allowed(), "damas não tem lance planejado")
	checkers.queue_free()
	await get_tree().process_frame

	Net.connected = false
	Game.mode = Game.Mode.HOTSEAT
	Game.game_id = Game.CHESS


## Capturas que só existem **depois** do lance do oponente: recaptura numa casa
## que hoje tem peça nossa, peão para a diagonal vazia, peça cravada. A lista
## legal de agora recusava as três; o plano é para a posição que vem.
func _test_premove_captures() -> void:
	print("capturas planejadas")
	Game.mode = Game.Mode.ONLINE
	Game.game_id = Game.CHESS
	Game.local_side = Board.Side.WHITE
	Net.local_side = Board.Side.WHITE
	Net.local_seat = 0
	Net.connected = true
	# Com relógio, para conferir que a espera da animação não sai do nosso tempo.
	var time_control := Game.time_control
	Game.time_control = 3
	var scene := preload("res://scenes/match.tscn").instantiate()
	add_child(scene)
	_past_coin(scene)
	await get_tree().process_frame
	var W := Board.Side.WHITE
	var B := Board.Side.BLACK
	var K := Board.Kind

	# Recaptura: o peão de c4 planeja d5, onde hoje está o nosso cavalo.
	var recapture := [
		["g1", W, K.KING], ["d5", W, K.KNIGHT], ["c4", W, K.PAWN],
		["e8", B, K.KING], ["e6", B, K.PAWN], ["a7", B, K.PAWN],
	]
	_premove_position(scene, recapture)
	scene._on_square_tapped(_square("c4"))
	_check(scene._board.capture_targets.has(_square("d5")), "a casa do nosso cavalo é destino de recaptura")
	scene._on_square_tapped(_square("d5"))
	_equals(scene._premove, PackedInt32Array([_square("c4"), _square("d5")]), "e o toque nela arma o lance, sem erguer o cavalo")
	var clock_before: float = scene._clock[W]
	scene._on_remote_move({"p": [_square("e6"), _square("d5")], "pr": 0, "n": 0, "seat": 1})
	await get_tree().create_timer(scene._board.remaining_animation() + 0.2).timeout
	_equals(scene._state.ply, 2, "o oponente come em d5 e a recaptura sai")
	_equals(scene._state.squares[_square("d5")], Board.piece(W, K.PAWN), "com o peão em d5")
	_check(
		absf(float(scene._clock[W]) - clock_before) < 0.05,
		"sem gastar relógio na espera (antes %.2f, depois %.2f)" % [clock_before, scene._clock[W]]
	)

	# A mesma recaptura, mas o oponente joga outra coisa: o plano cai, com aviso.
	_premove_position(scene, recapture)
	scene._on_square_tapped(_square("c4"))
	scene._on_square_tapped(_square("d5"))
	scene._on_remote_move({"p": [_square("a7"), _square("a6")], "pr": 0, "n": 0, "seat": 1})
	await get_tree().create_timer(scene._board.remaining_animation() + 0.2).timeout
	_equals(scene._state.ply, 1, "sem captura em d5 a recaptura não sai")
	_check(scene._premove.is_empty(), "e o plano é descartado")

	# Peão para a diagonal vazia: a peça do oponente ainda vai chegar lá.
	_premove_position(scene, [
		["g1", W, K.KING], ["e4", W, K.PAWN], ["e8", B, K.KING], ["f6", B, K.KNIGHT],
	])
	scene._on_square_tapped(_square("e4"))
	_check(scene._board.capture_targets.has(_square("d5")), "o peão oferece a diagonal vazia")
	scene._on_square_tapped(_square("d5"))
	scene._on_remote_move({"p": [_square("f6"), _square("d5")], "pr": 0, "n": 0, "seat": 1})
	await get_tree().create_timer(scene._board.remaining_animation() + 0.2).timeout
	_equals(scene._state.ply, 2, "o cavalo chega em d5 e o peão captura")
	_equals(scene._state.squares[_square("d5")], Board.piece(W, K.PAWN), "com o peão no lugar do cavalo")

	# Peça cravada: o lance do oponente pode desfazer a cravada.
	_premove_position(scene, [
		["e1", W, K.KING], ["d2", W, K.KNIGHT],
		["a8", B, K.KING], ["b4", B, K.BISHOP], ["f3", B, K.PAWN],
	])
	scene._on_square_tapped(_square("d2"))
	scene._on_square_tapped(_square("f3"))
	_equals(scene._premove.size(), 2, "o cavalo cravado planeja a captura")
	# Casa fora do desenho da peça continua recusada.
	scene._clear_premove()
	scene._on_square_tapped(_square("d2"))
	scene._on_square_tapped(_square("d3"))
	_check(scene._premove.is_empty(), "cavalo não planeja casa vizinha")

	# Roque pelo toque na torre, como na vez de verdade.
	_premove_position(scene, [
		["e1", W, K.KING], ["h1", W, K.ROOK], ["e8", B, K.KING], ["a7", B, K.PAWN],
	], ChessRules.CASTLE_WK)
	scene._on_square_tapped(_square("e1"))
	scene._on_square_tapped(_square("h1"))
	_equals(scene._premove, PackedInt32Array([_square("e1"), _square("g1")]), "tocar na torre planeja o roque")

	# Link que cai na espera da animação não leva a corrente embora.
	_premove_position(scene, recapture)
	scene._on_square_tapped(_square("c4"))
	scene._on_square_tapped(_square("d5"))
	scene._on_remote_move({"p": [_square("e6"), _square("d5")], "pr": 0, "n": 0, "seat": 1})
	Net.connected = false
	await get_tree().create_timer(scene._board.remaining_animation() + 0.2).timeout
	_equals(scene._premove.size(), 2, "o plano espera o link voltar")
	Net.connected = true
	scene._on_link_restored()
	await get_tree().process_frame
	_equals(scene._state.ply, 2, "e sai quando ele volta")

	# Peça erguida para planejar, e o oponente captura justo nela. A marca ficava
	# na casa, agora com o bispo dele: o tabuleiro acendia os destinos da peça
	# inimiga até o jogador erguer outra peça dele na vez seguinte do oponente.
	_premove_position(scene, [
		["g1", W, K.KING], ["f3", W, K.KNIGHT], ["a2", W, K.PAWN],
		["e8", B, K.KING], ["g4", B, K.BISHOP],
	])
	scene._on_square_tapped(_square("f3"))
	_equals(scene._premove_pick, _square("f3"), "o cavalo é erguido para o plano")
	scene._on_remote_move({"p": [_square("g4"), _square("f3")], "pr": 0, "n": 0, "seat": 1})
	_equals(scene._premove_pick, Board.NO_SQUARE, "o lance do oponente baixa a peça erguida")
	_check(
		scene._board.targets.is_empty() and scene._board.capture_targets.is_empty(),
		"e nenhum destino da peça inimiga fica aceso"
	)
	scene._on_square_tapped(_square("f3"))
	_check(scene._selection.is_empty(), "o bispo inimigo não se seleciona")
	scene._on_square_tapped(_square("g1"))
	_equals(scene._selection, PackedInt32Array([_square("g1")]), "e o rei se seleciona normalmente")
	scene._board.cancel_animation()

	scene.queue_free()
	await get_tree().process_frame
	Game.time_control = time_control
	Net.connected = false
	Game.mode = Game.Mode.HOTSEAT


func _premove_position(scene: Node, pieces: Array, castle := 0) -> void:
	var state: MatchState = scene._state
	state.squares = Board.empty_squares()
	for entry in pieces:
		_put(state, entry[0], entry[1], entry[2])
	state.side_to_move = Board.Side.BLACK
	state.meta = {"castle": castle, "ep": Board.NO_SQUARE, "halfmove": 0}
	state.history.clear()
	state.ply = 0
	scene._clear_premove()
	scene._board.cancel_animation()
	scene._recompute()


## A corrente: mais de um lance planejado, saindo um por vez.
##
## O que ela tem de diferente de um plano só, e é o que este teste persegue: o
## segundo elo é escolhido numa posição **hipotética**, onde o primeiro já
## aconteceu. A peça é pega onde ela vai estar, e não onde ela está — se isso
## estiver errado, o jogador toca na casa de destino do elo anterior e o tabuleiro
## não responde.
##
## Chega com a partida em 1.e4 e5 2.d4, vez das pretas.
func _test_premove_chain(scene: Node) -> void:
	print("corrente de lances planejados")
	_check(scene._premove_allowed(), "ainda é a vez do oponente")

	scene._on_square_tapped(_square("g1"))
	scene._on_square_tapped(_square("f3"))
	_equals(scene._premove.size(), 2, "primeiro elo armado")

	# A peça está em g1 de verdade e em f3 na hipótese. É f3 que o dedo procura.
	scene._on_square_tapped(_square("f3"))
	_equals(scene._premove_pick, _square("f3"), "a peça é pega onde ela **vai** estar")
	_check(
		scene._board.targets.has(_square("g5")),
		"com os destinos da posição em que o elo anterior já aconteceu"
	)
	scene._on_square_tapped(_square("g5"))
	_equals(scene._premove.size(), 4, "a corrente tem dois elos")

	# Um toque fora apaga **um** elo, e não a corrente: quatro decisões perdidas
	# por um toque errado seria caro demais.
	scene._on_square_tapped(_square("h5"))
	_equals(scene._premove.size(), 2, "o toque fora apaga só o último elo")
	scene._on_square_tapped(_square("f3"))
	scene._on_square_tapped(_square("g5"))
	_equals(scene._premove.size(), 4, "e o elo volta com dois toques")

	# O cavalo está desenhado em g1: tocar nele desfaz o plano dele inteiro, porque
	# o segundo elo pressupunha o primeiro.
	scene._on_square_tapped(_square("g1"))
	_check(scene._premove.is_empty(), "tocar de novo na peça desfaz a corrente dela")
	for square in ["g1", "f3", "f3", "g5"]:
		scene._on_square_tapped(_square(square))
	scene._on_outside_tapped()
	_check(scene._premove.is_empty(), "tocar fora desfaz a corrente inteira")
	for square in ["g1", "f3", "f3", "g5"]:
		scene._on_square_tapped(_square(square))
	_equals(scene._premove.size(), 4, "e a corrente volta")
	# Com outra peça no terceiro elo, tocar nela corta só dali para a frente.
	scene._on_square_tapped(_square("b1"))
	scene._on_square_tapped(_square("c3"))
	_equals(scene._premove.size(), 6, "terceiro elo, com o outro cavalo")
	scene._on_square_tapped(_square("b1"))
	_equals(scene._premove.size(), 4, "tocar nele desfaz só o elo dele")

	# Sai um por vez: o primeiro agora, o segundo na vez seguinte.
	#
	# O `n` é o índice do lance no histórico, e ele **tem** de ser o tamanho atual:
	# a tela descarta um `n` que já está no histórico (é o reenvio de uma
	# reconexão) e pede sincronia para um que pule lance. Aqui isso importa porque
	# cada elo que sai empurra o histórico dois de uma vez — o do oponente e o
	# nosso.
	scene._on_remote_move({"p": [_square("b8"), _square("c6")], "pr": 0, "n": 3, "seat": 1})
	await get_tree().create_timer(scene._board.remaining_animation() + 0.2).timeout
	_equals(scene._state.history.size(), 5, "o oponente jogou e o primeiro elo saiu atrás")
	_equals(Board.square_name(scene._state.history[4]["p"][1]), "f3", "e o elo foi o planejado")
	_equals(scene._premove.size(), 2, "com o segundo ainda esperando a vez dele")

	scene._on_remote_move({"p": [_square("d7"), _square("d6")], "pr": 0, "n": 5, "seat": 1})
	await get_tree().create_timer(scene._board.remaining_animation() + 0.2).timeout
	_equals(Board.square_name(scene._state.history[6]["p"][1]), "g5", "o segundo elo saiu depois")
	_check(scene._premove.is_empty(), "e a corrente acabou")


## O teto de elos. Ele é recusado em voz alta: sem o aviso, o toque na quinta peça
## não faz nada e a tela fica muda, que é o que o app evita em todo lugar.
func _test_premove_limit() -> void:
	print("teto da corrente")
	Game.mode = Game.Mode.ONLINE
	Game.local_side = Board.Side.WHITE
	Net.local_side = Board.Side.WHITE
	Net.connected = true
	Game.game_id = Game.CHESS
	var scene := preload("res://scenes/match.tscn").instantiate()
	add_child(scene)
	_past_coin(scene)
	await get_tree().process_frame

	# Uma torre num tabuleiro quase vazio: ela anda para frente e para trás, então
	# a corrente cresce sem que a posição hipotética fique impossível.
	var state: MatchState = scene._state
	state.squares = Board.empty_squares()
	_put(state, "a1", Board.Side.WHITE, Board.Kind.KING)
	_put(state, "h1", Board.Side.WHITE, Board.Kind.ROOK)
	_put(state, "a8", Board.Side.BLACK, Board.Kind.KING)
	state.side_to_move = Board.Side.BLACK
	state.meta = {"castle": 0, "ep": Board.NO_SQUARE, "halfmove": 0}
	state.history.clear()
	state.ply = 0
	scene._clear_premove()
	scene._recompute()

	var path := ["h1", "h4", "h1", "h4", "h1"]
	for index in range(path.size() - 1):
		scene._on_square_tapped(_square(path[index]))
		scene._on_square_tapped(_square(path[index + 1]))
	_equals(scene._premove.size() / 2, scene.PREMOVE_MAX_LINKS, "a corrente para no teto")

	# Na hipótese, depois dos quatro elos a torre está de volta em h1 — é lá que o
	# dedo a acha, e é lá que o teto tem de recusar em voz alta.
	scene._on_square_tapped(_square("h1"))
	_equals(scene._premove.size() / 2, scene.PREMOVE_MAX_LINKS, "e o elo a mais não entra")
	_equals(scene._premove_pick, Board.NO_SQUARE, "sem deixar a peça erguida")
	_check(
		scene._banner._message.contains("sequência"),
		"com aviso, para a tela não ficar muda (obtido: '%s')" % scene._banner._message
	)

	scene.queue_free()
	await get_tree().process_frame
	Net.connected = false
	Game.mode = Game.Mode.HOTSEAT


## O bot dentro da partida. A busca em si é testada no `test_runner`; o que se
## verifica aqui é o encaixe, que é onde mora o risco: quem tem a vez, quem pode
## tocar no tabuleiro, e se o lance dele chega ao estado.
##
## O nível fácil de propósito — é o mais rápido, e o teste é sobre a partida
## andar, não sobre o lance ser bom.
func _test_bot() -> void:
	print("bot na partida")
	# O cartão mostra o nome salvo do jogador, que é estado do aparelho: sem
	# limpar, a asserção do título falharia em qualquer máquina onde alguém já
	# escolheu um nome. O nome original volta no fim da seção.
	var saved_name := Prefs.player_name() if Prefs.has_name() else ""
	Prefs.set_player_name("")
	Game.chess_level = 0
	Game.bot_side = Board.Side.BLACK
	Game.start_solo(Game.CHESS)
	var scene := preload("res://scenes/match.tscn").instantiate()
	add_child(scene)
	await get_tree().process_frame

	_equals(Game.local_side, Board.Side.WHITE, "quem joga sou eu, do lado escolhido")
	_equals(scene._board.flipped, false, "e o tabuleiro fica do meu lado")
	_check(scene._is_local_turn(), "a vez começa comigo")
	_check(not scene._bot_pending, "e o bot não pensa fora da vez dele")
	# `DEFAULT_NAME` e não um literal: sem nome escolhido, o cartão mostra o nome
	# padrão, e ele mora no `Prefs`. Um "Você" escrito aqui à mão foi exatamente o
	# que sobreviveu à troca do padrão e deixou esta suíte vermelha sem que nada
	# estivesse quebrado.
	_equals(
		_node(scene, "%BottomTag").title, Prefs.DEFAULT_NAME,
		"cartão de baixo é o meu"
	)
	_check(_node(scene, "%TopTag").title.begins_with("Bot"), "o de cima é o do bot")

	# Meu lance passa a vez, e a busca começa junto — sem esperar a animação
	# terminar, que é tempo de graça.
	_play(scene, "e2", "e4")
	_check(scene._bot_pending, "meu lance põe o bot a pensar")
	_check(not scene._is_local_turn(), "e o tabuleiro deixa de aceitar toques")
	scene._selection = PackedInt32Array()
	scene._on_square_tapped(_square("d2"))
	_check(scene._selection.is_empty(), "nem para planejar: contra o bot não há espera")

	# O lance sai sozinho, dentro do piso de espera mais uma folga.
	var deadline := Time.get_ticks_msec() + 8000
	while scene._bot_pending and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_equals(scene._state.ply, 2, "o bot responde sozinho")
	_check(scene._is_local_turn(), "e devolve a vez")
	_equals(
		Board.side_of(scene._state.squares[scene._state.history[1]["p"][1]]),
		Board.Side.BLACK,
		"quem se moveu foi uma peça do bot"
	)

	# Revanche troca as cores, como em rede: começar sempre de brancas contra o
	# bot é jogar sempre a mesma metade do jogo.
	scene._show_overlay("Fim", "", true)
	scene._request_rematch()
	_equals(Game.bot_side, Board.Side.WHITE, "revanche passa as brancas para o bot")
	_equals(Game.local_side, Board.Side.BLACK, "e as pretas para mim")
	_equals(scene._board.flipped, true, "com o tabuleiro virado junto")
	_check(scene._bot_pending, "e o bot abre a partida")

	scene.queue_free()
	await get_tree().process_frame

	Prefs.set_player_name(saved_name)
	Game.bot_side = Board.Side.BLACK
	Game.mode = Game.Mode.HOTSEAT
	Game.local_side = Board.Side.WHITE


## Treino: sem relógio, sem modo mesa, e desfazer volta o lance (sem bot) ou até
## a minha vez (com bot), inclusive depois do mate.
func _test_training_undo() -> void:
	print("treino com desfazer")
	Game.training_bot = false
	Game.time_control = _time_control_with_increment()
	Game.start_training(Game.CHESS)
	var scene := preload("res://scenes/match.tscn").instantiate()
	add_child(scene)
	await get_tree().process_frame
	_check(Game.training and Game.mode == Game.Mode.HOTSEAT, "treino sem bot é o mesmo aparelho")
	_check(not Game.has_clock(), "sem relógio, mesmo com ritmo escolhido")
	_check(not scene._table_mode, "e sem virar as peças de cima")
	_check(scene._undo_button != null and scene._undo_button.disabled, "botão de desfazer, apagado no começo")
	_equals(scene._end_options(), [], "nem desistir nem empatar")

	for step in [["f2", "f3"], ["e7", "e5"], ["g2", "g4"], ["d8", "h4"]]:
		_play(scene, step[0], step[1])
	_check(scene._outcome != Ruleset.Outcome.ONGOING, "mate do louco acaba a partida")
	await get_tree().create_timer(scene._board.remaining_animation() + 0.1).timeout
	_check(_node(scene, "%ResultLayer").visible, "o mate abre o cartão de fim")
	_check(not _node(scene, "%RematchButton").visible, "sem revanche no treino")
	_check(scene._recorded_game.is_empty(), "e sem ir para o histórico")
	scene._peek(true)
	_check(not _node(scene, "%ResultLayer/Center").visible, "ver tabuleiro recolhe o cartão")
	_equals(_node(scene, "%ResultLayer").mouse_filter, Control.MOUSE_FILTER_IGNORE, "e deixa tocar a mesa")
	_check(scene._peek_back.visible, "com o botão de ver o resultado")
	scene._peek(false)
	_check(_node(scene, "%ResultLayer/Center").visible, "ver resultado traz o cartão de volta")
	scene._undo()
	_check(not _node(scene, "%ResultLayer").visible, "desfazer o mate fecha o cartão")
	_check(not scene._peek_back.visible, "e o botão de ver o resultado")
	_equals(scene._state.history.size(), 3, "desfazer volta um lance")
	_equals(scene._outcome, Ruleset.Outcome.ONGOING, "e reabre a partida")
	_equals(scene._notation.size(), 3, "a notação acompanha")
	_equals(scene._state.side_to_move, Board.Side.BLACK, "e a vez volta para quem jogou")

	var live: LiveReview = scene._live
	_check(live != null, "treino tem a avaliação de cada lance")
	await _settle_live(live)
	if live._no_engine:
		_check(live.entry.is_empty(), "sem motor, nenhum veredito")
	else:
		_equals(live.entry.get("uci"), "g2g4", "o veredito é o do lance que ficou")
		_check(range(3).all(func(i: int) -> bool: return live.verdicts.has(i)), "todo lance ganha veredito, não só o último")
		_check(live.entry.get("verdict", -1) >= GameReview.Verdict.MISTAKE, "2.g4 é erro")
		_equals(scene._board.badge_square, _square("g4"), "com o selo na casa dele")
		_equals(scene._moves_strip.verdicts.get(2), live.verdicts[2], "e o símbolo na faixa de lances")
		scene._undo()
		_check(live.entry.is_empty(), "desfazer apaga o veredito")
		_equals(scene._board.badge_square, Board.NO_SQUARE, "e o selo some na hora")
		await _settle_live(live)
		_equals(live.entry.get("uci"), "e7e5", "e a nota volta para o lance anterior")
	scene.queue_free()
	await get_tree().process_frame

	Game.training_bot = true
	Game.bot_side = Board.Side.BLACK
	Game.chess_level = 0
	Game.start_training(Game.CHESS)
	scene = preload("res://scenes/match.tscn").instantiate()
	add_child(scene)
	await get_tree().process_frame
	_play(scene, "e2", "e4")
	var deadline := Time.get_ticks_msec() + 8000
	while scene._bot_pending and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_equals(scene._state.ply, 2, "o bot responde")
	scene._undo()
	_equals(scene._state.ply, 0, "contra o bot, desfazer volta até a minha vez")
	_check(not scene._bot_pending, "e o bot não pensa")
	_play(scene, "d2", "d4")
	_check(scene._bot_pending, "meu lance põe o bot a pensar")
	scene._undo()
	_equals(scene._state.ply, 0, "desfazer com o bot pensando cancela a busca")
	_check(not scene._bot_pending, "sem lance dele chegando depois")
	scene.queue_free()
	await get_tree().process_frame

	Game.reset_to_menu()
	Game.time_control = 0
	Game.local_side = Board.Side.WHITE


## Guia de aberturas: o bot segue a linha, sair dela avisa o lance do livro, e
## a defesa põe o bot do lado da abertura.
func _test_opening_book() -> void:
	print("treino de abertura")
	var panel := OpeningsPanel.new()
	add_child(panel)
	_equals(panel.find_children("*", "Button", true, false).size(), 1 + 2 * Openings.LINES.size(), "fechar e dois botões por abertura")
	panel.free()

	var italian: Dictionary = Openings.LINES[0]
	Game.training_bot = true
	Game.chess_level = 0
	Game.bot_side = Board.Side.BLACK
	Game.start_training(Game.CHESS)
	Game.training_line = Openings.moves_of(italian)
	var scene := preload("res://scenes/match.tscn").instantiate()
	add_child(scene)
	await get_tree().process_frame
	for step in [["e2", "e4"], ["g1", "f3"], ["f1", "c4"]]:
		_play(scene, step[0], step[1])
		var deadline := Time.get_ticks_msec() + 5000
		while scene._bot_pending and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
	_equals((scene._ruleset as ChessRules).uci_line(scene._state.history), "e2e4 e7e5 g1f3 b8c6 f1c4 f8c5", "o bot responde pelo livro")
	_check(scene._match_status.note.ends_with("Italiana"), "e a barra diz a abertura (%s)" % scene._match_status.note)
	_play(scene, "d2", "d4")
	_equals(scene._banner._message, "Fora do livro: a linha joga c3", "sair da linha mostra o lance dela")
	scene.queue_free()
	await get_tree().process_frame

	Game.bot_side = Board.Side.WHITE
	Game.start_training(Game.CHESS)
	Game.training_line = Openings.moves_of(italian)
	scene = preload("res://scenes/match.tscn").instantiate()
	add_child(scene)
	await get_tree().process_frame
	var wait := Time.get_ticks_msec() + 5000
	while scene._bot_pending and Time.get_ticks_msec() < wait:
		await get_tree().process_frame
	_equals((scene._ruleset as ChessRules).uci_line(scene._state.history), "e2e4", "na defesa o bot abre com a linha")
	_check(scene._board.flipped, "e eu vejo do lado das pretas")
	scene.queue_free()
	await get_tree().process_frame

	Game.reset_to_menu()
	Game.bot_side = Board.Side.BLACK
	Game.local_side = Board.Side.WHITE


## O botão da tela Você procura na hora e responde ali mesmo; versão nova abre a
## mesma tela obrigatória do menu e fica guardada para ele.
func _test_manual_update() -> void:
	print("procurar atualização")
	var saved_pending := Prefs.pending_update()
	var settings := preload("res://scenes/settings.tscn").instantiate()
	add_child(settings)
	await get_tree().process_frame
	settings._show_update(null)
	_check(settings.get_node("%UpdateResult").text.begins_with("Não deu para consultar"), "sem resposta, diz que não deu")
	settings._show_update([_github_release("v0.1")])
	_check(settings.get_node("%UpdateResult").text.begins_with("Você já está na versão mais recente"), "release velha: já está atualizado")
	settings._show_update([_github_release("v99.0")])
	_check(settings.get_children().any(func(child: Node) -> bool: return child is UpdateGate), "versão nova: a tela obrigatória abre por cima")
	_equals(Prefs.pending_update().get("version"), "99.0", "e fica guardada para o menu")
	settings.queue_free()
	await get_tree().process_frame
	Prefs.set_pending_update(saved_pending)


## A GPL do Stockfish pede o aviso e o caminho para o código-fonte em quem
## distribui o binário. Uma linha nos Ajustes cumpre isso — e apagá-la numa
## limpeza de tela não quebraria nada que outro teste veja.
func _test_server_search() -> void:
	print("busca no servidor (ServerSearch)")
	_equals(ServerSearch.parse_url("https://api.cascapp.com.br/search"),
		{"tls": true, "host": "api.cascapp.com.br", "port": 443, "path": "/search"}, "https sem porta")
	_equals(ServerSearch.parse_url("https://homeserver.tailb8b7e1.ts.net:8443/cascapp/search"),
		{"tls": true, "host": "homeserver.tailb8b7e1.ts.net", "port": 8443, "path": "/cascapp/search"}, "endereço com porta e caminho")
	_equals(ServerSearch.parse_url("http://127.0.0.1/search"), {"tls": false, "host": "127.0.0.1", "port": 80, "path": "/search"}, "http sem porta")
	_equals(ServerSearch.parse_url("https://exemplo.dev"), {"tls": true, "host": "exemplo.dev", "port": 443, "path": "/"}, "sem caminho")
	# Sem conta (a suíte não entra), nem tenta o servidor.
	var search := ServerSearch.new()
	_check(not search._server_ready(), "sem conta, o servidor não é tentado")
	search.quit()


func _test_stockfish_license() -> void:
	print("licença do Stockfish")
	var settings := preload("res://scenes/settings.tscn").instantiate()
	var link: LinkButton = settings.get_node_or_null("%StockfishLicense")
	_check(link != null, "os Ajustes têm o aviso")
	if link != null:
		_check(link.text.contains("GPLv3"), "o aviso nomeia a licença")
		_check(link.uri.ends_with("/tree/sf_15.1"), "e leva ao código-fonte da versão que vai no APK")
	settings.free()


## Toda tela sabe receber o botão de voltar do sistema.
##
## `Nav` desliga o `quit_on_go_back` e entrega o gesto ao `go_back()` da cena
## aberta. Quem não declarar o método volta à tela inicial em vez de fechar o app
## — a falha barata, de propósito —, mas volta **errado**: uma partida largada sem
## passar pelo `_leave()` dela, ou um painel que devia fechar primeiro e não
## fecha. É uma tela que funciona mal em silêncio, e silêncio é o que este teste
## existe para quebrar.
##
## Varre o diretório em vez de conferir uma lista escrita aqui: uma lista é uma
## segunda coisa a lembrar de atualizar quando uma tela nova nascer, e esquecer
## dela é exatamente o esquecimento que o teste deveria pegar.
## Botão dentro de lista que rola deixa o arrasto passar (`Nav`): com o `STOP`
## padrão, arrastar começando em cima de um item não rolava a lista. Que o
## `PASS` rola e não aperta sem querer foi conferido com janela; sem janela o
## Godot não entrega toque, então aqui fica a parte que é nossa: quem recebe.
func _test_scroll_drag() -> void:
	print("arrasto em lista")
	var scroll := ScrollContainer.new()
	var column := VBoxContainer.new()
	var inside := Button.new()
	var quiet := Button.new()
	quiet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(inside)
	column.add_child(quiet)
	scroll.add_child(column)
	var outside := Button.new()
	add_child(outside)
	add_child(scroll)
	_equals(inside.mouse_filter, Control.MOUSE_FILTER_PASS, "botão dentro da lista deixa o arrasto passar")
	_equals(quiet.mouse_filter, Control.MOUSE_FILTER_IGNORE, "botão que já ignorava o toque fica como estava")
	_equals(outside.mouse_filter, Control.MOUSE_FILTER_STOP, "botão fora de lista fica com o toque")
	var card := PanelContainer.new()
	column.add_child(card)
	_equals(card.mouse_filter, Control.MOUSE_FILTER_PASS, "cartão dentro da lista também deixa o arrasto passar")
	_equals(scroll.get_v_scroll_bar().mouse_filter, Control.MOUSE_FILTER_STOP, "e a barra de rolagem fica com o próprio arrasto")
	var late := Button.new()
	column.add_child(late)
	_equals(late.mouse_filter, Control.MOUSE_FILTER_PASS, "e vale para item que entra depois")
	_equals(scroll.scroll_deadzone, Nav.SCROLL_DEADZONE, "e a lista dá folga para o toque tremido não virar arrasto")
	scroll.queue_free()
	outside.queue_free()
	var screen: Node = load("res://scenes/settings.tscn").instantiate()
	add_child(screen)
	await get_tree().process_frame
	_equals(screen.get_node("%HistoryButton").mouse_filter, Control.MOUSE_FILTER_PASS, "e nas telas de verdade (Você)")
	screen.queue_free()
	await get_tree().process_frame


func _test_back_navigation() -> void:
	print("botão de voltar do sistema")
	var files := DirAccess.get_files_at("res://scenes")
	var screens := 0
	for file in files:
		if not file.ends_with(".tscn"):
			continue
		screens += 1
		var path := "res://scenes/%s" % file
		# `instantiate()` sem `add_child`: `_ready` não roda, então nenhuma tela
		# abre câmera, link de rede ou viewport 3D só para responder se tem um
		# método. O que se pergunta é do script, não do estado.
		var screen := (load(path) as PackedScene).instantiate()
		_check(screen.has_method(&"go_back"), "%s declara go_back()" % file)
		screen.free()
	_check(screens >= 9, "as nove telas do app foram varridas (achadas: %d)" % screens)

	# A linha que faz o resto valer alguma coisa. Com ela ligada o `SceneTree`
	# fecha o app junto com a notificação, e nenhum `go_back()` chega a ser
	# chamado — as nove telas acima estariam certas e inúteis.
	_check(not get_tree().quit_on_go_back, "o gesto deixou de fechar o app sozinho")

	# E o gesto chega mesmo à tela aberta. Uma dublê no lugar da cena atual, porque
	# o caminho de quem **não** declara o método troca de cena — e a cena que ele
	# descartaria é esta suíte.
	var previous := get_tree().current_scene
	var stub := _BackStub.new()
	# Na **raiz**, e não aqui dentro: `set_current_scene` recusa em silêncio um nó
	# que não seja filho de `root`. Pendurada nesta suíte, a dublê não virava cena
	# atual, `Nav` caía no caminho de quem não tem `go_back()` — e trocava a cena,
	# levando junto o teste que estava rodando.
	get_tree().root.add_child(stub)
	get_tree().current_scene = stub
	Nav.go_back()
	_check(stub.went_back, "Nav entrega o gesto ao go_back() da tela aberta")
	get_tree().current_scene = previous
	stub.queue_free()


## A barra da partida, na cena de verdade.
##
## Ela é a moldura que as cinco telas passam a dividir, e o que se verifica aqui é
## o que uma troca de cena quebra sem dar erro: que a barra entrou na árvore, que
## `bind()` a ligou à partida em curso, e sobretudo que **sair continua
## perguntando** — ligar a saída no toque em vez da confirmação compila, roda, e
## só aparece quando alguém perde uma partida por encostar no canto da tela.
func _test_match_bar() -> void:
	print("barra de partida")

	Game.mode = Game.Mode.HOTSEAT
	Game.start_hotseat(Game.CHECKERS)
	var scene := preload("res://scenes/match.tscn").instantiate()
	add_child(scene)
	await get_tree().process_frame

	var bar: MatchBar = scene.get_node("%Bar")
	_check(bar.is_visible_in_tree(), "a barra está na tela da partida")
	_equals(bar.title, Game.game_title(), "com o nome do jogo em curso")
	_check(bar.status == _find_status(scene), "e a faixa de contexto mora dentro dela")

	# O gesto de voltar do Android é o mesmo botão, e por isso faz a mesma
	# pergunta. Se um dia ele voltar a chamar `_exit()` direto, a partida acaba com
	# um deslize de dedo na borda da tela — e isso não dá erro nenhum.
	scene.go_back()
	await get_tree().process_frame
	_check(bar.leave._layer != null, "o gesto de voltar abre a pergunta em vez de sair")
	_check(is_instance_valid(scene), "e a partida continua de pé")
	bar.leave._dismiss()

	# O `?` abre as regras desta mesa, e o gesto de voltar fecha a gaveta antes de
	# chegar à partida: voltar é sair do que está na frente.
	var drawer := bar.open_rules()
	await get_tree().process_frame
	_check(drawer._list.get_child_count() > 0, "o ? abre as regras desta mesa")
	Nav.go_back()
	await get_tree().process_frame
	_check(not is_instance_valid(drawer), "o gesto de voltar fecha a gaveta")
	_check(bar.leave._layer == null, "e não chega a perguntar se quer sair")

	# A saída é provada numa barra solta, e não nesta: a da cena está ligada ao
	# `_exit()` da partida, e confirmar aqui trocaria a cena debaixo do teste.
	var loose := MatchBar.create("Xadrez")
	add_child(loose)
	# Lista, e não contador: o lambda do GDScript captura a variável local **por
	# valor**, e um `int` incrementado lá dentro some ao voltar. O array é
	# referência, então o que acontece dentro é visto aqui fora.
	var heard: Array[int] = []
	loose.leave_confirmed.connect(func() -> void: heard.append(1))
	loose.leave.pressed.emit()
	_equals(heard.size(), 0, "tocar em sair não sai da partida")
	loose.leave.confirmed.emit()
	_equals(heard.size(), 1, "quem sai é a confirmação")
	loose.queue_free()

	scene.queue_free()
	await get_tree().process_frame


## O visual da loja de quem joga aparece em todos os jogos, e não só no xadrez:
## online, a etiqueta (ou o cartão, ou a cartela) do outro tem o visual dele.
func _test_looks_in_games() -> void:
	print("visual do perfil em todos os jogos")
	var theirs := {"frame": "frame_neon", "name_color": "name_gold", "title": "title_pool"}
	var readers := {
		Game.LUDO: func(scene: Node) -> Dictionary: return scene._tags[1].look,
		Game.UNO: func(scene: Node) -> Dictionary: return scene._tags[1].look,
		Game.POOL: func(scene: Node) -> Dictionary: return scene._seats[1].look,
		Game.BATTLESHIP: func(scene: Node) -> Dictionary: return scene.get_node("%TopTag").look,
		Game.BOWLING: func(scene: Node) -> Dictionary: return scene._card.looks[1],
		Game.MONOPOLY: func(scene: Node) -> Dictionary: return scene._cards[1].look,
	}
	for id: StringName in readers:
		Game.start_hotseat(id)
		Game.mode = Game.Mode.ONLINE
		Game.local_seat = 0
		Net.is_spectator = false
		Net.connected = true
		Net.local_seat = 0
		Net.looks = {0: {"frame": "frame_gold", "deck": "deck_gold"}, 1: theirs}
		var scene: Node = load("res://scenes/%s_match.tscn" % id).instantiate()
		add_child(scene)
		await get_tree().process_frame
		if scene.has_method("_refresh"):
			scene.call("_refresh")
		_equals(readers[id].call(scene), theirs, "%s mostra o visual do outro jogador" % id)
		if id == Game.UNO:
			# O verso da mão do outro é o baralho dele (aqui, nenhum), nunca o meu.
			_equals(scene._table.seat_decks[1], UnoCardArt.STANDARD, "uno: a mão do outro sem baralho sai no padrão")
		scene.queue_free()
		await get_tree().process_frame
	Net.looks = {}
	Net.connected = false
	Game.mode = Game.Mode.HOTSEAT


## O balão da conversa: só em rede, em toda tela de partida, e a gaveta manda,
## lista e respeita a espera. A rede é simulada pela entrada do protocolo
## (`Net._handle_message`), que é por onde a mensagem de verdade chega.
func _test_chat() -> bool:
	print("conversa da partida")
	Game.mode = Game.Mode.HOTSEAT
	var loose := MatchBar.create("Xadrez")
	add_child(loose)
	_check(loose.chat == null, "no mesmo aparelho a barra não tem conversa")
	loose.queue_free()

	# Cada tela monta a barra do seu jeito (no `.tscn` ou por código). O risco é uma
	# delas não chamar o `bind()`, e aí o balão simplesmente não aparece.
	for case in [
		["res://scenes/match.tscn", Game.CHESS],
		["res://scenes/match.tscn", Game.CHECKERS],
		["res://scenes/battleship_match.tscn", Game.BATTLESHIP],
		["res://scenes/ludo_match.tscn", Game.LUDO],
		["res://scenes/uno_match.tscn", Game.UNO],
		["res://scenes/monopoly_match.tscn", Game.MONOPOLY],
		["res://scenes/pool_match.tscn", Game.POOL],
		["res://scenes/bowling_match.tscn", Game.BOWLING],
	]:
		Game.start_hotseat(case[1])
		Game.mode = Game.Mode.ONLINE
		Net.is_spectator = false
		Net.connected = true
		Net.local_seat = 0
		var scene: Node = load(case[0]).instantiate()
		add_child(scene)
		await get_tree().process_frame
		var found := _chat_buttons(scene)
		_check(
			found.size() == 1 and found[0].is_visible_in_tree(),
			"%s em rede tem o balão da conversa (%d)" % [case[1], found.size()]
		)
		# O aviso da partida é o da barra: um `Banner` solto na tela voltaria a
		# cobrir a mesa. A sinuca não tem barra: a conversa fala no alto do pano,
		# longe do meio, onde a partida fala.
		_check(
			found.size() == 1 and found[0].notice != null
			and scene.get("_talk" if case[1] == Game.POOL else "_banner") == found[0].notice,
			"%s: a conversa avisa no lugar dela" % case[1]
		)
		# A reação sobe da etiqueta de quem a mandou: a tela tem de saber onde fica
		# cada assento, e os dois lugares não podem ser o mesmo.
		var mine: Rect2 = scene.call("chat_spot", 0)
		var theirs: Rect2 = scene.call("chat_spot", 1)
		_check(
			mine.has_area() and theirs.has_area() and mine != theirs,
			"%s sabe onde fica cada assento (%s, %s)" % [case[1], mine, theirs]
		)
		scene.queue_free()
		await get_tree().process_frame

	Game.start_hotseat(Game.CHESS)
	Game.mode = Game.Mode.ONLINE
	Net.connected = true
	Net.local_seat = 0
	Net.player_names = {0: "Ana", 1: "Bia"}
	Net.chat = ChatLog.new()
	var scene := preload("res://scenes/match.tscn").instantiate()
	add_child(scene)
	await get_tree().process_frame
	var bar: MatchBar = scene.get_node("%Bar")
	var button := bar.chat

	Net._handle_message({"t": "chat", "q": 1}, 1)
	_equals(button.unread, 1, "mensagem com a conversa fechada conta como não lida")
	_equals(bar.notice._message, "Bia: " + ChatLog.PHRASES[1], "e aparece no aviso com o nome")
	var notice := bar.notice.get_global_rect()
	var frame := bar.get_global_rect()
	_check(
		notice.position.y >= frame.position.y - 1.0 and notice.end.y <= frame.end.y + 1.0,
		"o aviso fica dentro da barra, e não sobre a mesa (%s em %s)" % [notice, frame]
	)
	_check(
		notice.position.x >= bar.leave.get_global_rect().end.x
		and notice.end.x <= button.get_global_rect().position.x,
		"entre o botão de sair e o balão, sem cobrir nenhum dos dois"
	)
	_check(notice.size.x > 100.0, "e com largura para ler (%d)" % notice.size.x)

	# Aviso permanente da partida, chat por cima: quando o chat some, o aviso da
	# partida volta. E um aviso comum da partida encerra o permanente.
	bar.notice.show_message("Conexão instável.", Banner.Kind.ALERT, true)
	Net._handle_message({"t": "chat", "s": "caiu aí?"}, 1)
	_equals(bar.notice._message, "Bia: caiu aí?", "o chat passa por cima do aviso permanente")
	bar.notice._fade_out()
	_equals(bar.notice._message, "Conexão instável.", "o chat passa e o aviso permanente volta")
	bar.notice.show_message("Reconectado.")
	bar.notice._fade_out()
	_equals(bar.notice._sticky, "", "um aviso comum da partida encerra o permanente")

	# A reação de Bia sobe da etiqueta de cima (Bia joga de pretas, e embaixo é
	# quem joga aqui), e não passa pelo aviso.
	var before := bar.notice._message
	Net._handle_message({"t": "chat", "e": 4}, 1)
	var pop := _emote_pop(scene, ChatLog.EMOTES[4])
	_check(pop != null, "a reação de quem joga do outro lado aparece na mesa")
	if pop != null:
		_check(
			_node(scene, "%TopTag").get_global_rect().grow(8.0).has_point(pop.get_global_rect().get_center()),
			"em cima da etiqueta dele (%s)" % pop.get_global_rect()
		)
	_equals(bar.notice._message, before, "e não vai para o aviso")
	_equals(button.unread, 3, "mas conta como não lida, e fica no histórico")

	var panel := button.open()
	await get_tree().process_frame
	_equals(button.unread, 0, "abrir a conversa zera as não lidas")
	_equals(panel.body._rows.get_child_count(), 3, "a gaveta mostra o que já foi dito")
	_equals(panel.body._senders.size(), ChatLog.EMOTES.size() + ChatLog.PHRASES.size() + 1, "reações, frases e enviar")
	panel.body._senders[0].pressed.emit()
	_check(panel.is_queued_for_deletion(), "mandar fecha a gaveta")
	_equals(Net.chat.entries.size(), 4, "e a reação entra no histórico")
	var own := _emote_pop(scene, ChatLog.EMOTES[0])
	_check(
		own != null and _node(scene, "%BottomTag").get_global_rect().grow(8.0).has_point(own.get_global_rect().get_center()),
		"a própria reação sobe da etiqueta de baixo"
	)
	_equals(button.unread, 0, "e não conta como não lida")
	await get_tree().process_frame

	panel = button.open()
	await get_tree().process_frame
	_check(
		panel.body._senders.all(func(sender: BaseButton) -> bool: return sender.disabled),
		"na espera os botões de mandar ficam desligados"
	)
	panel.body._input.text = "oi"
	panel.body._send_text()
	_check(not panel.is_queued_for_deletion(), "na espera a gaveta fica aberta")
	_equals(panel.body._input.text, "oi", "e o texto digitado não se perde")
	Net._handle_message({"t": "chat", "s": "[url=x]clique[/url]"}, 1)
	_equals(panel.body._rows.get_child_count(), 5, "o que chega com a gaveta aberta entra na lista")
	var newest: Label = panel.body._rows.get_child(0).get_child(1)
	_equals(newest.text, "[url=x]clique[/url]", "a mais nova em cima, e o texto sai como texto")
	_equals(button.unread, 0, "com a gaveta aberta nada fica por ler")
	panel.dismiss()
	await get_tree().process_frame

	# Quem assiste fala como plateia: o envelope leva o apelido, e a reação dele
	# sai num balão na barra, porque a plateia não tem etiqueta na mesa.
	Net.is_spectator = true
	Net.player_name = "Caio"
	Net.chat._last_sent = -ChatLog.COOLDOWN_MS
	panel = button.open()
	await get_tree().process_frame
	_check(panel.body._input != null and not panel.body._senders.is_empty(), "quem assiste também manda")
	_equals(panel.body._rows.get_child_count(), 5, "e lê tudo")
	panel.body._senders[1].pressed.emit()
	var cheer: Dictionary = Net.chat.entries.back()
	_equals(cheer["seat"], ChatLog.AUDIENCE, "a mensagem de quem assiste sai da plateia")
	_equals(ChatPanel.speaker(cheer), "Você", "e para ele é dele")
	var mine_cheer := _emote_pop(scene, "Você " + ChatLog.EMOTES[1])
	_check(mine_cheer != null, "a reação da plateia sai num balão")
	if mine_cheer != null:
		_check(
			bar.get_global_rect().grow(1.0).encloses(mine_cheer.get_global_rect()),
			"dentro da barra, fora da mesa (%s em %s)" % [mine_cheer.get_global_rect(), bar.get_global_rect()]
		)
		_check(
			mine_cheer.get_global_rect().end.x <= button.get_global_rect().position.x,
			"sem cobrir o balão da conversa"
		)
	await get_tree().process_frame
	Net.is_spectator = false
	Net._handle_message({"t": "chat", "e": 2, "n": "Caio"}, ChatLog.AUDIENCE)
	_check(_emote_pop(scene, "Caio " + ChatLog.EMOTES[2]) != null, "quem joga vê o balão com o nome de quem torceu")
	Net._handle_message({"t": "chat", "q": 4, "n": "Caio"}, ChatLog.AUDIENCE)
	_equals(bar.notice._message, "Caio (plateia): " + ChatLog.PHRASES[4], "quem joga vê quem da plateia falou")
	Net._handle_message({"t": "bye"}, ChatLog.AUDIENCE)
	_check(Net.connected, "e da plateia nada além da conversa vale: um bye não encerra a partida")

	Net.is_spectator = false
	scene.queue_free()
	await get_tree().process_frame

	# Na tela larga a conversa mora na coluna da partida, numa aba ao lado dos
	# lances, e o balão da barra some.
	Net.chat = ChatLog.new()
	var stage := SubViewport.new()
	stage.size = Vector2i(1280, 800)
	add_child(stage)
	var wide := preload("res://scenes/match.tscn").instantiate()
	stage.add_child(wide)
	await get_tree().process_frame
	await get_tree().process_frame
	var wide_bar: MatchBar = wide.get_node("%Bar")
	var aside: MatchAside = wide._aside
	_check(aside != null and aside.chat != null, "tela larga pela rede: a conversa vai para a coluna")
	_check(not wide_bar.chat.visible, "e o balão da barra some")
	_equals(aside._tabs.segment_count(), 2, "com as abas Lances e Chat")
	_check(not aside.chat_shown(), "e os lances à vista")
	Net._handle_message({"t": "chat", "s": "oi"}, 1)
	_equals(aside.unread(), 1, "o que chega com os lances à vista conta na aba")
	_equals(aside._tabs._buttons[1].text, "Chat · 1", "e a aba diz quanto")
	_equals(wide_bar.chat.unread, 0, "e não no balão escondido")
	var enter := InputEventKey.new()
	enter.keycode = KEY_ENTER
	enter.pressed = true
	wide._unhandled_key_input(enter)
	_check(aside.chat_shown(), "Enter abre a aba da conversa")
	_equals(aside.unread(), 0, "e zera a conta")
	_check(aside.chat._input.has_focus(), "com o cursor no campo")
	var said_before := wide_bar.notice._message
	Net._handle_message({"t": "chat", "s": "de novo"}, 1)
	_equals(aside.unread(), 0, "com a conversa à vista nada fica por ler")
	var rows := aside.chat._rows
	_equals((rows.get_child(rows.get_child_count() - 1).get_child(1) as Label).text, "de novo", "na coluna a mais nova vai embaixo")
	_equals(wide_bar.notice._message, said_before, "e não vai para o aviso")
	Net.chat._last_sent = -ChatLog.COOLDOWN_MS
	aside.chat._input.text = "bora"
	aside.chat._send_text()
	_equals(aside.chat._input.text, "", "mandar limpa o campo")
	_check(aside.chat._input.has_focus(), "e o cursor fica nele, para a próxima")
	stage.size = Vector2i(432, 768)
	await get_tree().process_frame
	_equals(wide._aside, null, "estreitando, a coluna sai")
	_check(wide_bar.chat.visible and not wide_bar.chat.docked.is_valid(), "e o balão da barra volta")
	stage.queue_free()
	await get_tree().process_frame

	Net.connected = false
	Net.player_names = {}
	Net.chat = ChatLog.new()
	Game.mode = Game.Mode.HOTSEAT
	return true


## A reação que subiu na mesa, se houver: um `Label` solto na raiz da cena.
## A moeda da primeira partida em rede trava o lance planejado enquanto gira
## (`_premove_allowed`). Os testes do plano começam com ela já fora da tela.
func _past_coin(scene: Node) -> void:
	if is_instance_valid(scene._coin_toss):
		scene._coin_toss.free()


func _emote_pop(scene: Node, emote: String) -> Label:
	for child in scene.get_children():
		if child is Label and (child as Label).text == emote:
			return child
	return null


func _chat_buttons(node: Node) -> Array[ChatButton]:
	var found: Array[ChatButton] = []
	if node is ChatButton:
		found.append(node)
	for child in node.get_children():
		found.append_array(_chat_buttons(child))
	return found


## A faixa de contexto dentro de uma partida de verdade.
##
## As cinco telas montam a faixa por código, cada uma num contêiner diferente, e
## é aí que mora o risco: um `add_child` no lugar errado não dá erro nenhum — a
## faixa simplesmente não aparece, ou aparece com largura zero num canto. Por isso
## o teste procura o nó **na árvore da cena**, e não no script que o criou.
func _test_match_status() -> void:
	print("faixa de contexto")

	_equals(MatchStatus.clock_text(0), "0:00", "partida recém-começada")
	_equals(MatchStatus.clock_text(9), "0:09", "os segundos vêm com zero à esquerda")
	_equals(MatchStatus.clock_text(754), "12:34", "minutos e segundos")
	# A hora só aparece quando existe: "0:12:34" gasta um campo para dizer zero.
	_equals(MatchStatus.clock_text(3599), "59:59", "o último segundo antes da hora")
	_equals(MatchStatus.clock_text(3600), "1:00:00", "e aí a hora entra")
	_equals(MatchStatus.clock_text(7384), "2:03:04", "com os dois campos preenchidos")

	Game.mode = Game.Mode.HOTSEAT
	Game.start_hotseat(Game.CHESS)
	var scene := preload("res://scenes/match.tscn").instantiate()
	add_child(scene)
	await get_tree().process_frame

	var strip := _find_status(scene)
	_check(strip != null, "a faixa entrou na árvore da partida")
	if strip == null:
		scene.queue_free()
		return

	_check(strip.is_visible_in_tree(), "e está visível")
	_equals(strip.rounds, 0, "partida nova não teve rodada nenhuma")
	_play(scene, "e2", "e4")
	_equals(strip.rounds, 0, "um lance das brancas não fecha a volta")
	_play(scene, "e7", "e5")
	_equals(strip.rounds, 1, "a resposta das pretas fecha a primeira")

	# No mesmo aparelho não há sala, e um "Sala " vazio na tela seria pior que a
	# ausência: ele promete um código que não existe.
	_equals(strip.code, "", "sem rede não há código a mostrar")
	_check(not strip._code.visible, "e o botão do código sai da faixa")

	strip.code = "ABC123"
	_check(strip._code.visible, "com sala, o botão aparece")
	_equals(strip._code.text, "Sala ABC123", "escrito com o código")

	# O relógio conta do começo gravado, e não de quando o nó nasceu — é o mesmo
	# número em quem abriu a sala e em quem acabou de reconectar nela.
	strip.started_at = int(Time.get_unix_time_from_system()) - 125
	_equals(strip.elapsed(), 125, "o relógio conta desde o começo da partida")
	strip.started_at = 0
	_equals(strip.elapsed(), 0, "e fora de partida não conta desde 1970")

	scene.queue_free()
	await get_tree().process_frame


## As boas-vindas da primeira abertura.
##
## Três coisas, e a terceira é a que um teste pega e um olho não: **ela não
## volta**. Quem abre, lê e decide ficar com o nome padrão sai daqui com o mesmo
## nome de antes — e se a marca fosse `has_name()`, esse jogador receberia a
## mesma tela em toda abertura sem nunca entender o que o app quer dele.
func _test_welcome() -> void:
	print("boas-vindas")
	# O arquivo é o do aparelho de quem roda a suíte. O nome e a marca voltam ao
	# que eram no fim.
	var saved_name := Prefs.player_name() if Prefs.has_name() else ""
	var saved_welcomed := Prefs.welcomed()

	# A marca é **apagada**, e não suposta ausente. Esta seção passou na primeira
	# execução porque a chave ainda não existia neste aparelho, e quebrou na
	# seguinte — a folha de prints tinha rodado no meio e gravado a marca. Um teste
	# que depende do estado da máquina passa exatamente até a hora em que
	# importaria.
	Prefs.forget_welcome()
	Prefs.set_player_name("")
	_check(WelcomePanel.pending(), "sem marca, a tela é devida")

	var menu := preload("res://scenes/main_menu.tscn").instantiate()
	add_child(menu)
	await get_tree().process_frame
	var welcome: WelcomePanel = menu._welcome()
	_check(welcome != null, "e a tela inicial a monta por cima da lista de jogos")
	if welcome == null:
		menu.queue_free()
		return

	welcome._edit.text = "Lucas"
	welcome.finish()
	_equals(Prefs.player_name(), "Lucas", "o nome digitado é gravado")
	_check(Prefs.welcomed(), "e a marca fica")
	_check(not WelcomePanel.pending(), "então a tela não é mais devida")
	menu.queue_free()
	await get_tree().process_frame

	# Quem sai sem escrever nada fica com o padrão — e mesmo assim não vê de novo.
	# É o caso que separa a marca do nome, e o único em que os dois discordam.
	Prefs.set_player_name("")
	Prefs.set_welcomed()
	_equals(Prefs.player_name(), Prefs.DEFAULT_NAME, "campo vazio devolve o padrão")
	_check(not Prefs.has_name(), "sem nome escolhido")
	_check(not WelcomePanel.pending(), "e ainda assim a tela não reaparece")

	Prefs.set_player_name(saved_name)
	if not saved_welcomed:
		Prefs.forget_welcome()


## A versão nova obrigatória no menu, com a resposta da API injetada: o teste não
## depende de rede, e no editor o menu nem pergunta (só build exportado pergunta).
##
## Tranca o menu com o changelog, continua trancando sem rede pela versão guardada,
## e solta quando a release some ou quando a versão é instalada.
func _test_update_notice() -> void:
	print("versão nova obrigatória")
	var saved_pending := Prefs.pending_update()
	var saved_welcomed := Prefs.welcomed()
	Prefs.set_pending_update({})
	Prefs.set_welcomed()

	var menu := preload("res://scenes/main_menu.tscn").instantiate()
	add_child(menu)
	await get_tree().process_frame
	_check(menu._gate == null, "sem resposta, sem tela")

	menu._offer_update([_github_release("v0.1")])
	_check(menu._gate == null, "release mais velha que a instalada não tranca")

	var newer := _github_release("v99.0")
	newer["body"] = "- Novidade grande\n- Outra\n\n---\n\nAPK assinado"
	menu._offer_update([newer, _github_release("v0.1")])
	var gate: UpdateGate = menu._gate
	_check(gate != null and gate.is_inside_tree(), "release mais nova tranca o menu")
	if gate == null:
		menu.queue_free()
		return
	_equals(gate.get_index(), menu.get_child_count() - 1, "por cima de tudo")
	_equals(gate.mouse_filter, Control.MOUSE_FILTER_STOP, "e segura o toque")
	_check(gate.find_child("Download", true, false) is Button, "com o botão de baixar")
	_check(gate.find_child("Later", true, false) == null, "e sem \"Agora não\"")
	var lines: Array = gate.find_child("Notes", true, false).get_children().map(func(label: Label) -> String: return label.text)
	_equals(lines, ["Novidades da 99.0", "•  Novidade grande", "•  Outra"], "com o changelog da versão")
	_equals(Prefs.pending_update().get("version"), "99.0", "a versão fica guardada")
	var button: Button = gate.find_child("Download", true, false)
	_equals(button.text, "Baixar a versão 99.0", "sem pacote OTA, o APK")

	# Com pacote OTA: baixa aqui dentro, e baixado, pede para reabrir.
	var ota := UpdateGate.new()
	var pck := {"url": UpdateCheck.DOWNLOADS + "v99.0/cascapp-99.0-base0.1.pck", "size": 2621440, "sha256": "abc"}
	ota.offer = {"version": "99.0", "url": "", "changes": [], "pck": pck}
	add_child(ota)
	button = ota.find_child("Download", true, false)
	_equals(button.text, "Atualizar para a 99.0 (2,5 MB)", "com pacote, atualiza por dentro")
	DirAccess.make_dir_recursive_absolute(Patcher.DIR)
	var downloaded := FileAccess.open(Patcher.DIR + "99.0.pck", FileAccess.WRITE)
	downloaded.close()
	ota._refresh()
	# No desktop o Godot reabre sozinho; no Android, o plugin GodotApp.
	_check(UpdateGate.can_restart(), "no desktop o app sabe se reabrir")
	_equals(button.text, "Reabrir o app", "baixado, o botão reabre o app")
	DirAccess.remove_absolute(Patcher.DIR + "99.0.pck")
	ota._pck_failed = true
	ota._refresh()
	_equals(button.text, "Baixar a versão 99.0", "pacote que falhou: volta ao APK")
	_check((ota.find_child("Hint", true, false) as Label).text.begins_with("Não deu"), "e diz por quê")
	ota.queue_free()

	# Aberto pela notificação de versão nova: o download começa sem toque.
	var noticed := UpdateGate.new()
	noticed.offer = {"version": "99.0", "url": "", "changes": [], "pck": pck}
	add_child(noticed)
	noticed.start()
	button = noticed.find_child("Download", true, false)
	_equals(button.text, "Baixando…", "pela notificação, já baixa")
	_check(button.disabled, "e o botão espera o download")
	noticed.queue_free()

	# Próxima abertura, sem rede: a guardada tranca de novo.
	menu.queue_free()
	await get_tree().process_frame
	menu = preload("res://scenes/main_menu.tscn").instantiate()
	add_child(menu)
	await get_tree().process_frame
	_check(menu._gate != null, "sem rede, a versão guardada continua trancando")

	# Release apagada: a consulta diz que não há nada, e a tela sai.
	menu._offer_update([_github_release("v0.1")])
	await get_tree().process_frame
	_check(menu._gate == null and Prefs.pending_update().is_empty(), "sem versão nova na consulta, a tela e a guardada saem")

	# Instalou: a guardada é a própria versão, e some.
	Prefs.set_pending_update({"version": AppVersion.text(), "url": "", "changes": []})
	menu.queue_free()
	await get_tree().process_frame
	menu = preload("res://scenes/main_menu.tscn").instantiate()
	add_child(menu)
	await get_tree().process_frame
	_check(menu._gate == null and Prefs.pending_update().is_empty(), "instalada a versão guardada, não tranca mais")

	menu.queue_free()
	await get_tree().process_frame
	Prefs.set_pending_update(saved_pending)
	if not saved_welcomed:
		Prefs.forget_welcome()


## "Novidades": uma vez por versão nova, nunca na instalação nova, nunca com a
## tela de atualizar na frente; e o histórico inteiro na aba Você.
##
## A versão vem injetada (a do editor não acompanha o CHANGELOG), e as novidades
## são as do arquivo de verdade: a 1.31 é a primeira que ele tem.
func _test_news() -> bool:
	print("novidades")
	var saved_seen := Prefs.seen_version()
	var saved_welcomed := Prefs.welcomed()
	var saved_pending := Prefs.pending_update()
	Prefs.set_pending_update({})
	Prefs.set_welcomed()
	var menu := preload("res://scenes/main_menu.tscn").instantiate()
	add_child(menu)
	await get_tree().process_frame
	if menu._news() != null:
		menu._news().close()
		await get_tree().process_frame

	Prefs.set_seen_version("1.30")
	menu._show_news("1.31")
	var panel: ChangelogPanel = menu._news()
	_check(panel != null, "versão nova: as novidades abrem")
	if panel != null:
		var lines: Array = panel.find_child("Notes", true, false).get_children().map(func(label: Label) -> String: return label.text)
		_equals(lines[0], "Novidades da 1.31", "com o número da versão")
		_equals(lines.size(), 1 + Changelog.items_of(Changelog.bundled(), "1.31").size(), "uma linha por novidade do CHANGELOG")
		menu.go_back()
		await get_tree().process_frame
		_check(menu._news() == null, "voltar fecha as novidades, e não o app")
	_equals(Prefs.seen_version(), "1.31", "a versão fica marcada como vista")
	menu._show_news("1.31")
	_check(menu._news() == null, "a mesma versão não mostra de novo")

	Prefs.set_seen_version("")
	menu._show_news("1.31")
	_check(menu._news() != null, "app de antes da marca, já usado: é atualização, mostra")
	if menu._news() != null:
		menu._news().close()
		await get_tree().process_frame

	Prefs.set_seen_version("")
	Prefs.forget_welcome()
	menu._show_news("1.31")
	_check(menu._news() == null, "instalação nova: nada de novidades por cima das boas-vindas")
	Prefs.set_welcomed()

	Prefs.set_seen_version("1.30")
	menu._show_gate({"version": "99.0", "url": "", "changes": []})
	menu._show_news("1.31")
	_check(menu._news() == null, "com a tela de atualizar na frente, não")
	menu.queue_free()
	await get_tree().process_frame

	var settings := preload("res://scenes/settings.tscn").instantiate()
	add_child(settings)
	await get_tree().process_frame
	settings.get_node("%NewsButton").pressed.emit()
	await get_tree().process_frame
	var history: ChangelogPanel = settings._news
	_check(history != null and history.is_inside_tree(), "Você › Novidades abre o histórico")
	if history != null:
		var headers := history.find_child("Notes", true, false).get_children().filter(func(label: Label) -> bool:
			return label.text.begins_with("Novidades da ")
		)
		_equals(headers.size(), Changelog.parse(Changelog.bundled()).size(), "com todas as versões do CHANGELOG")
		settings.go_back()
		await get_tree().process_frame
		_check(not is_instance_valid(history) or history.is_queued_for_deletion(), "voltar fecha o histórico")
	settings.queue_free()
	await get_tree().process_frame

	Prefs.set_seen_version(saved_seen)
	Prefs.set_pending_update(saved_pending)
	if not saved_welcomed:
		Prefs.forget_welcome()
	return true


func _github_release(tag: String) -> Dictionary:
	var file := "cascapp-%s.apk" % tag.trim_prefix("v")
	return {
		"tag_name": tag,
		"assets": [{
			"name": file,
			"browser_download_url": "%s%s/%s" % [UpdateCheck.DOWNLOADS, tag, file],
		}],
	}


func _find_status(node: Node) -> MatchStatus:
	if node is MatchStatus:
		return node as MatchStatus
	for child in node.get_children():
		var found := _find_status(child)
		if found != null:
			return found
	return null


class _BackStub extends Node:
	var went_back := false

	func go_back() -> void:
		went_back = true


## Eventos de ponteiro como o sistema os entrega. O começo do gesto chega em
## coordenadas locais, pelo `_gui_input`; o resto chega em coordenadas globais,
## pelo `_input` — que é o caminho que faz um arrasto para fora do tabuleiro
## ainda terminar.
static func _press(local: Vector2) -> InputEventScreenTouch:
	var event := InputEventScreenTouch.new()
	event.pressed = true
	event.position = local
	return event


static func _motion(board: BoardView, local: Vector2) -> InputEventScreenDrag:
	var event := InputEventScreenDrag.new()
	event.position = _to_global(board, local)
	return event


static func _release(board: BoardView, local: Vector2) -> InputEventScreenTouch:
	var event := InputEventScreenTouch.new()
	event.pressed = false
	event.position = _to_global(board, local)
	return event


static func _mouse_motion(board: BoardView, local: Vector2) -> InputEventMouseMotion:
	var event := InputEventMouseMotion.new()
	event.position = _to_global(board, local)
	return event


static func _mouse_release(board: BoardView, local: Vector2) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = false
	event.position = _to_global(board, local)
	return event


static func _to_global(board: BoardView, local: Vector2) -> Vector2:
	return board.get_global_transform_with_canvas() * local


## Tabuleiro limpo com as pedras informadas, brancas a jogar.
func _lay_out(scene: Node, white: Array, black: Array) -> void:
	scene._new_game()
	var state: MatchState = scene._state
	state.squares = Board.empty_squares()
	for name in white:
		_put(state, name, Board.Side.WHITE, Board.Kind.MAN)
	for name in black:
		_put(state, name, Board.Side.BLACK, Board.Kind.MAN)
	state.side_to_move = Board.Side.WHITE
	state.meta = {"idle": 0}
	scene._selection = PackedInt32Array()
	scene._recompute()


func _time_control_with_increment() -> int:
	for index in Game.TIME_CONTROLS.size():
		if float(Game.TIME_CONTROLS[index]["increment"]) > 0.0:
			return index
	_failures += 1
	printerr("  FAIL nenhum ritmo da lista tem incremento")
	return 0


## Um nó que sumiu da cena tem de virar falha, não um `null` que aborta a função
## e leva junto todas as asserções que viriam depois — foi assim que este arquivo
## passou a reportar sucesso sem testar nada.
## Amigos: o QR de amigo não se confunde com o de sala, a tela abre sem conta
## dizendo o porquê, e a saudação do menu mostra a foto da conta.
func _test_friends() -> void:
	print("amigos")
	_equals(FriendsPanel.code_from_qr("XDMF|abc234"), "ABC234", "QR de amigo dá o código")
	_equals(FriendsPanel.code_from_qr(Pairing.build_payload(Game.CHESS, "ABC234")), "", "QR de sala não é de amigo")
	_equals(FriendsPanel.code_from_qr("XDMF|AB"), "", "código curto é recusado")
	_check(Pairing.parse_payload("XDMF|ABC234").is_empty(), "e o de amigo não abre sala")
	Account.sign_out()
	var panel := FriendsPanel.new()
	add_child(panel)
	await get_tree().process_frame
	var texts := panel.find_children("", "Label", true, false).map(func(label: Label) -> String: return label.text)
	_check(texts.any(func(text: String) -> bool: return text.begins_with("Sem conexão")), "sem conta, a tela diz por quê")
	panel.close()

	var bar := AppBar.new()
	add_child(bar)
	var photo := ImageTexture.create_from_image(Image.create(4, 4, false, Image.FORMAT_RGB8))
	bar.greet("Ana", photo)
	_equals(bar._avatar.photo, photo, "a saudação do menu mostra a foto da conta")
	bar.greet("Ana")
	_check(bar._avatar.photo == null, "e sem foto volta para a inicial")
	bar.queue_free()
	await get_tree().process_frame


func _node(match_scene: Node, path: String) -> Node:
	var found := match_scene.get_node_or_null(path)
	if found == null:
		_failures += 1
		printerr("  FAIL nó %s não existe em match.tscn" % path)
	return found


## Joga o lance `from`-`to` pelas regras da partida, como o toque faria.
func _play(match_scene: Node, from: String, to: String) -> void:
	for move in match_scene._legal:
		if move.from_square() == _square(from) and move.to_square() == _square(to):
			match_scene._play(move, false)
			return
	_failures += 1
	printerr("  FAIL lance %s-%s não estava disponível" % [from, to])


## O relógio só corre para o lado da vez, o incremento entra depois do lance, e
## zerar encerra a partida — exceto quando quem ganharia não tem com que dar
## mate, que pela norma é empate.
func _test_clock(match_scene: Node) -> void:
	print("relógio")
	# O ritmo com incremento é o caso interessante, e é procurado pelo incremento
	# e não por índice: acrescentar um ritmo à lista não pode quebrar este teste.
	Game.time_control = _time_control_with_increment()
	match_scene._new_game()

	var white := Board.Side.WHITE
	var black := Board.Side.BLACK
	var initial := Game.clock_initial()
	var increment := Game.clock_increment()
	var top: PlayerTag = _node(match_scene, "%TopTag")
	var bottom: PlayerTag = _node(match_scene, "%BottomTag")
	_equals(float(match_scene._clock[white]), initial, "os dois começam com o tempo do ritmo")
	_equals(
		bottom.clock_text,
		"%d:%02d" % [int(initial) / 60, int(initial) % 60],
		"o cartão mostra o relógio no lugar de SUA VEZ"
	)

	# Um segundo de vez das brancas sai só do relógio das brancas.
	match_scene._process(1.0)
	_equals(float(match_scene._clock[white]), initial - 1.0, "o lado da vez consome tempo")
	_equals(float(match_scene._clock[black]), initial, "o lado parado não")

	_play(match_scene, "e2", "e4")
	_equals(
		float(match_scene._clock[white]),
		initial - 1.0 + increment,
		"o incremento entra depois do lance"
	)

	# Em rede o relógio para durante a reconexão: quem trocou de Wi-Fi para 4G
	# não pode voltar já derrotado no cronômetro.
	Game.mode = Game.Mode.ONLINE
	_check(not match_scene._clock_running(), "relógio para com o link caído")
	Game.mode = Game.Mode.HOTSEAT
	_check(match_scene._clock_running(), "e volta a correr no mesmo aparelho")

	# Zerar com material suficiente do outro lado é derrota.
	match_scene._clock[black] = 0.4
	match_scene._state.side_to_move = black
	match_scene._process(1.0)
	_equals(match_scene._flagged, black, "quem zera é marcado")
	_check(_node(match_scene, "%ResultLayer").visible, "o painel de fim aparece")
	_equals(_node(match_scene, "%ResultTitle").text, "Tempo esgotado", "com o título do tempo")
	match_scene._selection = PackedInt32Array()
	match_scene._on_square_tapped(_square("e7"))
	_check(match_scene._selection.is_empty(), "e o tabuleiro para de aceitar toques")

	# As brancas zeram estando com a dama, e as pretas — que "venceriam" — só têm
	# o rei. Rei sozinho não dá mate por nenhuma sequência legal, então a norma
	# manda empatar em vez de premiar o cronômetro.
	match_scene._new_game()
	var state: MatchState = match_scene._state
	state.squares = Board.empty_squares()
	_put(state, "e1", Board.Side.WHITE, Board.Kind.KING)
	_put(state, "d7", Board.Side.WHITE, Board.Kind.QUEEN)
	_put(state, "e8", Board.Side.BLACK, Board.Kind.KING)
	state.side_to_move = Board.Side.WHITE
	state.meta = {"castle": 0, "ep": Board.NO_SQUARE, "halfmove": 0}
	match_scene._recompute()
	match_scene._clock[white] = 0.2
	match_scene._process(1.0)
	_equals(_node(match_scene, "%ResultTitle").text, "Empate", "rei sozinho não vence no tempo")

	Game.time_control = 0
	match_scene._new_game()
	_equals(bottom.clock_text, "", "sem relógio o cartão volta a mostrar só a vez")
	await get_tree().process_frame


static func _square(name: String) -> int:
	return Board.square(name.unicode_at(0) - "a".unicode_at(0), int(name.substr(1)) - 1)


static func _put(state: MatchState, name: String, side: int, kind: int) -> void:
	state.set_piece(_square(name), Board.piece(side, kind))


## Pedido de amizade: a bolinha na pílula, o pedido no topo da gaveta com
## Aceitar e Recusar, e as seções do painel.
func _test_friend_requests() -> void:
	print("pedidos de amizade")
	_equals(FriendsPanel.added_text({"name": "Eva", "status": "requested"}), "Pedido enviado. Eva aparece aqui quando aceitar.", "ler o código manda pedido")
	_equals(FriendsPanel.added_text({"name": "Eva", "status": "friends"}), "Eva agora é seu amigo.", "pedido cruzado vira amizade")
	var eva := {"id": "evaevaevaeva123", "name": "Eva", "avatar": ""}
	var saved_list := Friends.list
	var saved_online := Friends.online
	Friends.list = []
	Friends.online = {}
	Friends.requests = {"incoming": [{"id": "req1", "profile": eva}], "outgoing": [{"id": "req2", "profile": eva}]}
	_equals(Friends.alerts(), 1, "um pedido recebido é um aviso")
	var menu: Control = load("res://scenes/main_menu.tscn").instantiate()
	add_child(menu)
	await get_tree().process_frame
	_equals(menu.get_node("%AppBar").alerts(), 1, "a pílula de amigos acende a bolinha")
	menu._open_friends()
	await get_tree().process_frame
	var drawer: FriendsDrawer = menu._drawer()
	var first: Node = drawer._rows.get_child(0) if drawer != null and drawer._rows.get_child_count() > 0 else null
	_check(first != null and first.get_meta(&"request_id", "") == "req1", "o pedido recebido vem no topo da gaveta")
	var labels := drawer._rows.find_children("", "Button", true, false).map(func(b: Button) -> String: return b.text) if drawer != null else []
	_check(labels.has("Aceitar") and labels.has("Recusar"), "com Aceitar e Recusar")
	_check(not drawer._note.text.begins_with("Nenhum amigo"), "e sem o aviso de lista vazia")
	menu.queue_free()
	await get_tree().process_frame

	var panel := FriendsPanel.new()
	panel._requests = VBoxContainer.new()
	panel.add_child(panel._requests)
	panel._fill_requests(Friends.requests)
	var texts := panel._requests.find_children("", "Label", true, false).map(func(l: Label) -> String: return l.text)
	_check(texts.has("Pedidos recebidos") and texts.has("Pedidos enviados"), "o painel separa recebidos e enviados")
	var buttons := panel._requests.find_children("", "Button", true, false).map(func(b: Button) -> String: return b.text)
	_equals(buttons, ["Aceitar", "Recusar", "Cancelar"], "recebido aceita ou recusa, enviado cancela")
	panel.free()
	Friends.requests = {"incoming": [], "outgoing": []}

	print("perfil do amigo")
	_equals(FriendProfile.stat_line({"played": 12, "won": 7, "lost": 4, "draw": 1}), "12 partidas · 7 vitórias · 4 derrotas · 1 empate", "a linha de cada jogo")
	_equals(FriendProfile.stat_line({"played": 1, "won": 0, "lost": 1, "draw": 0}), "1 partida · 1 derrota", "sem zeros sobrando")
	Friends.list = [{
		"id": "evaevaevaeva123", "name": "Eva", "avatar": "", "elo_chess": 1350,
		"look": {"frame": "frame_gold", "title": "title_pool", "name_color": "name_rainbow", "banner": "banner_night"},
	}]
	Friends.online = {"evaevaevaeva123": {"id": "evaevaevaeva123", "game": "", "room": "", "playing": false}}
	var menu2: Control = load("res://scenes/main_menu.tscn").instantiate()
	add_child(menu2)
	await get_tree().process_frame
	menu2._open_friends()
	await get_tree().process_frame
	var drawer2: FriendsDrawer = menu2._drawer()
	var card: Control = drawer2._rows.get_child(0)
	_equals((card.find_children("", "Coaster", true, false)[0] as Coaster).frame, "gold", "a gaveta mostra a moldura do amigo")
	_check(card.find_child("Cover", true, false) != null, "e a capa dele no fundo do cartão")
	_check(card.find_child("Title", true, false) != null, "e o título dele")
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	card.gui_input.emit(touch)
	var release := touch.duplicate()
	release.pressed = false
	card.gui_input.emit(release)
	await get_tree().process_frame
	var tapped := drawer2.find_children("", "FriendChat", false, false)
	_check(tapped.size() == 1, "tocar no card do amigo abre a conversa")
	var banner: Control = tapped[0].find_child("Banner", true, false) if tapped.size() == 1 else null
	_check(banner != null and banner.find_child("Cover", true, false) != null, "com o banner do amigo no topo")
	if banner != null:
		banner.gui_input.emit(touch)
		banner.gui_input.emit(release)
	await get_tree().process_frame
	var profile: FriendProfile = drawer2.find_children("", "FriendProfile", false, false).front() if not drawer2.find_children("", "FriendProfile", false, false).is_empty() else null
	_check(profile != null, "tocar no banner abre o perfil")
	if profile != null:
		var words := profile.find_children("", "Label", true, false).map(func(l: Label) -> String: return l.text)
		_check(words.has("Eva") and words.has("Elo 1350 no xadrez"), "com o nome e o Elo")
		_check(words.has("Rei da Sinuca"), "e o título da loja")
		_equals((profile.find_children("", "Coaster", true, false)[0] as Coaster).frame, "gold", "a foto com a moldura")
		var eva_name: Label = profile.find_children("", "Label", true, false).filter(func(l: Label) -> bool: return l.text == "Eva")[0]
		_check(eva_name.material == ProfileStyle.rainbow_material(), "e o nome em arco-íris")
		_check(profile.find_child("Invite", true, false) != null, "e Convidar para quem está livre")
		profile.show_data({
			"stats": {"uno": {"played": 3, "won": 2, "lost": 1, "draw": 0}, "chess": {"played": 1, "won": 0, "lost": 0, "draw": 1}},
			"recent": [{"game": "uno", "result": "win", "against": "Contra o bot (Fácil)", "detail": "", "at": 100}],
		})
		var games := profile._rows.get_children().filter(func(n: Node) -> bool: return n.has_meta(&"game")).map(func(n: Node) -> StringName: return n.get_meta(&"game"))
		_equals(games, [Game.CHESS, &"uno"], "uma linha por jogo jogado, na ordem do catálogo")
		words = profile._rows.find_children("", "Label", true, false).map(func(l: Label) -> String: return l.text)
		_check(not words.has("Uno · Vitória") and not words.has("Partidas recentes"), "e sem as partidas uma a uma, mesmo se vierem")
		(profile.find_child("Invite", true, false) as Button).pressed.emit()
		await get_tree().process_frame
		_check(not is_instance_valid(profile) or profile.is_queued_for_deletion(), "Convidar fecha o perfil")
		_check(not is_instance_valid(tapped[0]) or tapped[0].is_queued_for_deletion(), "e a conversa embaixo dele")
		_equals(drawer2._inviting, "evaevaevaeva123", "e a gaveta pergunta o jogo")
		drawer2._inviting = ""
		var again := drawer2.open_profile("evaevaevaeva123")
		drawer2.close()
		_check(again.is_queued_for_deletion() and not drawer2.is_queued_for_deletion(), "voltar fecha o perfil antes da gaveta")

		print("conversa com o amigo")
		Friends.unread = {"evaevaevaeva123": 3.0}
		Friends.changed.emit()
		_equals(menu2.get_node("%AppBar").alerts(), 3, "mensagens não lidas acendem a pílula")
		var badge := drawer2._rows.get_child(0).find_child("Unread", true, false) as Label
		_equals(badge.text if badge != null else "", "3", "e o card do amigo mostra quantas")
		drawer2.open_chat("evaevaevaeva123")
		var on_top := drawer2.open_profile("evaevaevaeva123")
		drawer2.close()
		await get_tree().process_frame
		var chats := drawer2.find_children("", "FriendChat", false, false)
		_check(chats.size() == 1 and not is_instance_valid(on_top), "voltar fecha o perfil e devolve a conversa")
		if chats.size() == 1:
			var chat: FriendChat = chats[0]
			var now := 10000
			Account.user_id = "euueuueuueu123"
			# A Eva está sentada na AB12CD, esperando: esse convite vale. A OLD123 fechou.
			Friends.online["evaevaevaeva123"] = {"id": "evaevaevaeva123", "game": "uno", "room": "AB12CD", "playing": false}
			chat.show_items([
				{"id": "m1", "from": "euueuueuueu123", "kind": "text", "text": "oi", "at": now - 60},
				{"id": "m2", "from": "evaevaevaeva123", "kind": "emote", "emote": 1, "at": now - 50},
				{"id": "m3", "from": "evaevaevaeva123", "kind": "invite", "game": "uno", "room": "AB12CD", "at": now - 30},
				{"id": "m4", "from": "evaevaevaeva123", "kind": "invite", "game": "uno", "room": "OLD123", "at": now - 3600},
				{"id": "m5", "from": "euueuueuueu123", "kind": "invite", "game": "uno", "room": "MINE12", "at": now - 10},
			])
			var margins := chat.find_children("", "SafeAreaMargin", true, false)
			_check(not margins.is_empty() and margins[0].follow_keyboard, "a conversa sobe junto com o teclado")
			_equals(SafeAreaMargin.keyboard_inset(600, 1280, 768.0), 360.0, "teclado de 600 px numa tela de 1280 vira 360 da interface")
			_equals(SafeAreaMargin.keyboard_inset(0, 1280, 768.0), 0.0, "teclado fechado não sobe nada")
			var grid: GridContainer = chat.find_children("", "GridContainer", true, false).front()
			_check(grid != null and grid.get_combined_minimum_size().x <= 432.0 - 32.0, "os oito emojis cabem na largura do celular (%s)" % (grid.get_combined_minimum_size().x if grid != null else -1))
			var rows := chat._bubbles.get_children()
			_equals(rows.size(), 5, "um balão por mensagem")
			_equals(rows.map(func(r: HBoxContainer) -> int: return r.alignment), [
				BoxContainer.ALIGNMENT_END, BoxContainer.ALIGNMENT_BEGIN, BoxContainer.ALIGNMENT_BEGIN,
				BoxContainer.ALIGNMENT_BEGIN, BoxContainer.ALIGNMENT_END,
			], "os meus à direita")
			_equals(rows.map(func(r: Node) -> bool: return r.find_child("Join", true, false) != null), [false, false, true, false, false], "Entrar só no convite recebido com a sala ainda esperando")
			_equals(rows.map(func(r: Node) -> bool: return r.find_child("Closed", true, false) != null), [false, false, false, true, false], "o de sala fechada diz que fechou")
			var bubble_texts := chat._bubbles.find_children("", "Label", true, false).map(func(l: Label) -> String: return l.text)
			_check(bubble_texts.has(ChatLog.EMOTES[1]) and bubble_texts.has("Te chamou para %s" % Game.game_title(&"uno")), "o emoji e o convite aparecem no fio")
			_equals(FriendChat.preview({"kind": "text", "text": "oi"}, "Eva"), "Eva: oi", "a prévia do texto")
			_equals(FriendChat.preview({"kind": "invite", "game": "uno"}, "Eva"), "Eva te chamou para %s" % Game.game_title(&"uno"), "e do convite")
			# A Eva fechou a sala: o próximo `who` a mostra fora dela, e o convite cai.
			Friends.online["evaevaevaeva123"] = {"id": "evaevaevaeva123", "game": "", "room": "", "playing": false}
			chat.show_items(chat._items)
			var after := chat._bubbles.get_children()
			_check(after[2].find_child("Join", true, false) == null and after[2].find_child("Closed", true, false) != null, "fechar a sala revoga o convite na conversa")
			_check(not Friends.invite_live("evaevaevaeva123", "AB12CD"), "e o Friends diz que ele não vale mais")
			Friends.online["evaevaevaeva123"] = {"id": "evaevaevaeva123", "game": "uno", "room": "AB12CD", "playing": true}
			_check(not Friends.invite_live("evaevaevaeva123", "AB12CD"), "mesa cheia também derruba o convite")
			Account.user_id = ""
			drawer2.close()
			_check(chat.is_queued_for_deletion() and not drawer2.is_queued_for_deletion(), "voltar fecha a conversa antes da gaveta")
			# O toque na notificação de mensagem chega como `open_chat` (sem conta
			# aqui, ele espera o teto e abre mesmo assim).
			await menu2.open_chat("evaevaevaeva123")
			var opened := drawer2.find_children("", "FriendChat", false, false).filter(func(c: Node) -> bool: return not c.is_queued_for_deletion())
			_check(opened.size() == 1 and opened[0].friend_id == "evaevaevaeva123", "a notificação abre a conversa daquele amigo")
		Friends.unread = {}
	menu2.queue_free()
	await get_tree().process_frame
	Friends.list = saved_list
	Friends.online = saved_online


## A gaveta de amigos: online primeiro, o status certo de cada um, a bolinha só
## em quem está online, e o `Friends` só pergunta ao relay com ela aberta.
func _test_friends_drawer() -> bool:
	print("gaveta de amigos")
	var friend := func(id: String, name: String) -> Dictionary:
		return {"id": id, "name": name, "avatar": "", "elo_chess": 1200, "games_chess": 0}
	Friends.list = [
		friend.call("anaanaanaana123", "Ana"),
		friend.call("biabiabiabia123", "Bia"),
		friend.call("caicaicaicai123", "Cai"),
		friend.call("dandandandan123", "Dan"),
	]
	Friends.online = {
		"biabiabiabia123": {"id": "biabiabiabia123", "game": "chess", "room": "ABC234", "playing": true},
		"caicaicaicai123": {"id": "caicaicaicai123", "game": "checkers", "room": "XYZ234", "playing": false},
		"dandandandan123": {"id": "dandandandan123", "game": "", "room": "", "playing": false},
	}
	var menu: Control = load("res://scenes/main_menu.tscn").instantiate()
	add_child(menu)
	await get_tree().process_frame
	var button: Button = menu.find_child("FriendsButton", true, false)
	_check(button != null, "a saudação do menu tem o botão de amigos")
	if button != null:
		# A pílula conta quem está online sem abrir a gaveta, e sem ninguém diz só "Amigos".
		var expected := "%d online" % Friends.online.size() if not Friends.online.is_empty() else "Amigos"
		_equals(button.text, expected, "e ele diz quantos estão online")
	if button != null:
		button.pressed.emit()
	await get_tree().process_frame
	var drawer: FriendsDrawer = menu._drawer()
	_check(drawer != null, "o botão abre a gaveta")
	if drawer == null:
		menu.queue_free()
		return true
	_check(Friends.watching, "aberta, o Friends pergunta ao relay")
	var ids := []
	var statuses := []
	var dots := []
	for card in drawer._rows.get_children():
		ids.append(card.get_meta(&"friend_id"))
		statuses.append((card.find_child("Status", true, false) as Label).text)
		dots.append(card.find_child("OnlineDot", true, false) != null)
	_equals(ids, ["biabiabiabia123", "caicaicaicai123", "dandandandan123", "anaanaanaana123"], "online primeiro, offline no fim")
	_equals(statuses, [
		"Jogando %s" % Game.game_title(Game.CHESS),
		"Na sala de espera · %s" % Game.game_title(Game.CHECKERS),
		"Online",
		"Offline",
	], "status de cada amigo")
	_equals(dots, [true, true, true, false], "bolinha só em quem está online")
	var actions := drawer._rows.get_children().map(func(card: Node) -> String:
		var action := card.find_child("Action", true, false) as Button
		return action.text if action != null else ""
	)
	_equals(actions, ["Assistir", "", "Convidar", ""], "assistir quem joga, convidar quem está livre")

	# O amigo que sai some da lista de online na hora em que o Friends avisa.
	Friends.online.erase("biabiabiabia123")
	Friends.changed.emit()
	_equals(drawer._rows.get_child(drawer._rows.get_child_count() - 1).get_meta(&"friend_id"), "biabiabiabia123", "quem saiu vai para o fim")

	# Convidar o Dan: a lista dá lugar aos jogos, e o escolhido abre a página em Online.
	var dan_card: Node = drawer._rows.get_children().filter(func(card: Node) -> bool:
		return card.get_meta(&"friend_id") == "dandandandan123"
	)[0]
	(dan_card.find_child("Action", true, false) as Button).pressed.emit()
	var games := drawer._rows.get_children().filter(func(node: Node) -> bool: return node.has_meta(&"game"))
	var game_ids := games.map(func(node: Node) -> StringName: return node.get_meta(&"game"))
	_check(game_ids.has(Game.CHESS), "o convite oferece os jogos do relay")
	# Uma cena de mentira no lugar da atual: a troca de tela apagaria este teste.
	var stub := Control.new()
	get_tree().root.add_child(stub)
	get_tree().current_scene = stub
	games[game_ids.find(Game.CHESS)].pressed.emit()
	await get_tree().scene_changed
	await get_tree().process_frame
	_check(menu._drawer() == null, "escolher o jogo fecha a gaveta")
	var page := get_tree().current_scene
	_equals(page.scene_file_path, Nav.GAME_SCENE, "e abre a página do jogo")
	_check(page.setup.game_id == Game.CHESS and page.setup.mode == Game.Mode.ONLINE, "do xadrez, em Online")
	_equals(Friends.pending_invite, "dandandandan123", "o convite espera a sala abrir")
	_check(not Game.listed_room, "sala de convite é privada")
	page.go_back()
	await get_tree().scene_changed
	_equals(Friends.pending_invite, "", "voltar da página desiste do convite")
	get_tree().current_scene.free()
	get_tree().current_scene = self
	menu._leaving = false

	menu._open_friends()
	await get_tree().process_frame
	menu.go_back()
	await get_tree().process_frame
	_check(menu._drawer() == null, "voltar fecha a gaveta antes de sair do app")
	_check(not Friends.watching, "fechada, o Friends para de perguntar")

	# O convite recebido: fora das telas do menu (aqui, a cena de teste) não aparece.
	Friends.show_invite("biabiabiabia123", Game.CHESS, "ABC234")
	_check(Friends.invite_card() == null, "convite não interrompe o que não é menu")
	var card := InviteCard.new()
	card.friend_name = "Bia"
	card.game_title = Game.game_title(Game.CHESS)
	add_child(card)
	_equals((card.find_child("Message", true, false) as Label).text, "Bia te chamou para Xadrez", "o aviso diz quem e para quê")
	var declined := [false]
	card.declined.connect(func() -> void: declined[0] = true)
	(card.find_child("Agoranão", true, false) as Button).pressed.emit()
	_check(declined[0], "Agora não recusa")

	# O aviso some quando quem chamou fecha a sala. Montado à mão: a cena de teste
	# não é uma das telas em que o aviso aparece.
	var layer := CanvasLayer.new()
	layer.add_child(InviteCard.new())
	Friends.add_child(layer)
	Friends._invite_layer = layer
	Friends._invite_from = "biabiabiabia123"
	Friends._invite_code = "ABC234"
	var saved_online := Friends.online
	Friends.online = {"biabiabiabia123": {"id": "biabiabiabia123", "game": "chess", "room": "ABC234", "playing": false}}
	Friends._drop_dead_invite()
	_check(Friends.invite_card() != null, "com a sala esperando, o aviso fica")
	Friends.online = {"biabiabiabia123": {"id": "biabiabiabia123", "game": "", "room": "", "playing": false}}
	Friends._drop_dead_invite()
	_check(Friends.invite_card() == null, "a sala fechou: o aviso some")
	Friends.online = saved_online
	card.queue_free()
	Friends.list = []
	Friends.online = {}
	menu.queue_free()
	await get_tree().process_frame
	return true


func _check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   %s" % label)
	else:
		_failures += 1
		printerr("  FAIL %s" % label)


func _equals(actual: Variant, expected: Variant, label: String) -> void:
	_check(actual == expected, "%s (esperado %s, obtido %s)" % [label, expected, actual])


# --- batalha naval -----------------------------------------------------------


## A partida inteira pela cena: posicionar, confirmar, receber a frota do outro,
## mirar, atirar e afundar. O que mais importa aqui é a **névoa** — o modelo
## conhece as duas frotas de propósito, e a única coisa que separa isso de
## entregar o jogo é `own` estar falso no mar do adversário.
func _test_battleship() -> void:
	print("batalha naval — cena")
	Game.mode = Game.Mode.ONLINE
	Game.game_id = Game.BATTLESHIP
	Game.local_side = Board.Side.WHITE
	var scene := preload("res://scenes/battleship_match.tscn").instantiate()
	add_child(scene)
	await get_tree().process_frame

	var enemy: WatersView = _bs_node(scene, "%EnemyWaters")
	var own: WatersView = _bs_node(scene, "%OwnWaters")
	_check(not enemy.own, "o mar do adversário nunca revela navio inteiro")
	_check(own.own, "o mar do jogador mostra a frota dele")

	_equals(_bs_node(scene, "%PlaceLayer").visible, true, "a partida abre no posicionamento")
	_check(_bs_node(scene, "%ConfirmButton").disabled, "sem frota não dá para confirmar")

	# Quatro navios deitados, um por linha ímpar. Nenhum encosta nos outros.
	for start in ["a1", "a3", "a5", "a7"]:
		scene._on_place_tapped(_square(start))
	_check(scene._fleet_complete(), "os quatro navios pousaram")
	scene._refresh()
	_check(not _bs_node(scene, "%ConfirmButton").disabled, "aí o botão libera")

	# Uma casa já ocupada não aceita navio, e o toque inválido não gasta nada.
	var before: int = scene._next_ship
	scene._on_place_tapped(_square("a1"))
	_equals(scene._next_ship, before, "toque inválido não avança a frota")

	scene._confirm_fleet()
	_equals(scene._phase, 1, "confirmar leva para a espera do oponente")
	_equals(_bs_node(scene, "%PlaceLayer").visible, true, "e a tela de posicionar continua")

	scene._on_enemy_fleet(_bs_fleet())
	_equals(scene._phase, 2, "com as duas frotas a partida começa")
	_equals(_bs_node(scene, "%PlaceLayer").visible, false, "e a tela de posicionar sai")

	# Primeiro toque mira, segundo atira. Um toque perdido não pode custar a vez.
	scene._on_enemy_tapped(_square("h8"))
	_equals(scene._state.ply, 0, "o primeiro toque só mira")
	_equals(enemy.aim, _square("h8"), "e a mira aparece na casa tocada")
	scene._on_enemy_tapped(_square("g8"))
	_equals(scene._state.ply, 0, "mirar outra casa também não atira")
	scene._on_enemy_tapped(_square("g8"))
	_equals(scene._state.ply, 1, "o segundo toque na mesma casa dispara")
	_equals(scene._state.side_to_move, Board.Side.BLACK, "e a vez passa")

	scene._on_enemy_tapped(_square("a1"))
	_equals(scene._state.ply, 1, "fora da vez o mar não aceita toque")

	_check(
		not enemy._sunk_kinds().has(Board.Kind.BATTLESHIP),
		"o encouraçado inimigo não está afundado ainda"
	)
	_check(
		_bs_node(scene, "%TopTag").subtitle == "4 navios",
		"o cartão do oponente conta a frota dele"
	)

	# Afunda as doze casas da frota inimiga.
	for cell in ["a1", "b1", "c1", "d1", "a3", "b3", "c3", "a5", "b5", "c5", "a7", "b7"]:
		_bs_fire(scene, cell)
	_equals(scene._phase, 3, "a frota inteira afundada encerra a partida")
	_equals(_bs_node(scene, "%OverlayLayer").visible, true, "e o painel de fim aparece")
	_equals(_bs_node(scene, "%ResultTitle").text, "Você venceu", "com o resultado do lado certo")
	_check(
		enemy._sunk_kinds().has(Board.Kind.BATTLESHIP),
		"os navios afundados passam a aparecer no mar inimigo"
	)

	# Revanche. O botão troca de significado conforme o convite venha ou vá, e a
	# primeira versão trocava o **tratador** com `disconnect`/`connect` — dois
	# convites seguidos derrubavam o jogo, e depois de uma revanche aceita o botão
	# ficava preso no tratador de "aceitar".
	var button: Button = _bs_node(scene, "%RematchButton")
	_check((_bs_node(scene, "%OverlayLayer").find_child("Dress", true, false) as Button).is_visible_in_tree(), "o resultado oferece trocar o visual")
	scene._on_rematch_requested()
	_equals(button.text, "Aceitar revanche", "o convite recebido muda o botão")
	scene._on_rematch_requested()
	_equals(button.text, "Aceitar revanche", "e um segundo convite não quebra nada")

	scene._on_rematch_button()
	_equals(scene._phase, 0, "aceitar volta para o posicionamento")
	_equals(_bs_node(scene, "%OverlayLayer").visible, false, "e o painel de fim sai")
	_equals(scene._state.ply, 0, "com a partida zerada")
	_check(scene._draft_is_empty(), "e a frota da partida anterior não fica")
	_equals(button.text, "Revanche", "o botão volta ao estado neutro")

	scene.free()
	await _test_battleship_wide()
	await _test_ludo_tags()


## No computador o mar fica com a altura da tela, e o resto vai para o lado dele.
func _test_battleship_wide() -> void:
	var stage := SubViewport.new()
	stage.size = Vector2i(1366, 768)
	add_child(stage)
	var scene := preload("res://scenes/battleship_match.tscn").instantiate()
	stage.add_child(scene)
	await get_tree().process_frame
	await get_tree().process_frame
	for path: String in ["%EnemyWaters", "%PlaceWaters"]:
		var waters: Control = _bs_node(scene, path)
		_check(minf(waters.size.x, waters.size.y) > 600.0, "na tela larga, %s fica com a altura toda (%s)" % [path, waters.size])
	var fire: Control = scene._fire
	_check(fire.size.x <= scene.SIDE_WIDTH, "e o botão de atirar fica na coluna do lado")
	stage.size = Vector2i(432, 768)
	await get_tree().process_frame
	await get_tree().process_frame
	_equals(_bs_node(scene, "%EnemyWaters").get_parent().get_index(), 1, "estreita, o mar volta para baixo da etiqueta")
	_equals(_bs_node(scene, "%PlaceWaters").get_index(), 2, "e o de posicionar para baixo da dica")
	_check(_bs_node(scene, "%PlaceWaters").size.x <= 432.0, "sem passar da tela")
	stage.free()

	# E os botões da página do jogo não atravessam a tela.
	stage = SubViewport.new()
	stage.size = Vector2i(1366, 768)
	add_child(stage)
	var page := preload("res://scenes/game_page.tscn").instantiate()
	stage.add_child(page)
	await get_tree().process_frame
	await get_tree().process_frame
	var start: Control = page.setup.start
	_equals(start.size.x, 640.0, "o botão de começar tem largura própria na tela larga")
	_check(absf(start.get_global_rect().get_center().x - 683.0) < 1.0, "e fica no meio")
	stage.size = Vector2i(432, 768)
	await get_tree().process_frame
	await get_tree().process_frame
	_equals(start.size.x, 392.0, "e no celular vai de margem a margem")
	stage.free()


## Sem lado para as etiquetas (16:9, 4:3), o nome vai para dentro do canto da cor;
## com lado (celular deitado), a etiqueta fica fora do tabuleiro.
func _test_ludo_tags() -> void:
	for view: Vector2i in [Vector2i(768, 432), Vector2i(768, 576), Vector2i(936, 432)]:
		var stage := SubViewport.new()
		stage.size = view
		add_child(stage)
		var scene := preload("res://scenes/ludo_match.tscn").instantiate()
		stage.add_child(scene)
		await get_tree().process_frame
		await get_tree().process_frame
		var outside := view.x > 900
		for player in scene._tags.size():
			var tag: PlayerTag = scene._tags[player]
			var place := Rect2(tag.position, tag.size)
			_equals(tag.shape, PlayerTag.Shape.TAG if outside else PlayerTag.Shape.LINE, "forma da etiqueta em %s" % view)
			if outside:
				_check(not place.intersects(scene._board.board_rect()), "a etiqueta %d não cobre o tabuleiro" % player)
			else:
				_check(scene._board.yard_band(player).grow(0.5).encloses(place), "o nome %d fica na faixa da cor" % player)
		stage.free()


## Devolve a vez ao jogador e resolve o tiro nos dois toques.
func _bs_fire(scene: Node, cell: String) -> void:
	scene._state.side_to_move = Game.local_side
	scene._on_enemy_tapped(_square(cell))
	scene._on_enemy_tapped(_square(cell))


func _bs_fleet() -> PackedInt32Array:
	var fleet := BattleshipRules.empty_grid()
	fleet = BattleshipRules.place(fleet, Board.Kind.BATTLESHIP, _square("a1"), true)
	fleet = BattleshipRules.place(fleet, Board.Kind.CRUISER, _square("a3"), true)
	fleet = BattleshipRules.place(fleet, Board.Kind.SUBMARINE, _square("a5"), true)
	fleet = BattleshipRules.place(fleet, Board.Kind.DESTROYER, _square("a7"), true)
	return fleet


func _bs_node(scene: Node, path: String) -> Node:
	var found := scene.get_node_or_null(path)
	if found == null:
		_failures += 1
		printerr("  FAIL nó %s não existe em battleship_match.tscn" % path)
	return found


## A pílula de moedas da tela inicial: o saldo da carteira, e um toque na loja.
func _test_coins_pill() -> bool:
	print("moedas na tela inicial")
	var saved := Account.coins
	Account.coins = -1
	var menu: Control = load("res://scenes/main_menu.tscn").instantiate()
	add_child(menu)
	await get_tree().process_frame
	var pill: Button = menu.find_child("CoinsButton", true, false)
	_check(pill != null, "a pílula existe")
	_equals(pill.text, "—", "sem conta, um traço")
	Account.coins = 340
	Account.wallet_changed.emit()
	_equals(pill.text, "340", "o saldo acompanha a carteira")
	_check(menu.has_method("_open_shop"), "o toque leva à aba Loja")
	Account.coins = saved
	menu.queue_free()
	await get_tree().process_frame
	return true


## O convite para proteger a conta: aparece para conta sem e-mail, uma vez por
## dia, e leva ao `EmailPanel`. O token é de mentira: só `signed_in()` olha para
## ele aqui.
func _test_protect_nudge() -> void:
	print("convite para proteger a conta")
	var saved := [Prefs.protect_nudged(), Prefs.welcomed(), Prefs.seen_version(), Account.token, Account.contact_email]
	Prefs.set_welcomed()
	Prefs.set_seen_version(AppVersion.text())
	Prefs.set_protect_nudged("")
	Account.token = "teste"
	Account.contact_email = ""

	var menu: Control = load("res://scenes/main_menu.tscn").instantiate()
	add_child(menu)
	await get_tree().process_frame
	_check(is_instance_valid(menu._nudge), "conta sem e-mail vê o convite")
	_equals(Prefs.protect_nudged(), Time.get_date_string_from_system(), "e o dia fica marcado")
	menu.go_back()
	await get_tree().create_timer(0.5).timeout
	_check(not is_instance_valid(menu._nudge), "voltar fecha o convite")
	menu._nudge_protect()
	_check(not is_instance_valid(menu._nudge), "no mesmo dia, não volta")

	Prefs.set_protect_nudged("")
	menu._nudge_protect()
	menu._nudge.body.get_child(3).pressed.emit()
	await get_tree().process_frame
	_check(is_instance_valid(menu._email), "proteger abre o e-mail")
	menu.go_back()
	await get_tree().process_frame
	_check(not is_instance_valid(menu._email), "voltar fecha o e-mail")
	await get_tree().create_timer(0.5).timeout  # a folha termina de descer

	Prefs.set_protect_nudged("")
	Account.contact_email = "a@b.com"
	menu._nudge_protect()
	_check(not is_instance_valid(menu._nudge), "conta protegida não vê o convite")
	menu.queue_free()
	await get_tree().process_frame

	Prefs.set_protect_nudged(saved[0])
	if not saved[1]:
		Prefs.forget_welcome()
	Prefs.set_seen_version(saved[2])
	Account.token = saved[3]
	Account.contact_email = saved[4]
