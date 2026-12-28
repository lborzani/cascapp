extends SceneTree

## A cena do vôlei, sem tela.
##
##   godot --headless --fixed-fps 60 --path . --script res://tests/volley_scene_probe.gd
##
## O que se cobra: a câmera mostra a quadra, a rede e o alto do arco em 16:9, 4:3 e
## 20:9, sem os controles por cima de quem joga; o controle anda, pula e bate com
## dois dedos; a pergunta de sair para tudo; e uma partida inteira vai do saque ao
## cartão do fim, e recomeça.

const ShotStage := preload("res://tests/shot_stage.gd")

var _failures := 0


func _initialize() -> void:
	create_timer(900.0).timeout.connect(func() -> void:
		printerr("FALHOU: passou do prazo")
		quit(1))
	_run()


func _run() -> void:
	for size: Vector2i in [Vector2i(1280, 720), Vector2i(1600, 720), Vector2i(1024, 768)]:
		_check(await _probe_camera(size) == true, "câmera %s conferida" % size)
	_check(await _probe_play() == true, "jogo conferido")
	_check(await _probe_match() == true, "partida conferida")
	_check(await _probe_contact() == true, "contato conferido")
	_check(await _probe_scenery() == true, "cenários conferidos")
	if _failures == 0:
		print("OK — cena do vôlei.")
	else:
		printerr("%d teste(s) falharam." % _failures)
	quit(1 if _failures > 0 else 0)


func _probe_camera(size: Vector2i) -> bool:
	print("a câmera em %dx%d" % [size.x, size.y])
	var stage := ShotStage.make(root, size)
	var scene: Node3D = load("res://scenes/volley_match.tscn").instantiate()
	stage.add_child(scene)
	await _frames(3)
	var camera: Camera3D = scene.camera
	var view := Vector2(stage.size_2d_override)
	var scale := view.x / camera.get_viewport().get_visible_rect().size.x
	var see := func(at: Vector3) -> Vector2: return camera.unproject_position(at) * scale
	var screen := Rect2(Vector2.ZERO, view)
	var x := VolleySim.HALF_X
	var z := VolleySim.HALF_Z
	var corners := true
	for spot: Vector3 in [Vector3(-x, 0, z), Vector3(x, 0, z), Vector3(-x, 0, -z), Vector3(x, 0, -z)]:
		corners = corners and screen.grow(-20.0).has_point(see.call(spot))
	_check(corners, "a quadra inteira aparece")
	_check(absf(see.call(Vector3(0, 1, 0)).x - view.x / 2.0) < 1.0, "a rede fica no meio")
	var top: float = see.call(Vector3(0.0, VolleySim.PASS_PEAK + VolleySim.BALL_R, -z)).y
	_check(top > 0.0, "o alto do arco cabe na tela (a %.0f do topo)" % top)
	var edge: float = see.call(Vector3(-x - VolleySim.APRON_X, 1.0, z + VolleySim.APRON_Z)).x
	_check(edge > 0.0, "e quem sai pelo canto de perto continua na tela (a %.0f da borda)" % edge)
	# Quem está dentro da quadra, dos pés à cabeça, contra cada controle.
	var circles := [[scene.pad._stick_home(), VolleyPad.STICK_R]]
	for button: Array in scene.pad._buttons().values():
		circles.append(button)
	var gap := 999.0
	for i in 25:
		for j in 7:
			var foot := Vector3(lerpf(-x, x, i / 24.0), 0.0, lerpf(-z, z, j / 6.0))
			for height: float in [0.0, 0.6, 1.2, 1.9]:
				for circle: Array in circles:
					gap = minf(gap, (see.call(foot + Vector3.UP * height) as Vector2).distance_to(circle[0]) - float(circle[1]))
	_check(gap > 0.0, "nenhum controle cobre quem está na quadra (folga de %.0f)" % gap)
	stage.free()
	return true


