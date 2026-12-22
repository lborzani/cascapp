extends SceneTree

## Headless self-test for the parts that are easy to get subtly wrong: chess
## move generation (perft), the checkers capture rules, and the QR matrix.
##
##   godot --headless --path . --import        # uma vez, gera o cache de classes
##   godot --headless --path . --script res://tests/test_runner.gd

## Autoloads are not instantiated for a `--script` run, so the pairing helpers
## are reached through the script itself (they are static on purpose).
const PairingLib := preload("res://autoload/pairing.gd")
const AccountLib := preload("res://autoload/account.gd")

var _failures := 0


func _initialize() -> void:
	_test_chess_perft()
	_test_chess_special_moves()
	_test_chess_notation()
	_test_chess_uci()
	_test_openings()
	_test_chess_draws()
	_test_review_rules()
	_test_review_curve()
	_test_review_accuracy()
	_test_review_server()
	_test_checkers_notation()
	_test_checkers_opening()
	_test_checkers_capture_routes()
	_test_checkers_mandatory_capture()
	_test_checkers_promotion()
	_test_battleship_placement()
	_test_battleship_shots()
	_test_bot_chess()
	_test_bot_starved()
	_test_bot_checkers()
	_test_qr_structure()
	_test_pairing_payload()
	_test_app_version()
	_test_version_compare()
	_test_update_offer()
	_test_changelog()
	_test_prefs()
	_test_avatar()
	_test_history()
	_test_training()
	_test_rounds_played()
	_test_match_clock()
	_test_chat_log()
	_test_live_buffer()

	if _failures == 0:
		print("OK — todos os testes passaram.")
	else:
		printerr("%d teste(s) falharam." % _failures)
	quit(1 if _failures > 0 else 0)


## O chat da partida. Tudo aqui é o que um cliente modificado pode mandar: o relay
## repassa o envelope sem abrir, e quem recebe é a última barreira.
## O buffer da tela de quem assiste a outro aparelho: ordem, repetição, buraco e
## a espera acompanhando a rede.
func _test_live_buffer() -> void:
	print("buffer de tempo real")
	var buffer := LiveBuffer.new()
	_equals(buffer.at(0.0), [], "vazio antes da primeira amostra")
	# 15 por segundo, chegando 40 ms depois, sem oscilação.
	var taken := 0
	for i in 10:
		taken += int(buffer.push(i / 15.0, i, 100.0 + i / 15.0 + 0.04))
	_equals(taken, 10, "as amostras em ordem entram")
	_check(absf(buffer.delay() - (1 / 15.0 + LiveBuffer.MARGIN)) < 0.001, "rede firme: a espera é o intervalo e a folga (%.3f)" % buffer.delay())
	var now := 100.0 + 9 / 15.0 + 0.04
	var pair := buffer.at(now)
	_check(pair.size() == 3 and pair[0] < pair[1] and pair[2] >= 0.0 and pair[2] <= 1.0, "a tela fica entre duas amostras (%s)" % [pair])
	_check(absf(buffer.shown() - (9 / 15.0 - buffer.delay())) < 0.001, "a espera atrás da última")
	_check(not buffer.push(9 / 15.0, 9, now), "repetida é recusada")
	_check(not buffer.push(0.0, 0, now), "velha demais para a tela é recusada")

	# Fora de ordem: a 12 chega antes da 11, e as duas entram no lugar certo.
	_check(buffer.push(12 / 15.0, 12, now + 0.2), "a 12 chega primeiro")
	_check(buffer.push(11 / 15.0, 11, now + 0.21), "a 11 chega depois e entra")
	_check(buffer.push(10 / 15.0, 10, now + 0.22), "a 10 também")
	var seen: Array = []
	var shown := -INF
	var back := false
	for step in 40:
		var t := now + 0.22 + step * 0.01
		var p := buffer.at(t)
		back = back or buffer.shown() < shown
		shown = buffer.shown()
		if p[2] > 0.0 and not seen.has(p[0]):
			seen.append(p[0])
	_check(not back, "a tela nunca volta no tempo")
	var sorted := seen.duplicate()
	sorted.sort()
	_check(seen == sorted and seen.has(10) and seen.has(11), "e passa pelas amostras na ordem (%s)" % [seen])
	_check(buffer.delay() > 0.15, "a rede oscilou: a espera cresceu (%.3f)" % buffer.delay())

	# Buraco: sem amostra nova, a tela para na última e não inventa.
	var held := buffer.at(now + 5.0)
	_equals([held[0], held[1], held[2]], [12, 12, 0.0], "num buraco, fica parada na última")

	# Rede firme, tela a 60 por segundo: sempre há amostra à frente, e a tela
	# anda em todo quadro.
	var firm := LiveBuffer.new()
	var sent := 0
	var stuck := 0
	var last_shown := -INF
	for frame in 180:
		var t := 50.0 + frame / 60.0
		while sent / 15.0 + 0.04 <= t - 50.0:
			firm.push(sent / 15.0, sent, 50.0 + sent / 15.0 + 0.04)
			sent += 1
		if sent == 0:
			continue
		firm.at(t)
		if frame > 30 and firm.shown() <= last_shown:
			stuck += 1
		last_shown = firm.shown()
	_equals(stuck, 0, "entre uma chegada e outra a tela não para")

	# Chegou tudo de uma vez: começa da primeira e alcança, no máximo ao dobro.
	var late := LiveBuffer.new()
	for i in 20:
		late.push(i / 15.0, i, 30.0)
	_equals(late.at(30.0)[0], 0, "começa da primeira amostra")
	late.at(30.5)
	var ran := late.shown()
	_check(ran > 0.5 and ran <= 1.0 + 0.001, "e anda mais rápido para alcançar (%.2f s em 0,5 s)" % ran)

	# A rede firma de novo: a espera desce aos poucos, sem salto.
	var calm := LiveBuffer.new()
	var jitter := [0.0, 0.25, 0.0, 0.25]
	for i in 20:
		calm.push(i / 15.0, i, 10.0 + i / 15.0 + jitter[i % 4])
	var high := calm.delay()
	for i in range(20, 120):
		var t := 10.0 + i / 15.0 + 0.04
		calm.push(i / 15.0, i, t)
		calm.at(t)
	_check(high > 0.25 and calm.delay() < high and calm.delay() >= LiveBuffer.MIN_DELAY, "a espera desce quando a rede firma (%.3f para %.3f)" % [high, calm.delay()])


func _test_chat_log() -> void:
	print("chat da partida")

	_equals(ChatLog.clean("  oi\n\ttudo   bem \u0007 "), "oi tudo bem", "quebras, tabs e controles viram um espaço só")
	_equals(ChatLog.clean("\u202Eabc\u2066d"), "abcd", "controles de direção do texto saem")
	_equals(ChatLog.clean("👍🏽 ok"), "👍🏽 ok", "emoji com tom de pele passa inteiro")
	_equals(ChatLog.clean("x".repeat(500)).length(), ChatLog.TEXT_LIMIT, "texto comprido é cortado no limite")
	_equals(ChatLog.clean(42), "", "número não é texto")
	_equals(ChatLog.clean(" \n\t "), "", "só espaço é nada")

	var emote := ChatLog.read(1, {"e": 2.0})
	_equals(emote.get("kind"), ChatLog.Kind.EMOTE, "emote pelo índice, como o JSON entrega (float)")
	_equals(emote.get("text"), ChatLog.EMOTES[2], "e vira o emoji")
	_equals(emote.get("seat"), 1, "com o assento de quem mandou")
	for bad in [99, -1, 1.5, "1", null, NAN]:
		_check(ChatLog.read(0, {"e": bad}).is_empty(), "emote %s fora da lista é descartado" % [bad])
		_check(ChatLog.read(0, {"q": bad}).is_empty(), "frase %s fora da lista é descartada" % [bad])
	_equals(ChatLog.read(0, {"q": 0}).get("text"), ChatLog.PHRASES[0], "frase pronta pelo índice")
	_check(ChatLog.read(0, {"s": "   "}).is_empty(), "texto vazio depois da limpeza é descartado")
	_check(ChatLog.read(0, {}).is_empty(), "mensagem sem nada é descartada")
	for body in [{"e": 3}, {"q": 1}, {"s": "olá"}]:
		var entry := ChatLog.read(0, body)
		_equals(ChatLog.read(0, ChatLog.wire(entry)), entry, "%s vai e volta igual" % [body])

	var chat := ChatLog.new()
	_check(not chat.say(0, {"e": 0}, 1000).is_empty(), "a primeira mensagem sai")
	_check(chat.say(0, {"e": 0}, 2000).is_empty(), "a segunda antes da espera não sai")
	_check(not chat.can_send(2499), "e a espera ainda vale 1 ms antes do fim")
	_check(not chat.say(0, {"e": 0}, 2500).is_empty(), "depois da espera sai")
	_check(chat.say(0, {"e": 99}, 9000).is_empty(), "emote inválido não sai")
	_check(not chat.say(0, {"e": 1}, 9000).is_empty(), "e não gasta a espera")

	chat = ChatLog.new()
	for i in ChatLog.BURST:
		_check(not chat.receive(1, {"e": 0}, i * 100).is_empty(), "rajada: mensagem %d aceita" % (i + 1))
	_check(chat.receive(1, {"e": 0}, 600).is_empty(), "passou do teto do assento: descartada")
	_check(not chat.receive(2, {"e": 0}, 600).is_empty(), "o teto é por assento")
	_check(not chat.receive(1, {"e": 0}, ChatLog.BURST_WINDOW_MS).is_empty(), "a janela passa e o assento volta")

	chat.mute(1)
	_check(chat.entries.all(func(entry: Dictionary) -> bool: return entry["seat"] != 1), "silenciar apaga o que o assento disse")
	_check(chat.receive(1, {"s": "oi"}, 99000).is_empty(), "e o que ele disser depois não entra")
	_check(chat.is_muted(1) and not chat.is_muted(2), "só ele fica calado")
	_check(not chat.receive(2, {"s": "oi"}, 99000).is_empty(), "os outros continuam")

	var cheer := ChatLog.read(ChatLog.AUDIENCE, {"e": 0, "n": "  Caio\n"})
	_equals(cheer.get("name"), "Caio", "da plateia vem o apelido, limpo")
	_equals(ChatLog.read(ChatLog.AUDIENCE, ChatLog.wire(cheer)), cheer, "e vai e volta com ele")
	_equals(
		ChatLog.read(ChatLog.AUDIENCE, {"e": 0, "n": "x".repeat(99)})["name"].length(),
		ChatLog.NAME_LIMIT,
		"com teto no tamanho"
	)
	_check(not ChatLog.read(1, {"e": 0, "n": "Caio"}).has("name"), "de assento o nome não vem da mensagem")

	chat = ChatLog.new()
	for i in ChatLog.HISTORY_LIMIT + 10:
		chat.receive(i % 4, {"s": "m%d" % i}, i * 2000)
	_equals(chat.entries.size(), ChatLog.HISTORY_LIMIT, "o histórico guarda as últimas %d" % ChatLog.HISTORY_LIMIT)
	_equals(chat.entries[0]["text"], "m10", "e descarta as mais antigas")


