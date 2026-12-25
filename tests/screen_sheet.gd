extends Node

## Renderiza as telas do jogo fora do editor, para julgar mudanças visuais sem
## depender do aparelho.
##
##   godot --path . res://tests/screen_sheet.tscn
##
## Não roda com `--headless` (o palco volta preto). O tamanho da janela não
## importa: a cena é desenhada num palco de tamanho fixo (`shot_stage.gd`).
##
## Salva em user://shots/. Com `SHOT=01c` na variável de ambiente, só os prints
## cujo nome começa por isso — para conferir uma tela sem esperar as outras trinta.

const SHOTS := [
	["res://scenes/main_menu.tscn", "00_boas_vindas"],
	["res://scenes/main_menu.tscn", "01_jogos"],
	["res://scenes/game_page.tscn", "01b_pagina"],
	["res://scenes/main_menu.tscn", "01c_voltar"],
	["res://scenes/game_page.tscn", "01d_como_jogar"],
	["res://scenes/main_menu.tscn", "01e_favoritos"],
	["res://scenes/main_menu.tscn", "01f_bonus_diario"],
	["res://scenes/main_menu.tscn", "01j_manutencao"],
	["res://scenes/game_page.tscn", "01k_pagina_manutencao"],
	["res://scenes/game_page.tscn", "01l_pagina_salas"],
	["res://scenes/game_page.tscn", "01m_pagina_salas_faixa"],
	["res://scenes/game_page.tscn", "01n_pagina_sem_salas"],
	["res://scenes/match.tscn", "02b_regras_mesa"],
	["res://scenes/match.tscn", "02_xadrez"],
	["res://scenes/match.tscn", "03_damas"],
	["res://scenes/pairing.tscn", "04_criar"],
	["res://scenes/pairing.tscn", "04b_sala_visual"],
	["res://scenes/pairing.tscn", "04c_sala_trocar_visual"],
	["res://scenes/pairing.tscn", "04d_sala_trocar_kart"],
	["res://scenes/join.tscn", "05_entrar"],
	["res://scenes/join.tscn", "05b_espera"],
	["res://scenes/match.tscn", "06_capturas"],
	["res://scenes/match.tscn", "07_material"],
	["res://scenes/game_page.tscn", "08_pagina_ritmo"],
	["res://scenes/match.tscn", "09_revanche"],
	["res://scenes/match.tscn", "10_planejado"],
	["res://scenes/match.tscn", "11_arrasto"],
	["res://scenes/match.tscn", "12_salto"],
	["res://scenes/game_page.tscn", "13_pagina_bot"],
	["res://scenes/match.tscn", "14_bot"],
	["res://scenes/battleship_match.tscn", "15_frota"],
	["res://scenes/battleship_match.tscn", "16_naval"],
	["res://scenes/ludo_match.tscn", "17_ludo"],
	["res://scenes/ludo_match.tscn", "17b_ludo_bots"],
	["res://scenes/ludo_match.tscn", "17c_ludo_andando"],
	["res://scenes/ludo_match.tscn", "17d_ludo_pilha"],
	["res://scenes/settings.tscn", "18_ajustes"],
	["res://scenes/settings.tscn", "18o_ajustes_fim"],
	["res://scenes/settings.tscn", "18b_historico"],
	["res://scenes/shop.tscn", "18c_loja"],
	["res://scenes/shop.tscn", "18d_loja_tabuleiro"],
	["res://scenes/shop.tscn", "18e_loja_pecas"],
	["res://scenes/shop.tscn", "18e2_loja_acabamento"],
	["res://scenes/shop.tscn", "18f_loja_taco"],
	["res://scenes/shop.tscn", "18g_loja_perfil"],
	["res://scenes/shop.tscn", "18q_loja_cartas"],
	["res://scenes/settings.tscn", "18h_voce_capa"],
	["res://scenes/settings.tscn", "18i_missoes"],
	["res://scenes/settings.tscn", "18j_missoes_conquistas"],
	["res://scenes/settings.tscn", "18k_missoes_evento"],
	["res://scenes/main_menu.tscn", "01h_missoes_inicio"],
	["res://scenes/main_menu.tscn", "01i_missoes_folha"],
	["res://scenes/settings.tscn", "18l_presentes"],
	["res://scenes/settings.tscn", "18m_presentes_aberto"],
	["res://scenes/settings.tscn", "18t_avatar"],
	["res://scenes/shop.tscn", "18n_presentear"],
	["res://scenes/shop.tscn", "18r_loja_item"],
	["res://scenes/shop.tscn", "18u_loja_avatar"],
	["res://scenes/shop.tscn", "18v_loja_avatar_chapeu"],
	["res://scenes/shop.tscn", "18w_loja_avatar_item"],
	["res://scenes/shop.tscn", "18s_loja_item_faltam"],
	["res://scenes/main_menu.tscn", "34_perfil_amigo"],
	["res://scenes/main_menu.tscn", "34b_gaveta_amigos"],
	# O perfil com a moldura e a capa animadas, em três instantes (0, 0,4 e 0,8 s).
	["res://scenes/main_menu.tscn", "34d_perfil_presentinho"],
	["res://scenes/main_menu.tscn", "34c_perfil_animado_0"],
	["res://scenes/main_menu.tscn", "34c_perfil_animado_1"],
	["res://scenes/main_menu.tscn", "34c_perfil_animado_2"],
	["res://scenes/game_page.tscn", "19_pagina_metropole"],
	["res://scenes/game_page.tscn", "19b_pagina_uno"],
	["res://scenes/pool_match.tscn", "22_sinuca"],
	["res://scenes/pool_match.tscn", "22b_sinuca_bola8"],
	["res://scenes/match.tscn", "24_assistindo"],
	["res://scenes/bowling_match.tscn", "25_boliche"],
	["res://scenes/bowling_match.tscn", "25b_boliche_balanco"],
	["res://scenes/bowling_match.tscn", "25c_boliche_bola"],
	["res://scenes/bowling_match.tscn", "25e_boliche_soltou"],
	["res://scenes/match.tscn", "26_conversa"],
	["res://scenes/match.tscn", "26b_conversa_assistindo"],
	["res://scenes/ludo_match.tscn", "26c_conversa_aviso"],
	["res://scenes/ludo_match.tscn", "26d_conversa_deitada"],
	["res://scenes/match.tscn", "26e_reacao_xadrez"],
	["res://scenes/ludo_match.tscn", "26f_reacao_ludo"],
	["res://scenes/match.tscn", "27_aviso_xadrez"],
	# Online, cada metade do tabuleiro com a skin de quem joga com aquela cor.
	["res://scenes/match.tscn", "29_xadrez_dividido"],
	["res://scenes/match.tscn", "29b_damas_dividido"],
	["res://scenes/match.tscn", "29c_xadrez_dividido_pretas"],
	["res://scenes/match.tscn", "31_pecas_divididas"],
	["res://scenes/match.tscn", "33_conjuntos_divididos"],
	["res://scenes/match.tscn", "35_etiqueta_perfil"],
	["res://scenes/game_page.tscn", "36_pagina_kart"],
	["res://scenes/kart_match.tscn", "36b_kart_largada"],
	["res://scenes/kart_match.tscn", "36c_kart_corrida"],
	["res://scenes/kart_match.tscn", "36d_kart_resultado"],
	["res://scenes/kart_match.tscn", "36e_kart_podio"],
	["res://scenes/kart_match.tscn", "38_fim_kart"],
	["res://scenes/kart_match.tscn", "38b_fim_loja"],
	["res://scenes/kart_match.tscn", "38c_fim_loja_item"],
	["res://scenes/kart_match.tscn", "38d_fim_garagem"],
	["res://scenes/kart_match.tscn", "38e_fim_loja_avatar"],
	["res://scenes/kart_match.tscn", "38f_fim_cores"],
	["res://scenes/kart_match.tscn", "38g_fim_loja_perfil"],
	["res://scenes/kart_match.tscn", "38h_fim_avatar_item"],
	["res://scenes/volley_match.tscn", "38i_fim_volei"],
	["res://scenes/battleship_match.tscn", "38j_fim_naval"],
	["res://scenes/kart_match.tscn", "38k_fim_podio"],
	["res://scenes/shop.tscn", "36f_loja_kart"],
	["res://scenes/shop.tscn", "36g_loja_kart_item"],
	["res://scenes/kart_match.tscn", "36h_kart_da_loja"],
	["res://scenes/game_page.tscn", "36i_pagina_campeonato"],
	["res://scenes/game_page.tscn", "36j_pagina_continuar"],
	["res://scenes/kart_match.tscn", "36k_campeonato_tabela"],
	["res://scenes/kart_match.tscn", "36l_campeonato_podio"],
	["res://scenes/game_page.tscn", "36m_pagina_campeonato_sala"],
	["res://scenes/game_page.tscn", "36n_garagem"],
	["res://scenes/game_page.tscn", "36o_garagem_aerofolio"],
	["res://scenes/kart_match.tscn", "36p_kart_com_pecas"],
	["res://scenes/kart_match.tscn", "36q_entre_corridas"],
	["res://scenes/kart_match.tscn", "36r_kart_itens"],
	["res://scenes/kart_match.tscn", "36t_kart_bola_8"],
	["res://scenes/game_page.tscn", "37_pagina_volei"],
]

## Espanhola até a troca em c6: material trocado dos dois lados, então as duas
## faixas de captura aparecem e dá para julgar quanta altura elas custam ao
## tabuleiro — que é a decisão de layout em jogo aqui.
const OPENING := [
	["e2", "e4"], ["e7", "e5"], ["g1", "f3"], ["b8", "c6"],
	["f1", "b5"], ["a7", "a6"], ["b5", "c6"], ["d7", "c6"],
	["e1", "g1"], ["c8", "g4"],
]

const Stage := preload("res://tests/shot_stage.gd")

