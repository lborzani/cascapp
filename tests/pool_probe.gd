extends SceneTree

## As regras e a física da sinuca, sem tela.
##
##   godot --headless --path . --script res://tests/pool_probe.gd
##
## O que se persegue aqui não é o que uma tacada faz — é o que ela **tem** de
## fazer para o resto do app continuar de pé:
##
## - **a mesa para.** Uma simulação que não converge trava a partida dos dois
##   lados, e o teto de passos existe para isso não ser possível;
## - **a mesma tacada dá a mesma mesa.** É a propriedade em que a rede inteira se
##   apoia: o que viaja é a causa, e os dois aparelhos derivam o efeito;
## - **as bolas ficam no pano.** Uma bola atravessando a tabela por erro de passo
##   é o defeito clássico deste tipo de simulação, e ele aparece cedo;
## - **repetir o histórico reconstrói a partida**, que é o que faz a reconexão do
##   app funcionar em sinuca sem uma linha nova.
##
## E os dois formatos discordam no que é uma tacadeira, então quase todo teste
## aqui existe em duas versões: com branca e sem.

const RulesLib := preload("res://core/pool_rules.gd")

var _failures := 0


func _initialize() -> void:
	_test_rack()
	_test_settles()
	_test_stays_on_cloth()
	_test_deterministic()
	_test_regression()
	_test_pocket()
	_test_contact()
	_test_jaws()
	_test_knockout()
	_test_eight_ball()
	_test_replay()
	_test_spin()
	_test_trophies()
	_test_bot()

	if _failures == 0:
		print("OK — sinuca consistente.")
	else:
		printerr("%d teste(s) falharam." % _failures)
	quit(1 if _failures > 0 else 0)


func _test_rack() -> void:
	print("mesa montada")
	var knockout := _rules(PoolRules.Format.KNOCKOUT).initial_state()
	_equals(
		PoolRules.ball_count(knockout), PoolRules.KNOCKOUT_PER_GROUP * 2,
		"o mata-mata é cinco contra cinco, e mais nada"
	)
	_check(not PoolRules.has_cue_ball(knockout), "sem tacadeira")
	_equals(PoolRules.cue_ball(knockout), -1, "e sem branca nenhuma")
	_equals(PoolRules.balls_left(knockout, 0), 5, "cinco de uma cor")
	_equals(PoolRules.balls_left(knockout, 1), 5, "cinco da outra")
	_equals(PoolRules.group_of(0), 0, "o assento 0 joga com as primeiras")
	_equals(PoolRules.group_of(1), 1, "e o assento 1 com as outras")

	# Quem taca escolhe entre as **próprias**, e são cinco desde a primeira vez.
	_equals(PoolRules.shootable(knockout).size(), 5, "e ele escolhe entre cinco")
	_check(
		PoolRules.can_shoot_with(knockout, 0, 0) and not PoolRules.can_shoot_with(knockout, 0, 5),
		"nunca com uma do adversário"
	)

	var eight := _rules(PoolRules.Format.EIGHT_BALL).initial_state()
	_equals(PoolRules.ball_count(eight), 16, "a Bola 8 tem branca e quinze")
	_check(PoolRules.has_cue_ball(eight), "com tacadeira")
	_equals(PoolRules.shootable(eight), PackedInt32Array([0]), "e só ela taca")
	var numbers := PackedInt32Array()
	for ball in 16:
		numbers.append(PoolRules.kind_of_ball(eight, ball))
	_equals(numbers, PackedInt32Array(range(16)), "o índice de cada bola é o número dela")
	_equals(PoolRules.position_of(eight, 1), PoolRules.FOOT_SPOT, "a 1 na ponta, na marca do pé")
	var middle := PoolRules.FOOT_SPOT + Vector2(PoolRules.BALL_RADIUS * 2.02 * 0.866 * 2.0, 0.0)
	_check(PoolRules.position_of(eight, 8).distance_to(middle) < 0.000001, "a 8 no meio do triângulo")
	var back := [PoolRules.position_of(eight, 6), PoolRules.position_of(eight, 15)]
	_check(
		absf(back[0].x - back[1].x) < 0.000001 and absf(back[0].y - back[1].y) > 0.2,
		"uma lisa e uma listrada nos cantos de trás"
	)
	_check(PoolRules.ball_in_hand(eight), "a quebra começa com a branca na mão")
	_check(not PoolRules.can_place(eight, Vector2(PoolRules.HEAD_STRING + 0.1, 0.5)), "mas só atrás da linha")
	_check(PoolRules.can_place(eight, Vector2(PoolRules.HEAD_STRING - 0.1, 0.3)), "atrás dela, sim")
	_equals(PoolRules.seat_group(eight, 0), -1, "e a mesa nasce aberta")

	# Nenhuma bola nasce em cima de outra nem dentro de uma caçapa: as duas coisas
	# explodem no primeiro passo da simulação.
	for wanted in [knockout, eight]:
		var bad := ""
		for a in PoolRules.ball_count(wanted):
			for b in range(a + 1, PoolRules.ball_count(wanted)):
				var apart := PoolRules.position_of(wanted, a).distance_to(
					PoolRules.position_of(wanted, b)
				)
				if apart < PoolRules.BALL_RADIUS * 1.99:
					bad = "bolas %d e %d a %.3f" % [a, b, apart]
			for pocket: Vector2 in PoolRules.POCKETS:
				if PoolRules.position_of(wanted, a).distance_to(pocket) < PoolRules.POCKET_RADIUS:
					bad = "bola %d nasce dentro de uma caçapa" % a
		_check(bad.is_empty(), "nenhuma bola nasce em cima de outra nem no buraco (%s)" % [
			"ok" if bad.is_empty() else bad
		])


