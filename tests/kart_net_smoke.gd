extends "res://tests/room_smoke.gd"

## Uma corrida de kart em rede, de verdade: três aparelhos no mesmo processo, cada um com
## o seu `net_link.gd` e a cena da corrida num mundo só dele, contra um relay.
##
##   node tools/test.mjs kart_net_smoke
##
## Com `EXPECT_UDP` o canal UDP está no ar e as poses têm de ir por ele; sem, elas vão
## pelo relay. O tempo é o de verdade: a rede não anda mais depressa com `--fixed-fps`.
##
## O que se cobra: a mesma pista, grade, nomes e visuais; a largada junta; cada kart no
## mesmo lugar em todos os aparelhos; e a mesma classificação, com os mesmos tempos.
##
## Com `volta` depois de `--`, o que se cobra é a queda: o convidado e, depois, quem abriu
## a sala têm o app encerrado no meio da corrida, viram bot de onde estavam e voltam para
## o próprio kart; um aparelho perde e recupera a rede sem fechar; e a revanche.
##
## Com `campeonato`, as quatro corridas: as mesmas pistas, os mesmos pontos e o mesmo
## pódio em todos os aparelhos, com um convidado que cai e volta só na corrida seguinte, e
## quem abriu a sala fora na hora de começar a próxima.
##
## Com `itens`, os itens: cada lançamento e cada golpe aparece em todos os aparelhos, quem
## cai e volta vê o que está na pista, a corrida solta com 10% das poses perdidas, e quantas
## mensagens por segundo saem de quem dirige os bots.

##
## Com `saltos`, a pista de fliperama: o arco dos saltos visto dos outros aparelhos, e as
## bolas de aço no mesmo lugar em todos.

const KartMatch := preload("res://scenes/kart_match.gd")
const K := KartItems.Kind

## O maior passo de cada kart num tick, em qualquer tela, desde [method _watch].
var _steps := {}
var _last_seen := {}
## Os golpes que cada aparelho viu, na prova dos itens: `[assento, item, de quem]`.
var _hits: Array = [[], [], []]
## As caixas ficam fora da pista, para só acontecer o que a prova manda.
var _quiet := false
var _free_box := -1
## O que saiu do primeiro aparelho em cada tick, e o pior segundo.
var _sent: Array[int] = []
var _busiest := 0


## Guarda os golpes, além de os desenhar.
class Log extends KartItemView:
	var hits: Array = []

	func _init(race: Node3D, into: Array) -> void:
		super(race.items, race.curve, race.karts, race._paint)
		hits = into

	func show_event(event: Array) -> void:
		super(event)
		if event[0] == &"hit":
			hits.append(event.slice(1))


func _init() -> void:
	game = &"kart"
	title = "kart em rede"
	capacity = 6
	var state := preload("res://autoload/game_state.gd")
	limit = 150.0 if "campeonato" in OS.get_cmdline_user_args() else 90.0
	option = state.kart_option(state.KART_CUP if "campeonato" in OS.get_cmdline_user_args() else 6 if "saltos" in OS.get_cmdline_user_args() else 3, 2, 12345, limit > 90.0 or "itens" in OS.get_cmdline_user_args())
	looks = [{"kart": "kart_wood", "kart_parts": "120"}, {}, {"top": "x", "kart_parts": "212"}]


func _probe(url: String) -> void:
	if "volta" in OS.get_cmdline_user_args():
		await _probe_return(url)
	elif "campeonato" in OS.get_cmdline_user_args():
		await _probe_cup(url)
	elif "itens" in OS.get_cmdline_user_args():
		await _probe_items(url)
	elif "saltos" in OS.get_cmdline_user_args():
		await _probe_leaps()
	else:
		await _probe_race()


func _dump(race: Node3D) -> Array:
	return [race.player, race._number, race._start_at, race._resync, race._holders, race.link.bot_seats, race._ranked]


