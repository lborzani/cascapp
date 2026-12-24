extends SceneTree

## A cena do kart rodando de verdade (física da Godot, ruas da Metrópole), sem tela.
##
##   godot --headless --fixed-fps 60 --path . --script res://tests/kart_scene_probe.gd
##
## O que se cobra: a cena abre, o kart anda pela pista acelerando sem cair, e,
## jogado contra a mureta, não passa dela.

var _failures := 0


func _initialize() -> void:
	# Script que não compila deixa o `await` esperando para sempre.
	create_timer(120.0).timeout.connect(func() -> void:
		printerr("FALHOU: passou do prazo")
		quit(1))
	_run()


func _run() -> void:
	var scene: Node3D = load("res://scenes/kart_match.tscn").instantiate()
	# Um kart só, sem bots no caminho; espera a contagem da largada.
	scene.racers = 1
	scene.track = "metropole"
	root.add_child(scene)
	await process_frame
	while scene._count > 0.0:
		await physics_frame
	var kart: Kart = scene.kart
	var pad: KartPad = scene.pad
	pad.set_process(false)
	_check(kart != null and kart.pilot != null, "a cena abre com o kart e o piloto")

	print("acelerando 5 s pela reta")
	var from := kart.global_position
	pad.gas = true
	await _frames(300)
	var moved := kart.global_position - from
	_check(moved.length() > 40.0, "andou %.1f m" % moved.length())
	_check(moved.z < 0.0, "para a frente da largada (-z)")
	_check(kart.global_position.y > -0.5 and kart.global_position.y < 1.0, "e segue no asfalto (y %.2f)" % kart.global_position.y)

	print("o minimapa")
	var map: KartMap = scene.map
	var box := Rect2(Vector2.ZERO, map.size)
	_check(Array(map._line).all(func(p: Vector2) -> bool: return box.has_point(p)), "a pista cabe na caixa (%s)" % map.size)
	var dot: Vector2 = map._spots[0]
	var off: float = Array(map._line).map(func(p: Vector2) -> float: return p.distance_to(dot)).min()
	_check(map._spots.size() == 1 and off < 4.0, "o ponto do jogador está em cima da pista (a %.1f px)" % off)
	_check(dot.distance_to(map._line[0]) > 5.0, "e saiu da largada com o kart")

	print("volante todo para a direita, contra a mureta, 6 s")
	var curve: Curve3D = scene.curve
	var worst := 0.0
	pad.steer = -1.0
	for i in 360:
		await physics_frame
		var p := kart.global_position
		var c := curve.get_closest_point(p)
		worst = maxf(worst, Vector2(p.x - c.x, p.z - c.z).length())
	# Fora da pista, volta à linha central.
	kart.global_position += Vector3(0.0, -8.0, 0.0)
	await _frames(3)
	_check(kart.global_position.y > -0.5, "caído, volta para a pista (y %.2f)" % kart.global_position.y)
	_check(worst < scene.road_width * 0.5, "o centro do kart nunca passou da mureta (máximo %.2f m do meio)" % worst)
	_check(kart.global_position.y > -0.5, "e não caiu da pista")

	print("desenho entre os ticks")
	var a: Vector3 = kart._prev.origin
	var b: Vector3 = kart._curr.origin
	_check(a.distance_to(b) > 0.01, "o kart andou no último tick")
	var mid := a.lerp(b, 0.5)
	_check(a.lerp(b, 0.0).is_equal_approx(a) and kart.smooth().origin.distance_to(mid) <= a.distance_to(b) * 0.51 + 0.001,
			"o desenho fica entre a posição do tick anterior e a do atual")

	print("o polegar escorrega do acelerador para o DRIFT")
	pad.steer = 0.0
	pad.drift = false
	pad.gas = false
	var buttons: Dictionary = pad._buttons()
	_touch(0, buttons["gas"][0], true)
	_check(pad.gas and not pad.drift, "tocar no ▲ acelera")
	_drag(0, buttons["drift"][0])
	_check(pad.drift and pad.gas, "escorregar até o DRIFT faz drift e continua acelerando")
	_drag(0, buttons["gas"][0])
	_check(pad.gas and not pad.drift, "e voltar ao ▲ solta o drift")
	_touch(0, buttons["gas"][0], false)
	_check(not pad.gas, "levantar o dedo solta tudo")

	print("a pergunta de sair para a corrida")
	pad.gas = true
	await _frames(60)
	scene.go_back()
	await _frames(2)
	var held_at := kart.global_position
	var held_time: float = scene.race.time
	await _frames(30)
	_check(kart.global_position.is_equal_approx(held_at), "o kart fica onde estava")
	_check(is_equal_approx(scene.race.time, held_time), "e o tempo também")
	scene._leave._dismiss()
	await _frames(30)
	_check(scene.race.time > held_time and not kart.global_position.is_equal_approx(held_at), "continuar solta os dois")
	scene.queue_free()
	await process_frame
	await _probe_app()
	await _probe_skins()

	if _failures == 0:
		print("OK — cena do kart.")
	else:
		printerr("%d teste(s) falharam." % _failures)
	quit(1 if _failures > 0 else 0)