## A mesa para, e para dentro do teto de passos.
func _test_settles() -> void:
	print("a mesa para")
	var rules := _rules(PoolRules.Format.KNOCKOUT)
	var state := rules.initial_state()
	rules.apply_move(state, PoolRules.shot(0, Vector2.RIGHT, 1.0))
	_check(true, "a tacada mais forte da mesa termina")
	_equals(state.ply, 1, "e conta como um lance")


func _test_stays_on_cloth() -> void:
	print("as bolas ficam no pano")
	var rules := _rules(PoolRules.Format.KNOCKOUT)
	var state := rules.initial_state()
	for angle in 14:
		if PoolRules.winner_of(state) >= 0:
			break
		var mine := PoolRules.shootable(state)
		if mine.is_empty():
			break
		var direction := Vector2(cos(float(angle) * 0.52), sin(float(angle) * 0.52))
		rules.apply_move(state, PoolRules.shot(mine[angle % mine.size()], direction, 1.0))

	var escaped := ""
	for ball in PoolRules.ball_count(state):
		if not PoolRules.is_live(state, ball):
			continue
		var spot := PoolRules.position_of(state, ball)
		if (
			spot.x < PoolRules.BALL_RADIUS - 0.001
			or spot.x > PoolRules.TABLE_WIDTH - PoolRules.BALL_RADIUS + 0.001
			or spot.y < PoolRules.BALL_RADIUS - 0.001
			or spot.y > PoolRules.TABLE_HEIGHT - PoolRules.BALL_RADIUS + 0.001
		):
			escaped = "bola %d em %s" % [ball, spot]
	_check(escaped.is_empty(), "nenhuma atravessou a tabela (%s)" % [
		"ok" if escaped.is_empty() else escaped
	])


## A mesma tacada na mesma mesa dá a mesma mesa. É a propriedade em que a rede
## inteira se apoia — o que viaja é a causa.
func _test_deterministic() -> void:
	print("a mesma tacada dá a mesma mesa")
	var rules := _rules(PoolRules.Format.KNOCKOUT)
	var first := rules.initial_state()
	var second := rules.initial_state()
	var move := PoolRules.shot(1, Vector2(0.97, 0.21), 0.85)
	rules.apply_move(first, move)
	rules.apply_move(second, move)

	var same := true
	for ball in PoolRules.ball_count(first):
		if PoolRules.position_of(first, ball) != PoolRules.position_of(second, ball):
			same = false
		if PoolRules.is_live(first, ball) != PoolRules.is_live(second, ball):
			same = false
	_check(same, "as dez bolas param no mesmo lugar, bit a bit")

	# E uma tacada um milésimo diferente **não** dá a mesma mesa: se desse, a
	# quantização estaria grossa demais para o jogo ter mira.
	var nudged := rules.initial_state()
	var other := Move.new()
	other.path = move.path.duplicate()
	other.path[3] += 40
	rules.apply_move(nudged, other)
	var differs := false
	for ball in PoolRules.ball_count(first):
		if PoolRules.position_of(first, ball) != PoolRules.position_of(nudged, ball):
			differs = true
	_check(differs, "e uma mira diferente dá uma mesa diferente")


## A física gravada bit a bit: doze tacadas sem efeito dão sempre a mesma mesa.
## É o que pega uma mudança na simulação que ninguém pediu — e duas versões com
## física diferente não jogam juntas em rede.
##
## O resumo é o SHA-256 das posições e de quem está vivo depois de cada tacada.
## Se ele mudar de propósito (a física mudou), regrave rodando a suíte e copiando
## o valor impresso no FAIL.
## Regravado quando `MAX_SPEED` foi de 6 para 8, e na sinuca v2 (contato no
## instante certo, rolagem natural e quinas nas bocas), e na bola maior (raio 0,031).
const REGRESSION_KNOCKOUT := "2a7713dafb5f481e0039ad57d8f7231d3034526a052d736fa881c69151b0c248"
const REGRESSION_EIGHT := "ab4c8cebe8e2c00d0d8662ae42bffd89faa51c00f2bf099a0f306701f1fc1c74"


func _test_regression() -> void:
	print("a física é a gravada")
	for format: int in [PoolRules.Format.KNOCKOUT, PoolRules.Format.EIGHT_BALL]:
		var rules := _rules(format)
		var state := rules.initial_state()
		var trail := PackedByteArray()
		for angle in 12:
			if PoolRules.winner_of(state) >= 0:
				break
			var moves := rules.generate_moves(state)
			if PoolRules.ball_in_hand(state):
				rules.apply_move(state, moves[0])
			else:
				var mine := PoolRules.shootable(state)
				# Sem cos e sin: a CI roda em outra libm, e o resumo tem de bater lá também.
				var direction := Vector2(float(3 - angle % 7) + 0.25, float(angle % 5 - 2) + 0.5)
				rules.apply_move(state, PoolRules.shot(mine[angle % mine.size()], direction, 0.4 + 0.05 * float(angle)))
			trail.append_array(PackedFloat64Array(state.meta[PoolRules.POS]).to_byte_array())
			trail.append_array(PackedByteArray(state.meta[PoolRules.LIVE]))
		var digest := trail.hex_encode().sha256_text()
		var wanted := REGRESSION_KNOCKOUT if format == PoolRules.Format.KNOCKOUT else REGRESSION_EIGHT
		_equals(digest, wanted, "formato %d igual ao gravado" % format)