var _index := -1
## `SHOTS` mais um xadrez e umas damas por tabuleiro da loja (`28_*`, `28b_*`).
var _shots: Array = SHOTS.duplicate()
var _frames := 0
var _scene: Node = null
var _stage: SubViewport = null

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute("user://shots")
	# A folha roda no aparelho de quem a chama, e a tela de boas-vindas depende de
	# uma marca gravada lá. Sem fixá-la, a mesma folha sai diferente na máquina de
	# quem nunca abriu o app — com um painel cobrindo metade dos prints de menu.
	# O print das boas-vindas desfaz a marca sozinho, e só ele.
	Prefs.set_welcomed()
	for id in Cosmetics.of_slot(Cosmetics.BOARD):
		_shots.append(["res://scenes/match.tscn", "28_xadrez_" + id.trim_prefix("board_")])
		_shots.append(["res://scenes/match.tscn", "28b_damas_" + id.trim_prefix("board_")])
	for id in ["ball_chrome", "ball_neon", "ball_crystal", "ball_lava"]:
		_shots.append(["res://scenes/bowling_match.tscn", "25d_bola_" + id.trim_prefix("ball_")])
	for id in Cosmetics.of_slot(Cosmetics.CUE):
		_shots.append(["res://scenes/pool_match.tscn", "22c_taco_" + id.trim_prefix("cue_")])
	for id in Cosmetics.of_slot(Cosmetics.PIECES):
		_shots.append(["res://scenes/match.tscn", "32_conjunto_" + id.trim_prefix("pieces_")])
	for id in Cosmetics.of_slot(Cosmetics.FINISH):
		_shots.append(["res://scenes/match.tscn", "30_pecas_" + id.trim_prefix("finish_")])
		_shots.append(["res://scenes/match.tscn", "30b_damas_" + id.trim_prefix("finish_")])
	_stage = Stage.make(self, PORTRAIT_WINDOW)
	_next()

## Prints que rodam com o aparelho deitado.
##
## O Ludo passou a girar, como Metrópole. A folha desenha tudo numa janela só, e
## uma cena deitada dentro de uma janela em pé sai espremida — a base é 768x432
## e a janela oferecia 432x768. Girar a janela antes de montar a cena é o que o
## aparelho faz de verdade.
##
## Lista explícita, e não `Game.landscape()`: metade dos prints não é de partida
## nenhuma, e ali `game_id` é o resto do print anterior.
const LANDSCAPE_SHOTS := [
	"17_ludo", "17b_ludo_bots", "17c_ludo_andando", "17d_ludo_pilha",
	"22_sinuca", "22b_sinuca_bola8",
	"26c_conversa_aviso", "26d_conversa_deitada", "26f_reacao_ludo",
	"36b_kart_largada", "36c_kart_corrida", "36d_kart_resultado", "36e_kart_podio", "36h_kart_da_loja", "36k_campeonato_tabela", "36l_campeonato_podio", "36p_kart_com_pecas", "36q_entre_corridas", "36r_kart_itens",
	"36t_kart_bola_8",
	"38_fim_kart", "38b_fim_loja", "38c_fim_loja_item", "38d_fim_garagem", "38e_fim_loja_avatar", "38f_fim_cores", "38g_fim_loja_perfil", "38h_fim_avatar_item", "38i_fim_volei", "38k_fim_podio",
]
const PORTRAIT_WINDOW := Vector2i(432, 768)
## Deitado num formato de celular de verdade, e **não** em 16:9.
##
## Era 1280x720, que é exatamente a proporção da base do projeto — e por isso a
## folha era cega justamente para o defeito que a base deitada causa. O tabuleiro
## do Ludo exigia altura igual à própria largura; em 16:9 isso estourava doze
## pixels e não aparecia em print nenhum, e num celular 2.17:1 estourava cento e
## oitenta e cortava metade da tela.
##
## 1560x720 é a proporção de um celular moderno deitado. Um print que só sai certo
## na proporção da base não está conferindo o layout: está conferindo o caso fácil.
const LANDSCAPE_WINDOW := Vector2i(1560, 720)


