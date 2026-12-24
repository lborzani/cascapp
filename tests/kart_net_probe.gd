extends SceneTree

## O kart de outro aparelho: a pose no pacote, a rede ruim e a batida.
##
##   godot --headless --fixed-fps 60 --path . --script res://tests/kart_net_probe.gd
##
## O que se cobra: a pose vai e volta inteira; pacote estragado não entra; com 10% de
## perda, 80 ms de oscilação e pacotes fora de ordem, o kart visto anda sempre para a
## frente, sem salto e perto de onde está; e bater nele não arremessa nem prende.

const DT := KartPhysics.DT
const RADIUS := 60.0

var _failures := 0


func _initialize() -> void:
	create_timer(60.0).timeout.connect(func() -> void:
		printerr("FALHOU: passou do prazo")
		quit(1))
	_run()


func _run() -> void:
	await process_frame
	_probe_pack()
	_probe_road(0.0, 0.0, "rede firme", 0.3, 1.0)
	_probe_road(0.1, 0.08, "10% de perda e 80 ms de oscilação", 0.6, 2.0)
	await _probe_bump()
	print("OK — kart pela rede." if _failures == 0 else "%d teste(s) falharam." % _failures)
	quit(1 if _failures > 0 else 0)


func _probe_pack() -> void:
	print("o pacote")
	var kart := Kart.new()
	kart.hold(true)
	root.add_child(kart)
	kart.global_position = Vector3(-123.45, 6.78, 210.9)
	kart.steer = -0.5
	kart.physics.yaw = 9.0  # mais de uma volta: a conta nunca corta o ângulo
	kart.physics.speed = 18.25
	kart.physics.slip = -0.3
	kart.physics.drift_dir = -1
	kart.physics.drift_time = 1.0
	kart.physics.boost_time = 0.4
	kart.physics.slow_time = 1.0
	var racer := KartRace.Racer.new()
	racer.lap = 2
	racer.next = 7
	racer.distance = 1234.5
	var body := KartNet.pack(4, kart, racer)
	var ring := Curve3D.new()
	for at: Vector3 in [Vector3.ZERO, Vector3(0, 0, -300), Vector3(5, 0, -300), Vector3.ZERO]:
		ring.add_point(at)
	var items := KartItems.new(KartRace.new(600.0, 6), ring, 5.0, 1)
	items.held[4] = KartItems.Kind.PAWN
	items.shield[4] = 3.0
	var felt: Dictionary = KartNet.unpack(KartNet.pack(4, kart, racer, items))[0]
	_check(["held", "shield", "spin", "slow", "queen"].map(func(key: String) -> Variant: return felt[key]) == [KartItems.Kind.PAWN, true, false, true, false], "o item da mão e o que o kart sente")
	var fast := KartPhysics.new()
	fast.queen_time = 99.0
	for tick in 600:
		fast.boost_time = 1.0
		fast.step(0.0, true, false, false)
	kart.physics.speed = fast.speed
	_check(absf(KartNet.unpack(KartNet.pack(4, kart, racer))[0]["speed"] - fast.speed) < 0.05, "a rainha com turbo cabe no pacote (%.1f m/s)" % fast.speed)
	_check(body.size() == KartNet.SIZE, "%d bytes por kart, %d com os seis" % [body.size(), body.size() * 6])
	var pose: Dictionary = KartNet.unpack(body + body)[1]
	_check(pose["seat"] == 4 and pose["lap"] == 2 and pose["next"] == 7 and pose["finish"] == -1.0, "cadeira, volta, checkpoint e chegada")
	_check(pose["at"].distance_to(kart.global_position) < 0.001 and absf(pose["distance"] - 1234.5) < 0.01, "posição e distância")
	_check(absf(angle_difference(pose["yaw"], 9.0)) < 0.001 and absf(pose["speed"] - 18.25) < 0.02, "rumo e velocidade")
	_check(absf(pose["slip"] + 0.3) < 0.01 and absf(pose["steer"] + 0.5) < 0.01, "escorregão e volante")
	_check(pose["drift"] == -1 and pose["charge"] == 1 and pose["boost"], "drift, carga e turbo")
	_check(KartNet.unpack(body.slice(1)).is_empty() and KartNet.unpack(PackedByteArray()).is_empty(), "pacote cortado não entra")
	var bad := body.duplicate()
	bad.encode_float(2, NAN)
	_check(KartNet.unpack(bad).is_empty(), "nem posição que não é número")
	kart.free()


