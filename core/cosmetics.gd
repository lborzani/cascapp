class_name Cosmetics
extends RefCounted

## O catálogo visual da loja: o que cada item é e como se desenha.
##
## O preço não mora aqui. Ele é do servidor (coleção `shop_items`, editada no
## painel admin e lida por `Account.fetch_prices`), e item sem preço lá não
## aparece à venda. O visual
## de um jogador (`look`) é um dicionário `{encaixe: id}`, o mesmo que a conta
## guarda e que viaja aos outros aparelhos no aperto de mão (`Net.look_of`).

const BALL := "ball"
const BOARD := "board"
const FINISH := "finish"
const PIECES := "pieces"
const CUE := "cue"
## A peça do Metrópole (`MonopolyToken.SHAPES`).
const TOKEN := "token"
## O baralho do Uno (`UnoCardArt.deck`).
const DECK := "deck"
## O kart (`Kart`): cada item é um modelo de cor fixa em `assets/kart/skins/<id>`,
## com a pose do piloto e o ícone (`art/kart/build_karts.py`).
const KART := "kart"
## As peças do kart, as três numa chave só ([method KartTune.picks]). São grátis e não
## estão em `ITEMS` nem na loja: quem as troca é a garagem ([KartGarage]).
const KART_PARTS := "kart_parts"
## O perfil: a moldura da foto (`Coaster`), a capa do perfil (`ProfileCover`), um
## título abaixo do nome e a cor do nome (`ProfileStyle`).
const FRAME := "frame"
const BANNER := "banner"
const TITLE := "title"
const NAME_COLOR := "name_color"
## O avatar (`assets/avatar/avatar.glb`, `AvatarModel`): um item por encaixe de
## roupa e as cores livres. Ainda fora da loja (`ShopPanel.TABS`): sem ela,
## ninguém equipa item do avatar, e todo jogador de verdade sai no padrão. Antes
## de abrir a loja do avatar, os pagos precisam de linha em `shop_items`.
const HAIR := "hair"
const HAT := "hat"
const FACE := "face"
const TOP := "top"
const BOTTOM := "bottom"
const SHOES := "shoes"
const SKIN := "skin"
const HAIR_COLOR := "hair_color"
const TOP_COLOR := "top_color"
const BOTTOM_COLOR := "bottom_color"
## Os encaixes de roupa do avatar, e o que ele veste sem escolha (chapéu e óculos:
## nada). Com chapéu, o cabelo é a versão achatada dele (`<id>__hat` no glb).
const AVATAR_SLOTS := [HAIR, HAT, FACE, TOP, BOTTOM, SHOES]
const AVATAR_DEFAULTS := {HAIR: "hair_short", TOP: "top_tee", BOTTOM: "bottom_jeans", SHOES: "shoes_sneakers"}
## Quantos encaixes um visual pode ter: os doze da loja, as peças do kart, os seis
## de roupa do avatar e as quatro cores, com folga de um. O mesmo número do `LOOK_SLOTS` de
## `pocketbase/pb_hooks/loja.js`, que recusa o visual maior.
const LOOK_SLOTS := 24
## O tipo de cada encaixe, para dizer um item fora da loja ([method label_of]).
const KINDS := {
	BALL: "Bola", CUE: "Taco", BOARD: "Tabuleiro", PIECES: "Peças", FINISH: "Acabamento", TOKEN: "Peão",
	DECK: "Baralho", KART: "Kart", FRAME: "Moldura", BANNER: "Capa", TITLE: "Título", NAME_COLOR: "Cor do nome",
}

## O taco de sempre desenrolado, só para a amostra da loja.
const DEFAULT_CUE := "res://assets/pool/cues/cue_default.png"
## A textura da bola padrão (o mármore que a cor do assento pinta), para a amostra.
const MARBLE := "res://assets/bowling/ball_ball_marble.png"

