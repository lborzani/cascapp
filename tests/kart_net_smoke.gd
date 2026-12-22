extends Node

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

const NetLink := preload("res://autoload/net_link.gd")
const SCENE := preload("res://scenes/kart_match.tscn")
const KartMatch := preload("res://scenes/kart_match.gd")
const SEATS := 3
const NAMES := ["Ana", "Beto", "Caio"]
const LOOKS := [{"kart": "kart_wood"}, {}, {"top": "x"}]
const LIMIT := 90.0

var _links: Array[Node] = []
var _views: Array[SubViewport] = []
var _races: Array[Node3D] = []
var _failures := 0
## Uma sala por jeito de rodar: os dois usam o mesmo relay ao mesmo tempo.
var _code := "KARTVT" if "volta" in OS.get_cmdline_user_args() else "KARTNT"
## A chave da cadeira de quem caiu, como o app guarda em disco.
var _keys := {}
## O maior passo de cada kart num tick, em qualquer tela, desde [method _watch].
var _steps := {}
var _last_seen := {}


func _ready() -> void:
	var url := OS.get_environment("CHESS_RELAY_URL")
	if url.is_empty():
		print("CHESS_RELAY_URL não definida — pulando o kart em rede.")
		get_tree().quit(0)
		return
	get_tree().create_timer(LIMIT).timeout.connect(func() -> void:
		printerr("FALHOU: passou do prazo")
		for race in _races:
			if race != null:
				print([race.player, race._number, race._start_at, race._resync, race._holders, race.link.bot_seats, race._ranked])
		get_tree().quit(1))
	_run(url)