func _probe_race() -> void:
	print("a mesma corrida")
	# O terceiro carrega a pista um segundo depois.
	_open(0)
	_open(1)
	await _wait(1.0)
	_check(_games[0]._start_at == KartMatch.WAITING, "ninguém larga antes de todos carregarem")
	_open(2)
	await _until(func() -> bool: return _games.all(func(r: Node3D) -> bool: return r._start_at != KartMatch.WAITING))
	_check(_same(func(r: Node3D) -> Variant: return [r.track, r.level, r.race_seed]), "pista, nível e semente")
	_check(_games[0].track == "serra" and _games[0].level == 2, "os que quem abriu escolheu")
	_check(_same(func(r: Node3D) -> Variant: return r._grid_order()), "a mesma grade: %s" % [_games[0]._grid_order()])
	_check(_games[0]._grid_order().slice(0, 3).all(func(i: int) -> bool: return i >= 3), "com os bots na frente")
	_check(_same(func(r: Node3D) -> Variant: return range(6).map(r._name_of)), "os mesmos nomes: %s" % [range(6).map(_games[0]._name_of)])
	_check(_same(func(r: Node3D) -> Variant: return range(6).map(func(i: int) -> Dictionary: return r._look_of(i, r.race_seed * 31 + i))), "e os mesmos visuais")
	_check(range(SEATS).all(func(i: int) -> bool: return _games[i].player == i), "cada um no kart da sua cadeira")
	var starts := _games.map(func(r: Node3D) -> int: return r._start_at)
	_check(starts.max() - starts.min() < 150, "largada com %d ms de diferença" % (starts.max() - starts.min()))

	_check_parts()

	print("na pista")
	await _until(func() -> bool: return _games.all(func(r: Node3D) -> bool: return r._count <= 0.0))
	await _wait(2.0)
	var errors: Array[float] = []
	var back := 0
	var seen := {}
	for sample in 480:
		await get_tree().physics_frame
		for i in 6:
			var owner: int = i if i < SEATS else 0
			for device in SEATS:
				if device == owner:
					continue
				var kart: Kart = _games[device].karts[i]
				errors.append(kart.global_position.distance_to(_games[owner].karts[i].global_position))
				var key := device * 10 + i
				if seen.has(key):
					back += int((kart.global_position - seen[key]).dot(kart.physics.forward()) < -0.05)
				seen[key] = kart.global_position
	errors.sort()
	_check(errors[errors.size() / 2] < 1.5, "cada kart a %.2f m de onde está (mediana), %.2f no pior 1%%" % [errors[errors.size() / 2], errors[int(errors.size() * 0.99)]])
	_check(back == 0, "e nenhum anda para trás (%d)" % back)
	var moved: Array = range(6).map(func(i: int) -> float: return _games[1].race.racers[i].distance)
	_check(moved.min() > _games[1].race.length + 20.0, "todos correm: %s m" % [moved.map(func(d: float) -> int: return roundi(d))])
	_games[0].go_back()
	var held: Vector3 = _games[0].kart.global_position
	await _wait(0.5)
	_check(not _games[0].kart.global_position.is_equal_approx(held), "a pergunta de sair não para a corrida")
	_games[0]._leave._dismiss()

	print("a chegada")
	for i: int in [4, 1, 0, 5, 2, 3]:
		_near_end(i)
		await _wait(0.7)
	await _until(func() -> bool: return _games.all(func(r: Node3D) -> bool: return r._result.visible and r._ranked == 6))
	await _wait(0.2)
	_check(_same(func(r: Node3D) -> Variant: return r.race.order()), "a mesma classificação: %s" % [_games[0].race.order()])
	_check(_same(func(r: Node3D) -> Variant: return range(6).map(func(i: int) -> String: return KartHud.clock(r.race.finish_time(i)))), "com os mesmos tempos")
	_check(_same(func(r: Node3D) -> Variant: return r._result_rows.get_children().filter(func(c: Node) -> bool: return not c.is_queued_for_deletion()).map(func(c: Node) -> String: return c.text)), "e a mesma tabela em todos")
	_check(range(SEATS).all(func(i: int) -> bool: return _games[i]._result_header.place == _games[0].race.place_of(i)), "cada um com o seu lugar no cartão")

	var stats: Array = _links.map(func(l: Node) -> Dictionary: return l.live_stats)
	if OS.has_environment("EXPECT_UDP"):
		_check(stats.all(func(s: Dictionary) -> bool: return s["udp"] > s["relay"] * 3), "as poses foram pelo canal UDP: %s" % [stats])
	else:
		_check(stats.all(func(s: Dictionary) -> bool: return s["udp"] == 0 and s["relay"] > 100), "sem o canal, tudo pelo relay: %s" % [stats])

	# No fim: a recusa fecha a rede do convidado.
	# A versão antiga lê o número da sala de outro jeito e abriria outra pista.
	var refusals: Array[String] = []
	_links[1].join_failed.connect(func(reason: String) -> void: refusals.append(reason))
	var invite: Dictionary = _links[0]._welcome()
	var old_code: String = _links[0]._expected_code
	_check(str(invite["code"]) != old_code, "a versão antiga não aceita o convite novo")
	invite["code"] = old_code
	_links[1]._on_welcome(invite)
	_check(refusals == ["Os dois aparelhos precisam da mesma versão do app."], "e a nova recusa o convite antigo")


func _probe_leaps() -> void:
	for i in SEATS:
		_open(i)
	await _until(func() -> bool: return _games.all(func(r: Node3D) -> bool: return r._start_at != KartMatch.WAITING and r._count <= 0.0))
	_check(_games.all(func(r: Node3D) -> bool: return r.track == "fliperama" and r.hazards != null), "os três abrem o Fliperama")
	print("os saltos")
	var flights := {}
	var apart: Array[float] = []
	var sunk := 0.0
	var jolt := 0.0
	var balls := 0.0
	var before := {}
	for tick in 60 * 22:
		await get_tree().physics_frame
		for k in _games[0].hazards.balls.size():
			var sides: Array = _games.map(func(r: Node3D) -> float: return r.hazards.ball_side(r.hazards.balls[k], r.race.time))
			balls = maxf(balls, sides.max() - sides.min())
		for i in 6:
			var owner: int = i if i < SEATS else 0
			for device in SEATS:
				if device == owner:
					continue
				var race: Node3D = _games[device]
				var kart: Kart = race.karts[i]
				var offset: float = race.curve.get_closest_offset(kart.global_position)
				var floor_y: float = (race._frame(offset)[0] as Vector3).y + race.hazards.climb(offset)
				var height := kart.global_position.y - floor_y
				sunk = minf(sunk, height)
				var key := device * 10 + i
				if height > KartHazards.ALOFT:
					flights[key] = true
					# O dono no mesmo ponto da pista: o atraso ao longo dela a outra prova já cobra.
					apart.append(absf(kart.global_position.y - _games[owner].karts[i].global_position.y))
				# A velocidade para cima não muda de repente no meio do arco.
				var y := kart.global_position.y
				var was: Array = before.get(key, [])
				if was.size() == 2 and height > KartHazards.ALOFT and was[1] != INF:
					jolt = maxf(jolt, absf((y - was[0]) - was[1]))
				before[key] = [y, y - was[0] if was.size() > 0 and height > KartHazards.ALOFT else INF]
	apart.sort()
	_check(flights.size() == 12, "todos saltam, em todas as telas (%d de 12)" % flights.size())
	_check(apart[apart.size() / 2] < 0.4, "à altura em que o dono os vê: %.2f m de diferença (mediana), %.2f no pior 5%%" % [apart[apart.size() / 2], apart[int(apart.size() * 0.95)]])
	_check(sunk > -0.15, "nenhum afunda no chão (%.2f m)" % sunk)
	_check(jolt < 0.25, "nem treme no ar: a subida muda no máximo %.2f m de um tick para o outro" % jolt)
	_check(balls < 0.5, "as bolas de aço no mesmo lugar em todas as telas (%.2f m)" % balls)


