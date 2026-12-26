extends Node

## O relato de erro da partida (`MatchReport`, `ReportButton`, `ReportSheet`) contra
## um PocketBase de verdade:
##
##   pocketbase serve --http 127.0.0.1:18091 --dir /tmp/pb --migrationsDir pocketbase/pb_migrations --hooksDir pocketbase/pb_hooks
##   CASCAPP_PB_URL=http://127.0.0.1:18091 CASCAPP_PB_SUPERUSER=email:senha \
##     godot --headless --path . res://tests/report_probe.tscn
##
## O vídeo é de mentira (só o cabeçalho de um MP4): quem grava é o plugin Android.

var _failures := 0
var _admin: RefCounted = null


func _ready() -> void:
	if Account.base_url().is_empty():
		printerr("defina CASCAPP_PB_URL apontando para um PocketBase de teste")
		get_tree().quit(1)
		return
	while Account._busy:
		await get_tree().process_frame
	for key in DirAccess.get_directories_at(MatchReport.DIR):
		MatchReport._erase(key)
	_admin = preload("res://tests/pb_admin.gd").new(self)
	_check(await _admin.sign_in(), "superusuário entra")
	_check(await _test_everywhere() == true, "botão nas partidas rodou até o fim")
	_check(await _test_moves() == true, "lances no log rodou até o fim")
	_check(await _test_sheet() == true, "folha rodou até o fim")
	_check(await _test_queue() == true, "fila rodou até o fim")
	print("report_probe: %s" % ("ok" if _failures == 0 else "%d falhas" % _failures))
	get_tree().quit(1 if _failures > 0 else 0)


func _test_everywhere() -> bool:
	print("botão em toda partida")
	for entry: Dictionary in Game.GAMES:
		Game.start_hotseat(entry["id"])
		var scene: Node = load(str(entry["scene"])).instantiate()
		add_child(scene)
		await get_tree().process_frame
		var found := scene.find_children("*", "Button", true, false).filter(
			func(node: Node) -> bool: return node is ReportButton and (node as Control).is_visible_in_tree())
		_equals(found.size(), 1, "%s tem o botão" % entry["id"])
		_check(MatchRecorder.is_match(str(entry["scene"])), "e o gravador a reconhece")
		scene.queue_free()
		await get_tree().process_frame
	_check(not MatchRecorder.is_match("res://scenes/main_menu.tscn"), "o menu não é partida")
	return true


func _test_moves() -> bool:
	print("lances no log")
	Game.start_hotseat(Game.CHESS)
	var scene: Node = load("res://scenes/match.tscn").instantiate()
	add_child(scene)
	await get_tree().process_frame
	MatchRecorder._logged = 0
	var rules := ChessRules.new()
	for turn in 3:
		scene._play(rules.generate_moves(scene._state)[0], false)
	_equals(MatchRecorder.log_moves(scene), 3, "três lances, três linhas")
	_equals(MatchRecorder.log_moves(scene), 0, "e nenhuma repetida")
	scene._state.history.clear()
	MatchRecorder.log_moves(scene)
	scene._play(rules.generate_moves(scene._state)[0], false)
	_equals(MatchRecorder.log_moves(scene), 1, "a revanche conta do começo")
	_equals(MatchRecorder.log_moves(self), 0, "cena sem partida não quebra")
	# O lance que veio pela rede: a hora da chegada fica guardada até ele entrar,
	# e sai na linha dele.
	MatchRecorder._on_move_arrived({"n": scene._state.history.size(), "seat": 1})
	_check(MatchRecorder._arrivals.has(scene._state.history.size()), "a chegada pela rede fica guardada")
	scene._play(rules.generate_moves(scene._state)[0], false)
	_equals(MatchRecorder.log_moves(scene), 1, "o lance que chegou entra no log")
	_check(MatchRecorder._arrivals.is_empty(), "e leva a hora da chegada junto")
	var stamp := RegEx.create_from_string("^\\d{2}:\\d{2}:\\d{2}\\.\\d{3}$")
	_check(stamp.search(MatchRecorder.clock()) != null, "a hora do log tem milissegundos (%s)" % MatchRecorder.clock())
	MatchRecorder._reset_perf()
	MatchRecorder._process(0.05)
	MatchRecorder._process(0.02)
	_equals(MatchRecorder.perf_line(), "desempenho: 29 quadros/s, o pior levou 50 ms", "a linha de desempenho")
	MatchRecorder._reset_perf()
	scene.queue_free()
	await get_tree().process_frame

	var path := CrashReport.LOG_DIR + "godot_probe_moves.log"
	var lines := PackedStringArray(["Godot Engine", CrashReport.BOOT_LINE % [434343, "9.99"], "tela: res://scenes/main_menu.tscn", "tela: res://scenes/uno_match.tscn"])
	for index in 300:
		lines.append("12:00:00 lance %d" % index)
	DirAccess.make_dir_recursive_absolute(CrashReport.LOG_DIR)
	_write(path, "\n".join(lines).to_utf8_buffer())
	_equals(CrashReport.log_of(434343).get_slice("\n", 1), "tela: res://scenes/uno_match.tscn", "o relato de crash não perde a última tela")
	DirAccess.remove_absolute(path)
	return true


