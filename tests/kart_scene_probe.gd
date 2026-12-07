extends SceneTree

## A cena do kart rodando de verdade (física da Godot, pista de teste), sem tela.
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
	root.add_child(scene)
	await process_frame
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

	print("volante todo para a direita, contra a mureta, 6 s")
	var curve: Curve3D = scene.curve
	var worst := 0.0
	pad.steer = -1.0
	for i in 360:
		await physics_frame
		var p := kart.global_position
		var c := curve.get_closest_point(p)
		worst = maxf(worst, Vector2(p.x - c.x, p.z - c.z).length())
	_check(worst < scene.ROAD_WIDTH * 0.5, "o centro do kart nunca passou da mureta (máximo %.2f m do meio)" % worst)
	_check(kart.global_position.y > -0.5, "e não caiu da pista")

	if _failures == 0:
		print("OK — cena do kart.")
	else:
		printerr("%d teste(s) falharam." % _failures)
	quit(1 if _failures > 0 else 0)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _check(condition: bool, label: String) -> void:
	if condition:
		print("  ok  ", label)
	else:
		_failures += 1
		printerr("  FALHOU  ", label)
