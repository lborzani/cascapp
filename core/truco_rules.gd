class_name TrucoRules
extends Ruleset

## Truco paulista, de dois (mano a mano) ou de quatro (duas duplas).
##
## Baralho sujo de 40 cartas — sem 8, 9 e 10 —, três cartas por cabeça, e uma
## carta virada (a **vira**) que decide a manilha da mão: a manilha é a carta
## logo acima da vira na ordem do truco. Cada mão vale um ponto, ou o que o truco
## fizer ela valer, e a partida vai a doze.
##
## ## Do mesmo molde do Uno
##
## Tudo mora em `meta`, pelo mesmo motivo de lá: não há tabuleiro, e
## `MatchState.clone()` só isola os `Packed*Array` — então nada de `Array` de
## arrays. Uma mão por chave (`h0`..`h3`).
##
## O acaso vem de uma semente (`match_seed`, que em rede chega no `welcome` por
## `Net.option`) e de um xorshift guardado em `meta[RNG]`. O baralho é
## **rembaralhado a cada mão** pelo mesmo gerador, e é isso que deixa a
## reconexão ser só repetir o histórico: a mesma semente e os mesmos lances dão as
## mesmas mãos em todos os aparelhos.
##
## A mão também não é segredo do modelo: todos derivam todas as mãos, e é o
## desenho que esconde (ver o cabeçalho de `UnoRules`). Por isso não há modo
## "mesmo aparelho".
##
## ## Quem age
##
## `meta[TURN]` é sempre **quem decide agora**: quem joga a carta, quem responde
## ao truco, ou quem resolve a mão de onze. Uma pergunta só para a tela, para o bot
## e para a rede conferir o remetente — o mesmo trato de `UnoRules.turn_of`.
##
## ## Duplas
##
## Com quatro, os parceiros sentam frente a frente: o time de um assento é
## `seat % 2`. Com dois, cada um é o próprio time. A vez anda de um em um, então
## em qualquer mesa o próximo a jogar é sempre um adversário.

# --- a carta ------------------------------------------------------------------

## Naipe e valor num inteiro: `naipe * 16 + valor`, como no Uno.
const SUIT_STEP := 16
const RANK_MASK := 0xF

## Os naipes já na ordem de força da manilha, do mais fraco ao mais forte:
## pica-fumo (ouros), espadilha (espadas), copas e zap (paus). Guardá-los nessa
## ordem faz a força da manilha ser o próprio número do naipe.
enum Suit { OUROS = 0, ESPADAS = 1, COPAS = 2, PAUS = 3 }

## Os valores na ordem do truco, do mais fraco ao mais forte. O índice **é** a
## força de uma carta comum, e o próximo índice (dando a volta) é a manilha.
const RANKS := ["4", "5", "6", "7", "Q", "J", "K", "A", "2", "3"]
const RANK_COUNT := 10
const SUIT_COUNT := 4
const DECK_SIZE := 40
const HAND_SIZE := 3
## Força a partir da qual uma carta é manilha. Acima de qualquer carta comum.
const MANILHA_BASE := 20

const MIN_SEATS := 2
const MAX_SEATS := 4
## Os dois tamanhos de mesa que existem. Três não fecha duplas.
const SEAT_CHOICES := [2, 4]

const TARGET := 12
## O que cada pedido faz a mão valer: truco, seis, nove e doze.
const LADDER := [1, 3, 6, 9, 12]
## A mão de onze vale três, e quem corre dela dá um.
const ELEVEN := 11
const ELEVEN_VALUE := 3

## Resultado de uma vaza: o time 0, o time 1, ou empate ("cangou").
const TIE := 2
## Mão que terminou sem ninguém pontuar (três vazas empatadas).
const NOBODY := -1

# --- espécies de lance --------------------------------------------------------

## `path = [kind, card]`. `card` só significa algo em [constant PLAY], e é a carta
## codificada — conferida contra a mão de quem joga, como no Uno.
const PLAY := 0
## Pedir truco (ou seis, nove, doze). Também serve de resposta: aumentar é aceitar
## o pedido de antes e pedir o seguinte.
const RAISE := 1
const ACCEPT := 2
## Correr do pedido: quem pediu leva o que a mão valia antes dele.
const RUN := 3
## A mão de onze: jogar (vale três) ou correr (o outro time leva um).
const ELEVEN_PLAY := 4
const ELEVEN_RUN := 5

