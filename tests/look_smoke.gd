extends SceneTree

## Trocar o visual com a sala aberta, em aparelhos separados, contra um relay de verdade
## (ou `CHESS_RELAY_URL=ble://`, o Bluetooth falso):
##
##   node tools/test.mjs look
##
## - quem troca é visto na hora por quem já está na sala;
## - quem chega depois vê o visual novo, e não o de quando cada um entrou;
## - quem senta na cadeira de quem saiu não herda o visual nem o nome dele;
## - lixo no lugar do visual vira o padrão, sem mexer no dos outros;
## - a partida começa com o que cada um está vestindo.

const NetLink := preload("res://autoload/net_link.gd")
const FakeBle := preload("res://tests/fake_ble.gd")
const CODE := "LXKS77"
const SEATS := 4
const LIMIT := 40.0

var _url := ""
var _air := {}
var _links: Array[Node] = []
var _failures := 0
var _step := "abrir a sala"


func _initialize() -> void:
	_url = OS.get_environment("CHESS_RELAY_URL")
	if _url.is_empty():
		print("CHESS_RELAY_URL não definida — pulando o teste do visual na sala.")
		quit(0)
		return
	create_timer(LIMIT).timeout.connect(func() -> void:
		printerr("FALHOU: passou do prazo em \"%s\"" % _step)
		quit(1))
	_run()


func _run() -> void:
	await process_frame
	var ana := _spawn("Ana", {"frame": "frame_gold"})
	ana.host_relay(&"ludo", CODE, false, SEATS)
	await _until(func() -> bool: return _bridge(ana).state() == RelayBridge.State.WAITING, "a sala abrir")
	var beto := await _join("Beto", {"ball": "ball_wood"}, 1)
	await _until(func() -> bool: return ana.look_of(1) == {"ball": "ball_wood"} and beto.look_of(0) == {"frame": "frame_gold"}, "os dois se verem")

	var told := [0]
	beto.names_changed.connect(func() -> void: told[0] += 1)
	ana.wear({"frame": "frame_neon"})
	_check(ana.look_of(0) == {"frame": "frame_neon"}, "quem troca se vê com o visual novo")
	await _until(func() -> bool: return beto.look_of(0) == {"frame": "frame_neon"}, "o outro ver a troca")
	_check(told[0] > 0, "e a tela dele é avisada")
	var before: int = told[0]
	ana.wear({"frame": "frame_neon"})
	await create_timer(0.4).timeout
	_check(told[0] == before, "vestir o mesmo não manda nada")

	var caio := await _join("Caio", {"deck": "deck_gold"}, 2)
	await _until(func() -> bool: return caio.look_of(0) == {"frame": "frame_neon"} and caio.look_of(1) == {"ball": "ball_wood"}, "quem chega depois ver o visual de agora")
	await _until(func() -> bool: return ana.look_of(2) == {"deck": "deck_gold"} and beto.look_of(2) == {"deck": "deck_gold"}, "todos verem quem chegou")

	beto._send_direct({"t": "look", "look": ["frame_gold"]})
	await _until(func() -> bool: return ana.look_of(1) == {}, "o lixo virar o padrão")
	_check(ana.look_of(2) == {"deck": "deck_gold"}, "sem mexer no visual dos outros")
	beto.wear({"ball": "ball_lava"})
	await _until(func() -> bool: return ana.look_of(1) == {"ball": "ball_lava"} and caio.look_of(1) == {"ball": "ball_lava"}, "a próxima troca valer")

	caio.leave()
	await _until(func() -> bool: return not ana.looks.has(2) and not beto.looks.has(2), "a cadeira de quem saiu ficar sem visual")
	caio.wear({"deck": "deck_neon"})
	_check(caio.looks.is_empty(), "fora da sala, trocar só vale para a próxima")
	var duda := await _join("Duda", {"cue": "cue_candy"}, 2)
	await _until(func() -> bool: return ana.look_of(2) == {"cue": "cue_candy"} and beto.look_of(2) == {"cue": "cue_candy"}, "a cadeira ser de quem sentou")
	_check(ana.name_of(2) != "Caio", "sem o nome de quem saiu")

	duda.wear({"cue": "cue_gold"})
	var opened := {}
	for link: Node in [ana, beto, duda]:
		link.table_ready.connect(func(_seats: int) -> void: opened[link] = true)
	ana.start_table(PackedInt32Array([3]))
	await _until(func() -> bool: return opened.size() == 3, "a partida começar")
	var worn := [{"frame": "frame_neon"}, {"ball": "ball_lava"}, {"cue": "cue_gold"}]
	for link: Node in [ana, beto, duda]:
		_check(range(3).map(link.look_of) == worn, "%s começa vendo o visual de todos" % link.player_name)

	for link: Node in _links:
		link.leave()
	await create_timer(0.3).timeout
	print("OK — trocar o visual na sala." if _failures == 0 else "%d teste(s) falharam." % _failures)
	quit(1 if _failures > 0 else 0)


func _join(who: String, look: Dictionary, seat: int) -> Node:
	var link := _spawn(who, look)
	link.join_relay(CODE, &"ludo")
	await _until(func() -> bool: return _bridge(link).seat() == seat, "%s sentar" % who)
	return link


func _spawn(who: String, look: Dictionary) -> Node:
	var branch := Node.new()
	root.add_child(branch)
	set_multiplayer(SceneMultiplayer.new(), branch.get_path())
	var link := NetLink.new()
	link.name = "Net"
	link.player_name = who
	link.player_look = look
	var bridge := RelayBridge.new()
	bridge.name = "RelayBridge"
	bridge.url = _url
	FakeBle.wire(bridge, _url, _air)
	link.add_child(bridge)
	branch.add_child(link)
	_links.append(link)
	return link


func _bridge(link: Node) -> RelayBridge:
	return link.get_node("RelayBridge") as RelayBridge


func _until(ready: Callable, what: String) -> void:
	_step = what
	while not ready.call():
		await process_frame
	print("  ok   %s" % what)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   %s" % label)
	else:
		_failures += 1
		printerr("  FALHOU %s" % label)