func _test_sheet() -> bool:
	print("folha")
	await _new_account()
	Game.start_hotseat(Game.POOL)
	var button := ReportButton.new()
	var host := Control.new()
	add_child(host)
	host.add_child(button)

	var sheet := button.open()
	await _until(func() -> bool: return not sheet._draft.is_empty())
	_check(not sheet.send.disabled, "enviar acende com o rascunho pronto")
	Nav.go_back()
	await get_tree().process_frame
	_equals(DirAccess.get_directories_at(MatchReport.DIR).size(), 0, "voltar fecha a folha e apaga o rascunho")
	await sheet.tree_exited

	sheet = button.open()
	await _until(func() -> bool: return not sheet._draft.is_empty())
	var key := sheet._draft
	_add_videos(key)
	sheet.input.text = "a bola sumiu"
	sheet._submit()
	sheet._submit()
	await _until(func() -> bool: return MatchReport.queue().is_empty())
	var row: Dictionary = await _admin.find("match_reports", "key", key)
	_equals(row.get("message"), "a bola sumiu", "o texto chegou")
	_equals(row.get("game"), "pool", "com o jogo")
	_equals(row.get("mode"), "hotseat", "e o modo")
	_equals((row.get("videos", []) as Array).map(func(name: String) -> String: return name.left(7)), ["parte00", "parte01"], "os vídeos na ordem")
	_check(str(row.get("log", "")).contains("cascapp boot pid="), "e o log desta sessão")
	await sheet.tree_exited
	_check(true, "a folha agradece e fecha sozinha")
	host.queue_free()
	return true


func _test_queue() -> bool:
	print("fila")
	Account.sign_out()
	var keys := []
	for index in MatchReport.QUEUE_MAX + 1:
		var key := await MatchReport.begin()
		keys.append(key)
		MatchReport.commit(key, "sem rede %d" % index)
		await get_tree().create_timer(0.01).timeout
	_equals(MatchReport.queue(), keys.slice(1), "sem conta tudo espera, e o mais antigo cai no limite")
	_write(MatchReport.DIR + keys[1] + "/00.mp4", "isto não é vídeo".to_utf8_buffer())
	await _new_account()
	MatchReport.flush()
	await _until(func() -> bool: return MatchReport.queue().is_empty())
	var bad: Dictionary = await _admin.find("match_reports", "key", keys[1])
	_equals(bad.get("message"), "sem rede 1", "vídeo recusado não leva o texto junto")
	_equals(bad.get("videos"), [], "ele vai sem o vídeo")
	_check(not (await _admin.find("match_reports", "key", keys[-1])).is_empty(), "o último também saiu ao entrar na conta")
	_equals(DirAccess.get_directories_at(MatchReport.DIR).size(), 0, "nada sobra no disco")
	return true


func _add_videos(key: String) -> void:
	var head := PackedByteArray([0, 0, 0, 24])
	head.append_array("ftypmp42".to_ascii_buffer())
	head.append_array(PackedByteArray([0, 0, 0, 0]))
	head.append_array("mp42isom".to_ascii_buffer())
	for index in 2:
		_write("%s%s/%02d.mp4" % [MatchReport.DIR, key, index], head)


func _new_account() -> void:
	Account.device_seed = "report-%d" % Time.get_ticks_usec()
	Account.sign_out()
	_check(await Account.sign_in(), "conta nova entra")


## Espera `done`, até 15 s.
func _until(done: Callable) -> void:
	var limit := Time.get_ticks_msec() + 15000
	while not done.call():
		if Time.get_ticks_msec() > limit:
			_check(false, "passou do tempo")
			return
		await get_tree().process_frame


static func _write(path: String, bytes: PackedByteArray) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(bytes)
	file.close()


func _check(condition: bool, label: String) -> void:
	print("  %s %s" % ["ok  " if condition else "FALHOU", label])
	if not condition:
		_failures += 1


func _equals(actual: Variant, expected: Variant, label: String) -> void:
	_check(actual == expected, "%s (esperado %s, obtido %s)" % [label, expected, actual])