const KIND_AT := 0
const CARD_AT := 1
const PATH_SIZE := 2

## Em que pé a mão está.
enum Phase { PLAY = 0, RAISE = 1, ELEVEN = 2, OVER = 3 }

## Por que a última mão terminou. Lido pela tela para contar o que houve.
enum End { PLAYED = 0, RAN = 1, ELEVEN_RAN = 2 }

# --- chaves de `meta` ---------------------------------------------------------

const SEATS := "st"
const RNG := "rng"
const PHASE := "ph"
const TURN := "tn"
const DEALER := "dl"
const VIRA := "vr"
## Placar dos dois times, num vetor de dois.
const SCORE := "sc"
## A carta que cada assento jogou nesta vaza, ou -1.
const TABLE := "tb"
## Quem abriu a vaza corrente.
const LEADER := "ld"
## O resultado de cada vaza já fechada nesta mão (time ou [constant TIE]).
const ROUNDS := "rd"
## Quem levou cada vaza fechada (assento), ou -1 no empate.
const ROUND_SEATS := "rw"
## A última vaza fechada, carta por assento, e quem a levou. É o que a tela mostra
## no instante entre uma vaza e a seguinte.
const LAST_TRICK := "lt"
const LAST_TRICK_SEAT := "lw"
## O resultado da última vaza fechada (time ou [constant TIE]), que sobrevive à
## mão seguinte ser dada.
const LAST_RESULT := "lx"
## Quanto a mão vale agora.
const VALUE := "vl"
## Time que fez o último pedido aceito, ou -1. Só o outro pode pedir de novo.
const LAST_RAISER := "lr"
## Pedido no ar: quanto ele vale, quem pediu, quem responde, e de quem era a vez.
const PROPOSED := "pv"
const RAISER := "ps"
const RESUME := "rt"
## A mão é de onze (ou de ferro): sem truco.
const NO_TRUCO := "ox"
## Quantas mãos já foram dadas. A tela olha para saber que uma mão nova começou.
const HAND_NO := "hn"
## O resumo da última mão: `[time vencedor ou NOBODY, pontos, End]`.
const LAST_HAND := "lh"

const HAND := "h%d"


## A mesa, lida uma vez em `initial_state()`. Quem preenche é a cena (ou
## `Game.make_ruleset`), como no Uno.
var seats := 2
## Nunca zero: o xorshift tem o zero como ponto fixo.
var match_seed := 1


func id() -> StringName:
	return &"truco"


func display_name() -> String:
	return "Truco"


func players() -> int:
	return clamp_seats(seats)


static func clamp_seats(count: int) -> int:
	return MAX_SEATS if count >= 3 else MIN_SEATS


# --- leitura da carta ---------------------------------------------------------


static func card(suit: int, rank: int) -> int:
	return suit * SUIT_STEP + rank


static func suit_of(card_code: int) -> int:
	return card_code / SUIT_STEP


static func rank_of(card_code: int) -> int:
	return card_code & RANK_MASK


static func rank_label(card_code: int) -> String:
	return RANKS[clampi(rank_of(card_code), 0, RANK_COUNT - 1)]


## O valor que é manilha quando esta carta está virada.
static func manilha_after(vira_card: int) -> int:
	return (rank_of(vira_card) + 1) % RANK_COUNT


## Força da carta nesta mão: o índice do valor para as comuns, e acima de todas
## para a manilha, desempatada pelo naipe. Duas comuns do mesmo valor têm a mesma
## força — é daí que sai o empate.
static func strength(card_code: int, manilha: int) -> int:
	if rank_of(card_code) == manilha:
		return MANILHA_BASE + suit_of(card_code)
	return rank_of(card_code)


static func is_manilha(state: MatchState, card_code: int) -> bool:
	return rank_of(card_code) == manilha_of(state)


# --- leitura do estado --------------------------------------------------------


static func seats_of(state: MatchState) -> int:
	return int(state.meta.get(SEATS, MIN_SEATS))


static func team_of(seat: int) -> int:
	return seat % 2


static func turn_of(state: MatchState) -> int:
	return int(state.meta.get(TURN, 0))


static func phase_of(state: MatchState) -> int:
	return int(state.meta.get(PHASE, Phase.PLAY))