func _test_pocket() -> void:
	print("caçapa")
	var rules := _rules(PoolRules.Format.KNOCKOUT)
	# A bola do adversário alinhada com a caçapa do meio de cima, e uma nossa em
	# coluna com ela. Mesa armada à mão: uma tacada de saída não garante nada.
	var state := _rig(rules, [Vector2(1.0, 0.33), Vector2(1.0, 0.25)], [0, 1])
	rules.apply_move(state, PoolRules.shot(0, Vector2.UP, 0.6))
	_check(not PoolRules.is_live(state, 1), "a bola alinhada com a boca entra")
	_equals(PoolRules.winner_of(state), 0, "e limpar o grupo do outro ganha a partida")

	# Bater em nada é falta: sem isso, tacar para o vazio seria uma forma grátis de
	# passar a vez com a mesa arrumada.
	var whiff := _rig(rules, [Vector2(1.0, 0.5), Vector2(0.2, 0.9)], [0, 1])
	rules.apply_move(whiff, PoolRules.shot(0, Vector2.RIGHT, 0.35))
	_equals(PoolRules.turn_of(whiff), 1, "tacada que não acerta ninguém passa a vez")


## A mira e a física concordam no corte, em qualquer força.
##
## A bola fantasma promete que a bola atingida sai pela linha dos centros no
## instante do contato. Isso só é verdade se a simulação encontra **esse**
## instante: detectar a batida com as bolas já encavaladas tira a normal do lugar
## errado, e o erro cresce com a velocidade (na força cheia a bola anda 0,033 por
## passo, mais da metade do diâmetro).
func _test_contact() -> void:
	print("o corte vai para onde a mira mostra")
	var rules := _rules(PoolRules.Format.EIGHT_BALL)
	var worst := 0.0
	var worst_case := ""
	for degrees: float in [0.0, 15.0, 30.0, 45.0, 60.0, 70.0]:
		var cut := deg_to_rad(degrees)
		var lateral := PoolRules.BALL_RADIUS * 2.0 * sin(cut)
		for speed: float in [1.5, 4.5, PoolRules.MAX_SPEED]:
			var state := _rig(rules, [Vector2(0.4, 0.5), Vector2(1.0, 0.5 + lateral)], [0, 1])
			var spots: Array[PackedFloat64Array] = []
			var live: Array[PackedByteArray] = []
			PoolRules.simulate(state, 0, Vector2(speed, 0.0), Vector2.ZERO, 1, spots, live)
			var start := -1
			for frame in spots.size():
				if absf(spots[frame][2] - 1.0) > 0.000001 or absf(spots[frame][3] - 0.5 - lateral) > 0.000001:
					start = frame
					break
			if start < 0 or start + 12 >= spots.size():
				worst = 180.0
				worst_case = "%.0f° a %.1f: a bola não andou" % [degrees, speed]
				continue
			var a := Vector2(spots[start + 2][2], spots[start + 2][3])
			var b := Vector2(spots[start + 12][2], spots[start + 12][3])
			var error := rad_to_deg(absf((b - a).angle() - cut))
			if error > worst:
				worst = error
				worst_case = "%.0f° a %.1f" % [degrees, speed]
	_check(worst < 1.0, "erro máximo de %.2f° (pior: %s)" % [worst, worst_case])

	# A branca sai pela tangente, a 90° da linha dos centros, como a linha curta da
	# mira promete. De perto (sem rolagem ainda), em corte de 20° a 60°.
	var worst_cue := 0.0
	for degrees: float in [20.0, 40.0, 60.0]:
		var cut := deg_to_rad(degrees)
		var lateral := PoolRules.BALL_RADIUS * 2.0 * sin(cut)
		var near := 1.0 - PoolRules.BALL_RADIUS * 2.0 * cos(cut) - 0.02
		var state := _rig(rules, [Vector2(near, 0.5), Vector2(1.0, 0.5 + lateral)], [0, 1])
		var spots: Array[PackedFloat64Array] = []
		var live: Array[PackedByteArray] = []
		PoolRules.simulate(state, 0, Vector2(3.0, 0.0), Vector2.ZERO, 1, spots, live)
		var start := -1
		for frame in spots.size():
			if absf(spots[frame][2] - 1.0) > 0.000001:
				start = frame
				break
		if start < 0:
			worst_cue = 180.0
			continue
		var a := Vector2(spots[start + 1][0], spots[start + 1][1])
		var b := Vector2(spots[start + 6][0], spots[start + 6][1])
		# A tangente mais o pouco que a batida guarda ao longo da linha dos centros,
		# a mesma conta da linha curta da mira.
		var normal := Vector2(cos(cut), sin(cut))
		var side := Vector2(1.0, 0.0) - normal * cos(cut)
		var expected := (side + normal * cos(cut) * (1.0 - PoolRules.BALL_KEEP)).angle()
		worst_cue = maxf(worst_cue, rad_to_deg(absf((b - a).angle() - expected)))
	_check(worst_cue < 2.0, "a branca sai pela tangente (erro máximo %.2f°)" % worst_cue)