## Rodadas completas, que a faixa de contexto mostra nas cinco telas.
##
## O que se testa aqui é que cada jogo responde na **sua** unidade. A conta
## padrão é lances dividido por jogadores, e ela erraria feio nos dois jogos que
## não alternam estritamente: em Metrópole uma dupla nos dados devolve a vez a
## quem jogou, e no Ludo um 6 faz o mesmo. Metrópole tem contador próprio; o Ludo
## aceita o erro para baixo, e este teste registra que ele é conhecido.
func _test_rounds_played() -> void:
	print("rodadas completas")

	var chess := ChessRules.new()
	var state := chess.initial_state()
	_equals(chess.players(), 2, "xadrez se reveza entre dois")
	_equals(chess.rounds_played(state), 0, "partida nova não teve rodada nenhuma")
	state.ply = 1
	_equals(chess.rounds_played(state), 0, "um lance não fecha a volta")
	state.ply = 2
	_equals(chess.rounds_played(state), 1, "os dois lances fecham a primeira")
	state.ply = 21
	_equals(chess.rounds_played(state), 10, "e a rodada em curso não conta")

	var ludo := LudoRules.new()
	_equals(ludo.players(), LudoRules.PLAYERS, "o Ludo são quatro cantos")
	var ludo_state := ludo.initial_state()
	ludo_state.ply = 8
	_equals(ludo.rounds_played(ludo_state), 2, "quatro lances por volta")

	# Metrópole não deriva de `ply`: ela lê o contador que já usa para acabar a
	# partida por número de rodadas. É o mesmo número que o limite do menu compara,
	# e mostrar um diferente na faixa seria a tela discordando da regra que encerra
	# a partida na frente do jogador.
	var monopoly := MonopolyRules.new()
	monopoly.seats = 5
	var table := monopoly.initial_state()
	_equals(monopoly.players(), 5, "Metrópole se reveza entre quantos sentaram")
	_equals(monopoly.rounds_played(table), 0, "mesa nova, nenhuma rodada")
	table.ply = 40
	_equals(
		monopoly.rounds_played(table), 0,
		"e lances não viram rodadas: a dupla devolve a vez a quem jogou"
	)
	table.meta[MonopolyRules.ROUND] = 7
	_equals(monopoly.rounds_played(table), 7, "quem responde é o contador do jogo")


