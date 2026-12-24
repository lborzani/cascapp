class_name PoolRules
extends Ruleset

## Sinuca de mesa de bar, em dois formatos, com a física dentro das regras.
##
## É o jogo mais diferente do catálogo, e a diferença tem um nome: aqui o lance
## não **é** o resultado, ele é a **causa** dele. No xadrez "e2-e4" já descreve a
## posição seguinte; aqui uma tacada é uma bola, uma direção e uma força, e o que
## acontece com as outras depois disso sai de uma simulação.
##
## ## Os dois formatos, e eles discordam no que é uma tacadeira
##
## - **Mata-mata**, o jogo de bar de São Paulo: cinco bolas de cada cor e
##   **nenhuma branca**. Quem joga escolhe uma das **próprias** bolas e taca com
##   ela; ganha quem primeiro deixar o adversário sem bola na mesa. Encaçapar uma
##   sua é um tiro no pé literal — ela sai do jogo e aproxima o outro da vitória;
## - **Bola 8**, a do 8 Ball Pool: a branca e quinze numeradas, lisas (1 a 7) e
##   listradas (9 a 15). Taca-se sempre com a branca; cada um encaçapa o seu
##   grupo e depois a 8, na caçapa cantada.
##
## A diferença atravessa o arquivo inteiro, e é por isso que ela tem um nome:
## [method has_cue_ball]. Com tacadeira, a bola que taca é sempre a mesma, nunca
## sai do jogo e volta para a marca quando cai; sem ela, a bola que taca é uma
## escolha do jogador, é do grupo dele, e cair é perdê-la.
##
## ## Por que a simulação mora em `core/`
##
## Porque ela é a regra. Se ela morasse na tela, o aparelho do adversário
## receberia "taquei para lá com essa força" e teria de acreditar no resultado que
## viesse junto — e um resultado que viaja é um resultado que pode ser inventado.
## Com a física aqui, os dois aparelhos rodam a **mesma** tacada e chegam à mesma
## mesa, e repetir o histórico reconstrói a partida como em todos os outros jogos.
##
## ## O que torna isso possível: a tacada é um par de inteiros
##
## Um lance carrega a bola e a velocidade inicial dela em **milésimos de unidade
## por segundo**, dois inteiros. Não carrega ângulo.
##
## A diferença não é de gosto. Ângulo obrigaria os dois lados a chamar `cos` e
## `sin`, e essas duas — ao contrário de `+`, `-`, `*`, `/` e `sqrt`, que a
## IEEE-754 obriga a arredondar corretamente — **não** têm resultado garantido
## bit a bit entre plataformas: a libm de um ARM pode devolver um último bit
## diferente da de um x86. Um bit de diferença na direção vira um centímetro
## depois da terceira tabela, e um centímetro é a bola entrando ou não entrando.
##
## Então quem mira converte ângulo em vetor **uma vez**, no aparelho de quem está
## jogando, e o que viaja é o vetor já quantizado. Daí para frente a simulação usa
## só as cinco operações exatas, e as duas mesas são a mesma mesa.
##
## ## O efeito, e por que ele é uma aproximação
##
## Quem taca escolhe **onde** o taco bate na bola, como no 8 Ball Pool: um ponto
## dentro do círculo dela, `(lado, altura)`. Rotação de verdade pediria atrito
## lateral e uma integração bem mais sensível a erro, e a primeira coisa a
## quebrar seria a igualdade entre os dois aparelhos. Então o efeito é um modelo
## de três regras, todas com as mesmas cinco operações exatas:
##
## - **altura** (follow para cima, draw para baixo): guardada até a primeira
##   batida da bola tacada; ali vira uma velocidade extra na direção em que ela
##   vinha (para frente ou para trás), entregue aos poucos — e é esse "aos poucos"
##   que faz a tacadeira curvar depois de um corte, como na mesa;
## - **lado** (inglês): em cada tabela, empurra a saída para o lado do efeito,
##   visto por quem tacou, e perde força a cada tabela;
## - os dois gastam com o pano, passo a passo.
##
## Tacada sem efeito não passa por nenhuma dessas contas: a mesa dela é,
## bit a bit, a de antes do efeito existir (`tests/pool_probe.gd` guarda isso).
##
## ## E não há acaso nenhum
##
## É o único jogo do app sem sorteio: o tabuleiro inicial é fixo, a física é
## determinística, e a única entrada é a tacada. Não há semente para combinar nem
## carta para sortear — o `welcome` leva o formato e mais nada.

# --- a mesa -------------------------------------------------------------------

## Pano em unidades de mundo, com a origem no canto de cima à esquerda. Duas por
## uma é a proporção da mesa de bar, e é o que sobra da tela deitada depois da
## coluna de jogadores.
const TABLE_WIDTH := 2.0
const TABLE_HEIGHT := 1.0
## Maior que a bola de mesa de verdade (0,027), de propósito: com a mesa na altura
## toda da tela deitada, este raio dá uns 36 px de bola num celular de 1560x720, e
## é o tamanho em que o número se lê. O mesmo valor mora em `art/pool/build_pool.py`.
const BALL_RADIUS := 0.031
## Raio de captura da caçapa, medido do centro dela ao centro da bola. Pouco mais
## que duas bolas, como na mesa de verdade: menos que isso e a bola bate na quina
## em vez de cair, e a partida vira uma discussão sobre o que era gol.
const POCKET_RADIUS := 0.064

## As seis bocas: quatro cantos e duas no meio dos lados compridos.
const POCKETS := [
	Vector2(0.0, 0.0),
	Vector2(TABLE_WIDTH * 0.5, -0.012),
	Vector2(TABLE_WIDTH, 0.0),
	Vector2(0.0, TABLE_HEIGHT),
	Vector2(TABLE_WIDTH * 0.5, TABLE_HEIGHT + 0.012),
	Vector2(TABLE_WIDTH, TABLE_HEIGHT),
]

## As quinas da boca, na geometria da mesa desenhada (`jaw_start` em
## `art/pool/build_pool.py`): a borracha começa onde a bola encostada nela fica a
## [constant POCKET_RADIUS] + raio do ponto da caçapa. Distância do ponto da
## caçapa até a quina, ao longo da tabela.
static var JAW_CORNER_GAP := sqrt(
	(POCKET_RADIUS + BALL_RADIUS) * (POCKET_RADIUS + BALL_RADIUS) - BALL_RADIUS * BALL_RADIUS
)
static var JAW_SIDE_GAP := sqrt(
	(POCKET_RADIUS + BALL_RADIUS) * (POCKET_RADIUS + BALL_RADIUS)
	- (BALL_RADIUS + 0.012) * (BALL_RADIUS + 0.012)
)
## Largura da borracha, do pano até a madeira, e o chanfro da face dela na boca
## (quanto ela anda ao longo da tabela por unidade de profundidade): 45° nos
## cantos, quase reta nos meios. As duas são `CUSHION_W` e as `slope` de
## `cushions()` no script do Blender.
const CUSHION_DEPTH := 0.04
const JAW_CORNER_SLOPE := 1.0
const JAW_SIDE_SLOPE := 0.35

# --- a física -----------------------------------------------------------------

## Passo fixo da simulação. Pequeno o bastante para uma bola rápida não atravessar
## outra entre dois passos: no teto de velocidade ela anda 0,033 por passo, menos
## que o diâmetro (0,062), então duas bolas não se cruzam sem se encostar num
## passo. Só um raspão finíssimo pode escapar, e isso a mesa de verdade também
## não distingue.
const STEP := 1.0 / 240.0
## Quanto da velocidade sobra a cada passo. Atrito de pano, e o número saiu de
## quanto tempo uma tacada forte leva para parar: com isto, uns quatro segundos.
const ROLL_KEEP := 0.994
## Abaixo disto a bola parou. Sem um piso, o atrito multiplicativo nunca chega a
## zero e a mesa fica "andando" para sempre em velocidades invisíveis.
const STOP_SPEED := 0.02
## Quanto sobra numa batida. A tabela come mais que a bola — é pano e borracha
## contra marfim.
const CUSHION_KEEP := 0.86
const BALL_KEEP := 0.96
## Até que distância entre centros (ao quadrado) duas bolas ainda podem ter se
## encostado dentro de um passo: o diâmetro mais o que as duas andam juntas num
## passo, com folga de 50% para o follow que soma velocidade depois da batida.
const SWEEP_REACH := (BALL_RADIUS * 2.0 + MAX_SPEED * 3.0 * STEP) * (BALL_RADIUS * 2.0 + MAX_SPEED * 3.0 * STEP)
## Teto de passos por tacada. Não é otimização: é a garantia de que `apply_move`
## termina. Uma bola presa numa quina por um erro de arredondamento não pode
## travar a partida dos dois lados para sempre.
const MAX_STEPS := 3600