func _probe_return(url: String) -> void:
	for i in SEATS:
		_open(i)
	await _until(func() -> bool: return _games.all(func(r: Node3D) -> bool: return r._start_at != KartMatch.WAITING and r._count <= 0.0))
	await _wait(3.0)

	_check_parts()

	print("o convidado cai")
	_watch()
	var before: float = _games[0].race.racers[2].distance
	_kill(2)
	await _until(func() -> bool: return [0, 1].all(func(i: int) -> bool: return _games[i]._holders[2] == 0))
	await _wait(2.0)
	_check(_games[0].race.racers[2].distance > before + 15.0, "o bot segue de onde ele estava (de %d a %d m)" % [before, _games[0].race.racers[2].distance])
	_check(_apart(2, [0, 1]) < 3.0, "e os dois que ficaram veem o mesmo (%.2f m)" % _apart(2, [0, 1]))
	_check(_steps[2] < 3.0, "sem pulo na troca: %.2f m no maior passo" % _steps[2])
	_check(_games[1]._banner._message.begins_with("Caio saiu"), "com o aviso: %s" % _games[1]._banner._message)
	_check([0, 1].all(func(i: int) -> bool: return _tune(i, 2) == _tune_of("212")), "e com as peças dele")

	print("e volta")
	await _come_back(2, url)
	await _wait(0.1)
	_check(_games[2]._number == 1 and _games[2].race.time > 5.0, "no meio da corrida (%.1f s)" % _games[2].race.time)
	await _wait(1.5)
	_check(_games.all(func(r: Node3D) -> bool: return r._holders[2] == 2), "dirigindo o próprio kart, para todos")
	_check(_games[2].race.racers[2].distance > before + 15.0, "do lugar aonde o bot o levou (%d m)" % _games[2].race.racers[2].distance)
	_check(_steps[2] < 3.0, "sem voltar para a grade: %.2f m no maior passo" % _steps[2])
	_check_parts()
	_check(_apart(2, [0, 1, 2]) < 3.0, "e no mesmo lugar em todas as telas (%.2f m)" % _apart(2, [0, 1, 2]))

	print("quem abriu a sala, que dirige os bots, cai")
	_watch()
	var bots: Array = [3, 4, 5].map(func(i: int) -> float: return _games[1].race.racers[i].distance)
	_kill(0)
	await _until(func() -> bool: return [1, 2].all(func(i: int) -> bool: return _games[i]._holders == [1, 1, 2, 1, 1, 1]))
	await _wait(2.0)
	_check([3, 4, 5].all(func(i: int) -> bool: return _games[2].race.racers[i].distance > bots[i - 3] + 15.0), "os bots continuam, por outro aparelho")
	_check([0, 3, 4, 5].all(func(i: int) -> bool: return _steps[i] < 3.0 and _apart(i, [1, 2]) < 3.0), "sem pulo e iguais nas duas telas: %s" % [_steps])
	await _come_back(0, url)
	await _wait(1.5)
	_check(_games.all(func(r: Node3D) -> bool: return r._holders == [0, 1, 2, 0, 0, 0]), "ele volta e retoma o kart e os bots")
	_check(range(6).all(func(i: int) -> bool: return _steps[i] < 3.0 and _apart(i, [0, 1, 2]) < 3.0), "de onde estavam: %s" % [_steps])

	print("a rede cai sem o app fechar")
	_watch()
	var mine: Vector3 = _games[1].kart.global_position
	_bridge(1)._drop("queda de teste.")
	_check(_games[1]._resync and _games[1]._banner._message.begins_with("Sem conexão"), "quem caiu é avisado")
	var ticks := Engine.get_physics_frames()
	await _wait(0.4)
	_check(_games[1].kart.global_position.distance_to(mine) > 2.0, "e continua correndo (%.1f m em %d ticks, a %.1f m/s)" % [_games[1].kart.global_position.distance_to(mine), Engine.get_physics_frames() - ticks, _games[1].kart.physics.speed])
	_check(range(6).map(func(i: int) -> int: return _games[1].karts[i].collision_layer) == [0, 1, 0, 0, 0, 0], "sem bater nos karts parados pela queda")
	await _until(func() -> bool: return _links[1].connected and not _games[1]._resync)
	await _wait(1.5)
	_check(_games[1].karts.all(func(each: Kart) -> bool: return each.collision_layer == 1), "que voltam a ser sólidos com a rede")
	_check(_games.all(func(r: Node3D) -> bool: return r._holders == [0, 1, 2, 0, 0, 0]), "a rede volta e cada um está no seu kart")
	_check(range(6).all(func(i: int) -> bool: return _apart(i, [0, 1, 2]) < 3.0), "no mesmo lugar em todas as telas: %s" % [range(6).map(func(i: int) -> String: return "%.1f" % _apart(i, [0, 1, 2]))])

	print("o app em segundo plano")
	_watch()
	var away := _games[0]
	bots = [0, 3, 4, 5].map(func(i: int) -> float: return _games[1].race.racers[i].distance)
	away.notification(NOTIFICATION_APPLICATION_PAUSED)
	away.set_physics_process(false)
	await _wait(0.5)
	_check([1, 2].all(func(i: int) -> bool: return _games[i]._holders == [1, 1, 2, 1, 1, 1]), "quem dirige os bots sai, e outro os assume na hora: %s" % [_games[1]._holders])
	_check(_links[1].bot_seats == PackedInt32Array([3, 4, 5]), "sem o relay ter notado")
	await _wait(2.0)
	_check([0, 3, 4, 5].all(func(i: int) -> bool: return _apart(i, [1, 2]) < 3.0) and range(4).all(func(k: int) -> bool: return _games[2].race.racers[[0, 3, 4, 5][k]].distance > bots[k] + 15.0), "e todos continuam correndo")
	# No celular o relay derruba quem dorme, e o app só descobre ao acordar.
	_bridge(0)._drop("queda de teste.")
	away.set_physics_process(true)
	away.notification(NOTIFICATION_APPLICATION_RESUMED)
	var left: float = _games[1].race.racers[0].distance
	await _until(func() -> bool: return not away._resync)
	await _wait(1.5)
	_check(away.race.racers[0].distance > left - 2.0, "o kart continua de onde o bot o deixou (de %d a %d m)" % [left, away.race.racers[0].distance])
	_check(_games.all(func(r: Node3D) -> bool: return r._holders == [0, 1, 2, 0, 0, 0]), "na volta ele retoma o kart e os bots")
	_check(range(6).all(func(i: int) -> bool: return _apart(i, [0, 1, 2]) < 3.0), "no mesmo lugar em todas as telas: %s" % [range(6).map(func(i: int) -> String: return "%.1f" % _apart(i, [0, 1, 2]))])
	_games[2].set_physics_process(false)
	await _wait(1.6)
	_check([0, 1].all(func(i: int) -> bool: return _games[i]._holders[2] == 0), "quem se cala sem avisar também tem um bot no lugar")
	_games[2].set_physics_process(true)
	await _wait(1.0)
	_check(_games.all(func(r: Node3D) -> bool: return r._holders[2] == 2), "até voltar")

	print("só duas pessoas, e quem dirige os bots dorme até o relay o derrubar")
	_kill(2)
	await _until(func() -> bool: return _games[0]._holders[2] == 0 and _links[1].bot_seats.has(2))
	await _wait(1.0)
	away.notification(NOTIFICATION_APPLICATION_PAUSED)
	# O Android ainda dá alguns quadros ao app antes de o congelar.
	await _wait(1.0)
	_check(_games[1]._holders == [1, 1, 1, 1, 1, 1], "os quadros antes de congelar não retomam os karts: %s" % [_games[1]._holders])
	away.process_mode = Node.PROCESS_MODE_DISABLED
	_links[0].process_mode = Node.PROCESS_MODE_DISABLED
	_bridge(0)._close_socket()
	var asleep: float = _games[1].race.racers[0].distance
	await _until(func() -> bool: return _links[1].bot_seats.has(0))
	await _wait(2.0)
	left = _games[1].race.racers[0].distance
	_check(left > asleep + 15.0, "o bot leva o kart dele (de %d a %d m)" % [asleep, left])
	away.process_mode = Node.PROCESS_MODE_INHERIT
	_links[0].process_mode = Node.PROCESS_MODE_INHERIT
	away.notification(NOTIFICATION_APPLICATION_RESUMED)
	await _until(func() -> bool: return _links[0].connected and not away._resync)
	await _wait(1.0)
	_check(away.race.racers[0].distance > left - 2.0, "e ele o retoma dali (de %d a %d m)" % [left, away.race.racers[0].distance])
	await _come_back(2, url)
	await _wait(1.5)
	_check(_games.all(func(r: Node3D) -> bool: return r._holders == [0, 1, 2, 0, 0, 0]), "com todos de volta nos seus karts")

	print("a revanche")
	_near_end(0)
	await _until(func() -> bool: return _games[0]._result.visible)
	await get_tree().process_frame
	_check(_games[0]._again_button.disabled and _games[0]._again_button.text == "Esperando a chegada", "quem abriu espera as outras pessoas chegarem")
	for i in range(1, 6):
		_near_end(i)
	await _until(func() -> bool: return _games.all(func(r: Node3D) -> bool: return r._result.visible and r._ranked == 6))
	await get_tree().process_frame
	_check(_same(func(r: Node3D) -> Variant: return r.race.order()), "a mesma classificação depois das quedas: %s" % [_games[0].race.order()])
	_check(not _games[0]._again_button.disabled, "e começa a próxima")
	_check(_games[1]._again_button.disabled and _games[1]._again_button.text == "Esperando Ana", "os outros esperam por ele")
	_check(Prefs.history().size() == 1, "uma linha no histórico (%d)" % Prefs.history().size())

	# Trocado no resultado: a corrida que acabou não muda, a próxima abre com ele.
	var shops: Array[Control] = []
	for each in _games:
		var dress: Button = each._result.find_child("Dress", true, false)
		_check(dress != null and dress.is_visible_in_tree(), "o resultado oferece trocar o visual")
		dress.pressed.emit()
		shops.append(get_tree().get_nodes_in_group(&"back_layer").back())
	_links[0].wear({"kart": "kart_formula", "kart_parts": "001"})
	_links[2].wear({"kart": "kart_tubarao", "kart_parts": "100"})
	await _until(func() -> bool: return _links.all(func(l: Node) -> bool: return l.look_of(0).get("kart") == "kart_formula" and l.look_of(2).get("kart") == "kart_tubarao"))
	await get_tree().process_frame
	_check_parts()
	var first := Game.match_started_at
	_games[0]._again()
	await _until(func() -> bool: return _games.all(func(r: Node3D) -> bool: return r._number == 2))
	await _wait(0.2)
	_check(shops.all(func(shop: Variant) -> bool: return not is_instance_valid(shop)), "a loja aberta fecha quando a próxima começa")
	_check(range(SEATS).all(func(d: int) -> bool: return _tune(d, 0) == _tune_of("001") and _tune(d, 1) == _tune_of("") and _tune(d, 2) == _tune_of("100")), "com as peças novas em todas as telas")
	_check(_same(func(r: Node3D) -> Variant: return r._dressed) and _games[1]._dressed[0]["kart"] == "kart_formula", "e os karts novos")
	# A troca que ainda subia para a conta quando a corrida foi chamada.
	_links[1].wear({"kart_parts": "222"})
	await _wait(0.4)
	_check(_games[1]._count > 0.0 and range(SEATS).all(func(d: int) -> bool: return _tune(d, 1) == _tune_of("222")), "na contagem a troca ainda vale, para todos")
	var starts := _games.map(func(r: Node3D) -> int: return r._start_at)
	_check(starts.max() - starts.min() < 150, "todos largam juntos (%d ms)" % (starts.max() - starts.min()))
	_check(_same(func(r: Node3D) -> Variant: return [r.race_seed, r._grid_order(), r._result.visible]), "na mesma grade, com o resultado fora da tela")
	_check(Game.match_started_at > first, "e é outra partida, com outro prêmio")
	await _until(func() -> bool: return _games.all(func(r: Node3D) -> bool: return r._count <= 0.0))
	await _wait(2.0)
	_check(range(6).all(func(i: int) -> bool: return _apart(i, [0, 1, 2]) < 3.0 and _games[1].race.racers[i].lap <= 1 and not _games[1].race.finished(i)), "correndo do zero, iguais em todas as telas")

	print("o app reabre com a corrida mais velha que ele")
	var old: int = Time.get_ticks_msec() + 60000
	_games[2]._start_at = KartMatch.WAITING
	_games[2]._take_go(PackedInt32Array([2, _games[2].race_seed, old]).to_byte_array() + PackedByteArray([0]))
	await _wait(0.3)
	_check(_games[2]._start_at < 0 and _games[2].race.time > 60.0, "e entra nela, sem ficar esperando (%d s)" % _games[2].race.time)

	print("a rede não volta mais")
	_links[2].opponent_left.emit()
	await _wait(0.3)
	_check(_games[2]._holders == [2, 2, 2, 2, 2, 2], "os bots terminam a corrida com quem ficou sozinho")