## Onde começou a partida que está em curso — a memória que faz o relógio da
## faixa sobreviver a uma queda.
##
## É o que separa "quanto tempo este nó existe" de "quanto tempo esta partida
## dura", e a diferença só aparece no caso que ninguém testa à mão: o aparelho que
## fechou o app no meio da partida e voltou pela mesma sala.
##
## Aqui e não junto do resto da faixa porque `Prefs` é estático e não depende de
## autoload nenhum. O `MatchStatus` depende, e por isso é testado no
## `scene_probe`.
func _test_match_clock() -> void:
	print("começo de partida guardado")

	var code := "PROBE1"
	var start := 1_700_000_000
	_equals(Prefs.match_start(code, start), start, "a primeira pergunta grava o começo")
	# O caso da reconexão: outro instante, a mesma sala. Quem volta tem de
	# reencontrar o relógio onde ele estava, e não em zero.
	_equals(
		Prefs.match_start(code, start + 600), start,
		"voltar para a mesma sala reencontra o começo original"
	)
	# Sala diferente é partida diferente, mesmo sem ninguém ter avisado nada.
	_equals(
		Prefs.match_start("PROBE2", start + 900), start + 900,
		"outra sala começa a contar agora"
	)
	# E a revanche: mesma sala, partida nova. Sem isto o relógio da segunda partida
	# abriria com o tempo da primeira.
	_equals(
		Prefs.restart_match("PROBE2", start + 1200), start + 1200,
		"a revanche zera o relógio sem trocar de sala"
	)
	_equals(
		Prefs.match_start("PROBE2", start + 9999), start + 1200,
		"e o novo começo é o que fica gravado"
	)

	# O arquivo é o de verdade, do aparelho de quem roda a suíte. Sala vazia é a
	# que `Game.begin_match()` nunca consulta — sem isto, uma partida real numa
	# sala chamada PROBE2 herdaria um relógio de 2023.
	Prefs.restart_match("", 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   %s" % label)
	else:
		_failures += 1
		printerr("  FAIL %s" % label)


func _equals(actual: Variant, expected: Variant, label: String) -> void:
	_check(actual == expected, "%s (esperado %s, obtido %s)" % [label, expected, actual])


# --- chess -------------------------------------------------------------------


func _perft(rules: ChessRules, state: MatchState, depth: int) -> int:
	var moves := rules.generate_moves(state)
	if depth <= 1:
		return moves.size()
	var total := 0
	for move in moves:
		var next := state.clone()
		rules.apply_move(next, move)
		total += _perft(rules, next, depth - 1)
	return total


func _test_chess_perft() -> void:
	print("chess perft")
	var rules := ChessRules.new()
	var state := rules.initial_state()
	_equals(_perft(rules, state, 1), 20, "perft(1)")
	_equals(_perft(rules, state, 2), 400, "perft(2)")
	_equals(_perft(rules, state, 3), 8902, "perft(3)")
	_equals(_perft(rules, state, 4), 197281, "perft(4)")

	# As duas posições de tortura clássicas. A inicial é mansa: nela quase nenhum
	# lance é ilegal, e um gerador que **nunca** conferisse a legalidade passaria
	# perft(4) com folga. Estas duas existem para isso não ser possível.
	#
	# Kiwipete — roque dos dois lados, peças pregadas, xeque, e um bocado de
	# lance pseudo-legal que deixa o rei em xeque.
	var kiwipete := _position(rules, {
		"a1": [Board.Side.WHITE, Board.Kind.ROOK],
		"e1": [Board.Side.WHITE, Board.Kind.KING],
		"h1": [Board.Side.WHITE, Board.Kind.ROOK],
		"a2": [Board.Side.WHITE, Board.Kind.PAWN],
		"b2": [Board.Side.WHITE, Board.Kind.PAWN],
		"c2": [Board.Side.WHITE, Board.Kind.PAWN],
		"d2": [Board.Side.WHITE, Board.Kind.BISHOP],
		"e2": [Board.Side.WHITE, Board.Kind.BISHOP],
		"f2": [Board.Side.WHITE, Board.Kind.PAWN],
		"g2": [Board.Side.WHITE, Board.Kind.PAWN],
		"h2": [Board.Side.WHITE, Board.Kind.PAWN],
		"c3": [Board.Side.WHITE, Board.Kind.KNIGHT],
		"f3": [Board.Side.WHITE, Board.Kind.QUEEN],
		"e4": [Board.Side.WHITE, Board.Kind.PAWN],
		"d5": [Board.Side.WHITE, Board.Kind.PAWN],
		"e5": [Board.Side.WHITE, Board.Kind.KNIGHT],
		"h3": [Board.Side.BLACK, Board.Kind.PAWN],
		"b4": [Board.Side.BLACK, Board.Kind.PAWN],
		"a6": [Board.Side.BLACK, Board.Kind.BISHOP],
		"b6": [Board.Side.BLACK, Board.Kind.KNIGHT],
		"e6": [Board.Side.BLACK, Board.Kind.PAWN],
		"f6": [Board.Side.BLACK, Board.Kind.KNIGHT],
		"g6": [Board.Side.BLACK, Board.Kind.PAWN],
		"a7": [Board.Side.BLACK, Board.Kind.PAWN],
		"c7": [Board.Side.BLACK, Board.Kind.PAWN],
		"d7": [Board.Side.BLACK, Board.Kind.PAWN],
		"e7": [Board.Side.BLACK, Board.Kind.QUEEN],
		"f7": [Board.Side.BLACK, Board.Kind.PAWN],
		"g7": [Board.Side.BLACK, Board.Kind.BISHOP],
		"a8": [Board.Side.BLACK, Board.Kind.ROOK],
		"e8": [Board.Side.BLACK, Board.Kind.KING],
		"h8": [Board.Side.BLACK, Board.Kind.ROOK],
	}, ChessRules.CASTLE_ALL)
	_equals(_perft(rules, kiwipete, 1), 48, "kiwipete(1)")
	_equals(_perft(rules, kiwipete, 2), 2039, "kiwipete(2)")
	_equals(_perft(rules, kiwipete, 3), 97862, "kiwipete(3)")

	# A terceira posição da lista clássica: poucas peças e fundo. É a que pega o
	# en passant que **descobre** xeque na quinta linha — o caso que todo atalho de
	# legalidade erra, porque a captura tira uma peça de uma casa em que o lance
	# não pousa.
	var endgame := _position(rules, {
		"a5": [Board.Side.WHITE, Board.Kind.KING],
		"b5": [Board.Side.WHITE, Board.Kind.PAWN],
		"b4": [Board.Side.WHITE, Board.Kind.ROOK],
		"e2": [Board.Side.WHITE, Board.Kind.PAWN],
		"g2": [Board.Side.WHITE, Board.Kind.PAWN],
		"c7": [Board.Side.BLACK, Board.Kind.PAWN],
		"d6": [Board.Side.BLACK, Board.Kind.PAWN],
		"h5": [Board.Side.BLACK, Board.Kind.ROOK],
		"f4": [Board.Side.BLACK, Board.Kind.PAWN],
		"h4": [Board.Side.BLACK, Board.Kind.KING],
	})
	_equals(_perft(rules, endgame, 1), 14, "final(1)")
	_equals(_perft(rules, endgame, 2), 191, "final(2)")
	_equals(_perft(rules, endgame, 3), 2812, "final(3)")
	_equals(_perft(rules, endgame, 4), 43238, "final(4)")


## O bot sem tempo nenhum: ele ainda tem de devolver um lance que **olhou**.
##
## Era o bug do passeio da torre. Quando nenhuma rodada de aprofundamento cabia no
## orçamento, a busca desistia e devolvia `moves[0]` — o primeiro lance que o
## gerador produz, que ninguém pontuou. O gerador varre o tabuleiro de a1 para
## h8, então esse lance é o da peça na casa mais baixa: depois do roque, a torre.
## O bot jogava `Tf1`, na vez seguinte `Te1`, e assim até uma captura mudar a
## lista — que é exatamente o sintoma relatado.
##
## A posição é a do relato: brancas rocaram, nada pendurado, e o primeiro lance
## gerado é o da torre. Um milissegundo de orçamento garante que nenhuma rodada
## termine, então o que sai aqui é só o caminho de emergência.
func _test_bot_starved() -> void:
	print("bot sem tempo")
	var rules := ChessRules.new()
	var state := rules.initial_state()
	for step in [
		["e2", "e4"], ["e7", "e5"], ["g1", "f3"], ["b8", "c6"],
		["f1", "c4"], ["f8", "c5"], ["e1", "g1"], ["g8", "f6"],
		["b1", "c3"], ["c5", "d6"],
	]:
		var move := _find(rules, state, step[0], step[1])
		if move == null:
			_check(false, "abertura %s-%s indisponível" % step)
			return
		rules.apply_move(state, move)

	var first := rules.generate_moves(state)[0]
	_equals(
		rules.notation(state, first), "Tb1",
		"o primeiro lance do gerador continua sendo o da torre"
	)

	var bot := Bot.new()
	bot._engine_failed = true  # o teste é da busca própria
	bot.think(&"chess", state, 0, 1)
	var chosen: Move = null
	while chosen == null:
		chosen = bot.take_move()
	_check(
		not chosen.same_as(first),
		"com um milissegundo, o bot não devolve o lance que ninguém olhou (devolveu %s)"
			% rules.notation(state, chosen)
	)


func _test_chess_special_moves() -> void:
	print("chess lances especiais")
	var rules := ChessRules.new()

	# Empty board except the white king, both rooks and the black king.
	var state := MatchState.new()
	state.set_piece(4, Board.piece(Board.Side.WHITE, Board.Kind.KING))
	state.set_piece(0, Board.piece(Board.Side.WHITE, Board.Kind.ROOK))
	state.set_piece(7, Board.piece(Board.Side.WHITE, Board.Kind.ROOK))
	state.set_piece(60, Board.piece(Board.Side.BLACK, Board.Kind.KING))
	state.meta = {"castle": ChessRules.CASTLE_ALL, "ep": Board.NO_SQUARE, "halfmove": 0}
	var castles := 0
	for move in rules.generate_moves(state):
		if move.tags.has("castle"):
			castles += 1
	_equals(castles, 2, "roque dos dois lados disponível")

	# Fool's mate: 1. f3 e5 2. g4 Qh4#
	var game := rules.initial_state()
	for path in [[13, 21], [52, 36], [14, 30], [59, 31]]:
		var chosen: Move = null
		for move in rules.generate_moves(game):
			if move.from_square() == path[0] and move.to_square() == path[1]:
				chosen = move
				break
		if chosen == null:
			_check(false, "lance %s-%s disponível" % [Board.square_name(path[0]), Board.square_name(path[1])])
			return
		rules.apply_move(game, chosen)
	_equals(rules.outcome(game), Ruleset.Outcome.BLACK_WINS, "mate do pastor invertido (fool's mate)")

	# White pawn on the 7th rank offers four promotions.
	var promo := MatchState.new()
	promo.set_piece(Board.square(0, 6), Board.piece(Board.Side.WHITE, Board.Kind.PAWN))
	promo.set_piece(Board.square(4, 0), Board.piece(Board.Side.WHITE, Board.Kind.KING))
	promo.set_piece(Board.square(4, 7), Board.piece(Board.Side.BLACK, Board.Kind.KING))
	promo.meta = {"castle": 0, "ep": Board.NO_SQUARE, "halfmove": 0}
	var promotions := 0
	for move in rules.generate_moves(promo):
		if move.promotion != Board.Kind.EMPTY:
			promotions += 1
	_equals(promotions, 4, "quatro opções de promoção")


## Notação é escrita uma vez e lida a partida inteira: um erro aqui não trava
## nada, só produz um histórico que descreve outra partida. Cada caso abaixo é
## uma regra da norma que só aparece numa posição específica.
func _test_chess_notation() -> void:
	print("xadrez notação")
	var rules := ChessRules.new()

	var opening := rules.initial_state()
	_equals(_notate(rules, opening, "e2", "e4"), "e4", "peão sem letra")
	_equals(_notate(rules, opening, "g1", "f3"), "Cf3", "cavalo em português")

	# Peão de e4 come em d5: a coluna de origem é o que distingue de "cxd5".
	var capture := _position(rules, {
		"e1": [Board.Side.WHITE, Board.Kind.KING],
		"e4": [Board.Side.WHITE, Board.Kind.PAWN],
		"c4": [Board.Side.WHITE, Board.Kind.PAWN],
		"d5": [Board.Side.BLACK, Board.Kind.PAWN],
		"e8": [Board.Side.BLACK, Board.Kind.KING],
	})
	_equals(_notate(rules, capture, "e4", "d5"), "exd5", "captura de peão leva a coluna")

	# Dois cavalos alcançam d2: b1 e f3. Colunas diferentes, então basta a coluna.
	var two_knights := _position(rules, {
		"e1": [Board.Side.WHITE, Board.Kind.KING],
		"b1": [Board.Side.WHITE, Board.Kind.KNIGHT],
		"f3": [Board.Side.WHITE, Board.Kind.KNIGHT],
		"e8": [Board.Side.BLACK, Board.Kind.KING],
	})
	_equals(_notate(rules, two_knights, "b1", "d2"), "Cbd2", "desambiguação pela coluna")

	# Mesma coluna (d1 e d5 para d3): aí a coluna não resolve e entra a linha.
	var same_file := _position(rules, {
		"e1": [Board.Side.WHITE, Board.Kind.KING],
		"d1": [Board.Side.WHITE, Board.Kind.ROOK],
		"d5": [Board.Side.WHITE, Board.Kind.ROOK],
		"e8": [Board.Side.BLACK, Board.Kind.KING],
	})
	_equals(_notate(rules, same_file, "d1", "d3"), "T1d3", "desambiguação pela linha")

	var castle := _position(rules, {
		"e1": [Board.Side.WHITE, Board.Kind.KING],
		"a1": [Board.Side.WHITE, Board.Kind.ROOK],
		"h1": [Board.Side.WHITE, Board.Kind.ROOK],
		"e8": [Board.Side.BLACK, Board.Kind.KING],
	}, ChessRules.CASTLE_ALL)
	_equals(_notate(rules, castle, "e1", "g1"), "O-O", "roque pequeno")
	_equals(_notate(rules, castle, "e1", "c1"), "O-O-O", "roque grande")

	# Peão em a7 promove em a8 e a dama nova dá xeque no rei em c8.
	var promotion := _position(rules, {
		"e1": [Board.Side.WHITE, Board.Kind.KING],
		"a7": [Board.Side.WHITE, Board.Kind.PAWN],
		"c8": [Board.Side.BLACK, Board.Kind.KING],
	})
	_equals(_notate(rules, promotion, "a7", "a8"), "a8=D+", "promoção com xeque")

	# Mate do corredor: a torre toma a oitava linha inteira e o rei preto está
	# preso atrás dos próprios peões.
	var mate := _position(rules, {
		"e1": [Board.Side.WHITE, Board.Kind.KING],
		"a1": [Board.Side.WHITE, Board.Kind.ROOK],
		"g8": [Board.Side.BLACK, Board.Kind.KING],
		"f7": [Board.Side.BLACK, Board.Kind.PAWN],
		"g7": [Board.Side.BLACK, Board.Kind.PAWN],
		"h7": [Board.Side.BLACK, Board.Kind.PAWN],
	})
	_equals(_notate(rules, mate, "a1", "a8"), "Ta8#", "mate marcado com #")


func _test_checkers_notation() -> void:
	print("damas notação")
	var rules := CheckersRules.new()

	var quiet := rules.initial_state()
	_equals(_notate(rules, quiet, "c3", "d4"), "c3-d4", "lance simples com hífen")

	# Uma pedra branca em c3 come duas pretas, em d4 e f6.
	var jump := MatchState.new()
	jump.set_piece(_sq("c3"), Board.piece(Board.Side.WHITE, Board.Kind.MAN))
	jump.set_piece(_sq("d4"), Board.piece(Board.Side.BLACK, Board.Kind.MAN))
	jump.set_piece(_sq("f6"), Board.piece(Board.Side.BLACK, Board.Kind.MAN))
	jump.side_to_move = Board.Side.WHITE
	jump.meta = {"idle": 0}
	var sequence := _find(rules, jump, "c3", "g7")
	_check(sequence != null, "sequência de duas capturas existe")
	if sequence != null:
		_equals(rules.notation(jump, sequence), "c3xe5xg7", "cada salto aparece na notação")

	# Pedra a um passo da última linha: a promoção entra no fim da notação.
	var promote := MatchState.new()
	promote.set_piece(_sq("c7"), Board.piece(Board.Side.WHITE, Board.Kind.MAN))
	promote.set_piece(_sq("a1"), Board.piece(Board.Side.BLACK, Board.Kind.MAN))
	promote.side_to_move = Board.Side.WHITE
	promote.meta = {"idle": 0}
	_equals(_notate(rules, promote, "c7", "d8"), "c7-d8=D", "promoção marcada")


## Notação do lance `from`-`to` na posição dada, ou uma mensagem de falha se o
## lance não existir — assim um teste que erra a posição diz isso, em vez de
## comparar contra uma string vazia e parecer um bug de notação.
func _test_openings() -> void:
	print("guia de aberturas")
	var rules := ChessRules.new()
	for line: Dictionary in Openings.LINES:
		var state := rules.initial_state()
		var legal := true
		for uci in Openings.moves_of(line):
			var move := rules.move_from_uci(state, uci)
			if move == null:
				legal = false
				break
			rules.apply_move(state, move)
		_check(legal, "%s: todos os lances são legais" % line["name"])
	var italian := PackedStringArray("e2e4 e7e5 g1f3 b8c6 f1c4 f8c5 c2c3 g8f6 d2d3 e8g8".split(" "))
	_equals(Openings.name_for(italian), "Italiana", "nome da linha percorrida")
	_equals(Openings.name_for(italian.slice(0, 6)), "Italiana", "linha pela metade já tem nome")
	_equals(Openings.name_for(italian.slice(0, 4)), "", "lances que servem a várias, nenhum")
	_equals(Openings.name_for(PackedStringArray(["e2e4", "c7c5", "b1c3"])), "Siciliana (Najdorf)", "e segue o nome depois de sair da linha")
	_equals(Openings.name_for(PackedStringArray("e2e4 e7e5 g1f3 b8c6 f1c4 g8f6".split(" "))), "Dois Cavalos", "a mais longa que casa")
	var line := Openings.moves_of(Openings.LINES[0])
	_equals(Openings.next_in(line, PackedStringArray(["e2e4"])), "e7e5", "próximo lance da linha")
	_equals(Openings.next_in(line, PackedStringArray(["d2d4"])), "", "fora da linha, nada")
	_equals(Openings.next_in(line, line), "", "linha acabou, nada")
	_equals(Openings.san(PackedStringArray(["e2e4", "e7e5", "g1f3"])), "1.e4 e5 2.Cf3", "notação da linha")


func _test_chess_uci() -> void:
	print("xadrez FEN/UCI")
	var rules := ChessRules.new()
	var state := rules.initial_state()
	_equals(rules.fen(state), "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1", "FEN inicial")

	# e4 marca en passant em e3 e passa a vez; Cf6 mexe no relógio dos 50 lances.
	for text in ["e2e4", "g8f6"]:
		rules.apply_move(state, rules.move_from_uci(state, text))
	_equals(rules.fen(state), "rnbqkb1r/pppppppp/5n2/8/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 1 2", "FEN depois de e4 Cf6")
	rules.apply_move(state, rules.move_from_uci(state, "e4e5"))
	rules.apply_move(state, rules.move_from_uci(state, "d7d5"))
	_check(rules.fen(state).contains(" w KQkq d6 0 3"), "FEN com casa de en passant")

	var ep := rules.move_from_uci(state, "e5d6")
	_check(ep != null and ep.tags.has("en_passant"), "UCI acha o en passant")
	_check(rules.move_from_uci(state, "e5e7") == null, "UCI recusa lance ilegal")

	var castle := _position(rules, {
		"e1": [Board.Side.WHITE, Board.Kind.KING],
		"h1": [Board.Side.WHITE, Board.Kind.ROOK],
		"e8": [Board.Side.BLACK, Board.Kind.KING],
	}, ChessRules.CASTLE_WK)
	var short := rules.move_from_uci(castle, "e1g1")
	_check(short != null and short.tags.get("castle") == "king", "UCI e1g1 é o roque")
	_check(rules.fen(castle).contains(" w K - "), "FEN só com o roque que resta")

	var promotion := _position(rules, {
		"e1": [Board.Side.WHITE, Board.Kind.KING],
		"a7": [Board.Side.WHITE, Board.Kind.PAWN],
		"h8": [Board.Side.BLACK, Board.Kind.KING],
	})
	for text in ["a7a8q", "a7a8n"]:
		var move := rules.move_from_uci(promotion, text)
		_equals(rules.uci(move) if move != null else "<nulo>", text, "promoção ida e volta " + text)
	_check(rules.move_from_uci(promotion, "a7a8") == null, "promoção sem peça é recusada")

	# A partida inteira, como o worker do servidor recebe: en passant (e5d6),
	# roque (e1g1) e promoção com captura dos dois lados (b2a1q, c7b8q).
	var line := "e2e4 a7a6 e4e5 d7d5 e5d6 a6a5 d6c7 a5a4 g1f3 a4a3 f1e2 a3b2 e1g1 b2a1q c7b8q"
	var game := rules.initial_state()
	for text in line.split(" "):
		var move := rules.move_from_uci(game, text)
		_check(move != null, "lance legal na partida de teste: " + text)
		if move == null:
			return
		rules.apply_move(game, move)
	_equals(rules.uci_line(game.history), line, "partida inteira em UCI")
	_equals(rules.uci_line([]), "", "partida vazia, texto vazio")

	var body := AccountLib.review_body({
		"at": 1700000000, "moves": game.history, "side": Board.Side.BLACK,
		"hotseat": false, "against": "Contra o bot (%s)" % "x".repeat(80),
	}, "conta123")
	_equals(body["moves"], line, "pedido de revisão leva os lances em UCI")
	_equals(body["side"], "black", "e o lado do dono")
	_equals(body["played_at"], 1700000000, "e quando foi jogada")
	_equals(body["owner"], "conta123", "e de quem é")
	_equals((body["against"] as String).length(), 60, "rótulo cortado no tamanho do servidor")


func _test_review_rules() -> void:
	print("review — classificação")
	_equals(GameReview.expected([1000, 0, 0]), 100.0, "mate é 100%")
	_equals(GameReview.expected([0, 1000, 0]), 50.0, "empate seco é 50%")
	_equals(GameReview.classify(60.0, 20.0, true), GameReview.Verdict.BEST, "lance do motor é o melhor, custe o que custar")
	_equals(GameReview.classify(60.0, 55.0, false), GameReview.Verdict.GOOD, "perder 5 pontos é bom lance")
	_equals(GameReview.classify(60.0, 50.0, false), GameReview.Verdict.INACCURACY, "10 pontos é imprecisão")
	_equals(GameReview.classify(60.0, 40.0, false), GameReview.Verdict.MISTAKE, "20 pontos é erro")
	_equals(GameReview.classify(60.0, 30.0, false), GameReview.Verdict.BLUNDER, "30 pontos é erro grave")
	_check(GameReview.missed_mate(2, 0, false), "havia mate em 2 e sumiu: mate perdido")
	_check(not GameReview.missed_mate(2, -2, false), "mate só ficou mais longo: não perdeu")
	_check(not GameReview.missed_mate(1, 0, true), "deu o mate: não perdeu")
	_check(not GameReview.missed_mate(0, 0, false), "sem mate antes: nada a perder")
	_check(GameReview.keeps_mate(-3, false), "desafio: mate mais longo também vale")
	_check(GameReview.keeps_mate(0, true), "desafio: dar o mate vale")
	_check(not GameReview.keeps_mate(0, false), "desafio: sem mate na mesa, errou")
	_check(not GameReview.keeps_mate(2, false), "desafio: mate virou do adversário, errou")
	_check(GameReview.holds(60.0, 55.0), "desafio: perder 5 pontos ainda segura")
	_check(not GameReview.holds(60.0, 45.0), "desafio: perder 15 não segura")


## Entradas de mentira, só com o que a curva lê: a nota de quem jogou, antes
## (`score`) e depois (`after`), e de que lado ele estava.
func _test_review_curve() -> void:
	print("review — curva de vantagem")
	_equals(GameReview.white_curve([]), [], "sem análise, sem curva")
	var white := Board.Side.WHITE
	var black := Board.Side.BLACK
	var entries := [
		{"side": white, "score": 52.0, "after": 51.0},
		{"side": black, "score": 49.0, "after": 70.0},
		{"side": white, "score": 30.0, "after": 100.0},
	]
	var curve := GameReview.white_curve(entries)
	_equals(curve.size(), 4, "um ponto por posição: a inicial e uma depois de cada lance")
	_equals(curve[0], 52.0, "começa na nota das brancas antes do primeiro lance")
	_equals(curve[2], 30.0, "lance das pretas vira: 70 para elas é 30 para as brancas")
	_equals(curve[3], 100.0, "mate das brancas termina em 100")
	var mated := GameReview.white_curve([{"side": black, "score": 60.0, "after": 100.0}])
	_equals(mated[1], 0.0, "mate das pretas termina em 0")


func _test_review_accuracy() -> void:
	print("review — precisão")
	_equals(GameReview.move_accuracy(50.0, 50.0), 100.0, "lance que não perde nada vale 100")
	_equals(GameReview.move_accuracy(40.0, 60.0), 100.0, "lance que melhora também")
	var blunder := GameReview.move_accuracy(60.0, 30.0)
	_check(blunder > 20.0 and blunder < 30.0, "perder 30 pontos deixa perto de 25 (%.1f)" % blunder)
	var white := Board.Side.WHITE
	var black := Board.Side.BLACK
	var entries := [
		{"side": white, "score": 52.0, "after": 52.0},
		{"side": black, "score": 48.0, "after": 47.0},
		{"side": white, "score": 53.0, "after": 53.0},
		{"side": black, "score": 47.0, "after": 10.0},
	]
	_check(GameReview.accuracy(entries, white) > 99.0, "brancas sem erro: perto de 100")
	var black_accuracy := GameReview.accuracy(entries, black)
	_check(black_accuracy > 10.0 and black_accuracy < 60.0, "um erro grave derruba as pretas (%.1f)" % black_accuracy)
	_equals(GameReview.accuracy([], white), -1.0, "quem não jogou não tem nota")


## A análise do servidor no lugar do motor. As posições são as que o worker da
## Pi devolveu em 2026-11-12 (200 mil nós, PV tirada) para o mate do pastor que
## não aconteceu, a mesma partida do `stockfish_probe`. Não precisa do motor.
const SERVER_MISSED_MATE := '[{"best":"e2e4","mate":0,"wdl":[60,935,5]},{"best":"e7e5","mate":0,"wdl":[4,920,76]},{"best":"g1f3","mate":0,"wdl":[50,943,7]},{"best":"g8f6","mate":0,"wdl":[18,963,19]},{"best":"g1f3","mate":0,"wdl":[28,960,12]},{"best":"g7g6","mate":0,"wdl":[52,942,6]},{"best":"h5f7","mate":1,"wdl":[1000,0,0]},{"best":"f6h5","mate":0,"wdl":[1000,0,0]}]'


func _test_review_server() -> void:
	print("review — análise do servidor")
	var rules := ChessRules.new()
	var state := rules.initial_state()
	for text in ["e2e4", "e7e5", "f1c4", "b8c6", "d1h5", "g8f6", "d2d3"]:
		rules.apply_move(state, rules.move_from_uci(state, text))
	var lines: Array = JSON.parse_string(SERVER_MISSED_MATE)
	var review := GameReview.new()
	var entries := review.analyse(state.history, lines)
	_equals(entries.size(), 7, "uma entrada por lance, sem subir o motor")
	_equals(review.progress, 7, "e o progresso chega ao fim")
	if entries.size() == 7:
		_equals(entries[5]["verdict"], GameReview.Verdict.BLUNDER, "3...Cf6 é erro grave")
		_check(entries[6]["missed_mate"], "4.d3 deixa o mate passar")
		_equals(entries[6]["best_san"], "Dxf7#", "o melhor era Dxf7#")
		_equals(entries[6]["mate"], 1, "mate em 1, inteiro mesmo vindo do JSON")
		_check(not entries[4]["missed_mate"], "lance sem mate na mesa não é mate perdido")
	_equals(GameReview.new().analyse(state.history, lines.slice(0, 4)).size(), 3, "análise mais curta que a partida para onde acaba")

	var done := {"status": "done", "analysis": lines}
	var source := GameReview.Source
	_equals(GameReview.server_step(done, false, 0.0), source.SERVER, "pronta: usa a do servidor")
	_equals(GameReview.server_step({"status": "done", "analysis": []}, false, 0.0), source.LOCAL, "pronta mas vazia: motor do aparelho")
	_equals(GameReview.server_step({"status": "", "analysis": []}, false, 10.0), source.WAIT, "pendente: espera")
	_equals(GameReview.server_step({"status": "", "analysis": []}, false, GameReview.SERVER_WAIT_S), source.LOCAL, "pendente além do teto: motor do aparelho")
	_equals(GameReview.server_step({"status": "failed", "analysis": []}, false, 0.0), source.LOCAL, "falhou no servidor: motor do aparelho")
	_equals(GameReview.server_step({"status": "missing", "analysis": []}, true, 0.0), source.WAIT, "ainda subindo: espera")
	_equals(GameReview.server_step({"status": "missing", "analysis": []}, false, 0.0), source.LOCAL, "não subiu e não vai subir: motor do aparelho")
	_equals(GameReview.server_step({}, true, 0.0), source.LOCAL, "sem conta ou sem rede: motor do aparelho")


func _notate(rules: Ruleset, state: MatchState, from: String, to: String) -> String:
	var move := _find(rules, state, from, to)
	if move == null:
		return "<lance %s-%s indisponível>" % [from, to]
	return rules.notation(state, move)


func _find(rules: Ruleset, state: MatchState, from: String, to: String) -> Move:
	for move in rules.generate_moves(state):
		if move.from_square() == _sq(from) and move.to_square() == _sq(to):
			return move
	return null


func _position(rules: ChessRules, pieces: Dictionary, castle: int = 0) -> MatchState:
	var state := rules.initial_state()
	state.squares = Board.empty_squares()
	for name in pieces:
		var entry: Array = pieces[name]
		state.set_piece(_sq(name), Board.piece(entry[0], entry[1]))
	state.side_to_move = Board.Side.WHITE
	state.meta = {"castle": castle, "ep": Board.NO_SQUARE, "halfmove": 0}
	return state


static func _sq(name: String) -> int:
	return Board.square(name.unicode_at(0) - "a".unicode_at(0), int(name.substr(1)) - 1)


## Empates que dependem da partida e não só da posição: repetição, posição morta
## e o tempo pela norma (perde no tempo só quem o outro ainda pode dar mate).
func _test_chess_draws() -> void:
	print("xadrez empates")
	var rules := ChessRules.new()
	var state := rules.initial_state()
	# O estado vai como argumento: o lambda captura o valor da variável quando
	# nasce, e trocar `state` depois deixaria ele jogando no tabuleiro antigo.
	var play := func(board: MatchState, texts: Array) -> void:
		for text in texts:
			rules.apply_move(board, rules.move_from_uci(board, text))
	var shuffle := ["g1f3", "g8f6", "f3g1", "f6g8"]
	play.call(state, shuffle)
	_equals(rules.repetitions(state), 2, "a posição inicial voltou uma vez")
	_equals(rules.outcome(state), Ruleset.Outcome.ONGOING, "duas vezes ainda não é empate")
	play.call(state, shuffle)
	_equals(rules.repetitions(state), 3, "e voltou de novo")
	_equals(rules.outcome(state), Ruleset.Outcome.DRAW, "três vezes é empate")
	_equals(rules.draw_reason(state), "repetição", "pelo motivo certo")

	state = rules.initial_state()
	play.call(state, shuffle)
	play.call(state, ["e2e4"])
	_equals(state.ply, 5, "o lance de peão foi jogado")
	_equals(rules.repetitions(state), 1, "lance de peão recomeça a contagem")
	_equals((state.meta["seen"] as PackedInt64Array).size(), 1, "e esquece as posições de antes")
	var copy := state.clone()
	rules.apply_move(copy, rules.move_from_uci(copy, "g8f6"))
	_equals((state.meta["seen"] as PackedInt64Array).size(), 1, "o clone não mexe nas posições do original")

	var lay := func(pieces: Dictionary) -> MatchState:
		var board := MatchState.new()
		board.meta = {"castle": 0, "ep": Board.NO_SQUARE, "halfmove": 0}
		for square: String in pieces:
			var spec: Array = pieces[square]
			board.set_piece(_sq(square), Board.piece(spec[0], spec[1]))
		return board
	var W := Board.Side.WHITE
	var B := Board.Side.BLACK
	var K := Board.Kind.KING
	var same: MatchState = lay.call({"e1": [W, K], "e8": [B, K], "c1": [W, Board.Kind.BISHOP], "f8": [B, Board.Kind.BISHOP]})
	_equals(rules.draw_reason(same), "material insuficiente", "bispos da mesma cor não dão mate")
	var other: MatchState = lay.call({"e1": [W, K], "e8": [B, K], "c1": [W, Board.Kind.BISHOP], "c8": [B, Board.Kind.BISHOP]})
	_equals(rules.draw_reason(other), "", "bispos de cores diferentes ainda dão")
	var lone: MatchState = lay.call({"e1": [W, K], "e8": [B, K], "b1": [W, Board.Kind.KNIGHT]})
	_equals(rules.draw_reason(lone), "material insuficiente", "cavalo sozinho não dá mate")

	var bishop_pawn: MatchState = lay.call({"e1": [W, K], "e8": [B, K], "c1": [W, Board.Kind.BISHOP], "a7": [B, Board.Kind.PAWN]})
	_check(rules.can_mate(bishop_pawn, W), "no tempo, bispo contra peão ainda pode dar mate")
	_check(not rules.can_mate(lone, W), "cavalo contra rei sozinho não pode")
	var two_knights: MatchState = lay.call({"e1": [W, K], "e8": [B, K], "b1": [W, Board.Kind.KNIGHT], "g1": [W, Board.Kind.KNIGHT]})
	_check(rules.can_mate(two_knights, W), "dois cavalos podem")
	var bishop_rook: MatchState = lay.call({"e1": [W, K], "e8": [B, K], "c1": [W, Board.Kind.BISHOP], "h8": [B, Board.Kind.ROOK]})
	_check(rules.can_mate(bishop_rook, W), "bispo contra torre pode, a torre bloqueia")
	_check(not rules.can_mate(same, W), "bispo contra bispo da mesma cor não pode")


# --- checkers ----------------------------------------------------------------


func _test_checkers_opening() -> void:
	print("damas abertura")
	var rules := CheckersRules.new()
	var state := rules.initial_state()
	_equals(state.count_pieces(Board.Side.WHITE), 12, "12 pedras brancas")
	_equals(state.count_pieces(Board.Side.BLACK), 12, "12 pedras pretas")
	_equals(rules.generate_moves(state).size(), 7, "7 lances iniciais")


func _test_checkers_capture_routes() -> void:
	print("damas rotas de captura")
	var rules := CheckersRules.new()
	var state := MatchState.new()
	state.meta = {"idle": 0}
	state.set_piece(Board.square(2, 2), Board.piece(Board.Side.WHITE, Board.Kind.MAN))
	# Uma rota come duas peças, a outra uma.
	state.set_piece(Board.square(3, 3), Board.piece(Board.Side.BLACK, Board.Kind.MAN))
	state.set_piece(Board.square(5, 5), Board.piece(Board.Side.BLACK, Board.Kind.MAN))
	state.set_piece(Board.square(1, 3), Board.piece(Board.Side.BLACK, Board.Kind.MAN))

	var moves := rules.generate_moves(state)
	_equals(moves.size(), 1, "lei da maioria: só a rota que come mais é legal")
	if moves.is_empty():
		return
	_equals(moves[0].captured.size(), 2, "e ela come duas")
	_equals(moves[0].to_square(), Board.square(6, 6), "sequência de duas capturas termina em g7")


func _test_checkers_mandatory_capture() -> void:
	print("damas captura obrigatória")
	var rules := CheckersRules.new()
	var state := MatchState.new()
	state.meta = {"idle": 0}
	# A pedra de c3 captura em d4; a de g3 não tem nada a ver com isso e, com
	# captura na mesa, não pode andar.
	state.set_piece(Board.square(2, 2), Board.piece(Board.Side.WHITE, Board.Kind.MAN))
	state.set_piece(Board.square(6, 2), Board.piece(Board.Side.WHITE, Board.Kind.MAN))
	state.set_piece(Board.square(3, 3), Board.piece(Board.Side.BLACK, Board.Kind.MAN))

	var moves := rules.generate_moves(state)
	_equals(moves.size(), 1, "com captura na mesa, só ela é lance")
	if not moves.is_empty():
		_check(moves[0].is_capture(), "e o lance é a captura")

	# Sem captura, as duas pedras andam.
	state.set_piece(Board.square(3, 3), 0)
	state.set_piece(Board.square(3, 6), Board.piece(Board.Side.BLACK, Board.Kind.MAN))
	_equals(rules.generate_moves(state).size(), 4, "sem captura, os lances simples voltam")


func _test_checkers_promotion() -> void:
	print("damas promoção")
	var rules := CheckersRules.new()
	var state := MatchState.new()
	state.meta = {"idle": 0}
	state.set_piece(Board.square(2, 6), Board.piece(Board.Side.WHITE, Board.Kind.MAN))
	state.set_piece(Board.square(0, 0), Board.piece(Board.Side.BLACK, Board.Kind.MAN))

	var promoted := false
	for move in rules.generate_moves(state):
		if move.promotion == Board.Kind.DAME:
			rules.apply_move(state, move)
			promoted = Board.kind_of(state.piece_at(move.to_square())) == Board.Kind.DAME
			break
	_check(promoted, "pedra na última linha vira dama")


# --- pairing -----------------------------------------------------------------


## Texto literal, e não o payload de pareamento: o que está sendo verificado é o
## codificador, e as posições conferidas abaixo dependem do tamanho da matriz.
## Amarrar isso ao formato do payload faz um teste de QR quebrar quando o
## pareamento muda de ideia — foi o que aconteceu quando o payload encolheu de
## sete campos para dois.
const QR_SAMPLE := "XDM3|chess|192.168.0.10|8909|ABC123||"


## O bot é testado por resultado, e não por linha: qual lance ele escolhe numa
## posição em que só existe uma resposta certa. É o único teste que sobrevive a
## mexer na avaliação ou na profundidade — e é justamente aí que se mexe.
##
## Roda no nível difícil, sem deslize: os níveis fracos erram de propósito, e um
## teste que os usasse falharia metade das vezes por projeto.
const HARD := 2


func _test_bot_chess() -> void:
	print("bot — xadrez")
	var rules := ChessRules.new()

	# Mate em 1. Rei preto em h8 sufocado pelos próprios peões, torre branca
	# entrando em a8. Se a busca não enxerga o mate, ela não enxerga nada.
	var mate := _position(rules, {
		"a1": [Board.Side.WHITE, Board.Kind.ROOK],
		"e1": [Board.Side.WHITE, Board.Kind.KING],
		"b2": [Board.Side.WHITE, Board.Kind.QUEEN],
		"h8": [Board.Side.BLACK, Board.Kind.KING],
		"g7": [Board.Side.BLACK, Board.Kind.PAWN],
		"h7": [Board.Side.BLACK, Board.Kind.PAWN],
	})
	# Conferido pelo resultado, e não pelo lance: a posição tem dois mates (Ta8 e
	# Db8), os dois certos. Um teste que exigisse um deles reprovaria o bot por
	# ter escolhido o outro.
	var mate_move := _bot_choice(&"chess", mate, HARD)
	var mated := mate.clone()
	rules.apply_move(mated, mate_move)
	_equals(
		rules.outcome(mated), Ruleset.Outcome.WHITE_WINS,
		"acha o mate em um (jogou %s)" % _path(mate_move)
	)

	# Peça de graça: dama preta indefesa ao alcance da torre. Um bot que não
	# come isso está com a avaliação ou a busca desligada.
	var hanging := _position(rules, {
		"a1": [Board.Side.WHITE, Board.Kind.ROOK],
		"e1": [Board.Side.WHITE, Board.Kind.KING],
		"a5": [Board.Side.BLACK, Board.Kind.QUEEN],
		"h8": [Board.Side.BLACK, Board.Kind.KING],
	})
	_equals(_bot_move(&"chess", rules, hanging, HARD), "a1-a5", "come a peça de graça")

	# A recaptura é o que a busca de sossego existe para ver: a torre pode comer
	# o peão em a5, mas o peão em b6 recaptura e a troca é péssima. Sem
	# quiescência o bot conta o peão ganho e para de olhar.
	var poisoned := _position(rules, {
		"a1": [Board.Side.WHITE, Board.Kind.ROOK],
		"e1": [Board.Side.WHITE, Board.Kind.KING],
		"a5": [Board.Side.BLACK, Board.Kind.PAWN],
		"b6": [Board.Side.BLACK, Board.Kind.PAWN],
		"h8": [Board.Side.BLACK, Board.Kind.KING],
	})
	var careful := _bot_move(&"chess", rules, poisoned, HARD)
	_check(careful != "a1-a5", "não come o peão envenenado (escolheu %s)" % careful)

	# Da posição inicial, qualquer lance serve — mas tem de ser um lance legal, e
	# tem de sair antes de o jogador desistir de esperar.
	var start := rules.initial_state()
	var opening := _bot_move(&"chess", rules, start, 1)
	_check(not opening.is_empty(), "responde na posição inicial (%s)" % opening)


func _test_bot_checkers() -> void:
	print("bot — damas")
	var rules := CheckersRules.new()

	# Captura dupla contra simples: o material decide sozinho, sem nenhuma regra
	# de damas escrita na busca.
	var state := MatchState.new()
	state.set_piece(_sq("c3"), Board.piece(Board.Side.WHITE, Board.Kind.MAN))
	state.set_piece(_sq("g1"), Board.piece(Board.Side.WHITE, Board.Kind.MAN))
	state.set_piece(_sq("d4"), Board.piece(Board.Side.BLACK, Board.Kind.MAN))
	state.set_piece(_sq("f6"), Board.piece(Board.Side.BLACK, Board.Kind.MAN))
	state.set_piece(_sq("h4"), Board.piece(Board.Side.BLACK, Board.Kind.MAN))
	state.side_to_move = Board.Side.WHITE
	state.meta = {"idle": 0}
	_equals(_bot_move(&"checkers", rules, state, HARD), "c3-e5-g7", "prefere a captura dupla")

	# Promoção: pedra a um passo da última linha, sem captura à vista. Virar dama
	# é o maior ganho do tabuleiro, e a avaliação tem de dizer isso.
	var promoting := MatchState.new()
	promoting.set_piece(_sq("b7"), Board.piece(Board.Side.WHITE, Board.Kind.MAN))
	promoting.set_piece(_sq("a1"), Board.piece(Board.Side.WHITE, Board.Kind.MAN))
	promoting.set_piece(_sq("h8"), Board.piece(Board.Side.BLACK, Board.Kind.MAN))
	promoting.side_to_move = Board.Side.WHITE
	promoting.meta = {"idle": 0}
	var chosen := _bot_move(&"checkers", rules, promoting, HARD)
	_check(chosen.begins_with("b7-"), "empurra a pedra que promove (escolheu %s)" % chosen)


## O lance escolhido, escrito como `origem-casa-casa`. Sem thread: o teste quer o
## resultado, não a concorrência — e um `--script` não tem laço de quadros para
## consultar a busca.
func _bot_move(game_id: StringName, _rules: Ruleset, state: MatchState, level: int) -> String:
	return _path(_bot_choice(game_id, state, level))


func _bot_choice(game_id: StringName, state: MatchState, level: int) -> Move:
	var bot := Bot.new()
	# Estes testes são da busca própria: com Stockfish no PATH, o xadrez iria
	# para ele e o teste mediria outro motor.
	bot._engine_failed = true
	return bot._decide(game_id, state.clone(), Bot.LEVELS[level])


func _path(move: Move) -> String:
	if move == null:
		return ""
	var names := PackedStringArray()
	for sq in move.path:
		names.append(Board.square_name(sq))
	return "-".join(names)


func _test_qr_structure() -> void:
	print("qr code")
	var code := QrEncoder.encode(QR_SAMPLE)
	var size := int(code["size"])
	var modules: PackedByteArray = code["modules"]

	_equals(size, 29, "versão 3 (29x29) para o payload de pareamento")
	_equals(modules.size(), size * size, "matriz completa")
	_equals(modules[0], 1, "canto do padrão localizador é escuro")
	_equals(modules[7 * size + 0], 0, "separador do localizador é claro")
	_equals(modules[6 * size + 8], 1, "módulo de sincronismo preservado na linha 6")
	_equals(modules[8 * size + 6], 1, "módulo de sincronismo preservado na coluna 6")
	_equals(modules[(size - 8) * size + 8], 1, "módulo escuro obrigatório")
	_check_format_bits(modules, size, int(code["mask"]))
	_check_generator_polynomials()
	_check_known_matrices()


## Os polinômios geradores de Reed-Solomon são constantes publicadas na norma, em
## expoentes de alfa. Conferir contra eles é a única verificação aqui que não
## depende do meu próprio código estar certo.
##
## Existe porque um QR com ECC errado é indistinguível de um correto por
## inspeção: padrões de função, informação de formato, máscara e dados ficam
## todos perfeitos, e só um decodificador de verdade rejeita. Esse bug passou por
## testes estruturais e por revisão até ser pego por um leitor externo.
func _check_generator_polynomials() -> void:
	const PUBLISHED := {
		10: [0, 251, 67, 46, 61, 118, 70, 64, 94, 32, 45],
		16: [0, 120, 104, 107, 109, 102, 161, 76, 3, 91, 191, 147, 169, 182, 194, 225, 120],
		26: [
			0, 173, 125, 158, 2, 103, 182, 118, 17, 145, 201, 111, 28, 165, 53, 161, 21, 245,
			142, 13, 102, 48, 227, 153, 145, 218, 70
		],
	}
	for degree in PUBLISHED:
		var poly := QrEncoder._generator_poly(degree)
		var exponents := []
		for coefficient in poly:
			exponents.append(QrEncoder.alpha_exponent(coefficient))
		_equals(exponents, PUBLISHED[degree], "polinômio gerador de grau %d" % degree)


## Impressão digital da matriz inteira para payloads fixos. Serve de trava contra
## regressão em qualquer etapa do pipeline; os dois valores abaixo foram
## conferidos com um decodificador externo (jsQR) no momento em que foram
## gravados.
func _check_known_matrices() -> void:
	const EXPECTED := {
		"ab": "374aeb80abc9520f6cc62b57f2c1920874ebd1ec5ce547602e4f4088fcf256a5",
		"XDM3|chess|192.168.0.10|8909|ABC123||":
			"b79d332abab51f33a2c86d8149d8d4f28eb1cceb358a6d26ac34c11072e5a8dd",
	}
	for text in EXPECTED:
		var modules: PackedByteArray = QrEncoder.encode(text)["modules"]
		var bits := ""
		for i in modules.size():
			bits += "1" if modules[i] == 1 else "0"
		_equals(bits.sha256_text(), EXPECTED[text], "matriz de %s inalterada" % JSON.stringify(text))


## As 15 strings de informação de formato para o nível M são publicadas na norma.
## O codificador as calcula por BCH; aqui elas são conferidas contra a tabela,
## lendo os módulos de volta da matriz — é o pedaço mais fácil de errar em
## silêncio, porque um leitor de QR rejeita o código inteiro sem dizer por quê.
func _check_format_bits(modules: PackedByteArray, size: int, mask: int) -> void:
	const PUBLISHED := [
		"101010000010010", "101000100100101", "101111001111100", "101101101001011",
		"100010111111001", "100000011001110", "100111110010111", "100101010100000",
	]
	var positions := [
		Vector2i(0, 8), Vector2i(1, 8), Vector2i(2, 8), Vector2i(3, 8), Vector2i(4, 8),
		Vector2i(5, 8), Vector2i(7, 8), Vector2i(8, 8), Vector2i(8, 7), Vector2i(8, 5),
		Vector2i(8, 4), Vector2i(8, 3), Vector2i(8, 2), Vector2i(8, 1), Vector2i(8, 0),
	]
	var read := ""
	for i in range(positions.size() - 1, -1, -1):
		var at: Vector2i = positions[i]
		read += str(modules[at.x * size + at.y])
	_equals(read, PUBLISHED[mask], "informação de formato (máscara %d)" % mask)


## O payload carrega só o nome da sala: jogo e código. A versão anterior levava
## lista de endereços, porta, SSID e senha, porque a partida era uma ligação
## direta e o convidado precisava saber *onde* estava o anfitrião.
func _test_pairing_payload() -> void:
	print("payload de pareamento")
	var payload := PairingLib.build_payload(&"checkers", "K7QW2M")
	var info := PairingLib.parse_payload(payload)
	_equals(info.get("game"), &"checkers", "jogo")
	_equals(info.get("code"), "K7QW2M", "código")
	_equals(info.size(), 2, "e mais nada")

	_check(PairingLib.parse_payload("qualquer outro qr").is_empty(), "payload estranho é ignorado")
	# O formato antigo tem sete campos. Recusar é o comportamento certo: melhor
	# não entrar do que entrar lendo os campos trocados.
	_check(
		PairingLib.parse_payload("XDM3|chess|10.0.0.5|8909|K7QW2M||").is_empty(),
		"payload do formato antigo é ignorado"
	)
	_check(
		PairingLib.parse_payload("XDM3|chess|ABC").is_empty(),
		"código com tamanho errado é ignorado"
	)
	_equals(
		PairingLib.parse_payload("XDM3|chess|k7qw2m").get("code"),
		"K7QW2M",
		"código minúsculo é normalizado"
	)

	# Sem os endereços o QR cai de versão 3 (29x29) para versão 2 (25x25), e o do
	# formato antigo com credenciais de hotspot chegava à versão 5 (37x37). Um QR
	# menos denso é um QR que a câmera trava de longe, com a tela suja e com
	# pouca luz — que é a condição real de quem lê a tela do outro celular.
	var matrix := QrEncoder.encode(payload)
	_check(
		int(matrix["version"]) <= 2,
		"o payload de sala cabe num QR pouco denso (versão %d)" % int(matrix["version"])
	)


# --- batalha naval -----------------------------------------------------------


func _test_battleship_placement() -> void:
	print("batalha naval posicionamento")
	var rules := BattleshipRules.new()

	_check(
		BattleshipRules.footprint(_sq("g1"), 4, true).is_empty(),
		"navio de 4 não cabe deitado a partir de g1"
	)
	_check(
		BattleshipRules.footprint(_sq("a7"), 3, false).is_empty(),
		"navio de 3 não cabe em pé a partir de a7"
	)
	_equals(
		BattleshipRules.footprint(_sq("c4"), 3, true).size(), 3, "rastro deitado tem 3 casas"
	)

	var fleet := BattleshipRules.empty_grid()
	fleet = BattleshipRules.place(fleet, Board.Kind.CRUISER, _sq("c4"), true)
	_check(
		not BattleshipRules.can_place(fleet, _sq("d1"), 4, false),
		"navio novo não pode cruzar um já posicionado"
	)
	_check(
		BattleshipRules.can_place(fleet, _sq("c5"), 3, true),
		"navio pode encostar no vizinho de cima"
	)

	# Sorteio: qualquer semente tem de sair com a frota inteira e completa. Uma
	# colisão mal tratada some com um navio sem erro nenhum aparecer.
	var rng := RandomNumberGenerator.new()
	for seed_value in 40:
		rng.seed = seed_value
		var random := BattleshipRules.random_fleet(rng)
		var total := 0
		for ship in BattleshipRules.SHIPS:
			var cells := 0
			for sq in Board.SQUARE_COUNT:
				if random[sq] == int(ship["kind"]):
					cells += 1
			if cells != int(ship["size"]):
				_check(false, "semente %d: %s com %d casas" % [seed_value, ship["name"], cells])
			total += cells
		if total != BattleshipRules.FLEET_CELLS:
			_check(false, "semente %d: frota com %d casas" % [seed_value, total])

	var state := rules.initial_state()
	_check(not BattleshipRules.ready(state), "mar vazio não está pronto para jogar")
	_equals(rules.outcome(state), Ruleset.Outcome.ONGOING, "mar vazio não tem vencedor")
	_check(rules.generate_moves(state).is_empty(), "não há tiro antes de posicionar")


func _test_battleship_shots() -> void:
	print("batalha naval tiros")
	var rules := BattleshipRules.new()
	var state := _battleship_position()

	_check(BattleshipRules.ready(state), "as duas frotas posicionadas")
	_equals(rules.generate_moves(state).size(), 64, "todas as casas disponíveis no início")

	# a1 está vazio no mar das pretas; b1 é a proa do destroier.
	_equals(rules.notation(state, _shot("a1")), "a1", "tiro n'água é só a coordenada")
	rules.apply_move(state, _shot("a1"))
	_equals(
		BattleshipRules.shots_of(state, Board.Side.WHITE)[_sq("a1")],
		BattleshipRules.Shot.MISS,
		"o tiro n'água ficou gravado"
	)
	_equals(state.side_to_move, Board.Side.BLACK, "acertar ou não, a vez passa")

	state.side_to_move = Board.Side.WHITE
	_equals(rules.generate_moves(state).size(), 63, "a casa já visitada sai da lista")
	_equals(rules.notation(state, _shot("b1")), "b1 ×", "acerto sem afundar não diz o navio")
	rules.apply_move(state, _shot("b1"))

	state.side_to_move = Board.Side.WHITE
	_equals(
		rules.notation(state, _shot("c1")),
		"c1 afundou Destroier",
		"o último acerto do navio revela o nome"
	)
	rules.apply_move(state, _shot("c1"))
	_equals(
		BattleshipRules.ships_afloat(state, Board.Side.BLACK), 3, "restam três navios pretos"
	)
	_equals(rules.outcome(state), Ruleset.Outcome.ONGOING, "afundar um navio não encerra")

	# Varre o mar inteiro: no fim, só a frota preta caiu.
	for sq in Board.SQUARE_COUNT:
		state.side_to_move = Board.Side.WHITE
		if BattleshipRules.shots_of(state, Board.Side.WHITE)[sq] == BattleshipRules.Shot.NONE:
			var move := Move.new()
			move.path = PackedInt32Array([sq])
			rules.apply_move(state, move)
	_equals(rules.outcome(state), Ruleset.Outcome.WHITE_WINS, "frota preta afundada encerra")
	_equals(BattleshipRules.ships_afloat(state, Board.Side.WHITE), 4, "a frota branca ficou intacta")


## Frotas fixas nos dois lados, para os testes não dependerem de sorteio. As
## pretas começam com o destroier em b1-c1, que é o navio afundado no teste.
func _battleship_position() -> MatchState:
	var rules := BattleshipRules.new()
	var state := rules.initial_state()
	for side in [Board.Side.WHITE, Board.Side.BLACK]:
		var fleet := BattleshipRules.empty_grid()
		fleet = BattleshipRules.place(fleet, Board.Kind.DESTROYER, _sq("b1"), true)
		fleet = BattleshipRules.place(fleet, Board.Kind.SUBMARINE, _sq("a3"), true)
		fleet = BattleshipRules.place(fleet, Board.Kind.CRUISER, _sq("f2"), false)
		fleet = BattleshipRules.place(fleet, Board.Kind.BATTLESHIP, _sq("d5"), true)
		BattleshipRules.set_fleet(state, side, fleet)
	return state


func _shot(name: String) -> Move:
	var move := Move.new()
	move.path = PackedInt32Array([_sq(name)])
	return move


# --- versão do build ---------------------------------------------------------


## O rodapé lê o carimbo deixado pela exportação, e cai no `project.godot` quando
## ele não existe. As duas metades importam: sem o carimbo o APK se apresentaria
## com a versão errada, e sem o fallback o rodapé ficaria vazio no editor.
func _test_app_version() -> void:
	print("versão do build")
	var project := str(ProjectSettings.get_setting("application/config/version", "?"))
	var stamp := "user://version_probe.txt"

	_equals(AppVersion.read(stamp), project, "sem carimbo, vale a versão do projeto")

	_write(stamp, "9.9-teste")
	_equals(AppVersion.read(stamp), "9.9-teste", "com carimbo, vale o que foi exportado")

	# Preset sem `version/name` preenchido carimba string vazia; isso não pode
	# virar um rodapé com "v" e mais nada.
	_write(stamp, "   \n")
	_equals(AppVersion.read(stamp), project, "carimbo vazio volta para a versão do projeto")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(stamp))