## Velocidade máxima da tacada, em unidades por segundo. Era 6; subiu para 8 a
## pedido do Borzani (força cheia fraca demais). Acima de uns 13 o passo de
## [constant STEP] passa do diâmetro e as bolas começam a se atravessar.
const MAX_SPEED := 8.0
## O que a força mínima ainda faz. Abaixo disto a bola não chega na outra ponta, e
## uma tacada que não chega a lugar nenhum é um turno perdido sem decisão.
const MIN_SPEED := 0.6

## A velocidade viaja em milésimos de unidade por segundo. Ver o cabeçalho.
const SPEED_SCALE := 1000.0

# --- o efeito -----------------------------------------------------------------
#
# Os botões de ajuste fino do efeito. Mexer em qualquer um muda a física de toda
# tacada **com** efeito; as sem efeito não passam por eles.

## O ponto de batida viaja em milésimos do raio, dentro do círculo de raio 1000.
const SPIN_SCALE := 1000.0
## Quanto da velocidade de chegada o efeito de altura devolve depois da primeira
## batida: com o draw cheio numa batida reta, a tacadeira volta com isto da
## velocidade com que chegou.
const FOLLOW_GAIN := 0.55
## Fração do que falta entregar do follow/draw que entra a cada passo. Pequeno é
## curva longa depois do corte; grande é a bola mudando de direção de uma vez.
const SPIN_GRIP := 0.04
## Empurrão lateral do inglês numa tabela, como fração da velocidade com que a
## bola chegou nela.
const SIDE_GAIN := 0.35
## Quanto do inglês sobra depois de cada tabela.
const CUSHION_SPIN_KEEP := 0.6
## Quanto do efeito sobra a cada passo, só de rolar no pano: em um segundo
## sobram uns 70%.
const SPIN_KEEP := 0.9985
## A rolagem natural. A bola tacada no meio sai deslizando, e o pano a põe para
## rolar: chegando de longe numa batida cheia, ela segue com 2/7 da velocidade
## (a conta do momento angular de uma esfera rolando). No modelo do efeito isso é
## uma altura de `2/7 / FOLLOW_GAIN`, e é para ela que a altura da bola tacada
## tende enquanto ela anda — o draw "morre" com a distância, e o follow acima do
## natural também cai para ele.
const NATURAL_ROLL := 2.0 / 7.0 / FOLLOW_GAIN
## Quanto da diferença para a rolagem natural sobra a cada passo: perto de 0,4 s
## para a bola pegar a rolagem. De perto a batida ainda é seca (stun).
const ROLL_SETTLE := 0.99

## De quantos em quantos passos a simulação guarda um retrato da mesa, ou 0 para
## não guardar nenhum.
##
## A tela precisa ver a tacada acontecendo, e a alternativa seria ela ter a
## própria cópia da física — duas implementações do mesmo laço, que é o jeito
## clássico de a partida animada divergir da partida jogada. Aqui a animação é
## **a mesma simulação**, amostrada: quem desenha só reproduz retratos.
##
## Zero nos testes e no bot, porque ali ninguém olha e a fita custa memória.
##
## A cena de partida usa [constant TRACE_EVERY], e o número não é livre: a fita é
## reproduzida no mesmo ritmo em que foi gravada, então ele decide a **duração**
## da tacada na tela. Quatro passos dão 60 retratos por segundo, que é tempo real.
const TRACE_EVERY := 4

# --- espécies de lance --------------------------------------------------------

## `path = [KIND, bola, a, b, lado, altura, caçapa]`, com sete casas (ou seis, no
## lance de antes da Bola 8, e quatro no de antes do efeito — ver
## [constant LEGACY_PATH_SIZE]).
##
## Em `SHOOT`, `a` e `b` são a velocidade inicial em milésimos; em `PLACE`, a
## posição, na mesma escala. O campo da bola é o que o mata-mata trouxe: lá a
## tacadeira **é uma escolha**, e um lance que não a carregasse seria um lance que
## o outro aparelho não sabe reproduzir.
const SHOOT := 0
## A branca na mão: na quebra da Bola 8 e depois de uma falta. Só existe com
## tacadeira: sem ela não há o que pôr de volta.
const PLACE := 1

const KIND_AT := 0
const BALL_AT := 1
## Em `SHOOT`, as duas casas seguintes são o ponto de batida: lado (positivo à
## direita de quem taca) e altura (positivo em cima), em milésimos do raio. Em
## `PLACE` vão zeradas.
const SIDE_AT := 4
const HEIGHT_AT := 5
## A caçapa cantada para a 8, índice em [constant POCKETS], ou -1. Só vale
## quando quem taca está na 8 (ver [method needs_call]).
const POCKET_AT := 6
const PATH_SIZE := 7
## O lance de antes da Bola 8, sem a caçapa. Vale como lance que não canta nada.
const SPIN_PATH_SIZE := 6
## O lance de antes do efeito, sem as duas casas. Continua valendo como tacada
## sem efeito: é o que está no histórico das partidas que já existiam.
const LEGACY_PATH_SIZE := 4

# --- formatos -----------------------------------------------------------------

## O valor `1` foi a brasileira de sete bolas até a sinuca v2; quem a tinha
## escolhida passa a ver a Bola 8 no lugar dela.
enum Format { KNOCKOUT, EIGHT_BALL }

## Bolas de cada cor no mata-mata.
const KNOCKOUT_PER_GROUP := 5

## Onde elas começam: encostadas nas tabelas, cada cor de um lado, e duas de cada
## flanqueando as caçapas do meio.
##
## Não é um triângulo, e é o que mais distingue este jogo de uma mesa de pool: sem
## tacadeira não existe saída — não há uma bola de fora para abrir o agrupamento,
## e um triângulo fechado seria dez bolas que ninguém consegue separar. Coladas
## nas tabelas, toda bola tem linha para alguma caçapa desde a primeira tacada.
##
## As cinco primeiras são do grupo 0 e as cinco últimas do grupo 1, e a ordem é a
## do desenho da mesa: três na lateral e duas nos meios.
const KNOCKOUT_SPOTS := [
	Vector2(0.07, 0.25), Vector2(0.07, 0.50), Vector2(0.07, 0.75),
	Vector2(0.89, 0.07), Vector2(0.89, 0.93),
	Vector2(1.93, 0.25), Vector2(1.93, 0.50), Vector2(1.93, 0.75),
	Vector2(1.11, 0.07), Vector2(1.11, 0.93),
]

## Os dois grupos da Bola 8: lisas (1 a 7) e listradas (9 a 15). A 8 não é de
## ninguém, e a branca é o índice 0.
const SOLIDS := 0
const STRIPES := 1
const EIGHT := 8

## O triângulo da Bola 8, fileira a fileira a partir da ponta: a 1 na ponta, a 8
## no meio da terceira fileira, uma lisa e uma listrada nos cantos de trás.
## Arrumação fixa: a sinuca continua sem sorteio nenhum.
const EIGHT_RACK := [1, 9, 2, 3, 8, 10, 11, 4, 12, 5, 6, 13, 7, 14, 15]
## A linha de cabeceira: na quebra a branca vai atrás dela (x menor ou igual).
const HEAD_STRING := TABLE_WIDTH * 0.25
## A marca do pé, onde fica a ponta do triângulo e para onde volta a 8 que cai na
## quebra.
const FOOT_SPOT := Vector2(TABLE_WIDTH * 0.75, TABLE_HEIGHT * 0.5)

# --- chaves de `meta` ---------------------------------------------------------

const SEATS := "st"
const TURN := "tn"
const FORMAT := "fm"
## Posições, `x` e `y` intercalados, uma bola por par.
const POS := "ps"
## Bola ainda na mesa, um byte por bola.
const LIVE := "lv"
## O que cada bola é: grupo (0 ou 1) no mata-mata, número (1 a 15) na Bola 8. A
## branca da Bola 8, no índice 0, guarda 0.
const KIND := "kd"
## A branca está na mão: o próximo lance é pôr, não tacar. Só na Bola 8:
## [constant HAND_ANYWHERE] depois de uma falta, [constant HAND_KITCHEN] na
## quebra (atrás da linha de cabeceira).
const HAND := "hd"
const HAND_ANYWHERE := 1
const HAND_KITCHEN := 2
## O grupo de cada assento na Bola 8, `[assento 0, assento 1]`, -1 com a mesa
## aberta. Decidido pela primeira bola encaçapada sem falta depois da quebra.
const GROUPS := "gp"
## 1 até a quebra sair. Na quebra vale qualquer primeiro toque, e a 8 que cai
## volta para a marca do pé.
const BREAK := "bk"
## Quem venceu, -2 para empate, ou -1. Guardado em vez de derivado porque a
## vitória acontece **dentro** de uma tacada, e a mesa depois dela não distingue
## "limpei o dele" de "ele limpou o meu" quando as duas coisas cabem no mesmo
## lance.
const WINNER := "wn"

