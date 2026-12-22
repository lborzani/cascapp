extends Node

## Um jogo desligado no painel, do servidor até a tela (`pocketbase/pb_hooks/jogos.pb.js`,
## `Game.is_off`), contra um PocketBase de verdade:
##
##   CASCAPP_PB_URL=http://127.0.0.1:18091 CASCAPP_PB_SUPERUSER=email:senha godot --headless --path . res://tests/games_probe.tscn

const NOTICE := "Volta hoje à noite."

var _failures := 0
var _admin: RefCounted = null


func _ready() -> void:
	_admin = preload("res://tests/pb_admin.gd").new(self)
	if Account.base_url().is_empty() or not await _admin.sign_in():
		printerr("defina CASCAPP_PB_URL e CASCAPP_PB_SUPERUSER apontando para um PocketBase de teste")
		get_tree().quit(1)
		return
	while Account._busy:
		await get_tree().process_frame

	print("do servidor ao app")
	await _set_enabled("pool", true)
	_check(await Account.fetch_games(), "a lista chega sem conta nenhuma no pedido")
	_check(not Game.is_off(Game.POOL) and Game.playable(Game.POOL), "a sinuca começa no ar")
	var refused := await Account._call(HTTPClient.METHOD_GET, "/api/collections/games/records", {})
	_check(refused["code"] != 200, "o app não lê a coleção crua")
	var changes := {"count": 0}
	var count := func() -> void: changes["count"] += 1
	Account.games_changed.connect(count)
	await _set_enabled("pool", false, NOTICE)
	await Account.fetch_games()
	await Account.fetch_games()
	_equals(changes["count"], 1, "avisa uma vez, e só quando muda")
	Account.games_changed.disconnect(count)
	_check(Game.is_off(Game.POOL), "a sinuca sai do ar")
	_equals(Game.off_notice(Game.POOL), NOTICE, "com o recado do painel")
	for mode: int in Game.entry_of(Game.POOL)["modes"]:
		_check(not Game.mode_available(mode, Game.POOL), "nenhum modo dela (%d)" % mode)
	_check(Game.playable(Game.CHESS), "o xadrez continua")
	_check(not FriendsDrawer.invite_games().has(Game.POOL), "e o convite de amigo não a oferece")

	print("sem rede")
	_check(Prefs.games_off().has("pool"), "a resposta fica no aparelho")
	var url := OS.get_environment("CASCAPP_PB_URL")
	OS.set_environment("CASCAPP_PB_URL", "http://127.0.0.1:9")
	_check(not await Account.fetch_games(), "sem servidor a busca falha")
	_check(Game.is_off(Game.POOL), "e vale o que já se sabia")
	OS.set_environment("CASCAPP_PB_URL", url)

	await _menu()
	await _rematches()
	await _openings()

	Prefs.set_games_off({})
	print("%s — %d falha(s)" % ["OK" if _failures == 0 else "FALHOU", _failures])
	get_tree().quit(1 if _failures > 0 else 0)


func _menu() -> void:
	print("tela inicial")
	Prefs.set_welcomed()
	var menu: Control = load("res://scenes/main_menu.tscn").instantiate()
	add_child(menu)
	await get_tree().process_frame
	_check(_tile(menu, Game.POOL).maintenance, "o bloco da sinuca mostra a manutenção")
	_check(not _tile(menu, Game.CHESS).maintenance, "e o do xadrez não")
	Game.game_id = Game.POOL
	var page: Control = load(Nav.GAME_SCENE).instantiate()
	add_child(page)
	var setup: GameSetup = page.setup
	_check(setup._unavailable.visible and setup._unavailable.text == NOTICE, "a página do jogo mostra o recado")
	_check(not setup.start.visible, "e sem botão de começar")
	_check(not (setup._section("format") as Control).visible, "nem escolhas de uma partida que não vai haver")

	await _set_enabled("pool", true)
	await Account.fetch_games()
	_check(setup.start.visible and not setup.start.disabled, "religada, a página aberta volta")
	_check(not setup._unavailable.visible and setup._modes.size() > 0, "com os modos")
	_check((setup._section("format") as Control).visible, "e o formato")
	page.queue_free()
	_check(not _tile(menu, Game.POOL).maintenance, "e o bloco ganha a cor de volta")
	menu.queue_free()
	await get_tree().process_frame


## A partida termina e a seguinte não começa, com a notícia chegando depois do fim.
func _rematches() -> void:
	print("jogar de novo")
	var buttons := {
		Game.CHESS: "%RematchButton", Game.CHECKERS: "%RematchButton", Game.BATTLESHIP: "%RematchButton",
		Game.UNO: "%AgainButton", Game.LUDO: "%AgainButton",
		Game.POOL: "_again", Game.BOWLING: "_again", Game.MONOPOLY: "_result",
	}
	for id: StringName in buttons:
		_set_off({})
		if Game.supports_mode(Game.Mode.SOLO, id):
			Game.start_solo(id)
		else:
			Game.mode = Game.Mode.ONLINE
			Game.game_id = id
		var scene: Node = load(Game.match_scene(id)).instantiate()
		add_child(scene)
		await get_tree().process_frame
		var where: String = buttons[id]
		var button: Button = (
			scene.get_node(where) if where.begins_with("%")
			else scene._result._again if where == "_result" else scene.get(where)
		)
		if id in [Game.CHESS, Game.CHECKERS]:
			scene._show_overlay("Fim", "", true)
		_check(not button.disabled, "%s: no ar, dá para jogar de novo" % Game.game_title(id))
		_set_off({String(id): ""})
		_check(button.disabled and button.text == "Em manutenção", "%s: fora do ar, não" % Game.game_title(id))
		if id == Game.CHESS:
			scene._show_overlay("Fim", "", true)
			_check(button.disabled, "e o painel reaberto continua travado")
		scene.queue_free()
		await get_tree().process_frame


func _openings() -> void:
	print("treino de abertura")
	_set_off({"chess": ""})
	var panel := OpeningsPanel.new()
	add_child(panel)
	await get_tree().process_frame
	var starts := panel.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.text == "Em manutenção")
	_check(starts.size() >= 2 and starts.all(func(b: Button) -> bool: return b.disabled), "nenhuma abertura começa treino")
	panel.queue_free()
	_set_off({})


func _set_off(off: Dictionary) -> void:
	Account.games_off = off
	Account.games_changed.emit()


func _tile(menu: Node, id: StringName) -> GameTile:
	for tile in menu.find_children("*", "GameTile", true, false):
		if (tile as GameTile).game_id == id and not tile.is_queued_for_deletion():
			return tile
	return null


func _set_enabled(key: String, enabled: bool, message := "") -> void:
	var url := "/api/collections/games/records"
	var found: Dictionary = (await _admin.call_api(HTTPClient.METHOD_GET, url + "?filter=key%3D%27" + key + "%27", {}))["data"]
	var reply: Dictionary = await _admin.call_api(
		HTTPClient.METHOD_PATCH, "%s/%s" % [url, found["items"][0]["id"]], {"enabled": enabled, "message": message}
	)
	_equals(reply["code"], 200, "o painel grava %s" % ("ligado" if enabled else "desligado"))


func _check(condition: bool, label: String) -> void:
	print("  %s %s" % ["ok  " if condition else "FALHOU", label])
	if not condition:
		_failures += 1


func _equals(actual: Variant, expected: Variant, label: String) -> void:
	_check(actual == expected, "%s (esperado %s, obtido %s)" % [label, expected, actual])