## A boca da caçapa tem a borracha chanfrada dos dois lados, como a mesa
## desenhada (`art/pool/build_pool.py`). A bola que erra a boca bate na quina e
## volta para o pano; ela não entra na madeira.
func _test_jaws() -> void:
	print("boca da caçapa")
	# Mata-mata: sem branca, a bola que cai não volta para a marca.
	var rules := _rules(PoolRules.Format.KNOCKOUT)

	# Descendo reto, um pouco à esquerda da quina da borracha de cima perto do
	# canto: fora do círculo de captura, e sem borracha nenhuma hoje no caminho.
	var knuckle := _rig(rules, [Vector2(PoolRules.POCKET_RADIUS + PoolRules.BALL_RADIUS * 0.63, 0.4), Vector2(1.5, 0.8)], [0, 1])
	var spots: Array[PackedFloat64Array] = []
	var live: Array[PackedByteArray] = []
	PoolRules.simulate(knuckle, 0, Vector2(0.0, -2.0), Vector2.ZERO, 1, spots, live)
	var lowest := 1.0
	for frame in spots:
		lowest = minf(lowest, frame[1])
	_check(PoolRules.is_live(knuckle, 0), "a bola que bate na quina não cai")
	_check(lowest > 0.0, "e o centro dela não passa da linha da borracha (menor y %.3f)" % lowest)

	# Pelo meio do corredor do canto: entra.
	var straight := _rig(rules, [Vector2(0.4, 0.4), Vector2(1.5, 0.8)], [0, 1])
	PoolRules.simulate(straight, 0, Vector2(-2.0, -2.0))
	_check(not PoolRules.is_live(straight, 0), "pelo meio do corredor ela entra")

	# Muitas tacadas fortes em todas as direções: bola viva nunca fica na madeira.
	# Ela pode ficar pendurada na boca, e só ali. Um passo encostando na borracha
	# é permitido: uma batida entre bolas pode empurrar uma delas contra a tabela,
	# e a tabela a põe de volta no passo seguinte.
	var spread := _rules(PoolRules.Format.KNOCKOUT)
	var outside := ""
	for turn in 40:
		var table := spread.initial_state()
		var direction := Vector2(float(turn % 9) - 4.0 + 0.3, float(turn % 7) - 3.0 + 0.2)
		var trail: Array[PackedFloat64Array] = []
		var alive: Array[PackedByteArray] = []
		PoolRules.simulate(table, turn % 10, direction.normalized() * PoolRules.MAX_SPEED, Vector2.ZERO, 1, trail, alive)
		var streak := PackedInt32Array()
		streak.resize(PoolRules.ball_count(table))
		for frame in trail.size():
			for ball in PoolRules.ball_count(table):
				var spot := Vector2(trail[frame][ball * 2], trail[frame][ball * 2 + 1])
				if alive[frame][ball] == 0 or _on_cloth_or_mouth(spot):
					streak[ball] = 0
					continue
				streak[ball] += 1
				if streak[ball] > 1:
					outside = "tacada %d, bola %d em %s" % [turn, ball, spot]
	_check(outside.is_empty(), "nenhuma bola viva na madeira (%s)" % ["ok" if outside.is_empty() else outside])

	# Os eventos da fita, que a tela transforma em som: a batida reta que manda a
	# outra na caçapa do meio dá uma batida entre bolas e uma caçapa; a bola que
	# volta da tabela dá uma tabela.
	var kinds := func(spots_at: Array, shot_from: int, velocity: Vector2) -> Array:
		var table := _rig(rules, spots_at, [0, 1])
		var events := PackedFloat64Array()
		var frames: Array[PackedFloat64Array] = []
		var alive: Array[PackedByteArray] = []
		PoolRules.simulate(table, shot_from, velocity, Vector2.ZERO, 0, frames, alive, events)
		var seen := []
		for at in range(0, events.size(), PoolRules.EVENT_SIZE):
			seen.append(int(events[at + 1]))
		return seen
	var pot: Array = kinds.call([Vector2(1.0, 0.33), Vector2(1.0, 0.25)], 0, Vector2(0.0, -4.0))
	_check(pot.has(PoolRules.EVENT_BALL) and pot.has(PoolRules.EVENT_POCKET), "batida e caçapa viram eventos (%s)" % [pot])
	var rail: Array = kinds.call([Vector2(1.6, 0.5), Vector2(0.3, 0.9)], 0, Vector2(2.0, 0.0))
	_check(rail == [PoolRules.EVENT_CUSHION], "a tabela vira um evento só (%s)" % [rail])


