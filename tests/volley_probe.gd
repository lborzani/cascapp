extends SceneTree

## O vôlei (`VolleySim`), sem cena.
##
##   godot --headless --path . --script res://tests/volley_probe.gd
##
## O que se cobra: a bola cai onde a queda foi prevista, todo golpe passa da fita,
## o golpe sai do contexto e vai para onde o direcional manda, o aperto tem a folga
## certa, o mergulho busca o que a corrida não alcança, e o resultado se repete.
## Da partida: saque, ponto, limite, bloqueio, o parceiro e 50 partidas de bots.

const Kind := VolleySim.Kind

var _failures := 0


func _initialize() -> void:
	_test_landing()
	_test_net()
	_test_context()
	_test_aim()
	_test_press()
	_test_dive()
	_test_limits()
	_test_determinism()
	_test_serve_and_points()
	_test_touches()
	_test_block()
	_test_partner()
	_test_matches()
	if _failures == 0:
		print("OK — vôlei consistente.")
	else:
		printerr("%d teste(s) falharam." % _failures)
	quit(1 if _failures > 0 else 0)


func _test_landing() -> void:
	print("a queda prevista")
	var worst := 0.0
	var drift := 0.0
	for x: float in [-5.5, -3.0, -1.0]:
		for z: float in [-2.6, 0.0, 2.6]:
			var sim := VolleySim.new()
			sim.throw_ball(Vector3(5.0, 2.2, 0.0), Vector2(x, z), 4.0)
			var said := sim.landing()
			drift = maxf(drift, said.distance_to(Vector2(x, z)))
			var fell := _until_land(sim)
			worst = maxf(worst, fell.distance_to(said))
	_check(drift < 0.001, "o arco mira no alvo (erro %.4f m)" % drift)
	_check(worst < 0.2, "e a bola cai onde o círculo marcou (pior %.2f m)" % worst)


func _test_net() -> void:
	print("a fita")
	var low := 99.0
	var missed := 0
	for x: float in [-6.5, -4.0, -2.0, -0.5]:
		for y: float in [0.3, 1.2, 2.0, 2.9]:
			for ahead: float in [-1.0, 0.0, 1.0]:
				for across: float in [-1.0, 1.0]:
					var from := Vector3(x, y, 2.0)
					var target := VolleySim._aim(-1.0, ahead, across)
					for velocity: Vector3 in [VolleySim.arc(from, target, VolleySim.OVER_PEAK), VolleySim.drive(from, target, VolleySim.SPIKE_FAST)]:
						var t := -from.x / velocity.x
						low = minf(low, from.y + velocity.y * t - 0.5 * VolleySim.BALL_GRAVITY * t * t)
						var fall := VolleySim.fall_time(from.y, velocity.y)
						if Vector2(from.x + velocity.x * fall, from.z + velocity.z * fall).distance_to(target) > 0.01:
							missed += 1
	_check(low >= VolleySim.NET_H + VolleySim.BALL_R, "todo golpe passa da fita (o mais baixo a %.2f m)" % low)
	_equals(missed, 0, "e ainda cai no alvo")


func _test_context() -> void:
	print("o golpe sai do contexto")
	var sim := _with_ball(Vector3(-3.0, 1.0, 0.0))
	sim.add(0, Vector2(-3.0, 0.0))
	var turn := 0
	for wanted: Array in [[Kind.PASS, "1º toque é passe"], [Kind.SET, "2º é levantamento"], [Kind.OVER, "3º vai para o outro lado"]]:
		sim.ball = Vector3(-3.0, 1.0, 0.0)
		sim.ball_vel = Vector3.ZERO
		sim.since_touch = 99.0
		sim.athletes[turn].hit = true
		turn = 1 - turn
		_equals(_hit_of(sim, 1), wanted[0], wanted[1])
		if wanted[0] != Kind.OVER:
			_check(sim.landing().x < 0.0, "e fica no lado do time")
	_check(sim.landing().x > 0.0, "caindo no lado deles")
	for i in 120:
		sim.step()
	_equals(sim.touches, 0, "do outro lado a conta de toques recomeça")

	sim = _with_ball(Vector3(-1.2, 3.2, 0.0))
	sim.athletes[0].pos = Vector3(-1.5, 1.2, 0.0)
	sim.athletes[0].hit = true
	_equals(_hit_of(sim, 1), Kind.SPIKE, "no ar é cortada, mesmo no 1º toque")
	_check(sim.ball_vel.length() > 12.0 and sim.time_to_land() < 0.6, "rápida (%.1f m/s, cai em %.2f s)" % [sim.ball_vel.length(), sim.time_to_land()])

	print("passar, levantar e cortar em dupla")
	sim = VolleySim.new()
	var me := sim.add(0, Vector2(-3.5, 0.0))
	var mate := sim.add(0, Vector2(-2.5, 0.5))
	sim.throw_ball(Vector3(5.0, 2.2, 0.0), Vector2(-4.0, 1.0), 4.0)
	var kinds := []
	for i in 600:
		me.stick = Vector2.ZERO
		_play(sim, mate if sim.touches == 1 else me)
		sim.step()
		for event in sim.events:
			if event["type"] == "hit":
				kinds.append(event["kind"])
		if not sim.live or kinds.size() == 3:
			break
	_equals(kinds, [Kind.PASS, Kind.SET, Kind.SPIKE], "dá para fazer a jogada inteira")