const ITEMS := {
	"ball_galaxy": {"slot": BALL, "name": "Galáxia", "art": "res://assets/bowling/skins/ball_galaxy.png"},
	"ball_flames": {"slot": BALL, "name": "Chamas", "art": "res://assets/bowling/skins/ball_flames.png"},
	"ball_ocean": {"slot": BALL, "name": "Oceano", "art": "res://assets/bowling/skins/ball_ocean.png"},
	"ball_melon": {"slot": BALL, "name": "Melancia", "art": "res://assets/bowling/skins/ball_melon.png"},
	"ball_wood": {"slot": BALL, "name": "Madeira", "art": "res://assets/bowling/skins/ball_wood.png"},
	"ball_checker": {"slot": BALL, "name": "Xadrez", "art": "res://assets/bowling/skins/ball_checker.png"},
	# As especiais (`art/bowling/build_special_balls.py`): o material também muda.
	# `metallic` e `roughness` como no `StandardMaterial3D`; `glow` acende a própria
	# textura (o escuro quase não brilha).
	"ball_chrome": {
		"slot": BALL, "name": "Cromada", "art": "res://assets/bowling/skins/ball_chrome.png",
		"metallic": 0.25, "roughness": 0.08,
	},
	"ball_neon": {"slot": BALL, "name": "Neon", "art": "res://assets/bowling/skins/ball_neon.png", "glow": 2.2},
	"ball_crystal": {
		"slot": BALL, "name": "Cristal", "art": "res://assets/bowling/skins/ball_crystal.png",
		"glow": 0.45, "roughness": 0.02,
	},
	"ball_lava": {"slot": BALL, "name": "Lava", "art": "res://assets/bowling/skins/ball_lava.png", "glow": 1.6},
	# Os de evento (`event`): prêmio das missões de um evento, fora da venda e do
	# sorteio das máquinas ([method random_look]).
	"ball_ornament": {"slot": BALL, "name": "Enfeite de Natal", "art": "res://assets/bowling/skins/ball_ornament.png", "event": true},
	"ball_pioneer": {
		"slot": BALL, "name": "Pioneira", "art": "res://assets/bowling/skins/ball_pioneer.png", "glow": 1.3, "testers": true,
	},
	# Tabuleiros do xadrez e das damas (`BoardView`). `light`/`dark` são as casas,
	# `last`/`last_dark` o último lance em cada uma, `frame` a moldura. Com
	# `texture`, a casa é a textura (tons de cinza, de `tools/build_board_textures.gd`)
	# multiplicada pela cor; `turn` deita a textura nas casas escuras, para o veio
	# da madeira alternar.
	"board_wood": {
		"slot": BOARD, "name": "Madeira", "light": Color("eccb98"), "dark": Color("a8683a"),
		"frame": Color("4a2c17"), "last": Color("f7e27a"), "last_dark": Color("d9b23f"),
		"texture": "res://assets/boards/wood.png", "turn": true,
	},
	"board_marble": {
		"slot": BOARD, "name": "Mármore", "light": Color("f4f1ea"), "dark": Color("7d8a84"),
		"frame": Color("33393a"), "last": Color("e3f08e"), "last_dark": Color("b4c45a"),
		"texture": "res://assets/boards/marble.png",
	},
	"board_tournament": {
		"slot": BOARD, "name": "Torneio", "light": Color("eeeed2"), "dark": Color("769656"),
		"frame": Color("2c3a24"), "last": Color("f6f68a"), "last_dark": Color("bbcb44"),
	},
	"board_ocean": {
		"slot": BOARD, "name": "Oceano", "light": Color("dcf0f6"), "dark": Color("4f8db3"),
		"frame": Color("143a52"), "last": Color("fff09a"), "last_dark": Color("e2c35a"),
	},
	"board_neon": {
		"slot": BOARD, "name": "Neon", "light": Color("e23ec6"), "dark": Color("3fe6ff"),
		"frame": Color("120b24"), "last": Color("e8ff5a"), "last_dark": Color("e8ff5a"),
		"texture": "res://assets/boards/neon.png",
	},
	"board_candy": {
		"slot": BOARD, "name": "Doces", "light": Color("fff4e6"), "dark": Color("ff86b4"),
		"frame": Color("8a3a5c"), "last": Color("fff08a"), "last_dark": Color("ffc95a"),
		"texture": "res://assets/boards/candy.png",
	},
	"board_boardwalk": {
		"slot": BOARD, "name": "Calçadão", "light": Color("f1ece0"), "dark": Color("6a6d76"),
		"frame": Color("2b2d33"), "last": Color("ece57c"), "last_dark": Color("bfae45"),
		"texture": "res://assets/boards/boardwalk.png",
	},
	"board_leather": {
		"slot": BOARD, "name": "Couro", "light": Color("e6bb8a"), "dark": Color("9a5636"),
		"frame": Color("3a1d12"), "last": Color("f8de7c"), "last_dark": Color("d9a53c"),
		"texture": "res://assets/boards/leather.png",
	},
	"board_tile": {
		"slot": BOARD, "name": "Azulejo", "light": Color("f6f8fb"), "dark": Color("5579cf"),
		"frame": Color("1d2f63"), "last": Color("ffe98a"), "last_dark": Color("dcc04e"),
		"texture": "res://assets/boards/tile.png",
	},
	"board_cloth": {
		"slot": BOARD, "name": "Toalha de boteco", "light": Color("fff6ee"), "dark": Color("b02e33"),
		"frame": Color("4f1216"), "last": Color("ffe680"), "last_dark": Color("f2b544"),
		"texture": "res://assets/boards/cloth.png",
	},
	"board_slate": {
		"slot": BOARD, "name": "Ardósia", "light": Color("c3ccd6"), "dark": Color("657283"),
		"frame": Color("232a33"), "last": Color("e3e48e"), "last_dark": Color("b0b454"),
		"texture": "res://assets/boards/slate.png",
	},
	"board_snow": {
		"slot": BOARD, "name": "Neve e pinheiro", "light": Color("eef6fb"), "dark": Color("53a789"),
		"frame": Color("5c1220"), "last": Color("ffe98a"), "last_dark": Color("f0c83e"),
		"texture": "res://assets/boards/snow.png", "event": true,
	},
	# O dos testadores: pérola mentolada e violeta índigo sob um céu de nebulosa e
	# estrelas, moldura da noite e último lance em ouro, como o resto do conjunto.
	"board_pioneer": {
		"slot": BOARD, "name": "Pioneiro", "light": Color("d8faf0"), "dark": Color("5a43b0"),
		"frame": Color("070a1f"), "last": Color("ffd25a"), "last_dark": Color("ffc23a"),
		"texture": "res://assets/boards/pioneer.png", "testers": true,
	},
	# Acabamentos das peças do xadrez e das damas (`PieceRenderer`): o desenho de
	# sempre com outras tintas. Por lado (`white`, `black`), `body` é o corpo,
	# numa cor ou num degradê (lista de cores, de cima para baixo), e `line` o
	# contorno e os detalhes.
	# Molduras da foto: `style` é o desenho em `Coaster._draw_frame`.
	"frame_gold": {"slot": FRAME, "name": "Ouro", "style": "gold"},
	"frame_silver": {"slot": FRAME, "name": "Prata", "style": "silver"},
	"frame_neon": {"slot": FRAME, "name": "Neon", "style": "neon"},
	"frame_flames": {"slot": FRAME, "name": "Chamas", "style": "flames"},
	"frame_laurel": {"slot": FRAME, "name": "Louros", "style": "laurel"},
	"frame_rainbow": {"slot": FRAME, "name": "Arco-íris", "style": "rainbow"},
	"frame_lights": {"slot": FRAME, "name": "Pisca-pisca", "style": "lights", "event": true},
	# Os de testador (`testers`): o agradecimento a quem testou o app desde o
	# começo, mandados num kit de presente pelo admin. Não se compram nem saem por
	# missão, e a loja só os mostra a quem já tem.
	"frame_pioneer": {"slot": FRAME, "name": "Pioneiro", "style": "pioneer", "testers": true},
	# Capas do perfil: um degradê de cima para baixo (`colors`) e um desenho por
	# cima (`pattern`), em `ProfileCover.paint`.
	"banner_sunset": {"slot": BANNER, "name": "Pôr do sol", "colors": [Color("ff9a5a"), Color("ff5f8f"), Color("6b3fa0")], "pattern": "sun"},
	"banner_night": {"slot": BANNER, "name": "Noite estrelada", "colors": [Color("0b1030"), Color("2a2266")], "pattern": "stars"},
	"banner_felt": {"slot": BANNER, "name": "Feltro", "colors": [Color("1f7a4f"), Color("125236")], "pattern": "felt"},
	"banner_checker": {"slot": BANNER, "name": "Tabuleiro", "colors": [Color("3b3478"), Color("272250")], "pattern": "checker"},
	"banner_waves": {"slot": BANNER, "name": "Ondas", "colors": [Color("2f9bd6"), Color("124a7a")], "pattern": "waves"},
	"banner_aurora": {"slot": BANNER, "name": "Aurora", "colors": [Color("0a1d33"), Color("120f38")], "pattern": "aurora"},
	"banner_village": {
		"slot": BANNER, "name": "Vila nevada", "colors": [Color("0c1440"), Color("2b3f8f"), Color("7f9be0")],
		"pattern": "village", "light_ground": true, "event": true,
	},
	"banner_pioneer": {
		"slot": BANNER, "name": "Céu dos Pioneiros", "colors": [Color("070a1f"), Color("1b1046"), Color("2a0d3b")],
		"pattern": "pioneer", "testers": true,
	},
	# Títulos: o nome é o texto que aparece. Nunca texto livre.
	"title_pool": {"slot": TITLE, "name": "Rei da Sinuca"},
	"title_chess": {"slot": TITLE, "name": "Mestre do Xadrez"},
	"title_strike": {"slot": TITLE, "name": "Strike!"},
	"title_board": {"slot": TITLE, "name": "Rainha do Tabuleiro"},
	"title_uno": {"slot": TITLE, "name": "Mão de Uno"},
	"title_boteco": {"slot": TITLE, "name": "Lenda do Boteco"},
	"title_lucky": {"slot": TITLE, "name": "Sortudo"},
	"title_unbeaten": {"slot": TITLE, "name": "Imbatível"},
	# Exclusivos: não se compram, saem por missão (`pocketbase/pb_migrations/1764100000_missoes.js`).
	"title_veteran": {"slot": TITLE, "name": "Veterano"},
	"title_champion": {"slot": TITLE, "name": "Campeão"},
	"title_explorer": {"slot": TITLE, "name": "Explorador"},
	"title_christmas": {"slot": TITLE, "name": "Espírito natalino", "event": true},
	# `shine` passa um brilho dourado pelas letras (`ProfileStyle.dress_title`).
	"title_pioneer": {"slot": TITLE, "name": "Testador Fundador", "shine": true, "testers": true},
	# Cores do nome; `rainbow` pinta cada letra de uma cor.
	"name_gold": {"slot": NAME_COLOR, "name": "Ouro", "color": Color("ffd25a")},
	"name_ruby": {"slot": NAME_COLOR, "name": "Rubi", "color": Color("ff5a7a")},
	"name_emerald": {"slot": NAME_COLOR, "name": "Esmeralda", "color": Color("3ee08f")},
	"name_neon": {"slot": NAME_COLOR, "name": "Neon", "color": Color("39e6ff")},
	"name_rainbow": {"slot": NAME_COLOR, "name": "Arco-íris", "rainbow": true},
	# `frost`: branco descendo para azul gelo (`ui/frost_text.gdshader`).
	"name_frost": {"slot": NAME_COLOR, "name": "Geada", "frost": true, "event": true},
	# `pioneer`: menta, violeta e ouro correndo pelas letras (`ui/pioneer_text.gdshader`).
	"name_pioneer": {"slot": NAME_COLOR, "name": "Pioneiro", "pioneer": true, "testers": true},
	# Tacos da sinuca (`tools/build_cue_skins.gd`, desenhados por `ui/cue_skin.gdshader`).
	# `glow` é o quanto a cor brilha sozinha.
	"cue_ebony": {"slot": CUE, "name": "Ébano e marfim", "art": "res://assets/pool/cues/cue_ebony.png"},
	"cue_carbon": {"slot": CUE, "name": "Carbono", "art": "res://assets/pool/cues/cue_carbon.png"},
	"cue_flames": {"slot": CUE, "name": "Chamas", "art": "res://assets/pool/cues/cue_flames.png"},
	"cue_neon": {"slot": CUE, "name": "Neon", "art": "res://assets/pool/cues/cue_neon.png", "glow": 1.6},
	"cue_gold": {"slot": CUE, "name": "Ouro", "art": "res://assets/pool/cues/cue_gold.png"},
	"cue_candy": {"slot": CUE, "name": "Bengala doce", "art": "res://assets/pool/cues/cue_candy.png", "event": true},
	"cue_pioneer": {"slot": CUE, "name": "Pioneiro", "art": "res://assets/pool/cues/cue_pioneer.png", "testers": true},
	# Peças do Metrópole: `shape` é a forma em `MonopolyToken.SHAPES`. A cor é a do
	# assento, menos na Pioneira, que tem as cores dos testadores.
	"token_crown": {"slot": TOKEN, "name": "Coroa", "shape": "crown"},
	"token_rocket": {"slot": TOKEN, "name": "Foguete", "shape": "rocket"},
	"token_cat": {"slot": TOKEN, "name": "Gato", "shape": "cat"},
	"token_dino": {"slot": TOKEN, "name": "Dinossauro", "shape": "dino"},
	"token_guitar": {"slot": TOKEN, "name": "Violão", "shape": "guitar"},
	"token_die": {"slot": TOKEN, "name": "Dado", "shape": "die"},
	"token_tree": {"slot": TOKEN, "name": "Pinheirinho", "shape": "tree", "event": true},
	"token_pioneer": {"slot": TOKEN, "name": "Estrela Pioneira", "shape": "star", "testers": true},
	# Baralhos do Uno: a moldura (`paper`), o verso (`back`, `spot`,
	# `back_pattern`) e um desenho discreto na face (`face`). As cores de jogo
	# não mudam (`UnoCardArt`).
	"deck_retro": {"slot": DECK, "name": "Retrô", "paper": Color("fff4dc"), "back": Color("b3122e"), "spot": Color("ffd23f")},
	"deck_gold": {"slot": DECK, "name": "Ouro", "paper": Color("ffd25a"), "back": Color("15122b"), "spot": Color("ffd25a"), "back_pattern": "rays"},
	"deck_neon": {"slot": DECK, "name": "Neon", "paper": Color("3fe6ff"), "back": Color("1b0f35"), "spot": Color("ff4fd8"), "back_pattern": "stripes", "face": "dots"},
	"deck_night": {"slot": DECK, "name": "Noite", "paper": Color("c9d4ff"), "back": Color("0e1433"), "spot": Color("c9d4ff"), "back_pattern": "stars", "face": "stars"},
	"deck_candy": {"slot": DECK, "name": "Doces", "paper": Color("ffe1ef"), "back": Color("ff86b4"), "spot": Color("fff4e6"), "back_pattern": "stripes", "face": "stripes"},
	"deck_christmas": {
		"slot": DECK, "name": "Noite de Natal", "paper": Color("fff7ee"), "back": Color("0f5b41"), "spot": Color("2fae7c"),
		"back_pattern": "snow", "face": "snow", "accent": Color("f2fff9"), "emblem": "tree", "event": true,
	},
	# O dos testadores: moldura de pérola mentolada, verso do céu dos pioneiros com
	# a constelação e a mancha violeta, estrelas na face.
	"deck_pioneer": {
		"slot": DECK, "name": "Pioneiro", "paper": Color("d8faf0"), "back": Color("070a1f"), "spot": Color("a66bff"),
		"back_pattern": "constellation", "face": "stars", "accent": Color("ffd25a"), "testers": true,
	},
	"kart_rolima": {"slot": KART, "name": "Rolimã"},
	"kart_formula": {"slot": KART, "name": "Fórmula"},
	"kart_calhambeque": {"slot": KART, "name": "Calhambeque"},
	"kart_batebate": {"slot": KART, "name": "Bate-bate"},
	"kart_banheira": {"slot": KART, "name": "Banheira"},
	"kart_tubarao": {"slot": KART, "name": "Tubarão"},
	"kart_pioneer": {"slot": KART, "name": "Pioneiro", "testers": true},
	# Conjuntos de peças do xadrez (`tools/build_piece_sets.gd`): o mesmo nome de
	# arquivo das peças de sempre, noutra pasta. As damas não mudam de formato.
	"pieces_staunton": {"slot": PIECES, "name": "Clássico", "dir": "res://assets/pieces/sets/staunton"},
	"pieces_minimal": {"slot": PIECES, "name": "Minimalista", "dir": "res://assets/pieces/sets/minimal"},
	"pieces_medieval": {"slot": PIECES, "name": "Medieval", "dir": "res://assets/pieces/sets/medieval"},
	"pieces_animals": {"slot": PIECES, "name": "Bichos", "dir": "res://assets/pieces/sets/animals"},
	"pieces_bar": {"slot": PIECES, "name": "Boteco", "dir": "res://assets/pieces/sets/bar"},
	"pieces_christmas": {"slot": PIECES, "name": "Natal", "dir": "res://assets/pieces/sets/christmas", "event": true},
	"finish_wood": {
		"slot": FINISH, "name": "Madeira",
		"white": {"body": ["#f5dcae", "#e3c28c", "#f2d6a2", "#d9b47a", "#efd09a", "#e0bd84"], "line": "#5a3a1e"},
		"black": {"body": ["#7a4a2a", "#5e3519", "#82512f", "#55301a", "#744526", "#5c3419"], "line": "#f0d3a2"},
	},
	"finish_marble": {
		"slot": FINISH, "name": "Mármore",
		"white": {"body": ["#ffffff", "#ebe7df", "#fbfaf6", "#d9d4ca", "#f4f1ea"], "line": "#57534d"},
		"black": {"body": ["#3a4140", "#1f2423", "#465050", "#191d1c", "#333a39"], "line": "#d5dbd8"},
	},
	"finish_metal": {
		"slot": FINISH, "name": "Ouro e prata",
		"white": {"body": ["#ffffff", "#c3cad3", "#eef2f6", "#9ea8b4", "#e6ebf0"], "line": "#3e4652"},
		"black": {"body": ["#ffe89a", "#c8952a", "#fbe7a4", "#9c6c14", "#e9c25a"], "line": "#3d2604"},
	},
	"finish_neon": {
		"slot": FINISH, "name": "Neon",
		"white": {"body": "#e9fdff", "line": "#00c8ff"},
		"black": {"body": "#1b0f35", "line": "#ff4fd8"},
	},
	# O dos testadores: brancas de pérola mentolada com traço de ouro velho,
	# pretas de céu índigo e violeta com traço dourado.
	"finish_pioneer": {
		"slot": FINISH, "name": "Pioneiro", "testers": true,
		"white": {"body": ["#f2fffb", "#bdf3e4", "#e6fff8", "#a3e6d5", "#d8faf0"], "line": "#6b4c0e"},
		"black": {"body": ["#4a3699", "#1b1046", "#5a43b0", "#140c38", "#33266e"], "line": "#ffd25a"},
	},
	"finish_gems": {
		"slot": FINISH, "name": "Rubi e safira",
		"white": {"body": ["#ff9db0", "#e2324f", "#ffc2cd", "#c21a38", "#ff7a92"], "line": "#4d0613"},
		"black": {"body": ["#5f82ff", "#1d36a8", "#8aa4ff", "#14237a", "#4466e6"], "line": "#e3e9ff"},
	},
	# O avatar (`art/avatar/build_avatar.py`, o mesmo id e o mesmo nome do `ITEMS`
	# de lá). O id é o nome da malha no `avatar.glb`; o ícone, `icons/<id>.png`.
	"hair_short": {"slot": HAIR, "name": "Curto"},
	"hair_buzz": {"slot": HAIR, "name": "Raspado"},
	"hair_long": {"slot": HAIR, "name": "Comprido"},
	"hair_bun": {"slot": HAIR, "name": "Coque"},
	"hair_curly": {"slot": HAIR, "name": "Cacheado"},
	"hair_spiky": {"slot": HAIR, "name": "Espetado"},
	"hat_cap": {"slot": HAT, "name": "Boné"},
	"hat_beanie": {"slot": HAT, "name": "Gorro"},
	"hat_bucket": {"slot": HAT, "name": "Chapéu de pescador"},
	"hat_crown": {"slot": HAT, "name": "Coroa"},
	"hat_santa": {"slot": HAT, "name": "Gorro de Papai Noel", "event": true},
	"face_glasses": {"slot": FACE, "name": "Óculos de grau"},
	"face_shades": {"slot": FACE, "name": "Óculos escuros"},
	"face_visor": {"slot": FACE, "name": "Óculos esportivo"},
	"top_tee": {"slot": TOP, "name": "Camiseta"},
	"top_tank": {"slot": TOP, "name": "Regata"},
	"top_hoodie": {"slot": TOP, "name": "Moletom"},
	"top_bowling": {"slot": TOP, "name": "Camisa de boliche"},
	"top_pioneer": {"slot": TOP, "name": "Jaqueta Pioneira", "testers": true},
	"bottom_jeans": {"slot": BOTTOM, "name": "Calça"},
	"bottom_shorts": {"slot": BOTTOM, "name": "Bermuda"},
	"bottom_joggers": {"slot": BOTTOM, "name": "Calça de moletom"},
	"shoes_sneakers": {"slot": SHOES, "name": "Tênis"},
	"shoes_boots": {"slot": SHOES, "name": "Bota"},
	"shoes_bowling": {"slot": SHOES, "name": "Sapato de boliche"},
}