func _probe_play() -> bool:
	print("o jogo")
	var scene: Node3D = load("res://scenes/volley_match.tscn").instantiate()
	root.add_child(scene)
	await _frames(3)
	var sim: VolleySim = scene.sim
	var me: VolleySim.Athlete = scene.me
	var pad: VolleyPad = scene.pad
	_check(root.get_node("Game").games_in(&"esporte").has(&"volley"), "está no catálogo, em Esporte")
	_equals(sim.phase, VolleySim.Phase.SERVE, "abre no saque, com a bola comigo")
	_equals(sim.server, 0, "e quem saca sou eu")
	await _frames(40)
	_touch(1, pad._buttons()["hit"][0], true)
	_touch(1, pad._buttons()["hit"][0], false)
	await _frames(3)
	_check(sim.live and sim.landing().x > 0.0, "BATER saca")

	# Daqui em diante só a bola e eu: sem partida, e com os bots longe.
	sim.goal = 0
	sim.phase = VolleySim.Phase.RALLY
	me.pos = Vector3(-3.7, 0.0, 1.0)
	print("dois dedos")
	sim.live = false
	var from := me.pos
	_touch(0, Vector2(120, 300), true)
	_drag(0, Vector2(120, 250))
	await _frames(20)
	_check(me.pos.z < from.z - 1.0 and absf(me.pos.x - from.x) < 0.1, "o polegar para cima leva ao fundo da tela")
	_touch(1, pad._buttons()["jump"][0], true)
	await _frames(3)
	_check(me.airborne() and pad.stick.y < -0.9, "PULAR pula sem soltar o direcional")
	_touch(1, pad._buttons()["jump"][0], false)
	_touch(0, Vector2(120, 250), false)
	_check(pad.stick == Vector2.ZERO, "levantar o polegar para")
	await _frames(60)
	# Apertar e soltar entre dois ticks: o aperto não se perde.
	sim.throw_ball(me.pos + Vector3(0.3, 1.2, 0.0), Vector2(me.pos.x, me.pos.z), 1.5)
	_touch(1, pad._buttons()["hit"][0], true)
	_touch(1, pad._buttons()["hit"][0], false)
	await _frames(2)
	_equals(sim.touches, 1, "um toque rápido no BATER bate na bola")

	print("o desenho e a pergunta de sair")
	await _frames(5)
	var drawn: Vector3 = scene.players[0].position
	_check(drawn.distance_to(me.pos) < 0.2, "o avatar está onde a conta diz")
	_check(scene._marker.visible, "e o círculo marca a queda")
	print("a cortada e a areia")
	sim.last = -1
	sim.touches = 2
	me.pos = Vector3(-1.5, 1.2, 0.0)
	me.vel = Vector3(0.0, 1.0, 0.0)
	sim.throw_ball(Vector3(-1.1, 3.0, 0.0), Vector2(-1.0, 0.0), 3.2)
	sim.touches = 2
	_touch(1, pad._buttons()["hit"][0], true)
	_touch(1, pad._buttons()["hit"][0], false)
	await _frames(3)
	_equals(me.swing, VolleySim.Kind.SPIKE, "BATER no ar corta")
	_check(scene._fx._flash.visible and scene._fx._shake_left > 0.0, "a cortada estala e a câmera treme")
	_check(_roundness(scene._ball) < 0.9, "e a bola achata (%.2f)" % _roundness(scene._ball))
	await _frames(9)
	_check(_roundness(scene._ball) > 0.99, "e em 0,15 s está redonda")
	await _frames(21)
	_check(is_zero_approx(scene.camera.h_offset) and not scene._fx._flash.visible, "e a câmera volta ao lugar")
	var cheers := {}
	var laments := {}
	for turn in 12:
		sim.score = [turn, 0]
		scene._moods(0)
		for team in 2:
			var pair: Array = scene.players.filter(func(p: VolleyPlayer) -> bool: return sim.athletes[scene.players.find(p)].team == team)
			if pair[0].act == pair[1].act:
				_check(false, "a dupla não repete a reação (placar %d)" % turn)
			for p: VolleyPlayer in pair:
				(cheers if team == 0 else laments)[p.act] = true
	_check(cheers.size() >= 3 and laments.size() >= 2, "%d comemorações e %d lamentos, sem a dupla repetir" % [cheers.size(), laments.size()])
	sim.score = [0, 0]
	scene._moods(-1)
	scene.go_back()
	await _frames(2)
	var held := sim.ball
	await _frames(20)
	_check(sim.ball == held, "a bola para no ar")
	scene._leave._dismiss()
	await _frames(20)
	_check(sim.ball != held, "e continuar a solta")
	scene.queue_free()
	await process_frame
	return true