## Quem está na vez: corre para a queda, bate no chão até o 2º toque e depois corta.
func _play(sim: VolleySim, me: VolleySim.Athlete) -> void:
	var to := sim.landing() - Vector2(me.pos.x, me.pos.z)
	me.stick = to.limit_length(1.0) if to.length() > 0.15 else Vector2.ZERO
	if sim.touches < 2:
		me.hit = sim.ball_vel.y < 0.0 and sim.ball.y < 1.4 and sim.reaches(me)
		return
	me.jump = sim.ball_vel.y < 0.0 and sim.ball.y < 4.1 and not me.airborne()
	me.hit = me.airborne() and sim.ball.y < 3.0 and sim.reaches(me)


func _test_aim() -> void:
	print("o direcional mira")
	var spots := {}
	for aim: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
		var sim := _with_ball(Vector3(-1.2, 3.2, 0.0))
		sim.athletes[0].pos = Vector3(-1.5, 1.2, 0.0)
		sim.athletes[0].stick = aim
		sim.athletes[0].hit = true
		sim.step()
		spots[aim] = sim.landing()
	_check(spots[Vector2.RIGHT].x > spots[Vector2.ZERO].x + 1.5, "para a rede, a cortada vai funda (%.1f)" % spots[Vector2.RIGHT].x)
	_check(spots[Vector2.LEFT].x < spots[Vector2.ZERO].x - 1.5, "para trás, curta (%.1f)" % spots[Vector2.LEFT].x)
	_check(spots[Vector2.UP].y < -2.0 and spots[Vector2.DOWN].y > 2.0, "para cima e para baixo, nas laterais")
	var all_in := spots.values().all(func(at: Vector2) -> bool: return VolleySim.inside(at) and at.x > 0.0)
	_check(all_in, "e toda mira cai dentro da quadra deles")
	# O time da direita mira espelhado.
	var other := VolleySim.new()
	var rival := other.add(1, Vector2(1.5, 0.0))
	rival.pos.y = 0.9
	rival.stick = Vector2.LEFT
	rival.hit = true
	other.throw_ball(Vector3(1.2, 2.9, 0.0), Vector2(1.2, 0.0), 3.0)
	other.step()
	_check(other.landing().x < -5.0, "no outro time, para a rede também é funda")


func _test_press() -> void:
	print("a folga do aperto")
	# A bola cai reta na frente do jogador; `early` é quanto antes do alcance se aperta.
	for case: Array in [[0.08, true, "0,08 s antes ainda vale"], [0.3, false, "0,3 s antes não"]]:
		var sim := VolleySim.new()
		var me := sim.add(0, Vector2(-3.0, 0.0))
		sim.throw_ball(Vector3(-3.0, 3.8, 0.0), Vector2(-3.0, 0.0), 4.0)
		var clone := VolleySim.new()
		var twin := clone.add(0, Vector2(-3.0, 0.0))
		clone.throw_ball(Vector3(-3.0, 3.8, 0.0), Vector2(-3.0, 0.0), 4.0)
		var ticks := 0
		while not clone.reaches(twin):
			clone.step()
			ticks += 1
		for i in ticks - roundi(case[0] / VolleySim.DT):
			sim.step()
		me.hit = true
		_equals(_hit_of(sim, 60) != Kind.NONE, case[1], case[2])
	var sim := _with_ball(Vector3(-3.0, 1.0, 0.0))
	sim.athletes[0].pos = Vector3(-4.6, 0.0, 0.0)
	sim.ball_vel = Vector3(0.0, 9.0, 0.0)
	sim.athletes[0].hit = true
	_equals(_hit_of(sim, 10), Kind.NONE, "fora do alcance não toca")
	sim = _with_ball(Vector3(-3.0, 1.0, 0.0))
	_equals(_hit_of(sim, 30), Kind.NONE, "sem apertar, ninguém bate")


