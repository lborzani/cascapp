extends SceneTree

## O vôlei (`VolleySim`), sem cena.
##
##   godot --headless --path . --script res://tests/volley_probe.gd
##
## O que se cobra: a bola cai onde a queda foi prevista, todo golpe passa da fita,
## o golpe sai do contexto e vai para onde o direcional manda, o aperto tem a folga
## certa, o mergulho busca o que a corrida não alcança, e o resultado se repete.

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
	for wanted: Array in [[Kind.PASS, "1º toque é passe"], [Kind.SET, "2º é levantamento"], [Kind.OVER, "3º vai para o outro lado"]]:
		sim.ball = Vector3(-3.0, 1.0, 0.0)
		sim.ball_vel = Vector3.ZERO
		sim.athletes[0].pos = Vector3(-3.0, 0.0, 0.0)
		sim.since_touch = 99.0
		sim.athletes[0].hit = true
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

	print("passar, levantar e cortar sozinho")
	sim = VolleySim.new()
	var me := sim.add(0, Vector2(-3.5, 0.0))
	sim.throw_ball(Vector3(5.0, 2.2, 0.0), Vector2(-4.0, 1.0), 4.0)
	var kinds := []
	for i in 600:
		_play(sim, me)
		sim.step()
		for event in sim.events:
			if event["type"] == "hit":
				kinds.append(event["kind"])
		if not sim.live or kinds.size() == 3:
			break
	_equals(kinds, [Kind.PASS, Kind.SET, Kind.SPIKE], "dá para fazer a jogada inteira")


## Quem joga sozinho: corre para a queda, bate no chão até o 2º toque e depois corta.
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