## Cores das bolas, para a tela e para o nome. Moram aqui e não no desenho porque
## no mata-mata a cor **é** a regra: ela é o que diz de quem é a bola, e de quem é
## a bola é o que diz se o lance é legal.
const GROUP_COLORS := [Color("4b7fb5"), Color("d98b3a")]
## As cores da Bola 8, da 1 à 8. A listrada de 9 a 15 repete a cor da lisa de
## número oito a menos. Iguais às de `BALL_COLORS` em `art/pool/build_pool.py`.
const BALL_COLORS := [
	Color("e0b532"), Color("3f6fb0"), Color("c94a3f"), Color("6b4c9a"),
	Color("e07a2e"), Color("3f8f55"), Color("8a3438"), Color("23201e"),
]
const EIGHT_GROUP_NAMES := ["lisas", "listradas"]

## Formato da mesa, lido uma vez em `initial_state()`. Campo no objeto e não
## parâmetro porque quem constrói é `Game.make_ruleset()`, como em Uno e
## Metrópole.
var format := Format.KNOCKOUT

## Ver [constant TRACE_EVERY].
var trace_every := 0
## Os retratos da última tacada: posições por quadro e quem ainda estava na mesa.
## Válidos até a tacada seguinte.
var trace_spots: Array[PackedFloat64Array] = []
var trace_live: Array[PackedByteArray] = []
## O que aconteceu na última tacada, para o som: de quatro em quatro,
## `[passo, EVENT_*, bola, força]`, com a força em unidades por segundo. É só
## saída: a física não lê nada daqui.
var trace_events := PackedFloat64Array()

## As espécies de evento da fita.
const EVENT_BALL := 0
const EVENT_CUSHION := 1
const EVENT_POCKET := 2
const EVENT_SIZE := 4


func id() -> StringName:
	return &"pool"


func display_name() -> String:
	return "Sinuca"


func players() -> int:
	return 2


# --- leitura do estado --------------------------------------------------------


static func format_of(state: MatchState) -> int:
	return int(state.meta.get(FORMAT, Format.KNOCKOUT))


## A mesa tem tacadeira. É a diferença que atravessa o arquivo — ver o cabeçalho.
## Hoje só a Bola 8 tem.
static func has_cue_ball(state: MatchState) -> bool:
	return format_of(state) == Format.EIGHT_BALL


## O índice da branca, ou -1 quando não há uma.
static func cue_ball(state: MatchState) -> int:
	return 0 if has_cue_ball(state) else -1


static func turn_of(state: MatchState) -> int:
	return int(state.meta.get(TURN, 0))


static func ball_count(state: MatchState) -> int:
	return PackedByteArray(state.meta.get(LIVE, PackedByteArray())).size()


static func is_live(state: MatchState, ball: int) -> bool:
	var live := PackedByteArray(state.meta.get(LIVE, PackedByteArray()))
	return ball >= 0 and ball < live.size() and live[ball] != 0


static func position_of(state: MatchState, ball: int) -> Vector2:
	var spots := PackedFloat64Array(state.meta.get(POS, PackedFloat64Array()))
	if ball < 0 or ball * 2 + 1 >= spots.size():
		return Vector2.ZERO
	return Vector2(spots[ball * 2], spots[ball * 2 + 1])


static func kind_of_ball(state: MatchState, ball: int) -> int:
	var kinds := PackedInt32Array(state.meta.get(KIND, PackedInt32Array()))
	return kinds[ball] if ball >= 0 and ball < kinds.size() else 0


## O grupo de cada assento no mata-mata: o próprio número dele.
##
## Fixo desde a primeira tacada, e não decidido pela primeira bola que cai. Aqui
## a cor não é um prêmio de saída — ela **é** de quem joga desde antes de a
## partida começar, porque é com as bolas dela que ele taca.
static func group_of(seat: int) -> int:
	return seat


## O grupo de uma bola: a cor dela no mata-mata; lisas ou listradas na Bola 8,
## onde a 8 e a branca não são de grupo nenhum (-1).
static func group_of_ball(state: MatchState, ball: int) -> int:
	var kind := kind_of_ball(state, ball)
	if not has_cue_ball(state):
		return kind
	if kind >= 1 and kind <= 7:
		return SOLIDS
	if kind >= 9 and kind <= 15:
		return STRIPES
	return -1


## O grupo de um assento, ou -1 com a mesa da Bola 8 ainda aberta.
static func seat_group(state: MatchState, seat: int) -> int:
	if not has_cue_ball(state):
		return group_of(seat)
	var groups := PackedInt32Array(state.meta.get(GROUPS, PackedInt32Array([-1, -1])))
	return groups[seat] if seat >= 0 and seat < groups.size() else -1


static func is_breaking(state: MatchState) -> bool:
	return has_cue_ball(state) and int(state.meta.get(BREAK, 0)) != 0


## Quem está na vez já limpou o grupo dele na Bola 8 e só falta a 8.
static func on_the_eight(state: MatchState, seat: int) -> bool:
	var group := seat_group(state, seat)
	return has_cue_ball(state) and group >= 0 and balls_left(state, group) == 0


## A tacada precisa cantar a caçapa: é a 8 que está em jogo.
static func needs_call(state: MatchState) -> bool:
	return on_the_eight(state, turn_of(state))


## As bolas que este assento já tirou da mesa, para o placar.
##
## No mata-mata são as do adversário que saíram, e saem do estado: lá não importa
## quem matou, só que a bola do outro sumiu. Na Bola 8 são as do grupo dele que
## já caíram, em ordem de número (nenhuma com a mesa aberta).
static func trophies(state: MatchState, seat: int) -> PackedInt32Array:
	var taken := PackedInt32Array()
	var wanted := seat_group(state, seat) if has_cue_ball(state) else group_of(1 - seat)
	if wanted < 0:
		return taken
	for ball in ball_count(state):
		if group_of_ball(state, ball) == wanted and not is_live(state, ball):
			taken.append(ball)
	return taken


static func ball_in_hand(state: MatchState) -> bool:
	return has_cue_ball(state) and int(state.meta.get(HAND, 0)) != 0


static func color_of_ball(state: MatchState, ball: int) -> Color:
	if has_cue_ball(state):
		var kind := kind_of_ball(state, ball)
		if kind == 0:
			return Color("f2eae0")
		return BALL_COLORS[(kind - 1) % BALL_COLORS.size()]
	return GROUP_COLORS[kind_of_ball(state, ball) % GROUP_COLORS.size()]


## A bola é listrada (9 a 15 da Bola 8). Só desenho: a regra usa o grupo.
static func is_striped(state: MatchState, ball: int) -> bool:
	return has_cue_ball(state) and kind_of_ball(state, ball) > EIGHT


## Quantas bolas deste grupo ainda estão na mesa.
static func balls_left(state: MatchState, group: int) -> int:
	var count := 0
	for ball in ball_count(state):
		if is_live(state, ball) and group_of_ball(state, ball) == group:
			count += 1
	return count


## `seat` pode tacar com esta bola agora.
##
## Com tacadeira, só com ela. Sem, só com uma do próprio grupo — e é esta linha
## que faz a escolha da bola ser uma decisão de jogo em vez de um detalhe de tela.
static func can_shoot_with(state: MatchState, seat: int, ball: int) -> bool:
	if not is_live(state, ball):
		return false
	if has_cue_ball(state):
		return ball == cue_ball(state)
	return kind_of_ball(state, ball) == group_of(seat)


## As bolas em que a tacada de `seat` pode bater primeiro sem falta.
##
## No mata-mata, as do adversário. Na Bola 8: qualquer uma menos a 8 com a mesa
## aberta (e qualquer uma na quebra); as do próprio grupo depois; só a 8 quando o
## grupo acabou.
static func legal_targets(state: MatchState, seat: int) -> PackedInt32Array:
	var targets := PackedInt32Array()
	var group := seat_group(state, seat)
	var eight := on_the_eight(state, seat)
	var breaking := is_breaking(state)
	for ball in ball_count(state):
		if not is_live(state, ball):
			continue
		var legal: bool
		if not has_cue_ball(state):
			legal = kind_of_ball(state, ball) != group_of(seat)
		elif ball == cue_ball(state):
			legal = false
		elif breaking:
			legal = true
		elif eight:
			legal = kind_of_ball(state, ball) == EIGHT
		elif group < 0:
			legal = kind_of_ball(state, ball) != EIGHT
		else:
			legal = group_of_ball(state, ball) == group
		if legal:
			targets.append(ball)
	return targets