func _test_dive() -> void:
	print("o mergulho")
	# Uma cortada que cai a 4 m: correndo não dá, mergulhando dá.
	var got := []
	for diving: bool in [false, true]:
		var sim := VolleySim.new()
		var me := sim.add(0, Vector2(-5.0, -1.5))
		sim.throw_spike(Vector3(1.0, 3.0, 0.0), Vector2(-4.5, 2.6), 17.0)
		var hits := 0
		var dived := false
		while sim.live and hits == 0:
			var to := sim.landing() - Vector2(me.pos.x, me.pos.z)
			me.stick = to.normalized()
			if diving:
				me.hit = sim.time_to_land() < 0.37 and me.dive <= 0.0
			else:
				me.hit = sim.reaches(me)
			sim.step()
			for event in sim.events:
				if event["type"] == "hit":
					hits += 1
					dived = event["dive"]
		got.append([hits, dived])
		if diving:
			var x := me.pos.x
			while me.dive > 0.0:
				sim.step()
			x = me.pos.x
			me.stick = Vector2.RIGHT
			for i in 12:
				sim.step()
			_check(me.down > 0.0 and me.pos.x < x + 0.6, "quem mergulha fica caído um instante")
			for i in 40:
				sim.step()
			_check(me.pos.x > x + 1.0, "e levanta")
	_equals(got[0][0], 0, "correndo não chega")
	_equals(got[1], [1, true], "mergulhando salva")
	var high := _with_ball(Vector3(-5.0, 3.0, 0.0))
	high.ball_vel = Vector3(0.0, 8.0, 0.0)
	high.athletes[0].pos = Vector3(-3.0, 0.0, 0.0)
	high.athletes[0].hit = true
	high.step()
	_check(high.athletes[0].dive <= 0.0, "com a bola ainda alta, ninguém se joga")


func _test_limits() -> void:
	print("os limites")
	var sim := VolleySim.new()
	var me := sim.add(0, Vector2(-3.0, 0.0))
	me.stick = Vector2(1.0, 1.0)
	for i in 180:
		sim.step()
	_check(me.pos.x < -VolleySim.NET_GAP + 0.01 and me.pos.z < VolleySim.HALF_Z + VolleySim.APRON_Z + 0.01, "ninguém atravessa a rede nem sai da areia")
	me.stick = Vector2.ZERO
	me.jump = true
	var top := 0.0
	for i in 60:
		sim.step()
		top = maxf(top, me.pos.y)
	_check(top > 1.2 and top < 1.7 and me.pos.y == 0.0, "o pulo sobe %.2f m e volta" % top)


func _test_determinism() -> void:
	print("600 ticks de entradas gravadas, duas vezes")
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261222
	var inputs := []
	for i in 600:
		inputs.append([Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)), rng.randf() < 0.1, rng.randf() < 0.05])
	var runs := []
	for run in 2:
		var sim := VolleySim.new()
		var me := sim.add(0, Vector2(-3.0, 0.0))
		var trace := []
		for i in inputs.size():
			if i % 150 == 0:
				sim.throw_ball(Vector3(5.0, 2.2, 0.0), Vector2(-3.0, 0.5), 4.0)
			me.stick = inputs[i][0]
			me.hit = inputs[i][1]
			me.jump = inputs[i][2]
			sim.step()
			trace.append(sim.snapshot())
		runs.append(var_to_bytes(trace))
	_check(runs[0] == runs[1], "os estados são iguais, byte a byte")