func _next() -> void:
	if _scene != null:
		# `free()` e não `queue_free()`: a cena deitada desgira a janela no
		# `_exit_tree`, e o adiado roda **depois** do `_ready` da seguinte — a
		# saída de uma desfazia a orientação da outra. É o mesmo tropeço que a
		# folha de Metrópole já tinha registrado.
		_scene.free()
		_scene = null
	_index += 1
	if _index >= _shots.size():
		print("PRONTO ", ProjectSettings.globalize_path("user://shots"))
		get_tree().quit()
		return
	# Pelo nome do print, e não pelo índice: com índices, acrescentar um print no
	# meio da lista deslocava todos os seguintes e cada `elif` passava a preparar
	# a tela errada — em silêncio, porque o print continuava saindo.
	var shot: String = _shots[_index][1]
	var only := OS.get_environment("SHOT")
	if not only.is_empty() and not shot.begins_with(only):
		_next()
		return
	# A partida guardada é do aparelho de quem roda a folha. Sem apagar, qualquer
	# queda de uma partida de verdade poria o cartão de voltar em todo print de menu.
	if shot != "01c_voltar":
		Prefs.forget_rejoin()
	# Os favoritos também são do aparelho: só o print deles os tem, e sempre os
	# mesmos quatro, um de cada categoria.
	Prefs.forget_favorites()
	# E o último modo de cada jogo também.
	Prefs.forget_modes()
	if shot == "01e_favoritos":
		for id in [Game.CHESS, Game.LUDO, Game.UNO, Game.POOL]:
			Prefs.toggle_favorite(id)
	# Só os prints de quem assiste são espectador; os outros voltam a jogar.
	Net.is_spectator = shot in ["24_assistindo", "26b_conversa_assistindo"]
	# A conta de mentira da loja vale só no print dela; a bola, só no do boliche.
	Account.token = ""
	Account.look = {}
	Net.looks = {}
	Net.verified_seats = {}
	# O visual dos testadores no dono do aparelho, nos jogos que antes não o mostravam.
	if shot in ["16_naval", "17b_ludo_bots", "22_sinuca", "25_boliche"]:
		Account.look = {"frame": "frame_pioneer", "title": "title_pioneer", "name_color": "name_pioneer", "banner": "banner_pioneer"}
	# Os amigos de mentira valem só nos prints deles.
	Friends.list = []
	Friends.online = {}
	Friends.unread = {}
	if shot.begins_with("28"):
		# Um tabuleiro da loja: o nome do print termina no id sem o "board_".
		Game.start_hotseat(Game.CHECKERS if shot.begins_with("28b") else Game.CHESS)
		Account.look = {"board": "board_" + shot.split("_", true, 2)[2]}
	if shot.begins_with("25d"):
		# Uma bola especial da loja, como a 25c: dois na mesa, a vez do dono.
		Game.start_hotseat(Game.BOWLING)
		Game.table_size = 2
		Account.look = {"ball": "ball_" + shot.split("_", true, 2)[2]}
	if shot.begins_with("22c"):
		# Um taco da loja, na mesa de sempre (o assento 0 é o dono do aparelho).
		Game.start_hotseat(Game.POOL)
		Account.look = {"cue": "cue_" + shot.split("_", true, 2)[2]}
	if shot.begins_with("32"):
		# Um conjunto de peças da loja no tabuleiro de sempre.
		Game.start_hotseat(Game.CHESS)
		Account.look = {"pieces": "pieces_" + shot.split("_", true, 2)[2]}
	if shot.begins_with("30"):
		# Um acabamento da loja no tabuleiro de sempre.
		Game.start_hotseat(Game.CHECKERS if shot.begins_with("30b") else Game.CHESS)
		Account.look = {"finish": "finish_" + shot.split("_", true, 2)[2]}
	if shot.begins_with("29") or shot in ["31_pecas_divididas", "33_conjuntos_divididos", "35_etiqueta_perfil"]:
		# Eu de um lado e o adversário do outro, cada um com o seu tabuleiro.
		var black_view := shot.ends_with("pretas")
		Game.start_hotseat(Game.CHECKERS if shot.begins_with("29b") else Game.CHESS)
		Game.mode = Game.Mode.ONLINE
		Game.local_side = Board.Side.BLACK if black_view else Board.Side.WHITE
		Net.local_side = Game.local_side
		Net.local_seat = 0
		Net.connected = true
		Net.player_names = {0: "Você", 1: "Bia"}
		var pairs := {
			"29_xadrez_dividido": ["board_wood", "board_neon"],
			"29b_damas_dividido": ["board_marble", "board_candy"],
			"29c_xadrez_dividido_pretas": ["board_tournament", "board_ocean"],
			"31_pecas_divididas": ["board_wood", "board_neon"],
			"33_conjuntos_divididos": ["board_marble", "board_ocean"],
			"35_etiqueta_perfil": ["", ""],
		}
		Net.looks = {0: {"board": pairs[shot][0]}, 1: {"board": pairs[shot][1]}}
		if shot == "31_pecas_divididas":
			Net.looks[0]["finish"] = "finish_metal"
			Net.looks[1]["finish"] = "finish_neon"
		if shot == "35_etiqueta_perfil":
			# A moldura e a cor do nome na etiqueta, dos dois lados.
			Net.looks[0] = {"frame": "frame_gold", "name_color": "name_gold", "banner": "banner_waves"}
			Net.looks[1] = {"frame": "frame_neon", "name_color": "name_rainbow", "banner": "banner_aurora"}
		if shot == "33_conjuntos_divididos":
			Net.looks[0].merge({"pieces": "pieces_staunton", "finish": "finish_wood"})
			Net.looks[1].merge({"pieces": "pieces_medieval", "finish": "finish_gems"})
		Account.look = Net.looks[0]
	match shot:
		"00_boas_vindas":
			# A única marca desfeita da folha inteira, e o print seguinte a repõe.
			Prefs.forget_welcome()
		"01_jogos":
			Prefs.set_welcomed()
		"01j_manutencao", "01k_pagina_manutencao":
			Prefs.set_welcomed()
			Game.game_id = Game.POOL
			Account.games_off = {"pool": "A sinuca volta hoje à noite, de mesa nova."}
		"01l_pagina_salas", "01m_pagina_salas_faixa", "01n_pagina_sem_salas":
			# Xadrez rolado até as salas; o nome mais comprido com a pílula na faixa;
			# e um jogo sem sala nem amigo livre.
			Game.game_id = {"01l": Game.CHESS, "01m": Game.BATTLESHIP, "01n": Game.UNO}[shot.left(3)]
			Friends.list = [
				{"id": "evaevaevaeva123", "name": "Eva", "avatar": "", "look": {"frame": "frame_gold", "hair": "hair_long", "skin": "skin_1"}},
				{"id": "brunobrunobru12", "name": "Maria Aparecida Jr", "avatar": "", "look": {"hair": "hair_curly", "skin": "skin_4"}},
				{"id": "carlacarlacarl1", "name": "Carla", "avatar": "", "look": {}},
			]
			if shot != "01n_pagina_sem_salas":
				for friend: Dictionary in Friends.list:
					Friends.online[friend["id"]] = {"id": friend["id"], "game": "", "room": "", "playing": false}
		"01f_bonus_diario":
			# O aviso que a entrada na conta deixa para o menu.
			Prefs.set_welcomed()
			Account.daily_notice = 50
		"18_ajustes":
			Account.coins = 350
			Account.elo = 1240
			Account.friend_code = "K7MRTQ"
			Account.kart_cups = 3
		"18u_loja_avatar", "18v_loja_avatar_chapeu", "18w_loja_avatar_item":
			# A aba do avatar com uma conta que já comprou o cacheado e o moletom.
			Account.token = "print"
			Account.coins = 420
			Account.prices = {
				"hair_buzz": 150, "hair_long": 250, "hair_bun": 200, "hair_curly": 250, "hair_spiky": 200,
				"hat_cap": 200, "hat_beanie": 200, "hat_bucket": 250, "hat_crown": 500,
				"face_glasses": 150, "face_shades": 200, "face_visor": 300,
				"top_tank": 150, "top_hoodie": 300, "top_bowling": 350,
				"bottom_shorts": 150, "bottom_joggers": 250, "shoes_boots": 300, "shoes_bowling": 350,
			}
			Account.paid = Account.prices.keys() + ["top_pioneer"]
			Account.exclusive = ["top_pioneer"]
			Account.owned = ["hair_curly", "top_hoodie"]
			Account.look = {"hair": "hair_curly", "top": "top_hoodie", "skin": "skin_4", "hair_color": "hair_color_6", "top_color": "top_color_5"}
		"18t_avatar":
			# O editor de cores, com três já escolhidas.
			Account.look = {"skin": "skin_3", "hair_color": "hair_color_6", "top_color": "top_color_2"}
		"18c_loja":
			# Uma conta "entrada" sem servidor: só o que a tela lê.
			Account.token = "print"
			Account.coins = 350
			Account.prices = {
				"ball_galaxy": 400, "ball_flames": 300, "ball_ocean": 250,
				"ball_melon": 200, "ball_wood": 150, "ball_checker": 200,
				"ball_chrome": 400, "ball_neon": 450, "ball_crystal": 500, "ball_lava": 450,
			}
			Account.owned = ["ball_wood", "ball_galaxy"]
			Account.look = {"ball": "ball_galaxy"}
		"18d_loja_tabuleiro":
			Account.token = "print"
			Account.coins = 350
			Account.prices = {
				"board_wood": 200, "board_marble": 300, "board_tournament": 150,
				"board_ocean": 200, "board_neon": 300, "board_candy": 250,
				"board_boardwalk": 300, "board_leather": 300, "board_tile": 250, "board_cloth": 250, "board_slate": 200,
			}
			Account.owned = ["board_wood"]
			Account.look = {"board": "board_wood"}
		"18q_loja_cartas":
			Account.token = "print"
			Account.coins = 350
			Account.prices = {"deck_retro": 200, "deck_gold": 350, "deck_neon": 300, "deck_night": 250, "deck_candy": 250}
			Account.paid = Account.prices.keys() + ["deck_pioneer"]
			Account.owned = ["deck_night", "deck_pioneer"]
			Account.look = {"deck": "deck_pioneer"}
		"18e_loja_pecas", "18e2_loja_acabamento":
			Account.token = "print"
			Account.coins = 350
			Account.prices = {
				"pieces_staunton": 400, "pieces_minimal": 400, "pieces_medieval": 400,
				"pieces_animals": 500, "pieces_bar": 500,
				"finish_wood": 200, "finish_marble": 250, "finish_metal": 350,
				"finish_neon": 300, "finish_gems": 350,
			}
			Account.owned = ["pieces_staunton", "finish_metal"]
			Account.look = {"pieces": "pieces_staunton", "finish": "finish_metal"}
		"18f_loja_taco":
			Account.token = "print"
			Account.coins = 350
			Account.prices = {
				"cue_ebony": 250, "cue_carbon": 300, "cue_flames": 200, "cue_neon": 350, "cue_gold": 400,
			}
			Account.owned = ["cue_flames"]
			Account.look = {"cue": "cue_flames"}
		"18g_loja_perfil":
			Account.token = "print"
			Account.coins = 350
			Account.prices = {}
			# Os exclusivos aparecem trancados, "Só por missão".
			Account.exclusive = ["title_veteran", "title_champion", "title_explorer"]
			for id in Cosmetics.ITEMS:
				if Cosmetics.ITEMS[id]["slot"] in ShopPanel.PROFILE_SLOTS and id not in Account.exclusive:
					Account.prices[id] = 200
			Account.paid = Account.prices.keys() + Account.exclusive
			Account.owned = ["frame_laurel", "banner_sunset", "title_boteco", "name_gold"]
			Account.look = {"frame": "frame_laurel", "banner": "banner_sunset", "title": "title_boteco", "name_color": "name_gold"}
		"18i_missoes", "18j_missoes_conquistas", "18k_missoes_evento", "01h_missoes_inicio", "01i_missoes_folha":
			Prefs.set_welcomed()
			# Uma de cada estado: em andamento, pronta, resgatada; e um evento no ar.
			Account.token = "print"
			Account.coins = 350
			Account.events = [{"key": "natal", "name": "Natal no Rolê", "ends": 1799031540}]
			Account.missions = [
				{"key": "d_win2", "track": "daily", "event": "", "kind": "win", "game": "", "target": 2, "title": "", "reward_coins": 40, "reward_item": "", "progress": 1, "claimed": false},
				{"key": "d_pool", "track": "daily", "event": "", "kind": "play", "game": "pool", "target": 2, "title": "", "reward_coins": 30, "reward_item": "", "progress": 2, "claimed": false},
				{"key": "d_variety3", "track": "daily", "event": "", "kind": "variety", "game": "", "target": 3, "title": "", "reward_coins": 50, "reward_item": "", "progress": 3, "claimed": true},
				{"key": "p_veteran", "track": "perm", "event": "", "kind": "play", "game": "", "target": 100, "title": "", "reward_coins": 0, "reward_item": "title_veteran", "progress": 37, "claimed": false},
				{"key": "p_champion", "track": "perm", "event": "", "kind": "win", "game": "", "target": 50, "title": "", "reward_coins": 0, "reward_item": "title_champion", "progress": 50, "claimed": false},
				{"key": "p_explorer", "track": "perm", "event": "", "kind": "variety", "game": "", "target": 8, "title": "", "reward_coins": 0, "reward_item": "title_explorer", "progress": 8, "claimed": true},
				{"key": "e_natal_uno", "track": "event", "event": "natal", "kind": "win", "game": "uno", "target": 5, "title": "Ganhe 5 de Uno na ceia", "reward_coins": 100, "reward_item": "", "progress": 3, "claimed": false},
				{"key": "e_natal_kit", "track": "event", "event": "natal", "kind": "variety", "game": "", "target": 6, "title": "", "reward_coins": 200, "reward_items": ["hat_santa", "banner_village", "name_frost"], "progress": 6, "claimed": false},
				{"key": "e_natal_chess", "track": "event", "event": "natal", "kind": "play", "game": "chess", "target": 5, "title": "", "reward_coins": 50, "reward_items": ["pieces_christmas"], "progress": 5, "claimed": true},
			]
		"18l_presentes", "18m_presentes_aberto", "18n_presentear", "18r_loja_item", "18s_loja_item_faltam":
			Account.token = "print"
			Account.coins = 350
			Account.prices = {"ball_galaxy": 400, "ball_flames": 300, "ball_ocean": 250, "ball_melon": 200, "ball_wood": 150}
			Account.paid = Account.prices.keys()
			Account.owned = ["ball_wood"]
			Account.look = {}
			Account.gifts = [
				{"id": "g1", "from": {"id": "f1", "name": "Eva"}, "item": "ball_galaxy", "coins": 0, "created": 0},
				{"id": "g2", "from": {"id": "f2", "name": "Maria Aparecida Jr"}, "item": "", "coins": 10, "created": 0},
			]
			Friends.list = [
				{"id": "f1", "name": "Eva", "avatar": ""},
				{"id": "f2", "name": "Maria Aparecida Jr", "avatar": ""},
				{"id": "f3", "name": "Guidon", "avatar": ""},
			]
		"18h_voce_capa":
			# A aba Você com a capa e a moldura da loja.
			Account.coins = 350
			Account.look = {"banner": "banner_aurora", "frame": "frame_rainbow"}
		"34c_perfil_animado_0", "34c_perfil_animado_1", "34c_perfil_animado_2":
			Prefs.set_welcomed()
			Friends.list = [{
				"id": "evaevaevaeva123", "name": "Eva", "avatar": "", "elo_chess": 1350,
				"look": {"frame": "frame_rainbow", "banner": "banner_aurora", "title": "title_boteco", "name_color": "name_rainbow"},
			}]
			Friends.online = {"evaevaevaeva123": {"id": "evaevaevaeva123", "game": "", "room": "", "playing": false}}
		"34_perfil_amigo", "34b_gaveta_amigos", "34d_perfil_presentinho":
			# Três amigos com visuais diferentes; o perfil é o da Eva.
			Prefs.set_welcomed()
			Friends.list = [
				{"id": "evaevaevaeva123", "name": "Eva", "avatar": "", "elo_chess": 1350, "kart_cups": 2,
					"look": {"frame": "frame_gold", "title": "title_pool", "name_color": "name_rainbow", "banner": "banner_night",
						"hair": "hair_long", "skin": "skin_1", "hair_color": "hair_color_5", "top_color": "top_color_4"}},
				{"id": "brunobrunobru12", "name": "Bruno", "avatar": "", "elo_chess": 0,
					"look": {"frame": "frame_pioneer", "title": "title_pioneer", "name_color": "name_pioneer", "banner": "banner_pioneer",
						"hair": "hair_curly", "skin": "skin_4", "hair_color": "hair_color_6", "top_color": "top_color_2"}},
				{"id": "carlacarlacarl1", "name": "Carla", "avatar": "", "elo_chess": 1100,
					"look": {"frame": "frame_laurel", "name_color": "name_emerald",
						"hair": "hair_bun", "skin": "skin_2", "hair_color": "hair_color_3", "face": "face_glasses"}},
			]
			Friends.online = {
				"evaevaevaeva123": {"id": "evaevaevaeva123", "game": "", "room": "", "playing": false},
				"brunobrunobru12": {"id": "brunobrunobru12", "game": "", "room": "", "playing": false},
			}
			# Testador fundador online, com mensagem: o cartão mais largo da gaveta.
			Friends.unread = {"brunobrunobru12": 2}
		"25c_boliche_bola", "25e_boliche_soltou":
			# Dois na mesa: depois das três bolas da preparação, a vez é do dono, com
			# o avatar vestido.
			Game.start_hotseat(Game.BOWLING)
			Game.table_size = 2
			Account.look = {
				"ball": "ball_galaxy", "hair": "hair_long", "hair_color": "hair_color_4",
				"face": "face_shades", "top_color": "top_color_5",
			}
		"01c_voltar":
			# O app reaberto depois de cair de uma partida de Uno.
			Prefs.set_welcomed()
			Prefs.remember_rejoin(
				"DK4P2Q", Game.UNO, "chave", int(Time.get_unix_time_from_system())
			)
			Prefs.mark_left("DK4P2Q", int(Time.get_unix_time_from_system()))
		"01b_pagina", "02_xadrez", "02b_regras_mesa":
			Game.start_hotseat(Game.CHESS)
		"01d_como_jogar":
			Game.start_hotseat(Game.POOL)
			Game.pool_format = PoolRules.Format.EIGHT_BALL
		"03_damas":
			Game.start_hotseat(Game.CHECKERS)
		"04c_sala_trocar_visual", "04d_sala_trocar_kart":
			Game.mode = Game.Mode.ONLINE
			Game.role = Game.Role.HOST
			Game.game_id = Game.CHESS if shot == "04c_sala_trocar_visual" else Game.KART
			Account.look = {"board": "board_wood", "kart": "kart_tubarao"}
			Account.owned = ["board_wood", "kart_tubarao"]
			Account.prices = {"board_wood": 300, "board_neon": 500, "board_ocean": 300, "kart_tubarao": 900, "kart_formula": 900}
			Account.coins = 420
		"04b_sala_visual":
			# Sala de boliche com três contas, cada uma com o seu visual da loja.
			Game.mode = Game.Mode.ONLINE
			Game.role = Game.Role.HOST
			Game.game_id = Game.BOWLING
			Game.table_size = 3
			Account.look = {"frame": "frame_gold", "title": "title_strike", "name_color": "name_gold", "banner": "banner_sunset"}
		"04_criar":
			Game.mode = Game.Mode.ONLINE
			Game.role = Game.Role.HOST
			Game.game_id = Game.CHESS
		"17_ludo":
			Game.start_hotseat(Game.LUDO)
		"17b_ludo_bots":
			# Solo de Ludo: um humano e três máquinas na mesma mesa.
			Game.start_solo(Game.LUDO)
		"17c_ludo_andando", "17d_ludo_pilha":
			Game.start_hotseat(Game.LUDO)
		"06_capturas", "07_material":
			Game.start_hotseat(Game.CHESS)
			# 3 + 2 nas telas de partida: o relógio no cartão é o elemento novo, e
			# um print sem ele não mostra o layout que precisa ser julgado.
			Game.time_control = 2
		"09_revanche":
			# A revanche negociada só existe em rede; no mesmo aparelho é imediata.
			Game.start_hotseat(Game.CHESS)
			Game.mode = Game.Mode.ONLINE
			Game.local_side = Board.Side.WHITE
		"10_planejado", "11_arrasto":
			# Lance planejado e arrasto são os dois de rede: o primeiro só existe na
			# vez do oponente, e o segundo precisa do tabuleiro do lado das brancas.
			Game.start_hotseat(Game.CHESS)
			Game.mode = Game.Mode.ONLINE
			Game.local_side = Board.Side.WHITE
			Net.local_side = Board.Side.WHITE
			Net.connected = true
		"12_salto":
			Game.start_hotseat(Game.CHECKERS)
		"08_pagina_ritmo", "13_pagina_bot":
			Game.start_hotseat(Game.CHESS)
			Game.time_control = 2
			Game.bot_level = 1
			Game.bot_side = Board.Side.BLACK
		"19_pagina_metropole":
			# O mesmo painel com as seções trocadas: Metrópole não tem relógio nem
			# nível de bot, e é o único jogo que pergunta o **formato**. O print
			# existe para provar que cada seção aparece só onde significa alguma
			# coisa — um painel com "ritmo" num jogo sem relógio seria uma escolha
			# que não decide nada.
			Game.start_hotseat(Game.MONOPOLY)
			Game.round_limit = 20
		"19b_pagina_uno":
			# O mesmo painel, terceiro jogo a usar a seção de formato: aqui ela é a
			# regra da casa do 0 e do 7, que antes existia sem nenhuma tela que a
			# oferecesse. O print prova que a seção é genérica e não de Metrópole.
			Game.start_hotseat(Game.UNO)
			Game.set_format(1, Game.UNO)
		"36f_loja_kart", "36g_loja_kart_item":
			# Uma conta de testador que já comprou o Fórmula e está com ele.
			Account.token = "print"
			Account.coins = 420
			Account.prices = {
				"kart_rolima": 200, "kart_formula": 300, "kart_calhambeque": 400,
				"kart_batebate": 450, "kart_banheira": 500, "kart_tubarao": 600,
			}
			Account.paid = Account.prices.keys() + ["kart_pioneer"]
			Account.exclusive = []
			Account.owned = ["kart_formula", "kart_pioneer"]
			Account.look = {"kart": "kart_formula", "hair": "hair_curly", "top": "top_hoodie", "skin": "skin_4"}
		"36h_kart_da_loja":
			Account.look = {"kart": "kart_banheira"}
			Game.start_solo(Game.KART)
			Game.kart_track = 1
		"37_pagina_volei":
			Game.start_solo(Game.VOLLEY)
			Game.bot_level = 1
		"36r_kart_itens", "36t_kart_bola_8", "36_pagina_kart", "36b_kart_largada", "36c_kart_corrida", "36d_kart_resultado", "36e_kart_podio":
			Game.start_solo(Game.KART)
			Game.bot_level = 1
			Game.kart_track = 4 if shot == "36t_kart_bola_8" else 1  # a noturna
		"36n_garagem", "36o_garagem_aerofolio", "36p_kart_com_pecas":
			Account.look = {"kart": "kart_formula", "kart_parts": "110" if shot == "36n_garagem" else "222"}
			Game.start_solo(Game.KART)
			Game.kart_track = 1
		"36i_pagina_campeonato", "36j_pagina_continuar", "36m_pagina_campeonato_sala", "36k_campeonato_tabela", "36l_campeonato_podio", "36q_entre_corridas":
			Game.start_solo(Game.KART)
			Game.bot_level = 1
			Game.kart_cup = KartCup.new(7, 1)
			Account.look = {"kart_parts": "210"}
			if shot == "36m_pagina_campeonato_sala":
				Prefs.remember_mode(Game.KART, Game.Mode.ONLINE)
			if shot in ["36j_pagina_continuar", "36k_campeonato_tabela", "36l_campeonato_podio", "36q_entre_corridas"]:
				Game.kart_cup.rounds = [[2, 5, 0, 1, 3, 4], [5, 0, 2, 4, 1, 3]]
			if shot == "36l_campeonato_podio":
				Game.kart_cup.rounds.append([5, 2, 1, 0, 4, 3])
			Prefs.set_kart_cup(Game.kart_cup.save() if shot == "36j_pagina_continuar" else {})
		"14_bot":
			Game.bot_level = 1
			Game.bot_side = Board.Side.BLACK
			Game.start_solo(Game.CHESS)
		"38_fim_kart", "38b_fim_loja", "38c_fim_loja_item", "38d_fim_garagem", "38e_fim_loja_avatar", "38f_fim_cores", "38g_fim_loja_perfil", "38h_fim_avatar_item", "38i_fim_volei", "38k_fim_podio":
			Game.start_solo(Game.VOLLEY if shot == "38i_fim_volei" else Game.KART)
			Game.mode = Game.Mode.ONLINE
			Net.connected = true
			Net.local_seat = 0
			Net.option = Game.kart_option(Game.KART_CUP if shot == "38k_fim_podio" else 1, 1, 7, false)
			Net.player_names = {0: "Você", 1: "Bia"}
			Account.look = {"kart": "kart_tubarao", "kart_parts": "120", "frame": "frame_gold", "name_color": "name_gold", "banner": "banner_sunset"}
			Net.looks = {0: Account.look}
			Account.owned = ["kart_tubarao"]
			Account.prices = {"kart_tubarao": 900, "kart_formula": 900, "kart_calhambeque": 900, "hat_crown": 800, "frame_neon": 300}
			Account.coins = 420
		"15_frota", "16_naval", "38j_fim_naval":
			# Batalha naval só existe em rede, então o print precisa do modo e do
			# lado que o aperto de mão daria.
			Game.mode = Game.Mode.ONLINE
			Game.game_id = Game.BATTLESHIP
			Game.local_side = Board.Side.WHITE
			Net.connected = true
		"22_sinuca":
			# Mata-mata, no mesmo aparelho: é o formato padrão e é o que a mesa de bar
			# joga. O print sai com o triângulo já aberto — ver `_stage_pool`.
			Game.pool_format = PoolRules.Format.KNOCKOUT
			Game.start_hotseat(Game.POOL)
		"22b_sinuca_bola8":
			# A Bola 8 existe para o print mostrar o que ela tem de diferente: as quinze
			# numeradas, lisas e listradas, e o grupo de cada um no placar.
			Game.pool_format = PoolRules.Format.EIGHT_BALL
			Game.start_hotseat(Game.POOL)
		"25_boliche", "25b_boliche_balanco":
			# Três no mesmo aparelho: a cartela com linhas que bastem para julgar a altura
			# que ela come da pista.
			Game.start_hotseat(Game.BOWLING)
			Game.table_size = 3
		"24_assistindo":
			# Quem assiste xadrez, com a avaliação ao vivo: barra acima do
			# tabuleiro e o selo do veredito na casa do último lance.
			Game.start_hotseat(Game.CHESS)
			Game.mode = Game.Mode.ONLINE
			Game.time_control = 2
			Net.connected = true
			Net.white_seat = 0
			Net.player_names = {0: "Ana", 1: "Bia"}
		"26_conversa", "26b_conversa_assistindo", "26e_reacao_xadrez":
			# A conversa aberta no meio de uma partida de xadrez, com histórico. O
			# histórico e a gaveta entram no `_stage_chat`.
			Game.start_hotseat(Game.CHESS)
			Game.mode = Game.Mode.ONLINE
			Net.connected = true
			Net.local_seat = 0
			Net.player_names = {0: "Ana", 1: "Bia"}
		"27_aviso_xadrez":
			Game.start_hotseat(Game.CHESS)
		"26c_conversa_aviso", "26d_conversa_deitada", "26f_reacao_ludo":
			# Deitado, com quatro na mesa: o aviso embaixo da barra baixa e a gaveta
			# na altura curta da tela deitada.
			Game.start_hotseat(Game.LUDO)
			Game.mode = Game.Mode.ONLINE
			Net.connected = true
			Net.local_seat = 0
			Net.player_names = {0: "Ana", 1: "Bia", 2: "Caio", 3: "Duda"}
	# O palco gira **antes** de a cena existir: a cena deitada se mede no
	# `_ready`, e medida num palco em pé ela sai espremida.
	Stage.fit(_stage, LANDSCAPE_WINDOW if LANDSCAPE_SHOTS.has(shot) or shot.begins_with("22c") else PORTRAIT_WINDOW)

	_scene = load(_shots[_index][0]).instantiate()
	_stage.add_child(_scene)
	if _scene.scene_file_path == Nav.GAME_SCENE:
		# Salas plantadas em toda página do jogo, como na aba Online abaixo.
		_scene.rooms.freeze()
		var busy := shot in ["01l_pagina_salas", "01m_pagina_salas_faixa"]
		_scene.rooms.show_rooms([
			{"code": "K7QW2M", "game": "chess", "tc": 2, "age": 20, "host": "Lucas"},
			{"code": "PX9WT4", "game": "chess", "tc": 4, "age": 3900, "host": "Maria Aparecida Jr"},
			{"code": "N4V4L2", "game": "battleship", "tc": 0, "age": 40, "host": "Guidon"},
		] if busy else [])
		_scene.rooms.show_live([{"code": "W4TCH2", "game": "chess", "tc": 2, "host": "Guidon", "watchers": 3}] if busy else [])
		if shot == "01l_pagina_salas":
			# Depois do primeiro quadro: antes dele a página ainda não tem altura.
			get_tree().create_timer(0.1).timeout.connect(_scene.get_node("%RoomsPill").pressed.emit)
	if shot == "02_xadrez":
		_setup_check(_scene)
	elif shot == "05_entrar":
		# Salas plantadas: o print precisa responder como a lista fica com
		# conteúdo, e depender de haver partidas abertas de verdade no relay
		# tornaria o resultado diferente a cada execução.
		#
		# A consulta periódica é desligada **e** a que já saiu é cancelada: sem as
		# duas, a resposta real (vazia) chega no meio da contagem até o print e
		# apaga o que foi plantado.
		var panel: JoinPanel = _scene.get_node("%JoinPanel")
		var list: RoomList = panel.get_node("%Rooms")
		list.freeze()
		list.show_live([
			{"code": "W4TCH2", "game": "chess", "tc": 2, "host": "Guidon", "watchers": 3},
			{"code": "D4M4S9", "game": "checkers", "tc": 0, "watchers": 0},
		])
		list.show_rooms([
			{"code": "K7QW2M", "game": "chess", "tc": 2, "age": 20, "host": "Lucas"},
			# Mesa de quatro com apelido no limite: é a linha mais comprida que a
			# lista consegue produzir, e é ela que diz se o cartão aguenta.
			{
				"code": "LD44QT", "game": "ludo", "tc": 0, "age": 95,
				"seats": 4, "taken": 2, "host": "Maria Aparecida Jr",
			},
			{"code": "C3376G", "game": "checkers", "tc": 0, "age": 240},
			{"code": "PX9WT4", "game": "chess", "tc": 4, "age": 3900, "host": "Guidon"},
		])
		# QR e NFC forçados a aparecer: rodando no PC os dois são plugins Android
		# ausentes, e o print mostraria uma tela que nenhum aparelho vê. O que
		# precisa ser julgado aqui é o cartão cheio, com os três caminhos.
		panel.get_node("%ScanButton").visible = true
		panel.get_node("%BluetoothButton").visible = true
	elif shot == "06_capturas" or shot == "07_material":
		_play_opening(_scene)
		if shot == "07_material":
			_stuff_captures(_scene)
	elif shot == "18c_loja":
		pass
	elif shot == "01i_missoes_folha":
		_scene._open_missions()
	elif shot == "18o_ajustes_fim":
		# Os interruptores, no fim da aba Você.
		var scroll: ScrollContainer = _scene.get_node("Safe/VBox/Scroll")
		# Depois do primeiro layout, quando a barra já sabe o tamanho da lista.
		get_tree().create_timer(0.1).timeout.connect(func() -> void: scroll.scroll_vertical = int(scroll.get_v_scroll_bar().max_value))
	elif shot == "18l_presentes":
		_scene._open_gifts()
	elif shot in ["04c_sala_trocar_visual", "04d_sala_trocar_kart"]:
		ShopPanel.open_over(_scene, Game.game_id)
	elif shot == "05b_espera":
		_scene._on_waiting(Game.KART, "DK4P2Q", PackedInt32Array([0, 1]), 6, 1)
	elif shot == "18t_avatar":
		_scene._open_avatar()
	elif shot == "18m_presentes_aberto":
		_scene._open_gifts()
		_scene._gifts._revealed["g1"] = Account.gifts[0]
		_scene._gifts._fill()
	elif shot in ["36n_garagem", "36o_garagem_aerofolio"]:
		var garage := KartGarage.open(_scene)
		if shot == "36o_garagem_aerofolio":
			garage._stage.kart_turn = KartGarage.REAR_TURN
	elif shot in ["36f_loja_kart", "36g_loja_kart_item"]:
		var shop: ShopPanel = _scene.get_node("%Shop")
		var tab := ShopPanel.TABS.size() - 1
		shop._tabs.set_current(tab)
		shop._tabs.selected.emit(tab)
		if shot == "36g_loja_kart_item":
			shop._open_item(Cosmetics.KART, "kart_calhambeque")
	elif shot in ["18r_loja_item", "18s_loja_item_faltam"]:
		# A folha do item: um que dá para comprar e um que custa mais que o saldo.
		var shop: ShopPanel = _scene.get_node("%Shop")
		shop._open_item(Cosmetics.BALL, "ball_flames" if shot == "18r_loja_item" else "ball_galaxy")
	elif shot == "18n_presentear":
		var shop: ShopPanel = _scene.get_node("%Shop")
		shop._pick_friend("ball_galaxy")
		var first: Button = shop._picker.find_children("*", "Button", true, false)[1]
		first.pressed.emit()
	elif shot.begins_with("18i") or shot.begins_with("18j") or shot.begins_with("18k"):
		_scene._open_missions()
		var tab := 0 if shot.begins_with("18i") else (1 if shot.begins_with("18j") else 2)
		_scene._missions._tabs.set_current(tab)
		_scene._missions._tabs.selected.emit(tab)
	elif shot.begins_with("18u") or shot.begins_with("18v") or shot.begins_with("18w"):
		var shop: ShopPanel = _scene.get_node("%Shop")
		var avatar := ShopPanel.TABS.find([Cosmetics.AVATAR_SLOTS, "Avatar"])
		shop._tabs.set_current(avatar)
		shop._tabs.selected.emit(avatar)
		if shot.begins_with("18v"):
			shop._kinds.set_current(1)
			shop._kinds.selected.emit(1)
		if shot.begins_with("18w"):
			# A folha da coroa: o meu avatar com ela, em 3D, e o preço.
			shop._open_item(Cosmetics.HAT, "hat_crown")
	elif shot in ["18d_loja_tabuleiro", "18e_loja_pecas", "18e2_loja_acabamento", "18f_loja_taco", "18g_loja_perfil", "18q_loja_cartas"]:
		var tab: int = {"18f_loja_taco": 1, "18d_loja_tabuleiro": 2, "18e_loja_pecas": 3, "18e2_loja_acabamento": 3, "18q_loja_cartas": 4, "18g_loja_perfil": 5}[shot]
		var shop: ShopPanel = _scene.get_node("%Shop")
		shop._tabs.set_current(tab)
		shop._tabs.selected.emit(tab)
		if shot == "18e2_loja_acabamento":
			shop._kinds.set_current(1)
			shop._kinds.selected.emit(1)
	if (shot.begins_with("29") or shot.begins_with("31") or shot.begins_with("33") or shot.begins_with("35")) and is_instance_valid(_scene._coin_toss):
		# A moeda do sorteio cobriria o tabuleiro que o print quer mostrar.
		_scene._coin_toss.free()
	if shot.begins_with("28_") or shot.begins_with("30_") or shot.begins_with("32_") or shot in ["29_xadrez_dividido", "29c_xadrez_dividido_pretas", "31_pecas_divididas", "33_conjuntos_divididos"]:
		_play_opening(_scene)
		_scene._refresh()
	elif shot.begins_with("28b_") or shot.begins_with("30b_") or shot == "29b_damas_dividido":
		_stage_double_jump(_scene)
	elif shot.begins_with("34c"):
		_scene._open_friends()
		var profile: FriendProfile = _scene._drawer().open_profile("evaevaevaeva123")
		# O relógio das animações, parado no instante do print.
		var moment := int(shot.right(1)) * 0.4
		for node in profile.find_children("*", "", true, false):
			if node is Coaster:
				node.frame_time = moment
				node.set_process(false)
			elif node is ProfileCover:
				node.time = moment * 2.0
				node.set_process(false)
				node.queue_redraw()
	elif shot == "34d_perfil_presentinho":
		# Com conta: o botão do presentinho só aparece assim.
		Account.token = "print"
		_scene._open_friends()
		_scene._drawer().open_profile("evaevaevaeva123")
	elif shot == "34_perfil_amigo" or shot == "34b_gaveta_amigos":
		_scene._open_friends()
		if shot == "34_perfil_amigo":
			_scene._drawer().open_profile("evaevaevaeva123")
	elif shot == "18b_historico":
		# O histórico é o do aparelho de quem roda a folha: vazio numa máquina
		# nova, cheio na de quem joga. Os dois estados valem ser vistos.
		_scene._open_history()
	elif shot == "01d_como_jogar":
		# As regras por cima da página do jogo, no formato de duas abas: é o caso que mostra
		# as abas e o texto mais longo.
		RulesPage.open(_scene, Game.POOL, 1)
	elif shot == "02b_regras_mesa":
		_scene.get_node("%Bar").open_rules()
	elif shot == "08_pagina_ritmo" or shot == "19_pagina_metropole" or shot == "19b_pagina_uno":
		_scene.setup.select_mode(Game.Mode.ONLINE)
	elif shot == "24_assistindo":
		# Análise montada, e não o Stockfish: o print sai igual em toda máquina.
		# Bg4 das pretas como erro, deixando as brancas com 62%.
		var live: LiveReview = _scene._live
		live._no_engine = true
		var history := []
		for step in OPENING:
			history.append({"p": [_sq(step[0]), _sq(step[1])], "pr": 0})
		_scene._apply_sync(history)
		_scene._board.cancel_animation()
		live._judged = live._history
		live.entry = {
			"side": Board.Side.BLACK, "score": 55.0, "after": 38.0,
			"verdict": GameReview.Verdict.MISTAKE, "missed_mate": false,
		}
		live._paint()
	elif shot == "09_revanche":
		# Painel de fim de partida no estado mais cheio: convite de revanche
		# recebido, com aceitar e recusar. É o caso que responde se três botões
		# ainda cabem no painel.
		_play_opening(_scene)
		# Com vencedor decidido, para o print mostrar o selo e os números.
		_scene._winner = Board.Side.WHITE
		_scene._show_overlay("Brancas venceram", "Você venceu em 10 lances.", true)
		# O bloco das moedas, como chegaria do servidor (aqui não há conta).
		_scene._result_header._reward = ["+25", "moedas", true]
		_scene._result_header.set_stats(_scene._result_header._given)
		_scene._on_rematch_requested()
	elif shot == "10_planejado":
		# Vez do oponente, com os **três** lances seguintes já escolhidos. Duas
		# coisas precisam ser julgadas aqui:
		#
		# - o azul, que não pode ser confundido nem com o latão do último lance nem
		#   com o destaque de "é sua vez";
		# - a ordem da corrente. Ela é a única informação que a marcação sozinha não
		#   carrega, e sai em duas pistas — o elo mais próximo é o mais forte, e o
		#   número no destino diz a posição na fila. Três elos é onde as duas
		#   começam a ser exigidas ao mesmo tempo.
		_play_opening(_scene, 9)
		for link: Array in [["d2", "d4"], ["d4", "d5"], ["d1", "d3"]]:
			_scene._on_square_tapped(_sq(link[0]))
			_scene._on_square_tapped(_sq(link[1]))
	elif shot == "15_frota":
		# Metade da frota pousada: é o estado em que a tela precisa dizer qual
		# navio vem agora e quantos faltam, sem o jogador contar sozinho.
		#
		# Um deitado e um em pé de propósito: é o print que responde se a proa
		# aponta para o lado certo nas duas orientações.
		_scene._on_place_tapped(_sq("b2"))
		_scene._rotate()
		_scene._on_place_tapped(_sq("f4"))
		_scene._refresh()
	elif shot == "16_naval":
		_stage_battleship(_scene)
	elif shot == "25c_boliche_bola" or shot.begins_with("25d"):
		# Três bolas: strike do 1 e spare do 2, e a vez volta ao dono da bola da loja.
		_stage_bowling(_scene, true, [1023, 0b0011111111, 0b1100000000])
	elif shot == "25e_boliche_soltou":
		# Logo depois de soltar: o braço no fim do arremesso, a bola ainda não na tela.
		_stage_bowling(_scene, false, [1023, 0b0011111111, 0b1100000000])
		var view: BowlingView = _scene._view
		view._phase = BowlingView.Phase.ROLLING
		view._through = BowlingView.FOLLOW_THROUGH
		view._rise = 1.0
		view._place_preview()
		view.process_mode = Node.PROCESS_MODE_DISABLED
	elif shot == "25_boliche" or shot == "25b_boliche_balanco":
		_stage_bowling(_scene, shot == "25b_boliche_balanco")
	elif shot == "22_sinuca" or shot == "22b_sinuca_bola8":
		_stage_pool(_scene)
	elif shot == "36c_kart_corrida":
		_scene.autopilot = true
	elif shot in ["36r_kart_itens", "36t_kart_bola_8"]:
		_stage_kart_items(_scene, shot)
	elif shot.begins_with("38"):
		_stage_dress(_scene, shot)
	elif shot in ["36d_kart_resultado", "36e_kart_podio"]:
		_stage_kart_finish(_scene, 0 if shot == "36d_kart_resultado" else 2)
	elif shot in ["36k_campeonato_tabela", "36l_campeonato_podio"]:
		_stage_kart_finish(_scene, 1)
		if shot == "36l_campeonato_podio":
			_scene._bonus.text = "+50 moedas de bônus"
			_scene._again()
		Prefs.set_kart_cup({})
		Game.kart_cup = null
	elif shot.begins_with("22c"):
		_stage_pool(_scene)
		# A mira da folha é do assento da vez; o taco que se julga é o do dono.
		_scene._view.cue_look = Account.look
	elif shot == "17_ludo":
		_stage_ludo(_scene)
	elif shot == "17d_ludo_pilha":
		# Peões empilhados, que passou a ser lance legal: três vermelhos na saída
		# e duas cores dividindo uma casa segura. É o print que responde se dá para
		# ver **quantos** e **de quem** são — antes eles caíam no mesmo pixel e
		# quatro peões apareciam como um.
		_stage_ludo(_scene)
		var stacked: LudoView = _scene._board
		var progress := LudoRules.progress(_scene._state)
		for entry in [[0, 0, 1], [0, 1, 1], [0, 3, 1], [1, 0, 1], [2, 0, 9], [2, 1, 9]]:
			progress[LudoRules.slot(entry[0], entry[1])] = entry[2]
		_scene._state.meta[LudoRules.PROG] = progress
		stacked.state = _scene._state
		_scene._board.movable = PackedInt32Array()
	elif shot == "17c_ludo_andando":
		# Um quadro no meio da caminhada: o peão no ar entre duas casas e um
		# capturado voltando para a base. O print é tirado alguns quadros depois
		# da montagem, então a viagem é alongada para caber nesse intervalo —
		# sem isso ela já teria acabado e a foto seria de um tabuleiro parado.
		_stage_ludo(_scene)
		var board: LudoView = _scene._board
		board.travel(0, 1, 20, 26, [{"player": 2, "token": 0, "from": 17}])
		board._walk["duration"] = 6.0
		# O capturado começa com o relógio negativo, esperando a batida. Aqui ele
		# é adiantado para o instante do golpe, que é o que o print precisa
		# mostrar — o anel abrindo na casa e o peão já girando.
		board._knocked[0]["elapsed"] = LudoView.KNOCK_SECONDS * 0.18
		# E o relógio da vista para: o print sai alguns quadros depois da
		# montagem, e o anel do impacto dura menos que isso — sem congelar, a
		# foto sairia sempre do instante seguinte ao que ela quer mostrar.
		board.set_process(false)
		_scene._status("1 peão pode andar.")
	elif shot == "17b_ludo_bots":
		# Solo: você é o vermelho e as outras três cores são máquina. O print
		# responde se dá para saber quem é quem antes da primeira vez chegar.
		_stage_ludo(_scene)
		_scene._update_tags()
	elif shot == "11_arrasto":
		_play_opening(_scene)
		_scene._on_square_tapped(_sq("f3"))
	elif shot == "12_salto":
		_stage_double_jump(_scene)
	elif shot == "13_pagina_bot":
		# A página no estado mais cheio que ela chega: ritmo, nível e cor de uma vez.
		# É o print que responde se ainda cabe na tela de um celular.
		_scene.setup.select_mode(Game.Mode.SOLO)
	elif shot == "14_bot":
		# Partida contra o bot com dois lances jogados. O que se olha é o cartão
		# de cima, que aqui diz o nível em vez de "Oponente".
		_play_opening(_scene, 2)
	_frames = 0


