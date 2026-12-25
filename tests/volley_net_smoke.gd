extends "res://tests/room_smoke.gd"

## Uma partida de vôlei em rede, de verdade: três aparelhos no mesmo processo, contra um
## relay (ver `room_smoke.gd`). O que a conta garante sozinha está em `volley_net_probe`.
##
##   node tools/test.mjs volley_net_smoke
##
## O que se cobra: o mesmo cenário, pontos, times, nomes e visuais; cada ponto uma vez em
## cada tela, com o aviso do time de quem a segura; e o mesmo resultado em todas.
##
## Com `volta` depois de `--`: o convidado e o juiz têm o app encerrado no meio e voltam, um
## aparelho perde a rede sem fechar, o juiz reabre sem ninguém ter notado, e a revanche.

const VolleyMatch := preload("res://scenes/volley_match.gd")

## Por aparelho: cada placar que a tela mostrou, com o aviso daquele instante.
var _told := [[], [], []]


func _init() -> void:
	game = &"volley"
	title = "vôlei em rede"
	capacity = 4
	# Rivais: a segunda pessoa vai para a direita, com um bot; a terceira, para a esquerda.
	option = preload("res://autoload/game_state.gd").volley_option(7, 1, true, 12345)
	looks = [{"top": "x"}, {}, {"hat": "y"}]


func _probe(url: String) -> void:
	if "volta" in OS.get_cmdline_user_args():
		await _probe_return(url)
	else:
		await _probe_match()


func _dump(m: Node3D) -> Array:
	return [m.seat, m._number, m._judge, m._resync, m._machine, m.link.bot_seats, m.sim.score, m._net.tick, m._net.confirmed]


func _physics_process(_delta: float) -> void:
	for i in _games.size():
		var m := _games[i]
		if m == null or not m.is_node_ready():
			continue
		var now := [m._scores[0].text, m._scores[1].text]
		if _told[i].is_empty() or _told[i][-1][0] != now:
			_told[i].append([now, m._word.text])