static func dealer_of(state: MatchState) -> int:
	return int(state.meta.get(DEALER, 0))


static func vira_of(state: MatchState) -> int:
	return int(state.meta.get(VIRA, -1))


static func manilha_of(state: MatchState) -> int:
	var vira := vira_of(state)
	return -1 if vira < 0 else manilha_after(vira)


static func score_of(state: MatchState, team: int) -> int:
	var scores: PackedInt32Array = state.meta.get(SCORE, PackedInt32Array([0, 0]))
	return scores[team]


static func value_of(state: MatchState) -> int:
	return int(state.meta.get(VALUE, 1))


static func proposed_of(state: MatchState) -> int:
	return int(state.meta.get(PROPOSED, 0))


static func raiser_of(state: MatchState) -> int:
	return int(state.meta.get(RAISER, -1))


static func last_raiser_team(state: MatchState) -> int:
	return int(state.meta.get(LAST_RAISER, -1))


static func no_truco(state: MatchState) -> bool:
	return int(state.meta.get(NO_TRUCO, 0)) != 0


static func hand_number(state: MatchState) -> int:
	return int(state.meta.get(HAND_NO, 0))


static func hand_key(seat: int) -> String:
	return HAND % seat


static func hand_of(state: MatchState, seat: int) -> PackedInt32Array:
	return state.meta.get(hand_key(seat), PackedInt32Array())


static func table_of(state: MatchState) -> PackedInt32Array:
	return state.meta.get(TABLE, PackedInt32Array())


static func leader_of(state: MatchState) -> int:
	return int(state.meta.get(LEADER, 0))


static func rounds_of(state: MatchState) -> PackedInt32Array:
	return state.meta.get(ROUNDS, PackedInt32Array())


static func round_seats_of(state: MatchState) -> PackedInt32Array:
	return state.meta.get(ROUND_SEATS, PackedInt32Array())


static func last_trick(state: MatchState) -> PackedInt32Array:
	return state.meta.get(LAST_TRICK, PackedInt32Array())


static func last_trick_seat(state: MatchState) -> int:
	return int(state.meta.get(LAST_TRICK_SEAT, -1))


static func last_result(state: MatchState) -> int:
	return int(state.meta.get(LAST_RESULT, TIE))


static func last_hand(state: MatchState) -> PackedInt32Array:
	return state.meta.get(LAST_HAND, PackedInt32Array())


static func next_seat(state: MatchState, seat: int) -> int:
	return (seat + 1) % seats_of(state)


## O valor do pedido que vem depois de `value`, ou 0 quando já está em doze.
static func next_value(value: int) -> int:
	var at := LADDER.find(value)
	return 0 if at < 0 or at >= LADDER.size() - 1 else int(LADDER[at + 1])


## O nome do pedido que leva a mão a `value`.
static func raise_name(value: int) -> String:
	match value:
		3:
			return "Truco"
		6:
			return "Seis"
		9:
			return "Nove"
		12:
			return "Doze"
	return ""


# --- sorteio ------------------------------------------------------------------


## Xorshift de 32 bits com o estado em `meta`. O mesmo do Uno, escrito de novo
## aqui para um jogo não depender das chaves do outro.
static func next_random(state: MatchState) -> int:
	var value := int(state.meta.get(RNG, 1)) & 0xFFFFFFFF
	value ^= (value << 13) & 0xFFFFFFFF
	value ^= value >> 17
	value ^= (value << 5) & 0xFFFFFFFF
	state.meta[RNG] = value
	return value


static func full_deck() -> PackedInt32Array:
	var cards := PackedInt32Array()
	for suit in SUIT_COUNT:
		for rank in RANK_COUNT:
			cards.append(card(suit, rank))
	return cards


static func _shuffle(state: MatchState, cards: PackedInt32Array) -> PackedInt32Array:
	for index in range(cards.size() - 1, 0, -1):
		var other := next_random(state) % (index + 1)
		var held := cards[index]
		cards[index] = cards[other]
		cards[other] = held
	return cards


# --- posição inicial e distribuição ------------------------------------------


