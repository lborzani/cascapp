extends Node

## Autoload `Game`: the handful of choices made in the menu that the pairing and
## match scenes need to read. Adding a third board game means adding one entry
## to `make_ruleset` and one button in the menu.

## `TRAINING` só existe na folha: ao começar vira SOLO (com bot) ou HOTSEAT (sem),
## com `training` ligado. Assim cada `mode == SOLO` do app continua valendo.
enum Mode { HOTSEAT, ONLINE, SOLO, TRAINING }
enum Role { HOST, GUEST }

const CHESS := &"chess"
const CHECKERS := &"checkers"
const BATTLESHIP := &"battleship"
const LUDO := &"ludo"
const MONOPOLY := &"monopoly"
const UNO := &"uno"
const TRUCO := &"truco"
const POOL := &"pool"
const BOWLING := &"bowling"
const KART := &"kart"
const VOLLEY := &"volley"

## Categorias do catálogo, na ordem em que a tela inicial as oferece.
##
## Existem porque a lista passou de dois jogos para sete, e sete linhas numa tela
## de 768 px é uma lista que se rola — e uma lista que se rola é uma lista onde o
## último jogo não é visto. O filtro não encurta o catálogo, encurta a **procura**.
##
## Três e não sete: uma categoria por jogo seria o mesmo que categoria nenhuma.
## O corte é pelo que o jogador reconhece de fora — peça num tabuleiro, dado que
## anda, carta na mão —, e não pela família de regras. Quem
## abre o app não sabe que batalha naval e xadrez são jogos de informação
## diferente; sabe que nos dois se olha para uma grade.
const CAT_BOARD := &"tabuleiro"
const CAT_DICE := &"dados"
const CAT_CARDS := &"cartas"
## Bola que rola numa mesa ou numa pista: sinuca e boliche. Nasceu com o boliche,
## que não é peça, dado nem carta — e com ele a sinuca deixou de ser a exceção
## guardada em "Tabuleiro".
const CAT_SPORT := &"esporte"

const CATEGORIES := [
	{"id": CAT_BOARD, "label": "Tabuleiro"},
	{"id": CAT_DICE, "label": "Dados"},
	{"id": CAT_CARDS, "label": "Cartas"},
	{"id": CAT_SPORT, "label": "Esporte"},
]