## Salto duplo nas damas: o caminho do último lance tem três casas, e o que o
## print responde é se o traço acompanha a sequência inteira. A reta entre a
## primeira e a última casa passaria por cima das pedras comidas sem descrever
## nada do que aconteceu.
func _stage_double_jump(scene: Node) -> void:
	var state: MatchState = scene._state
	state.squares = Board.empty_squares()
	state.set_piece(_sq("c3"), Board.piece(Board.Side.WHITE, Board.Kind.MAN))
	state.set_piece(_sq("a3"), Board.piece(Board.Side.WHITE, Board.Kind.MAN))
	state.set_piece(_sq("g1"), Board.piece(Board.Side.WHITE, Board.Kind.MAN))
	for name in ["d4", "f6", "b8", "h6"]:
		state.set_piece(_sq(name), Board.piece(Board.Side.BLACK, Board.Kind.MAN))
	state.side_to_move = Board.Side.WHITE
	state.meta = {"idle": 0}
	scene._recompute()
	for move in scene._legal:
		if move.path.size() == 3 and move.from_square() == _sq("c3"):
			scene._play(move, false)
			break
	scene._board.cancel_animation()
	scene._refresh()


## Capturas plantadas à mão, não jogadas: o caso que precisa ser visto é o
## cartão cheio — muitas peças de um lado, "+N" ao lado delas e a etiqueta "SUA
## VEZ" disputando a mesma linha. Chegar nele jogando levaria 40 lances.
func _stuff_captures(scene: Node) -> void:
	var black := Board.Side.BLACK
	var white := Board.Side.WHITE
	scene._captured[white] = [
		Board.piece(black, Board.Kind.PAWN),
		Board.piece(black, Board.Kind.PAWN),
		Board.piece(black, Board.Kind.PAWN),
		Board.piece(black, Board.Kind.PAWN),
		Board.piece(black, Board.Kind.KNIGHT),
		Board.piece(black, Board.Kind.BISHOP),
		Board.piece(black, Board.Kind.ROOK),
		Board.piece(black, Board.Kind.QUEEN),
	]
	scene._captured[black] = [
		Board.piece(white, Board.Kind.PAWN),
		Board.piece(white, Board.Kind.PAWN),
		Board.piece(white, Board.Kind.KNIGHT),
	]
	scene._refresh()


