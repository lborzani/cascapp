extends SceneTree

## A máquina da sinuca: corta bola para a caçapa, não dá falta à toa, responde a
## tempo, e o difícil ganha do fácil.
##
##   godot --headless --path . --script res://tests/pool_bot_probe.gd

const GAMES := 6
const MAX_SHOTS := 300
## O teto do nível é menor que isto; a folga é para a máquina de teste ocupada.
const TOO_SLOW := 1500

var _failures := 0


func _initialize() -> void:
	_test_cuts()
	_test_eight()
	_test_snookered()
	_test_hand()
	_test_abandon()
	_test_tournament()

	if _failures == 0:
		print("OK — a máquina da sinuca joga.")
	else:
		printerr("%d teste(s) falharam." % _failures)
	quit(1 if _failures > 0 else 0)


## Bolas fáceis, retas e com corte: o médio e o difícil encaçapam, com o erro da mão
## e tudo.
func _test_cuts() -> void:
	print("bola fácil")
	var tables := {
		"reta no canto": [Vector2(0.45, 0.45), Vector2(0.25, 0.25)],
		"reta no meio": [Vector2(1.0, 0.55), Vector2(1.0, 0.25)],
		"corte no canto": [Vector2(1.55, 0.6), Vector2(1.8, 0.75)],
		"corte aberto": [Vector2(0.3, 0.55), Vector2(0.2, 0.85)],
	}
	for level: int in [1, 2]:
		for label: String in tables:
			var spots: Array = tables[label]
			var potted := 0
			for at in 5:
				# A outra bola do grupo fica longe: a partida segue depois desta.
				var state := _eight(spots + [Vector2(1.0, 0.9), Vector2(1.3, 0.1)], [0, 1, 8, 12])
				var move := PoolBot.choose(state, level, _rng(at))
				potted += 0 if PoolRules.is_live(PoolBot._outcome(state, move)["table"], 1) else 1
			_check(potted >= 4, "nível %d, %s: %d de 5" % [level, label, potted])


func _test_eight() -> void:
	print("a bola 8")
	var won := 0
	for at in 5:
		var state := _eight([Vector2(0.45, 0.45), Vector2(0.25, 0.25), Vector2(1.6, 0.8)], [0, 8, 12])
		var move := PoolBot.choose(state, 2, _rng(at))
		_check(PoolRules.called_pocket_of(move) == 0, "canta a caçapa que mira")
		won += 1 if PoolRules.winner_of(PoolBot._outcome(state, move)["table"]) == 0 else 0
	_check(won >= 4, "e ganha nela: %d de 5" % won)


## A branca presa atrás das bolas do outro: só uma volta pela tabela não é falta.
## Mesas de partidas de verdade em que quase toda direção (97%) é falta.
func _test_snookered() -> void:
	print("sem reta livre")
	var tables := [
		[[1.531445, 0.048092, 0.999889, 0.52867, 1.107421, 0.299141, 1.389046, 0.169270, 1.525523, 0.507525, 1.110067, 0.775475, 0.69288, 0.598118, 1.972555, 0.056519, 1.561389, 0.5886, 1.442864, 0.244955, 1.678575, 0.753393, 1.846466, 0.11705, 1.87845, 0.871895, 1.478547, 0.092788, 1.688309, 0.404286, 1.191338, 0.426722], [0, 1, 2, 3, 4, 5, 6, 8, 9, 10, 11, 12, 13, 14, 15], 1],
		[[0.616588, 0.567544, 0.057172, 0.97187, 1.046023, 0.030531, 0.962143, 0.037181, 1.974279, 0.95084, 0.994833, 0.949924, 0.028956, 0.055466, 1.965022, 0.043646, 1.56809, 0.927215, 1.801499, 0.045473, 1.955727, 0.954048, 1.974885, 0.057734, 1.497786, 0.956004, 1.367184, 0.754701, 1.953416, 0.958754, 1.949913, 0.964705], [0, 8, 9, 12, 13], 0],
	]
	for table: Array in tables:
		var spots: Array = []
		var kinds: Array = []
		for ball: int in table[1]:
			spots.append(Vector2(table[0][ball * 2], table[0][ball * 2 + 1]))
			kinds.append(ball)
		for level in PoolBot.LEVELS.size():
			var state := _eight(spots, kinds, [1, 0] if table[2] == 1 else [0, 1], table[2])
			var fouls := 0
			for at in 3:
				fouls += 1 if PoolBot._outcome(state, PoolBot.choose(state, level, _rng(at)))["foul"] else 0
			_equals(fouls, 0, "nível %d acha a tabela" % level)