## As cores do avatar, sempre grátis. O id é `<encaixe>_<índice>` ("skin_2"); sem
## escolha vale a primeira, e a parte de cima sem escolha fica na cor do assento.
const COLORS := {
	SKIN: ["f1c09a", "f6d5bd", "d9a07a", "b67852", "8d5a3b", "5e3a24"],
	HAIR_COLOR: ["4a2c1a", "2a1a12", "7a4a24", "c88a3c", "e8c66a", "b23a2a", "1a1a1a", "9aa0aa"],
	TOP_COLOR: ["4f8bff", "e8443a", "2fb67a", "f2b230", "9b59d0", "f07ab0", "2b2d42", "f4f2ee"],
	BOTTOM_COLOR: ["2b2d42", "3b4a6b", "5a4632", "f1ece2", "1a1a1a", "6b6f78"],
}

## O tabuleiro sem skin: o violeta do tema.
const DEFAULT_BOARD := {
	"light": AppTheme.BOARD_LIGHT, "dark": AppTheme.BOARD_DARK, "frame": AppTheme.BOARD_FRAME,
	"last": AppTheme.LAST_MOVE, "last_dark": AppTheme.LAST_MOVE_DARK,
}


## Os itens de um encaixe, na ordem do catálogo.
static func of_slot(slot: String) -> Array[String]:
	var found: Array[String] = []
	for id: String in ITEMS:
		if ITEMS[id]["slot"] == slot:
			found.append(id)
	return found