static func _sq(name: String) -> int:
	return Board.square(name.unicode_at(0) - 97, int(name.substr(1)) - 1)


## A peça no ar, a meio caminho do destino. Montada à mão e não por eventos: o
## que o print precisa mostrar é o quadro do meio do arrasto, e um gesto de
## verdade passaria por ele rápido demais para ser capturado.
##
## Só no quadro 30 porque `rect_of` depende do tamanho da casa, e ele só existe
## depois de a cena ter sido dimensionada.
func _stage_drag(scene: Node) -> void:
	var board: BoardView = scene._board
	board.layout()
	board._drag_square = _sq("f3")
	board.dragging = true
	board._drag_at = board.rect_of(_sq("f3")).get_center().lerp(
		board.rect_of(_sq("g5")).get_center(), 0.78
	)
	board.queue_redraw()


func _play_opening(scene: Node, plies: int = OPENING.size()) -> void:
	for step in OPENING.slice(0, plies):
		for move in scene._legal:
			if Board.square_name(move.from_square()) == step[0] \
					and Board.square_name(move.to_square()) == step[1]:
				scene._play(move, false)
				break
	scene._board.cancel_animation()
	scene._refresh()

## O jogador chegando a uma fileira de caixas, com um pouco de cada item na pista.
func _stage_kart_items(scene: Node, shot: String) -> void:
	scene._count = 0.0
	Game.match_started_at = 0  # não entra no histórico do aparelho
	var items: KartItems = scene.items
	var row: float = items.boxes[0].offset
	var spots := [[14.0, 2.0], [9.0, -2.6], [7.0, 1.2], [18.0, -1.0], [22.0, 2.6], [-14.0, 0.4]]
	for i in scene.racers:
		var frame: Array = scene._frame(row + spots[i][0])
		scene.karts[i].place(frame[0] + frame[1] * spots[i][1], frame[2])
		scene.karts[i].hold(true)
		scene.race.racers[i].distance = scene.race.length + row + spots[i][0]
		scene.race.racers[i].lap = 1
	scene.karts[1].physics.queen_time = 99.0
	scene.karts[2].physics.slow_time = 99.0
	items.shield[0] = 99.0
	items.boxes[1].wait = 99.0
	for at: Array in [[KartItems.Kind.DOMINO, -5.0, -1.6], [KartItems.Kind.BOWL, 3.5, 2.8]]:
		items._launch(at[0], 0, row + at[1], at[2])
	items.held[scene.player] = KartItems.Kind.COFFEE
	if shot == "36t_kart_bola_8":
		scene.race.racers[scene.player].distance += 60.0
		items.shield[scene.player] = 99.0
		items.held[scene.player] = KartItems.NONE
		var ball: KartItems.Thing = items._launch(KartItems.Kind.EIGHT, 0, 0.0, 0.0)
		ball.target = scene.player
		ball.fuse = KartItems.EIGHT_FUSE
		items.events.append([&"alert", scene.player, KartItems.Kind.EIGHT, 0])