func _probe_cup(url: String) -> void:
	# Com itens, mas sem caixas: aqui o que se prova é a troca de corrida.
	_quiet = true
	for i in SEATS:
		_open(i)
	await _until(func() -> bool: return _games.all(func(r: Node3D) -> bool: return r._start_at != KartMatch.WAITING))
	var cup: KartCup = _games[0].cup
	_check(_same(func(r: Node3D) -> Variant: return [r.cup.tracks, r.track, r.race_seed, r.cup.level]), "as mesmas quatro pistas: %s" % [cup.tracks])
	_check(_same(func(r: Node3D) -> Variant: return r._grid_order()) and _games[0]._grid_order().slice(0, 3).all(func(i: int) -> bool: return i >= 3), "a primeira largada com os bots na frente")

	print("corrida 1, com todos")
	await _until(_racing)
	for each in _games:
		each.items.put(7, K.DOMINO, 4, [each.race.length * 0.5, 0.0, 0.0, 0.0])
	await _cross([1])
	_check(_games[1]._result.visible and not _games[1]._closed and _games[1]._again_button.text == "Esperando Ana", "quem chega antes vê os tempos, e a classificação ainda não fecha")
	await _cross([0, 2])
	await _until(func() -> bool: return _games.all(func(r: Node3D) -> bool: return r._closed and r._result.visible))
	await get_tree().process_frame
	_check(_games[0]._arrived() < 6, "a classificação fecha com bots ainda na pista (%d chegaram)" % _games[0]._arrived())
	_check_table(1)
	_check(_games[0].cup.rounds[0].slice(0, 3) == [1, 0, 2], "na ordem da chegada: %s" % [_games[0].cup.rounds[0]])
	_check(_games[0]._again_button.text.begins_with("Próxima corrida: ") and not _games[0]._again_button.disabled and _games[1]._again_button.disabled, "e quem abriu a sala chama a próxima (%s)" % _games[0]._again_button.text)
	_check(Prefs.kart_cup().is_empty(), "nada disso vai para o disco")

	print("corrida 2: um convidado caiu, e só volta com ela andando")
	_kill(2)
	await _until(func() -> bool: return _links[0].bot_seats.has(2) and _links[1].bot_seats.has(2))
	_games[0]._again()
	await _until(func() -> bool: return [0, 1].all(func(i: int) -> bool: return _games[i]._number == 2 and _games[i]._start_at != KartMatch.WAITING))
	await get_tree().physics_frame
	await get_tree().process_frame
	_check([0, 1].all(func(i: int) -> bool: return _games[i]._intro.visible and _games[i]._intro_name.text == Game.KART_TRACKS[cup.tracks[1]]["label"]), "a tela da próxima pista nos dois")
	await _until(func() -> bool: return [0, 1].all(func(i: int) -> bool: return _games[i]._count <= 0.0))
	_check([0, 1].all(func(i: int) -> bool: return not _games[i]._intro.visible), "que sai antes da largada")
	_check(_games[0].track == _games[1].track and _games[0].track == Game.KART_TRACKS[cup.tracks[1]]["track"], "a sala muda de pista: %s" % _games[1].track)
	_check(_games[0]._grid_order() == _games[1]._grid_order() and _games[0]._grid_order()[5] == 1, "e quem lidera larga em último: %s" % [_games[1]._grid_order()])
	_check(_games[0].items.things.is_empty() and _games[1].items.things.is_empty() and _games[0].items.boxes.map(func(b: KartItems.Box) -> float: return b.offset) == _games[1].items.boxes.map(func(b: KartItems.Box) -> float: return b.offset), "com as caixas da pista nova, e nada do que ficou na outra")
	_check(absi(_games[0]._start_at - _games[1]._start_at) < 150, "todos juntos (%d ms)" % absi(_games[0]._start_at - _games[1]._start_at))
	_check([0, 1].all(func(i: int) -> bool: return _tune(i, 2) == _tune_of("212")), "e o bot na cadeira de quem caiu larga com as peças dele")
	await _wait(1.0)
	await _come_back(2, url)
	await _wait(1.5)
	_check(_same(func(r: Node3D) -> Variant: return [r._number, r.track, r.cup.rounds]) and _games[2].items.boxes.size() == _games[0].items.boxes.size(), "quem volta entra na corrida certa, com os pontos da anterior: %s" % [_games[2].cup.rounds])
	_check(_games[2]._holders[2] == 2 and _apart(2, [0, 1, 2]) < 3.0, "no próprio kart (%.2f m)" % _apart(2, [0, 1, 2]))

	print("quem abriu a sala cai antes de fechar a classificação")
	await _cross([1, 2])
	_check(not _games[1]._closed, "sem ele chegar, ela espera")
	_kill(0)
	await _until(func() -> bool: return [1, 2].all(func(i: int) -> bool: return _links[i].bot_seats.has(0) and _games[i]._closed))
	await get_tree().process_frame
	_check(_games[1].cup.rounds == _games[2].cup.rounds and _table(1) == _table(2), "outro aparelho a fecha, igual nos dois: %s" % [_games[1].cup.rounds])
	_check("Ana" in _table(1), "quem caiu continua com o nome na tabela")
	_check(_games[1].cup.points_of(0) > KartCup.POINTS[_games[1].cup.rounds[0].find(0)], "e quem caiu pontua pelo bot (%d pontos)" % _games[1].cup.points_of(0))
	_check(_games[1]._again_button.text.begins_with("Próxima corrida: ") and not _games[1]._again_button.disabled and _games[2]._again_button.text == "Esperando Beto", "a próxima pessoa ganha o botão")
	await _come_back(0, url)
	await _wait(0.5)
	_check(_games[0]._closed and not _games[0]._result.visible, "ele volta para o fim da corrida, já classificada")
	await _cross([0])
	_check_table(2)
	_check(not _games[0]._again_button.disabled and _games[1]._again_button.disabled, "e o botão é dele de novo")
	_check(_games[0]._result_header.place == _games[0].cup.rounds[1].find(0) + 1, "com o lugar da classificação no cartão (%dº)" % _games[0]._result_header.place)

	print("corrida 3: quem dá a largada estava sem rede e não sabia")
	_links[0].connected = false
	_games[0]._again()
	_check(_games[0]._number == 3, "ele larga sozinho")
	_links[0].connected = true
	_bridge(0)._drop("queda de teste.")
	await _until(func() -> bool: return _links[0].connected and not _games[0]._resync and _games[0]._number == 2)
	await _wait(0.3)
	_check_table(2)
	_games[0]._again()
	await _until(_racing.bind(3))
	_check(_same(func(r: Node3D) -> Variant: return [r.track, r._grid_order(), r.cup.rounds]), "a rede volta, ele chama de novo, e todos largam em %s" % _games[1].track)
	await _cross([2, 0, 1])
	await _until(func() -> bool: return _games.all(func(r: Node3D) -> bool: return r._closed and r._result.visible))
	await get_tree().process_frame
	_check_table(3)

	print("corrida 4 e o pódio")
	_games[0]._again()
	await _until(_racing.bind(4))
	await _cross([2, 1, 0])
	await _until(func() -> bool: return _games.all(func(r: Node3D) -> bool: return r._closed and r._result.visible))
	await get_tree().process_frame
	_check_table(4)
	_check(_games.all(func(r: Node3D) -> bool: return r.cup.over() and r._again_button.text == "Ver o pódio" and not r._again_button.disabled), "cada um abre o pódio no seu")
	for each in _games:
		each._again()
	await get_tree().process_frame
	_check(_games.all(func(r: Node3D) -> bool: return r._podium.visible) and _same(func(r: Node3D) -> Variant: return r.cup.standings()), "com o mesmo campeão: %s" % _games[0]._name_of(_games[0].cup.standings()[0]))
	_check(_games[0]._again_button.text == "Novo campeonato" and _games[2]._again_button.text == "Esperando Ana", "e quem abriu a sala começa outro")
	_games[0]._again()
	await _until(_racing.bind(5))
	_check(_same(func(r: Node3D) -> Variant: return [r.cup.seed_value, r.cup.tracks, r.track, r.race_seed, r.cup.rounds, r._grid_order(), r._podium.visible]), "o mesmo para todos: %s" % [_games[1].cup.tracks])
	_check(_games[1].cup.rounds.is_empty() and _games[1].race_seed == _games[1].cup.seed_value and _games[1].cup.seed_value != cup.seed_value, "do zero, com outro sorteio")

	print("um pacote que não presta")
	var start: int = _games[1]._start_at
	for bad: PackedByteArray in [PackedByteArray(), PackedInt32Array([6, 9, 0]).to_byte_array(), PackedInt32Array([6, 9, 0]).to_byte_array() + PackedByteArray([1, 0, 0, 1, 2, 3, 4]),
			PackedInt32Array([6, 9, 0]).to_byte_array() + PackedByteArray([200, 1]), PackedInt32Array([6, 9, 0]).to_byte_array() + PackedByteArray([0])]:
		_games[1]._take_go(bad)
	_check(_games[1]._number == 5 and _games[1]._start_at == start, "não muda a corrida")


