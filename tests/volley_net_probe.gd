extends SceneTree

## O vôlei entre aparelhos (`VolleyNet`), sem cena e com uma rede de mentira.
##
##   godot --headless --path . --script res://tests/volley_net_probe.gd
##
## O que se cobra: o estado restaurado segue igual ao original; estado estragado não
## entra; o jogador responde no tick do comando; e, com 60 ms de ida, 40 ms de oscilação
## e 10% de perda, os quatro aparelhos terminam com o mesmo placar, o golpe dado na tela
## vale no juiz, e golpe, queda e ponto se anunciam uma vez só, também quando o juiz cai.
##
## Quem joga em cada aparelho é um `VolleyBot`, que decide pelo que **aquele** aparelho vê.

const Kind := VolleySim.Kind
const STATE_LIMIT := 400

var _failures := 0
## Somados em todas as partidas de uma rede: os golpes daqui que a tela mostrou, e os que
## valeram no juiz.
var _early := 0
var _valid := 0
## A bola na tela: os golpes dos outros, os que saíram com ela já na areia, quanto ela anda
## além do que a velocidade explica (m por tick), e quão longe da de verdade estava em cada
## golpe daqui.
var _others := 0
var _sunk := 0
var _jumps: Array[float] = []
var _misplaced: Array[float] = []


func _initialize() -> void:
	# Com `ruim` depois de `--`, só as partidas com a rede ruim, que são as demoradas.
	if "ruim" in OS.get_cmdline_user_args():
		for seed_value in 6:
			_test_match("60 ms, 40 de oscilação e 10%% de perda (%d)" % (seed_value + 1), 0.06, 0.04, 0.1, seed_value + 2)
		_sum(0.95)
	else:
		_test_restore()
		_test_bad_state()
		_test_same_tick()
		_test_cost()
		_test_match("a rede firme", 0.03, 0.005, 0.0, 1)
		_sum(0.97)
		_test_match("o juiz cai no meio", 0.06, 0.04, 0.1, 9, true)
	print("OK — vôlei em rede." if _failures == 0 else "%d teste(s) falharam." % _failures)
	quit(1 if _failures > 0 else 0)


static func _court() -> VolleySim:
	var sim := VolleySim.new()
	for i in 4:
		sim.add(i / 2, Vector2.ZERO)
	return sim


## Bots jogam uma partida; em cada um de vários ticks o estado é restaurado noutra, que
## recebe as mesmas entradas até o fim.
func _test_restore() -> void:
	print("guardar e restaurar")
	var sim := _court()
	sim.start_match(5, 0)
	var bots: Array[VolleyBot] = []
	for i in 4:
		bots.append(VolleyBot.new(2, 40 + i))
	var copies: Array[VolleySim] = []
	var phases := {}
	var ticks := 0
	while sim.phase != VolleySim.Phase.OVER and ticks < 60 * 300:
		if ticks % 97 == 0:
			var copy := _court()
			_check(copy.unpack(sim.pack()), "") if copies.is_empty() else copy.unpack(sim.pack())
			copies.append(copy)
			phases[sim.phase] = true
		for i in 4:
			bots[i].think(sim, i)
			for copy in copies:
				for key in ["stick", "hit", "jump", "pace"]:
					copy.athletes[i].set(key, sim.athletes[i].get(key))
		sim.step()
		for copy in copies:
			copy.step()
		if copies.size() > 12:
			copies = copies.slice(copies.size() - 6)
		ticks += 1
		if ticks % 60 == 0 and copies.any(func(c: VolleySim) -> bool: return var_to_bytes(c.snapshot()) != var_to_bytes(sim.snapshot())):
			break
	_check(copies.all(func(c: VolleySim) -> bool: return var_to_bytes(c.snapshot()) == var_to_bytes(sim.snapshot())), "restaurado, segue igual ao original até o fim (%d s, %d fases)" % [ticks / 60, phases.size()])
	_check(phases.size() >= 3 and sim.phase == VolleySim.Phase.OVER, "do saque, do rali e do ponto")


func _test_bad_state() -> void:
	print("estado estragado")
	var sim := _court()
	sim.start_match(5, 0)
	var before := sim.pack()
	var cut := before.slice(1)
	var nan := before.duplicate()
	nan.encode_float(0, NAN)
	var who := before.duplicate()
	who.encode_s8(44 + 8, 9)
	_check(not sim.unpack(cut) and not sim.unpack(nan) and not sim.unpack(who) and not sim.unpack(PackedByteArray()), "cortado, sem número ou com um sacador que não existe: não entra")
	_check(sim.pack() == before, "e a partida não muda")
	var net := VolleyNet.new(sim, 0)
	net.take_input(7, 3, PackedByteArray())
	net.take_input(2, 3, PackedByteArray([1, 2]))
	net.take_state(5, PackedByteArray([1, 2, 3]))
	_check(net.confirmed == -1 and sim.pack() == before, "nem entrada de outro tamanho ou de quem não joga")