## A ordem das versões é a do número, segmento a segmento. O caso que importa é
## o "1.9 < 1.10": como texto ele dá o contrário, e o aviso de atualização
## mandaria quem está na 1.10 "atualizar" para a 1.9.
func _test_version_compare() -> void:
	print("comparação de versão")
	_check(AppVersion.compare("1.9", "1.10") < 0, "1.9 vem antes de 1.10")
	_check(AppVersion.compare("1.10", "1.9") > 0, "e 1.10 depois de 1.9")
	_check(AppVersion.compare("1.99", "1.99.1") < 0 and AppVersion.compare("1.99.1", "2.0") < 0, "correção: 1.99 < 1.99.1 < 2.0")
	_equals(AppVersion.compare("1.20", "1.20"), 0, "1.20 é 1.20")
	_equals(AppVersion.compare("v1.20", "1.20"), 0, "o v da tag não conta")
	_equals(AppVersion.compare("1.2", "1.2.0"), 0, "segmento que falta vale zero")
	_check(AppVersion.compare("2.0", "1.99") > 0, "o maior manda")
	_check(AppVersion.compare("1.21", "1.20.9") > 0, "e o segundo antes do terceiro")


## O CHANGELOG.md: seções por versão, as linhas `- ` de cada uma, e o arquivo de
## verdade do repo com a seção da versão deste build.
func _test_changelog() -> void:
	print("changelog")
	var text := "\n".join(PackedStringArray([
		"# Novidades", "", "Texto solto com `## 9.9` no meio.", "",
		"## 1.31", "", "- Um", "- Dois", "",
		"## 1.30", "", "- Antigo",
	]))
	var sections := Changelog.parse(text)
	_equals(sections.map(func(section: Dictionary) -> String: return section["version"]), ["1.31", "1.30"], "seções na ordem do arquivo, sem o texto de cima")
	_equals(Changelog.items_of(text, "1.31"), PackedStringArray(["Um", "Dois"]), "as novidades de uma versão")
	_equals(Changelog.items_of(text, "v1.30"), PackedStringArray(["Antigo"]), "o v da tag não atrapalha")
	_equals(Changelog.items_of(text, "1.29"), PackedStringArray(), "versão sem seção não tem novidades")
	_equals(
		Changelog.items("- Um\n- Dois\n---\n- origem do build"), PackedStringArray(["Um", "Dois"]),
		"das notas da release, só o que vem antes do ---"
	)
	var bundled := Changelog.bundled()
	_check(not bundled.is_empty(), "o CHANGELOG.md está em res://")
	var newest: Dictionary = Changelog.parse(bundled)[0] if not Changelog.parse(bundled).is_empty() else {}
	_check(AppVersion.compare(str(newest.get("version", "0")), AppVersion.text()) >= 0, "o changelog já tem a seção desta versão ou da próxima")