func _probe_items(url: String) -> void:
	for i in SEATS:
		_open(i)
	await _until(_racing)
	_check(_games.all(func(r: Node3D) -> bool: return r.items != null and r.pad.item != KartPad.NO_ITEMS), "a sala com itens tem itens em todos os aparelhos")
	_check(_same(func(r: Node3D) -> Variant: return r.items.boxes.map(func(b: KartItems.Box) -> Array: return [b.offset, b.side])), "com as caixas nos mesmos lugares (%d)" % _games[0].items.boxes.size())
	_quiet = true
	for i in SEATS:
		_listen(i)
	await _wait(2.0)
	_empty_hands()
	# Cada um no seu trecho, e os da prova longe dos bots.
	var row: float = _games[0].items.boxes[7].offset

	print("a caixa")
	_put(1, row - 6.0)
	_put(0, row + 90.0)
	_put(2, row + 60.0)
	var box: KartItems.Box = _games[1].items.boxes[7]
	for each in _games:
		each.items.boxes[7].side = 0.0
		each.items.boxes[7].wait = 0.0
	_free_box = 7
	await _until(func() -> bool: return box.wait > 0.0)
	await _wait(0.4)
	_free_box = -1
	_check(_games.all(func(r: Node3D) -> bool: return r.items.boxes[7].wait > 1.0), "quem a pega a tira de todas as telas")
	_check(_games[1].items.held[1] != KartItems.NONE and _same(func(r: Node3D) -> Variant: return r.items.held[1]), "e todos sabem o que ele tem na mão")
	_empty_hands()

	print("o Dominó")
	_put(1, row)
	await _use(1, K.DOMINO)
	await _until(func() -> bool: return _games.all(func(r: Node3D) -> bool: return r.items.things.size() == 1))
	_check(_same(func(r: Node3D) -> Variant: return r.items.things[0].id) and _same(func(r: Node3D) -> Variant: return r.items.spot(r.items.things[0])), "cai no mesmo lugar em todas as telas")
	# Em cima dele: os karts da prova andam sozinhos e desviam.
	_put(2, _games[2].items.spot(_games[2].items.things[0]).x)
	await _until(func() -> bool: return _games[2].karts[2].physics.spin_time > 0.0)
	await _until(func() -> bool: return _games.all(func(r: Node3D) -> bool: return r.karts[2].physics.spin_time > 0.0))
	await _wait(0.2)
	_check(_games.all(func(r: Node3D) -> bool: return r.items.things.is_empty()), "quem bate roda em todas, e o dominó some de todas")
	_check(_all_hits([[2, K.DOMINO, 1]]), "um golpe só, igual em todas")
	await _wait(1.0)
	_check(_games.all(func(r: Node3D) -> bool: return r.karts[2].physics.spin_time == 0.0), "e ele para de rodar em todas")

	print("a Torre")
	_put(1, row)
	await _use(1, K.ROOK)
	await _until(func() -> bool: return _games.all(func(r: Node3D) -> bool: return r.items.shield[1] > 0.0))
	_games[1].items.strike(1, K.BOWL, 0)
	await _wait(0.5)
	_check(_games.all(func(r: Node3D) -> bool: return r.items.shield[1] == 0.0) and _all_hits([]), "aparece em todas, segura o golpe e some de todas")

	print("a Bola de boliche")
	await _wait(1.8)  # a proteção de quem a Torre salvou
	_put(1, row + 8.0)
	_put(0, row - 6.0)
	await _use(0, K.BOWL)
	await _until(func() -> bool: return not _hits[1].is_empty())
	await _wait(0.4)
	_check(_all_hits([[1, K.BOWL, 0]]) and _games.all(func(r: Node3D) -> bool: return r.items.things.is_empty()), "derruba quem está na frente, e some de todas")
	_check(_games[0].hud._note.text == "Bola de boliche em Beto", "quem lançou fica sabendo: %s" % _games[0].hud._note.text)

	print("a Carta +4 e a Bola 8")
	await _wait(3.0)
	var order: Array = _games[0].race.order()
	var last: int = order[5]
	await _use(last, K.CARD)
	await _wait(0.6)
	_check(_all_hits(order.slice(0, 5).map(func(i: int) -> Array: return [i, K.CARD, last])), "a carta pega os cinco da frente, em todas")
	_check(_same(func(r: Node3D) -> Variant: return range(6).map(func(i: int) -> bool: return r.karts[i].physics.slow_time > 0.0)), "lentos em todas as telas")
	await _wait(2.5)
	_clear_hits()
	order = _games[0].race.order()
	last = order[5]
	await _use(last, K.EIGHT)
	await _until(func() -> bool: return _games.all(func(r: Node3D) -> bool: return r.items.things.size() == 1 and r.items.things[0].target != KartItems.NONE))
	_check(_same(func(r: Node3D) -> Variant: return r.items.things[0].target), "a Bola 8 acende em cima do mesmo líder (%s)" % _games[0]._name_of(_games[0].items.things[0].target))
	var leader: int = _games[0].items.things[0].target
	await _until(func() -> bool: return _games.all(func(r: Node3D) -> bool: return r.items.things.is_empty()))
	await _wait(0.4)
	_check(_hits[0].any(func(hit: Array) -> bool: return hit == [leader, K.EIGHT, last]) and _all_hits(_hits[0].duplicate()), "e cai nele em todas")

	print("quem dirige os bots cai com itens na pista e nas mãos")
	_empty_hands()
	_put(0, row + 40.0)
	await _use(0, K.DOMINO)
	_games[0].items.held[4] = K.PAWN
	await _wait(0.3)
	_check(_games[1].items.held[4] == K.PAWN, "os outros sabem o que o bot tem")
	_kill(0)
	await _until(func() -> bool: return [1, 2].all(func(i: int) -> bool: return _games[i]._holders == [1, 1, 2, 1, 1, 1]))
	await _wait(0.3)
	_check(_games[1].items.mine == [true, true, false, true, true, true], "outro aparelho assume os itens deles")
	await _use(1, K.DOMINO)
	await _wait(0.4)
	await _come_back(0, url)
	var before: Array = _ids(1)
	_check(before.size() > 0 and _ids(0) == before, "ele volta e vê o que está na pista: %d" % before.size())
	_listen(0)
	await _wait(1.0)
	_check(_games.all(func(r: Node3D) -> bool: return r._holders == [0, 1, 2, 0, 0, 0]) and _games[0].items.mine == [true, false, false, true, true, true], "e retoma os karts dele")

	print("a corrida solta, com 10% das poses perdidas")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in SEATS:
		_links[i].live_received.disconnect(_games[i]._on_live)
		_links[i].live_received.connect(_lossy.bind(i, rng))
	_quiet = false
	_clear_hits()
	_busiest = 0
	for k in 12:
		await _wait(1.0)
		# Mais itens do que as caixas dão, e usados na hora, para sobrar o que comparar.
		for i in 6:
			var items: KartItems = _games[_games[0]._holders[i]].items
			items.held[i] = [K.DOMINO, K.BOWL, K.CARD, K.DICE][(k + i) % 4]
			items.use(i)
	_quiet = true
	for i in 6:
		_games[_games[0]._holders[i]].items.held[i] = KartItems.NONE
	await _wait(0.8)
	var counts := _hits.map(func(all: Array) -> Array:
		var words := all.map(func(hit: Array) -> String: return str(hit))
		words.sort()
		return words)
	_check(_hits[0].size() > 8 and counts[0] == counts[1] and counts[1] == counts[2], "os mesmos golpes nas três telas: %s" % [_hits.map(func(all: Array) -> int: return all.size())])
	_check(range(6).all(func(i: int) -> bool: return _apart(i, [0, 1, 2]) < 4.0), "e os karts no mesmo lugar: %s" % [range(6).map(func(i: int) -> String: return "%.1f" % _apart(i, [0, 1, 2]))])
	_check(_ids(0) == _ids(1) and _ids(1) == _ids(2), "com as mesmas coisas na pista: %s" % [_games.map(func(r: Node3D) -> int: return r.items.things.size())])
	_check(_busiest <= 30, "%d mensagens no segundo mais cheio de quem dirige os bots" % _busiest)

	print("sozinho com cinco bots, todos usando itens sem parar")
	_kill(2)
	_kill(1)
	await _until(func() -> bool: return _games[0]._holders == [0, 0, 0, 0, 0, 0] and _links[0].bot_seats.size() == 5)
	_busiest = 0
	_sent.clear()
	for k in 40:
		for i in 6:
			_games[0].items.held[i] = [K.DOMINO, K.BOWL, K.CARD, K.DICE, K.EIGHT][(k + i) % 5]
			_games[0].items.use(i)
		await _wait(0.1)
	# Pelo UDP as poses não passam pelo relay: sobram as notícias.
	_check(_busiest > 5 and _busiest <= 30, "%d mensagens no segundo mais cheio, com o relay a cortar em 40" % _busiest)