## As bolas com que quem está na vez pode tacar.
static func shootable(state: MatchState) -> PackedInt32Array:
	var mine := PackedInt32Array()
	var seat := turn_of(state)
	for ball in ball_count(state):
		if can_shoot_with(state, seat, ball):
			mine.append(ball)
	return mine


# --- posição inicial ----------------------------------------------------------


func initial_state() -> MatchState:
	var state := MatchState.new()
	state.meta[SEATS] = 2
	state.meta[TURN] = 0
	state.meta[FORMAT] = format
	state.meta[HAND] = 0
	state.meta[WINNER] = -1

	var spots := PackedFloat64Array()
	var kinds := PackedInt32Array()
	var live := PackedByteArray()

	if format == Format.EIGHT_BALL:
		# A branca na cabeceira, na mão de quem quebra, e o triângulo com a ponta na
		# marca do pé. O índice de cada bola é o número dela: a branca é a 0.
		state.meta[HAND] = HAND_KITCHEN
		state.meta[BREAK] = 1
		state.meta[GROUPS] = PackedInt32Array([-1, -1])
		var rack := {}
		var gap := BALL_RADIUS * 2.02
		var at := 0
		for row in 5:
			for slot in row + 1:
				rack[EIGHT_RACK[at]] = FOOT_SPOT + Vector2(
					float(row) * gap * 0.866,
					(float(slot) - float(row) * 0.5) * gap
				)
				at += 1
		_append_ball(spots, kinds, live, _break_spot(), 0)
		for number in range(1, 16):
			_append_ball(spots, kinds, live, rack[number], number)
	else:
		for index in KNOCKOUT_SPOTS.size():
			_append_ball(
				spots, kinds, live, KNOCKOUT_SPOTS[index],
				0 if index < KNOCKOUT_PER_GROUP else 1
			)

	state.meta[POS] = spots
	state.meta[KIND] = kinds
	state.meta[LIVE] = live
	state.side_to_move = Board.Side.WHITE
	return state


static func _append_ball(
	spots: PackedFloat64Array, kinds: PackedInt32Array, live: PackedByteArray,
	spot: Vector2, kind: int
) -> void:
	spots.append(spot.x)
	spots.append(spot.y)
	kinds.append(kind)
	live.append(1)


static func _break_spot() -> Vector2:
	return Vector2(TABLE_WIDTH * 0.25, TABLE_HEIGHT * 0.5)


# --- lances -------------------------------------------------------------------


static func kind_of(move: Move) -> int:
	return move.path[KIND_AT]


static func ball_of(move: Move) -> int:
	return move.path[BALL_AT]


static func velocity_of(move: Move) -> Vector2:
	return Vector2(float(move.path[2]), float(move.path[3])) / SPEED_SCALE


## A força da tacada, de 0 a 1: o caminho de volta de [method shot].
static func power_of(move: Move) -> float:
	return clampf(inverse_lerp(MIN_SPEED, MAX_SPEED, velocity_of(move).length()), 0.0, 1.0)


static func spot_of(move: Move) -> Vector2:
	return Vector2(float(move.path[2]), float(move.path[3])) / SPEED_SCALE


## O ponto de batida: `x` é o lado, `y` a altura, os dois entre -1 e 1. Zero no
## lance de antes do efeito.
static func spin_of(move: Move) -> Vector2:
	if move.path.size() < SPIN_PATH_SIZE:
		return Vector2.ZERO
	return Vector2(float(move.path[SIDE_AT]), float(move.path[HEIGHT_AT])) / SPIN_SCALE


## A caçapa cantada, ou -1.
static func called_pocket_of(move: Move) -> int:
	return move.path[POCKET_AT] if move.path.size() >= PATH_SIZE else -1


## Monta a tacada a partir da bola, de uma direção, de uma fração de força e do
## ponto de batida (`x` lado, `y` altura; fora do círculo, volta para a borda).
##
## **Aqui é o único lugar em que trigonometria toca esta partida**, e ele roda só
## no aparelho de quem está mirando: o resultado sai quantizado em inteiros e é
## isso que viaja e que a simulação consome. Ver o cabeçalho.
static func shot(
	ball: int, direction: Vector2, power: float, spin := Vector2.ZERO, pocket := -1
) -> Move:
	var speed := lerpf(MIN_SPEED, MAX_SPEED, clampf(power, 0.0, 1.0))
	var velocity := direction.normalized() * speed
	# Um pouco para dentro da borda: o arredondamento não pode jogar o ponto para
	# fora do círculo que [method validate] confere.
	spin = spin.limit_length(0.998)
	var move := Move.new()
	move.path = PackedInt32Array([
		SHOOT, ball,
		int(roundf(velocity.x * SPEED_SCALE)),
		int(roundf(velocity.y * SPEED_SCALE)),
		int(roundf(spin.x * SPIN_SCALE)),
		int(roundf(spin.y * SPIN_SCALE)),
		pocket,
	])
	return move


static func placement(spot: Vector2) -> Move:
	var move := Move.new()
	move.path = PackedInt32Array([
		PLACE, 0, int(roundf(spot.x * SPEED_SCALE)), int(roundf(spot.y * SPEED_SCALE)), 0, 0, -1,
	])
	return move


## A porta única por onde todo lance passa — local, de bot ou de rede.
##
## É o desenho de Metrópole, e pelo mesmo motivo: a lista de tacadas legais não
## existe. São todas as bolas vezes todas as direções vezes todas as forças, e
## enumerá-las seria discretizar o jogo. Então a conferência é por **predicado**,
## e quem aplica um `Move` sem passar por aqui está pulando as regras.
func validate(state: MatchState, path: PackedInt32Array) -> Move:
	if (
		(path.size() != PATH_SIZE and path.size() != SPIN_PATH_SIZE and path.size() != LEGACY_PATH_SIZE)
		or winner_of(state) >= 0
	):
		return null
	var move := Move.new()
	move.path = path.duplicate()

	if path[KIND_AT] == PLACE:
		if not ball_in_hand(state):
			return null
		return move if can_place(state, spot_of(move)) else null

	if path[KIND_AT] != SHOOT or ball_in_hand(state):
		return null
	if not can_shoot_with(state, turn_of(state), ball_of(move)):
		return null
	if path.size() >= SPIN_PATH_SIZE:
		# O ponto de batida tem de cair na bola. Conta em inteiros, sem folga.
		var side := path[SIDE_AT]
		var height := path[HEIGHT_AT]
		if side * side + height * height > int(SPIN_SCALE * SPIN_SCALE):
			return null
	# Na 8, a caçapa tem de ser cantada; fora dela, o campo não diz nada.
	var pocket := called_pocket_of(move)
	if pocket < -1 or pocket >= POCKETS.size():
		return null
	if needs_call(state) and pocket < 0:
		return null
	var speed := velocity_of(move).length()
	# A folga de meio milésimo é o arredondamento da quantização: uma tacada de
	# força cheia sai com a velocidade máxima mais ou menos meio milésimo.
	return move if speed >= MIN_SPEED - 0.001 and speed <= MAX_SPEED + 0.001 else null


## A branca na mão pode ir para `spot`: na quebra, só atrás da linha de cabeceira.
static func can_place(state: MatchState, spot: Vector2) -> bool:
	if not ball_in_hand(state):
		return false
	if int(state.meta.get(HAND, 0)) == HAND_KITCHEN and spot.x > HEAD_STRING:
		return false
	return _placeable(state, spot, cue_ball(state))


## Uma bola cabe aqui: dentro do pano, sem encostar em nenhuma outra e longe das
## bocas. `ignore` é a própria bola, que não colide consigo mesma.
static func _placeable(state: MatchState, spot: Vector2, ignore: int) -> bool:
	if (
		spot.x < BALL_RADIUS or spot.x > TABLE_WIDTH - BALL_RADIUS
		or spot.y < BALL_RADIUS or spot.y > TABLE_HEIGHT - BALL_RADIUS
	):
		return false
	for pocket: Vector2 in POCKETS:
		if spot.distance_to(pocket) < POCKET_RADIUS + BALL_RADIUS:
			return false
	for ball in ball_count(state):
		if ball == ignore or not is_live(state, ball):
			continue
		if spot.distance_to(position_of(state, ball)) < BALL_RADIUS * 2.1:
			return false
	return true