## A versão obrigatória, sem rede: a lista da API entra pronta.
func _test_update_offer() -> void:
	print("versão nova obrigatória")
	var release := func(tag: String, body := "", apk := true) -> Dictionary:
		var assets := [{"name": "notas.txt", "browser_download_url": UpdateCheck.DOWNLOADS + tag + "/notas.txt"}]
		if apk:
			assets.append({"name": "cascapp.apk", "browser_download_url": UpdateCheck.DOWNLOADS + tag + "/cascapp.apk"})
		return {"tag_name": tag, "body": body, "assets": assets}
	var releases := [
		release.call("v1.23", "- Ainda sem APK", false),
		release.call("v1.22", "- Dois\n- Três\n\n---\n\nAPK assinado…"),
		release.call("v1.21", "APK assinado da versão 1.21, de antes do changelog."),
		release.call("v1.20", "- Velha"),
	]
	var offer := UpdateCheck.offer(releases, "1.20")
	_equals(offer.get("version"), "1.22", "a mais nova com APK (a sem APK ainda não tranca o app)")
	_equals(offer.get("url"), UpdateCheck.DOWNLOADS + "v1.22/cascapp.apk", "com o link do APK, não do outro anexo")
	_equals(offer.get("changes"), [{"version": "1.22", "items": PackedStringArray(["Dois", "Três"])}],
		"as novidades das versões puladas, sem as notas vazias nem a instalada")
	_equals(UpdateCheck.offer(releases, "1.22"), {}, "na mais nova com APK: nada")
	_equals(UpdateCheck.offer(releases, "1.30"), {}, "nem com a instalada mais nova")
	var draft: Dictionary = release.call("v1.31")
	draft["draft"] = true
	_equals(UpdateCheck.offer([draft], "1.30"), {}, "rascunho não conta")
	var pre: Dictionary = release.call("v1.31")
	pre["prerelease"] = true
	_equals(UpdateCheck.offer([pre], "1.30"), {}, "nem pré-release")
	var elsewhere := {"tag_name": "v1.21", "assets": [{"name": "x.apk", "browser_download_url": "https://exemplo.com/x.apk"}]}
	_equals(UpdateCheck.offer([elsewhere], "1.20"), {}, "link de fora do repositório não é aberto")
	_equals(UpdateCheck.offer([{"message": "Not Found"}, 3], "1.20"), {}, "lixo na lista é ignorado")

	# Pacote OTA: vai junto só quando roda sobre o APK instalado.
	var ota := func(name := "cascapp-1.36-base1.35.pck", digest := "sha256:abc", url := "") -> Dictionary:
		var with_pck: Dictionary = release.call("v1.36")
		with_pck["assets"].append({
			"name": name, "size": 2048, "digest": digest,
			"browser_download_url": url if not url.is_empty() else UpdateCheck.DOWNLOADS + "v1.36/" + name,
		})
		return with_pck
	_equals(UpdateCheck.offer([ota.call()], "1.35", "1.35").get("pck"),
		{"url": UpdateCheck.DOWNLOADS + "v1.36/cascapp-1.36-base1.35.pck", "size": 2048, "sha256": "abc"},
		"pacote sobre o APK da base")
	_check(UpdateCheck.offer([ota.call()], "1.34", "1.40").has("pck"), "APK mais novo que a base também roda")
	_check(not UpdateCheck.offer([ota.call()], "1.34", "1.34").has("pck"), "APK mais velho que a base: só o APK")
	_check(not UpdateCheck.offer([ota.call("cascapp-1.36-base1.35.pck", "")], "1.35", "1.35").has("pck"),
		"sem sha256 não há como conferir")
	_check(not UpdateCheck.offer([ota.call("cascapp-1.36-base1.35.pck", "sha256:abc", "https://exemplo.com/x.pck")],
		"1.35", "1.35").has("pck"), "pacote de fora do repositório não é baixado")
	_check(not UpdateCheck.offer([ota.call("cascapp-1.35-base1.35.pck")], "1.35", "1.35").has("pck"),
		"pacote de outra versão não vale")
	_equals(UpdateCheck.offer([ota.call()], "1.35", "1.35").get("url"), UpdateCheck.DOWNLOADS + "v1.36/cascapp.apk",
		"e o APK continua na oferta, para quando o pacote falhar")

	var path := "user://update_check_verify.pck"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string("pacote")
	file.close()
	var pck := {"size": 6, "sha256": FileAccess.get_sha256(path)}
	_check(UpdateCheck.verify(path, pck), "pacote conferido")
	_check(not UpdateCheck.verify(path, {"size": 6, "sha256": "00"}), "sha256 diferente: recusado")
	_check(not UpdateCheck.verify(path, {"size": 5, "sha256": pck["sha256"]}), "tamanho diferente: recusado")
	DirAccess.remove_absolute(path)
	_check(not UpdateCheck.verify(path, pck), "sem arquivo: recusado")


