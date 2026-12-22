extends SceneTree

## O canal de tempo real (`Net.send_live`), três `net_link.gd` no mesmo processo,
## com o relay e o servidor UDP (`live/`) de verdade.
##
##   cd live && go build -o live.exe .
##   CASCAPP_UDP_SECRET=<32+ letras> CASCAPP_UDP_ADDR=127.0.0.1:7777 node relay/dist/main.js
##   CASCAPP_UDP_SECRET=<o mesmo> LIVE_BIN=live/live.exe CHESS_RELAY_URL=ws://127.0.0.1:8080/ws \
##     godot --headless --path . --script res://tests/live_smoke.gd
##
## O servidor UDP é deste teste, que o derruba e o levanta no meio. O que se
## prova é que tudo chega uma vez só a todos, pelo caminho que existir: todos no
## canal, um fora dele, o servidor fora do ar, a volta dele, quem sai e quem cai
## do relay.

const NetLink := preload("res://autoload/net_link.gd")
const CODE := "LIVENT"
const SEATS := 3
const PORT := 7777
const KIND := 7
const BURST := 20

var _links: Array = []
var _bin := ""
var _pid := -1
var _failures := 0
var _stamp := 0
## Por aparelho: "assento:tipo:carimbo" -> quantas vezes chegou.
var _got: Array = [{}, {}, {}, {}]
var _ready_seats := {}


func _initialize() -> void:
	var url := OS.get_environment("CHESS_RELAY_URL")
	_bin = OS.get_environment("LIVE_BIN")
	if url.is_empty() or _bin.is_empty():
		print("CHESS_RELAY_URL ou LIVE_BIN não definida — pulando o teste do canal UDP.")
		quit(0)
		return
	_run(url)


func _run(url: String) -> void:
	await _start_server()
	for index in SEATS:
		_spawn(index, url)
	_links[0].host_relay(&"bowling", CODE, false, SEATS)
	await _until(func(): return _bridge(0).state() == RelayBridge.State.WAITING, 10.0)
	_links[1].join_relay(CODE, &"bowling")
	await _until(func(): return _bridge(1).seat() == 1, 10.0)
	_links[2].join_relay(CODE, &"bowling")
	_check(await _until(func(): return _ready_seats.size() == SEATS, 10.0), "os três sentaram")

	print("um aparelho fora do canal")
	_links[0].open_live()
	_links[1].open_live()
	_check(await _until(func(): return _working([0, 1]), 5.0), "o 0 e o 1 entraram no canal")
	await _wait(1.0)
	await _burst(0, [1, 2], "o 1 pelo canal e o 2 pelo relay")
	_check(_links[0].live_stats["copies"] == BURST, "cópia pelo relay para quem está fora (%d)" % _links[0].live_stats["copies"])
	_check(_links[2].live_stats["udp"] == 0, "o 2 recebeu tudo pelo relay")

	print("todos no canal")
	_links[2].open_live()
	_check(await _until(func(): return _working([0, 1, 2]), 5.0), "o 2 entrou também")
	await _wait(1.0)
	_reset()
	await _burst(0, [1, 2], "todos pelo canal")
	_check(_links[0].live_stats["copies"] == 0, "sem cópia pelo relay (%d)" % _links[0].live_stats["copies"])
	_check(_links[1].live_stats["udp"] == BURST and _links[2].live_stats["udp"] == BURST, "tudo chegou por UDP")
	await _burst(2, [0, 1], "e de outro assento também")

	print("quem assiste")
	_spawn(3, url)
	_links[3].watch_relay(CODE)
	_check(await _until(func(): return _links[0].watcher_count == 1, 10.0), "um espectador na sala")
	_reset()
	await _burst(0, [1, 2, 3], "o espectador fora do canal recebe pelo relay")
	_check(_links[0].live_stats["copies"] == BURST, "com cópia por causa dele (%d)" % _links[0].live_stats["copies"])
	_links[3].open_live()
	_check(await _until(func(): return _links[3].live_working(), 5.0), "o espectador entra no canal")
	await _wait(1.0)
	_reset()
	await _burst(0, [1, 2, 3], "e passa a receber por ele")
	_check(_links[0].live_stats["copies"] == 0 and _links[3].live_stats["udp"] == BURST, "sem cópia, tudo por UDP (%d)" % _links[0].live_stats["copies"])
	_links[3].send_live(KIND, 999999, PackedByteArray())
	await _wait(0.5)
	_check(_got.all(func(got: Dictionary): return got.keys().all(func(key: String): return not key.ends_with(":999999"))), "espectador não manda nada")
	_links[3].leave()

	print("o servidor UDP cai")
	OS.kill(_pid)
	var fell := Time.get_ticks_msec()
	await _until(func(): return not _links[0].live_working(), 5.0)
	var took := (Time.get_ticks_msec() - fell) / 1000.0
	_check(took <= 2.0, "quem manda percebe em até 2 s (%.1f s)" % took)
	_reset()
	await _burst(0, [1, 2], "com o servidor fora, tudo pelo relay")
	_check(_links[1].live_stats["relay"] == BURST, "pelo relay mesmo")

	print("o servidor volta")
	await _start_server()
	_check(await _until(func(): return _working([0, 1, 2]), 8.0), "os três voltam ao canal sozinhos")
	await _wait(1.0)
	_reset()
	await _burst(1, [0, 2], "de novo pelo canal")
	_check(_links[1].live_stats["copies"] == 0, "sem cópia (%d)" % _links[1].live_stats["copies"])

	print("quem cai do relay e volta")
	_bridge(2)._close_socket()
	await _until(func(): return not _links[2].connected, 5.0)
	_check(await _until(func(): return _links[2].connected and _links[2].live_working(), 15.0), "o 2 volta com bilhete novo")
	_equals(_links[2].get_children().filter(func(node): return node is LiveLink).size(), 1, "com uma sessão só")
	await _wait(1.0)
	_reset()
	await _burst(0, [1, 2], "e recebe pelo canal")
	_check(_links[2].live_stats["udp"] == BURST, "por UDP (%d)" % _links[2].live_stats["udp"])

	print("quem sai")
	_links[2].leave()
	await _wait(0.2)
	_check(_links[2].get_node_or_null("LiveLink") == null, "sair fecha a sessão")
	await _wait(4.0)
	_reset()
	await _burst(0, [1], "os que ficaram seguem pelo canal")
	_check(_links[0].live_stats["copies"] == 0, "sem cópia para quem saiu (%d)" % _links[0].live_stats["copies"])

	OS.kill(_pid)
	if _failures == 0:
		print("OK — canal UDP funcionando.")
	else:
		printerr("%d verificação(ões) falharam." % _failures)
	quit(1 if _failures > 0 else 0)