static func name_of(id: String) -> String:
	return str(ITEMS.get(id, {}).get("name", id))


## Um item em palavras, com o tipo na frente: "Moldura Pioneiro". Os do avatar já
## dizem o que são.
static func label_of(id: String) -> String:
	var kind := str(KINDS.get(ITEMS.get(id, {}).get("slot", ""), ""))
	return name_of(id) if kind.is_empty() else "%s %s" % [kind, name_of(id)]


## A textura da bola de um visual, ou `null` para a bola padrão (o mármore na cor
## do assento). Item que este app não conhece (versão mais nova do outro lado)
## também cai no padrão.
static func ball_texture(look: Dictionary) -> Texture2D:
	var id := str(look.get(BALL, ""))
	if not ITEMS.has(id):
		return null
	return load(ITEMS[id]["art"]) as Texture2D


## A cor de um encaixe de cor (`COLORS`) num visual; `fallback` sem escolha (ou
## com um id que este app não conhece).
static func color_of(look: Dictionary, slot: String, fallback: Variant = null) -> Color:
	var colors: Array = COLORS[slot]
	var id := str(look.get(slot, ""))
	var index := id.trim_prefix(slot + "_")
	if id.is_empty() or not index.is_valid_int() or int(index) < 0 or int(index) >= colors.size():
		return fallback if fallback is Color else Color(colors[0])
	return Color(colors[int(index)])