## O fim da corrida com `ahead` bots na frente do jogador e o resto na pista.
func _stage_kart_finish(scene: Node, ahead: int) -> void:
	scene._count = 0.0
	Game.match_started_at = 0  # não entra no histórico do aparelho
	scene.race.time = 151.42
	for i in scene.racers:
		scene.race.racers[i].distance = scene.race.length * scene.laps - 12.0 * (i + 1)
	for i in ahead + 1:
		var racer: KartRace.Racer = scene.race.racers[i if i < ahead else scene.player]
		racer.lap = scene.laps + 1
		racer.finish = 147.0 + i * 1.7
	scene._show_result()


func _setup_check(scene: Node) -> void:
	var s: MatchState = scene._state
	s.squares = Board.empty_squares()
	var put := func(name: String, side: int, kind: int) -> void:
		s.set_piece(Board.square(name.unicode_at(0) - 97, int(name.substr(1)) - 1), Board.piece(side, kind))
	for sq in ["a7", "b7", "c7", "f7", "g7", "h7"]:
		put.call(sq, Board.Side.BLACK, Board.Kind.PAWN)
	put.call("a8", Board.Side.BLACK, Board.Kind.ROOK)
	put.call("c8", Board.Side.BLACK, Board.Kind.BISHOP)
	put.call("e8", Board.Side.BLACK, Board.Kind.KING)
	put.call("g8", Board.Side.BLACK, Board.Kind.KNIGHT)
	put.call("h8", Board.Side.BLACK, Board.Kind.ROOK)
	put.call("d5", Board.Side.BLACK, Board.Kind.QUEEN)
	for sq in ["a2", "b2", "c2", "f2", "g2", "h2"]:
		put.call(sq, Board.Side.WHITE, Board.Kind.PAWN)
	put.call("a1", Board.Side.WHITE, Board.Kind.ROOK)
	put.call("c1", Board.Side.WHITE, Board.Kind.BISHOP)
	put.call("d1", Board.Side.WHITE, Board.Kind.QUEEN)
	put.call("e1", Board.Side.WHITE, Board.Kind.KING)
	put.call("f3", Board.Side.WHITE, Board.Kind.KNIGHT)
	put.call("h1", Board.Side.WHITE, Board.Kind.ROOK)
	put.call("b5", Board.Side.WHITE, Board.Kind.BISHOP)
	s.side_to_move = Board.Side.BLACK
	s.meta = {"castle": 0, "ep": Board.NO_SQUARE, "halfmove": 0}
	scene._board.last_move = PackedInt32Array([5, 33])
	scene._recompute()
	scene._on_square_tapped(Board.square(2, 7))

