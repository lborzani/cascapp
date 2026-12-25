extends SceneTree

## A conta do kart (`KartPhysics`), sem cena nem física da Godot.
##
##   godot --headless --path . --script res://tests/kart_physics_probe.gd
##
## O que se cobra: o mesmo estado com as mesmas entradas dá o mesmo resultado bit
## a bit (o online vai precisar), as velocidades batem com as constantes, o
## volante vira para o lado certo, o drift carrega e dispara o turbo, cada peça muda o que
## promete, e com as peças Padrão a conta é a de antes delas.

## O rastro dos 600 ticks e de dois drifts compridos, tirado antes de existirem as peças
## (2026-12-24). Mudou a física de propósito? O valor novo é o que a prova mostra.
const TRACE := "b540203e5c8de89f53ab9ad8e39003457c1ca62b6e4f1e6105f193c29c97a95e"

var _failures := 0


func _initialize() -> void:
	_test_determinism()
	_test_speeds()
	_test_turn()
	_test_drift()
	_test_parts()
	if _failures == 0:
		print("OK — física do kart consistente.")
	else:
		printerr("%d teste(s) falharam." % _failures)
	quit(1 if _failures > 0 else 0)


func _test_determinism() -> void:
	print("600 ticks de entradas gravadas, duas vezes")
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261206
	var inputs := []
	for i in 600:
		inputs.append([rng.randf_range(-1.0, 1.0), rng.randf() < 0.8, rng.randf() < 0.1, rng.randf() < 0.4])
	var runs := []
	for run in 2:
		var kart := KartPhysics.new()
		var trace := []
		for input: Array in inputs:
			kart.step(input[0], input[1], input[2], input[3])
			trace.append(kart.snapshot())
		runs.append(trace)
	_check(runs[0] == runs[1], "os 600 estados são iguais nas duas rodadas")
	_check(var_to_bytes(runs[0][-1]) == var_to_bytes(runs[1][-1]), "e o último, byte a byte")
	var trace: Array = runs[0]
	var kart := KartPhysics.new(KartTune.of([0, 0, 0]))
	for i in 900:
		kart.step(0.6 if (i / 150) % 2 == 0 else -1.0, i % 400 < 380, i % 400 >= 390, i % 150 > 20 and i % 150 < (90 if i < 450 else 149))
		trace.append(kart.snapshot())
	# Sem os três tempos dos itens, o salto e o empurrão, que vieram depois e aqui ficam em zero.
	_check(trace.all(func(state: Array) -> bool: return state.slice(7) == [0.0, 0.0, 0.0, false, Vector3.ZERO]), "sem itens nem obstáculos, nada deles aparece na conta")
	var found := var_to_bytes(trace.map(func(state: Array) -> Array: return state.slice(0, 7))).hex_encode().sha256_text()
	_check(found == TRACE, "com as peças Padrão e sem itens, a conta é a de sempre (%s)" % found.left(8))


func _test_speeds() -> void:
	print("velocidades")
	var kart := _run(KartPhysics.new(), 10.0, 0.0, true, false, false)
	_check(is_equal_approx(kart.speed, KartPhysics.MAX_SPEED), "pedal no fundo chega à máxima (%.2f)" % kart.speed)
	_run(kart, 10.0, 0.0, false, true, false)
	_check(is_equal_approx(kart.speed, -KartPhysics.REVERSE_SPEED), "o freio para e dá ré até a máxima da ré (%.2f)" % kart.speed)
	_run(kart, 10.0, 0.0, false, false, false)
	_check(kart.speed == 0.0, "solto, o kart para (%.2f)" % kart.speed)
	var yaw := kart.yaw
	_run(kart, 1.0, 1.0, false, false, false)
	_check(kart.yaw == yaw, "parado, o volante não gira o kart")


func _test_turn() -> void:
	print("volante")
	var kart := _run(KartPhysics.new(), 3.0, 0.0, true, false, false)
	var yaw := kart.yaw
	_run(kart, 0.5, 1.0, true, false, false)
	_check(kart.yaw > yaw, "steer 1 vira para a esquerda (yaw cresce)")
	_check(kart.forward().x < 0.0, "e a frente vai para -x, a esquerda")
	kart = _run(KartPhysics.new(), 3.0, 0.0, false, true, false)
	yaw = kart.yaw
	_run(kart, 0.5, 1.0, false, true, false)
	_check(kart.yaw < yaw, "de ré, o volante inverte")


