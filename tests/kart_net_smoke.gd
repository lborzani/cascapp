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

const NetLink := preload("res://autoload/net_link.gd")
const SCENE := preload("res://scenes/kart_match.tscn")
const CODE := "KARTNT"
const SEATS := 3
const NAMES := ["Ana", "Beto", "Caio"]
const LOOKS := [{"kart": "kart_wood"}, {}, {"top": "x"}]
const LIMIT := 90.0

var _links: Array[Node] = []
var _views: Array[SubViewport] = []
var _races: Array[Node3D] = []
var _failures := 0


func _ready() -> void:
	var url := OS.get_environment("CHESS_RELAY_URL")
	if url.is_empty():
		print("CHESS_RELAY_URL não definida — pulando o kart em rede.")
		get_tree().quit(0)
		return
	get_tree().create_timer(LIMIT).timeout.connect(func() -> void:
		printerr("FALHOU: passou do prazo")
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
			link.host_relay(Game.KART, CODE, false, 6)
			await _until(func() -> bool: return _bridge(0).state() == RelayBridge.State.WAITING)
		else:
			link.join_relay(CODE, Game.KART)
			await _until(func() -> bool: return _bridge(i).seat() == i)
	await _until(func() -> bool: return _links[0].start_table(PackedInt32Array([3, 4, 5])))
	await _until(func() -> bool: return ready.size() == SEATS)

	print("a mesma corrida")
	# O terceiro carrega a pista um segundo depois.
	_open(0)
	_open(1)
	await _wait(1.0)
	_check(_races[0]._start_at < 0, "ninguém larga antes de todos carregarem")
	_open(2)
	await _until(func() -> bool: return _races.all(func(r: Node3D) -> bool: return r._start_at >= 0))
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
	# A última volta inteira é tempo de sobra: cada um vai para perto da linha.
	for i: int in [4, 1, 0, 5, 2, 3]:
		var race: Node3D = _races[i if i < SEATS else 0]
		var spot: Array = race._frame(race.curve.get_baked_length() - 6.0)
		race.race.racers[i].lap = KartRace.LAPS
		race.race.racers[i].next = 0
		race.karts[i].place(spot[0] + Vector3.UP * 0.3, spot[2])
		race.karts[i].physics.speed = 12.0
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

	for race in _races:
		race.queue_free()
	for link in _links:
		link.leave()
	await _wait(0.3)
	print("OK — kart em rede." if _failures == 0 else "%d teste(s) falharam." % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _spawn(index: int, url: String) -> Node:
	var branch := Node.new()
	branch.name = "Seat%d" % index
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
