extends Node

## A base das provas de um jogo em tempo real pela rede (`kart_net_smoke`,
## `volley_net_smoke`): três aparelhos no mesmo processo, cada um com o seu `net_link.gd` e
## a cena da partida num mundo só dele, contra um relay. Quem herda diz o jogo no `_init` e
## o que se cobra em [method _probe].

const NetLink := preload("res://autoload/net_link.gd")
const SEATS := 3
const NAMES := ["Ana", "Beto", "Caio"]

var game: StringName = &""
var title := ""
var capacity := 0
## O prazo da prova inteira (s).
var limit := 90.0
## O que quem abre a sala escolheu (`Net.option`).
var option := 0
var looks: Array = [{}, {}, {}]

var _links: Array[Node] = []
var _games: Array[Node3D] = []
var _failures := 0
var _code := ""
## A chave da cadeira de quem caiu, como o app guarda em disco.
var _keys := {}


func _ready() -> void:
	var url := OS.get_environment("CHESS_RELAY_URL")
	if url.is_empty():
		print("CHESS_RELAY_URL não definida — pulando: %s." % title)
		get_tree().quit(0)
		return
	get_tree().create_timer(limit).timeout.connect(func() -> void:
		printerr("FALHOU: passou do prazo")
		for each in _games:
			if each != null:
				print(_dump(each))
		get_tree().quit(1))
	_run(url)


func _run(url: String) -> void:
	await get_tree().process_frame
	# Uma sala por jeito de rodar: eles usam o mesmo relay ao mesmo tempo. Código não tem O.
	var words := OS.get_cmdline_user_args()
	_code = String(game).to_upper().replace("O", "X").substr(0, 4) + ("VT" if "volta" in words else ("CP" if "campeonato" in words else ("IT" if "itens" in words else ("SL" if "saltos" in words else "NT"))))
	Game.mode = Game.Mode.ONLINE
	Game.game_id = game
	var ready := {}
	for i in SEATS:
		var link := _spawn(i, url)
		link.table_ready.connect(func(_seats: int) -> void: ready[i] = true)
		if i == 0:
			link.option = option
			link.host_relay(game, _code, false, capacity)
			await _until(func() -> bool: return _bridge(0).state() == RelayBridge.State.WAITING)
		else:
			link.join_relay(_code, game)
			await _until(func() -> bool: return _bridge(i).seat() == i)
	await _until(func() -> bool: return _links[0].start_table(PackedInt32Array(range(SEATS, capacity))))
	await _until(func() -> bool: return ready.size() == SEATS)
	await _probe(url)
	# Quem a prova derrubou e não voltou já não tem cena nem rede.
	for each in _games:
		if each != null:
			each.queue_free()
	for link in _links:
		if link != null:
			link.leave()
	await _wait(0.3)
	print("OK — %s." % title if _failures == 0 else "%d teste(s) falharam." % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _probe(_url: String) -> void:
	pass


## O que se escreve da cena `_each` quando o prazo acaba.
func _dump(_each: Node3D) -> Array:
	return []


## O processo morre: o socket fecha, sem `bye` nem `leave`.
func _kill(index: int) -> void:
	var bridge := _bridge(index)
	_keys[index] = bridge.seat_key()
	bridge._want_link = false
	bridge._close_socket()
	_games[index].get_parent().queue_free()
	_games[index] = null
	_links[index].get_parent().queue_free()
	_links[index] = null


## O app reabre e entra de novo pela chave.
func _come_back(index: int, url: String) -> void:
	var started := Game.match_started_at
	var link := _spawn(index, url)
	link.join_relay(_code, game, _keys[index])
	await link.table_ready
	_open(index)
	# O começo da partida mora no disco do aparelho, e o app o lê de volta.
	Game.match_started_at = started
	await _until(func() -> bool: return _games[index]._start_at != _games[index].WAITING)


func _spawn(index: int, url: String) -> Node:
	var branch := Node.new()
	add_child(branch)
	get_tree().set_multiplayer(SceneMultiplayer.new(), branch.get_path())
	var link := NetLink.new()
	link.name = "Net"
	link.player_name = NAMES[index]
	link.player_look = looks[index]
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


## A cena da partida do aparelho `index`, num mundo (e numa física) só dele.
func _open(index: int) -> void:
	var view := SubViewport.new()
	view.own_world_3d = true
	view.size = Vector2i(320, 180)
	add_child(view)
	var match_scene: Node3D = load(Game.match_scene()).instantiate()
	match_scene.link = _links[index]
	match_scene.autopilot = true
	view.add_child(match_scene)
	Game.match_started_at = 0  # nada daqui entra no histórico do aparelho
	if index < _games.size():
		_games[index] = match_scene
	else:
		_games.append(match_scene)


func _bridge(index: int) -> RelayBridge:
	return _links[index].get_node("RelayBridge") as RelayBridge


func _same(read: Callable) -> bool:
	var values := _games.map(read)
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