func _test_serve_and_points() -> void:
	print("o saque e o ponto")
	var sim := _court()
	sim.start_match(5, 0)
	_equals(sim.phase, VolleySim.Phase.SERVE, "começa no saque")
	_check(absf(sim.athletes[0].pos.x) > VolleySim.HALF_X, "quem saca fica atrás da linha")
	for i in 60:
		sim.step()
	_check(not sim.live and sim.ball.distance_to(sim.held_ball()) < 0.01, "e segura a bola até apertar")
	sim.athletes[0].hit = true
	sim.step()
	sim.athletes[0].hit = false
	_check(sim.live and sim.landing().x > 0.0, "BATER saca para o outro lado")
	_equals(sim.touches, 0, "o saque não gasta toque de ninguém")
	var fell := _until_land(sim)
	_check(VolleySim.inside(fell), "e cai dentro da quadra")
	_equals(sim.score, [1, 0], "ninguém pegou: ponto de quem sacou")
	_equals(sim.server, 0, "que continua sacando")
	for i in 600:
		if sim.phase == VolleySim.Phase.SERVE:
			break
		sim.step()
	_equals(sim.phase, VolleySim.Phase.SERVE, "todos voltam e o jogo segue")
	# Quem recebe ganha o rali: o saque muda de time e, na volta, de sacador.
	var servers: Array = []
	for team: int in [1, 0, 1]:
		sim.phase = VolleySim.Phase.RALLY
		sim._point(team)
		servers.append(sim.server)
	_equals(servers.map(func(i: int) -> int: return sim.athletes[i].team), [1, 0, 1], "quem ganha o ponto saca")
	_check(servers[0] != servers[2] and servers[1] != 0, "e os dois do time se revezam")
	var idle := _court()
	idle.start_match(5, 1)
	for i in int((VolleySim.SERVE_LIMIT + 0.2) * 60.0):
		idle.step()
	_check(idle.live or idle.score != [0, 0], "quem não saca a tempo saca sozinho")
	for limit: int in [5, 7, 14, 21]:
		var game := _court()
		game.start_match(limit, 0)
		var over := 0
		for i in limit * 2 - 1:
			game.phase = VolleySim.Phase.RALLY
			game.events.clear()
			game._point(i % 2)
			over += game.events.filter(func(e: Dictionary) -> bool: return e["type"] == "over").size()
		_check(over == 1 and game.score == [limit, limit - 1] and game.phase == VolleySim.Phase.OVER, "até %d, sem precisar abrir dois" % limit)


func _test_touches() -> void:
	print("os toques")
	var sim := _court()
	sim.goal = 5
	sim.throw_ball(Vector3(-3.0, 1.2, 0.0), Vector2(-3.0, 0.0), 1.4)
	sim.athletes[0].pos = Vector3(-3.0, 0.0, 0.3)
	sim.athletes[1].pos = Vector3(-3.0, 0.0, -0.3)
	sim.athletes[0].hit = true
	sim.athletes[1].hit = true
	sim.step()
	_equals(sim.touches, 1, "os dois do time juntos valem um toque")
	sim.touches = 3
	sim.since_touch = 9.0
	sim.ball = Vector3(-3.0, 1.0, 0.0)
	sim.ball_vel = Vector3.ZERO
	sim.athletes[0].buffer = 1.0
	sim.step()
	_equals(sim.touches, 3, "não existe quarto toque")
	# Quem aperta BATER sem parar, com a bola sempre voltando para ele.
	sim = _with_ball(Vector3(-3.0, 1.0, 0.0))
	for i in 300:
		sim.athletes[0].hit = true
		sim.ball = Vector3(-3.0, 1.0, 0.0)
		sim.ball_vel = Vector3.ZERO
		sim.step()
	_equals(sim.touches, 1, "a mesma pessoa não toca duas vezes seguidas")
	_check(sim.athletes[0].dive <= 0.0 and sim.athletes[0].down <= 0.0, "nem se joga numa bola que não pode tocar")
	sim.add(0, Vector2(-3.0, 0.3))
	for who: int in [1, 0]:
		sim.ball = Vector3(-3.0, 1.0, 0.0)
		sim.ball_vel = Vector3.ZERO
		sim.since_touch = 99.0
		sim.athletes[who].hit = true
		sim.step()
	_equals([sim.touches, sim.last], [3, 0], "depois da dupla, pode de novo")
	# Em cima da rede, do lado deles: tocar ali daria um toque a mais quando ela cruzasse.
	sim = _with_ball(Vector3(0.1, 1.5, 0.0))
	sim.athletes[0].pos = Vector3(-0.5, 0.0, 0.0)
	sim.athletes[0].hit = true
	sim.step()
	_equals(sim.touches, 0, "a bola do lado de lá é deles")
	# O próprio saque ainda não passou.
	sim = _court()
	sim.start_match(5, 0)
	sim.phase = VolleySim.Phase.RALLY
	sim.live = true
	sim.last = 0
	_check(not sim.may_touch(0) and not sim.may_touch(1) and sim.may_touch(2), "o saque é do outro time")