func initial_state() -> MatchState:
	var state := MatchState.new()
	var count := players()
	state.meta[SEATS] = count
	state.meta[RNG] = match_seed if match_seed != 0 else 1
	state.meta[SCORE] = PackedInt32Array([0, 0])
	state.meta[HAND_NO] = 0
	state.meta[LAST_HAND] = PackedInt32Array()
	state.meta[LAST_TRICK] = PackedInt32Array()
	state.meta[LAST_TRICK_SEAT] = -1
	# Quem dá primeiro sai da semente: assim a primeira mão não é sempre do mesmo
	# assento, e todos os aparelhos concordam sobre quem é.
	state.meta[DEALER] = next_random(state) % count
	_deal(state)
	state.side_to_move = Board.Side.WHITE
	return state


## Embaralha o baralho inteiro, dá três cartas a cada um a partir de quem está à
## esquerda de quem dá, e vira a carta seguinte.
static func _deal(state: MatchState) -> void:
	var count := seats_of(state)
	var deck := _shuffle(state, full_deck())
	var hands: Array[PackedInt32Array] = []
	for _seat in count:
		hands.append(PackedInt32Array())
	var first := next_seat(state, dealer_of(state))
	var at := 0
	for _round in HAND_SIZE:
		for step in count:
			hands[(first + step) % count].append(deck[at])
			at += 1
	for seat in count:
		state.meta[hand_key(seat)] = hands[seat]
	state.meta[VIRA] = deck[at]

	var table := PackedInt32Array()
	table.resize(count)
	table.fill(-1)
	state.meta[TABLE] = table
	state.meta[ROUNDS] = PackedInt32Array()
	state.meta[ROUND_SEATS] = PackedInt32Array()
	state.meta[LEADER] = first
	state.meta[TURN] = first
	state.meta[VALUE] = 1
	state.meta[LAST_RAISER] = -1
	state.meta[PROPOSED] = 0
	state.meta[RAISER] = -1
	state.meta[RESUME] = -1
	state.meta[NO_TRUCO] = 0
	state.meta[PHASE] = Phase.PLAY

	# Mão de onze e mão de ferro.
	#
	# Um time com onze vê as próprias cartas (e as do parceiro) e decide se joga:
	# jogando, a mão vale três; correndo, o outro time leva um. Truco não se pede.
	# Os dois com onze é a mão de ferro: vale um, sem truco, e quem levar fecha.
	var ours := score_of(state, 0) == ELEVEN
	var theirs := score_of(state, 1) == ELEVEN
	if ours and theirs:
		state.meta[NO_TRUCO] = 1
	elif ours or theirs:
		var team := 0 if ours else 1
		state.meta[NO_TRUCO] = 1
		state.meta[VALUE] = ELEVEN_VALUE
		state.meta[PHASE] = Phase.ELEVEN
		# Decide quem do time de onze joga primeiro na mão.
		var seat := first
		while team_of(seat) != team:
			seat = next_seat(state, seat)
		state.meta[TURN] = seat


# --- lances -------------------------------------------------------------------


static func kind_of(move: Move) -> int:
	return move.path[KIND_AT]


static func card_of(move: Move) -> int:
	return move.path[CARD_AT]


static func _move(kind: int, card_code := -1) -> Move:
	var move := Move.new()
	move.path = PackedInt32Array([kind, card_code])
	return move


## O assento da vez pode pedir o próximo valor agora.
static func can_raise(state: MatchState) -> bool:
	if no_truco(state) or winner_team(state) >= 0:
		return false
	var phase := phase_of(state)
	if phase == Phase.PLAY:
		var seat := turn_of(state)
		return team_of(seat) != last_raiser_team(state) and next_value(value_of(state)) > 0
	if phase == Phase.RAISE:
		return next_value(proposed_of(state)) > 0
	return false


func generate_moves(state: MatchState) -> Array[Move]:
	var moves: Array[Move] = []
	match phase_of(state):
		Phase.OVER:
			return moves
		Phase.ELEVEN:
			moves.append(_move(ELEVEN_PLAY))
			moves.append(_move(ELEVEN_RUN))
			return moves
		Phase.RAISE:
			moves.append(_move(ACCEPT))
			if can_raise(state):
				moves.append(_move(RAISE))
			moves.append(_move(RUN))
			return moves

	for card_code in hand_of(state, turn_of(state)):
		moves.append(_move(PLAY, card_code))
	if can_raise(state):
		moves.append(_move(RAISE))
	return moves