## O registro dos golpes no aparelho `i`.
func _listen(i: int) -> void:
	var race := _games[i]
	race._items_view.free()
	race._items_view = Log.new(race, _hits[i])
	race.add_child(race._items_view)


func _lossy(seat: int, kind: int, stamp: int, body: PackedByteArray, i: int, rng: RandomNumberGenerator) -> void:
	if _games[i] != null and (kind != KartNet.POSE or rng.randf() >= 0.1):
		_games[i]._on_live(seat, kind, stamp, body)


## Todos os aparelhos viram estes golpes, em qualquer ordem. Depois disto a conta recomeça.
func _all_hits(wanted: Array) -> bool:
	var same := _hits.all(func(all: Array) -> bool:
		return all.size() == wanted.size() and wanted.all(func(hit: Array) -> bool: return all.has(hit)))
	if same:
		_clear_hits()
	return same


func _clear_hits() -> void:
	for all: Array in _hits:
		all.clear()


func _empty_hands() -> void:
	for each in _games:
		each.items.held.fill(KartItems.NONE)


func _ids(i: int) -> Array:
	var all: Array = _games[i].items.things.map(func(thing: KartItems.Thing) -> int: return thing.id)
	all.sort()
	return all


## O kart `i` usa `kind`, no aparelho que o calcula.
func _use(i: int, kind: int) -> void:
	# Os itens veem o kart onde ele estava no último tick.
	await _wait(0.05)
	_clear_hits()
	var items: KartItems = _games[_games[1]._holders[i]].items
	items.held[i] = kind
	items.use(i)