func _run(url: String) -> void:
	await get_tree().process_frame
	Game.mode = Game.Mode.ONLINE
	Game.game_id = Game.KART
	var ready := {}
	for i in SEATS:
		var link := _spawn(i, url)
		link.table_ready.connect(func(_seats: int) -> void: ready[i] = true)
		if i == 0:
			link.option = Game.kart_option(1, 2, 12345)
			link.host_relay(Game.KART, _code, false, 6)
			await _until(func() -> bool: return _bridge(0).state() == RelayBridge.State.WAITING)
		else:
			link.join_relay(_code, Game.KART)
			await _until(func() -> bool: return _bridge(i).seat() == i)
	await _until(func() -> bool: return _links[0].start_table(PackedInt32Array([3, 4, 5])))
	await _until(func() -> bool: return ready.size() == SEATS)
	if "volta" in OS.get_cmdline_user_args():
		await _probe_return(url)
	else:
		await _probe_race()
	for race in _races:
		race.queue_free()
	for link in _links:
		link.leave()
	await _wait(0.3)
	print("OK — kart em rede." if _failures == 0 else "%d teste(s) falharam." % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _probe_race() -> void:
	print("a mesma corrida")
	# O terceiro carrega a pista um segundo depois.
	_open(0)
	_open(1)
	await _wait(1.0)
	_check(_races[0]._start_at == KartMatch.WAITING, "ninguém larga antes de todos carregarem")
	_open(2)
	await _until(func() -> bool: return _races.all(func(r: Node3D) -> bool: return r._start_at != KartMatch.WAITING))
	_check(_same(func(r: Node3D) -> Variant: return [r.track, r.level, r.race_seed]), "pista, nível e semente")
	_check(_races[0].track == "orla" and _races[0].level == 2, "os que quem abriu escolheu")
	_check(_same(func(r: Node3D) -> Variant: return r._grid_order()), "a mesma grade: %s" % [_races[0]._grid_order()])
	_check(_races[0]._grid_order().slice(0, 3).all(func(i: int) -> bool: return i >= 3), "com os bots na frente")
	_check(_same(func(r: Node3D) -> Variant: return range(6).map(r._name_of)), "os mesmos nomes: %s" % [range(6).map(_races[0]._name_of)])
	_check(_same(func(r: Node3D) -> Variant: return range(6).map(func(i: int) -> Dictionary: return r._look_of(i, r.race_seed * 31 + i))), "e os mesmos visuais")
	_check(range(SEATS).all(func(i: int) -> bool: return _races[i].player == i), "cada um no kart da sua cadeira")
	var starts := _races.map(func(r: Node3D) -> int: return r._start_at)
	_check(starts.max() - starts.min() < 150, "largada com %d ms de diferença" % (starts.max() - starts.min()))

	print("na pista")
	await _until(func() -> bool: return _races.all(func(r: Node3D) -> bool: return r._count <= 0.0))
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
				var kart: Kart = _races[device].karts[i]
				errors.append(kart.global_position.distance_to(_races[owner].karts[i].global_position))
				var key := device * 10 + i
				if seen.has(key):
					back += int((kart.global_position - seen[key]).dot(kart.physics.forward()) < -0.05)
				seen[key] = kart.global_position
	errors.sort()
	_check(errors[errors.size() / 2] < 1.5, "cada kart a %.2f m de onde está (mediana), %.2f no pior 1%%" % [errors[errors.size() / 2], errors[int(errors.size() * 0.99)]])
	_check(back == 0, "e nenhum anda para trás (%d)" % back)
	var moved: Array = range(6).map(func(i: int) -> float: return _races[1].race.racers[i].distance)
	_check(moved.min() > _races[1].race.length + 20.0, "todos correm: %s m" % [moved.map(func(d: float) -> int: return roundi(d))])
	_races[0].go_back()
	var held: Vector3 = _races[0].kart.global_position
	await _wait(0.5)
	_check(not _races[0].kart.global_position.is_equal_approx(held), "a pergunta de sair não para a corrida")
	_races[0]._leave._dismiss()

	print("a chegada")
	for i: int in [4, 1, 0, 5, 2, 3]:
		_near_end(i)
		await _wait(0.7)
	await _until(func() -> bool: return _races.all(func(r: Node3D) -> bool: return r._result.visible and r._ranked == 6))
	await _wait(0.2)
	_check(_same(func(r: Node3D) -> Variant: return r.race.order()), "a mesma classificação: %s" % [_races[0].race.order()])
	_check(_same(func(r: Node3D) -> Variant: return range(6).map(func(i: int) -> String: return KartHud.clock(r.race.finish_time(i)))), "com os mesmos tempos")
	_check(_same(func(r: Node3D) -> Variant: return r._result_rows.get_children().filter(func(c: Node) -> bool: return not c.is_queued_for_deletion()).map(func(c: Node) -> String: return c.text)), "e a mesma tabela em todos")
	_check(range(SEATS).all(func(i: int) -> bool: return _races[i]._result_header.place == _races[0].race.place_of(i)), "cada um com o seu lugar no cartão")

	var stats: Array = _links.map(func(l: Node) -> Dictionary: return l.live_stats)
	if OS.has_environment("EXPECT_UDP"):
		_check(stats.all(func(s: Dictionary) -> bool: return s["udp"] > s["relay"] * 3), "as poses foram pelo canal UDP: %s" % [stats])
	else:
		_check(stats.all(func(s: Dictionary) -> bool: return s["udp"] == 0 and s["relay"] > 100), "sem o canal, tudo pelo relay: %s" % [stats])


func _probe_return(url: String) -> void:
	for i in SEATS:
		_open(i)
	await _until(func() -> bool: return _races.all(func(r: Node3D) -> bool: return r._start_at != KartMatch.WAITING and r._count <= 0.0))
	await _wait(3.0)

	print("o convidado cai")
	_watch()
	var before: float = _races[0].race.racers[2].distance
	_kill(2)
	await _until(func() -> bool: return [0, 1].all(func(i: int) -> bool: return _races[i]._holders[2] == 0))
	await _wait(2.0)
	_check(_races[0].race.racers[2].distance > before + 15.0, "o bot segue de onde ele estava (de %d a %d m)" % [before, _races[0].race.racers[2].distance])
	_check(_apart(2, [0, 1]) < 3.0, "e os dois que ficaram veem o mesmo (%.2f m)" % _apart(2, [0, 1]))
	_check(_steps[2] < 3.0, "sem pulo na troca: %.2f m no maior passo" % _steps[2])
	_check(_races[1]._banner._message.begins_with("Caio saiu"), "com o aviso: %s" % _races[1]._banner._message)

	print("e volta")
	await _come_back(2, url)
	await _wait(0.1)
	_check(_races[2]._number == 1 and _races[2].race.time > 5.0, "no meio da corrida (%.1f s)" % _races[2].race.time)
	await _wait(1.5)
	_check(_races.all(func(r: Node3D) -> bool: return r._holders[2] == 2), "dirigindo o próprio kart, para todos")
	_check(_races[2].race.racers[2].distance > before + 15.0, "do lugar aonde o bot o levou (%d m)" % _races[2].race.racers[2].distance)
	_check(_steps[2] < 3.0, "sem voltar para a grade: %.2f m no maior passo" % _steps[2])
	_check(_apart(2, [0, 1, 2]) < 3.0, "e no mesmo lugar em todas as telas (%.2f m)" % _apart(2, [0, 1, 2]))

	print("quem abriu a sala, que dirige os bots, cai")
	_watch()
	var bots: Array = [3, 4, 5].map(func(i: int) -> float: return _races[1].race.racers[i].distance)
	_kill(0)
	await _until(func() -> bool: return [1, 2].all(func(i: int) -> bool: return _races[i]._holders == [1, 1, 2, 1, 1, 1]))
	await _wait(2.0)
	_check([3, 4, 5].all(func(i: int) -> bool: return _races[2].race.racers[i].distance > bots[i - 3] + 15.0), "os bots continuam, por outro aparelho")
	_check([0, 3, 4, 5].all(func(i: int) -> bool: return _steps[i] < 3.0 and _apart(i, [1, 2]) < 3.0), "sem pulo e iguais nas duas telas: %s" % [_steps])
	await _come_back(0, url)
	await _wait(1.5)
	_check(_races.all(func(r: Node3D) -> bool: return r._holders == [0, 1, 2, 0, 0, 0]), "ele volta e retoma o kart e os bots")
	_check(range(6).all(func(i: int) -> bool: return _steps[i] < 3.0 and _apart(i, [0, 1, 2]) < 3.0), "de onde estavam: %s" % [_steps])

	print("a rede cai sem o app fechar")
	_watch()
	var mine: Vector3 = _races[1].kart.global_position
	_bridge(1)._drop("queda de teste.")
	_check(_races[1]._resync and _races[1]._banner._message.begins_with("Sem conexão"), "quem caiu é avisado")
	await _wait(0.4)
	_check(_races[1].kart.global_position.distance_to(mine) > 2.0, "e continua correndo")
	await _until(func() -> bool: return _links[1].connected and not _races[1]._resync)
	await _wait(1.5)
	_check(_races.all(func(r: Node3D) -> bool: return r._holders == [0, 1, 2, 0, 0, 0]), "a rede volta e cada um está no seu kart")
	_check(range(6).all(func(i: int) -> bool: return _apart(i, [0, 1, 2]) < 3.0), "no mesmo lugar em todas as telas: %s" % [range(6).map(func(i: int) -> String: return "%.1f" % _apart(i, [0, 1, 2]))])

	print("a revanche")
	_near_end(0)
	await _until(func() -> bool: return _races[0]._result.visible)
	await get_tree().process_frame
	_check(_races[0]._again_button.disabled and _races[0]._again_button.text == "Esperando a chegada", "quem abriu espera as outras pessoas chegarem")
	for i in range(1, 6):
		_near_end(i)
	await _until(func() -> bool: return _races.all(func(r: Node3D) -> bool: return r._result.visible and r._ranked == 6))
	await get_tree().process_frame
	_check(_same(func(r: Node3D) -> Variant: return r.race.order()), "a mesma classificação depois das quedas: %s" % [_races[0].race.order()])
	_check(not _races[0]._again_button.disabled, "e começa a próxima")
	_check(_races[1]._again_button.disabled and _races[1]._again_button.text == "Esperando Ana", "os outros esperam por ele")
	_check(Prefs.history().size() == 1, "uma linha no histórico (%d)" % Prefs.history().size())
	var first := Game.match_started_at
	_races[0]._again()
	await _until(func() -> bool: return _races.all(func(r: Node3D) -> bool: return r._number == 2))
	var starts := _races.map(func(r: Node3D) -> int: return r._start_at)
	_check(starts.max() - starts.min() < 150, "todos largam juntos (%d ms)" % (starts.max() - starts.min()))
	_check(_same(func(r: Node3D) -> Variant: return [r.race_seed, r._grid_order(), r._result.visible]), "na mesma grade, com o resultado fora da tela")
	_check(Game.match_started_at > first, "e é outra partida, com outro prêmio")
	await _until(func() -> bool: return _races.all(func(r: Node3D) -> bool: return r._count <= 0.0))
	await _wait(2.0)
	_check(range(6).all(func(i: int) -> bool: return _apart(i, [0, 1, 2]) < 3.0 and _races[1].race.racers[i].lap <= 1 and not _races[1].race.finished(i)), "correndo do zero, iguais em todas as telas")

	print("o app reabre com a corrida mais velha que ele")
	var old: int = Time.get_ticks_msec() + 60000
	_races[2]._start_at = KartMatch.WAITING
	_races[2]._take_go(PackedInt32Array([2, _races[2].race_seed, old]).to_byte_array())
	await _wait(0.3)
	_check(_races[2]._start_at < 0 and _races[2].race.time > 60.0, "e entra nela, sem ficar esperando (%d s)" % _races[2].race.time)

	print("a rede não volta mais")
	_links[2].opponent_left.emit()
	await _wait(0.3)
	_check(_races[2]._holders == [2, 2, 2, 2, 2, 2], "os bots terminam a corrida com quem ficou sozinho")


## O kart `i` a poucos metros do fim, no aparelho que o calcula.
func _near_end(i: int) -> void:
	var race: Node3D = _races[_races[0]._holders[i]]
	var spot: Array = race._frame(race.curve.get_baked_length() - 6.0)
	race.race.racers[i].lap = KartRace.LAPS
	race.race.racers[i].next = 0
	# Lado a lado: seis corpos no mesmo ponto não têm para onde se empurrar.
	race.karts[i].place(spot[0] + spot[1] * (i - 2.5) * 1.5 + Vector3.UP * 0.3, spot[2])
	race.karts[i].physics.speed = 12.0


## A maior distância entre onde os aparelhos de `devices` veem o kart `i`.
func _apart(i: int, devices: Array) -> float:
	var worst := 0.0
	for a: int in devices:
		for b: int in devices:
			worst = maxf(worst, _races[a].karts[i].global_position.distance_to(_races[b].karts[i].global_position))
	return worst


func _watch() -> void:
	_steps = {0: 0.0, 1: 0.0, 2: 0.0, 3: 0.0, 4: 0.0, 5: 0.0}
	_last_seen = {}


func _physics_process(_delta: float) -> void:
	if _steps.is_empty():
		return
	for device in _races.size():
		var race := _races[device]
		if race == null or race._start_at == KartMatch.WAITING:
			continue
		for i in 6:
			# Pela cena: quem volta começa outra, e o caminho até a grade não conta.
			var key := [race.get_instance_id(), i]
			var at: Vector3 = race.karts[i].global_position
			if _last_seen.has(key):
				_steps[i] = maxf(_steps[i], at.distance_to(_last_seen[key]))
			_last_seen[key] = at


## O processo morre: o socket fecha, sem `bye` nem `leave`.
func _kill(index: int) -> void:
	var bridge := _bridge(index)
	_keys[index] = bridge.seat_key()
	bridge._want_link = false
	bridge._close_socket()
	_races[index].get_parent().queue_free()
	_races[index] = null
	_links[index].get_parent().queue_free()
	_links[index] = null


## O app reabre e entra de novo pela chave.
func _come_back(index: int, url: String) -> void:
	var started := Game.match_started_at
	var link := _spawn(index, url)
	link.join_relay(_code, Game.KART, _keys[index])
	await link.table_ready
	_open(index)
	# O começo da partida mora no disco do aparelho, e o app o lê de volta.
	Game.match_started_at = started
	await _until(func() -> bool: return _races[index]._start_at != KartMatch.WAITING)


func _spawn(index: int, url: String) -> Node:
	var branch := Node.new()
	add_child(branch)
	get_tree().set_multiplayer(SceneMultiplayer.new(), branch.get_path())
	var link := NetLink.new()
	link.name = "Net"
	link.player_name = NAMES[index]
	link.player_look = LOOKS[index]
	var bridge := RelayBridge.new()
	bridge.name = "RelayBridge"
	bridge.url = url
	link.add_child(bridge)
	branch.add_child(link)
	if index < _links.size():
		_links[index] = link
	else:
		_links.append(link)
	return link


## A cena da corrida do aparelho `index`, num mundo (e numa física) só dele.
func _open(index: int) -> void:
	var view := SubViewport.new()
	view.own_world_3d = true
	view.size = Vector2i(320, 180)
	add_child(view)
	var race: Node3D = SCENE.instantiate()
	race.link = _links[index]
	race.autopilot = true
	view.add_child(race)
	Game.match_started_at = 0  # nada daqui entra no histórico do aparelho
	if index < _races.size():
		_races[index] = race
	else:
		_races.append(race)


func _bridge(index: int) -> RelayBridge:
	return _links[index].get_node("RelayBridge") as RelayBridge


func _same(read: Callable) -> bool:
	var values := _races.map(read)
	return values.all(func(value: Variant) -> bool: return value == values[0])


func _until(ready: Callable) -> void:
	while not ready.call():
		await get_tree().process_frame


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   %s" % label)
	else:
		_failures += 1
		printerr("  FALHOU %s" % label)