## O item que o avatar veste num encaixe de `AVATAR_SLOTS`: o escolhido, ou o
## padrão (vazio em chapéu e óculos). Item que este app não conhece (versão mais
## nova do outro lado) também cai no padrão.
static func avatar_item(look: Dictionary, slot: String) -> String:
	var id := str(look.get(slot, ""))
	if ITEMS.has(id) and ITEMS[id]["slot"] == slot:
		return id
	return str(AVATAR_DEFAULTS.get(slot, ""))


## Um avatar sorteado, para quem não tem visual: as máquinas e os outros
## jogadores do mesmo aparelho. Sempre o mesmo para a mesma `seed`, então todos
## os aparelhos da mesa veem a mesma máquina. Sem bola nem cor da parte de cima:
## a bola é a do assento, e a roupa de cima fica na cor dele. Item dos testadores
## ou de evento nunca sai no sorteio, que assim também não muda quando um evento
## traz item novo: a mesa pode ter versões diferentes do app.
static func random_look(seed: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed * 7919 + 13
	var look := {}
	for slot: String in AVATAR_SLOTS:
		if slot == HAT and rng.randf() >= 0.35:
			continue
		if slot == FACE and rng.randf() >= 0.3:
			continue
		var choices := of_slot(slot).filter(func(id: String) -> bool: return not ITEMS[id].get("testers", false) and not ITEMS[id].get("event", false))
		look[slot] = choices[rng.randi_range(0, choices.size() - 1)]
	for slot: String in [SKIN, HAIR_COLOR, BOTTOM_COLOR]:
		look[slot] = "%s_%d" % [slot, rng.randi_range(0, COLORS[slot].size() - 1)]
	return look


## A skin de tabuleiro de um visual (as chaves de `DEFAULT_BOARD`, mais `texture`
## já carregada e `turn`), ou o padrão. Item desconhecido também cai no padrão.
static func board_skin(look: Dictionary) -> Dictionary:
	var id := str(look.get(BOARD, ""))
	if not ITEMS.has(id) or ITEMS[id]["slot"] != BOARD:
		return DEFAULT_BOARD
	var skin: Dictionary = ITEMS[id].duplicate()
	if skin.has("texture"):
		skin["texture"] = load(skin["texture"])
	return skin


## O acabamento de peças de um visual, ou vazio para o desenho de sempre.
static func finish_of(look: Dictionary) -> String:
	var id := str(look.get(FINISH, ""))
	return id if ITEMS.has(id) and ITEMS[id]["slot"] == FINISH else ""


## O taco de um visual: `{"art": textura, "glow": brilho}`, ou vazio para o de
## sempre (item que este app não conhece também).
static func cue_skin(look: Dictionary) -> Dictionary:
	var id := str(look.get(CUE, ""))
	if not ITEMS.has(id) or ITEMS[id]["slot"] != CUE:
		return {}
	return {"art": load(ITEMS[id]["art"]), "glow": float(ITEMS[id].get("glow", 0.0))}


## O item de um encaixe do visual, se este app o conhece; vazio senão.
static func item_of(look: Dictionary, slot: String) -> Dictionary:
	var id := str(look.get(slot, ""))
	return ITEMS[id] if ITEMS.has(id) and ITEMS[id]["slot"] == slot else {}


## O baralho do Uno de um visual (as chaves de `UnoCardArt`), ou vazio para o de sempre.
static func deck_of(look: Dictionary) -> Dictionary:
	return item_of(look, DECK)


## A forma da peça do Metrópole (`MonopolyToken.SHAPES`), ou vazio para a do assento.
static func token_of(look: Dictionary) -> String:
	return str(item_of(look, TOKEN).get("shape", ""))


## O kart de um visual, ou vazio para o padrão, que pega a cor do assento.
static func kart_of(look: Dictionary) -> String:
	return str(look[KART]) if not item_of(look, KART).is_empty() else ""


## O estilo da moldura da foto (`Coaster.frame`), ou vazio.
static func frame_of(look: Dictionary) -> String:
	return str(item_of(look, FRAME).get("style", ""))


## O texto do título, ou vazio.
static func title_of(look: Dictionary) -> String:
	return str(item_of(look, TITLE).get("name", ""))


## A pasta do conjunto de peças de um visual, ou vazio para as de sempre.
static func pieces_dir(look: Dictionary) -> String:
	var id := str(look.get(PIECES, ""))
	return str(ITEMS[id]["dir"]) if ITEMS.has(id) and ITEMS[id]["slot"] == PIECES else ""


## As tintas de um acabamento para um lado (`Board.Side`): `{"body", "line"}`,
## ou vazio quando o acabamento não existe.
static func finish_paint(finish: String, side: int) -> Dictionary:
	if not ITEMS.has(finish) or ITEMS[finish]["slot"] != FINISH:
		return {}
	return ITEMS[finish]["white" if side == Board.Side.WHITE else "black"]


## O material especial da bola de uma textura da loja (`metallic`, `roughness`,
## `glow`, `alpha`), ou vazio. Pela textura porque é ela que a pista e a mira já
## recebem (`BowlingLane.tint_ball`).
static func ball_params(skin: Texture2D) -> Dictionary:
	if skin == null:
		return {}
	for id: String in ITEMS:
		var item: Dictionary = ITEMS[id]
		if item["slot"] == BALL and item["art"] == skin.resource_path:
			var params := {}
			for key in ["metallic", "roughness", "glow"]:
				if item.has(key):
					params[key] = item[key]
			return params
	return {}


## Um visual vindo da rede, só com encaixes e ids em texto curto. O que não
## passa vira vazio: visual é enfeite, e nunca vale quebrar a partida por ele.
static func clean(raw: Variant) -> Dictionary:
	if not raw is Dictionary or (raw as Dictionary).size() > LOOK_SLOTS:
		return {}
	var out := {}
	for slot: Variant in raw:
		var item: Variant = raw[slot]
		if slot is String and item is String and (slot as String).length() <= 20 and (item as String).length() <= 40:
			out[slot] = item
	return out