func _probe_match() -> void:
	print("a mesma partida")
	_open(0)
	_open(1)
	await _wait(1.0)
	_check(_games[0]._start_at == VolleyMatch.WAITING, "ninguém saca antes de todos carregarem")
	_open(2)
	await _until(func() -> bool: return _games.all(func(m: Node3D) -> bool: return m._start_at != VolleyMatch.WAITING and (m._judging() or m._net.confirmed >= 0)))
	_check(_same(func(m: Node3D) -> Variant: return [m.match_seed, m.sim.goal, m.level]) and _games[0].sim.goal == 7, "semente, pontos e nível de quem abriu")
	_check(_same(func(m: Node3D) -> Variant: return m._place.scene_file_path), "o mesmo cenário: %s" % _games[0]._place.scene_file_path.get_file())
	_check(_games.all(func(m: Node3D) -> bool: return m.places == [0, 2, 1, 3]), "os mesmos times, com os dois primeiros de lados opostos")
	_check(_same(func(m: Node3D) -> Variant: return m._dressed), "os mesmos visuais")
	_check(_games.map(func(m: Node3D) -> int: return m._judge) == [0, 0, 0], "um juiz só, quem abriu a sala")
	await _wait(0.2)
	_check(_games[0].players.map(func(p: VolleyPlayer) -> String: return p.tag.text) == ["", "Caio", "Beto", ""] and _games[1].players.map(func(p: VolleyPlayer) -> String: return p.tag.text) == ["Ana", "Caio", "", ""], "o nome em cima das outras pessoas")

	print("na quadra")
	var gap: Array[float] = []
	var foot := true
	for sample in 60 * 12:
		await get_tree().physics_frame
		for m in _games:
			foot = foot and Vector2(m._foot.position.x - m.players[m.mine].position.x, m._foot.position.z - m.players[m.mine].position.z).length() < 0.01
			if not m._judging():
				gap.append(m._net.view.athletes[m.mine].pos.distance_to(_games[0].sim.athletes[m.mine].pos))
	gap.sort()
	_check(foot, "o anel no pé de quem segura o aparelho")
	_check(gap[int(gap.size() * 0.9)] < 1.0, "cada um onde o juiz o vê: a %.2f m (mediana), %.2f no pior 10%%" % [gap[gap.size() / 2], gap[int(gap.size() * 0.9)]])
	_check(_games.all(func(m: Node3D) -> bool: return m._net.view.flight > 3), "com a bola indo e voltando (%d golpes)" % _games[0].sim.flight)
	var before: int = _games[0]._net.tick
	_games[0].go_back()
	await _wait(0.5)
	_check(_games[0]._net.tick > before + 15, "a pergunta de sair não para a partida")
	_games[0]._leave._dismiss()

	print("o fim")
	await _finish([5, 5])
	_check(_same(func(m: Node3D) -> Variant: return m.sim.score), "o mesmo placar: %s" % [_games[0].sim.score])
	_check(range(SEATS).all(func(i: int) -> bool: return _told[i].map(func(t: Array) -> Array: return t[0]) == _told[0].map(func(t: Array) -> Array: return t[0])), "cada ponto uma vez em cada tela: %s" % [_told.map(func(all: Array) -> Array: return all.map(func(t: Array) -> String: return "x".join(t[0])))])
	_check(range(SEATS).all(_words_fit), "com o aviso do time de quem a segura")
	var left: bool = _games[0].sim.score[0] > _games[0].sim.score[1]
	_check(_games.map(func(m: Node3D) -> String: return m._result_title.text) == ["Vocês venceram!" if left else "Eles venceram", "Eles venceram" if left else "Vocês venceram!", "Vocês venceram!" if left else "Eles venceram"], "e o resultado também")

	var stats: Array = _links.map(func(l: Node) -> Dictionary: return l.live_stats)
	if OS.has_environment("EXPECT_UDP"):
		_check(stats.all(func(s: Dictionary) -> bool: return s["udp"] > s["relay"] * 3), "pelo canal UDP: %s" % [stats])
	else:
		_check(stats.all(func(s: Dictionary) -> bool: return s["udp"] == 0 and s["relay"] > 100), "sem o canal, tudo pelo relay: %s" % [stats])