## No pano, ou na boca sem encostar na borracha: a bola pode passar da linha da
## tabela só entre as quinas, sem invadir nenhuma face delas.
func _on_cloth_or_mouth(spot: Vector2) -> bool:
	var r := PoolRules.BALL_RADIUS
	var slack := 0.0005
	if (
		spot.x >= r - slack and spot.x <= PoolRules.TABLE_WIDTH - r + slack
		and spot.y >= r - slack and spot.y <= PoolRules.TABLE_HEIGHT - r + slack
	):
		return true
	for index in PoolRules.POCKETS.size():
		var pocket: Vector2 = PoolRules.POCKETS[index]
		if spot.distance_to(pocket) >= PoolRules.POCKET_RADIUS + r:
			continue
		var segments: PackedFloat64Array = PoolRules._JAWS[index]
		for at in range(0, segments.size(), 6):
			var a := Vector2(segments[at], segments[at + 1])
			var e := Vector2(segments[at + 2], segments[at + 3]) - a
			var c := spot - a
			var t := c.dot(e) / e.length_squared()
			if t > 0.0 and t < 1.0:
				if c.dot(Vector2(segments[at + 4], segments[at + 5])) < r - slack:
					return false
			elif t <= 0.0 and c.length() < r - slack:
				return false
		return true
	return false


func _test_knockout() -> void:
	print("mata-mata")
	var rules := _rules(PoolRules.Format.KNOCKOUT)

	# Bater primeiro numa bola **sua** é falta: sem isso, empurrar as próprias para
	# perto das caçapas seria uma tacada grátis.
	var wrong := _rig(
		rules,
		[Vector2(0.3, 0.5), Vector2(0.9, 0.5), Vector2(1.6, 0.5)],
		[0, 0, 1]
	)
	rules.apply_move(wrong, PoolRules.shot(0, Vector2.RIGHT, 0.7))
	_equals(PoolRules.turn_of(wrong), 1, "bater primeiro na própria cor passa a vez")

	# Encaçapar uma bola **sua** é um tiro no pé: ela sai do jogo e aproxima o
	# adversário do fim. A regra não precisa dizer nada além disso.
	var own := _rig(rules, [Vector2(1.0, 0.25), Vector2(0.4, 0.5)], [0, 1])
	rules.apply_move(own, PoolRules.shot(0, Vector2.UP, 0.6))
	_check(not PoolRules.is_live(own, 0), "a bola própria encaçapada sai do jogo")
	_equals(PoolRules.winner_of(own), 1, "e ficar sem bolas é perder")

	# Continua tacando quem matou uma do adversário.
	var again := _rig(
		rules, [Vector2(1.0, 0.33), Vector2(1.0, 0.25), Vector2(0.3, 0.8)], [0, 1, 1]
	)
	rules.apply_move(again, PoolRules.shot(0, Vector2.UP, 0.6))
	_check(not PoolRules.is_live(again, 1), "a do adversário entrou")
	_equals(PoolRules.turn_of(again), 0, "e quem matou taca de novo")
	_equals(PoolRules.winner_of(again), -1, "com a partida ainda de pé")