## Catálogo: o que a tela de escolha mostra, na ordem em que mostra.
##
## Mora aqui e não na tela porque duas telas leem — a grade da escolha e o
## cabeçalho da tela seguinte — e duas cópias da mesma lista é duas listas que
## podem discordar sobre o que é cada jogo. Acrescentar um jogo é acrescentar uma
## entrada, mais a regra em `make_ruleset`.
##
## Uma peça por jogo, desenhada pelo mesmo renderizador que o tabuleiro usa. Ela
## responde "que jogo é este" antes de o nome ser lido, e é a mesma peça que a
## lista de salas já mostrava — um cavalo é xadrez e uma dama é damas em todos os
## lugares do app.
##
## Era um pedaço de tabuleiro 4x4 por jogo, com quatro peças posicionadas à mão.
## Dizia a mesma coisa e custava uma lista de quatro triplas por entrada, mais 16
## casas desenhadas por cartão.
## O catálogo guarda a **espécie** da peça, não a peça pronta: `Board.piece()` é
## uma função, e uma chamada de função não cabe num `const`. Guardar a espécie
## também é mais honesto — de que lado ela é desenhada é decisão de quem desenha,
## e todo mundo desenha de brancas por contraste com o fundo escuro.
## Cada jogo declara **onde ele roda** (`scene`), **como pode ser jogado**
## (`modes`) e **se tem relógio** (`clock`). Antes essas três coisas estavam
## espalhadas: a cena era uma constante única no `game_menu`, os modos eram os
## quatro botões fixos da tela, e o relógio era um `game_id != CHECKERS` solto.
## Espalhadas, cada tela nova tinha de lembrar de perguntar — e a que esquecesse
## ofereceria um modo que não existe. Aqui não tem como esquecer.
##
## Batalha naval é só em rede, e por enquanto sem bot. Os dois jogadores não podem
## ver o mar um do outro, e num aparelho só isso exigiria uma cortina de "passe o
## celular" entre cada tiro — um modo que atrapalha mais do que serve.
const GAMES := [
	{
		"id": CHESS,
		"title": "Xadrez",
		"category": CAT_BOARD,
		"icon": Board.Kind.KNIGHT,
		"scene": "res://scenes/match.tscn",
		"coin_toss": true,
		"modes": [Mode.ONLINE, Mode.HOTSEAT, Mode.SOLO, Mode.TRAINING],
		"clock": true,
		"visible": true,
	},
	{
		"id": CHECKERS,
		"title": "Damas",
		"category": CAT_BOARD,
		"icon": Board.Kind.DAME,
		"scene": "res://scenes/match.tscn",
		"coin_toss": true,
		"modes": [Mode.ONLINE, Mode.HOTSEAT, Mode.SOLO],
		"clock": false,
		"visible": true,
	},
	{
		"id": BATTLESHIP,
		"title": "Batalha naval",
		"category": CAT_BOARD,
		"icon": Board.Kind.BATTLESHIP,
		"scene": "res://scenes/battleship_match.tscn",
		"modes": [Mode.ONLINE],
		"clock": false,
		"visible": true,
	},
	# Quatro jogadores, na sala e no sofá — e as cadeiras que sobrarem viram
	# máquina. `players` diz de que tamanho a sala nasce; o que falta para
	# fechá-la, em qualquer modo, é preenchido por bot.
	#
	# `bot_levels` falso: o adversário do Ludo é `LudoRules.best_move()`, quatro
	# regras de bolso sem profundidade de busca para regular. Oferecer "fácil,
	# médio, difícil" seria oferecer três nomes para o mesmo jogador.
	{
		"id": LUDO,
		"title": "Ludo",
		"category": CAT_DICE,
		"icon": Board.Kind.DIE,
		"scene": "res://scenes/ludo_match.tscn",
		"modes": [Mode.ONLINE, Mode.HOTSEAT, Mode.SOLO],
		"clock": false,
		"players": 4,
		"bot_levels": false,
		# Deitado como Metrópole, e por um motivo diferente do dela.
		#
		# Lá o tabuleiro é um anel cercado de painéis de texto, e em retrato ele
		# ficava com metade da largura. Aqui o tabuleiro é quadrado e já ocupava a
		# largura toda — deitado ele **não cresce**, e isso foi medido: 404 px em
		# retrato contra 402 deitado.
		#
		# O que muda é o resto da tela. Em retrato sobravam mais de cem pixels de
		# nada entre o dado e o botão de sair, com o placar espremido numa faixa;
		# deitado, placar e dado ficam ao lado do tabuleiro, cada um com a coluna
		# inteira — e o arranjo passa a ser o mesmo de Metrópole, que é o que faz
		# os dois jogos de mesa do app se parecerem entre si.
		"landscape": true,
		"visible": true,
	},
	# `landscape` é o único do app: o tabuleiro é um anel quadrado cercado de
	# painéis de texto, e em retrato ele fica com metade da largura da tela.
	#
	# `rounds` também: é o único jogo que pode acabar por tempo de mesa em vez de
	# por posição, e a escolha entre os dois formatos é do menu.
	{
		"id": MONOPOLY,
		"title": "Metrópole",
		"category": CAT_DICE,
		# A casinha, e não o dado: o dado já é o do Ludo, e com os dois iguais as
		# duas linhas do menu ficavam indistinguíveis de relance — o oposto do que
		# um ícone de jogo serve para fazer.
		"icon": Board.Kind.HOUSE,
		"scene": "res://scenes/monopoly_match.tscn",
		"modes": [Mode.ONLINE, Mode.HOTSEAT, Mode.SOLO],
		"clock": false,
		"players": 4,
		# O único jogo do catálogo em que a mesa **é uma escolha**. Ludo são quatro
		# porque são quatro cantos; aqui a regra vale para dois a seis, e a
		# diferença entre uma mesa de dois e uma de seis é a partida inteira — com
		# dois, metade do tabuleiro fica sem dono a partida toda.
		#
		# `players` continua sendo o padrão de quem não escolheu.
		"players_range": [MonopolyRules.MIN_SEATS, MonopolyRules.MAX_SEATS],
		"bot_levels": false,
		"landscape": true,
		"rounds": true,
		"visible": true,
	},
	# O primeiro jogo do catálogo com **mão oculta**.
	#
	# Sem "mesmo aparelho", e pelo mesmo motivo da batalha naval: seis mãos
	# escondidas num aparelho só exigiriam uma cortina de "passe o celular" a cada
	# turno. O modo existiria na lista sem existir de verdade.
	#
	# `bot_levels` falso como no Ludo e em Metrópole: o adversário é a heurística
	# de `UnoRules.best_move()`, meia dúzia de regras de bolso sem profundidade de
	# busca para regular. Uma busca honesta aqui precisaria de esperança
	# matemática sobre um baralho que ninguém vê.
	#
	# Sem `landscape`: o Uno segue o sensor e joga dos dois jeitos.
	#
	# Houve uma versão em retrato, com os adversários numa fileira de cartões no
	# topo, e ela quebrava exatamente onde a mesa cresce: seis cartões numa faixa
	# de 432 px dão 72 px cada, que é um nome cortado ao lado de um número. Por
	# isso o jogo passou um tempo só deitado. O que resolveu não foi a orientação,
	# foi o anel de assentos em volta do monte — e o anel cabe de pé também.
	#
	{
		"id": UNO,
		"title": "Uno",
		"category": CAT_CARDS,
		"icon": Board.Kind.CARD,
		"scene": "res://scenes/uno_match.tscn",
		# Sem "mesmo aparelho": mão oculta num aparelho só exigiria uma cortina de
		# "passe o celular" a cada turno — o mesmo motivo da batalha naval. Sala e
		# solo.
		"modes": [Mode.ONLINE, Mode.SOLO],
		"clock": false,
		"players": 4,
		"players_range": [UnoRules.MIN_SEATS, UnoRules.MAX_SEATS],
		"bot_levels": false,
		"visible": true,
	},
	# Truco paulista: mano a mano ou em duplas.
	#
	# Sem "mesmo aparelho", pelo motivo do Uno: mão oculta num aparelho só pede uma
	# cortina de "passe o celular" a cada carta.
	#
	# `players_choices` porque a mesa não é um intervalo: três não fecham duplas.
	# O menu oferece os dois tamanhos que existem, e não o 3 no meio deles.
	#
	# `bot_levels` falso: o adversário é `TrucoRules.best_move()`, um punhado de
	# regras de mesa (pedir com mão boa, guardar a carta quando o parceiro já leva)
	# sem profundidade de busca para regular.
	{
		"id": TRUCO,
		"title": "Truco",
		"category": CAT_CARDS,
		"icon": Board.Kind.CARD,
		"scene": "res://scenes/truco_match.tscn",
		"modes": [Mode.ONLINE, Mode.SOLO],
		"clock": false,
		"players": 4,
		"players_range": [TrucoRules.MIN_SEATS, TrucoRules.MAX_SEATS],
		"players_choices": TrucoRules.SEAT_CHOICES,
		"bot_levels": false,
		"visible": true,
	},
	# Sinuca em `CAT_SPORT`, junto do boliche. Morou em "Tabuleiro" enquanto era a
	# única bola do catálogo: uma categoria só para ela seria uma categoria por
	# jogo, que é o mesmo que categoria nenhuma.
	#
	# Os três níveis são os do `PoolBot`: o erro da mão, o repertório e se ela pensa
	# na jogada seguinte.
	{
		"id": POOL,
		"title": "Sinuca",
		"category": CAT_SPORT,
		"icon": Board.Kind.CUE,
		"scene": "res://scenes/pool_match.tscn",
		"modes": [Mode.ONLINE, Mode.HOTSEAT, Mode.SOLO],
		"clock": false,
		"bot_levels": true,
		# Deitado pelo motivo mais literal do catálogo: a mesa é duas vezes mais
		# larga que alta. Em retrato ela ocuparia um terço da tela.
		"landscape": true,
		"visible": true,
	},
	# Boliche em retrato: a pista sobe a tela. De 2 a 4 na mesa; no solo, as
	# cadeiras que sobram são máquina, como em Metrópole. Em rede, quem arremessa
	# manda o que caiu (ver `scenes/bowling_match.gd`).
	#
	# `bot_levels` falso: o bot é o mesmo arremesso de quem joga com um erro
	# sorteado no timing, e não uma busca com profundidade para regular.
	{
		"id": BOWLING,
		"title": "Boliche",
		"category": CAT_SPORT,
		"icon": Board.Kind.PIN,
		"scene": "res://scenes/bowling_match.tscn",
		"modes": [Mode.ONLINE, Mode.HOTSEAT, Mode.SOLO],
		"clock": false,
		"players": 2,
		"players_range": [2, BowlingRules.MAX_SEATS],
		"bot_levels": false,
		"visible": true,
	},
	# Kart: corrida arcade com os avatares, em paisagem. São sempre seis na pista: as
	# cadeiras vazias da sala são de bots, no nível que quem abriu escolheu.
	{
		"id": KART,
		"title": "Kart",
		"category": CAT_SPORT,
		"icon": Board.Kind.PIN,
		"scene": "res://scenes/kart_match.tscn",
		"modes": [Mode.ONLINE, Mode.SOLO],
		"clock": false,
		"players": 6,
		"bot_levels": true,
		"landscape": true,
		"visible": true,
	},
	# Vôlei de praia arcade, 2 contra 2 com os avatares, em paisagem. As cadeiras vazias da
	# sala são de bots, e quem abriu escolhe se dois amigos jogam juntos ou um contra o outro.
	{
		"id": VOLLEY,
		"title": "Vôlei",
		"category": CAT_SPORT,
		"icon": Board.Kind.PIN,
		"scene": "res://scenes/volley_match.tscn",
		"modes": [Mode.ONLINE, Mode.SOLO],
		"clock": false,
		"players": 4,
		"bot_levels": true,
		"landscape": true,
		"visible": true,
	},
]

