extends SceneTree

## O campeonato de kart: as regras (`KartCup`), a página do jogo, o que fica no disco e
## um campeonato inteiro de bots pela cena, trocando de pista.
##
##   godot --headless --fixed-fps 60 --path . --script res://tests/kart_cup_probe.gd
##
## Grava nas preferências: pelo `tools/test.mjs` o `user://` é só dela.

const TRACK := "res://assets/kart/tracks/%s.json"

var _failures := 0


func _initialize() -> void:
	# Script que não compila deixa o `await` esperando para sempre.
	create_timer(1200.0).timeout.connect(func() -> void:
		printerr("FALHOU: passou do prazo")
		quit(1))
	_run()


func _run() -> void:
	await process_frame
	_probe_draw()
	_probe_points()
	_probe_disk()
	await _probe_page()
	await _probe_races()
	if _failures == 0:
		print("OK — campeonato do kart.")
	else:
		printerr("%d teste(s) falharam." % _failures)
	quit(1 if _failures > 0 else 0)


func _probe_draw() -> void:
	print("o sorteio")
	var game := root.get_node("Game")
	var laps := func(value: int) -> int:
		return int(JSON.parse_string(FileAccess.get_file_as_string(TRACK % game.KART_TRACKS[value]["track"]))["laps"])
	_check(KartCup.SHORT.all(func(v: int) -> bool: return laps.call(v) == 3) and KartCup.BIG.all(func(v: int) -> bool: return laps.call(v) == 2), "as curtas têm 3 voltas e as grandes têm 2")
	_equals(KartCup.new(1234, 1).tracks, KartCup.new(1234, 2).tracks, "a mesma semente dá as mesmas pistas")
	var seen := {}
	var good := true
	for cup_seed in range(1, 400):
		var tracks := KartCup.new(cup_seed, 1).tracks
		seen[tracks] = true
		good = good and tracks.size() == 4 and tracks[0] != tracks[2] and tracks[1] != tracks[3]
		good = good and tracks[0] in KartCup.SHORT and tracks[2] in KartCup.SHORT and tracks[1] in KartCup.BIG and tracks[3] in KartCup.BIG
	_check(good, "curta, grande, curta, grande, sem repetir")
	_equals(seen.size(), 72, "e saem todas as combinações")


func _probe_points() -> void:
	print("os pontos")
	var cup := KartCup.new(1, 1)
	_equals(cup.grid(), [0, 1, 2, 3, 4, 5], "a primeira corrida larga como a avulsa, com o jogador em último")
	_equals([cup.track(), cup.race_seed()], [cup.tracks[0], 1], "e é a primeira pista")
	cup.finish([5, 4, 3, 2, 1, 0])
	_equals(range(6).map(cup.points_of), [1, 2, 3, 5, 7, 10], "10, 7, 5, 3, 2 e 1")
	_equals(cup.standings(), [5, 4, 3, 2, 1, 0], "a tabela vem do maior")
	_equals(cup.grid(), [0, 1, 2, 3, 4, 5], "a segunda larga na ordem inversa da tabela")
	_equals([cup.track(), cup.race_seed()], [cup.tracks[1], 2], "em outra pista, com outra semente")
	cup.finish([4, 5, 0, 1, 2, 3])
	_equals([cup.points_of(4), cup.points_of(5), cup.gained(4)], [17, 17, 10], "o 5 e o 4 empatam")
	_equals(cup.standings().slice(0, 2), [4, 5], "e fica na frente quem chegou antes na última")
	_equals(cup.grid().slice(4), [5, 4], "que larga atrás do outro")
	_check(not cup.over(), "duas corridas não fecham o campeonato")
	cup.finish([0, 1, 2, 3, 4, 5])
	cup.finish([0, 1, 2, 3, 4, 5])
	_check(cup.over(), "quatro fecham")
	_equals(range(6).reduce(func(sum: int, seat: int) -> int: return sum + cup.points_of(seat), 0), 4 * 28, "e nenhum ponto se perde")