## Com a branca na mão, o difícil a põe onde a bola cai na tacada seguinte.
func _test_hand() -> void:
	print("branca na mão")
	var rules := _rules(PoolRules.Format.EIGHT_BALL)
	var state := _eight([Vector2(1.8, 0.1), Vector2(0.4, 0.3), Vector2(1.0, 0.9), Vector2(1.3, 0.1)], [0, 1, 8, 12])
	state.meta[PoolRules.HAND] = PoolRules.HAND_ANYWHERE
	for level in PoolBot.LEVELS.size():
		var table := state.clone()
		var move := PoolBot.choose(table, level, _rng(1))
		_check(PoolRules.kind_of(move) == PoolRules.PLACE and rules.validate(table, move.path) != null, "nível %d põe num lugar que pode" % level)
		if level == 2:
			rules.apply_move(table, move)
			rules.apply_move(table, PoolBot.choose(table, level, _rng(1)))
			_check(not PoolRules.is_live(table, 1), "e o difícil derruba em seguida")


## Quem sai da partida não espera a conta acabar.
func _test_abandon() -> void:
	print("abandono")
	var state := _rules(PoolRules.Format.KNOCKOUT).initial_state()
	var since := Time.get_ticks_msec()
	PoolBot.choose(state, 2, _rng(1), func() -> bool: return true)
	var took := Time.get_ticks_msec() - since
	_check(took < 300, "a conta larga em %d ms" % took)


## Difícil contra fácil, cada um abrindo metade. Todo lance passa pela mesma porta
## dos da rede, e nenhum é falta quando a mesa tem saída.
func _test_tournament() -> void:
	print("torneio")
	var results: Array = []
	results.resize(GAMES * 2)
	var play := func(index: int) -> void: results[index] = _game(index)
	WorkerThreadPool.wait_for_group_task_completion(
		WorkerThreadPool.add_group_task(play, results.size(), 3, true)
	)
	var wins := 0
	var fouls := 0
	var illegal := 0
	var slowest := 0
	for result: Dictionary in results:
		wins += 1 if result["won"] else 0
		fouls += result["fouls"]
		illegal += result["illegal"]
		slowest = maxi(slowest, result["slowest"])
	_check(wins >= ceili(results.size() * 0.8), "o difícil ganha %d de %d" % [wins, results.size()])
	_equals(illegal, 0, "nenhuma tacada recusada pela regra")
	_check(fouls <= 1, "e faltas, só sem saída (%d)" % fouls)
	_check(slowest < TOO_SLOW, "a mais demorada levou %d ms" % slowest)


func _game(index: int) -> Dictionary:
	var rules := _rules(index % 2)
	var state := rules.initial_state()
	var rng := _rng(100 + index)
	var hard := (index / 2) % 2
	var result := {"won": false, "fouls": 0, "illegal": 0, "slowest": 0}
	for each in MAX_SHOTS:
		var since := Time.get_ticks_msec()
		var move := PoolBot.choose(state, 2 if PoolRules.turn_of(state) == hard else 0, rng)
		result["slowest"] = maxi(result["slowest"], Time.get_ticks_msec() - since)
		if move == null or rules.validate(state, move.path) == null:
			result["illegal"] += 1
			break
		if PoolRules.kind_of(move) == PoolRules.SHOOT and PoolBot._outcome(state, move)["foul"]:
			result["fouls"] += 1
		rules.apply_move(state, move)
		if PoolRules.winner_of(state) != -1:
			break
	result["won"] = PoolRules.winner_of(state) == hard
	return result


# --- utilidades ---------------------------------------------------------------


func _rules(wanted: int) -> PoolRules:
	var rules := PoolRules.new()
	rules.format = wanted
	return rules


func _rng(at: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = at
	return rng


## Uma mesa de Bola 8 armada, com os grupos definidos: a espécie é o número da bola,
## e a primeira é a branca.
func _eight(spots: Array, kinds: Array, groups := [0, 1], turn := 0) -> MatchState:
	var state := _rules(PoolRules.Format.EIGHT_BALL).initial_state()
	var flat := PackedFloat64Array()
	for spot: Vector2 in spots:
		flat.append_array([spot.x, spot.y])
	var live := PackedByteArray()
	live.resize(spots.size())
	live.fill(1)
	state.meta[PoolRules.POS] = flat
	state.meta[PoolRules.LIVE] = live
	state.meta[PoolRules.KIND] = PackedInt32Array(kinds)
	state.meta[PoolRules.TURN] = turn
	state.meta[PoolRules.HAND] = 0
	state.meta[PoolRules.BREAK] = 0
	state.meta[PoolRules.GROUPS] = PackedInt32Array(groups)
	return state


func _check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   %s" % label)
	else:
		_failures += 1
		printerr("  FAIL %s" % label)


func _equals(actual: Variant, expected: Variant, label: String) -> void:
	_check(actual == expected, "%s (esperado %s, obtido %s)" % [label, expected, actual])