## O lance de rede conferido contra a lista legal daqui, caminho inteiro.
func validate(state: MatchState, path: PackedInt32Array) -> Move:
	if path.size() != PATH_SIZE:
		return null
	for move in generate_moves(state):
		if move.path == path:
			return move
	return null


func apply_move(state: MatchState, move: Move) -> void:
	var seat := turn_of(state)
	match kind_of(move):
		PLAY:
			_apply_play(state, seat, card_of(move))
		RAISE:
			_apply_raise(state, seat)
		ACCEPT:
			state.meta[VALUE] = proposed_of(state)
			state.meta[LAST_RAISER] = team_of(raiser_of(state))
			_close_raise(state)
		RUN:
			# Quem pediu leva o que a mão valia antes do pedido.
			var team := team_of(raiser_of(state))
			var worth := value_of(state)
			_close_raise(state)
			_end_hand(state, team, worth, End.RAN)
		ELEVEN_PLAY:
			state.meta[PHASE] = Phase.PLAY
			state.meta[TURN] = leader_of(state)
		ELEVEN_RUN:
			_end_hand(state, 1 - team_of(seat), 1, End.ELEVEN_RAN)
	state.ply += 1
	state.history.append(move.to_dict())


## Pedir, ou aumentar o pedido que está no ar.
##
## Aumentar é aceitar o de antes: a mão passa a valer o que foi pedido, e o
## pedido novo é o degrau seguinte. Quem responde a um aumento é quem tinha pedido
## antes — os dois lados vão trocando a palavra até alguém aceitar ou correr.
static func _apply_raise(state: MatchState, seat: int) -> void:
	if phase_of(state) == Phase.RAISE:
		var previous := raiser_of(state)
		state.meta[VALUE] = proposed_of(state)
		state.meta[PROPOSED] = next_value(proposed_of(state))
		state.meta[RAISER] = seat
		state.meta[TURN] = previous
		return
	state.meta[PHASE] = Phase.RAISE
	state.meta[PROPOSED] = next_value(value_of(state))
	state.meta[RAISER] = seat
	state.meta[RESUME] = seat
	# Responde o adversário seguinte na roda — numa mesa de quatro, o da esquerda
	# de quem pediu.
	state.meta[TURN] = next_seat(state, seat)


static func _close_raise(state: MatchState) -> void:
	state.meta[PHASE] = Phase.PLAY
	state.meta[TURN] = int(state.meta.get(RESUME, turn_of(state)))
	state.meta[PROPOSED] = 0
	state.meta[RAISER] = -1
	state.meta[RESUME] = -1


static func _apply_play(state: MatchState, seat: int, card_code: int) -> void:
	var hand := hand_of(state, seat)
	var at := hand.find(card_code)
	if at < 0:
		return
	hand.remove_at(at)
	state.meta[hand_key(seat)] = hand
	var table := table_of(state)
	table[seat] = card_code
	state.meta[TABLE] = table

	var count := seats_of(state)
	var played := 0
	for each in table:
		if each >= 0:
			played += 1
	if played < count:
		state.meta[TURN] = next_seat(state, seat)
		return
	_close_round(state)


## Fecha a vaza: quem levou, se empatou, e se a mão já está decidida.
static func _close_round(state: MatchState) -> void:
	var table := table_of(state)
	var count := seats_of(state)
	var manilha := manilha_of(state)
	var leader := leader_of(state)

	var best := -1
	var best_seat := -1
	var teams := {}
	# Na ordem em que se jogou: o primeiro a pôr a carta mais forte é quem abre a
	# vaza seguinte, também no empate.
	for step in count:
		var seat := (leader + step) % count
		var power := strength(table[seat], manilha)
		if power > best:
			best = power
			best_seat = seat
			teams = {team_of(seat): true}
		elif power == best:
			teams[team_of(seat)] = true
	var result := TIE if teams.size() > 1 else team_of(best_seat)

	var rounds := rounds_of(state)
	rounds.append(result)
	state.meta[ROUNDS] = rounds
	var takers := round_seats_of(state)
	takers.append(-1 if result == TIE else best_seat)
	state.meta[ROUND_SEATS] = takers
	state.meta[LAST_TRICK] = table.duplicate()
	state.meta[LAST_TRICK_SEAT] = -1 if result == TIE else best_seat
	state.meta[LAST_RESULT] = result

	var fresh := PackedInt32Array()
	fresh.resize(count)
	fresh.fill(-1)
	state.meta[TABLE] = fresh

	var decided := decide(rounds)
	if decided != TIE:
		_end_hand(state, decided, value_of(state), End.PLAYED)
		return
	state.meta[LEADER] = best_seat
	state.meta[TURN] = best_seat