## Tacadas candidatas, para o bot e para quem precisa saber que ainda há o que
## fazer. **Não** é a lista do que é legal — ver [method validate].
func generate_moves(state: MatchState) -> Array[Move]:
	var moves: Array[Move] = []
	if winner_of(state) >= 0:
		return moves
	if ball_in_hand(state):
		for spot in hand_candidates(state):
			moves.append(placement(spot))
		return moves

	var seat := turn_of(state)
	# Só as bolas em que é legal bater primeiro: o resto a regra recusaria como
	# falta antes mesmo de simular.
	var targets := legal_targets(state, seat)
	for from in shootable(state):
		var origin := position_of(state, from)
		for ball in targets:
			if ball == from:
				continue
			var aim := position_of(state, ball) - origin
			if aim.length() < 0.0001:
				continue
			for power: float in [0.45, 0.75, 1.0]:
				moves.append(shot(from, aim, power))
	if moves.is_empty():
		var mine := shootable(state)
		if not mine.is_empty():
			moves.append(shot(mine[0], Vector2.RIGHT, 0.6, Vector2.ZERO, 0 if needs_call(state) else -1))
	return moves


## Lugares legais para a branca na mão: a marca da quebra primeiro, se couber.
static func hand_candidates(state: MatchState) -> Array[Vector2]:
	var spots: Array[Vector2] = []
	var wanted := _break_spot()
	if can_place(state, wanted):
		spots.append(wanted)
	# Uma varredura grossa do pano para o caso de a marca estar ocupada. Grossa de
	# propósito: escolher **onde** pôr a branca é a decisão do jogador, e o bot só
	# precisa de um lugar legal.
	for column in 9:
		for row in 5:
			var spot := Vector2(
				TABLE_WIDTH * (0.1 + 0.1 * float(column)),
				TABLE_HEIGHT * (0.15 + 0.175 * float(row))
			)
			if can_place(state, spot):
				spots.append(spot)
	if spots.is_empty():
		spots.append(wanted)
	return spots


# --- aplicar ------------------------------------------------------------------


func apply_move(state: MatchState, move: Move) -> void:
	if kind_of(move) == PLACE:
		_set_position(state, cue_ball(state), spot_of(move))
		state.meta[HAND] = 0
	else:
		_resolve(state, ball_of(move), velocity_of(move), spin_of(move), called_pocket_of(move))
	state.ply += 1
	state.history.append(move.to_dict())


## A tacada inteira: simula, lê o que aconteceu, e aplica a regra do formato.
func _resolve(state: MatchState, from: int, velocity: Vector2, spin: Vector2, called := -1) -> void:
	var seat := turn_of(state)
	# Tudo o que a regra pergunta sobre a mesa é perguntado **antes** da tacada.
	# Perguntar depois seria perguntar a uma mesa em que a bola certa pode ter
	# acabado de cair — e aí acertá-la em cheio contaria como falta.
	var targets := legal_targets(state, seat)
	var eight := on_the_eight(state, seat)
	var breaking := is_breaking(state)
	trace_spots = []
	trace_live = []
	trace_events = PackedFloat64Array()
	var report := simulate(state, from, velocity, spin, trace_every, trace_spots, trace_live, trace_events)

	var first: int = report["first"]
	var foul: bool = report["cue"] or first < 0 or not targets.has(first)
	_judge(state, seat, from, report, foul, eight, breaking, called)


## A regra do formato sobre o que a tacada fez. Separada da simulação para o bot
## julgar as candidatas com a mesma regra da partida.
static func _judge(
	state: MatchState, seat: int, from: int, report: Dictionary, foul: bool,
	eight: bool, breaking: bool, called: int
) -> void:
	if has_cue_ball(state):
		_score_eight(state, seat, report, foul, eight, breaking, called)
	else:
		_score_knockout(state, seat, from, report["potted"], foul)


## Mata-mata: ganha quem primeiro deixar o adversário sem bola na mesa.
##
## O objetivo invertido é o que faz o resto fechar sozinho. Encaçapar uma bola
## **sua** não precisa de punição escrita: ela sai do jogo, e sair do jogo é
## exatamente o que aproxima o outro de vencer. Um tiro no pé literal, sem caso
## especial nenhum — e quem ficar sem bolas perdeu, porque não sobrou nada para o
## adversário ter de matar.
static func _score_knockout(
	state: MatchState, seat: int, from: int, potted: PackedInt32Array, foul: bool
) -> void:
	var mine := group_of(seat)
	var champion := _wiped_out(state)
	if champion != -1:
		state.meta[WINNER] = champion
		return

	# Segue tacando quem matou alguma do adversário sem falta. A bola que ele usou
	# pode ter caído junto: isso não é prêmio, é uma bola a menos para a próxima
	# tacada — e a regra não precisa dizer nada sobre isso.
	var killed := false
	if not foul:
		for ball in potted:
			if kind_of_ball(state, ball) != mine:
				killed = true
	if foul or not killed:
		state.meta[TURN] = 1 - seat
	# `from` entra só para a assinatura contar a história inteira: a bola que tacou
	# é escolha do jogador, e é ela que ele arrisca perder.
	assert(from >= 0)


## Um dos grupos ficou sem bola: devolve o assento **vencedor**, -2 no empate, ou
## -1 enquanto os dois ainda têm o que perder.
static func _wiped_out(state: MatchState) -> int:
	var alive := [balls_left(state, 0), balls_left(state, 1)]
	if alive[0] == 0 and alive[1] == 0:
		return -2
	if alive[0] == 0:
		return 1
	if alive[1] == 0:
		return 0
	return -1


## Bola 8, a regra do 8 Ball Pool.
##
## - A 8 decide a partida: na caçapa cantada, com o grupo limpo e sem falta,
##   ganha; antes da hora, em outra caçapa ou junto com uma falta, perde. Na
##   quebra ela não decide nada e volta para a marca do pé.
## - A mesa fica aberta até a primeira bola encaçapada sem falta depois da quebra,
##   e o grupo dela é de quem a encaçapou.
## - Segue tacando quem encaçapa bola do próprio grupo sem falta (na quebra,
##   qualquer bola).
## - Falta passa a vez com a branca na mão do adversário, em qualquer lugar.
static func _score_eight(
	state: MatchState, seat: int, report: Dictionary, foul: bool,
	eight: bool, breaking: bool, called: int
) -> void:
	var opponent := 1 - seat
	var potted: PackedInt32Array = report["potted"]
	var pockets: PackedInt32Array = report["pockets"]
	state.meta[BREAK] = 0

	var eight_at := -1
	for index in potted.size():
		if kind_of_ball(state, potted[index]) == EIGHT:
			eight_at = index
	if eight_at >= 0:
		if breaking:
			_respot(state, potted[eight_at], FOOT_SPOT)
		else:
			var won := eight and not foul and pockets[eight_at] == called
			state.meta[WINNER] = seat if won else opponent
			return

	var groups := PackedInt32Array(state.meta.get(GROUPS, PackedInt32Array([-1, -1])))
	if groups[seat] < 0 and not breaking and not foul:
		for ball in potted:
			var group := group_of_ball(state, ball)
			if group >= 0:
				groups[seat] = group
				groups[opponent] = 1 - group
				break
	state.meta[GROUPS] = groups

	var kept := false
	if not foul:
		for ball in potted:
			var group := group_of_ball(state, ball)
			if group >= 0 and (breaking or group == groups[seat]):
				kept = true
	state.meta[HAND] = HAND_ANYWHERE if foul else 0
	if not kept:
		state.meta[TURN] = opponent


## Devolve uma bola encaçapada à mesa, em `spot` ou, ocupado, no primeiro lugar
## livre para trás dele (e para a frente, se a tabela chegar antes).
static func _respot(state: MatchState, ball: int, spot: Vector2) -> void:
	var live := PackedByteArray(state.meta.get(LIVE, PackedByteArray()))
	live[ball] = 1
	state.meta[LIVE] = live
	var step := BALL_RADIUS * 2.1
	for attempt in 40:
		var shift := float((attempt + 1) / 2) * step * (1.0 if attempt % 2 == 0 else -1.0)
		var at := spot + Vector2(shift, 0.0)
		if _placeable(state, at, ball):
			_set_position(state, ball, at)
			return
	_set_position(state, ball, spot)


# --- a física -----------------------------------------------------------------