## O lado mais curto da bola sobre o mais comprido: 1 é redonda.
func _roundness(ball: Node3D) -> float:
	var low := 99.0
	var high := 0.0
	for k in 200:
		var tip := (ball.basis * Vector3.UP.rotated(Vector3.RIGHT, k * 2.399).rotated(Vector3.UP, k * 0.71)).length()
		low = minf(low, tip)
		high = maxf(high, tip)
	return low / high


func _probe_match() -> bool:
	print("uma partida inteira")
	var game := root.get_node("Game")
	game.start_solo(&"volley")
	game.set_format(7, &"volley")
	_equals(game.format_value(&"volley"), 7, "a página guarda o limite escolhido")
	var scene: Node3D = load("res://scenes/volley_match.tscn").instantiate()
	scene.autopilot = true
	scene.level = 0
	scene.match_seed = 7
	root.add_child(scene)
	var sim: VolleySim = scene.sim
	_equals(sim.goal, 7, "e a partida o usa")
	_check(game.match_started_at > 0, "e conta como partida")
	var before: Array = Prefs.history()
	for i in 60 * 60 * 6:
		await physics_frame
		if scene._result.visible:
			break
	_check(scene._result.visible and maxi(sim.score[0], sim.score[1]) == 7, "do saque ao cartão do fim (%s)" % [sim.score])
	_equals([scene._scores[0].text, scene._scores[1].text], [str(sim.score[0]), str(sim.score[1])], "o placar na tela é o da conta")
	# O histórico desta máquina volta como estava.
	var last: Dictionary = Prefs.history()[0]
	_equals([str(last["game"]), str(last["result"])], ["volley", "win" if sim.score[0] == 7 else "loss"], "a partida entra no histórico")
	_check(("%d x %d" % [sim.score[0], sim.score[1]]) in str(last), "com o placar")
	Prefs._file().set_value(Prefs.HISTORY_SECTION, Prefs.HISTORY_KEY, before)
	Prefs._file().save(Prefs.PATH)
	scene._again()
	await _frames(2)
	_check(not scene._result.visible and sim.score == [0, 0] and sim.phase == VolleySim.Phase.SERVE, "jogar de novo zera tudo")
	scene.queue_free()
	await process_frame
	return true


## No quadro do golpe, o braço está na bola: do centro dela (raio 0,2 m) ao antebraço ou à
## mão mais perto. Os bots jogam uma partida inteira. E ninguém de pé enterra o pé.
func _probe_contact() -> bool:
	print("a mão na bola")
	var scene: Node3D = load("res://scenes/volley_match.tscn").instantiate()
	scene.autopilot = true
	scene.level = 2
	scene.points = 7
	scene.match_seed = 11
	root.add_child(scene)
	var sim: VolleySim = scene.sim
	var before: Array = Prefs.history()
	var gaps := {}
	var hits := []
	var lowest := 0.0
	for i in 60 * 60 * 8:
		# O sinal vem depois da conta e antes do desenho: o golpe visto aqui só está na tela
		# no sinal seguinte.
		await process_frame
		for hit: Array in hits:
			gaps.get_or_add(hit[0], []).append(_arm_gap(scene.players[hit[1]].avatar, hit[2]))
		hits.clear()
		for player: VolleyPlayer in scene.players:
			if not player._was_lying:
				lowest = minf(lowest, _sole(player.avatar))
		for event in sim.events:
			if event["type"] == "hit":
				hits.append(["MERGULHO" if event["dive"] else VolleySim.Kind.keys()[event["kind"]], event["who"], sim.ball])
		if scene._result.visible:
			break
	# O histórico desta máquina volta como estava.
	Prefs._file().set_value(Prefs.HISTORY_SECTION, Prefs.HISTORY_KEY, before)
	Prefs._file().save(Prefs.PATH)
	var near := 0
	var all := 0
	for name: String in gaps:
		var list: Array = gaps[name]
		list.sort()
		var close := list.filter(func(gap: float) -> bool: return gap <= 0.35).size()
		near += close
		all += list.size()
		print("      %-9s %3d golpes, %3d%% na mão, mediana %.2f m, pior %.2f m" % [name, list.size(), 100 * close / list.size(), list[list.size() / 2], list[-1]])
	_check(lowest > -0.03, "os pés ficam em cima do chão (o mais fundo, %.3f m)" % lowest)
	_check(all > 50 and near >= all * 0.9, "%d de %d golpes com o braço na bola" % [near, all])
	scene.queue_free()
	await process_frame
	return true