## Os dois formatos da sinuca.
##
## Mata-mata primeiro, e é o padrão: é o jogo que se joga em bar no Brasil, e é o
## mais curto — duas cores, limpe a sua. A Bola 8 é a do 8 Ball Pool, com quinze
## bolas, lisas e listradas, e a 8 por último; entrou no lugar da brasileira.
const POOL_FORMATS := [
	{"label": "Mata-mata", "value": PoolRules.Format.KNOCKOUT},
	{"label": "Bola 8", "value": PoolRules.Format.EIGHT_BALL},
]

## As pistas do kart. `track` é o nome dos arquivos em `assets/kart/tracks/` (o
## modelo, a linha central e a miniatura da folha).
const KART_TRACKS := [
	{"label": "Metrópole", "value": 0, "track": "metropole"},
	{"label": "Orla", "value": 1, "track": "orla"},
	{"label": "Salão", "value": 2, "track": "salao"},
	# As grandes: cerca de 1.150 m, com 2 voltas.
	{"label": "Serra", "value": 3, "track": "serra"},
	{"label": "Parque", "value": 4, "track": "parque"},
	{"label": "Vila", "value": 5, "track": "vila"},
	# Com rampas, placas de turbo e obstáculos (`KartHazards`). É o último número que cabe nos
	# 3 bits de [method kart_option]: a próxima pista pede outro formato.
	{"label": "Fliperama", "value": 6, "track": "fliperama"},
]

## Os limites de pontos do vôlei: ganha quem chega primeiro, sem abrir dois.
const VOLLEY_POINTS := [
	{"label": "5 pontos", "value": 5},
	{"label": "7 pontos", "value": 7},
	{"label": "14 pontos", "value": 14},
	{"label": "21 pontos", "value": 21},
]

## Os dois jeitos de jogar Uno.
##
## A regra da casa existia e não tinha onde ser escolhida: ela nascia do disco
## (`Prefs`) e ficava lá, sem nenhuma tela que a oferecesse. Uma regra que muda a
## partida inteira — um 7 troca a mão com alguém, um 0 roda as mãos da mesa —
## decidida uma vez e nunca mais é uma regra que o jogador não escolheu.
##
## Ela entra pela mesma porta do formato de Metrópole e do da sinuca, e não por
## um interruptor próprio: as três perguntam "como esta partida vai ser" e quem
## responde é quem abre a mesa.
const UNO_FORMATS := [
	{"label": "Uno normal", "value": 0},
	{"label": "Regra do 0 e 7", "value": 1},
]

## Formatos de Metrópole. O primeiro é jogar até sobrar um, e é o padrão: é o
## jogo como ele é. Os outros existem porque "até sobrar um" pode levar horas, e
## um jogo de tabuleiro num celular precisa de uma versão que cabe num intervalo.
##
## Fechado o número de voltas, vence o maior patrimônio — que é uma partida
## diferente de verdade, não a mesma partida abreviada: quem está com dinheiro
## parado no fim da décima rodada perde para quem gastou tudo em casas.
const ROUND_LIMITS := [
	{"label": "Até a falência", "rounds": 0},
	{"label": "10 rodadas", "rounds": 10},
	{"label": "20 rodadas", "rounds": 20},
	{"label": "30 rodadas", "rounds": 30},
]

## Rodadas até o fim em Metrópole, ou 0 para jogar até sobrar um. Escolhido no
## menu, como o ritmo do xadrez — e guardado aqui pelo mesmo motivo: quem
## hospeda decide, e duas mesas com limites diferentes não seriam uma partida.
##
## Em rede ele viaja no `welcome` como `Net.option`, e quem entra recebe o do
## anfitrião por cima do que tiver escolhido aqui.
var round_limit := 0
## Tamanho de mesa escolhido no menu, ou 0 para o padrão do catálogo. Como o
## limite de rodadas, quem hospeda decide — e quem entra recebe o dele pela
## capacidade da sala, sem passar por aqui.
var table_size := 0

## A regra da casa do Uno: um 7 troca a mão com alguém, um 0 roda as mãos da mesa.
##
## Como o limite de rodadas de Metrópole, quem hospeda decide e quem entra recebe
## a dele — duas mesas que discordassem disto não seriam a mesma partida, e a
## divergência seria a mais grave que este app comporta, porque ela reescreve as
## mãos inteiras.
##
## Nasce do disco (`Prefs`) e não de um padrão escrito aqui: é a única escolha de
## partida do app que sobrevive ao fechamento, e sobrevive porque regra de casa é
## de quem joga, não da sessão.
var uno_sevens := Prefs.sevens_on()