func _test_drift() -> void:
	print("drift e turbo")
	var kart := _run(KartPhysics.new(), 5.0, 0.0, true, false, false)
	_run(kart, 0.1, 0.0, true, false, true)
	_check(kart.drift_dir == 0, "drift sem volante virado não começa")
	_run(kart, 1.0, 0.6, true, false, true)
	_check(kart.drift_dir == 1, "volante para a esquerda com o botão começa o drift para a esquerda")
	_check(kart.charge_level() == 1, "1 s de drift carrega o turbo de nível 1")
	_check(kart.slip > 0.0, "a traseira escorrega para fora")
	_run(kart, KartPhysics.DT, 0.6, true, false, false)
	_check(kart.drift_dir == 0 and is_equal_approx(kart.boost_time, KartPhysics.BOOST_TIME[1]),
			"soltar dispara o turbo de nível 1")
	_run(kart, 0.5, 0.0, true, false, false)
	_check(kart.speed > KartPhysics.MAX_SPEED, "o turbo passa da máxima (%.2f)" % kart.speed)
	_run(kart, 5.0, 0.0, true, false, false)
	_check(is_equal_approx(kart.speed, KartPhysics.MAX_SPEED), "depois o excesso cai de volta à máxima")

	_run(kart, 2.0, -1.0, true, false, true)
	_check(kart.drift_dir == -1 and kart.charge_level() == 2, "2 s de drift para a direita carregam o nível 2")
	_run(kart, KartPhysics.DT, 0.0, true, false, false)
	_check(kart.boost_time >= KartPhysics.BOOST_TIME[2] - KartPhysics.DT, "e soltar dispara o turbo de nível 2")

	kart = _run(KartPhysics.new(), 5.0, 0.0, true, false, false)
	_run(kart, 0.3, 1.0, true, false, true)
	_run(kart, KartPhysics.DT, 1.0, true, false, false)
	_check(kart.boost_time == 0.0, "drift curto não dá turbo")

	kart = _run(KartPhysics.new(), 5.0, 0.0, true, false, false)
	_run(kart, 1.0, 1.0, true, false, true)
	kart.bump(-kart.forward())
	_check(kart.drift_dir == 0 and kart.speed < 5.0, "batida de frente na mureta para e desfaz o drift (%.2f)" % kart.speed)


func _test_parts() -> void:
	print("peças")
	for slot in 3:
		for pick in [1, 2]:
			var picks := [0, 0, 0]
			picks[slot] = pick
			var tune := KartTune.of(picks)
			var label: String = KartTune.SLOTS[slot]["parts"][pick]["label"]
			var plain := _measures(KartTune.new())
			var found := _measures(tune)
			var ok := true
			for key: String in plain:
				# Cada medida sobe, desce ou fica com o número da peça. A folga é o que a máxima
				# mexe nas outras: o giro e a força do motor dependem um fio da velocidade.
				ok = ok and signf(snappedf(found[key] - plain[key], 0.02)) == signf(tune.get(key) - 1.0)
			_check(ok, "%s muda só o que promete" % label)
			var part: Dictionary = KartTune.SLOTS[slot]["parts"][pick]
			_check(part.size() == 3, "%s dá num atributo e tira de outro" % label)


## O que cada atributo de `KartTune` muda, medido em separado.
func _measures(tune: KartTune) -> Dictionary:
	var found := {}
	var kart := _run(KartPhysics.new(tune), 10.0, 0.0, true, false, false)
	found["top"] = kart.speed
	var yaw := kart.yaw
	_run(kart, 0.5, 1.0, true, false, false)
	found["turn"] = kart.yaw - yaw
	_run(kart, 1.0, 0.6, true, false, true)
	found["charge"] = kart.drift_time
	_run(kart, KartPhysics.DT, 0.6, true, false, false)
	found["boost"] = kart.boost_time
	kart.speed = 10.0
	kart.bump(-kart.forward())
	found["crash"] = 10.0 - kart.speed
	kart = _run(KartPhysics.new(tune), 0.1, 0.0, true, false, false)
	found["accel"] = kart.speed
	return found


func _run(kart: KartPhysics, seconds: float, steer: float, gas: bool, brake: bool, drift: bool) -> KartPhysics:
	for i in roundi(seconds / KartPhysics.DT):
		kart.step(steer, gas, brake, drift)
	return kart


func _check(condition: bool, label: String) -> void:
	if condition:
		print("  ok  ", label)
	else:
		_failures += 1
		printerr("  FALHOU  ", label)