func _test_same_tick() -> void:
	print("a resposta do comando")
	var judge := VolleyNet.new(_court(), 0)
	judge.sim.start_match(5, 1)
	judge.judge_step([2])
	var guest := VolleyNet.new(_court(), 2)
	_check(not guest.guest_step(Vector2.ZERO, true, false), "antes do primeiro estado, espera")
	guest.take_state(judge.tick, judge.state_body())
	for i in 30:
		guest.guest_step(Vector2.ZERO, false, false)
	var x := guest.sim.athletes[2].pos.x
	guest.guest_step(Vector2.LEFT, true, false)
	_check(guest.sim.phase == VolleySim.Phase.RALLY, "o saque sai no mesmo tick")
	guest.guest_step(Vector2.LEFT, false, false)
	_check(guest.sim.athletes[2].pos.x < x, "e a corrida também")
	_check(guest.take_events().map(func(e: Dictionary) -> int: return e["kind"]) == [Kind.SERVE], "o golpe se anuncia na hora")


func _test_cost() -> void:
	print("o tamanho e o custo")
	var judge := VolleyNet.new(_court(), 0)
	judge.sim.start_match(5, 0)
	var guest := VolleyNet.new(_court(), 2)
	for i in 60:
		judge.judge_step([2])
	guest.take_state(judge.tick, judge.state_body())
	while guest.tick < judge.tick + 20:
		guest.guest_step(Vector2.RIGHT, false, false)
	var body := judge.state_body()
	_check(body.size() <= STATE_LIMIT, "%d bytes por estado, %d por pacote de entradas" % [body.size(), guest.input_body().size()])
	var best := INF
	for i in 40:
		var goal := guest.tick
		guest.confirmed = judge.tick - 1
		var began := Time.get_ticks_usec()
		guest.take_state(judge.tick, body)
		best = minf(best, (Time.get_ticks_usec() - began) / 1000.0)
		guest.tick = goal
	_check(best < 2.0, "restaurar e refazer 20 ticks: %.2f ms" % best)
	var began := Time.get_ticks_usec()
	for i in 20:
		guest.guest_step(Vector2.RIGHT, false, false)
	print("      e %.2f ms por tick do convidado, com a vista" % ((Time.get_ticks_usec() - began) / 20000.0))


func _sum(wanted: float) -> void:
	_check(float(_valid) / _early >= wanted, "de %d golpes na tela, %d valem no juiz (%.1f%%)" % [_early, _valid, 100.0 * _valid / _early])
	_jumps.sort()
	_misplaced.sort()
	_check(_sunk <= _others * 0.02, "a bola não cai na areia antes do golpe dos outros (%d de %d)" % [_sunk, _others])
	_check(_jumps[int(_jumps.size() * 0.999)] < 0.6, "nem salta: %.2f m no pior 0,1%% dos ticks, %.2f no pior" % [_jumps[int(_jumps.size() * 0.999)], _jumps[-1]])
	_check(_misplaced[int(_misplaced.size() * 0.9)] < 0.5, "e no golpe daqui está onde se vê: %.2f m (mediana), %.2f no pior 10%%" % [_misplaced[_misplaced.size() / 2], _misplaced[int(_misplaced.size() * 0.9)]])
	_early = 0
	_valid = 0
	_others = 0
	_sunk = 0
	_jumps.clear()
	_misplaced.clear()