## O fim de uma partida em rede e, por cima dele, a loja deitada.
func _stage_dress(scene: Node, shot: String) -> void:
	if shot == "38j_fim_naval":
		scene._show_result("Você venceu", "A frota inimiga foi a pique.", true, ResultHeader.Mood.WIN)
		return
	if shot == "38i_fim_volei":
		scene._show_result(scene.me.team)
		return
	if shot == "38k_fim_podio":
		scene.cup.rounds.assign([[2, 5, 0, 1, 3, 4], [5, 0, 2, 4, 1, 3], [0, 5, 2, 1, 4, 3]])
	_stage_kart_finish(scene, 0)
	if shot == "38_fim_kart":
		return
	if shot == "38k_fim_podio":
		scene.cup.finish(scene._finish_order())
		scene._close()
		scene._bonus.text = "+50 moedas de bônus"
		scene._again()
		return
	(scene._result.find_child("Dress", true, false) as Button).pressed.emit()
	var shop: ShopPanel = get_tree().get_first_node_in_group(&"back_layer")
	match shot:
		"38c_fim_loja_item":
			shop._open_item(Cosmetics.KART, "kart_formula")
		"38d_fim_garagem":
			KartGarage.open(shop)
		"38e_fim_loja_avatar", "38h_fim_avatar_item":
			shop._tabs.selected.emit(2)
			shop._tabs.set_current(2)
			if shot == "38h_fim_avatar_item":
				shop._open_item(Cosmetics.HAT, "hat_crown")
		"38f_fim_cores":
			shop.add_child(AvatarPanel.new())
		"38g_fim_loja_perfil":
			shop._tabs.selected.emit(1)
			shop._tabs.set_current(1)


## Sala de boliche com mais duas contas, como o relay as confirmaria. Tarde, e
## não no `_next`: abrir a sala limpa os nomes e visuais da mesa anterior.
func _stage_lobby_looks(scene: Node) -> void:
	Net.player_names = {1: "Siks", 2: "Bertoldo"}
	Net.verified_seats = {1: {"user": "siks", "avatar": "", "elo": 0}, 2: {"user": "bert", "avatar": "", "elo": 0}}
	Net.looks = {
		1: {"frame": "frame_pioneer", "title": "title_pioneer", "name_color": "name_pioneer", "banner": "banner_pioneer"},
		2: {"frame": "frame_neon", "name_color": "name_neon"},
	}
	# Mesa cheia, com o "Começar" aceso: a presença é plantada na ponte.
	Pairing.relay._present = PackedInt32Array([0, 1, 2])
	Pairing.relay._sync_state()
	scene._refresh_seats()