func _probe_return(url: String) -> void:
	for i in SEATS:
		_open(i)
	await _until(func() -> bool: return _games.all(func(m: Node3D) -> bool: return m._start_at != VolleyMatch.WAITING and (m._judging() or m._net.confirmed >= 0)))
	# Um placar que não é o do começo, para se ver que ele fica.
	_games[0].sim.score = [2, 1]
	await _until(func() -> bool: return _shown(0) >= 4)

	print("o convidado cai")
	_kill(2)
	await _until(func() -> bool: return [0, 1].all(func(i: int) -> bool: return _games[i]._machine[1]))
	_check(_games[1]._banner._message.begins_with("Caio saiu"), "com o aviso: %s" % _games[1]._banner._message)
	var spot: Vector3 = _games[0].sim.athletes[1].pos
	var walked := 0.0
	for k in 180:
		await get_tree().physics_frame
		walked = maxf(walked, _games[0].sim.athletes[1].pos.distance_to(spot))
	_check(walked > 0.5, "um bot joga no lugar dele (andou %.1f m)" % walked)
	await _come_back(2, url)
	await _until(func() -> bool: return _games[2]._net.confirmed >= 0 and not _games[0]._machine[1])
	_check(_games[2].mine == 1 and _games[2]._judge == 0, "ele volta para o próprio lugar")
	_check(_shown(2) >= 4, "com o placar de agora (%d pontos)" % _shown(2))
	_check(_games[2]._place.scene_file_path == _games[0]._place.scene_file_path and _games[2]._dressed[0] == _games[0]._dressed[0], "no mesmo cenário")

	print("o juiz cai")
	var score: Array = _games[1]._net.view.score.duplicate()
	_kill(0)
	await _until(func() -> bool: return [1, 2].all(func(i: int) -> bool: return _games[i]._judge == 1))
	_check(_sum(_games[1].sim.score) - _sum(score) in [0, 1] and _sum(score) >= 4, "a próxima pessoa segue do mesmo placar (%s)" % [score])
	var from: int = _games[1]._net.tick
	await _wait(1.5)
	_check(_games[1]._net.tick > from + 60 and _games[2]._net.confirmed > from + 30, "e a partida anda nos dois")
	await _come_back(0, url)
	await _until(func() -> bool: return _games[0]._net.confirmed >= 0 and not _games[1]._machine[0])
	_check(_judges() == [1, 1, 1], "quem abriu volta como convidado")
	_check(_shown(0) >= _sum(score), "com o placar de agora (%d pontos)" % _shown(0))

	print("a rede cai sem o app fechar")
	_bridge(2)._drop("queda de teste.")
	_check(_games[2]._banner._message.begins_with("Sem conexão"), "o convidado é avisado")
	await _until(func() -> bool: return _links[2].connected and not _games[2]._resync and _games[2]._net.confirmed >= 0)
	_check(_judges() == [1, 1, 1], "e volta para a mesma partida")
	await _wait(0.5)
	_bridge(1)._drop("queda de teste.")
	from = _games[1]._net.tick
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check(_games[1]._net.tick == from, "o juiz sem rede para")
	await _until(func() -> bool: return _links[1].connected and not _games[1]._resync and _games.all(func(m: Node3D) -> bool: return m._judging() or m._net.confirmed >= 0))
	_check(_same(func(m: Node3D) -> Variant: return m._judge), "e na volta há um juiz só: %s" % [_judges()])
	await _advances()

	print("o juiz reabre o app sem ninguém ter notado")
	var old: int = _games[0]._judge
	_games[old]._loaded.clear()
	_games[old]._start_at = VolleyMatch.WAITING
	await _until(func() -> bool: return _games[old]._start_at != VolleyMatch.WAITING and _games[old]._net.confirmed >= 0)
	_check(_same(func(m: Node3D) -> Variant: return m._judge) and _games[0]._judge != old, "outro assume e ele entra de novo (%d, era %d)" % [_games[0]._judge, old])
	_check(_shown(old) >= _sum(score), "com o placar de agora (%d pontos)" % _shown(old))
	await _advances()

	print("o app em segundo plano")
	old = _games[0]._judge
	_games[old].notification(NOTIFICATION_APPLICATION_PAUSED)
	_games[old].set_physics_process(false)
	var other := (old + 1) % SEATS
	from = _games[other]._net.tick
	await _wait(1.0)
	_check(_games[other]._judge != old and _games[other]._net.tick > from + 30, "o juiz passa a vez, e a partida não para (%d ticks em 1 s)" % (_games[other]._net.tick - from))
	var judge: Node3D = _games[_games[other]._judge]
	var spot_of: int = judge.places.find(old)
	await _until(func() -> bool: return judge._machine[spot_of])
	_check(not _links[judge.seat].bot_seats.has(old), "um bot joga por ele, sem o relay ter notado")
	_games[old].set_physics_process(true)
	await _until(func() -> bool: return not _games[old]._resync and _games[old]._net.confirmed >= 0 and not judge._machine[spot_of])
	_check(_same(func(m: Node3D) -> Variant: return m._judge), "na volta ele joga de novo, com um juiz só: %s" % [_judges()])
	await _advances()

	print("a revanche")
	await _finish()
	await get_tree().process_frame
	_check(_same(func(m: Node3D) -> Variant: return m.sim.score), "o mesmo placar depois das quedas: %s" % [_games[0].sim.score])
	_check(not _games[0]._again_button.disabled, "quem abriu a sala começa a próxima")
	_check(_games[1]._again_button.disabled and _games[1]._again_button.text == "Esperando Ana", "os outros esperam por ele")
	_check(Prefs.history().size() == 1, "uma linha no histórico (%d)" % Prefs.history().size())
	var first := Game.match_started_at
	var place: String = _games[0]._place.scene_file_path
	(_games[1]._result.find_child("Dress", true, false) as Button).pressed.emit()
	var shop: Node = get_tree().get_first_node_in_group(&"back_layer")
	_check(shop is ShopPanel, "o resultado abre a loja")
	_links[1].wear({"top": "top_hoodie"})
	_games[0]._again()
	await _until(func() -> bool: return _games.all(func(m: Node3D) -> bool: return m._number == 2 and (m._judging() or m._net.confirmed >= 0)))
	await get_tree().process_frame
	_check(not is_instance_valid(shop), "que fecha quando a próxima começa")
	_check(_games.all(func(m: Node3D) -> bool: return m._dressed[m.places.find(1)] == {"top": "top_hoodie"}), "com o visual novo em todas as telas")
	_check(_judges() == [0, 0, 0], "e é o juiz dela")
	_check(_same(func(m: Node3D) -> Variant: return [m.match_seed, m.places, m._result.visible, m._scores[0].text, m._scores[1].text]) and _shown(1) == 0 and not _games[1]._result.visible, "do zero a zero, sem o resultado na tela")
	_check(_same(func(m: Node3D) -> Variant: return m._place.scene_file_path) and _games[0]._place.scene_file_path != place, "em outro cenário, o mesmo em todas")
	_check(Game.match_started_at > first, "e é outra partida, com outro prêmio")
	await _advances()

	print("a rede não volta mais")
	_links[2].opponent_left.emit()
	from = _games[2]._net.tick
	await _wait(0.5)
	_check(_games[2]._judging() and _games[2]._net.tick > from + 15 and _games[2]._machine == [true, false, true, true], "os bots terminam a partida com quem ficou sozinho")