## Uma partida de 5 pontos entre quatro aparelhos. `drop`: o juiz sai no 2º ponto.
func _test_match(label: String, delay: float, jitter: float, loss: float, seed_value: int, drop := false) -> void:
	print(label)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var nets: Array[VolleyNet] = []
	var minds: Array[VolleyBot] = []
	for i in 4:
		nets.append(VolleyNet.new(_court(), i))
		minds.append(VolleyBot.new(1, seed_value * 50 + i))
	nets[0].sim.start_match(5, 0)
	var judge := 0
	var alive := [0, 1, 2, 3]
	# [quando chega, a quem, de quem, tipo, tick, corpo]
	var wire := []
	# O que cada aparelho anunciou, e o que o juiz viu.
	var heard := [[], [], [], []]
	var truth := []
	var early := 0
	var ahead := 0.0
	var samples := 0
	var frames := 0
	var ended := 0
	var gone_at := -1
	var kept := []
	while frames < 60 * 600 and ended < 90:
		var now := frames / 60.0
		frames += 1
		if drop and gone_at < 0 and nets[0].sim.score[0] + nets[0].sim.score[1] == 2 and nets[0].sim.live:
			gone_at = frames
			kept = nets[0].sim.score.duplicate()
			alive = [1, 2, 3]
			judge = -1
		# Os outros levam meio segundo para saber.
		if gone_at > 0 and judge < 0 and frames > gone_at + 30:
			judge = 1
			nets[1].take_over()
			_check(nets[1].sim.score == kept, "o próximo segue do mesmo placar (%s)" % [kept])
		var late := []
		for packet: Array in wire:
			if packet[0] > now:
				late.append(packet)
			elif alive.has(packet[1]):
				if packet[3] == VolleyNet.STATE and packet[1] != judge:
					nets[packet[1]].take_state(packet[4], packet[5])
				elif packet[3] == VolleyNet.INPUT and packet[1] == judge:
					nets[judge].take_input(packet[2], packet[4], packet[5])
		wire = late
		for i: int in alive:
			var net := nets[i]
			# O relógio de um dos aparelhos atrasa um tick a cada 10 s.
			if i == 3 and frames % 600 == 0:
				continue
			# Quem joga decide pelo que a tela dele mostra.
			minds[i].think(net.view, i)
			var a := net.view.athletes[i]
			var ball := net.view.ball
			var moving := net.view.live
			if i == judge:
				if gone_at > 0:
					minds[0].think(net.sim, 0)
				net.judge_step(alive.filter(func(k: int) -> bool: return k != judge))
				if net.tick % VolleyNet.EVERY == 0:
					for k: int in alive:
						if k != i and rng.randf() >= loss:
							wire.append([now + delay + rng.randf() * jitter, k, i, VolleyNet.STATE, net.tick, net.state_body()])
			elif net.guest_step(a.stick, a.hit, a.jump):
				ahead += net.tick - net.confirmed
				samples += 1
				if net.tick % VolleyNet.EVERY == 0 and judge >= 0 and rng.randf() >= loss:
					wire.append([now + delay + rng.randf() * jitter, judge, i, VolleyNet.INPUT, net.tick - 1, net.input_body()])
			if i != judge and moving and net.view.live:
				_jumps.append(maxf(0.0, ball.distance_to(net.view.ball) - net.view.ball_vel.length() * VolleySim.DT * (1.0 + VolleyNet.CATCH_MAX)))
			for event in net.take_events():
				heard[i].append(event)
				if i != judge and event["type"] == "hit":
					if event["who"] != i and event["kind"] != Kind.SERVE:
						_others += 1
						_sunk += int(not moving)
					elif event["who"] == i:
						_misplaced.append(ball.distance_to(net.sim.ball))
				if i == judge:
					truth.append(event)
				elif event["type"] == "hit" and event["who"] == i:
					early += 1
		if judge >= 0 and nets[judge].sim.phase == VolleySim.Phase.OVER:
			ended += 1
	var last: VolleyNet = nets[judge]
	_check(last.sim.phase == VolleySim.Phase.OVER, "a partida acaba (%d s, %s)" % [frames / 60, last.sim.score])
	_check(alive.all(func(i: int) -> bool: return nets[i].sim.score == last.sim.score and nets[i].sim.phase == VolleySim.Phase.OVER), "com o mesmo placar em todos")
	print("      o convidado anda %.1f ticks à frente do que sabe" % (ahead / samples))
	for i: int in alive:
		if i == judge:
			continue
		_valid += truth.filter(func(e: Dictionary) -> bool: return e["type"] == "hit" and e["who"] == i).size()
		# O golpe dos outros também: a mesma lista, na mesma ordem, menos os daqui.
		var rest := func(e: Dictionary) -> bool: return e["type"] != "hit" or e["who"] != i
		var tell := func(e: Dictionary) -> Array: return [e["type"], e.get("who", -1), e.get("kind", -1), e.get("team", -1)]
		if not drop:
			_check(heard[i].filter(rest).map(tell) == truth.filter(rest).map(tell), "o aparelho %d anuncia o que o juiz viu, em ordem e uma vez" % i)
	_early += early
	if drop:
		var points: int = heard[2].filter(func(e: Dictionary) -> bool: return e["type"] == "point").size()
		_check(points == last.sim.score[0] + last.sim.score[1], "e cada ponto se anuncia uma vez (%d)" % points)


func _check(condition: bool, label: String) -> void:
	if condition:
		if not label.is_empty():
			print("  ok   ", label)
	else:
		_failures += 1
		print("  FALHOU ", label)