## Formato da sinuca: mata-mata (as duas cores) ou Bola 8 (lisas e listradas).
##
## Como o limite de rodadas de Metrópole, quem hospeda decide e viaja no
## `welcome`. É o único campo de `option` que **não** carrega semente nenhuma — a
## sinuca é o único jogo do app sem sorteio: a mesa nasce sempre igual e a única
## entrada é a tacada.
var pool_format := PoolRules.Format.KNOCKOUT
## A pista escolhida do kart, índice em [constant KART_TRACKS].
var kart_track := 0
## O campeonato de kart escolhido na página, ou nulo na corrida avulsa.
var kart_cup: KartCup = null
## O limite de pontos do vôlei, um de [constant VOLLEY_POINTS].
var volley_points := 5
## Na sala de vôlei, os dois primeiros jogam um contra o outro, e não juntos.
var volley_rivals := false

## Bit alto de [method host_option], acima da semente do baralho do Uno.
##
## Empacotado em vez de um campo novo no `welcome` porque `net_link.gd` não é
## canal de configuração — uma segunda coisa a sincronizar é uma segunda coisa que
## pode chegar errada. E os dois **têm** de chegar juntos: um baralho certo sob
## uma regra errada é a mesma partida discordando de si mesma.
const UNO_SEVENS_BIT := 1 << 30


## O jogo acaba por número de rodadas, e o menu deve perguntar qual. Ausente é
## não — que é todo o resto do catálogo.
func supports_rounds(id: StringName = game_id) -> bool:
	return bool(entry_of(id).get("rounds", false))


## Rótulo do formato escolhido, para as telas que anunciam a partida.
func round_limit_label() -> String:
	for entry in ROUND_LIMITS:
		if int(entry["rounds"]) == round_limit:
			return str(entry["label"])
	return "%d rodadas" % round_limit


## Os formatos que este jogo oferece, como `{label, value}`, ou vazio.
##
## Existe porque **dois** jogos passaram a perguntar a mesma coisa de formas
## diferentes: Metrópole escolhe um limite de rodadas e a sinuca escolhe entre
## duas regras. A tela do menu não precisa saber a diferença — ela desenha uma
## fileira de botões e devolve o `value` escolhido —, e sem isto ela teria uma
## seção por jogo, cada uma com o mesmo código e um `if` diferente.
func formats_of(id: StringName = game_id) -> Array:
	if supports_rounds(id):
		var limits := []
		for entry in ROUND_LIMITS:
			limits.append({"label": entry["label"], "value": entry["rounds"]})
		return limits
	if id == POOL:
		return POOL_FORMATS
	if id == UNO:
		return UNO_FORMATS
	if id == KART:
		return KART_TRACKS
	if id == VOLLEY:
		return VOLLEY_POINTS
	return []


## O formato escolhido agora, no vocabulário do jogo. Ver [method formats_of].
func format_value(id: StringName = game_id) -> int:
	if supports_rounds(id):
		return round_limit
	if id == POOL:
		return pool_format
	if id == KART:
		return kart_track
	if id == VOLLEY:
		return volley_points
	return (1 if uno_sevens else 0) if id == UNO else 0


func set_format(value: int, id: StringName = game_id) -> void:
	if supports_rounds(id):
		round_limit = value
	elif id == POOL:
		pool_format = value
	elif id == KART:
		kart_track = value
	elif id == VOLLEY:
		volley_points = value
	elif id == UNO:
		# Gravado no disco além de guardado aqui: regra de casa é de quem joga, não
		# da sessão, e é a única escolha de partida do app que sobrevive ao
		# fechamento. Ver [member uno_sevens].
		uno_sevens = value != 0
		Prefs.set_sevens(uno_sevens)

## O número que quem abre a sala decide e que viaja no `welcome` (`Net.option`).
##
## Um campo só no protocolo, e dois significados — porque são dois jogos que
## precisam dizer alguma coisa ao entrar, e nunca o mesmo jogo dizendo as duas:
##
## - **Metrópole**: o limite de rodadas, escolhido no menu. Duas mesas com
##   limites diferentes não seriam a mesma partida;
## - **Uno**: a semente do baralho nos 30 bits de baixo, e a regra da casa do 0 e
##   do 7 no bit 30. É o único que usa o campo para **duas** respostas, e elas
##   viajam juntas de propósito — separá-las em dois campos seria admitir um
##   estado em que o baralho chegou e a regra não;
## - **Truco**: só a semente do baralho, que é rembaralhado a cada mão;
## - **Kart**: a pista, o nível dos bots, a semente e os itens. Ver [method kart_option];
## - **Vôlei**: os pontos, o nível dos bots, os times e a semente. Ver [method volley_option].
##
## A semente é sorteada aqui, e não na cena da partida: quando a cena abre, quem
## entrou já precisa tê-la recebido, e o `welcome` sai desta tela.
func host_option(id: StringName = game_id) -> int:
	if id == UNO:
		# Trinta bits de semente para sobrar o de cima, e nunca zero: o xorshift tem o zero como ponto fixo, e um baralho
		# semeado em zero é as 108 cartas na ordem de fábrica.
		var packed := (randi() & 0x3FFFFFFF) | 1
		return packed | UNO_SEVENS_BIT if uno_sevens else packed
	if id == TRUCO:
		# Só a semente do baralho: o tamanho da mesa já viaja na capacidade da sala.
		return (randi() & 0x3FFFFFFF) | 1
	if id == POOL:
		# Sem semente: a sinuca é o único jogo do app sem sorteio nenhum. A mesa
		# nasce sempre igual e a única entrada é a tacada.
		return pool_format
	if supports_rounds(id):
		return round_limit
	if id == KART:
		if kart_cup != null:
			return kart_option(KART_CUP, bot_level, kart_cup.seed_value - 1, Prefs.kart_items())
		return kart_option(kart_track, bot_level, randi(), Prefs.kart_items())
	if id == VOLLEY:
		var packed := volley_option(volley_points, bot_level, volley_rivals, randi())
		# O cenário sai da semente, e quem abre a sala não repete o da última partida.
		var court := load("res://scenes/volley_match.gd")
		if volley_seed_of(packed) % court.SCENES.size() == court.last_scenery:
			packed += 1 << 5
		return packed
	return 0