func _test_eight_ball() -> void:
	print("bola 8")
	var rules := _rules(PoolRules.Format.EIGHT_BALL)
	var up_pocket := 1  # a caçapa do meio de cima, em (1,0; -0,012)

	# Mesa aberta: a primeira bola encaçapada sem falta decide o grupo.
	var open := _rig(rules, [Vector2(1.0, 0.33), Vector2(1.0, 0.25), Vector2(0.3, 0.8), Vector2(1.6, 0.8)], [0, 3, 10, 8])
	_check(PoolRules.legal_targets(open, 0).has(1) and PoolRules.legal_targets(open, 0).has(2), "mesa aberta: lisa ou listrada")
	_check(not PoolRules.legal_targets(open, 0).has(3), "mas nunca a 8 primeiro")
	rules.apply_move(open, PoolRules.shot(0, Vector2.UP, 0.6))
	_equals(PoolRules.seat_group(open, 0), PoolRules.SOLIDS, "encaçapou a 3: fica com as lisas")
	_equals(PoolRules.seat_group(open, 1), PoolRules.STRIPES, "e o outro com as listradas")
	_equals(PoolRules.turn_of(open), 0, "e taca de novo")
	_equals(PoolRules.trophies(open, 0), PackedInt32Array([1]), "a 3 vai para o placar dele")

	# Primeiro toque numa bola do outro grupo: falta, branca na mão em qualquer lugar.
	var wrong := _rig(rules, [Vector2(1.0, 0.5), Vector2(1.4, 0.5), Vector2(0.3, 0.8), Vector2(1.6, 0.2)], [0, 10, 2, 8], [PoolRules.SOLIDS, PoolRules.STRIPES])
	rules.apply_move(wrong, PoolRules.shot(0, Vector2.RIGHT, 0.5))
	_equals(PoolRules.turn_of(wrong), 1, "bater primeiro na do outro passa a vez")
	_equals(int(wrong.meta[PoolRules.HAND]), PoolRules.HAND_ANYWHERE, "com a branca na mão")
	_check(PoolRules.can_place(wrong, Vector2(1.8, 0.9)), "em qualquer lugar da mesa")

	# A 8 primeiro com a mesa aberta é falta.
	var early_touch := _rig(rules, [Vector2(1.0, 0.5), Vector2(1.4, 0.5), Vector2(0.3, 0.8)], [0, 8, 2])
	rules.apply_move(early_touch, PoolRules.shot(0, Vector2.RIGHT, 0.4))
	_equals(PoolRules.turn_of(early_touch), 1, "bater primeiro na 8 com a mesa aberta é falta")
	_check(PoolRules.ball_in_hand(early_touch), "e dá a branca na mão")

	# Não bater em nada é falta.
	var whiff := _rig(rules, [Vector2(1.0, 0.5), Vector2(0.2, 0.9), Vector2(1.8, 0.1)], [0, 2, 8])
	rules.apply_move(whiff, PoolRules.shot(0, Vector2.DOWN, 0.3))
	_check(PoolRules.ball_in_hand(whiff) and PoolRules.turn_of(whiff) == 1, "não bater em nada é falta")

	# A branca na caçapa é falta, e ela volta para a mesa.
	var scratch := _rig(rules, [Vector2(1.0, 0.25), Vector2(0.3, 0.8), Vector2(1.6, 0.8)], [0, 2, 8])
	rules.apply_move(scratch, PoolRules.shot(0, Vector2.UP, 0.6))
	_check(PoolRules.is_live(scratch, 0), "a branca volta para a mesa")
	_check(PoolRules.ball_in_hand(scratch) and PoolRules.turn_of(scratch) == 1, "e a falta dá a mão ao outro")

	# A 8 antes da hora perde.
	var early := _rig(rules, [Vector2(1.0, 0.33), Vector2(1.0, 0.25), Vector2(0.3, 0.8)], [0, 8, 3], [PoolRules.SOLIDS, PoolRules.STRIPES])
	rules.apply_move(early, PoolRules.shot(0, Vector2.UP, 0.6))
	_equals(PoolRules.winner_of(early), 1, "a 8 antes de limpar o grupo perde")

	# Na 8: só com a caçapa cantada; na cantada ganha, em outra perde.
	var spots := [Vector2(1.0, 0.33), Vector2(1.0, 0.25), Vector2(0.3, 0.8)]
	var kinds := [0, 8, 10]
	var groups := [PoolRules.SOLIDS, PoolRules.STRIPES]
	var called := _rig(rules, spots, kinds, groups)
	_check(PoolRules.needs_call(called), "com as lisas limpas, a vez é da 8")
	_equals(PoolRules.legal_targets(called, 0), PackedInt32Array([1]), "e só ela vale o primeiro toque")
	_check(rules.validate(called, PoolRules.shot(0, Vector2.UP, 0.6).path) == null, "tacar a 8 sem cantar não vale")
	rules.apply_move(called, PoolRules.shot(0, Vector2.UP, 0.6, Vector2.ZERO, up_pocket))
	_equals(PoolRules.winner_of(called), 0, "a 8 na caçapa cantada ganha")
	var elsewhere := _rig(rules, spots, kinds, groups)
	rules.apply_move(elsewhere, PoolRules.shot(0, Vector2.UP, 0.6, Vector2.ZERO, 0))
	_equals(PoolRules.winner_of(elsewhere), 1, "em outra caçapa perde")

	# A 8 junto com uma falta perde, mesmo na cantada (a regra, sem depender de
	# a física levar a branca junto).
	var fouled := _rig(rules, spots, kinds, groups)
	PoolRules._score_eight(fouled, 0, {"potted": PackedInt32Array([1]), "pockets": PackedInt32Array([up_pocket])}, true, true, false, up_pocket)
	_equals(PoolRules.winner_of(fouled), 1, "a 8 com falta perde")

	# A 8 na quebra volta para a mesa, perto da marca do pé.
	var broken := rules.initial_state()
	var live := PackedByteArray(broken.meta[PoolRules.LIVE])
	live[8] = 0
	broken.meta[PoolRules.LIVE] = live
	PoolRules._score_eight(broken, 0, {"potted": PackedInt32Array([8]), "pockets": PackedInt32Array([2])}, false, false, true, -1)
	_check(PoolRules.is_live(broken, 8), "a 8 na quebra volta")
	_equals(PoolRules.winner_of(broken), -1, "e não decide nada")
	_check(absf(PoolRules.position_of(broken, 8).y - PoolRules.FOOT_SPOT.y) < 0.000001, "na linha da marca do pé")

	# A quebra de verdade: pôr a branca, quebrar, e a partida segue.
	var table := rules.initial_state()
	rules.apply_move(table, PoolRules.placement(Vector2(PoolRules.HEAD_STRING - 0.05, 0.5)))
	_check(not PoolRules.ball_in_hand(table) and PoolRules.is_breaking(table), "posta a branca, é a quebra")
	var start := Time.get_ticks_msec()
	rules.apply_move(table, PoolRules.shot(0, Vector2.RIGHT, 1.0))
	var took := Time.get_ticks_msec() - start
	_check(not PoolRules.is_breaking(table) and PoolRules.winner_of(table) == -1, "a quebra sai e a partida segue")
	_check(took < 500, "a quebra com 16 bolas simula em %d ms" % took)

	# O bot joga a Bola 8 sem falta quando há tacada legal, e canta a caçapa na 8.
	var bot := _rig(rules, [Vector2(1.0, 0.33), Vector2(1.0, 0.25), Vector2(0.3, 0.8)], [0, 8, 10], groups)
	var move := rules.best_move(bot, rules.generate_moves(bot))
	_check(move != null and rules.validate(bot, move.path) != null, "o bot na 8 manda um lance legal")
	_equals(PoolRules.called_pocket_of(move), up_pocket, "cantando a caçapa em que a 8 cai")