## Leva a partida até o cartão do fim em todas as telas: o placar pula para o último ponto.
func _finish(score := [6, 6]) -> void:
	var judge: Node3D = _games[_games[0]._judge]
	await _until(func() -> bool: return judge.sim.phase == VolleySim.Phase.RALLY)
	judge.sim.score = score
	await _until(func() -> bool: return _games.all(func(m: Node3D) -> bool: return m._result.visible))
	await _wait(0.1)


## A partida anda em todos os aparelhos.
func _advances() -> void:
	# Um instante para quem trocou de juiz acertar o relógio com o dele.
	var sent := _links.map(func(l: Node) -> int: return l.live_stats["copies"])
	await _wait(1.0)
	var rate := range(SEATS).map(func(i: int) -> int: return _links[i].live_stats["copies"] - sent[i])
	_check(rate.max() <= 30, "sem passar do que o relay aceita: %s mensagens em 1 s" % [rate])
	var at := _games.map(func(m: Node3D) -> int: return m._net.tick)
	await _wait(1.5)
	var walked := range(SEATS).map(func(i: int) -> int: return _games[i]._net.tick - at[i])
	_check(walked.min() > 45, "e a partida anda nos três: %s ticks em 1,5 s" % [walked])
	var behind := _games.filter(func(m: Node3D) -> bool: return not m._judging()).map(func(m: Node3D) -> int: return roundi(m._net._far))
	_check(behind.max() <= 25, "com os outros a %s ticks do presente" % [behind])


func _judges() -> Array:
	return _games.map(func(m: Node3D) -> int: return m._judge)


## Os pontos na tela do aparelho `i`.
func _shown(i: int) -> int:
	return int(_games[i]._scores[0].text) + int(_games[i]._scores[1].text)


func _sum(score: Array) -> int:
	return score[0] + score[1]


## "Ponto!" quando o ponto foi do time de quem segura o aparelho.
func _words_fit(i: int) -> bool:
	for k in range(1, _told[i].size()):
		# O placar que a prova pôs não é um ponto.
		if int(_told[i][k][0][0]) + int(_told[i][k][0][1]) - int(_told[i][k - 1][0][0]) - int(_told[i][k - 1][0][1]) != 1:
			continue
		var team := int(_told[i][k][0][1] != _told[i][k - 1][0][1])
		if _told[i][k][1] != ("Ponto!" if team == _games[i].me.team else "Ponto deles"):
			print([i, _told[i]])
			return false
	return true
