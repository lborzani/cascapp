extends Node

## Regras do truco, sem tela.
##
##   godot --headless --path . res://tests/truco_probe.tscn
##
## O que este arquivo persegue é o que erra em silêncio:
##
## - **a ordem das cartas e a manilha**, que decidem cada vaza;
## - **as vazas empatadas**, onde a regra tem cinco casos e é fácil inverter um;
## - **o truco**, que troca a vez de dono (quem responde não é quem joga) e tem de
##   devolvê-la a quem pediu;
## - **o sorteio**: duas partidas com a mesma semente e os mesmos lances têm de
##   ser a mesma partida, ou a rede diverge sem nada falhar.

const SEED := 20261219

var _failures := 0


func _ready() -> void:
	_probe_deck()
	_probe_strength()
	_probe_decide()
	_probe_deal()
	_probe_round()
	_probe_truco()
	_probe_counter_raise()
	_probe_signals()
	_probe_eleven()
	_probe_iron_hand()
	_probe_clone_isolation()
	_probe_bot_games(2)
	_probe_bot_games(4)

	if _failures == 0:
		print("OK — regras do truco consistentes.")
	else:
		printerr("%d teste(s) falharam." % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _make(seats: int, match_seed := SEED) -> TrucoRules:
	var rules := TrucoRules.new()
	rules.seats = seats
	rules.match_seed = match_seed
	return rules


func _check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   %s" % label)
	else:
		_failures += 1
		printerr("  FALHA %s" % label)


func _find(rules: TrucoRules, state: MatchState, kind: int, card := -1) -> Move:
	for move in rules.generate_moves(state):
		if TrucoRules.kind_of(move) == kind and (card < 0 or TrucoRules.card_of(move) == card):
			return move
	return null


## Uma mesa armada à mão: mãos e vira escolhidas, sem truco no ar.
func _rig(seats: int, hands: Array, vira: int, leader := 0) -> Dictionary:
	var rules := _make(seats)
	var state := rules.initial_state()
	state.meta[TrucoRules.SCORE] = PackedInt32Array([0, 0])
	for seat in seats:
		state.meta[TrucoRules.hand_key(seat)] = PackedInt32Array(hands[seat])
	state.meta[TrucoRules.VIRA] = vira
	state.meta[TrucoRules.LEADER] = leader
	state.meta[TrucoRules.TURN] = leader
	state.meta[TrucoRules.PHASE] = TrucoRules.Phase.PLAY
	state.meta[TrucoRules.NO_TRUCO] = 0
	state.meta[TrucoRules.VALUE] = 1
	return {"rules": rules, "state": state}


func _probe_deck() -> void:
	print("baralho:")
	var deck := TrucoRules.full_deck()
	_check(deck.size() == TrucoRules.DECK_SIZE, "quarenta cartas")
	var seen := {}
	for code in deck:
		seen[code] = true
	_check(seen.size() == TrucoRules.DECK_SIZE, "sem carta repetida")


func _probe_strength() -> void:
	print("força das cartas:")
	var C := TrucoRules
	# Vira 7: a manilha é a dama.
	var vira := C.card(C.Suit.OUROS, 3)
	var manilha := C.manilha_after(vira)
	_check(C.RANKS[manilha] == "Q", "vira 7 faz da dama a manilha")
	var three := C.card(C.Suit.COPAS, 9)
	var weak_manilha := C.card(C.Suit.OUROS, manilha)
	_check(C.strength(weak_manilha, manilha) > C.strength(three, manilha), "a menor manilha vence o 3")
	var zap := C.card(C.Suit.PAUS, manilha)
	var copas := C.card(C.Suit.COPAS, manilha)
	var espadilha := C.card(C.Suit.ESPADAS, manilha)
	_check(
		C.strength(zap, manilha) > C.strength(copas, manilha)
		and C.strength(copas, manilha) > C.strength(espadilha, manilha)
		and C.strength(espadilha, manilha) > C.strength(weak_manilha, manilha),
		"zap > copas > espadilha > pica-fumo"
	)
	_check(
		C.strength(C.card(C.Suit.PAUS, 9), manilha) == C.strength(C.card(C.Suit.OUROS, 9), manilha),
		"dois 3 comuns empatam, o naipe não conta"
	)
	_check(C.RANKS[C.manilha_after(C.card(0, 9))] == "4", "vira 3 faz do 4 a manilha")
	_check(
		C.strength(C.card(0, 8), manilha) > C.strength(C.card(0, 7), manilha)
		and C.strength(C.card(0, 7), manilha) > C.strength(C.card(0, 6), manilha),
		"2 > A > K"
	)


func _probe_decide() -> void:
	print("quem leva a mão:")
	var A := 0
	var B := 1
	var T := TrucoRules.TIE
	var cases := [
		[[A], T, "uma vaza não decide"],
		[[A, A], A, "fez duas, levou"],
		[[A, B], T, "uma para cada: falta a terceira"],
		[[A, B, B], B, "virou na terceira"],
		[[A, B, T], A, "uma para cada e empate: leva quem fez a primeira"],
		[[T, B], B, "empatou a primeira: leva quem fizer a segunda"],
		[[A, T], A, "fez a primeira e empatou a segunda: leva a primeira"],
		[[T, T, A], A, "duas empatadas: a terceira decide"],
		[[T, T, T], TrucoRules.NOBODY, "três empatadas: ninguém pontua"],
	]
	for entry in cases:
		_check(TrucoRules.decide(PackedInt32Array(entry[0])) == entry[1], entry[2])


func _probe_deal() -> void:
	print("distribuição:")
	for seats in TrucoRules.SEAT_CHOICES:
		var state := _make(seats).initial_state()
		var seen := {}
		var ok := true
		for seat in seats:
			var hand := TrucoRules.hand_of(state, seat)
			ok = ok and hand.size() == TrucoRules.HAND_SIZE
			for code in hand:
				seen[code] = true
		seen[TrucoRules.vira_of(state)] = true
		_check(ok and seen.size() == seats * 3 + 1, "%d na mesa: três cartas cada e a vira, todas diferentes" % seats)
		var first := TrucoRules.next_seat(state, TrucoRules.dealer_of(state))
		_check(TrucoRules.turn_of(state) == first, "%d na mesa: começa quem está depois de quem deu" % seats)
	var one := _make(4).initial_state()
	var two := _make(4).initial_state()
	_check(TrucoRules.hand_of(one, 2) == TrucoRules.hand_of(two, 2), "mesma semente, mesmas mãos")
	var other := _make(4, SEED + 7).initial_state()
	_check(TrucoRules.hand_of(one, 0) != TrucoRules.hand_of(other, 0) or TrucoRules.vira_of(one) != TrucoRules.vira_of(other), "outra semente, outra mão")


func _probe_round() -> void:
	print("vaza em duplas:")
	var C := TrucoRules
	# Vira 4 de ouros: manilha 5.
	var rig := _rig(4, [
		[C.card(0, 9), C.card(0, 0), C.card(0, 2)],   # 3 de ouros
		[C.card(1, 9), C.card(1, 0), C.card(1, 2)],   # 3 de espadas
		[C.card(2, 7), C.card(2, 1), C.card(2, 4)],   # A de copas; 5 de copas é manilha
		[C.card(3, 6), C.card(3, 3), C.card(3, 4)],   # K de paus
	], C.card(0, 0), 0)
	var rules: TrucoRules = rig["rules"]
	var state: MatchState = rig["state"]
	for seat in 4:
		rules.apply_move(state, _find(rules, state, C.PLAY, C.hand_of(state, seat)[0]))
	_check(C.rounds_of(state) == PackedInt32Array([C.TIE]), "3 contra 3 de times diferentes: empate")
	_check(C.turn_of(state) == 0, "depois do empate abre quem pôs primeiro a carta mais forte")
	_check(C.last_trick(state).size() == 4 and C.last_trick(state)[1] == C.card(1, 9), "a vaza fechada fica guardada para a tela")
	# Segunda: o 5 de copas é manilha.
	rules.apply_move(state, _find(rules, state, C.PLAY, C.card(0, 0)))
	rules.apply_move(state, _find(rules, state, C.PLAY, C.card(1, 0)))
	rules.apply_move(state, _find(rules, state, C.PLAY, C.card(2, 1)))
	rules.apply_move(state, _find(rules, state, C.PLAY, C.card(3, 3)))
	_check(C.score_of(state, 0) == 1, "empate na primeira e a manilha da segunda: o time da manilha leva")
	_check(C.hand_number(state) == 1, "e a mão seguinte já foi dada")
	_check(C.last_hand(state) == PackedInt32Array([0, 1, C.End.PLAYED]), "o resumo da mão diz quem levou e quanto")

	print("vaza em duplas, parceiros empatados:")
	rig = _rig(4, [
		[C.card(0, 9), C.card(0, 1), C.card(0, 2)],
		[C.card(1, 7), C.card(1, 1), C.card(1, 2)],
		[C.card(2, 9), C.card(2, 1), C.card(2, 2)],
		[C.card(3, 6), C.card(3, 1), C.card(3, 2)],
	], C.card(3, 0), 0)
	rules = rig["rules"]
	state = rig["state"]
	for seat in 4:
		rules.apply_move(state, _find(rules, state, C.PLAY, C.hand_of(state, seat)[0]))
	_check(C.rounds_of(state) == PackedInt32Array([0]), "dois 3 do mesmo time não empatam: o time leva")


func _probe_truco() -> void:
	print("truco:")
	var C := TrucoRules
	var rules := _make(4)
	var state := rules.initial_state()
	var caller := C.turn_of(state)
	var raise := _find(rules, state, C.RAISE)
	_check(raise != null, "quem joga pode pedir truco")
	rules.apply_move(state, raise)
	_check(C.phase_of(state) == C.Phase.RAISE, "o pedido abre a resposta")
	_check(C.turn_of(state) == C.next_seat(state, caller), "responde o adversário seguinte")
	_check(_find(rules, state, C.PLAY) == null, "ninguém joga carta com o truco no ar")
	rules.apply_move(state, _find(rules, state, C.ACCEPT))
	_check(C.value_of(state) == 3 and C.turn_of(state) == caller, "aceito: vale três e a vez volta a quem pediu")
	_check(_find(rules, state, C.RAISE) == null, "quem pediu não pede de novo")
	rules.apply_move(state, _find(rules, state, C.PLAY, C.hand_of(state, caller)[0]))
	_check(_find(rules, state, C.RAISE) != null, "o outro time pode pedir seis")
	rules.apply_move(state, _find(rules, state, C.RAISE))
	_check(C.proposed_of(state) == 6, "o pedido seguinte é seis")
	var hands := C.hand_number(state)
	var team := C.team_of(C.raiser_of(state))
	rules.apply_move(state, _find(rules, state, C.RUN))
	_check(C.score_of(state, team) == 3, "correu do seis: quem pediu leva os três que valia")
	_check(C.hand_number(state) == hands + 1, "e a mão seguinte começa")
	_check(C.last_hand(state)[2] == C.End.RAN, "o resumo diz que correram")


func _probe_signals() -> void:
	print("sinais:")
	var C := TrucoRules
	# Vira 7 de ouros: a manilha é a dama (índice 4).
	var vira := C.card(0, 3)
	var rig := _rig(4, [
		[C.card(0, 9), C.card(0, 8), C.card(0, 7)],   # 3 de ouros, sem manilha
		[C.card(1, 6), C.card(1, 3), C.card(1, 1)],   # nada
		[C.card(0, 4), C.card(2, 0), C.card(2, 2)],   # pica-fumo
		[C.card(3, 4), C.card(2, 4), C.card(3, 0)],   # zap e copas
	], vira, 0)
	var rules: TrucoRules = rig["rules"]
	var state: MatchState = rig["state"]
	_check(C.signal_for(state, 3) == 0, "zap e copas na mão: o sinal é o zap")
	_check(C.signal_for(state, 2) == 3, "só o pica-fumo: o sinal é o pica-fumo")
	_check(C.signal_for(state, 0) == C.SIGNAL_THREE, "sem manilha e com um 3: o sinal é o três")
	_check(C.signal_for(state, 1) == C.SIGNAL_NOTHING, "mão fraca: o sinal é nada")
	_check(C.SIGNALS[0][1] == "Zap" and C.SIGNALS.size() == 6, "seis sinais, o zap primeiro")
	_check(not C.is_signal(-1) and not C.is_signal(6) and C.is_signal(5), "índice fora da lista não é sinal")

	var three_vira := _rig(4, [
		[C.card(3, 9), C.card(0, 0), C.card(0, 1)],
		[C.card(1, 0), C.card(1, 1), C.card(1, 2)],
		[C.card(2, 0), C.card(2, 1), C.card(2, 2)],
		[C.card(3, 0), C.card(3, 1), C.card(3, 2)],
	], C.card(0, 8), 0)
	_check(C.signal_for(three_vira["state"], 0) == 0, "vira 2: o 3 de paus é o zap, não o três")

	# O time 0 pede truco e o assento 1, de mão fraca, responde. O parceiro dele é o 3.
	rules.apply_move(state, _find(rules, state, C.RAISE))
	var moves := rules.generate_moves(state)
	var plain := rules.best_move(state, moves, 0.5)
	_check(C.kind_of(plain) == C.RUN, "mão fraca, sem sinal: corre")
	_check(C.kind_of(rules.best_move(state, moves, 0.5, C.NO_SIGNAL)) == C.RUN, "sem sinal é o mesmo que hoje")
	_check(C.kind_of(rules.best_move(state, moves, 0.5, 0)) == C.ACCEPT, "mão fraca, parceiro com zap: aceita")
	_check(C.kind_of(rules.best_move(state, moves, 0.5, C.SIGNAL_NOTHING)) == C.RUN, "parceiro sem nada: corre")

	var duel := _rig(2, [
		[C.card(0, 9), C.card(0, 8), C.card(0, 7)],
		[C.card(1, 6), C.card(1, 3), C.card(1, 1)],
	], vira, 0)
	var duel_rules: TrucoRules = duel["rules"]
	var duel_state: MatchState = duel["state"]
	duel_rules.apply_move(duel_state, _find(duel_rules, duel_state, C.RAISE))
	var duel_moves := duel_rules.generate_moves(duel_state)
	_check(C.kind_of(duel_rules.best_move(duel_state, duel_moves, 0.5, 0)) == C.RUN, "mano a mano: sinal não conta")


func _probe_counter_raise() -> void:
	print("truco respondido com seis:")
	var C := TrucoRules
	var rules := _make(2)
	var state := rules.initial_state()
	var caller := C.turn_of(state)
	rules.apply_move(state, _find(rules, state, C.RAISE))
	var answerer := C.turn_of(state)
	rules.apply_move(state, _find(rules, state, C.RAISE))
	_check(C.value_of(state) == 3 and C.proposed_of(state) == 6, "aumentar aceita o truco e pede seis")
	_check(C.turn_of(state) == caller, "quem pediu truco responde o seis")
	rules.apply_move(state, _find(rules, state, C.ACCEPT))
	_check(C.value_of(state) == 6 and C.turn_of(state) == caller, "aceito o seis, a vez volta a quem ia jogar")
	_check(_find(rules, state, C.RAISE) != null, "e agora quem pede nove é o time de quem pediu truco")
	rules.apply_move(state, _find(rules, state, C.RAISE))
	rules.apply_move(state, _find(rules, state, C.RAISE))
	_check(C.proposed_of(state) == 12, "nove respondido com doze")
	_check(_find(rules, state, C.RAISE) == null, "depois do doze não há o que pedir")
	rules.apply_move(state, _find(rules, state, C.RUN))
	_check(C.score_of(state, C.team_of(answerer)) == 9, "correu do doze: o outro leva nove")


func _probe_eleven() -> void:
	print("mão de onze:")
	var C := TrucoRules
	var rules := _make(4)
	var state := rules.initial_state()
	state.meta[C.SCORE] = PackedInt32Array([11, 4])
	C._deal(state)
	_check(C.phase_of(state) == C.Phase.ELEVEN, "time com onze decide antes de jogar")
	_check(C.team_of(C.turn_of(state)) == 0, "quem decide é do time de onze")
	var ran := state.clone()
	rules.apply_move(ran, _find(rules, ran, C.ELEVEN_RUN))
	_check(C.score_of(ran, 1) == 5, "correu: o outro time leva um")
	rules.apply_move(state, _find(rules, state, C.ELEVEN_PLAY))
	_check(C.value_of(state) == 3 and C.phase_of(state) == C.Phase.PLAY, "jogou: a mão vale três")
	_check(_find(rules, state, C.RAISE) == null, "e não se pede truco")
	_check(C.turn_of(state) == C.leader_of(state), "começa quem começaria")


func _probe_iron_hand() -> void:
	print("mão de ferro:")
	var C := TrucoRules
	var rules := _make(2)
	var state := rules.initial_state()
	state.meta[C.SCORE] = PackedInt32Array([11, 11])
	C._deal(state)
	_check(C.phase_of(state) == C.Phase.PLAY and C.value_of(state) == 1, "os dois com onze: vale um e se joga direto")
	_check(_find(rules, state, C.RAISE) == null, "sem truco")


func _probe_clone_isolation() -> void:
	print("clone:")
	var C := TrucoRules
	var rules := _make(4)
	var state := rules.initial_state()
	var copy := state.clone()
	var seat := C.turn_of(copy)
	rules.apply_move(copy, _find(rules, copy, C.PLAY, C.hand_of(copy, seat)[0]))
	_check(C.hand_of(state, seat).size() == 3, "jogar na cópia não mexe na mão de verdade")
	_check(C.table_of(state)[seat] == -1, "nem na mesa de verdade")


## Partidas inteiras entre bots: terminam, alguém chega a doze, e repetir o
## histórico do zero dá a mesma partida — que é a reconexão.
func _probe_bot_games(seats: int) -> void:
	print("bots, %d na mesa:" % seats)
	var finished := 0
	var replayed := 0
	var raised := 0
	var longest := 0
	var games := 40
	var chance := RandomNumberGenerator.new()
	chance.seed = SEED
	for game in games:
		var rules := _make(seats, SEED + game * 31)
		var state := rules.initial_state()
		var guard := 0
		while rules.winner(state) < 0 and guard < 2000:
			var moves := rules.generate_moves(state)
			if moves.is_empty():
				break
			var choice := rules.best_move(state, moves, chance.randf())
			if TrucoRules.kind_of(choice) == TrucoRules.RAISE:
				raised += 1
			rules.apply_move(state, choice)
			guard += 1
		longest = maxi(longest, guard)
		if rules.winner(state) >= 0 and TrucoRules.score_of(state, rules.winner(state)) == TrucoRules.TARGET:
			finished += 1
		var again := _make(seats, SEED + game * 31)
		var rebuilt := again.initial_state()
		var same := true
		for data in state.history:
			var move := again.validate(rebuilt, Move.from_dict(data).path)
			if move == null:
				same = false
				break
			again.apply_move(rebuilt, move)
		if same and rebuilt.meta.get(TrucoRules.SCORE) == state.meta.get(TrucoRules.SCORE) \
				and TrucoRules.hand_number(rebuilt) == TrucoRules.hand_number(state):
			replayed += 1
	_check(finished == games, "as %d partidas terminam com alguém em doze (a mais longa: %d lances)" % [games, longest])
	_check(replayed == games, "repetir o histórico devolve a mesma partida")
	_check(raised > 0, "os bots pedem truco (%d pedidos)" % raised)