## Roda a tacada até a mesa parar, mexendo nas posições do estado.
##
## Devolve o que a regra precisa saber e nada mais: quem caiu, em quem a
## tacadeira bateu primeiro, e se ela própria caiu. Tudo o que é desenho — o
## caminho que cada bola fez — a tela refaz rodando a mesma função, e é por isso
## que ela é pública.
##
## Só `+ - * /` e `sqrt` aqui dentro. Ver o cabeçalho: é essa disciplina que faz
## dois aparelhos chegarem à mesma mesa.
static func simulate(
	state: MatchState, from: int, velocity: Vector2, spin := Vector2.ZERO, trace_every := 0,
	trace_spots: Array[PackedFloat64Array] = [], trace_live: Array[PackedByteArray] = [],
	events := PackedFloat64Array()
) -> Dictionary:
	var count := ball_count(state)
	var spots := PackedFloat64Array(state.meta.get(POS, PackedFloat64Array()))
	var live := PackedByteArray(state.meta.get(LIVE, PackedByteArray()))
	var speed := PackedFloat64Array()
	speed.resize(count * 2)
	if from >= 0 and from < count:
		speed[from * 2] = velocity.x
		speed[from * 2 + 1] = velocity.y

	var potted := PackedInt32Array()
	# A caçapa de cada bola de `potted`, na mesma ordem.
	var pockets := PackedInt32Array()
	var first := -1

	# O efeito da bola tacada. Ver o cabeçalho. Toda tacada tem altura, mesmo a do
	# meio: ela tende à rolagem natural ([constant NATURAL_ROLL]) até a primeira
	# batida em outra bola.
	var spun := from >= 0 and from < count
	var side := float(spin.x) if spun else 0.0
	var height := float(spin.y) if spun else 0.0
	var settling := spun
	# Follow/draw ainda por entregar, depois da primeira batida.
	var owed_x := 0.0
	var owed_y := 0.0

	for step in MAX_STEPS:
		if trace_every > 0 and step % trace_every == 0:
			trace_spots.append(spots.duplicate())
			trace_live.append(live.duplicate())
		if spun:
			if live[from] == 0:
				spun = false
				owed_x = 0.0
				owed_y = 0.0
			else:
				side *= SPIN_KEEP
				if settling:
					height = NATURAL_ROLL + (height - NATURAL_ROLL) * ROLL_SETTLE
				var give_x := owed_x * SPIN_GRIP
				var give_y := owed_y * SPIN_GRIP
				speed[from * 2] += give_x
				speed[from * 2 + 1] += give_y
				owed_x -= give_x
				owed_y -= give_y
				if owed_x * owed_x + owed_y * owed_y < STOP_SPEED * STOP_SPEED * 0.01:
					owed_x = 0.0
					owed_y = 0.0
		var moving := false
		for ball in count:
			if live[ball] == 0:
				continue
			var vx := speed[ball * 2]
			var vy := speed[ball * 2 + 1]
			if vx * vx + vy * vy < STOP_SPEED * STOP_SPEED:
				speed[ball * 2] = 0.0
				speed[ball * 2 + 1] = 0.0
				continue
			moving = true
			spots[ball * 2] += vx * STEP
			spots[ball * 2 + 1] += vy * STEP
			speed[ball * 2] = vx * ROLL_KEEP
			speed[ball * 2 + 1] = vy * ROLL_KEEP
		if owed_x != 0.0 or owed_y != 0.0:
			moving = true
		if not moving:
			break

		var in_x := speed[from * 2] if spun else 0.0
		var in_y := speed[from * 2 + 1] if spun else 0.0
		_bounce_cushions(spots, speed, live, count, step, events)
		if spun and side != 0.0:
			side = _english_kick(speed, from, in_x, in_y, side)

		if settling:
			in_x = speed[from * 2]
			in_y = speed[from * 2 + 1]
		var hit := _collide_balls(spots, speed, live, count, from, step, events)
		if spun and settling and hit >= 0:
			# A primeira batida: a altura vira velocidade na direção em que a bola
			# vinha — para frente no follow, para trás no draw. `in` já tem o módulo
			# da chegada, então não há raiz aqui.
			owed_x = in_x * height * FOLLOW_GAIN
			owed_y = in_y * height * FOLLOW_GAIN
			height = 0.0
			settling = false
		if first < 0 and hit >= 0:
			first = hit
		_sink(spots, speed, live, count, potted, pockets, step, events)

	var cue_potted := from >= 0 and from < count and live[from] == 0
	if cue_potted and has_cue_ball(state) and from == cue_ball(state):
		# A branca sempre volta à mesa: ela é o taco, não um alvo. Sem tacadeira não
		# há volta — a bola era de alguém, e cair é perdê-la.
		live[from] = 1
		spots[from * 2] = _break_spot().x
		spots[from * 2 + 1] = _break_spot().y
		speed[from * 2] = 0.0
		speed[from * 2 + 1] = 0.0
		var kept_at := potted.find(from)
		potted.remove_at(kept_at)
		pockets.remove_at(kept_at)

	if trace_every > 0:
		# O último retrato é a mesa parada: é nele que a animação termina, e ele tem
		# de ser igual ao estado que a regra gravou.
		trace_spots.append(spots.duplicate())
		trace_live.append(live.duplicate())

	state.meta[POS] = spots
	state.meta[LIVE] = live
	return {"potted": potted, "pockets": pockets, "first": first, "cue": cue_potted}


## A caçapa em cuja boca a bola está, ou -1. Um pouco mais larga que o raio de
## captura: a tabela reta tem de sumir **antes** de a bola chegar ao ponto em que
## ela cai, senão a última quicada acontece dentro do buraco.
static func _jaw_pocket(x: float, y: float) -> int:
	for index in POCKETS.size():
		var pocket: Vector2 = POCKETS[index]
		var dx := x - pocket.x
		var dy := y - pocket.y
		if dx * dx + dy * dy < (POCKET_RADIUS + BALL_RADIUS) * (POCKET_RADIUS + BALL_RADIUS):
			return index
	return -1


## A borracha de cada boca: quatro segmentos por caçapa, de seis em seis números
## `[ax, ay, bx, by, nx, ny]`, com `n` a normal do lado em que a bola anda.
##
## Dois são as faces chanfradas da boca, da quina até a madeira (normal para o
## corredor); dois são o começo do nariz reto de cada lado, da quina para longe
## da caçapa (normal para o pano). A quina é a ponta comum aos dois, e é nela que
## a bola que erra a boca bate.
static var _JAWS: Array[PackedFloat64Array] = _build_jaws()


static func _build_jaws() -> Array[PackedFloat64Array]:
	var all: Array[PackedFloat64Array] = []
	for pocket: Vector2 in POCKETS:
		var out_x := -1.0 if pocket.x <= 0.0 else (1.0 if pocket.x >= TABLE_WIDTH else 0.0)
		var out_y := -1.0 if pocket.y <= 0.0 else 1.0
		var edge_y := 0.0 if out_y < 0.0 else TABLE_HEIGHT
		var segments := PackedFloat64Array()
		if out_x != 0.0:
			var gap := JAW_CORNER_GAP
			var run := CUSHION_DEPTH * JAW_CORNER_SLOPE
			# Na tabela comprida (de cima ou de baixo), e na curta (da esquerda ou da
			# direita). A quina fica a `gap` do canto, e a face corre para a madeira.
			_add_jaw(segments, pocket, Vector2(pocket.x - out_x * gap, edge_y),
				Vector2(pocket.x - out_x * (gap - run), edge_y + out_y * CUSHION_DEPTH), Vector2(-out_x, 0.0))
			_add_jaw(segments, pocket, Vector2(pocket.x, edge_y - out_y * gap),
				Vector2(pocket.x + out_x * CUSHION_DEPTH, edge_y - out_y * (gap - run)), Vector2(0.0, -out_y))
		else:
			var gap := JAW_SIDE_GAP
			var run := CUSHION_DEPTH * JAW_SIDE_SLOPE
			for along: float in [-1.0, 1.0]:
				_add_jaw(segments, pocket, Vector2(pocket.x + along * gap, edge_y),
					Vector2(pocket.x + along * (gap - run), edge_y + out_y * CUSHION_DEPTH), Vector2(along, 0.0))
		all.append(segments)
	return all


## Uma quina: a face da boca de `knuckle` até `wood`, e o nariz de `knuckle` para
## longe da caçapa, na direção `away`.
static func _add_jaw(
	segments: PackedFloat64Array, pocket: Vector2, knuckle: Vector2, wood: Vector2, away: Vector2
) -> void:
	var face := wood - knuckle
	var normal := Vector2(face.y, -face.x) / sqrt(face.x * face.x + face.y * face.y)
	var to_pocket := pocket - knuckle
	if normal.x * to_pocket.x + normal.y * to_pocket.y < 0.0:
		normal = -normal
	segments.append_array(PackedFloat64Array([knuckle.x, knuckle.y, wood.x, wood.y, normal.x, normal.y]))
	# O nariz: perpendicular à saída da tabela, e a normal aponta para o pano.
	var nose_end := knuckle + away * (POCKET_RADIUS + BALL_RADIUS)
	var cloth := Vector2(-away.y, away.x)
	if (cloth.x * (TABLE_WIDTH * 0.5 - knuckle.x) + cloth.y * (TABLE_HEIGHT * 0.5 - knuckle.y)) < 0.0:
		cloth = -cloth
	segments.append_array(PackedFloat64Array([knuckle.x, knuckle.y, nose_end.x, nose_end.y, cloth.x, cloth.y]))


