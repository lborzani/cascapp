extends SceneTree

## As peças da pista de fliperama (`KartHazards`): cada salto na pista de verdade, da
## velocidade de quem quase parou à da rainha com turbo; o arco que os outros aparelhos
## calculam; e o efeito da placa, do bumper e da bola de aço.
##
##   godot --headless --fixed-fps 60 --path . --script res://tests/kart_hazards_probe.gd

const K := KartItems.Kind

var _failures := 0
var _scene: Node3D = null


func _initialize() -> void:
	_scene = load("res://scenes/kart_match.tscn").instantiate()
	_scene.track = "fliperama"
	_scene.racers = 1
	_scene.race_seed = 1
	_scene.with_items = true
	root.add_child(_scene)
	await process_frame
	while _scene.race.time <= 0.0:
		await physics_frame
	await _leaps()
	_pieces()
	await _ball()
	_boxes()
	if _failures == 0:
		print("OK — rampas e obstáculos do kart.")
	else:
		printerr("%d teste(s) falharam." % _failures)
	quit(1 if _failures > 0 else 0)


## Põe o kart a `offset` m, `aside` m para a direita, com o rumo `turn` rad fora do da pista.
func _put(offset: float, aside: float, turn: float, speed: float) -> void:
	var frame: Array = _scene._frame(offset)
	_scene.kart.place(frame[0] + frame[1] * aside + Vector3.UP * 0.02, (frame[2] as Vector3).rotated(Vector3.UP, turn))
	_scene.kart.physics.speed = speed


func _leaps() -> void:
	print("os saltos")
	var hazards: KartHazards = _scene.hazards
	var kart: Kart = _scene.kart
	var best := KartTune.of([1, 0, 0])
	for pick in 3:
		if KartTune.of([pick, 0, 0]).top > best.top:
			best = KartTune.of([pick, 0, 0])
	var fastest := KartPhysics.BOOST_SPEED * KartPhysics.QUEEN_SCALE * best.top
	_check(hazards.ramps.size() >= 3, "%d rampas na volta" % hazards.ramps.size())
	for ramp in hazards.ramps:
		for speed: float in [3.0, KartPhysics.MAX_SPEED, fastest]:
			var farthest := 0.0
			var highest := 0.0
			var out := false
			var off := 0.0
			var landed := true
			for turn: float in [-0.2, 0.0, 0.2]:
				_put(ramp.from - 1.0, 0.0, turn, speed)
				kart.physics.tune = best
				var trail := []
				var flew := false
				landed = false
				for tick in 400:
					# A velocidade de quem chega: aqui quem dirige é a prova.
					if not kart.physics.airborne:
						kart.physics.speed = speed
					await physics_frame
					var offset: float = _scene.curve.get_closest_offset(kart.global_position)
					var frame: Array = _scene._frame(offset)
					var side: float = (kart.global_position - (frame[0] as Vector3)).dot(frame[1])
					var height: float = kart.global_position.y - (frame[0] as Vector3).y
					var past: float = hazards._gap(offset, ramp.from + ramp.length)
					out = out or absf(side) > _scene.road_width * 0.5
					highest = maxf(highest, height)
					trail.append([offset, height, kart.physics.speed])
					if past > 0.0 and kart.physics.airborne:
						flew = true
						farthest = maxf(farthest, past)
					if flew and not kart.physics.airborne:
						landed = true
						break
				if turn == 0.0:
					off = _worst_arc(trail)
			var label := "a %.0f m/s, da rampa a %.0f m" % [speed, ramp.from]
			_check(landed and not out and farthest < 40.0, "%s: sobe a %.1f m e pousa na pista, %.1f m adiante" % [label, highest, farthest])
			_check(off < 0.25, "%s: visto de outro aparelho, a %.2f m do arco no pior caso" % [label, off])
	_put(hazards.ramps[0].from + hazards.ramps[0].length + 3.0, 0.0, 0.0, 0.0)
	kart.gas = true
	for tick in 60:
		_scene.pad.gas = true
		await physics_frame
	_check(kart.physics.speed > 5.0 and not kart.physics.airborne, "quem cai logo depois da rampa segue pelo asfalto (%.1f m/s)" % kart.physics.speed)


## O kart como outro aparelho o vê: a pose de até 0,25 s atrás levada para a frente por
## `KartHazards.fly`. Devolve o maior erro de altura (m).
func _worst_arc(trail: Array) -> float:
	var worst := 0.0
	for late in [3, 9, 15]:
		for i in range(late, trail.size()):
			var from: Array = trail[i - late]
			var now: Array = trail[i]
			var seen: float = _scene.hazards.fly(from[0], from[1], _scene.hazards._gap(now[0], from[0]), from[2])
			worst = maxf(worst, absf(seen - now[1]))
	return worst