## Quem leva a mão pelas vazas já jogadas: um time, [constant NOBODY] (tudo
## empatado), ou [constant TIE] quando ainda não dá para saber.
##
## - quem faz duas leva;
## - empatou a primeira: leva quem fizer a segunda (ou a terceira, se a segunda
##   também empatar);
## - fez a primeira e empatou a segunda: leva quem fez a primeira;
## - uma para cada e a terceira empatada: leva quem fez a primeira;
## - as três empatadas: ninguém pontua.
static func decide(rounds: PackedInt32Array) -> int:
	var count := rounds.size()
	if count < 2:
		return TIE
	var first := rounds[0]
	var second := rounds[1]
	if first == TIE:
		if second != TIE:
			return second
	elif second == first or second == TIE:
		return first
	if count < 3:
		return TIE
	var third := rounds[2]
	if first == TIE and second == TIE:
		return third if third != TIE else NOBODY
	return third if third != TIE else first


static func _end_hand(state: MatchState, team: int, points: int, reason: int) -> void:
	var scores: PackedInt32Array = state.meta.get(SCORE, PackedInt32Array([0, 0])).duplicate()
	if team == 0 or team == 1:
		scores[team] = mini(scores[team] + points, TARGET)
	state.meta[SCORE] = scores
	state.meta[LAST_HAND] = PackedInt32Array([team, points if team >= 0 else 0, reason])
	state.meta[HAND_NO] = hand_number(state) + 1
	if winner_team(state) >= 0:
		state.meta[PHASE] = Phase.OVER
		state.meta[NO_TRUCO] = 1
		return
	state.meta[DEALER] = next_seat(state, dealer_of(state))
	_deal(state)


# --- fim de partida -----------------------------------------------------------


static func winner_team(state: MatchState) -> int:
	for team in 2:
		if score_of(state, team) >= TARGET:
			return team
	return -1


## O time vencedor, ou -1. É o mesmo papel de `UnoRules.winner`, com time no
## lugar de assento.
func winner(state: MatchState) -> int:
	return winner_team(state)


func outcome(state: MatchState) -> Outcome:
	var team := winner_team(state)
	if team < 0:
		return Outcome.ONGOING
	return Outcome.WHITE_WINS if team == 0 else Outcome.BLACK_WINS


# --- sinais -------------------------------------------------------------------


## Os sinais que um jogador faz ao parceiro, na mesa de quatro: `[emoji, nome]`.
## Viajam pelo índice, então a lista só cresce no fim. Os quatro primeiros são as
## manilhas, da mais forte à mais fraca (o índice é `PAUS - naipe`).
const SIGNALS := [
	["😉", "Zap"],
	["🤨", "Copas"],
	["😏", "Espadilha"],
	["😛", "Pica-fumo"],
	["😬", "Três"],
	["😐", "Nada"],
]
const SIGNAL_THREE := 4
const SIGNAL_NOTHING := 5
## Sem sinal do parceiro nesta mão.
const NO_SIGNAL := -1
## Chance de um adversário pegar o sinal que não era para ele.
const SIGNAL_CATCH := 0.25


## O sinal honesto da mão de `seat`: a manilha mais forte dela, senão um três,
## senão nada.
static func signal_for(state: MatchState, seat: int) -> int:
	var manilha := manilha_of(state)
	var best_suit := -1
	var three := false
	for card_code in hand_of(state, seat):
		if rank_of(card_code) == manilha:
			best_suit = maxi(best_suit, suit_of(card_code))
		elif RANKS[rank_of(card_code)] == "3":
			three = true
	if best_suit >= 0:
		return Suit.PAUS - best_suit
	return SIGNAL_THREE if three else SIGNAL_NOTHING


static func is_signal(id: int) -> bool:
	return id >= 0 and id < SIGNALS.size()


## Quanto o sinal do parceiro vale para o bot: o peso da carta que ele anuncia.
static func signal_weight(id: int) -> float:
	if id >= 0 and id < SIGNAL_THREE:
		return 3.0 + (Suit.PAUS - id) * 0.5
	return 2.2 if id == SIGNAL_THREE else 0.0