func _start_server() -> void:
	OS.set_environment("PORT", str(PORT))
	_pid = OS.create_process(_bin, [])
	_check(_pid > 0, "servidor UDP iniciado")
	await _wait(0.3)


func _spawn(index: int, url: String) -> void:
	var branch := Node.new()
	branch.name = "Seat%d" % index
	root.add_child(branch)
	set_multiplayer(SceneMultiplayer.new(), NodePath("/root/Seat%d" % index))
	var link := NetLink.new()
	link.name = "Net"
	var bridge := RelayBridge.new()
	bridge.name = "RelayBridge"
	bridge.url = url
	link.add_child(bridge)
	branch.add_child(link)
	# Quem abre começa assim que a mesa enche; `start_table` recusa antes disso.
	bridge.peer_present.connect(func(_seat: int): link.start_table())
	link.table_ready.connect(func(_seats: int): _ready_seats[index] = true)
	link.live_received.connect(func(seat: int, kind: int, stamp: int, body: PackedByteArray):
		var key := "%d:%d:%d" % [seat, kind, stamp]
		_got[index][key] = int(_got[index].get(key, 0)) + 1
		if body.size() != 64 or body.decode_u32(0) != stamp:
			_check(false, "corpo intacto em %s" % key))
	_links.append(link)


## `BURST` pacotes de `from`, um a cada 50 ms, e cada um tem de chegar uma vez a
## cada um de `to`.
func _burst(from: int, to: Array, label: String) -> void:
	var keys: Array[String] = []
	for i in BURST:
		_stamp += 1
		var body := PackedByteArray()
		body.resize(64)
		body.encode_u32(0, _stamp)
		_links[from].send_live(KIND, _stamp, body)
		keys.append("%d:%d:%d" % [from, KIND, _stamp])
		await _wait(0.05)
	await _wait(0.6)
	for index in to:
		var once := keys.filter(func(key): return _got[index].get(key, 0) == 1).size()
		_check(once == BURST, "%s: o %d recebeu %d de %d, cada um uma vez" % [label, index, once, BURST])


func _reset() -> void:
	for link in _links:
		link.live_stats = {"udp": 0, "relay": 0, "copies": 0}


func _working(indexes: Array) -> bool:
	return indexes.all(func(index): return _links[index].live_working())


func _bridge(index: int) -> RelayBridge:
	return _links[index].get_node("RelayBridge") as RelayBridge


func _until(condition: Callable, seconds: float) -> bool:
	var limit := Time.get_ticks_msec() + seconds * 1000.0
	while not condition.call():
		if Time.get_ticks_msec() > limit:
			return false
		await process_frame
	return true


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   %s" % label)
	else:
		_failures += 1
		printerr("  FAIL %s" % label)


func _equals(actual: Variant, expected: Variant, label: String) -> void:
	_check(actual == expected, "%s (esperado %s, obtido %s)" % [label, expected, actual])