## No lugar da pista, em [method kart_option]: a sala corre um campeonato.
const KART_CUP := 7


## O kart leva a pista (3 bits), o nível dos bots (2 bits), a semente da grade e dos
## bots (20 bits) e se a corrida tem itens (1 bit). No campeonato a pista é
## [constant KART_CUP], e a semente sorteia as quatro. Mudou aqui, muda o carimbo do kart em
## `RULES_STAMP` (`net_link.gd`): a versão antiga abriria outra pista.
static func kart_option(track: int, level: int, seed_value: int, items := false) -> int:
	return track | (level << 3) | ((seed_value & 0xFFFFF) << 5) | (int(items) << 25)


static func kart_items_of(option: int) -> bool:
	return option & (1 << 25) != 0


static func kart_track_of(option: int) -> int:
	return clampi(option & 7, 0, KART_TRACKS.size() - 1)


## O campeonato que a sala corre, no começo, ou nulo se ela é de uma corrida só.
static func kart_cup_of(option: int) -> KartCup:
	return KartCup.new(kart_seed_of(option), kart_level_of(option)) if option & 7 == KART_CUP else null


static func kart_level_of(option: int) -> int:
	return clampi((option >> 3) & 3, 0, KartBot.LEVELS.size() - 1)


static func kart_seed_of(option: int) -> int:
	return ((option >> 5) & 0xFFFFF) + 1


## O vôlei leva o limite (2 bits, a posição em [constant VOLLEY_POINTS]), o nível dos bots
## (2 bits), se os dois primeiros são rivais (1 bit) e a semente dos bots e do cenário (20).
static func volley_option(points: int, level: int, rivals: bool, seed_value: int) -> int:
	var at := VOLLEY_POINTS.find_custom(func(entry: Dictionary) -> bool: return entry["value"] == points)
	return maxi(at, 0) | (level << 2) | (int(rivals) << 4) | ((seed_value & 0xFFFFF) << 5)


static func volley_points_of(option: int) -> int:
	return VOLLEY_POINTS[option & 3]["value"]


static func volley_level_of(option: int) -> int:
	return clampi((option >> 2) & 3, 0, VolleyBot.LEVELS.size() - 1)


static func volley_rivals_of(option: int) -> bool:
	return option & 16 != 0


static func volley_seed_of(option: int) -> int:
	return ((option >> 5) & 0xFFFFF) + 1


## As duas metades de `option` no Uno.
##
## `static` porque quem lê é a cena da partida **e** o teste de regras, e o teste
## roda sem autoload. Pelo mesmo motivo elas não consultam nada deste arquivo.
static func uno_seed_of(option: int) -> int:
	return (option & 0x3FFFFFFF) | 1


static func truco_seed_of(option: int) -> int:
	return (option & 0x3FFFFFFF) | 1


static func uno_sevens_of(option: int) -> bool:
	return (option & UNO_SEVENS_BIT) != 0


## Quantos jogadores esta partida tem. Ausente é dois, que é o caso de três dos
## cinco jogos — e do app inteiro, que nasceu binário.
##
## Existe porque o menu precisa dizer "quatro jogadores, um aparelho" no Ludo e
## "dois" nos outros, e um `if id == LUDO` na tela seria a regra do jogo morando
## fora do catálogo — que é exatamente o que este dicionário existe para evitar.
##
## Nos jogos com `players_range` a resposta é o que foi escolhido no menu, quando
## houve escolha. O padrão do catálogo continua respondendo por quem entrou
## direto — e por quem **entra numa sala**, onde quem manda é o tamanho que veio
## do anfitrião pelo `welcome`, não o que este aparelho escolheu.
func players_of(id: StringName = game_id) -> int:
	var entry := entry_of(id)
	var span: Array = entry.get("players_range", [])
	if not span.is_empty() and table_size > 0:
		var count := clampi(table_size, int(span[0]), int(span[1]))
		# Uma mesa de outro jogo (um Uno de 3) não vira um tamanho que este não tem.
		var choices: Array = entry.get("players_choices", [])
		return count if choices.is_empty() or choices.has(count) else int(entry.get("players", 2))
	return int(entry.get("players", 2))


## Tamanhos de mesa que o jogo aceita, ou vazio quando ele tem um só. O menu só
## pergunta onde há o que responder.
func players_range(id: StringName = game_id) -> Array:
	return entry_of(id).get("players_range", [])


## Os tamanhos de mesa que o menu oferece, em ordem. Quase sempre é o intervalo
## inteiro; o truco declara só os que existem (2 e 4) em `players_choices`.
func players_choices(id: StringName = game_id) -> Array:
	var entry := entry_of(id)
	var listed: Array = entry.get("players_choices", [])
	if not listed.is_empty():
		return listed
	var span: Array = entry.get("players_range", [])
	var counts := []
	if not span.is_empty():
		for count in range(int(span[0]), int(span[1]) + 1):
			counts.append(count)
	return counts


## O bot deste jogo tem níveis para escolher. Falso onde ele é uma heurística
## fixa, e aí a tela de ajustes não oferece uma escolha que não existe.
func bot_levels(id: StringName = game_id) -> bool:
	return bool(entry_of(id).get("bot_levels", true))


## O jogo pede o aparelho deitado. Ausente é retrato, que é o app inteiro.
##
## Mora no catálogo pelo mesmo motivo do relógio: quem gira a tela é a cena da
## partida, mas quem **desgira** é `reset_to_menu()`, e as duas precisam
## concordar sobre quais jogos giram. Um `if game_id == X` em cada uma seria
## duas listas — e a que ficasse desatualizada devolveria o menu deitado.
func landscape(id: StringName = game_id) -> bool:
	return bool(entry_of(id).get("landscape", false))


## Peça que representa o jogo, ou 0 se ele não estiver no catálogo. Ponto único:
## a grade de escolha, o cabeçalho da tela seguinte e a lista de salas pedem a
## mesma coisa, e três respostas separadas viravam três desenhos que podiam
## divergir.
func piece_of(id: StringName) -> int:
	var entry := entry_of(id)
	if entry.is_empty():
		return 0
	return Board.piece(Board.Side.WHITE, int(entry["icon"]))