func _process(_delta: float) -> void:
	_frames += 1
	if _frames == 30 and _shots[_index][1] == "11_arrasto":
		_stage_drag(_scene)
	if _frames == 20 and _shots[_index][1].begins_with("26"):
		_stage_chat(_scene, _shots[_index][1])
	# O aviso da partida mora na barra: uma frase de duas linhas, em pé, é o caso
	# apertado. Mostrado tarde, e não no `_ready`: o primeiro quadro de uma cena
	# leva segundos de verdade, e um aviso que nasce ali já sumiu na hora do print.
	if _frames == 20 and _shots[_index][1] == "04b_sala_visual":
		_stage_lobby_looks(_scene)
	if _frames == 20 and _shots[_index][1] == "27_aviso_xadrez":
		_scene._banner.show_message("Conexão instável. Tentando reconectar…", Banner.Kind.ALERT, true)
	# As cenas entram com um fade de 0,16s, e `modulate` no nó raiz é aplicado a
	# cada filho separadamente — no meio do fade um painel opaco deixa o que está
	# atrás aparecer. Um print tirado cedo demais documenta um bug que não existe.
	# A corrida precisa de chão: 8 s, com a contagem da largada.
	if _frames == (480 if _shots[_index][1] == "36c_kart_corrida" else 40):
		Stage.save(_stage, "user://shots/%s.png" % _shots[_index][1])
		print("shot ", _shots[_index][1])
		_next()


## Partida em andamento: as duas frotas no lugar, um navio inimigo já afundado,
## acertos e tiros n'água dos dois lados. É o estado que responde se os dois
## mares cabem na tela sem o de baixo virar decoração.
## Partida de Ludo no meio: peões nos quatro estados que o tabuleiro precisa
## saber desenhar — na base, na trilha, na reta final e em casa — e um dado
## rolado com peões acesos, que é o momento em que a tela pede uma decisão.
##
## Posição montada à mão e não jogada: uma partida de dado leva centenas de
## rolagens até ter peão em reta final, e nenhuma delas sai igual duas vezes.
## Uma mesa já aberta, e com o taco puxado.
##
## O triângulo intocado não mostra o que o jogo faz: ele é o mesmo em toda
## partida e não tem uma decisão à vista. Uma tacada de saída espalha as bolas, e
## o arrasto congelado é o que põe na foto a coisa que precisa ser julgada — a
## linha de mira, o ponto de contato e o anel de força.
## Boliche com três frames jogados à mão (strike, aberto e spare), o 4 e o 7 em
## pé para o primeiro jogador, e a mira com efeito. `swing` congela o balanço
## perto do fundo, com a barra de timing à vista.
func _stage_bowling(scene: Node, swing: bool, masks := [1023, 0b0011111111, 0b1100000000, 0b0111111111, 0, 951]) -> void:
	var rules: BowlingRules = scene._rules
	var state: MatchState = scene._state
	for mask in masks:
		rules.apply_move(state, BowlingRules.roll(mask))
	var view: BowlingView = scene._view
	view.aim_position = 0.45
	view.aim_direction = -0.25
	view.aim_spin = -0.55
	view.rack(BowlingRules.standing(state))
	scene._refresh()
	if swing:
		view._phase = BowlingView.Phase.SWING
		view._top = 60.0
		view._angle = 9.0
		view._swing = 0.0
		view._place_preview()
		view._sync()
		# Parada de vez: qualquer `_render` (um `resized` do palco, por exemplo)
		# religaria o `_process`, e o balanço soltaria a bola sozinho antes do print.
		view.process_mode = Node.PROCESS_MODE_DISABLED


func _stage_pool(scene: Node) -> void:
	scene._rules.trace_every = 0
	var mine := PoolRules.shootable(scene._state)
	scene._rules.apply_move(scene._state, PoolRules.shot(mine[0], Vector2(0.9, 0.42), 1.0))
	scene._rules.trace_every = PoolRules.TRACE_EVERY
	scene._view.state = scene._state
	scene._refresh()

	# O arrasto, armado à mão: o gesto de verdade precisa de um dedo, e a folha não
	# tem um. O que vai para a foto é o estado que ele produz.
	#
	# A mira é calculada, e não escrita: um `_pull` fixo aponta para onde as bolas
	# estavam na execução em que ele foi escolhido, e a primeira mudança na física
	# tira a foto da mesa e põe numa parede. Aqui ela procura o par
	# (bola minha, bola dele) mais curto — que é o que põe na foto as três coisas
	# que precisam ser julgadas: o taco, a bola fantasma e a seta de saída.
	var view: PoolView = scene._view
	var seat := PoolRules.turn_of(scene._state)
	var best := -1.0
	for from in PoolRules.shootable(scene._state):
		for ball in PoolRules.legal_targets(scene._state, seat):
			if ball == from:
				continue
			var aim := (
				PoolRules.position_of(scene._state, ball)
				- PoolRules.position_of(scene._state, from)
			)
			if best >= 0.0 and aim.length() >= best:
				continue
			best = aim.length()
			view._shooter = from
			view._aim = aim.normalized()
	# O taco meio puxado, sem dedo nenhum.
	view._stroke = CueStroke.new(0.0, 0.0)
	view._stroke.move(CueStroke.REACH * 0.55, 100.0)
	view._sync_cue()
	view._render()
	view.queue_redraw()


func _stage_ludo(scene: Node) -> void:
	var progress := LudoRules.progress(scene._state)
	var placed := [
		[0, 0, 9], [0, 1, 23], [0, 2, LudoRules.GOAL], [0, 3, LudoRules.BASE],
		[1, 0, 4], [1, 1, LudoRules.RING + 1], [1, 2, LudoRules.BASE], [1, 3, LudoRules.BASE],
		[2, 0, 17], [2, 1, 31], [2, 2, LudoRules.BASE], [2, 3, LudoRules.BASE],
		[3, 0, 6], [3, 1, LudoRules.GOAL], [3, 2, 44], [3, 3, LudoRules.BASE],
	]
	for entry in placed:
		progress[LudoRules.slot(entry[0], entry[1])] = entry[2]
	scene._state.meta[LudoRules.PROG] = progress
	scene._state.meta[LudoRules.TURN] = 0

	# Dado na mesa e peões acesos: é o estado que responde se o realce é achado
	# num tabuleiro de quatro cores.
	scene._die = 3
	scene._pending = scene._rules.moves_for(scene._state, 3)
	scene._board.state = scene._state
	scene._board.movable = scene._movable_tokens()
	scene._dice.value = 3
	scene._dice.enabled = false
	scene._update_tags()
	scene._status("%d peões podem andar." % scene._movable_tokens().size())


func _stage_battleship(scene: Node) -> void:
	for start in ["a1", "a3", "a5", "a7"]:
		scene._on_place_tapped(_sq(start))
	scene._confirm_fleet()

	var enemy := BattleshipRules.empty_grid()
	enemy = BattleshipRules.place(enemy, Board.Kind.BATTLESHIP, _sq("c2"), true)
	enemy = BattleshipRules.place(enemy, Board.Kind.CRUISER, _sq("f4"), false)
	enemy = BattleshipRules.place(enemy, Board.Kind.SUBMARINE, _sq("b6"), true)
	enemy = BattleshipRules.place(enemy, Board.Kind.DESTROYER, _sq("g7"), true)
	scene._on_enemy_fleet(enemy)

	# Nossos tiros: o destroier inimteiro afundado, dois acertos soltos no
	# encouraçado e alguns tiros n'água.
	for cell in ["g7", "h7", "c2", "d2", "a8", "e6", "h1", "b4"]:
		scene._state.side_to_move = Board.Side.WHITE
		scene._on_enemy_tapped(_sq(cell))
		scene._on_enemy_tapped(_sq(cell))

	# E os do oponente no nosso mar, para a grade de baixo não sair vazia.
	for cell in ["a1", "b1", "e3", "a5", "h8"]:
		scene._state.side_to_move = Board.Side.BLACK
		var shot := Move.new()
		shot.path = PackedInt32Array([_sq(cell)])
		scene._rules.apply_move(scene._state, shot)

	scene._state.side_to_move = Board.Side.WHITE
	scene._aim = _sq("d6")
	scene._refresh()


## Uma conversa já andando: frase pronta, reação e um texto comprido o bastante
## para quebrar linha, que é o caso que decide a largura da gaveta. O print do
## aviso recebe duas mensagens com a conversa fechada (aviso e contador); os
## outros abrem a gaveta.
func _stage_chat(scene: Node, shot: String) -> void:
	Net.chat = ChatLog.new()
	var said := [
		[1, {"q": 0}], [0, {"e": 6}],
		[1, {"s": "essa jogada foi de mestre, depois quero revanche valendo"}],
		[0, {"q": 1}], [1, {"e": 1}],
	]
	for index in said.size():
		Net.chat.receive(said[index][0], said[index][1], index * 2000)
	var bar: MatchBar = scene.get_node("%Bar")
	# Reações: a de quem está do outro lado e a própria, cada uma subindo da
	# etiqueta de quem mandou. Deitado, três cadeiras reagindo juntas.
	if shot.begins_with("26e") or shot.begins_with("26f"):
		Net._handle_message({"t": "chat", "e": 1}, 1)
		# E a da plateia, no balão da barra.
		Net._handle_message({"t": "chat", "e": 0, "n": "Caio"}, ChatLog.AUDIENCE)
		if shot.begins_with("26f"):
			Net._handle_message({"t": "chat", "e": 6}, 2)
		Net.send_emote(5)
		return
	if shot == "26c_conversa_aviso":
		Net._handle_message({"t": "chat", "e": 5}, 1)
		Net._handle_message({"t": "chat", "s": "Boa! Agora é a sua vez"}, 2)
	else:
		bar.chat.open()