# --- bot ----------------------------------------------------------------------


## Quanto uma carta pesa na mão, para o bot decidir se pede, aceita ou corre.
static func card_weight(card_code: int, manilha: int) -> float:
	if rank_of(card_code) == manilha:
		return 3.0 + suit_of(card_code) * 0.5
	match rank_of(card_code):
		9:
			return 2.2
		8:
			return 1.8
		7:
			return 1.3
		6:
			return 0.9
		5:
			return 0.6
		4:
			return 0.4
	return 0.1


## A força de uma mão, do ponto de vista de quem a segura.
static func hand_power(state: MatchState, seat: int) -> float:
	var manilha := manilha_of(state)
	var total := 0.0
	for card_code in hand_of(state, seat):
		total += card_weight(card_code, manilha)
	var team := team_of(seat)
	for result in rounds_of(state):
		if result == team:
			total += 1.6
		elif result != TIE:
			total -= 1.6
	# A carta que já está na mesa e está ganhando a vaza conta também.
	var table := table_of(state)
	var best := _best_on_table(state, table, -1)
	if best["seat"] >= 0 and team_of(best["seat"]) == team:
		total += card_weight(table[best["seat"]], manilha) * 0.6
	return total


## Escolha heurística. Ela só olha o que um jogador de verdade vê: a própria mão,
## a vira, as cartas na mesa, as vazas e o placar. Na mão de onze, também a do
## parceiro — é a regra.
##
## `chance` é um sorteio entre 0 e 1 fornecido por quem chama, e serve para o
## blefe e a hesitação: o bot não pode ser previsível a ponto de "pediu truco =
## tem manilha". Em rede só o aparelho que dirige os bots sorteia, e o que viaja é
## o lance — então o sorteio fora do estado não diverge ninguém.
func best_move(state: MatchState, moves: Array[Move], chance := 0.5, partner_signal := NO_SIGNAL) -> Move:
	if moves.is_empty():
		return null
	var seat := turn_of(state)
	var phase := phase_of(state)

	if phase == Phase.ELEVEN:
		var power := hand_power(state, seat)
		if seats_of(state) == 4:
			var partner := (seat + 2) % 4
			var manilha := manilha_of(state)
			for card_code in hand_of(state, partner):
				power += card_weight(card_code, manilha) * 0.8
			return _find(moves, ELEVEN_PLAY if power >= 4.2 else ELEVEN_RUN)
		return _find(moves, ELEVEN_PLAY if power >= 3.0 else ELEVEN_RUN)

	# O sinal do parceiro conta como a carta que ele anunciou, com o desconto de
	# quem não viu a mão (o mesmo 0,8 da mão de onze).
	var told := signal_weight(partner_signal) * 0.8 if seats_of(state) == 4 else 0.0

	if phase == Phase.RAISE:
		var power := hand_power(state, seat) + told + (chance - 0.5)
		var asked := float(proposed_of(state))
		# Quanto mais a mão vale, mais mão é preciso para aceitar — e muito mais para
		# aumentar: um bot que sobe a aposta com qualquer coisa leva toda mão ao doze.
		var need := 2.2 + asked * 0.22
		if power >= need + 2.0 + asked * 0.2 and _find(moves, RAISE) != null:
			return _find(moves, RAISE)
		# Correr custa pouco quando a mão vale pouco; aceitar sem nada é dar pontos.
		return _find(moves, ACCEPT if power >= need else RUN)

	# Pedir antes de jogar: com mão boa, ou num blefe raro.
	var raise := _find(moves, RAISE)
	if raise != null:
		var power := hand_power(state, seat) + told
		var behind := score_of(state, 1 - team_of(seat)) - score_of(state, team_of(seat))
		var bold := 4.3 + float(value_of(state)) * 0.3 - clampf(behind * 0.08, 0.0, 0.6)
		if power >= bold and chance < 0.75:
			return raise
		# O blefe é só de truco: pedir seis no blefe é dar pontos de presente.
		if value_of(state) == 1 and chance < 0.06:
			return raise

	return _choose_card(state, moves, seat)