func _test_block() -> void:
	print("o bloqueio")
	for jumping: bool in [true, false]:
		var sim := _court()
		sim.goal = 5
		sim.athletes[2].pos = Vector3(2.0, 0.0, 0.0)
		sim.athletes[3].pos = Vector3(5.0, 0.0, 2.8)
		sim.athletes[0].pos = Vector3(-0.6, 0.8 if jumping else 0.0, 0.0)
		sim.athletes[0].vel.y = 1.0 if jumping else 0.0
		sim.throw_spike(Vector3(1.2, 3.1, 0.0), Vector2(-4.0, 0.0), VolleySim.SPIKE_FAST)
		sim.last = 2
		sim.hard = true
		var blocked := false
		for i in 30:
			sim.step()
			for event in sim.events:
				blocked = blocked or event["type"] == "hit" and event["kind"] == Kind.BLOCK
		_equals(blocked, jumping, "no alto, na frente da cortada, devolve" if jumping else "do chão, não")
		if jumping:
			_check(sim.ball.x > 0.0 or sim.landing().x > 0.0, "e a bola volta para eles")
			_equals(sim.touches, 0, "sem gastar toque")


## O parceiro com um jogador parado, que não aperta nada, e com um que joga.
func _test_partner() -> void:
	print("o parceiro")
	var stolen := 0
	var covered := 0
	var tries := 40
	for seed_value in tries:
		for mine: bool in [true, false]:
			var sim := _court()
			sim.goal = 99
			var bot := VolleyBot.new(1, seed_value)
			var rng := RandomNumberGenerator.new()
			rng.seed = seed_value
			sim.athletes[0].pos = Vector3(-3.7, 0.0, 1.4)
			sim.athletes[1].pos = Vector3(-3.7, 0.0, -1.4)
			var z := rng.randf_range(0.6, 2.2)
			sim.throw_ball(Vector3(4.6, 2.2, 0.0), Vector2(-rng.randf_range(2.5, 4.8), z if mine else -z), 4.0)
			for i in 150:
				bot.think(sim, 1)
				sim.step()
				var hit := sim.events.filter(func(e: Dictionary) -> bool: return e["type"] == "hit")
				if not hit.is_empty():
					stolen += int(mine)
					covered += int(not mine)
					break
				if not sim.live:
					break
	_check(stolen <= tries / 10, "não rouba a sua bola (%d de %d)" % [stolen, tries])
	_check(covered >= tries * 8 / 10, "e pega a que é dele (%d de %d)" % [covered, tries])
	var good := 0
	for seed_value in tries:
		var sim := _court()
		sim.goal = 99
		var bot := VolleyBot.new(1, seed_value)
		var z := -2.0 + 4.0 * seed_value / tries
		sim.athletes[0].pos = Vector3(-2.6, 0.0, z)
		sim.athletes[1].pos = Vector3(-3.7, 0.0, -1.4)
		sim.throw_ball(Vector3(-4.0, 1.0, z), Vector2(-1.7, 0.0), VolleySim.PASS_PEAK)
		sim.last = 0
		sim.touches = 1
		sim.since_touch = 0.0
		for i in 150:
			bot.think(sim, 1)
			sim.step()
			if sim.touches == 2:
				good += int(sim.landing().distance_to(Vector2(-1.7, z)) < 1.8 and sim.athletes[1].swing == Kind.SET)
				break
	_check(good >= tries * 8 / 10, "levanta para você (%d de %d)" % [good, tries])