## A categoria de um jogo, ou vazio para quem não declarou uma. Vazio não é erro:
## um jogo sem categoria continua aparecendo em "Todos", e é só o filtro dele que
## não existe — um jogo que some da tela porque esqueceram uma chave é pior que um
## jogo sem filtro.
func category_of(id: StringName) -> StringName:
	return entry_of(id).get("category", &"")


## Os jogos que a tela inicial mostra, já filtrados.
##
## `category` vazio é "todos". A lista respeita `visible` — quem não tem cena não
## entra em filtro nenhum — e devolve os ids na ordem do catálogo, que é a ordem
## em que o app quer ser descoberto.
##
## Mora aqui e não na tela porque é uma pergunta sobre o catálogo, e o catálogo é
## daqui. A tela que filtrasse sozinha teria de conhecer `visible` e `category`,
## que são detalhes desta lista.
func games_in(category: StringName = &"") -> Array[StringName]:
	var ids: Array[StringName] = []
	for entry in GAMES:
		if not entry.get("visible", true):
			continue
		if not category.is_empty() and entry.get("category", &"") != category:
			continue
		ids.append(entry["id"])
	return ids


## Os favoritos que ainda existem no catálogo, na ordem do catálogo.
##
## Na ordem do catálogo e não na de quem favoritou: a lista de favoritos aparece
## acima da lista inteira, e duas ordens diferentes para os mesmos jogos fazem o
## olho procurar duas vezes.
##
## O filtro por existência é o que protege de um favorito gravado por um build
## anterior — um jogo removido do catálogo sai dos favoritos sozinho, sem precisar
## de migração no disco.
func favorite_games() -> Array[StringName]:
	var saved := Prefs.favorites()
	var ids: Array[StringName] = []
	for id in games_in():
		if saved.has(String(id)):
			ids.append(id)
	return ids


func entry_of(id: StringName) -> Dictionary:
	for entry in GAMES:
		if entry["id"] == id:
			return entry
	return {}


## Cena de partida do jogo. Cada um tem a sua: batalha naval não seleciona nem
## move peça, não tem relógio nem pré-movimentação, e nada do `match.tscn` — que
## é inteiro sobre essas coisas — sobreviveria à adaptação.
func match_scene(id: StringName = game_id) -> String:
	return str(entry_of(id).get("scene", "res://scenes/match.tscn"))


func supports_mode(mode: int, id: StringName = game_id) -> bool:
	var modes: Array = entry_of(id).get("modes", [])
	return modes.has(mode)


## O jogo foi desligado no painel de administração. Vale para partida nova, em
## qualquer modo: a que está em andamento termina, e quem caiu dela volta.
##
## O APK de teste (exportado com `teste` em `custom_features`) abre assim mesmo: é
## nele que se joga o que ainda não voltou. Só fora de rede; o relay também
## recusa jogo desligado.
func is_off(id: StringName = game_id) -> bool:
	return not test_build and Account.games_off.has(String(id))


var test_build := OS.has_feature("teste")


## O recado do painel para quem procura o jogo desligado.
func off_notice(id: StringName = game_id) -> String:
	var notice := str(Account.games_off.get(String(id), ""))
	return notice if not notice.is_empty() else "Este jogo está em manutenção. Volte mais tarde."


## Computador, e não celular ou tablet: o executável de PC, ou o navegador fora
## do Android e do iOS. Num computador ninguém passa a máquina de mão em mão nem a
## deita na mesa entre dois jogadores, então o modo "mesmo aparelho" não aparece.
##
## Sem tela (`headless`, os testes e o CI) conta como aparelho de mão, para os
## testes de sempre verem todos os modos; os do computador ligam isto à mão.
var desktop := _detect_desktop()


static func _detect_desktop() -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	if OS.has_feature("web"):
		return not OS.has_feature("web_android") and not OS.has_feature("web_ios")
	return OS.has_feature("pc")


## Um modo que o jogo aceita **e** que este aparelho consegue executar. Sala
## precisa de servidor configurado; o mesmo aparelho, de um aparelho de mão
## (`desktop`); o bot e o treino só precisam da tela. Com o jogo fora do ar não há
## modo nenhum, e é daqui que a tela inicial, a página do jogo e o convite de amigo
## ficam sabendo.
func mode_available(mode: int, id: StringName = game_id) -> bool:
	if is_off(id) or not supports_mode(mode, id):
		return false
	if mode == Mode.HOTSEAT:
		return not desktop
	return Net.relay_available() if mode == Mode.ONLINE else true


## Falso quando nenhum modo do jogo funciona neste build — hoje só acontece com
## um jogo exclusivo de rede num build sem servidor. A tela de escolha apaga o
## cartão em vez de escondê-lo: um jogo que some da grade parece um jogo que
## deixou de existir, e o jogador fica procurando o que ele fez de errado.
func playable(id: StringName = game_id) -> bool:
	for mode in entry_of(id).get("modes", []):
		if mode_available(mode, id):
			return true
	return false

## Ritmos oferecidos no menu. O primeiro é a ausência de relógio, e é o padrão:
## quem quer jogo rápido escolhe, quem não quer nem precisa saber que existe.
##
## O incremento em `3 + 2` é o que torna partida curta jogável num celular —
## sem ele os últimos lances viram corrida de toque, não de xadrez.
const TIME_CONTROLS := [
	{"label": "Sem relógio", "initial": 0.0, "increment": 0.0},
	{"label": "1:30", "initial": 90.0, "increment": 0.0},
	{"label": "3 + 2", "initial": 180.0, "increment": 2.0},
	{"label": "5 min", "initial": 300.0, "increment": 0.0},
	{"label": "10 min", "initial": 600.0, "increment": 0.0},
]

var mode := Mode.HOTSEAT
var role := Role.HOST
var game_id := CHESS
var local_side := Board.Side.WHITE
## Nosso lugar na mesa, nos jogos de mais de dois. No Ludo é a cor que se joga —
## assento 0 é o vermelho. Nos jogos de dois `local_side` continua respondendo, e
## isto fica em zero sem significar nada.
var local_seat := 0