func _pieces() -> void:
	print("placa, bumper e bola")
	var hazards: KartHazards = _scene.hazards
	var other: KartHazards = KartHazards.new(JSON.parse_string(FileAccess.get_file_as_string("res://assets/kart/tracks/fliperama.json")), _scene.curve, 6)
	var limit: float = _scene.road_width * 0.5 - KartHazards.BALL_R
	var same := true
	var reach := Vector2.ZERO
	for tick in 1200:
		var time := tick / 60.0
		for k in hazards.balls.size():
			var side := hazards.ball_side(hazards.balls[k], time)
			same = same and side == other.ball_side(other.balls[k], time)
			reach = Vector2(minf(reach.x, side), maxf(reach.y, side))
	_check(same, "no mesmo tempo, a bola está no mesmo lugar em dois aparelhos")
	_check(reach.x < -limit + 0.3 and reach.y > limit - 0.3 and reach.x >= -limit and reach.y <= limit, "e vai de mureta a mureta (%.1f a %.1f m)" % [reach.x, reach.y])

	var body := KartPhysics.new()
	body.speed = 10.0
	var pad := hazards.pads[0]
	_check(other.step(0, body, pad.x, pad.y, 0.0, 0.0) == &"pad" and is_equal_approx(body.boost_time, KartPhysics.BOOST_TIME[2]), "a placa dá o turbo cheio do drift")
	_check(other.step(0, body, pad.x + 0.3, pad.y, 0.0, 0.0) == &"", "e avisa uma vez só")
	body = KartPhysics.new()
	_check(other.step(0, body, pad.x, pad.y, 1.0, 0.0) == &"" and body.boost_time == 0.0, "quem passa voando não pega")

	var post := hazards.bumpers[0]
	var forward := KartBot._heading(_scene.curve, post.x)
	body = KartPhysics.new()
	body.yaw = atan2(-forward.x, -forward.z)
	body.speed = 16.0
	_check(other.step(0, body, post.x - post.z - 0.5, post.y + 0.4, 0.0, 0.0) == &"bump", "o bumper rebate")
	_check(body.velocity().dot(forward) < 0.0 and body.velocity().dot(forward.cross(Vector3.UP)) > 0.0 and body.spin_time == 0.0, "para trás e para o lado, sem rodar")
	_check(other.step(0, body, post.x - post.z - 0.5, post.y + 0.4, 0.0, 0.0) == &"", "uma vez só: quem se afasta não leva outro")
	for tick in 60:
		body.step(0.0, true, false, false)
	_check(body.shove == Vector3.ZERO and body.speed > 5.0, "e o empurrão some")

	var ball := hazards.balls[0]
	body = KartPhysics.new()
	var hits := 0
	for tick in 120:
		hits += int(other.step(0, body, ball.offset, other.ball_side(ball, tick / 60.0), 0.0, tick / 60.0) == &"ball")
	_check(hits == 1, "a bola acerta uma vez, e a proteção segura as outras por 2 s")
	_check(other.step(1, body, ball.offset, other.ball_side(ball, 0.0), 1.5, 0.0) == &"", "quem salta passa por cima dela")

	print("os itens embaixo do salto")
	var items: KartItems = _scene.items
	for box in items.boxes:
		box.wait = INF
	for kind: int in [K.DOMINO, K.BOWL]:
		for up: bool in [true, false]:
			items.things.clear()
			items.guard.fill(0.0)
			_scene.kart.physics.spin_time = 0.0
			items.aloft[0] = up
			items.put(1, kind, 5, [100.0, 0.0, 0.0, 0.0])
			items.step([_scene.kart.physics] as Array[KartPhysics], [100.0] as Array[float], [0.0] as Array[float])
			_check((_scene.kart.physics.spin_time == 0.0) == up, "%s: %s" % [KartItems.LABELS[kind], "quem está no ar passa por cima" if up else "quem está no chão cai"])
	items.aloft[0] = false


## A bola na corrida: derruba, a Torre segura e a rainha nem sente.
func _ball() -> void:
	print("a bola na corrida")
	var hazards: KartHazards = _scene.hazards
	var ball := hazards.balls[0]
	for how: StringName in [&"nada", &"torre", &"rainha", &"sem itens"]:
		hazards.guard.fill(9.0)
		_scene.items.guard.fill(0.0)
		_scene.items.things.clear()
		_scene.items.shield[0] = 5.0 if how == &"torre" else 0.0
		var items: KartItems = _scene.items
		if how == &"sem itens":
			_scene.items = null
		_put(ball.offset, hazards.ball_side(ball, _scene.race.time), 0.0, 0.0)
		_scene.kart.physics.queen_time = 3.0 if how == &"rainha" else 0.0
		# Um tick com a conta nova do kart já nos itens.
		await physics_frame
		hazards.guard.fill(0.0)
		await physics_frame
		await physics_frame
		var spun: bool = _scene.kart.physics.spin_time > 0.0
		_check(spun == (how in [&"nada", &"sem itens"]), "com %s, %s" % [how, "roda" if spun else "segue em pé"])
		_scene.items = items


func _boxes() -> void:
	print("as caixas")
	var rows := KartItems.rows(_scene.curve, _scene.hazards)
	_check(rows.all(_scene.hazards.clear), "%d fileiras, longe de rampa, pouso, bumper e bola" % rows.size())


func _check(condition: bool, label: String) -> void:
	if condition:
		print("  ok  ", label)
	else:
		_failures += 1
		printerr("  FALHOU  ", label)
