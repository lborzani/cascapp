extends SceneTree

## A conta do kart (`KartPhysics`), sem cena nem física da Godot.
##
##   godot --headless --path . --script res://tests/kart_physics_probe.gd
##
## O que se cobra: o mesmo estado com as mesmas entradas dá o mesmo resultado bit
## a bit (o online vai precisar), as velocidades batem com as constantes, o
## volante vira para o lado certo, e o drift carrega e dispara o turbo.

var _failures := 0


func _initialize() -> void:
	_test_determinism()
	_test_speeds()
	_test_turn()
	_test_drift()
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