## O kart `i` andando a `at` m da linha, no meio da pista, na volta em que está.
func _put(i: int, at: float) -> void:
	var race: Node3D = _games[_games[1]._holders[i]]
	var frame: Array = race._frame(at)
	var racer: KartRace.Racer = race.race.racers[i]
	racer.lap = maxi(racer.lap, 1)
	racer.next = (int(at / (race.race.length / race.race.sections)) + 1) % race.race.sections
	race.karts[i].place(frame[0] + Vector3.UP * 0.3, frame[2])
	race.karts[i].physics.speed = 14.0


## A conta das peças do kart `i` no aparelho `device`, e a de uma montagem escrita.
func _tune(device: int, i: int) -> Array:
	return _numbers(_games[device].karts[i].physics.tune)


func _tune_of(text: String) -> Array:
	return _numbers(KartTune.of(KartTune.picks(text)))


func _numbers(tune: KartTune) -> Array:
	return KartTune.NAMES.keys().map(func(key: String) -> float: return tune.get(key))


## Cada pessoa corre com as peças dela, os bots com as sorteadas, e todos os aparelhos sabem.
func _check_parts() -> void:
	_check(range(SEATS).all(func(d: int) -> bool: return _tune(d, 0) == _tune_of("120") and _tune(d, 1) == _tune_of("") and _tune(d, 2) == _tune_of("212")), "cada pessoa com as suas peças, em todas as telas")
	var bots: Array = [3, 4, 5].map(func(i: int) -> Array: return _tune(0, i))
	_check(range(SEATS).all(func(d: int) -> bool: return [3, 4, 5].map(func(i: int) -> Array: return _tune(d, i)) == bots), "e os bots com as mesmas")