## Partidas inteiras de bots: todas acabam, e o nível se vê no placar.
func _test_matches() -> void:
	print("50 partidas de bots")
	var ended := 0
	var longest := 0.0
	var rallies := 0
	var ticks := 0
	var spikes := 0
	var blocks := 0
	var wins := {}
	var points := {}
	# Os toques desde que a bola chegou ao lado de quem toca: quem, em ordem.
	var chain := []
	var broken := 0
	for game in 50:
		# Níveis diferentes em 45, nas três combinações; iguais no resto.
		var pair: Array = [[1, 0], [2, 1], [2, 0]][game % 3] if game < 45 else [game % 3, game % 3]
		var flip := game % 2 == 1
		var sim := _court()
		var bots: Array[VolleyBot] = []
		for i in 4:
			var strong := (i < 2) != flip
			bots.append(VolleyBot.new(pair[0] if strong else pair[1], game * 10 + i))
		sim.start_match(5, game % 2)
		var rally := 0.0
		for tick in 60 * 60 * 12:
			for i in 4:
				bots[i].think(sim, i)
			sim.step()
			ticks += 1
			rally = rally + VolleySim.DT if sim.live else 0.0
			longest = maxf(longest, rally)
			for event in sim.events:
				if event["type"] == "hit":
					var who: int = event["who"]
					if event["kind"] in [Kind.SERVE, Kind.BLOCK]:
						chain = []
					else:
						if not chain.is_empty() and sim.athletes[chain[-1]].team != sim.athletes[who].team:
							chain = []
						broken += int(not chain.is_empty() and chain[-1] == who)
						chain.append(who)
						broken += int(chain.size() > 3)
				rallies += int(event["type"] == "point")
				spikes += int(event["type"] == "hit" and event["kind"] == Kind.SPIKE)
				blocks += int(event["type"] == "hit" and event["kind"] == Kind.BLOCK)
			if sim.phase == VolleySim.Phase.OVER:
				ended += 1
				break
		if game < 45:
			var strong_team := 1 if flip else 0
			var key := "%d x %d" % pair
			wins[key] = int(wins.get(key, 0)) + int(sim.score[strong_team] > sim.score[1 - strong_team])
			var sum: Array = points.get(key, [0, 0])
			points[key] = [sum[0] + sim.score[strong_team], sum[1] + sim.score[1 - strong_team]]
	_equals(ended, 50, "todas terminam")
	_equals(broken, 0, "em nenhuma alguém toca duas vezes seguidas, nem o time quatro")
	_check(longest < 60.0, "nenhum rali passa de 60 s (o maior, %.0f s)" % longest)
	print("      %.1f s por ponto, contando a volta; %.1f cortadas e %.2f bloqueios por ponto" % [ticks * VolleySim.DT / rallies, float(spikes) / rallies, float(blocks) / rallies])
	for key: String in wins:
		_check(wins[key] >= 10, "o nível maior vence: %s, %d de 15 (pontos %s)" % [key, wins[key], points[key]])


## Dois contra dois, o time 0 à esquerda.
func _court() -> VolleySim:
	var sim := VolleySim.new()
	for i in 4:
		sim.add(i / 2, Vector2(-3.7 if i < 2 else 3.7, 1.4 if i % 2 == 0 else -1.4))
	return sim


## Um jogador do time 0 e a bola parada em `at`, em jogo.
func _with_ball(at: Vector3) -> VolleySim:
	var sim := VolleySim.new()
	sim.add(0, Vector2(at.x, at.z))
	sim.throw_ball(at, Vector2(at.x, at.z), at.y + 0.2)
	sim.ball_vel = Vector3.ZERO
	return sim


## O primeiro golpe em até `ticks`.
func _hit_of(sim: VolleySim, ticks: int) -> int:
	for i in ticks:
		sim.step()
		for event in sim.events:
			if event["type"] == "hit":
				return event["kind"]
	return Kind.NONE


func _until_land(sim: VolleySim) -> Vector2:
	for i in 600:
		sim.step()
		for event in sim.events:
			if event["type"] == "land":
				return event["at"]
	return Vector2.INF


func _equals(got: Variant, wanted: Variant, label: String) -> void:
	_check(got == wanted, label if got == wanted else "%s (obtido %s, esperado %s)" % [label, got, wanted])


func _check(condition: bool, label: String) -> void:
	if condition:
		print("  ok  ", label)
	else:
		_failures += 1
		printerr("  FALHOU  ", label)