## Repetir o histórico reconstrói a partida. É o que faz a reconexão da sinuca ser
## a mesma dos outros jogos — e ela só funciona porque o lance é a **causa**.
func _test_replay() -> void:
	print("replay do histórico")
	for wanted: int in [PoolRules.Format.KNOCKOUT, PoolRules.Format.EIGHT_BALL]:
		var rules := _rules(wanted)
		var played := rules.initial_state()
		for _each in 6:
			if PoolRules.winner_of(played) >= 0:
				break
			var move := rules.best_move(played, rules.generate_moves(played))
			if move == null:
				break
			rules.apply_move(played, move)

		var rebuilt := rules.initial_state()
		var ok := true
		for entry: Dictionary in played.history:
			var move := rules.validate(rebuilt, PackedInt32Array(entry.get("p", [])))
			if move == null:
				ok = false
				break
			rules.apply_move(rebuilt, move)
		_check(ok, "cada lance do histórico ainda é legal na reconstrução")
		if not ok:
			continue

		var same := true
		for ball in PoolRules.ball_count(played):
			if PoolRules.position_of(played, ball) != PoolRules.position_of(rebuilt, ball):
				same = false
		_check(same, "e a mesa reconstruída é a mesma, bola por bola")
		_equals(PoolRules.turn_of(rebuilt), PoolRules.turn_of(played), "com a mesma vez")


## O efeito faz o que o nome diz, e continua determinístico.
func _test_spin() -> void:
	print("efeito")
	var rules := _rules(PoolRules.Format.EIGHT_BALL)

	# Batida reta e cheia: a branca em (0,5; 0,5), a vermelha um palmo à frente.
	# Sem efeito a branca para quase no ponto de contato; com draw ela volta, com
	# follow ela segue.
	var straight := func(spin: Vector2, start := 0.5) -> float:
		var state := _rig(rules, [Vector2(start, 0.5), Vector2(1.0, 0.5)], [0, 1])
		PoolRules.simulate(state, 0, Vector2(3.0, 0.0), spin)
		return PoolRules.position_of(state, 0).x
	var contact := 1.0 - PoolRules.BALL_RADIUS * 2.0
	var draw: float = straight.call(Vector2(0.0, -1.0))
	var follow: float = straight.call(Vector2(0.0, 1.0))
	var natural: float = straight.call(Vector2.ZERO)
	_check(draw < contact - 0.15, "draw: a branca volta (%.3f)" % draw)
	_check(follow > natural + 0.1, "follow: a branca segue mais que a rolagem natural (%.3f)" % follow)

	# A rolagem natural: tacada no meio, de longe, a branca já chega rolando e segue
	# um pouco depois da batida cheia. De perto ela ainda está deslizando, e para
	# quase seca (stun).
	var far: float = straight.call(Vector2.ZERO, 0.15)
	var near: float = straight.call(Vector2.ZERO, contact - 0.03)
	_check(far > contact + 0.05, "de longe, sem efeito, a branca segue (%.3f)" % far)
	# "Quase": a batida guarda 4% (BALL_KEEP), e a branca ainda anda uns centímetros.
	_check(absf(near - contact) < 0.1, "de perto, sem efeito, ela quase para (%.3f)" % near)
	_check(far > near, "e de longe ela segue mais que de perto")

	# Inglês: a branca sozinha, de frente para a tabela da direita. Efeito à
	# direita de quem taca para a direita é para baixo (y cresce para baixo); à
	# esquerda, para cima — e os dois são o espelho um do outro.
	var english := func(side: float) -> float:
		var state := _rig(rules, [Vector2(1.6, 0.5)], [0])
		PoolRules.simulate(state, 0, Vector2(2.0, 0.0), Vector2(side, 0.0))
		return PoolRules.position_of(state, 0).y
	var right: float = english.call(1.0)
	var left: float = english.call(-1.0)
	_check(right > 0.55, "inglês à direita sai para a direita de quem tacou (%.3f)" % right)
	_check(left < 0.45, "à esquerda, para a esquerda (%.3f)" % left)
	_check(absf((right - 0.5) - (0.5 - left)) < 0.000001, "e um é o espelho do outro")
	_check(absf(english.call(0.0) - 0.5) < 0.000001, "sem inglês volta reto")

	# O lance: sete casas, os de seis e de quatro ainda valem, e o ponto tem de cair na bola.
	var table := rules.initial_state()
	# A Bola 8 começa com a branca na mão: ela vai para a mesa antes de tacar.
	rules.apply_move(table, PoolRules.placement(PoolRules._break_spot()))
	var spun := PoolRules.shot(0, Vector2.RIGHT, 0.8, Vector2(0.3, -0.6))
	_equals(spun.path.size(), PoolRules.PATH_SIZE, "a tacada tem sete casas")
	_check(rules.validate(table, spun.path) != null, "e com efeito é legal")
	_check(PoolRules.spin_of(spun).distance_to(Vector2(0.3, -0.6)) < 0.001, "e leva o ponto escolhido")
	var legacy := spun.path.slice(0, PoolRules.LEGACY_PATH_SIZE)
	_check(rules.validate(table, legacy) != null, "o lance de quatro casas ainda vale")
	_equals(PoolRules.spin_of(rules.validate(table, legacy)), Vector2.ZERO, "como tacada sem efeito")
	var outside := spun.path.duplicate()
	outside[PoolRules.SIDE_AT] = 900
	outside[PoolRules.HEIGHT_AT] = 900
	_check(rules.validate(table, outside) == null, "ponto fora da bola é recusado")
	var edge := PoolRules.shot(0, Vector2.RIGHT, 0.8, Vector2(2.0, 2.0))
	_check(rules.validate(table, edge.path) != null, "e um ponto pedido fora volta para a borda")

	# Determinismo e replay com efeito, nos dois formatos.
	for wanted: int in [PoolRules.Format.KNOCKOUT, PoolRules.Format.EIGHT_BALL]:
		var format_rules := _rules(wanted)
		var played := format_rules.initial_state()
		var twin := format_rules.initial_state()
		for turn in 6:
			if PoolRules.winner_of(played) >= 0:
				break
			var move: Move
			if PoolRules.ball_in_hand(played):
				move = format_rules.generate_moves(played)[0]
			else:
				var mine := PoolRules.shootable(played)
				move = PoolRules.shot(
					mine[turn % mine.size()], Vector2(1.0, float(turn % 3) - 1.0), 0.9,
					Vector2(float(turn % 3 - 1) * 0.7, float(turn % 2) * 1.4 - 0.7)
				)
			format_rules.apply_move(played, move)
			format_rules.apply_move(twin, move)
		_check(
			PackedFloat64Array(played.meta[PoolRules.POS]) == PackedFloat64Array(twin.meta[PoolRules.POS]),
			"formato %d: a mesma tacada com efeito dá a mesma mesa" % wanted
		)
		var rebuilt := format_rules.initial_state()
		var ok := true
		for entry: Dictionary in played.history:
			var move := format_rules.validate(rebuilt, PackedInt32Array(entry.get("p", [])))
			if move == null:
				ok = false
				break
			format_rules.apply_move(rebuilt, move)
		_check(
			ok and PackedFloat64Array(rebuilt.meta[PoolRules.POS]) == PackedFloat64Array(played.meta[PoolRules.POS]),
			"formato %d: repetir o histórico com efeito reconstrói a mesa" % wanted
		)