static func _bounce_cushions(
	spots: PackedFloat64Array, speed: PackedFloat64Array, live: PackedByteArray, count: int,
	step := 0, events := PackedFloat64Array()
) -> void:
	for ball in count:
		if live[ball] == 0:
			continue
		# Na boca da caçapa a tabela reta acaba, e no lugar dela estão as quinas.
		#
		# Sem a tabela sumir aqui a borracha atravessaria a entrada e a bola
		# **quicaria** no lugar em que deveria cair. Sem as quinas, a bola que erra
		# a boca entraria na madeira desenhada e voltaria para o pano teletransportada.
		var pocket := _jaw_pocket(spots[ball * 2], spots[ball * 2 + 1])
		if pocket >= 0:
			_bounce_jaws(spots, speed, ball, _JAWS[pocket], step, events)
			continue
		var x := spots[ball * 2]
		var y := spots[ball * 2 + 1]
		if x < BALL_RADIUS:
			spots[ball * 2] = BALL_RADIUS
			_record(events, step, EVENT_CUSHION, ball, absf(speed[ball * 2]))
			speed[ball * 2] = absf(speed[ball * 2]) * CUSHION_KEEP
		elif x > TABLE_WIDTH - BALL_RADIUS:
			spots[ball * 2] = TABLE_WIDTH - BALL_RADIUS
			_record(events, step, EVENT_CUSHION, ball, absf(speed[ball * 2]))
			speed[ball * 2] = -absf(speed[ball * 2]) * CUSHION_KEEP
		if y < BALL_RADIUS:
			spots[ball * 2 + 1] = BALL_RADIUS
			_record(events, step, EVENT_CUSHION, ball, absf(speed[ball * 2 + 1]))
			speed[ball * 2 + 1] = absf(speed[ball * 2 + 1]) * CUSHION_KEEP
		elif y > TABLE_HEIGHT - BALL_RADIUS:
			spots[ball * 2 + 1] = TABLE_HEIGHT - BALL_RADIUS
			_record(events, step, EVENT_CUSHION, ball, absf(speed[ball * 2 + 1]))
			speed[ball * 2 + 1] = -absf(speed[ball * 2 + 1]) * CUSHION_KEEP


## A bola contra as quinas de uma boca. No meio de um segmento a borracha é um
## plano (a normal dele); na ponta, a quina arredondada (a normal sai da ponta para
## o centro da bola). Só quica quem está indo contra a borracha.
static func _bounce_jaws(
	spots: PackedFloat64Array, speed: PackedFloat64Array, ball: int,
	segments: PackedFloat64Array, step: int, events: PackedFloat64Array
) -> void:
	for at in range(0, segments.size(), 6):
		var ax := segments[at]
		var ay := segments[at + 1]
		var ex := segments[at + 2] - ax
		var ey := segments[at + 3] - ay
		var cx := spots[ball * 2] - ax
		var cy := spots[ball * 2 + 1] - ay
		var t := (cx * ex + cy * ey) / (ex * ex + ey * ey)
		var nx: float
		var ny: float
		var gap: float
		if t > 0.0 and t < 1.0:
			# A face: distância com sinal até o plano, para a bola rápida que já
			# passou da linha ainda ser empurrada para o lado certo.
			nx = segments[at + 4]
			ny = segments[at + 5]
			gap = cx * nx + cy * ny
			if gap >= BALL_RADIUS or gap < -BALL_RADIUS:
				continue
		else:
			if t >= 1.0:
				continue
			# A quina (o começo do segmento; a outra ponta é madeira ou nariz reto).
			var square := cx * cx + cy * cy
			if square >= BALL_RADIUS * BALL_RADIUS or square < 0.000000001:
				continue
			gap = sqrt(square)
			nx = cx / gap
			ny = cy / gap
		var push := BALL_RADIUS - gap
		spots[ball * 2] += nx * push
		spots[ball * 2 + 1] += ny * push
		var into := speed[ball * 2] * nx + speed[ball * 2 + 1] * ny
		if into >= 0.0:
			continue
		_record(events, step, EVENT_CUSHION, ball, -into)
		var bounce := into * (1.0 + CUSHION_KEEP)
		speed[ball * 2] -= nx * bounce
		speed[ball * 2 + 1] -= ny * bounce


static func _record(events: PackedFloat64Array, step: int, kind: int, ball: int, strength: float) -> void:
	events.append(float(step))
	events.append(float(kind))
	events.append(float(ball))
	events.append(strength)


## O inglês numa tabela: se a bola tacada quicou neste passo, empurra a saída
## para o lado do efeito e devolve o inglês que sobrou.
##
## A tabela é reconhecida pela componente que trocou de sinal, e o empurrão é
## perpendicular à normal dela, proporcional à velocidade com que a bola chegou
## nela. Com efeito à direita (`side` > 0) a bola gira no sentido anti-horário
## visto de cima, e a tabela a joga para a direita de quem tacou de frente para
## ela: numa tabela de normal `n` (apontando para dentro da mesa), o empurrão é
## `(n.y, -n.x)` — o eixo y da mesa cresce para baixo.
static func _english_kick(
	speed: PackedFloat64Array, from: int, in_x: float, in_y: float, side: float
) -> float:
	var out_x := speed[from * 2]
	var out_y := speed[from * 2 + 1]
	var bounced := false
	if (in_x < 0.0 and out_x > 0.0) or (in_x > 0.0 and out_x < 0.0):
		# Tabela da esquerda (normal +x) ou da direita (normal -x).
		var nx := 1.0 if out_x > 0.0 else -1.0
		speed[from * 2 + 1] += -nx * side * SIDE_GAIN * absf(in_x)
		bounced = true
	if (in_y < 0.0 and out_y > 0.0) or (in_y > 0.0 and out_y < 0.0):
		# Tabela de cima (normal +y) ou de baixo (normal -y).
		var ny := 1.0 if out_y > 0.0 else -1.0
		speed[from * 2] += ny * side * SIDE_GAIN * absf(in_y)
		bounced = true
	return side * CUSHION_SPIN_KEEP if bounced else side


## Resolve as batidas do passo e devolve a primeira bola em que **a tacadeira**
## bateu neste passo, ou -1.
##
## Elástica e de massas iguais: a componente da velocidade relativa ao longo da
## linha dos centros troca de dono, e o resto passa reto. É a conta de uma linha
## que produz a carambola inteira, e é a mesma que uma mesa de verdade faz.
##
## A batida é resolvida no **instante do contato**, e não onde o passo encontrou as
## bolas já encavaladas. Na força cheia uma bola anda mais da metade do diâmetro
## por passo, e a normal tirada das bolas encavaladas sai torta: o corte ia para
## um lado diferente do que a bola fantasma da mira promete, e mais torto quanto
## mais forte a tacada. Então as duas voltam no tempo até se encostarem (uma
## equação de segundo grau, uma raiz), trocam a velocidade ali, e andam o resto do
## passo com a velocidade nova.
static func _collide_balls(
	spots: PackedFloat64Array, speed: PackedFloat64Array, live: PackedByteArray,
	count: int, from: int, step := 0, events := PackedFloat64Array()
) -> int:
	var cue_hit := -1
	var touch := BALL_RADIUS * 2.0
	for a in count:
		if live[a] == 0:
			continue
		for b in range(a + 1, count):
			if live[b] == 0:
				continue
			var dx := spots[b * 2] - spots[a * 2]
			var dy := spots[b * 2 + 1] - spots[a * 2 + 1]
			var square := dx * dx + dy * dy
			# Longe demais para terem se encostado neste passo, em qualquer velocidade
			# que a mesa tem. É o corte que deixa a conta de cada par barata.
			if square >= SWEEP_REACH:
				continue
			var rvx := speed[b * 2] - speed[a * 2]
			var rvy := speed[b * 2 + 1] - speed[a * 2 + 1]
			# `closing` > 0 quer dizer que, voltando no tempo, elas se aproximam.
			var closing := dx * rvx + dy * rvy
			var relative := rvx * rvx + rvy * rvy
			var limit := touch * touch
			if square >= limit:
				# Separadas no fim do passo, mas um raspão fino na força cheia pode ter
				# começado e acabado dentro dele: a menor distância no passo, sem
				# divisão nenhuma (`closing / relative` é quando ela acontece).
				if closing <= 0.0 or closing >= STEP * relative:
					continue
				if square * relative - closing * closing >= limit * relative:
					continue
			elif square < 0.000000001:
				continue

			# Quanto tempo atrás elas se encostaram pela primeira vez: a maior raiz de
			# |d - rv·t| = 2r.
			var back := -1.0
			if relative > 0.000000000001:
				back = (closing + sqrt(closing * closing - relative * (square - limit))) / relative
			if square >= limit and (back < 0.0 or back > STEP):
				continue
			if back >= 0.0 and back <= STEP:
				spots[a * 2] -= speed[a * 2] * back
				spots[a * 2 + 1] -= speed[a * 2 + 1] * back
				spots[b * 2] -= speed[b * 2] * back
				spots[b * 2 + 1] -= speed[b * 2 + 1] * back
				dx = spots[b * 2] - spots[a * 2]
				dy = spots[b * 2 + 1] - spots[a * 2 + 1]
			else:
				# Encavaladas sem ter vindo uma contra a outra neste passo (uma tabela
				# as empurrou juntas): separa, senão o passo seguinte volta a detectar
				# a mesma batida e as bolas grudam.
				back = 0.0
				var overlap := sqrt(square)
				var slack := (touch - overlap) * 0.5
				spots[a * 2] -= dx / overlap * slack
				spots[a * 2 + 1] -= dy / overlap * slack
				spots[b * 2] += dx / overlap * slack
				spots[b * 2 + 1] += dy / overlap * slack
				dx = spots[b * 2] - spots[a * 2]
				dy = spots[b * 2 + 1] - spots[a * 2 + 1]
			var span := sqrt(dx * dx + dy * dy)
			var nx := dx / span
			var ny := dy / span

			var along := rvx * nx + rvy * ny
			if along <= 0.0:
				var impulse := along * BALL_KEEP
				speed[a * 2] += nx * impulse
				speed[a * 2 + 1] += ny * impulse
				speed[b * 2] -= nx * impulse
				speed[b * 2 + 1] -= ny * impulse
				_record(events, step, EVENT_BALL, a, -along)
			if back > 0.0:
				spots[a * 2] += speed[a * 2] * back
				spots[a * 2 + 1] += speed[a * 2 + 1] * back
				spots[b * 2] += speed[b * 2] * back
				spots[b * 2 + 1] += speed[b * 2 + 1] * back
			if along > 0.0:
				continue

			if cue_hit < 0:
				if a == from:
					cue_hit = b
				elif b == from:
					cue_hit = a
	return cue_hit