## Todos na corrida `number`, depois da contagem.
func _racing(number := 1) -> bool:
	return _games.all(func(r: Node3D) -> bool: return r._number == number and r._start_at != KartMatch.WAITING and r._count <= 0.0)


## As pessoas de `seats` cruzam a linha nesta ordem, e o cartão de cada uma abre.
func _cross(seats: Array) -> void:
	for i: int in seats:
		_near_end(i)
		await _until(func() -> bool: return _games[i].race.finished(i))
		await _wait(0.3)
	await _until(func() -> bool: return seats.all(func(i: int) -> bool: return _games[i]._result.visible))
	await get_tree().process_frame


## O texto do cartão do aparelho `i`.
func _table(i: int) -> Array:
	return _games[i]._result_rows.get_children().map(func(c: Node) -> String: return c.text)


func _check_table(races: int) -> void:
	_check(_same(func(r: Node3D) -> Variant: return r.cup.rounds) and _games[0].cup.rounds.size() == races, "a mesma classificação em todos, em %d corrida(s)" % races)
	_check(_table(0) == _table(1) and _table(1) == _table(2) and "Corrida %d de 4" % races in _table(0), "e a mesma tabela: %s" % [_games[0].cup.standings().map(func(i: int) -> String: return "%s %d" % [_games[0]._name_of(i), _games[0].cup.points_of(i)])])


## O kart `i` a poucos metros do fim, no aparelho que o calcula.
func _near_end(i: int) -> void:
	var race: Node3D = _games[_games[0]._holders[i]]
	var spot: Array = race._frame(race.curve.get_baked_length() - 6.0)
	race.race.racers[i].lap = race.laps
	race.race.racers[i].next = 0
	# Lado a lado: seis corpos no mesmo ponto não têm para onde se empurrar.
	race.karts[i].place(spot[0] + spot[1] * (i - 2.5) * 1.5 + Vector3.UP * 0.3, spot[2])
	race.karts[i].physics.speed = 12.0


## A maior distância entre onde os aparelhos de `devices` veem o kart `i`.
func _apart(i: int, devices: Array) -> float:
	var worst := 0.0
	for a: int in devices:
		for b: int in devices:
			worst = maxf(worst, _games[a].karts[i].global_position.distance_to(_games[b].karts[i].global_position))
	return worst


func _watch() -> void:
	_steps = {0: 0.0, 1: 0.0, 2: 0.0, 3: 0.0, 4: 0.0, 5: 0.0}
	_last_seen = {}


func _physics_process(_delta: float) -> void:
	if _quiet:
		for race in _games:
			if race != null and race.items != null:
				for k in race.items.boxes.size():
					if k != _free_box:
						race.items.boxes[k].wait = KartItems.BOX_BACK
	if not _links.is_empty() and _links[0] != null:
		_sent.append(_links[0].live_stats["copies"])
		if _sent.size() > 60:
			_busiest = maxi(_busiest, _sent[-1] - _sent.pop_front())
	if _steps.is_empty():
		return
	for device in _games.size():
		var race := _games[device]
		if race == null or race._start_at == KartMatch.WAITING:
			continue
		for i in 6:
			# Pela cena: quem volta começa outra, e o caminho até a grade não conta.
			var key := [race.get_instance_id(), i]
			var at: Vector3 = race.karts[i].global_position
			if _last_seen.has(key):
				_steps[i] = maxf(_steps[i], at.distance_to(_last_seen[key]))
			_last_seen[key] = at