func _probe_disk() -> void:
	print("no disco")
	var cup := KartCup.new(99, 2)
	cup.finish([5, 0, 1, 2, 3, 4])
	cup.finish([1, 5, 0, 2, 3, 4])
	_equals(KartCup.unpack(cup.pack().slice(1)), cup.rounds, "e pela rede ele vai e volta igual")
	_equals([KartCup.unpack(PackedByteArray([0, 1, 2])), KartCup.unpack(PackedByteArray([0, 0, 1, 2, 3, 4]))], [[], []], "o que chega torto não entra")
	Prefs.set_kart_cup(cup.save())
	Prefs.forget()
	var back := KartCup.restore(Prefs.kart_cup())
	_check(back != null, "o app fechado e aberto acha o campeonato")
	var older := cup.save()
	older.erase("tracks")
	var then := KartCup.restore(older).tracks
	_check(range(1, 200).all(func(s: int) -> bool:
		return not 6 in KartCup.restore({"seed": s, "level": 1, "rounds": []}).tracks), "o começado antes do Fliperama continua sem ele")
	_equals(then, KartCup.new(99, 2, KartCup.BIG_BEFORE).tracks, "nas pistas que ele já tinha")
	older["tracks"] = [0, 6, 1, 3]
	_equals(KartCup.restore(older).tracks, [0, 6, 1, 3] as Array[int], "e o novo guarda as próprias pistas")
	_equals([back.tracks, back.rounds, back.level, back.standings(), back.track()], [cup.tracks, cup.rounds, 2, cup.standings(), cup.tracks[2]], "igual, na terceira corrida")
	for bad: Dictionary in [{}, {"seed": 1, "level": 1, "rounds": [], "tracks": [0, 9, 1, 3]}, {"seed": 1, "level": 1, "rounds": [], "tracks": [0, 3]}, {"seed": 1}, {"seed": 1, "level": 1, "rounds": [[0, 1]]}, {"seed": 1, "level": 1, "rounds": [[0, 0, 1, 2, 3, 4]]},
			{"seed": "1", "level": 1, "rounds": []}, {"seed": 1, "level": 1, "rounds": [range(6), range(6), range(6), range(6)]}]:
		_check(KartCup.restore(bad) == null, "não continua de %s" % str(bad).left(60))