## Um kart a 16 m/s numa curva de 60 m de raio, visto por outro aparelho durante 30 s.
func _probe_road(loss: float, jitter: float, label: String, limit: float, worst_limit: float) -> void:
	print(label)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var kart := Kart.new()
	kart.hold(true)
	root.add_child(kart)
	kart.physics.speed = KartPhysics.MAX_SPEED
	var net := KartNet.new(6)
	var racer := KartRace.Racer.new()
	var queue: Array = []
	var before := Vector3.INF
	var back := 0
	var leap := 0.0
	var errors: Array[float] = []
	for tick in 1800:
		var angle := tick * DT * KartPhysics.MAX_SPEED / RADIUS
		kart.global_position = Vector3(cos(angle), 0.0, -sin(angle)) * RADIUS
		kart.physics.yaw = angle
		if tick % KartNet.EVERY == 0 and rng.randf() >= loss:
			queue.append([tick + roundi((0.05 + rng.randf() * jitter) / DT), tick, KartNet.pack(2, kart, racer)])
		for sent: Array in queue.filter(func(entry: Array) -> bool: return entry[0] <= tick):
			queue.erase(sent)
			net.push(KartNet.unpack(sent[2])[0], sent[1], tick * DT)
		var pose := net.sample(2, tick * DT)
		if pose.is_empty() or tick < 180:
			continue
		var at: Vector3 = pose["at"]
		if before.is_finite():
			var step := at - before
			back += int(step.dot(kart.physics.forward()) < 0.0)
			leap = maxf(leap, step.length())
		before = at
		errors.append(at.distance_to(kart.global_position))
	errors.sort()
	_check(back == 0, "nunca anda para trás")
	# O passo normal é 0,27 m por tick.
	_check(leap < limit, "sem salto: o maior passo foi %.2f m" % leap)
	_check(errors[-1] < worst_limit + 1.5, "a %.2f m de onde está (mediana), %.2f no pior" % [errors[errors.size() / 2], errors[-1]])
	kart.free()


func _probe_bump() -> void:
	print("a batida")
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400.0, 1.0, 400.0)
	shape.shape = box
	shape.position.y = -0.5
	ground.add_child(shape)
	root.add_child(ground)
	var other := Kart.new()
	other.remote = true
	root.add_child(other)
	var kart := Kart.new()
	root.add_child(kart)
	var still := {"at": Vector3(0.0, 0.0, -20.0), "yaw": 0.0, "speed": 0.0, "slip": 0.0, "steer": 0.0, "drift": 0, "charge": 0, "boost": false}

	# Os dois nascem na origem, um dentro do outro: um tick nos lugares certos antes de medir.
	other.follow(still, Vector3.UP)
	await physics_frame
	await physics_frame
	kart.place(Vector3(0.2, 0.1, 0.0), Vector3.FORWARD)
	kart.gas = true
	var high := 0.0
	var fast := 0.0
	for tick in 240:
		other.follow(still, Vector3.UP)
		await physics_frame
		high = maxf(high, kart.global_position.y)
		fast = maxf(fast, kart.get_real_velocity().length())
	_check(high < 0.6 and fast < KartPhysics.MAX_SPEED + 2.0, "bater num parado não arremessa (subiu %.2f m, %.1f m/s)" % [high, fast])
	kart.steer = 1.0
	for tick in 240:
		other.follow(still, Vector3.UP)
		await physics_frame
	_check(kart.global_position.distance_to(still["at"]) > 5.0, "e dá para sair dali (%.1f m)" % kart.global_position.distance_to(still["at"]))

	# O outro vem a 16 m/s por trás de quem está parado, e passa por cima do lugar dele.
	kart.place(Vector3(0.0, 0.1, 0.0), Vector3.FORWARD)
	kart.gas = false
	kart.steer = 0.0
	high = 0.0
	var pushed := 0.0
	var before := kart.global_position
	for tick in 180:
		var coming := still.duplicate()
		coming["at"] = Vector3(0.3, 0.0, 20.0 - tick * DT * 16.0)
		coming["speed"] = 16.0
		other.follow(coming, Vector3.UP)
		await physics_frame
		high = maxf(high, kart.global_position.y)
		pushed = maxf(pushed, kart.global_position.distance_to(before) / DT)
		before = kart.global_position
	_check(high < 0.6 and pushed < 40.0, "levar uma batida também não (subiu %.2f m, %.1f m/s)" % [high, pushed])
	_check(kart.global_position.y > -0.2, "e ninguém afunda no chão")
	for node: Node in [kart, other, ground]:
		node.free()


func _check(condition: bool, label: String) -> void:
	if condition:
		print("  ok  ", label)
	else:
		_failures += 1
		printerr("  FALHOU  ", label)