## O nome do jogador sobrevive ao fechamento do app, e o padrão preenche o lugar
## dele enquanto ninguém escolheu — que é o estado em que a maioria vai jogar.
func _test_history() -> void:
	print("histórico de partidas")
	Prefs.forget_history()
	_equals(Prefs.history(), [], "começa vazio")
	for i in Prefs.HISTORY_LIMIT + 2:
		Prefs.record_game({"at": i, "moves": [{"p": PackedInt32Array([12, 28]), "pr": 0}]})
	var games := Prefs.history()
	_equals(games.size(), Prefs.HISTORY_LIMIT, "passou do limite, a mais antiga sai")
	_equals(games[0]["at"], Prefs.HISTORY_LIMIT + 1, "a mais recente vem primeiro")
	_equals(games[games.size() - 1]["at"], 2, "e as duas primeiras saíram")
	Prefs.forget()
	var reloaded := Prefs.history()
	_equals(reloaded.size(), Prefs.HISTORY_LIMIT, "sobrevive a fechar o app")
	_equals(PackedInt32Array(reloaded[0]["moves"][0]["p"]), PackedInt32Array([12, 28]), "com os lances intactos")
	_equals(Prefs.pending_uploads(), [], "partidas de antes da revisão no servidor não sobem")

	Prefs.record_game({"at": 900, "moves": [], "uploaded": false})
	Prefs.record_game({"at": 901, "moves": [], "uploaded": false})
	_equals(Prefs.pending_uploads().map(func(g: Dictionary) -> int: return g["at"]), [901, 900], "as novas entram na fila")
	Prefs.mark_uploaded(901)
	_equals(Prefs.pending_uploads().map(func(g: Dictionary) -> int: return g["at"]), [900], "a que subiu sai da fila")
	Prefs.forget()
	_equals(Prefs.pending_uploads().size(), 1, "a fila sobrevive a fechar o app")

	# O app morreu no meio da gravação: a cópia nova ficou pela metade.
	var half := FileAccess.open(Prefs.PATH + ".new", FileAccess.WRITE)
	half.store_string("[player]\nname=\"pela met")
	half.close()
	Prefs.forget()
	_equals(Prefs.pending_uploads().size(), 1, "a gravação interrompida não leva o arquivo bom")
	# Morreu entre a cópia pronta e a troca, num sistema em que ela não é atômica.
	DirAccess.rename_absolute(Prefs.PATH, Prefs.PATH + ".new")
	Prefs.forget()
	_equals(Prefs.pending_uploads().size(), 1, "sem o arquivo, vale a cópia pronta")
	Prefs.mark_uploaded(900)
	_check(FileAccess.file_exists(Prefs.PATH) and not FileAccess.file_exists(Prefs.PATH + ".new"), "e a próxima gravação fecha a troca")
	Prefs.forget_history()

	print("histórico de todos os jogos")
	var stats := [["4:12", "duração"], ["32", "jogadas"]]
	var uno := MatchLog.entry(&"uno", false, "solo", 0, "Contra o bot (Fácil)", stats, 100, 400)
	_equals(uno["result"], MatchLog.WIN, "vitória vira win")
	_equals(uno["detail"], "4:12 duração · 32 jogadas", "os números do cartão numa linha")
	_equals(MatchLog.result_text(uno), "Vitória", "e o texto da lista")
	_equals(MatchLog.entry(&"ludo", true, "hotseat", 0, "", [], 1, 2)["result"], "", "mesmo aparelho: sem resultado")
	_equals(MatchLog.entry(&"pool", false, "online", 1, "", [], 1, 2)["result"], MatchLog.DRAW, "empate")
	_equals(MatchLog.result_text(MatchLog.entry(&"pool", false, "online", 1, "", [], 1, 2)), "Empate", "com o nome na lista")
	_equals(MatchLog.result_text(MatchLog.entry(&"kart", false, "solo", 1, "", [], 1, 2)), "Pódio", "no kart, 2º e 3º não são empate")
	_equals(MatchLog.entry(&"chess", false, "online", -1, "", [], 1, 2)["result"], "", "abandono: sem resultado")
	_check(MatchLog.same_match(uno, &"uno", 100), "mesmo jogo e mesmo começo: a mesma partida")
	_check(not MatchLog.same_match(uno, &"uno", 101), "a revanche começa de novo: outra partida")
	_check(not MatchLog.same_match(uno, &"ludo", 100), "outro jogo: outra partida")
	_equals(MatchLog.game_of({"at": 1, "moves": []}), &"chess", "a linha antiga, sem jogo, é de xadrez")

	Prefs.record_game({"at": 1, "moves": [], "analysed": false})
	Prefs.record_game(uno)
	Prefs.record_game({"at": 3, "moves": [], "uploaded": false})
	_equals(Prefs.history().size(), 3, "o histórico guarda todos os jogos")
	_equals(Training.pending(Prefs.history()).map(func(g: Dictionary) -> int: return g["at"]), [3, 1], "o treino só vê o xadrez")
	_equals(Prefs.pending_uploads().map(func(g: Dictionary) -> int: return g["at"]), [3], "a revisão no servidor também")
	Prefs.forget_history()

	print("partidas para o perfil dos amigos")
	_equals(uno.get("synced"), false, "partida com resultado entra na fila do perfil")
	_check(not MatchLog.entry(&"ludo", true, "hotseat", 0, "", [], 1, 2).has("synced"), "mesmo aparelho não sobe")
	_check(not MatchLog.entry(&"chess", false, "online", -1, "", [], 1, 2).has("synced"), "nem partida sem resultado")
	_equals(MatchLog.server_body(uno, "dono"), {
		"owner": "dono", "game": "uno", "mode": "solo", "result": "win",
		"against": "Contra o bot (Fácil)", "detail": "4:12 duração · 32 jogadas", "played_at": 400,
	}, "o registro do servidor")
	Prefs.record_game(uno)
	Prefs.record_game({"at": 500, "game": "pool", "result": ""})
	_equals(Prefs.pending_matches().map(func(g: Dictionary) -> int: return g["at"]), [400], "só a com resultado espera subir")
	Prefs.mark_synced(400)
	_equals(Prefs.pending_matches(), [], "subiu, sai da fila")
	Prefs.forget_history()