## `GameSetup` pelo arquivo: um `--script` não conhece os autoloads que ele cita.
func _probe_page() -> void:
	print("na página do jogo")
	var game := root.get_node("Game")
	game.bot_level = 0
	var setup: Control = load("res://ui/game_setup.gd").new()
	root.add_child(setup)
	setup.setup(&"kart", game.Mode.SOLO)
	_equals(_page(setup), ["Continuar campeonato", false, true, false], "o que ficou no meio é oferecido, sem a pista e sem o nível")
	var notes: Array = setup._races.find_children("*", "Label", true, false)
	_check(notes.size() == 1 and "corrida 3 de 4" in notes[0].text and "17 pontos" in notes[0].text and "1º" in notes[0].text, "com os pontos certos (%s)" % notes[0].text)
	setup.start.pressed.emit()
	_check(game.kart_cup != null and game.kart_cup.rounds.size() == 2 and game.bot_level == 2, "o botão leva o guardado, no nível dele")
	setup.select_mode(game.Mode.ONLINE)
	_check(setup._section("kind").visible, "a sala também pergunta corrida ou campeonato")
	_equals(_page(setup), ["Criar sala", false, true, true], "o campeonato dela mostra as pistas e pergunta o nível")
	_equals(setup._races.find_children("*", "Label", true, false).size(), 0, "é outro, do começo")
	var stored := Prefs.kart_cup()
	setup.start.pressed.emit()
	var option: int = game.host_option(&"kart")
	_equals([game.kart_cup_of(option).tracks, game.kart_level_of(option)], [setup._room_cup.tracks, game.bot_level], "e quem entra recebe as mesmas pistas e o nível")
	_equals(Prefs.kart_cup(), stored, "sem mexer no guardado")
	setup._select_cup(false)
	_equals(_page(setup), ["Criar sala", true, false, true], "a corrida avulsa da sala pergunta a pista")
	setup.start.pressed.emit()
	_check(game.kart_cup == null and game.kart_cup_of(game.host_option(&"kart")) == null, "e não leva campeonato")
	setup._select_cup(true)
	setup.select_mode(game.Mode.SOLO)
	setup._select_cup(false)
	_equals(_page(setup), ["Jogar contra o bot", true, false, true], "a corrida avulsa pergunta a pista e o nível")
	var shown := func(key: String) -> bool: return setup._section(key).visible
	_check(shown.call("items") and Prefs.kart_items(), "e os itens, que vêm ligados")
	setup._items.get_child(1).pressed.emit()
	_check(not Prefs.kart_items(), "dá para desligar, e a escolha fica no aparelho")
	setup._items.get_child(0).pressed.emit()
	_check(Prefs.kart_items(), "e ligar de novo")
	setup.select_mode(game.Mode.ONLINE)
	_check(shown.call("items"), "na sala, quem a abre também escolhe")
	setup.select_mode(game.Mode.SOLO)
	setup._select_cup(true)
	var saved := Prefs.kart_cup()
	setup._races.get_child(1).pressed.emit()
	_equals(_page(setup), ["Começar campeonato", false, true, true], "sortear outro volta a perguntar o nível")
	_equals(Prefs.kart_cup(), saved, "e o guardado só sai quando o novo começa")
	var drawn: Array = setup._cup.tracks
	setup.setup(&"kart", game.Mode.SOLO)
	_equals(setup._cup.tracks, drawn, "a página refeita não sorteia de novo")
	game.bot_level = 1
	setup.start.pressed.emit()
	_equals([Prefs.kart_cup()["rounds"], Prefs.kart_cup()["level"]], [[], 1], "o novo toma o lugar dele")
	setup.setup(&"chess", game.Mode.SOLO)
	setup.start.pressed.emit()
	_check(game.kart_cup == null and not setup._section("races").visible, "outro jogo não leva o campeonato")
	setup.free()
	Prefs.set_kart_cup({})
	game.mode = game.Mode.HOTSEAT
	await process_frame


func _page(setup: Control) -> Array:
	return [setup.start.text] + ["format", "races", "level"].map(func(key: String) -> bool: return setup._section(key).visible)