## A altura do ponto mais baixo dos pés: o calcanhar, embaixo do tornozelo, e o bico.
func _sole(avatar: AvatarModel) -> float:
	var low := 99.0
	for side: String in ["l", "r"]:
		var bone := avatar.skeleton.find_bone("foot_" + side)
		var turned := avatar.skeleton.get_bone_global_pose(bone) * avatar.skeleton.get_bone_global_rest(bone).affine_inverse()
		var ankle := avatar.skeleton.get_bone_global_rest(bone).origin
		for spot: Vector3 in [Vector3(ankle.x, 0.0, 0.03), Vector3(ankle.x, 0.0, -0.12)]:
			low = minf(low, (avatar.skeleton.global_transform * (turned * spot)).y)
	return low


func _arm_gap(avatar: AvatarModel, ball: Vector3) -> float:
	var gap := 99.0
	for side: String in ["l", "r"]:
		var elbow := avatar.bone_position("forearm_" + side)
		var wrist := avatar.bone_position("hand_" + side)
		# A mão não tem osso na ponta: 9 cm além do pulso.
		var tip := wrist + (wrist - elbow).normalized() * 0.09
		gap = minf(gap, Geometry3D.get_closest_point_to_segment(ball, elbow, tip).distance_to(ball))
	return gap


func _probe_scenery() -> bool:
	print("os cenários")
	var scene: Node3D = load("res://scenes/volley_match.tscn").instantiate()
	root.add_child(scene)
	await _frames(2)
	var count: int = scene.SCENES.size()
	for pick in count:
		scene.scenery = pick
		scene.start_match()
		await _frames(2)
		var parts := ["ground", "props", "net", "crowd"].filter(func(part: String) -> bool: return scene._place.has_node(part))
		_check(parts.size() == 4 and (scene._foam != null) == scene._place.has_node("foam"), "%s tem chão, rede e plateia" % scene.SCENES[pick]["model"])
	scene.scenery = -1
	var seen := {}
	var repeated := 0
	for i in 60:
		var before: int = scene.last_scenery
		scene._again()
		seen[scene.last_scenery] = true
		repeated += int(scene.last_scenery == before)
	_equals([repeated, seen.size()], [0, count], "jogar de novo muda sempre, e todos saem")
	var left: int = scene.last_scenery
	scene.queue_free()
	await process_frame
	scene = load("res://scenes/volley_match.tscn").instantiate()
	root.add_child(scene)
	await _frames(2)
	_check(scene.last_scenery != left, "e sair e entrar também muda")
	_equals(scene.get_children().filter(func(node: Node) -> bool: return node.has_node("crowd")).size(), 1, "com um cenário só na tela")
	scene.queue_free()
	await process_frame
	return true


func _touch(index: int, at: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = at
	event.pressed = pressed
	root.push_input(event, true)


func _drag(index: int, at: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = at
	root.push_input(event, true)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _equals(got: Variant, wanted: Variant, label: String) -> void:
	_check(got == wanted, label if got == wanted else "%s (obtido %s, esperado %s)" % [label, got, wanted])


func _check(condition: bool, label: String) -> void:
	if condition:
		print("  ok  ", label)
	else:
		_failures += 1
		printerr("  FALHOU  ", label)