## Entradas de mentira no formato de `GameReview.analyse`, só com o que o
## baralho lê.
func _test_training() -> void:
	print("treino — baralho")
	var good := GameReview.Verdict.GOOD
	var entries := [
		_entry(Board.Side.WHITE, "e2e4", "e2e4", good, false),
		_entry(Board.Side.BLACK, "e7e5", "e7e5", good, false),
		_entry(Board.Side.WHITE, "f1c4", "f1c4", GameReview.Verdict.INACCURACY, false),
		_entry(Board.Side.BLACK, "g8f6", "g7g6", GameReview.Verdict.BLUNDER, false),
		_entry(Board.Side.WHITE, "d2d3", "h5f7", GameReview.Verdict.GOOD, true),
		_entry(Board.Side.BLACK, "a7a6", "", GameReview.Verdict.MISTAKE, false),
	]
	var both := Training.cards_from(entries, [Board.Side.WHITE, Board.Side.BLACK], 77)
	_equals(both.size(), 2, "imprecisão e erro sem lance melhor ficam de fora")
	_equals(both[0]["prefix"], "e2e4 e7e5 f1c4", "o cartão guarda os lances até o erro")
	_equals(both[0]["played"], "g8f6", "e o lance errado")
	_check(both[1]["mate"], "mate perdido vira desafio de mate mesmo com lance 'bom'")
	_equals(both[1]["at"], 77, "o cartão lembra de que partida saiu")
	var white := Training.cards_from(entries, [Board.Side.WHITE], 77)
	_equals(white.size(), 1, "só os lances do lado pedido")
	_equals(white[0]["played"], "d2d3", "o das brancas")

	var now := 1_000_000
	var card: Dictionary = both[0]
	_equals(Training.due([card], now).size(), 1, "cartão novo vence na hora")
	var steps := []
	for i in 6:
		card = Training.grade(card, true, now)
		steps.append((int(card["due"]) - now) / Training.DAY)
	_equals(steps, [1, 3, 7, 14, 30, 30], "acerto limpo sobe a escada e para nos 30 dias")
	_equals(Training.due([card], now).size(), 0, "e sai dos vencidos")
	card = Training.grade(card, false, now)
	_equals(card["box"], 0, "errar volta ao começo")
	_equals(int(card["due"]) - now, Training.DAY, "e o cartão volta amanhã")
	_check(both[0]["box"] == 0 and both[0]["due"] == 0, "nota não mexe no cartão original")

	var late: Dictionary = both[1].duplicate()
	late["due"] = now - 10
	var early: Dictionary = both[0].duplicate()
	early["due"] = now - 5
	_equals(Training.due([early, late], now)[0]["played"], late["played"], "o mais atrasado vem primeiro")

	var learned := Training.grade(both[0], true, now)
	var deck := Training.merge([learned], both)
	_equals(deck.size(), 2, "o mesmo erro não duplica")
	_equals(deck[0]["box"], 1, "e o cartão que já subiu não volta ao começo")

	var many := []
	for i in Training.LIMIT + 1:
		many.append({"prefix": str(i), "played": "a2a3", "box": 0, "at": i})
	many[50]["box"] = 3
	many[60]["box"] = 3
	many = Training.merge([], many)
	_equals(many.size(), Training.LIMIT, "passou do teto, um sai")
	_check(many.all(func(c): return c["prefix"] != "50"), "o mais aprendido e mais antigo")

	Prefs.forget_training()
	_equals(Prefs.training(), [], "baralho começa vazio")
	Prefs.set_training(deck)
	Prefs.forget()
	_equals(Prefs.training(), deck, "e sobrevive a fechar o app")
	Prefs.forget_training()