func _probe_races() -> void:
	print("um campeonato inteiro pela cena")
	var game := root.get_node("Game")
	# Um servidor que não responde: o prêmio fica na fila do aparelho, onde dá para contar.
	OS.set_environment("CASCAPP_PB_URL", "http://127.0.0.1:9")
	game.mode = game.Mode.SOLO
	game.game_id = &"kart"
	var scene: Node3D = load("res://scenes/kart_match.tscn").instantiate()
	scene.cup = KartCup.new(7, 1)
	scene.autopilot = true
	root.add_child(scene)
	var cup: KartCup = scene.cup
	var looks: Dictionary = scene._dressed.duplicate(true)
	var memory: Array[float] = []
	var nodes: Array[int] = []
	var paint: Material = scene._paint
	for round in KartCup.RACES:
		await process_frame
		var wanted: String = game.KART_TRACKS[cup.tracks[round]]["track"]
		var spots: Array = scene.karts.map(func(k: Kart) -> float: return scene.curve.get_closest_offset(k.global_position))
		var order := range(6)
		order.sort_custom(func(a: int, b: int) -> bool: return spots[a] > spots[b])
		_equals([scene.track, scene.race.laps, order], [wanted, 3 if round % 2 == 0 else 2, cup.grid()], "corrida %d: %s, na grade da tabela" % [round + 1, wanted])
		_equals(range(6).map(scene.race.place_of), range(6).map(func(i: int) -> int: return cup.grid().find(i) + 1), "o placar já conta o lugar na grade")
		_check(scene._dressed == looks, "com os mesmos cinco bots")
		_check(scene._paint == paint, "e a mesma tinta: outra compilaria o shader de novo na largada")
		_equals([scene._intro.visible, scene._intro_rows.get_child_count()], [round > 0, 7 * 4 if round > 0 else 0], "a tela da próxima pista, com a tabela, vem da segunda em diante")
		if round > 0:
			var cells: Array = scene._intro_rows.get_children().map(func(cell: Label) -> String: return cell.text)
			_equals([scene._intro_name.text, scene._intro_round.text, cells[5], cells[7]], [game.KART_TRACKS[cup.tracks[round]]["label"], "Corrida %d de 4" % (round + 1), scene._name_of(cup.standings()[0]), str(cup.points_of(cup.standings()[0]))], "com a pista e quem lidera")
			while scene._count > scene.COUNTDOWN - 0.1:
				await physics_frame
			_check(not scene._intro.visible and scene.race.time == 0.0, "e sai antes da contagem")
		while not scene._result.visible:
			await physics_frame
			if scene.race.time > 400.0:
				_check(false, "o jogador chega")
				return
		memory.append(OS.get_static_memory_usage() / 1e6)
		nodes.append(int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)))
		_equals(cup.rounds.size(), round + 1, "chegou em %.0f s, em %dº" % [scene.race.time, cup.rounds.back().find(5) + 1])
		_equals(scene._result_rows.get_child_count(), 7 * 4, "a tabela tem os seis, os pontos e o total")
		if round < KartCup.RACES - 1:
			_equals(Prefs.kart_cup(), cup.save(), "e já está no disco")
			_equals(scene._again_button.text, "Próxima corrida: %s" % game.KART_TRACKS[cup.tracks[round + 1]]["label"], "o botão diz a próxima pista")
			await scene._press_again()
	_equals([Prefs.kart_cup(), scene._again_button.text], [{}, "Ver o pódio"], "a última tira o campeonato do disco")
	scene._again()
	var place := cup.standings().find(5) + 1
	var bonus := Prefs.pending_rewards().filter(func(entry: Dictionary) -> bool: return entry["result"].begins_with("cup"))
	_equals(bonus, [{"game": "kart", "result": "cup%d" % place, "key": "kart-cup:7"}] if place <= 3 else [], "o %dº lugar pede o bônus do pódio uma vez" % place)
	_equals(Prefs.pending_rewards().size() - bonus.size(), 4, "além do prêmio de cada corrida")
	_check(scene._podium.visible and scene._podium.get_child_count() == 3 and not scene._result_header.visible, "o pódio tem três degraus")
	print("  memória por corrida (MB): %s; nós: %s" % [memory.map(func(m: float) -> String: return "%.1f" % m), nodes])
	_check(memory[3] <= memory[0] * 1.1, "a memória da 4ª corrida fica a até 10% da 1ª")
	scene._again()
	_check(not scene._podium.visible and not scene._result.visible and scene.cup != cup and scene.cup.rounds.is_empty(), "e dali começa outro")
	_equals(Prefs.kart_cup(), scene.cup.save(), "que já fica guardado")
	# Em rede, a classificação pode fechar com este aparelho ainda na pista.
	scene._number = KartCup.RACES
	scene._take_rounds(range(KartCup.RACES).map(func(_i: int) -> Array: return [5, 0, 1, 2, 3, 4]))
	_check(not scene._result.visible and Prefs.pending_rewards().back() == {"game": "kart", "result": "cup1", "key": "kart-cup:%d" % scene.cup.seed_value}, "o campeão que ainda corre já pede o bônus")
	scene.queue_free()
	await process_frame


func _equals(got: Variant, wanted: Variant, label: String) -> void:
	_check(got == wanted, label if got == wanted else "%s (obtido %s, esperado %s)" % [label, got, wanted])


func _check(condition: bool, label: String) -> void:
	if condition:
		print("  ok  ", label)
	else:
		_failures += 1
		printerr("  FALHOU  ", label)