static func _sink(
	spots: PackedFloat64Array, speed: PackedFloat64Array,
	live: PackedByteArray, count: int, potted: PackedInt32Array, pockets: PackedInt32Array,
	step := 0, events := PackedFloat64Array()
) -> void:
	for ball in count:
		if live[ball] == 0:
			continue
		var x := spots[ball * 2]
		var y := spots[ball * 2 + 1]
		# A caçapa mais perto. Cai quem está no círculo de captura dela, ou — a rede
		# de segurança — com o centro fora do pano por mais de um raio: com as
		# quinas, só o corredor de uma boca leva a bola até lá.
		var nearest := 0
		var best := INF
		for index in POCKETS.size():
			var pocket: Vector2 = POCKETS[index]
			var dx := x - pocket.x
			var dy := y - pocket.y
			var square := dx * dx + dy * dy
			if square < best:
				best = square
				nearest = index
		var gone := (
			best <= POCKET_RADIUS * POCKET_RADIUS
			or x < -BALL_RADIUS or x > TABLE_WIDTH + BALL_RADIUS
			or y < -BALL_RADIUS or y > TABLE_HEIGHT + BALL_RADIUS
		)
		if not gone:
			continue
		var vx := speed[ball * 2]
		var vy := speed[ball * 2 + 1]
		_record(events, step, EVENT_POCKET, ball, sqrt(vx * vx + vy * vy))
		live[ball] = 0
		speed[ball * 2] = 0.0
		speed[ball * 2 + 1] = 0.0
		potted.append(ball)
		pockets.append(nearest)


static func _set_position(state: MatchState, ball: int, spot: Vector2) -> void:
	var spots := PackedFloat64Array(state.meta.get(POS, PackedFloat64Array()))
	spots[ball * 2] = spot.x
	spots[ball * 2 + 1] = spot.y
	state.meta[POS] = spots


# --- fim ----------------------------------------------------------------------


## Assento vencedor, -2 para empate, -1 enquanto corre.
static func winner_of(state: MatchState) -> int:
	return int(state.meta.get(WINNER, -1))


func outcome(state: MatchState) -> Outcome:
	var champion := winner_of(state)
	if champion == -2:
		return Outcome.DRAW
	if champion == 0:
		return Outcome.WHITE_WINS
	if champion == 1:
		return Outcome.BLACK_WINS
	return Outcome.ONGOING


func status_hint(state: MatchState) -> String:
	if winner_of(state) >= 0:
		return ""
	if has_cue_ball(state):
		var hand := int(state.meta.get(HAND, 0))
		if hand == HAND_KITCHEN:
			return "Arraste a branca e abra o jogo"
		if hand != 0:
			return "Branca na mão: arraste para onde quiser"
		if is_breaking(state):
			return "Abra o jogo"
		var seat := turn_of(state)
		if on_the_eight(state, seat):
			return "Toque na caçapa da bola 8"
		var group := seat_group(state, seat)
		if group < 0:
			return "Mesa aberta: derrube lisa ou listrada"
		return "Derrube uma das %s" % EIGHT_GROUP_NAMES[group]
	if group_of(turn_of(state)) == 0:
		return "Escolha uma azul e derrube uma laranja"
	return "Escolha uma laranja e derrube uma azul"


func notation(state: MatchState, move: Move) -> String:
	var seat := turn_of(state)
	if kind_of(move) == PLACE:
		return "%d põe a branca" % (seat + 1)
	return "%d taca a %d" % [seat + 1, ball_of(move) + 1]


## O melhor entre os candidatos, e o critério é simples porque a busca não é: cada
## tacada é simulada numa cópia da mesa e julgada pela mesma regra da partida, e
## vale a que mata o que interessa sem fazer falta.
##
## Não há alfa-beta aqui. O `Bot` do app procura em profundidade contando lances
## discretos, e uma tacada não é discreta — o galho seguinte depende de onde as
## bolas pararam. Um passo só, simulado de verdade, joga melhor que uma árvore
## rasa sobre uma aproximação.
func best_move(state: MatchState, moves: Array[Move]) -> Move:
	var best: Move = null
	var best_score := -INF
	for move in moves:
		var score := _score_shot(state, move)
		if score > best_score:
			best_score = score
			best = move
	return best


## Quanto vale a tacada para quem está na vez. Na 8, o lance sai daqui com a
## caçapa cantada: a física não depende do canto, então o bot canta a caçapa em
## que a 8 cai na simulação.
func _score_shot(state: MatchState, move: Move) -> float:
	if kind_of(move) == PLACE:
		# Pôr a branca perto do meio abre mais ângulos que encostá-la numa tabela.
		var spot := spot_of(move)
		return -spot.distance_to(Vector2(TABLE_WIDTH * 0.5, TABLE_HEIGHT * 0.5))

	var seat := turn_of(state)
	var targets := legal_targets(state, seat)
	var eight := on_the_eight(state, seat)
	var breaking := is_breaking(state)
	var trial := state.clone()
	var report := simulate(trial, ball_of(move), velocity_of(move), spin_of(move))
	if needs_call(state):
		move.path = _with_call(move.path, _eight_pocket(state, report))
	var first: int = report["first"]
	var foul: bool = report["cue"] or first < 0 or not targets.has(first)
	_judge(trial, seat, ball_of(move), report, foul, eight, breaking, called_pocket_of(move))

	var champion := winner_of(trial)
	if champion == seat:
		return 1000.0
	if champion == 1 - seat:
		return -1000.0
	if foul:
		return -100.0
	var score := 0.0
	var mine := seat_group(trial, seat)
	for ball in report["potted"]:
		var group := group_of_ball(state, ball)
		if has_cue_ball(state):
			# Bola do adversário na caçapa adianta o lado dele.
			score += 10.0 if group == mine or breaking else -4.0
		elif group == mine:
			# Perder uma bola sua é perder um projétil **e** aproximar o outro do
			# fim. Dois prejuízos numa tacada só, e por isso ela pesa mais que o
			# ganho de matar uma.
			score -= 14.0
		else:
			score += 10.0
	return score


## A caçapa em que a 8 caiu na tacada simulada, ou 0 se ela não caiu.
static func _eight_pocket(state: MatchState, report: Dictionary) -> int:
	var potted: PackedInt32Array = report["potted"]
	var pockets: PackedInt32Array = report["pockets"]
	for index in potted.size():
		if kind_of_ball(state, potted[index]) == EIGHT:
			return pockets[index]
	return 0


static func _with_call(path: PackedInt32Array, pocket: int) -> PackedInt32Array:
	var called := path.duplicate()
	while called.size() < PATH_SIZE:
		called.append(0 if called.size() < POCKET_AT else -1)
	called[POCKET_AT] = pocket
	return called