func _entry(side: int, uci: String, best: String, verdict: int, missed: bool) -> Dictionary:
	return {
		"side": side, "uci": uci, "best": best, "best_san": best, "score": 60.0,
		"verdict": verdict, "missed_mate": missed,
	}


func _test_prefs() -> void:
	print("preferências")
	var backup := Prefs.player_name() if Prefs.has_name() else ""

	Prefs.set_player_name("")
	_equals(Prefs.player_name(), Prefs.DEFAULT_NAME, "sem escolha, vale o padrão")
	_check(not Prefs.has_name(), "e a tela sabe que ainda não é uma escolha")

	Prefs.set_player_name("  Lucas  ")
	_equals(Prefs.player_name(), "Lucas", "espaços das pontas não entram no nome")
	_check(Prefs.has_name(), "e agora há escolha")

	# Releitura do disco: é o que separa "guardei" de "lembrei enquanto o app
	# estava aberto", e só o primeiro é a promessa da tela de ajustes.
	Prefs.forget()
	_equals(Prefs.player_name(), "Lucas", "o nome sobrevive a uma leitura nova do arquivo")

	Prefs.set_player_name("x".repeat(Prefs.NAME_LIMIT + 9))
	_equals(
		Prefs.player_name().length(), Prefs.NAME_LIMIT,
		"nome comprido é cortado no limite do cartão"
	)

	Prefs.set_player_name("   ")
	_check(not Prefs.has_name(), "só espaços é o mesmo que apagar o nome")

	Prefs.set_player_name(backup)


func _write(path: String, contents: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(contents)
	file.close()


## A foto vira o avatar no aparelho: quadrado do centro, `Avatar.SIZE`, WebP
## abaixo do teto do servidor — e de pé, quando a câmera anotou o giro no EXIF.
func _test_avatar() -> void:
	print("avatar")
	# Ruído é o pior caso da compressão: nada se repete.
	var noise := Image.create_from_data(
		4000, 3000, false, Image.FORMAT_RGB8, Crypto.new().generate_random_bytes(4000 * 3000 * 3)
	)
	var out := Avatar.compress(noise.save_jpg_to_buffer(0.9))
	var back := Avatar.decode(out)
	_check(back != null, "foto grande vira avatar")
	if back != null:
		_equals(back.get_size(), Vector2i(Avatar.SIZE, Avatar.SIZE), "no tamanho do avatar")
	_check(out.size() <= Avatar.MAX_BYTES, "abaixo do teto do servidor (%d bytes)" % out.size())
	_equals(out.slice(8, 12).get_string_from_ascii(), "WEBP", "em WebP")

	# Em pé: o quadrado é o do meio, e a faixa de cima e a de baixo saem.
	var tall := Image.create(300, 900, false, Image.FORMAT_RGB8)
	tall.fill(Color.RED)
	tall.fill_rect(Rect2i(0, 300, 300, 300), Color.BLUE)
	back = Avatar.decode(Avatar.compress(tall.save_png_to_buffer()))
	_check(back != null and back.get_pixel(128, 128).b > 0.8, "foto em pé fica com o quadrado do meio")

	# Deitada com EXIF 6 ("girar 90° no horário"): vermelho à esquerda vira em cima.
	var wide := Image.create(200, 100, false, Image.FORMAT_RGB8)
	wide.fill(Color.BLUE)
	wide.fill_rect(Rect2i(0, 0, 100, 100), Color.RED)
	var jpeg := wide.save_jpg_to_buffer(0.95)
	var tiff := PackedByteArray([0x4D, 0x4D, 0, 0x2A, 0, 0, 0, 8, 0, 1, 0x01, 0x12, 0, 3, 0, 0, 0, 1, 0, 6, 0, 0, 0, 0, 0, 0])
	var app1 := PackedByteArray([0xFF, 0xE1, 0, 2 + 6 + tiff.size(), 0x45, 0x78, 0x69, 0x66, 0, 0]) + tiff
	jpeg = jpeg.slice(0, 2) + app1 + jpeg.slice(2)
	_equals(Avatar.jpeg_orientation(jpeg), 6, "lê a orientação do EXIF")
	back = Avatar.decode(Avatar.compress(jpeg))
	_check(
		back != null and back.get_pixel(128, 20).r > 0.8 and back.get_pixel(128, 236).b > 0.8,
		"e põe a foto de pé"
	)
	_equals(Avatar.jpeg_orientation(wide.save_jpg_to_buffer()), 1, "JPEG sem EXIF não gira")

	_equals(Avatar.compress("não é imagem".to_utf8_buffer()), PackedByteArray(), "o que não é imagem não vira avatar")