## O visual de quem está num assento, em qualquer modo: online, o que cada
## aparelho disse no aperto de mão; fora de rede, o do dono do aparelho no assento
## dele. Máquinas e o segundo jogador do mesmo aparelho ficam no padrão.
##
## Mora aqui, e não no `Net`: quem sabe o modo e o assento local é este arquivo,
## e o `Net` é transporte. Lá, ler `Game` e `Account` fazia o `net_link.gd` não
## compilar sem autoloads, e os testes de rede (`--script`) paravam na fase 0.
func seat_look(seat: int) -> Dictionary:
	if mode == Mode.ONLINE:
		return Net.look_of(seat)
	return Account.look if seat == local_seat else {}

## Índice em `TIME_CONTROLS`. Em rede quem hospeda decide, e o convidado recebe
## o índice no handshake — dois relógios diferentes não seriam uma partida.
var time_control := 0
## A sala aparece na lista pública de partidas esperando alguém.
##
## Padrão **falso**, e isso é a escolha de privacidade do app: o código de 6
## caracteres é um segredo, e quem abre uma partida para um amigo não deve
## receber um estranho por não ter percebido uma opção.
var listed_room := false
## Payload de um QR lido antes de o processo morrer, passado da tela inicial
## para a de entrar. Só isso: quem lê um QR com o app aberto recebe o sinal do
## `Pairing` na hora e não precisa de estado guardado em lugar nenhum.
var join_info := {}

## Índice em `Bot.LEVELS`. Começa no médio: o fácil erra de propósito e o difícil
## pensa alguns segundos por lance, e nenhum dos dois é a primeira impressão que
## se quer dar de um adversário.
var bot_level := 1
## Índice em `Bot.CHESS_LEVELS`, o título do adversário no xadrez. Começa em
## Avançado (1600), perto do Médio de antes.
var chess_level := 2


## O nível valendo para o jogo atual: o título no xadrez, o índice de
## `Bot.LEVELS` nos outros.
func current_bot_level() -> int:
	return chess_level if game_id == CHESS else bot_level
## Cor do bot. O jogador escolhe a dele no painel de ajustes, e a revanche troca
## as duas — pelo mesmo motivo da revanche em rede: começar sempre de brancas é
## meia vantagem repetida.
var bot_side := Board.Side.BLACK


## Só o xadrez usa relógio. A regra mora no catálogo, e não na tela que oferece a
## escolha: assim nenhum caminho — sala pela lista, QR, NFC, revanche — consegue
## ligar um cronômetro num jogo que não o tem. Uma tela a mais que esquecesse de
## perguntar seria um bug; uma coluna no catálogo não tem como ser esquecida.
func supports_clock(id: StringName = game_id) -> bool:
	return bool(entry_of(id).get("clock", false))


func has_clock() -> bool:
	return not training and supports_clock() and clock_initial() > 0.0


func clock_initial() -> float:
	return float(_time_control()["initial"])


func clock_increment() -> float:
	return float(_time_control()["increment"])


func clock_label() -> String:
	return clock_label_for(time_control)


## Rótulo de um ritmo qualquer, não só o escolhido. A lista de salas recebe o
## índice do servidor e precisa traduzir o ritmo de partidas alheias.
func clock_label_for(index: int) -> String:
	return str(TIME_CONTROLS[clampi(index, 0, TIME_CONTROLS.size() - 1)]["label"])


func _time_control() -> Dictionary:
	return TIME_CONTROLS[clampi(time_control, 0, TIME_CONTROLS.size() - 1)]




func make_ruleset(id: StringName = game_id) -> Ruleset:
	match id:
		CHECKERS:
			return CheckersRules.new()
		BATTLESHIP:
			return BattleshipRules.new()
		LUDO:
			return LudoRules.new()
		UNO:
			# A semente **não** entra aqui: ela vem do `welcome` em rede e de um
			# sorteio local no solo, e nenhum dos dois é resposta que este autoload
			# tenha. Quem a preenche é `uno_match.gd`. O que sai daqui é a mesa e a regra da casa.
			var uno := UnoRules.new()
			uno.seats = players_of(UNO)
			uno.sevens = uno_sevens
			return uno
		TRUCO:
			# A semente vem do `welcome` ou de um sorteio local; quem a preenche é
			# `truco_match.gd`, como no Uno.
			var truco := TrucoRules.new()
			truco.seats = TrucoRules.clamp_seats(players_of(TRUCO))
			return truco
		MONOPOLY:
			var monopoly := MonopolyRules.new()
			monopoly.seats = players_of(MONOPOLY)
			monopoly.round_limit = round_limit
			return monopoly
		POOL:
			var pool := PoolRules.new()
			pool.format = pool_format
			return pool
		BOWLING:
			var bowling := BowlingRules.new()
			bowling.seats = players_of(BOWLING)
			return bowling
		_:
			return ChessRules.new()


## O nome do jogo sai do **catálogo**, e não de `make_ruleset(id).display_name()`.
##
## Aquele caminho instanciava a regra inteira para ler uma string. O catálogo já
## sabia o nome — as duas telas de menu leem `title` de lá desde
## sempre —, e era esta a única resposta que vinha por outro caminho.
func game_title(id: StringName = game_id) -> String:
	return str(entry_of(id).get("title", ""))


## Partida de estudo: dá para desfazer lances e cada um ganha a nota do motor.
## Sem relógio, sem histórico, sem rating.
var training := false
## No treino, se há bot do outro lado. Sem bot, quem segura o aparelho joga os dois.
var training_bot := true
## Lances (UCI) já jogados ao abrir o treino — a linha escolhida no guia de aberturas.
var training_line := PackedStringArray()


func start_training(id: StringName) -> void:
	if training_bot:
		start_solo(id)
	else:
		start_hotseat(id)
	training = true


func start_hotseat(id: StringName) -> void:
	training = false
	mode = Mode.HOTSEAT
	game_id = id
	local_side = Board.Side.WHITE


func start_solo(id: StringName) -> void:
	training = false
	mode = Mode.SOLO
	game_id = id
	local_side = Board.opponent(bot_side)