## Do catálogo ao prêmio. `Game` pelo nó: um `--script` não conhece os autoloads.
func _probe_app() -> void:
	print("no app")
	var game := root.get_node("Game")
	_check(game.games_in(&"esporte").has(&"kart"), "o kart está no catálogo, em Esporte")
	game.start_solo(&"kart")
	game.set_format(2, &"kart")
	var scene: Node3D = load("res://scenes/kart_match.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	_equals(scene.track, "salao", "a corrida abre na pista escolhida")
	var trips: Array = game.KART_TRACKS.map(func(entry: Dictionary) -> bool:
		var packed: int = game.kart_option(entry["value"], 2, 0xFFFFF)
		return [game.kart_track_of(packed), game.kart_level_of(packed), game.kart_seed_of(packed)] == [entry["value"], 2, 0x100000])
	_check(trips.size() == 6 and trips.all(func(same: bool) -> bool: return same), "as seis pistas, o nível e a semente cabem no número da sala")
	_check(game.match_started_at > 0, "e conta como partida")
	game.match_started_at = 0  # daqui em diante nada entra no histórico do aparelho
	scene._count = 0.0
	# Na ordem de `ResultHeader.Mood`: 0 vitória, 1 empate, 2 derrota.
	var paid := []
	for place in range(1, 7):
		scene.race = KartRace.new(scene.curve.get_baked_length(), scene.racers)
		for i in place:
			scene.race.racers[i if i < place - 1 else scene.player].finish = 100.0 + i
		scene.race.time = 110.0
		scene._show_result()
		paid.append([scene._result_header.place, scene._result_header.mood])
	_equals(paid, [[1, 0], [2, 1], [3, 1], [4, 2], [5, 2], [6, 2]], "1º paga vitória, 2º e 3º empate, o resto derrota")
	scene._again()
	_check(not scene._result.visible and scene._count > 0.0, "correr de novo volta para a contagem")
	scene.queue_free()
	await process_frame


## Os karts da loja: modelo, pose e ícone de cada um, e a troca na hora de vestir.
func _probe_skins() -> void:
	print("karts da loja")
	var seat := Color("123456")
	var kart := Kart.new()
	kart.hold(true)
	root.add_child(kart)
	kart.dress({}, seat)
	_check(kart._paint != null and kart._paint.albedo_color == seat, "o padrão pega a cor do assento")
	for id: String in Cosmetics.of_slot(Cosmetics.KART):
		kart.dress({"kart": id}, seat)
		await process_frame
		var nodes := kart._model.find_children("*", "MeshInstance3D", true, false).map(func(n: Node) -> String: return n.name)
		nodes.sort()
		_equals(nodes, ["body", "column", "steer", "wheel_fl", "wheel_fr", "wheel_rl", "wheel_rr"], "%s: todas as peças" % id)
		_check(kart._paint == null and kart._poses.size() == 3 and ResourceLoader.exists(Kart.SKINS + id + ".png"), "%s: cor fixa, três poses e ícone" % id)
	kart.dress({"kart": "kart_do_futuro"}, seat)
	_check(kart._source == Kart.DEFAULT and kart._paint != null, "kart que o app não conhece vira o padrão")
	kart.queue_free()
	await process_frame


func _equals(got: Variant, wanted: Variant, label: String) -> void:
	_check(got == wanted, label if got == wanted else "%s (obtido %s)" % [label, got])


func _touch(index: int, at: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = at
	event.pressed = pressed
	root.push_input(event, true)  # já nas coordenadas da base, sem a escala da janela


func _drag(index: int, at: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = at
	root.push_input(event, true)  # já nas coordenadas da base, sem a escala da janela


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _check(condition: bool, label: String) -> void:
	if condition:
		print("  ok  ", label)
	else:
		_failures += 1
		printerr("  FALHOU  ", label)