## O placar do mata-mata: cada um mostra as bolas do outro que já saíram.
func _test_trophies() -> void:
	print("placar")
	var state := _rules(PoolRules.Format.KNOCKOUT).initial_state()
	var live := PackedByteArray(state.meta[PoolRules.LIVE])
	live[PoolRules.KNOCKOUT_PER_GROUP] = 0
	live[0] = 0
	state.meta[PoolRules.LIVE] = live
	_equals(PoolRules.trophies(state, 0), PackedInt32Array([PoolRules.KNOCKOUT_PER_GROUP]), "o assento 0 mostra a do outro que saiu")
	_equals(PoolRules.trophies(state, 1), PackedInt32Array([0]), "e o 1 a do 0")

func _test_bot() -> void:
	print("bot")
	var rules := _rules(PoolRules.Format.KNOCKOUT)
	var state := _rig(
		rules, [Vector2(1.0, 0.33), Vector2(1.0, 0.25), Vector2(0.3, 0.8)], [0, 1, 1]
	)
	var move := rules.best_move(state, rules.generate_moves(state))
	_check(move != null, "o bot escolhe alguma tacada")
	if move == null:
		return
	_check(
		PoolRules.can_shoot_with(state, 0, PoolRules.ball_of(move)),
		"e ele taca com uma bola dele"
	)
	rules.apply_move(state, move)
	_check(not PoolRules.is_live(state, 1), "e acha a do adversário que está na boca")


# --- utilidades ---------------------------------------------------------------


func _rules(wanted: int) -> PoolRules:
	var rules := PoolRules.new()
	rules.format = wanted
	return rules


## Uma mesa armada à mão: posições e espécies. Na Bola 8 a espécie é o número e o
## índice 0 é a branca; no mata-mata ele é uma bola de jogador como qualquer outra.
func _rig(rules: PoolRules, spots: Array, kinds: Array, groups := [-1, -1]) -> MatchState:
	var state := rules.initial_state()
	var flat := PackedFloat64Array()
	var live := PackedByteArray()
	var species := PackedInt32Array()
	for index in spots.size():
		var spot: Vector2 = spots[index]
		flat.append(spot.x)
		flat.append(spot.y)
		live.append(1)
		species.append(int(kinds[index]))
	state.meta[PoolRules.POS] = flat
	state.meta[PoolRules.LIVE] = live
	state.meta[PoolRules.KIND] = species
	state.meta[PoolRules.TURN] = 0
	state.meta[PoolRules.HAND] = 0
	# Na Bola 8 a mesa armada já saiu da quebra; `groups` diz de quem é cada grupo.
	state.meta[PoolRules.BREAK] = 0
	state.meta[PoolRules.GROUPS] = PackedInt32Array(groups)
	state.meta[PoolRules.WINNER] = -1
	return state


func _check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   %s" % label)
	else:
		_failures += 1
		printerr("  FAIL %s" % label)


func _equals(actual: Variant, expected: Variant, label: String) -> void:
	_check(actual == expected, "%s (esperado %s, obtido %s)" % [label, expected, actual])