func _choose_card(state: MatchState, moves: Array[Move], seat: int) -> Move:
	var manilha := manilha_of(state)
	var cards: Array[Move] = []
	for move in moves:
		if kind_of(move) == PLAY:
			cards.append(move)
	if cards.is_empty():
		return moves[0]
	cards.sort_custom(func(a: Move, b: Move) -> bool:
		return strength(card_of(a), manilha) < strength(card_of(b), manilha)
	)
	var weakest: Move = cards[0]
	var strongest: Move = cards[cards.size() - 1]
	var table := table_of(state)
	var team := team_of(seat)
	var opponents := _best_on_table(state, table, 1 - team)
	var mates := _best_on_table(state, table, team)

	# Abrindo a vaza.
	if opponents["seat"] < 0 and mates["seat"] < 0:
		if rounds_of(state).is_empty() and cards.size() >= 2:
			return cards[cards.size() - 2]
		return strongest

	var to_beat: int = opponents["power"]
	var last := _plays_last(state, seat)
	# O parceiro já está levando: guarda a carta, a não ser que ele esteja por um
	# fio e ainda venha adversário.
	if mates["power"] > to_beat and (last or mates["power"] >= 8):
		return weakest
	for move in cards:
		if strength(card_of(move), manilha) > to_beat:
			return move
	# Não dá para ganhar. Empatar vale quando o time fez a primeira: aí o empate
	# fecha a mão.
	var rounds := rounds_of(state)
	if not rounds.is_empty() and rounds[0] == team:
		for move in cards:
			if strength(card_of(move), manilha) == to_beat:
				return move
	return weakest


## A carta mais forte que `team` tem na mesa nesta vaza (-1 é qualquer time).
static func _best_on_table(state: MatchState, table: PackedInt32Array, team: int) -> Dictionary:
	var manilha := manilha_of(state)
	var best := {"seat": -1, "power": -1}
	for seat in table.size():
		if table[seat] < 0 or (team >= 0 and team_of(seat) != team):
			continue
		var power := strength(table[seat], manilha)
		if power > int(best["power"]):
			best = {"seat": seat, "power": power}
	return best


static func _plays_last(state: MatchState, seat: int) -> bool:
	var table := table_of(state)
	for other in table.size():
		if other != seat and table[other] < 0:
			return false
	return true


static func _find(moves: Array[Move], kind: int) -> Move:
	for move in moves:
		if kind_of(move) == kind:
			return move
	return null


# --- texto --------------------------------------------------------------------


const SUIT_NAMES := ["ouros", "espadas", "copas", "paus"]
## Os símbolos dos naipes, na ordem de `Suit`.
const SUIT_SYMBOLS := ["♦", "♠", "♥", "♣"]


static func card_label(card_code: int) -> String:
	return "%s de %s" % [rank_label(card_code), SUIT_NAMES[suit_of(card_code)]]


static func card_short(card_code: int) -> String:
	return "%s%s" % [rank_label(card_code), SUIT_SYMBOLS[suit_of(card_code)]]


## O apelido das quatro manilhas, que é como a mesa as chama.
static func manilha_name(suit: int) -> String:
	return ["Pica-fumo", "Espadilha", "Copas", "Zap"][clampi(suit, 0, 3)]


func notation(state: MatchState, move: Move) -> String:
	var seat := turn_of(state) + 1
	match kind_of(move):
		PLAY:
			return "%d %s" % [seat, card_short(card_of(move))]
		RAISE:
			var target := proposed_of(state) if phase_of(state) == Phase.RAISE else value_of(state)
			return "%d %s" % [seat, raise_name(next_value(target)).to_lower()]
		ACCEPT:
			return "%d aceita" % seat
		RUN:
			return "%d corre" % seat
		ELEVEN_PLAY:
			return "%d joga a de onze" % seat
		ELEVEN_RUN:
			return "%d corre da de onze" % seat
	return ""


func status_hint(state: MatchState) -> String:
	var team := winner_team(state)
	if team >= 0:
		return "Time %d venceu" % (team + 1)
	match phase_of(state):
		Phase.RAISE:
			return "%s! Aceitar, correr ou aumentar." % raise_name(proposed_of(state))
		Phase.ELEVEN:
			return "Mão de onze: jogar vale %d, correr dá 1." % ELEVEN_VALUE
	return ""


func outcome_text(result: Outcome) -> String:
	match result:
		Outcome.WHITE_WINS:
			return "Time 1 venceu"
		Outcome.BLACK_WINS:
			return "Time 2 venceu"
	return ""
