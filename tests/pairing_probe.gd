extends Node

## Teste do menu e da tela de pareamento, com os autoloads de verdade.
##
##   godot --headless --path . res://tests/pairing_probe.tscn
##
## Existe por causa do que as rodadas de teste em aparelho encontraram: a tela
## abria, o QR aparecia, e nenhum caminho conectava. As causas eram invisíveis
## por inspeção — uma chamada de limpeza derrubando o que a própria tela tinha
## acabado de ligar, um sinal recebido com os argumentos fora de ordem. Nenhuma
## produzia erro; todas produziam silêncio.
##
## O que dá para verificar sem dois aparelhos é que o convite é *oferecido*: a
## sala é aberta, o código chega ao link, o payload do QR é válido e nomeia a
## mesma sala. Se o outro lado entra ou não depende do outro lado.

const PAIRING_SCENE := preload("res://scenes/pairing.tscn")
const JOIN_SCENE := preload("res://scenes/join.tscn")
const MENU_SCENE := preload("res://scenes/main_menu.tscn")
const FakeBle := preload("res://tests/fake_ble.gd")

var _failures := 0


func _ready() -> void:
	await _probe_game_picker()
	await _probe_match_wide()
	await _probe_favorite()
	await _probe_tile_star()
	await _probe_rejoin_offer()
	await _probe_game_sheet()
	await _probe_formats()
	await _probe_room_list()
	await _probe_host()
	await _probe_guest()
	await _probe_bluetooth()

	if _failures == 0:
		print("OK — menu e pareamento consistentes.")
	else:
		printerr("%d teste(s) falharam." % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


## A partida de onde se caiu é oferecida de volta — e só enquanto faz sentido.
##
## Sem o cartão, quem tinha o app fechado no meio de uma partida reabria na grade
## de jogos, e o gesto à mão era **criar** partida: sala nova, e a antiga seguindo
## com uma máquina no lugar dele. As três regras que decidem o cartão:
##
## - cair mantém a cadeira: sair sem `bye` é o processo morrendo ou a rede caindo;
## - sair **avisando** a esquece: é desistir, e oferecer a volta seria insistir;
## - o `X` a esquece, para quem não quer voltar não ter de esperar quatro horas.
func _probe_rejoin_offer() -> void:
	print("voltar à partida")
	var now := int(Time.get_unix_time_from_system())
	Prefs.forget_rejoin()
	Game.reset_to_menu()

	_probe_ago()
	var bare := MENU_SCENE.instantiate()
	add_child(bare)
	await get_tree().process_frame
	_equals(_resume_cards(bare).size(), 0, "sem partida guardada não há cartão")
	bare.free()

	Prefs.remember_rejoin("VOLTA7", Game.UNO, "k-assento", now)
	_equals(Prefs.rejoin_key("volta7"), "k-assento", "a chave é achada pelo código, digitado de qualquer jeito")
	_equals(Prefs.rejoin_key("OUTRA1"), "", "e não vai para o código de outra sala")

	var menu := MENU_SCENE.instantiate()
	add_child(menu)
	await get_tree().process_frame
	var cards := _resume_cards(menu)
	_equals(cards.size(), 1, "com a partida guardada, a tela inicial oferece a volta")
	if cards.size() == 1:
		var card: ResumeCard = cards[0]
		_equals(card.code, "VOLTA7", "para a sala certa")
		_equals(card.game_id, Game.UNO, "e o jogo certo")
		_equals(card.get_index(), 0, "no topo, acima da grade")
		_equals(card._status(), "EM ANDAMENTO · SALA VOLTA7", "com a sala na linha de cima")
		_equals(card.saved_at, now, "e sabendo quando a cadeira ficou")
		card.dismissed.emit()
		await get_tree().process_frame
		_check(Prefs.pending_rejoin(now).is_empty(), "o X esquece a partida")
	menu.free()

	# Cair: o link não está de pé, e sair não manda `bye`. A cadeira fica.
	Prefs.remember_rejoin("VOLTA7", Game.UNO, "k-assento", now)
	Net.connected = false
	Game.reset_to_menu()
	_check(not Prefs.pending_rejoin(now).is_empty(), "quem caiu continua podendo voltar")

	# Sair avisando: o link está de pé, e o `leave` manda `bye`. A cadeira vai.
	Net.connected = true
	Game.reset_to_menu()
	_check(Prefs.pending_rejoin(now).is_empty(), "quem saiu pelo botão desistiu da cadeira")

	Prefs.remember_rejoin("VOLTA7", Game.UNO, "k-assento", now - Prefs.REJOIN_WINDOW - 60)
	_check(Prefs.pending_rejoin(now).is_empty(), "e a sala que o relay já fechou não é oferecida")
	Prefs.forget_rejoin()


func _probe_ago() -> void:
	_equals(ResumeCard.ago(20), "agora há pouco", "saiu agora")
	_equals(ResumeCard.ago(5 * 60), "há 5 min", "minutos")
	_equals(ResumeCard.ago(59 * 60), "há 59 min", "quase uma hora ainda é minuto")
	_equals(ResumeCard.ago(3 * 3600 + 600), "há 3 h", "e depois, horas")


func _resume_cards(menu: Node) -> Array:
	return menu.find_children("*", "ResumeCard", true, false)


## A estrela guarda o jogo, e guarda **uma vez**.
##
## Um clique chega duas vezes: o projeto liga `emulate_touch_from_mouse`, então
## todo botão do mouse também vira toque, e no Android o dedo também vira mouse.
## Num alvo que **alterna**, contar os dois é marcar e desmarcar no mesmo clique —
## e o sintoma não é um estado errado, é a estrela simplesmente não funcionar.
##
## O teste manda os dois eventos porque é o que o aparelho manda. Sem isso, um
## teste que mandasse só um passaria com o defeito inteiro de pé.
func _probe_favorite() -> void:
	print("favorito")
	Prefs.forget_favorites()
	var card := GameChoice.new()
	card.favoritable = true
	card.size = Vector2(140.0, 96.0)
	add_child(card)
	await get_tree().process_frame

	var count := [0]
	card.favorite_toggled.connect(func() -> void: count[0] += 1)
	var at := card._star_zone().get_center()
	_check(card._star_zone().has_point(at), "a estrela tem um alvo de toque")

	card._gui_input(_touch(at))
	card._gui_input(_click(at))
	_equals(count[0], 1, "um clique conta uma vez, e não duas")

	# E o toque fora dela continua abrindo o jogo, também uma vez só.
	var picks := [0]
	card.chosen.connect(func() -> void: picks[0] += 1)
	var middle := Vector2(card.size.x * 0.3, card.size.y * 0.7)
	card._gui_input(_touch(middle))
	card._gui_input(_click(middle))
	_equals(picks[0], 1, "e o toque no cartão também")

	# De ponta a ponta: a tela grava no disco e a estrela volta preenchida.
	_check(not Prefs.is_favorite(Game.CHESS), "o xadrez começa sem estrela")
	Prefs.toggle_favorite(Game.CHESS)
	_check(Prefs.is_favorite(Game.CHESS), "e favoritar sobrevive à leitura seguinte")
	Prefs.forget_favorites()

	card.queue_free()
	await get_tree().process_frame


## A estrela do bloco é um botão dentro do botão do jogo, e os dois moram numa
## lista que rola — onde o Nav deixa o toque do botão passar para a lista. Passando,
## o toque na estrela chegava também ao bloco e abria a folha do jogo junto.
##
## Pelo viewport, e não pelo `_gui_input` de um nó: o defeito está no caminho que o
## evento percorre entre os nós, e só o envio de verdade passa por ele.
func _probe_tile_star() -> void:
	print("estrela do bloco")
	var scroll := ScrollContainer.new()
	scroll.position = Vector2(10, 10)
	scroll.size = Vector2(300, 300)
	add_child(scroll)
	var tile := GameTile.new()
	tile.game_id = Game.CHESS
	tile.custom_minimum_size = Vector2(240, 120)
	scroll.add_child(tile)
	await get_tree().process_frame
	await get_tree().process_frame

	var stars := [0]
	var opens := [0]
	tile.favorite_toggled.connect(func() -> void: stars[0] += 1)
	tile.pressed.connect(func() -> void: opens[0] += 1)
	await _push_tap(tile._star.get_global_rect().get_center())
	_equals(stars[0], 1, "tocar na estrela favorita")
	_equals(opens[0], 0, "e não abre a folha do jogo junto")
	await _push_tap(tile.get_global_rect().get_center() + Vector2(40, 20))
	_equals(opens[0], 1, "o resto do bloco continua abrindo a folha")
	_equals(stars[0], 1, "sem mexer na estrela")

	# O mesmo defeito no X do cartão de voltar: fechar o cartão retomava a partida.
	tile.queue_free()
	var card := ResumeCard.new()
	card.game_id = Game.CHESS
	card.code = "ABC123"
	scroll.add_child(card)
	# Depois do add_child: o _ready do cartão escreve a própria altura mínima.
	card.custom_minimum_size.x = 280.0
	await get_tree().process_frame
	await get_tree().process_frame
	var resumes := [0]
	var closes := [0]
	card.resume_pressed.connect(func(_id: StringName, _code: String) -> void: resumes[0] += 1)
	card.dismissed.connect(func() -> void: closes[0] += 1)
	await _push_tap(card._close.get_global_rect().get_center())
	_equals(closes[0], 1, "o X fecha o cartão de voltar")
	_equals(resumes[0], 0, "e não retoma a partida junto")

	scroll.queue_free()
	await get_tree().process_frame


## Um toque de verdade: aperta e solta no mesmo ponto, pela fila de entrada.
func _push_tap(at: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = at
		event.global_position = at
		get_viewport().push_input(event, true)
		await get_tree().process_frame


func _touch(at: Vector2) -> InputEventScreenTouch:
	var event := InputEventScreenTouch.new()
	event.pressed = true
	event.position = at
	return event


func _click(at: Vector2) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.pressed = true
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = at
	return event


## A primeira tela responde uma pergunta só: qual jogo. Tocar numa linha escolhe o
## jogo e sobe a folha dele — antes a linha levava a uma tela de modos, e a folha
## juntou as duas.
func _probe_game_picker() -> void:
	print("escolha do jogo")
	Game.reset_to_menu()
	Game.game_id = Game.CHESS
	# Sem favoritos o cardápio é o catálogo na ordem do catálogo. Com um favorito
	# gravado numa execução anterior — o aparelho de quem roda o teste é o mesmo que
	# joga —, a seção de cima apareceria e as asserções seguintes falhariam por um
	# motivo que não é defeito nenhum.
	Prefs.forget_favorites()
	Prefs.forget_rejoin()
	var menu := MENU_SCENE.instantiate()
	add_child(menu)
	await get_tree().process_frame

	var list: Control = menu.get_node("%GameList")
	# Um bloco por jogo **visível**, e não por entrada do catálogo: um jogo em
	# construção entra no catálogo com `visible` falso.
	var shown := 0
	for entry in Game.GAMES:
		if entry.get("visible", true):
			shown += 1
	var tiles := _tiles(list)
	_equals(tiles.size(), shown, "um bloco por jogo visível do catálogo")
	_equals(tiles[0].game_id, Game.CHESS, "o primeiro bloco é o xadrez")
	# O destaque depende da paridade do catálogo, que muda a cada jogo novo.
	if shown % 2 == 1:
		_check(
			tiles[0].custom_minimum_size.y > tiles[1].custom_minimum_size.y,
			"com a conta ímpar, o primeiro é o bloco de destaque"
		)
	else:
		_equals(
			tiles[0].custom_minimum_size.y, tiles[1].custom_minimum_size.y,
			"com a conta par, a grade não tem destaque"
		)

	# Quatro colunas só na tela larga; o celular em pé e o tablet em pé ficam com duas.
	_equals(menu.grid_columns(Vector2(432, 768)), 2, "celular: duas colunas")
	_equals(menu.grid_columns(Vector2(600, 900)), 2, "tablet em pé: duas colunas")
	_equals(menu.grid_columns(Vector2(1229, 768)), 4, "computador: quatro colunas")
	_equals(menu._columns, 2, "a janela do teste é de celular, e a grade montou com duas")
	_equals(menu.featured_count(9, 2), 1, "celular com conta ímpar: um destaque")
	_equals(menu.featured_count(8, 2), 0, "celular com conta par: nenhum")
	_equals(menu.featured_count(9, 4), 0, "tela larga: nenhum destaque, a última linha fica pela metade")

	_probe_aside()
	menu._dock_aside(true)
	_check(not menu.find_child("FriendsButton", true, false).visible, "tela larga: sem a pílula de amigos em cima")
	_check(not menu.find_child("MissionsButton", true, false).visible, "nem o alvo das missões")
	_check(menu.find_child("CoinsButton", true, false).visible, "as moedas ficam")
	menu._dock_aside(false)
	_check(menu.find_child("FriendsButton", true, false).visible, "de volta ao celular, a pílula volta")

	# A estrela é um segundo alvo dentro do bloco: guarda o jogo sem abrir a folha e
	# sem refazer a grade debaixo do dedo que acabou de tocar.
	tiles[1].favorite_toggled.emit()
	_check(tiles[1].favorite, "tocar na estrela acende o favorito")
	_check(Prefs.is_favorite(Game.CHECKERS), "e grava no disco, não na sessão")
	_check(_tiles(list)[1] == tiles[1], "sem refazer a grade no mesmo toque")
	_check(not menu._sheet_open(), "e sem abrir a folha")

	# A ordem nova vale na próxima vez que a tela é montada.
	menu._fill_games()
	await get_tree().process_frame
	_equals(_tiles(list)[0].game_id, Game.CHECKERS, "o favorito passa para a frente na montagem seguinte")
	_equals(_tiles(list).size(), shown, "e ninguém some da grade")
	Prefs.forget_favorites()
	menu._fill_games()
	await get_tree().process_frame

	# Tocar no bloco abre a folha por cima, em vez de trocar de tela — e o gesto de
	# voltar fecha a folha antes de pensar em sair do app.
	var second: GameTile = _tiles(list)[1]
	second.pressed.emit()
	await get_tree().process_frame
	_equals(Game.game_id, Game.CHECKERS, "tocar no bloco escolhe o jogo")
	_check(menu._sheet_open(), "e abre a folha dele")
	menu.go_back()
	_check(not menu._sheet_open(), "o gesto de voltar fecha a folha, e não o app")

	menu.free()
	await get_tree().process_frame

	# Quem volta de uma partida ou da sala chega com a folha daquele jogo aberta: ele
	# está escolhendo como jogar de novo, e não navegando do zero.
	Game.pending_sheet = Game.LUDO
	var again := MENU_SCENE.instantiate()
	add_child(again)
	await get_tree().process_frame
	_check(again._sheet_open(), "voltar de uma partida reabre a folha")
	_equals(Game.game_id, Game.LUDO, "do jogo de onde se voltou")
	_equals(Game.pending_sheet, &"", "e o pedido é consumido, para não reabrir sozinho depois")
	again.free()
	await get_tree().process_frame
	Game.game_id = Game.CHESS


## Só os blocos de jogo: a coluna guarda também a grade que os contém.
func _tiles(list: Control) -> Array:
	return list.find_children("*", "GameTile", true, false)


## O painel de ajustes fica entre "quero jogar" e o tabuleiro, e só para quem
## abre a partida: quem entra recebe o ritmo do anfitrião no handshake, então
## oferecer a escolha ali seria oferecer uma decisão que não é dele.
## A seção de formato serve **três** jogos, e a tela não sabe qual é qual.
##
## Metrópole escolhe rodadas, a sinuca escolhe entre duas regras e o Uno escolhe
## a regra da casa. Antes cada um teria a sua seção com o mesmo código e um `if`
## diferente — e a do Uno simplesmente não existia: a regra do 0 e do 7 nascia do
## disco e ficava lá, sem nenhuma tela que a oferecesse.
func _probe_formats() -> void:
	print("formato por jogo")
	_check(Game.formats_of(Game.CHESS).is_empty(), "xadrez não pergunta formato")
	_equals(Game.formats_of(Game.MONOPOLY).size(), Game.ROUND_LIMITS.size(), "Metrópole pergunta")
	_equals(Game.formats_of(Game.POOL).size(), 2, "a sinuca pergunta")
	_equals(Game.formats_of(Game.UNO).size(), 2, "e o Uno também")

	# Ida e volta pelo valor, que é o que as regras leem e o que viaja pela rede.
	for wanted: int in [1, 0]:
		Game.set_format(wanted, Game.UNO)
		_equals(Game.format_value(Game.UNO), wanted, "o Uno guarda o formato escolhido")
		_equals(Game.uno_sevens, wanted != 0, "e ele é a regra da casa")
		# E ele viaja: a regra vai no bit alto do `option`, junto da semente.
		_equals(
			Game.uno_sevens_of(Game.host_option(Game.UNO)), wanted != 0,
			"que chega inteira do outro lado"
		)
	# Fica como estava para o resto da suíte: é uma preferência de disco.
	Game.set_format(1, Game.UNO)

	Game.set_format(PoolRules.Format.BRAZILIAN, Game.POOL)
	_equals(Game.pool_format, PoolRules.Format.BRAZILIAN, "a sinuca guarda o dela")
	_equals(Game.host_option(Game.POOL), PoolRules.Format.BRAZILIAN, "e ele viaja cru")
	Game.set_format(PoolRules.Format.KNOCKOUT, Game.POOL)


## A folha do jogo: modo, ajustes do modo e um botão, tudo numa camada só.
##
## Eram duas telas — a dos modos e o diálogo de ajustes por cima dela — e três
## toques até começar. A folha responde as duas perguntas juntas, e cada seção
## aparece só onde significa alguma coisa: uma escolha oferecida onde não vale é
## pior que escolha nenhuma, porque o jogador mexe nela, nada acontece, e ele
## passa a desconfiar do resto.
##
## Ela também não navega: avisa quem a abriu, e a tela decide. É o que deixa a
## mesma folha servir ao cardápio de Jogos e à fileira de Online.
func _probe_game_sheet() -> void:
	print("folha do jogo")
	Game.reset_to_menu()
	Game.time_control = 0
	# O último modo é do aparelho de quem roda o teste.
	Prefs.forget_modes()
	var sheet := GameSheet.new()
	add_child(sheet)
	sheet.open(Game.CHESS)
	await get_tree().process_frame

	# Depois da animação de entrada a folha está encostada embaixo. A animação
	# escrevia `position` no painel ancorado, e ele terminava preso no topo da tela
	# com a lista aparecendo por baixo — nenhum erro, só uma folha no lugar errado.
	await get_tree().create_timer(GameSheet.SLIDE + 0.15).timeout
	var panel_bottom := sheet._panel.get_global_rect().end.y
	_check(
		absf(panel_bottom - sheet.get_global_rect().end.y) < 1.0,
		"a folha termina encostada na base da tela (%.0f de %.0f)" % [panel_bottom, sheet.get_global_rect().end.y]
	)
	_check(sheet._panel.get_global_rect().position.y > 1.0, "e não no topo")

	var modes := GameSheet.modes_for(Game.CHESS)
	_check(not modes.is_empty(), "o xadrez tem modo para oferecer")
	_equals(modes[0], Game.Mode.SOLO, "contra o bot vem primeiro: é o que começa na hora")
	_equals(
		modes[modes.size() - 1], Game.Mode.ONLINE if Net.relay_available() else Game.Mode.HOTSEAT,
		"e a sala por último, quando existe"
	)
	_equals(sheet._mode_box.get_child_count(), modes.size(), "um cartão por modo disponível")
	_check((sheet._mode_box.get_child(0) as ModeCard).chosen, "com o primeiro marcado")
	_equals(sheet.mode, modes[0], "e a folha abre no primeiro")

	# Jogou num modo, a folha deste jogo volta nele — e a de outro jogo, não.
	sheet.select_mode(Game.Mode.HOTSEAT)
	sheet._start.pressed.emit()
	sheet.close()
	sheet.open(Game.CHESS)
	_equals(sheet.mode, Game.Mode.HOTSEAT, "a folha reabre no último modo do jogo")
	sheet.close()
	sheet.open(Game.CHECKERS)
	_equals(sheet.mode, GameSheet.modes_for(Game.CHECKERS)[0], "e o outro jogo não herda a escolha")
	sheet.close()

	# No computador não há "mesmo aparelho": a folha não oferece, e quem jogou
	# assim no celular reabre no primeiro modo.
	Game.desktop = true
	_check(Game.Mode.HOTSEAT not in GameSheet.modes_for(Game.CHESS), "no computador o xadrez não oferece o mesmo aparelho")
	for entry: Dictionary in Game.GAMES:
		if Game.Mode.HOTSEAT in entry.get("modes", []):
			_check(Game.playable(entry["id"]), "e %s continua jogável" % entry["id"])
	sheet.open(Game.CHESS)
	_equals(sheet.mode, GameSheet.modes_for(Game.CHESS)[0], "e a folha reabre no primeiro modo")
	sheet.close()
	Game.desktop = false
	Prefs.forget_modes()
	sheet.open(Game.CHESS)
	var rhythms := sheet._clock.find_children("*", "Button", true, false)
	_equals(rhythms.size(), Game.TIME_CONTROLS.size(), "um botão por ritmo")
	_equals(sheet._clock.get_child_count(), 2, "cinco ritmos em duas linhas cheias")

	rhythms[1].pressed.emit()
	_equals(Game.time_control, 1, "escolher o ritmo grava a escolha")
	_equals(Game.clock_initial(), 90.0, "1:30 são 90 segundos")
	_equals(rhythms[1].theme_type_variation, &"ChipSelected", "o escolhido fica marcado")
	_equals(rhythms[0].theme_type_variation, &"ChipButton", "e os outros não")

	# Damas não tem relógio: a seção inteira sai, e a escolha continua gravada em
	# `Game` — ela mora lá, não na tela.
	sheet.open(Game.CHECKERS)
	await get_tree().process_frame
	_check(not sheet._section("clock").visible, "damas esconde a escolha de ritmo")
	_equals(Game.has_clock(), false, "e damas nunca tem relógio")
	sheet.open(Game.CHESS)
	await get_tree().process_frame
	_check(sheet._section("clock").visible, "e a escolha volta no xadrez")

	# O formato serve três jogos com a mesma seção: rodadas, regra da sinuca e a
	# regra da casa do Uno.
	sheet.open(Game.UNO)
	await get_tree().process_frame
	_check(sheet._section("format").visible, "o Uno pergunta o formato")
	_check(sheet._section("players").visible, "e o tamanho da mesa")
	_equals(sheet._players.get_child_count(), 5, "de 2 a 6 jogadores")

	# Contra o bot o painel troca de seções: nível e cor entram, "quem pode
	# entrar" sai.
	sheet.open(Game.CHESS, Game.Mode.SOLO)
	await get_tree().process_frame
	_equals(sheet.mode, Game.Mode.SOLO, "a folha abre no modo pedido")
	_check(sheet._section("level").visible, "contra o bot o nível aparece")
	_check(sheet._section("side").visible, "e a escolha de cor")
	_check(not sheet._section("visibility").visible, "sem sala, sem quem pode entrar")
	# Xadrez: seletor de título (− título +), do iniciante ao grande mestre.
	Game.chess_level = 0
	sheet._build_levels()
	_equals(sheet._title_label.text, "Iniciante", "o seletor começa no título escolhido")
	_check(sheet._levels.get_child(0).disabled, "abaixo de iniciante não há")
	for _i in Bot.CHESS_LEVELS.size() + 2:
		sheet._levels.get_child(2).pressed.emit()
	_equals(Game.chess_level, Bot.CHESS_LEVELS.size() - 1, "subir para no último título")
	_equals(sheet._title_label.text, "Grande Mestre", "que é grande mestre")
	_equals(sheet._elo_label.text, "Elo 2500", "com o Elo")
	_check(sheet._levels.get_child(2).disabled, "e acima dele não há")
	# A cor escolhida é a do jogador; o que fica guardado é a do bot.
	sheet._sides.get_child(1).pressed.emit()
	_equals(Game.bot_side, Board.Side.WHITE, "escolher pretas deixa as brancas com o bot")
	sheet._sides.get_child(0).pressed.emit()
	_equals(Game.bot_side, Board.Side.BLACK, "e vice-versa")
	_check(sheet._start.text.begins_with("Jogar"), "fora de rede o botão diz jogar (obtido: '%s')" % sheet._start.text)

	if Net.relay_available():
		sheet.select_mode(Game.Mode.ONLINE)
		await get_tree().process_frame
		_check(sheet._section("visibility").visible, "numa sala quem pode entrar volta")
		_check(not sheet._section("level").visible, "e o nível some")
		_check(sheet._start.text.to_upper().contains("CRIAR"), "e o botão diz criar sala")

	var heard := [0]
	sheet.confirmed.connect(func(_mode: int) -> void: heard[0] += 1)
	sheet._start.pressed.emit()
	_equals(heard[0], 1, "o botão avisa quem abriu a folha, em vez de navegar sozinho")

	# "Como jogar" abre por cima da folha, e o gesto de voltar fecha só a página:
	# a folha continua aberta, com o que já estava escolhido.
	_check(sheet._rules_link.visible, "a folha tem o botão de regras")
	var page := sheet.open_rules()
	await get_tree().process_frame
	_equals(page.doc.title, Game.game_title(Game.CHESS), "que abre as regras do jogo da folha")
	Nav.go_back()
	await get_tree().process_frame
	# Fecha descendo, e só sai da árvore no fim da animação.
	_check(not page.is_open(), "o gesto de voltar fecha a página")
	_check(sheet.is_open(), "e deixa a folha aberta")

	sheet.close()
	await get_tree().process_frame
	_check(not sheet.is_open(), "fechar fecha")
	sheet.free()
	await get_tree().process_frame
	Game.time_control = 0


## A lista pública é opt-in e o padrão é privado. Verificado contra o relay de
## verdade porque o que está em jogo é o acordo entre o campo `listed` do
## cliente e o filtro do servidor — os dois lados podem estar certos sozinhos e
## errados juntos.
func _probe_room_list() -> void:
	print("lista de salas")
	if not Net.relay_available():
		print("  (sem relay configurado — pulando)")
		return

	var address := Net.rooms_url()
	_check(address.ends_with("/rooms"), "endereço da lista sai do endereço do relay")

	var private_code := Pairing.generate_code()
	Game.game_id = Game.CHESS
	Net.time_control = 0
	Net.host_relay(Game.CHESS, private_code, false)
	await _wait_for_room()
	var listing := await _fetch_rooms(address)
	_check(
		not _codes(listing).has(private_code),
		"sala privada não aparece na lista"
	)
	Net.leave()

	var public_code := Pairing.generate_code()
	Net.time_control = 2
	Net.host_relay(Game.CHESS, public_code, true)
	await _wait_for_room()
	listing = await _fetch_rooms(address)
	_check(_codes(listing).has(public_code), "sala pública aparece")
	for entry in listing:
		if str(entry.get("code", "")) == public_code:
			_equals(str(entry.get("game", "")), "chess", "com o jogo")
			_equals(int(entry.get("tc", -1)), 2, "e com o ritmo")
	Net.leave()
	await get_tree().process_frame


func _wait_for_room() -> void:
	for _i in 200:
		if Pairing.relay.state() == RelayBridge.State.WAITING:
			return
		await get_tree().process_frame
	_failures += 1
	printerr("  FAIL a sala não abriu a tempo")


func _fetch_rooms(address: String) -> Array:
	var request := HTTPRequest.new()
	add_child(request)
	request.request(address)
	var result: Array = await request.request_completed
	request.queue_free()
	if int(result[1]) != 200:
		_failures += 1
		printerr("  FAIL a lista respondeu %d" % int(result[1]))
		return []
	var parsed: Variant = JSON.parse_string((result[3] as PackedByteArray).get_string_from_utf8())
	return Array(parsed.get("rooms", [])) if parsed is Dictionary else []


func _codes(rooms: Array) -> PackedStringArray:
	var codes := PackedStringArray()
	for entry in rooms:
		codes.append(str(entry.get("code", "")))
	return codes


func _probe_host() -> void:
	print("anfitrião")
	Game.mode = Game.Mode.ONLINE
	Game.role = Game.Role.HOST
	Game.game_id = Game.CHESS
	var screen := PAIRING_SCENE.instantiate()
	add_child(screen)
	await get_tree().process_frame

	var code: String = screen.get_node("%CodeLabel").text
	_equals(code.length(), Pairing.CODE_LENGTH, "código de %d caracteres" % Pairing.CODE_LENGTH)
	_equals(screen.get_node("%HostPanel").visible, true, "painel do anfitrião visível")
	_equals(Net.is_host, true, "papel de anfitrião")

	# A tela não pode ficar parada esperando rádio antes de mostrar o código: o
	# fluxo antigo bloqueava até 8s no hotspot, e o jogador via uma tela morta.
	_check(not code.is_empty(), "código pronto no primeiro quadro")

	# O QR carrega o nome da sala, e só. Endereço, porta e credenciais de Wi-Fi
	# saíram junto com a partida por ligação direta.
	var info := Pairing.parse_payload(screen.get_node("%QrCode").payload)
	_check(not info.is_empty(), "payload do QR é válido")
	if not info.is_empty():
		_equals(info["code"], code, "payload carrega o mesmo código")
		_equals(info["game"], Game.CHESS, "payload carrega o jogo")
		_equals(info.size(), 2, "e nada além disso")

	_equals(Net._expected_code, code, "o código chegou ao link")

	# O QR começa escondido: ele ocupa meia tela e serve a um caminho só — o outro
	# aparelho apontando a câmera —, enquanto o código serve a todos.
	_check(not screen.get_node("%QrCard").visible, "o QR começa escondido")
	screen.get_node("%QrButton").pressed.emit()
	_check(screen.get_node("%QrCard").visible, "e Mostrar QR mostra")
	screen.get_node("%CopyButton").pressed.emit()
	if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		_equals(DisplayServer.clipboard_get(), code, "Copiar leva o código para a área de transferência")
	_equals(screen.get_node("%Seats").capacity, maxi(Game.players_of(), 2), "a mesa tem a lotação do jogo")
	_check(screen.get_node("%Seats").present.has(0), "com o anfitrião sentado")

	# Chamar para esta sala: quem já está sentado (pela conta ou pela presença)
	# não aparece; quem está online fora daqui, sim.
	Friends.list = [
		{"id": "sentadosentado1", "name": "Sentada"},
		{"id": "nasalanasalana1", "name": "Na sala"},
		{"id": "livrelivrelivr1", "name": "Livre"},
		{"id": "offlineoffline1", "name": "Offline"},
	]
	Friends.online = {
		"sentadosentado1": {"id": "sentadosentado1", "game": "", "room": "", "playing": false},
		"nasalanasalana1": {"id": "nasalanasalana1", "game": "chess", "room": code, "playing": false},
		"livrelivrelivr1": {"id": "livrelivrelivr1", "game": "", "room": "", "playing": false},
	}
	Net.verified_seats = {1: {"user": "sentadosentado1", "avatar": "", "elo": 0}}
	var callable: Array = screen._invitable().map(func(friend: Dictionary) -> String: return str(friend["id"]))
	_equals(callable, ["livrelivrelivr1"], "chamar lista só quem está online e fora da sala")
	Friends.list = []
	Friends.online = {}
	Net.verified_seats = {}

	screen.queue_free()
	await get_tree().process_frame
	Game.reset_to_menu()


## Entrar numa partida é uma tela própria, alcançada pelo botão da tela inicial e
## sem passar pela escolha do jogo: o painel é o mesmo nó nas quatro portas de
## entrada (sala da lista, código, QR, NFC), e todas terminam na mesma chamada ao
## link.
func _probe_guest() -> void:
	print("convidado")
	Game.reset_to_menu()
	Game.game_id = Game.CHESS
	var screen := JOIN_SCENE.instantiate()
	add_child(screen)
	await get_tree().process_frame
	if not Net.relay_available():
		print("  (sem relay configurado — pulando)")
		screen.free()
		return

	var panel: JoinPanel = screen.get_node("%JoinPanel")
	var field: CodeInput = panel.get_node("%CodeInput")

	# Código com o tamanho errado nunca chega ao transporte. Os campos vêm do
	# painel, e não da tela: `%` só enxerga dentro da cena que declarou o nome, e
	# o painel é uma cena própria — é o que o torna reusável sem que a tela
	# precise conhecer as peças dele.
	# Sem botão de entrar: o caminho do Bluetooth é quem pode pedir com o campo
	# pela metade.
	field.set_code("ABC")
	panel.get_node("%BluetoothButton").pressed.emit()
	await get_tree().process_frame
	# A recusa vai para o toast do topo, não para a linha de status: é ali que o
	# rodapé enterrava os erros, entre uma mensagem de progresso e outra.
	var toast: Banner = screen.get_node("%Toast")
	_check(
		toast._message.contains(str(Pairing.CODE_LENGTH)),
		"código curto é recusado no toast (obtido: '%s')" % toast._message
	)

	# Seis casas cheias entram sozinhas: quem acabou de digitar o código inteiro não
	# deveria ter de procurar um botão. E o que é digitado em minúsculas vira
	# maiúscula na tela — converter só no envio deixaria o jogador lendo um código
	# diferente do que mandou.
	field.set_code("zzz999")
	await get_tree().process_frame
	_equals(field.code, "ZZZ999", "o que é digitado em minúsculas vira maiúscula no campo")
	_equals(Net._expected_code, "ZZZ999", "e a sexta casa procura a sala sem passar pelo botão")
	_equals(Net.is_host, false, "e o papel é de convidado")
	_equals(Game.role, Game.Role.GUEST, "com o papel gravado antes de sair da tela")

	# Uma sala da lista carrega o jogo junto com o código, então tocar nela
	# responde as duas perguntas de uma vez — inclusive quando o jogo é outro.
	Net.leave()
	panel._joining = false
	panel.show_rooms([{"code": "AB12CD", "game": "checkers", "tc": 0, "age": 30}])
	var rooms := panel.get_node("%RoomRows").get_children()
	var card: RoomCard = rooms[rooms.size() - 1]
	_equals(card.code, "AB12CD", "a sala vira um cartão na lista")
	card.pressed.emit()
	await get_tree().process_frame
	_equals(Net._expected_code, "AB12CD", "tocar na sala procura o código dela")
	_equals(Game.game_id, Game.CHECKERS, "e leva o jogo da sala, não o que estava escolhido")

	# Ao vivo: só os jogos que já têm tela de espectador, e o toque vai assistir.
	Net.leave()
	panel._joining = false
	panel.show_live([
		{"code": "LIVE01", "game": "chess", "tc": 0, "host": "Ana", "watchers": 2},
		{"code": "LIVE02", "game": "ludo", "tc": 0, "watchers": 0},
	])
	var live := panel.get_node("%LiveRows").get_children()
	_equals(live.size(), 1, "a lista ao vivo mostra só jogo que dá para assistir")
	_check(panel.get_node("%LiveCaption").visible, "com o título da seção")
	(live[0] as RoomCard).pressed.emit()
	await get_tree().process_frame
	_equals(Net._expected_code, "LIVE01", "tocar na partida ao vivo vai assistir")
	_check(Net.is_spectator, "como espectador")
	panel.show_live([])
	_check(not panel.get_node("%LiveCaption").visible, "sem partida ao vivo a seção some")

	_check(panel.find_child("WatchButton", true, false) == null, "assistir não é mais um botão ao lado do código")
	_check(panel.find_child("JoinButton", true, false) == null, "nem entrar: a sexta casa entra")

	Net.leave()
	panel._joining = false
	panel._watch_room("LIVE01")
	await get_tree().process_frame

	# Jogo sem tela de espectador é recusado assim que o relay diz qual é.
	panel._on_watching("ludo", 4)
	await get_tree().process_frame
	_check(
		toast._message.contains("não está disponível"),
		"assistir Ludo é recusado com o motivo (obtido: '%s')" % toast._message
	)
	_check(not Net.is_spectator, "e a sala é deixada")

	# Criar sala tem um caminho só: a folha de um jogo, na aba Jogos. Daqui, o
	# link leva para lá.
	Net.leave()
	panel._joining = false
	_check(panel.find_child("CreateRow", true, false) == null, "a fileira de criar sala saiu da aba")
	# A tela trocaria de cena de verdade, e a cena corrente aqui é a própria sonda:
	# marcada como "já saindo", ela não navega, e o que se confere é o pedido.
	screen._leaving = true
	var asked := [0]
	panel.create_requested.connect(func() -> void: asked[0] += 1)
	panel.get_node("%CreateLink").pressed.emit()
	_equals(asked[0], 1, "Criar a minha pede a aba Jogos")

	screen.free()
	await get_tree().process_frame
	Game.reset_to_menu()
	Game.game_id = Game.CHESS


## A partida sem internet pelas duas telas, com o Bluetooth falso no lugar do
## plugin. O rádio de verdade só se prova com dois celulares; o que se prova aqui
## é que as telas oferecem o caminho, que ele leva o marcador certo no QR, e que o
## modo de uma partida não vaza para a seguinte.
func _probe_bluetooth() -> void:
	print("sem internet (Bluetooth)")
	var online := Pairing.parse_payload(Pairing.build_payload(Game.CHESS, "ABC234"))
	_check(not online.has("bluetooth"), "o payload de sempre não pede Bluetooth")
	var offline := Pairing.parse_payload(Pairing.build_payload(Game.CHESS, "ABC234", true))
	_equals(offline.get("bluetooth"), true, "o da sala sem internet pede")
	_equals(offline.get("code"), "ABC234", "com o mesmo código")
	_equals(Pairing.parse_payload("XDM3|chess|ABC234|X"), {}, "quarto campo desconhecido é recusado")

	# Sem o plugin, como neste PC, ninguém oferece o que não vai acontecer.
	Game.reset_to_menu()
	Game.mode = Game.Mode.ONLINE
	Game.role = Game.Role.HOST
	Game.game_id = Game.CHESS
	var bare := PAIRING_SCENE.instantiate()
	add_child(bare)
	await get_tree().process_frame
	_check(bare.find_child("BluetoothButton", true, false) == null, "sem rádio, a tela de criar não oferece o Bluetooth")
	bare.free()
	Game.reset_to_menu()

	Pairing.ble.use_plugin(FakeBle.new({}))

	# Anfitrião: a sala abre pela internet, e o botão a troca, com o mesmo código.
	Game.mode = Game.Mode.ONLINE
	Game.role = Game.Role.HOST
	Game.game_id = Game.CHESS
	var host := PAIRING_SCENE.instantiate()
	add_child(host)
	await get_tree().process_frame
	var button: Button = host.find_child("BluetoothButton", true, false)
	_check(button != null, "com rádio, a tela de criar oferece o Bluetooth")
	if button != null:
		var code: String = host.get_node("%CodeLabel").text
		button.pressed.emit()
		await _frames(5)
		_check(Pairing.relay.via_bluetooth, "tocar troca a sala para o Bluetooth")
		_equals(Pairing.relay.state(), RelayBridge.State.WAITING, "e ela abre sem internet")
		var info := Pairing.parse_payload(host.get_node("%QrCode").payload)
		_equals(info.get("bluetooth"), true, "o QR manda o convidado pelo Bluetooth")
		_equals(info.get("code"), code, "com o mesmo código")
		_check(host.get_node("%HostHint").text.contains("Bluetooth"), "e a dica diz o que fazer no outro celular")
		_equals(button.text, "Voltar para a internet", "o botão desfaz a troca")
		button.pressed.emit()
		await get_tree().process_frame
		_check(not Pairing.relay.via_bluetooth, "e voltar põe a sala na internet de novo")
		_check(not Pairing.parse_payload(host.get_node("%QrCode").payload).has("bluetooth"), "com o QR de sempre")
		button.pressed.emit()
		await _frames(2)
	host.free()
	Game.reset_to_menu()
	_check(not Pairing.relay.via_bluetooth, "sair da partida esquece o Bluetooth")

	# Convidado: o mesmo código, pelo botão do Bluetooth.
	Game.game_id = Game.CHESS
	var join := JOIN_SCENE.instantiate()
	add_child(join)
	await get_tree().process_frame
	if not Net.relay_available():
		print("  (sem relay configurado — pulando o convidado)")
		join.free()
		return
	var panel: JoinPanel = join.get_node("%JoinPanel")
	var guest_button: Button = panel.find_child("BluetoothButton", true, false)
	_check(guest_button != null, "a tela de entrar oferece o Bluetooth")
	if guest_button != null:
		# A sexta casa já entra pela internet sozinha; desfaz para testar o botão.
		panel.get_node("%CodeInput").set_code("QQQ777")
		await get_tree().process_frame
		Net.leave()
		panel._joining = false
		guest_button.pressed.emit()
		await _frames(2)
		_check(Pairing.relay.via_bluetooth, "o botão procura a sala pelo Bluetooth")
		var toast: Banner = join.get_node("%Toast")
		for _i in 30:
			if toast._message.contains("por perto"):
				break
			await get_tree().process_frame
		_check(
			toast._message.contains("por perto"),
			"sala que não está por perto é recusada com o motivo (obtido: '%s')" % toast._message
		)

	Net.leave()
	panel._joining = false
	panel.join_payload({"game": Game.CHECKERS, "code": "QQQ777", "bluetooth": true})
	await get_tree().process_frame
	_check(Pairing.relay.via_bluetooth, "o QR de uma sala sem internet entra pelo Bluetooth")
	_equals(Net._expected_code, "QQQ777", "na sala do QR")
	Net.leave()
	panel._joining = false
	panel.join_payload({"game": Game.CHESS, "code": "QQQ777"})
	await get_tree().process_frame
	_check(not Pairing.relay.via_bluetooth, "e o QR de sempre, pela internet")

	join.free()
	await get_tree().process_frame
	Game.reset_to_menu()
	Game.game_id = Game.CHESS


func _frames(count: int) -> void:
	for _i in count:
		await get_tree().process_frame


func _equals(actual: Variant, expected: Variant, label: String) -> void:
	if actual == expected:
		print("  ok   %s" % label)
	else:
		_failures += 1
		printerr("  FAIL %s (esperado %s, obtido %s)" % [label, expected, actual])


func _check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   %s" % label)
	else:
		_failures += 1
		printerr("  FAIL %s" % label)


## A coluna da direita do menu na tela larga. Sem conta, um aviso em cada seção;
## com conta, quem está online primeiro, até `MAX_FRIENDS`, e só as missões do dia.
## O token é trocado e devolvido sem esperar quadro: nada chega a usá-lo na rede.
func _probe_aside() -> void:
	var saved_token := Account.token
	var saved_list := Friends.list
	var saved_online := Friends.online
	var saved_missions := Account.missions
	var aside := MenuAside.new()
	add_child(aside)
	Account.token = ""
	aside.fill_friends()
	aside.fill_missions()
	_check(aside._friends.get_child(0) is Label, "sem conta, a coluna diz por que não há amigos")
	_check(aside._missions.get_child(0) is Label, "e por que não há missões")

	Account.token = "falso"
	Friends.list = []
	for index in 7:
		Friends.list.append({"id": "f%d" % index, "name": "Amigo %d" % index, "look": {}})
	Friends.online = {"f5": {}}
	Account.missions = [
		{"key": "d1", "track": "daily", "kind": "win", "target": 2, "progress": 2, "reward_coins": 40},
		{"key": "d2", "track": "daily", "kind": "play", "target": 1, "progress": 0, "reward_coins": 25},
		{"key": "p1", "track": "perm", "kind": "win", "target": 50, "progress": 3, "reward_coins": 100},
	]
	aside.fill_friends()
	aside.fill_missions()
	var rows := aside._friends.get_children()
	_equals(rows.size(), MenuAside.MAX_FRIENDS, "no máximo cinco amigos")
	_equals(rows[0].get_meta(&"friend_id"), "f5", "quem está online vem primeiro")
	_equals(aside._online.text, "1 online", "e a conta de online no título")
	var opened: Array[String] = []
	aside.friend_pressed.connect(func(id: String) -> void: opened.append(id))
	(rows[0] as Button).pressed.emit()
	_equals(opened, ["f5"] as Array[String], "tocar no amigo pede a conversa com ele")
	var cards := aside._missions.get_children()
	_equals(cards.size(), 2, "só as missões do dia")
	_check(cards[0].find_child("Claim", true, false) != null, "a completa tem o botão de resgatar")
	_check(cards[1].find_child("Claim", true, false) == null, "a em andamento não")
	_equals(aside._ready_count.text, "1 pronta", "e o título conta as prontas")
	_equals(aside._all_friends.text, "Ver todos", "sem pedido, só \"Ver todos\"")
	var saved_requests := Friends.requests
	Friends.requests = {"incoming": [{"id": "r1"}, {"id": "r2"}], "outgoing": []}
	aside.fill_friends()
	_equals(aside._all_friends.text, "Ver todos · 2 pedidos", "os pedidos recebidos vão para o botão da gaveta")
	Friends.requests = saved_requests

	Account.token = saved_token
	Friends.list = saved_list
	Friends.online = saved_online
	Account.missions = saved_missions
	aside.free()


## A partida de xadrez na tela larga: os lances e a fileira de encerrar vão para a
## coluna da direita (`MatchAside`), e a faixa de baixo some. Estreitando, tudo
## volta para baixo do tabuleiro. Num `SubViewport` porque quem decide é o tamanho
## do viewport, e a janela do teste é de celular.
func _key(code: Key) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	return event


func _probe_match_wide() -> void:
	Game.bot_level = 1
	Game.bot_side = Board.Side.BLACK
	Game.start_solo(Game.CHESS)
	var stage := SubViewport.new()
	stage.size = Vector2i(1280, 800)
	add_child(stage)
	var game: Node = load("res://scenes/match.tscn").instantiate()
	stage.add_child(game)
	await get_tree().process_frame
	await get_tree().process_frame

	_check(game._wide, "1280 de largura: a partida está na tela larga")
	var aside: MatchAside = game._aside
	_check(aside != null and aside.is_inside_tree(), "com a coluna da direita")
	_check(aside.is_ancestor_of(game._end_row), "e a fileira de encerrar dentro dela")
	_check(not game._moves_strip.visible, "a faixa de lances de baixo some")
	for san in ["e4", "e5"]:
		for move in game._ruleset.generate_moves(game._state):
			if game._ruleset.notation(game._state, move) == san:
				game._bot_pending = true
				game._play(move, false)
				break
	_equals(aside.moves.moves, PackedStringArray(["e4", "e5"]), "a lista da coluna acompanha os lances")
	var area: Control = game.get_node("%Board").get_parent()
	var column: Control = area.get_parent()
	_equals(column.custom_minimum_size.x, area.custom_minimum_size.y, "os cartões ficam da largura do tabuleiro")

	# As setas andam pela partida sem mexer nela.
	var board: BoardView = game.get_node("%Board")
	var live_squares := (game._state.squares as PackedInt32Array).duplicate()
	game._unhandled_key_input(_key(KEY_LEFT))
	_equals(game._view_ply, 1, "← volta um lance")
	_equals(aside.moves.viewing, 1, "e a lista contorna o lance mostrado")
	_check(aside._viewing_hint.visible, "e avisa que é uma posição passada")
	_check(board.state != game._state, "o tabuleiro mostra outra posição")
	_equals(board.last_move, PackedInt32Array(game._state.history[0]["p"]), "com o lance que levou a ela marcado")
	_equals(game._state.history.size(), 2, "e a partida segue com os dois lances")
	game._unhandled_key_input(_key(KEY_HOME))
	_equals(game._view_ply, 0, "Home vai ao começo")
	_equals(board.last_move, PackedInt32Array(), "sem lance marcado")
	game._unhandled_key_input(_key(KEY_LEFT))
	_equals(game._view_ply, 0, "e ← no começo fica no começo")
	game._unhandled_key_input(_key(KEY_END))
	_equals(game._view_ply, -1, "End volta à posição de agora")
	_equals(board.state.squares, live_squares, "com as peças de agora")
	_check(not aside._viewing_hint.visible, "e sem o aviso")
	aside.moves.picked.emit(1)
	_equals(game._view_ply, 1, "tocar num lance da lista vai até ele")
	game._on_square_tapped(Board.NO_SQUARE)
	_equals(game._view_ply, -1, "e tocar no tabuleiro traz a posição de agora")
	game._unhandled_key_input(_key(KEY_LEFT))
	for move in game._ruleset.generate_moves(game._state):
		if game._ruleset.notation(game._state, move) == "d4":
			game._play(move, false)
			break
	_equals(game._view_ply, -1, "um lance novo volta à posição de agora")
	_equals(board.state, game._state, "e o tabuleiro é o da partida")
	_equals(aside.chat, null, "contra o bot não há conversa na coluna")

	stage.size = Vector2i(432, 768)
	await get_tree().process_frame
	_check(not game._wide, "432 de largura: de volta ao celular")
	_equals(game._aside, null, "sem coluna")
	_equals(game._end_row.get_parent(), column, "a fileira de encerrar volta para baixo do tabuleiro")
	_check(game._moves_strip.visible, "e a faixa de lances volta")
	_equals(column.get_parent().get_parent().name, &"Shell", "e a área volta para o lugar")
	_equals(game.get_node_or_null(^"%Board"), area.get_child(0), "e o %Board continua achável pelo nome")
	game.set_process(false)
	stage.queue_free()
	await get_tree().process_frame

	# Uma partida no mesmo aparelho que chegue ao computador (retomada) fica de pé.
	Game.desktop = true
	Game.start_hotseat(Game.CHECKERS)
	stage = SubViewport.new()
	stage.size = Vector2i(1280, 800)
	add_child(stage)
	game = load("res://scenes/match.tscn").instantiate()
	stage.add_child(game)
	await get_tree().process_frame
	_check(not game._table_mode, "no computador não há modo mesa")
	_check(not game.get_node("%TopTag").upside_down, "e o cartão de cima fica de pé")
	game.set_process(false)
	stage.queue_free()
	await get_tree().process_frame
	Game.desktop = false
	Game.reset_to_menu()