## Verdadeiro quando o lado da vez é o do bot. Uma pergunta só, num lugar só: a
## tela, o relógio e o tabuleiro consultam isto em vez de cada um refazer a conta
## com `mode` e `bot_side` — que é como um deles acaba discordando dos outros.
func bot_turn(side_to_move: int) -> bool:
	return mode == Mode.SOLO and side_to_move == bot_side


## Quando esta partida começou, em tempo Unix. Zero fora de partida.
##
## Aqui e não em cada cena porque a resposta atravessa a troca de tela: numa
## reconexão o app volta pela tela de entrar e monta a cena da partida de novo, e
## a pergunta "há quanto tempo isto está acontecendo" não pode recomeçar do zero
## só porque um nó foi recriado.
var match_started_at := 0
## A partida aberta por `begin_match()` é uma que já estava em curso nesta sala:
## o app voltou de uma queda ou foi reaberto. A moeda do sorteio de cor só gira
## na primeira vez.
var match_resumed := false


## Marca o começo da partida, ou recupera o de uma que já estava em curso.
##
## Chamado pelas cinco cenas de partida ao abrir. Numa sala em rede, a resposta
## vem do disco quando o código é o mesmo de antes: é o caminho de quem caiu e
## voltou. Sem sala — mesmo aparelho, contra o bot — o começo é agora, porque uma
## partida local que o processo perdeu não tem como ser retomada.
##
## É também aqui que a **cadeira** vai para o disco: a chave do assento, junto com a
## sala e o jogo. Um celular que fica sem bateria ou tem o app fechado pelo sistema
## perde o processo inteiro, e com ele a chave que a ponte tinha em memória — sem a
## cópia em disco, voltar pelo código o sentaria no primeiro assento livre.
func begin_match() -> void:
	var now := int(Time.get_unix_time_from_system())
	var code := Net.room_code()
	match_started_at = Prefs.match_start(code, now) if not code.is_empty() else now
	match_resumed = match_started_at != now
	if not code.is_empty() and not Net.seat_key().is_empty():
		Prefs.remember_rejoin(code, game_id, Net.seat_key(), now)


## A hora da saída vai para o disco já aqui: depois do segundo plano, o sistema encerra o
## processo sem avisar.
func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST:
			if not Net.is_spectator:
				Prefs.mark_left(Net.room_code(), int(Time.get_unix_time_from_system()))
		NOTIFICATION_APPLICATION_RESUMED:
			if not Net.is_spectator:
				Prefs.mark_left(Net.room_code(), 0)


## Zera o relógio. É a revanche: a sala é a mesma e a partida é outra, e sem isto
## o `begin_match()` devolveria o começo da anterior.
func restart_match() -> void:
	var now := int(Time.get_unix_time_from_system())
	var code := Net.room_code()
	match_started_at = Prefs.restart_match(code, now) if not code.is_empty() else now


## Grava no histórico a partida que acabou de terminar (ver `MatchLog`). As sete
## cenas chamam no fim, com o humor do cartão (`ResultHeader.Mood`, ou -1 sem
## vencedor) e os números dele; `extra` é o que só o jogo sabe (os lances do
## xadrez). Quem assiste não grava: a partida não é dele. Devolve a linha, ou a
## que já estava lá quando o fim chega de novo.
func record_result(mood: int, stats: Array = [], extra := {}) -> Dictionary:
	# O "Jogar de novo" está na tela: o jogo pode ter saído do ar durante a partida.
	Account.fetch_games()
	if Net.is_spectator or match_started_at <= 0:
		return {}
	var games := Prefs.history()
	if not games.is_empty() and MatchLog.same_match(games[0], game_id, match_started_at):
		return games[0]
	var mode_name: String = {Mode.HOTSEAT: "hotseat", Mode.ONLINE: "online", Mode.SOLO: "solo"}[mode]
	var entry := MatchLog.entry(
		game_id, mode == Mode.HOTSEAT, mode_name, mood, against_label(), stats,
		match_started_at, int(Time.get_unix_time_from_system())
	)
	entry.merge(extra, true)
	Prefs.record_game(entry)
	Account.push_matches()
	return entry


## "Contra o bot (Médio)", "No mesmo aparelho", "Online contra Ana, Beto".
func against_label() -> String:
	match mode:
		Mode.SOLO:
			return "Contra o bot (%s)" % Bot.level_label(game_id, current_bot_level())
		Mode.ONLINE:
			var names := PackedStringArray()
			for seat: int in Net.player_names:
				if seat != Net.local_seat and not Net.name_of(seat).is_empty():
					names.append(Net.name_of(seat))
			return "Online contra %s" % (", ".join(names) if not names.is_empty() else "Oponente")
	return "No mesmo aparelho"


func reset_to_menu() -> void:
	# Sair **avisando** é desistir da cadeira: a volta deixa de ser oferecida. Cair
	# não passa por aqui — o processo morre, ou a ponte perde a rede — e é
	# justamente o caso em que a tela inicial oferece voltar.
	#
	# `connected` é o que separa os dois: é ele que faz o `leave` mandar o `bye`.
	# E a partida que acabou porque o outro foi embora também não tem para onde
	# voltar, mesmo sem `bye` nosso.
	# Quem só assistia não tinha cadeira, e a volta guardada é de outra partida:
	# a dele, de quando caiu antes de vir assistir.
	if (Net.connected or Net.session_ended()) and not Net.is_spectator:
		Prefs.forget_rejoin()
	elif not Net.is_spectator:
		Prefs.mark_left(Net.room_code(), int(Time.get_unix_time_from_system()))
	Net.leave()
	Pairing.nfc.stop()
	Pairing.qr_scanner.stop()
	# Incondicional de propósito: desgirar só quando `landscape()` é verdadeiro
	# dependeria de `game_id` ainda ser o do jogo que girou, e ele já pode ter
	# sido trocado por quem chamou. Voltar ao retrato quando já se está nele não
	# custa nada — `Orientation` compara antes de escrever.
	Orientation.reset(get_tree())
	mode = Mode.HOTSEAT
	training = false
	training_line = PackedStringArray()
	join_info = {}
	# Fora de partida não há relógio a contar. O que ficou gravado no disco não é
	# apagado aqui de propósito: é justamente o que faz a volta pela mesma sala
	# reencontrar o começo certo, e sair para o menu é o caminho normal de quem vai
	# tentar entrar de novo.
	match_started_at = 0
