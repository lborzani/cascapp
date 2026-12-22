extends Node

## Folha de print do vôlei: um momento por foto, em 16:9 e 20:9, na praia; e cada cenário
## no saque, com a bola no alto e no ponto.
##
##   godot --path . --fixed-fps 60 res://tests/volley_shot.tscn
##
## Saem em `user://shots/volei_*.png`. Precisa de janela (pode ser escondida).

const ShotStage := preload("res://tests/shot_stage.gd")
const SIZES := {"16x9": Vector2i(1280, 720), "20x9": Vector2i(1600, 720)}


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute("user://shots")
	for label: String in SIZES:
		var stage := ShotStage.make(self, SIZES[label])
		var scene: Node3D = load("res://scenes/volley_match.tscn").instantiate()
		scene.scenery = 0
		stage.add_child(scene)
		scene.pad.set_process(false)
		await _frames(30)
		await RenderingServer.frame_post_draw
		ShotStage.save(stage, "user://shots/volei_%s_saque.png" % label)
		for moment: String in ["espera", "corrida", "passe", "levantamento", "armado", "cortada", "mergulho", "fundo", "ponto"]:
			_stage(scene, moment)
			await _frames({"corrida": 22, "cortada": 4, "mergulho": 9, "passe": 6, "levantamento": 6, "armado": 14, "ponto": 34}.get(moment, 30))
			await RenderingServer.frame_post_draw
			ShotStage.save(stage, "user://shots/volei_%s_%s.png" % [label, moment])
		scene.start_match()
		scene.sim.score = [5, 3]
		scene.sim.phase = VolleySim.Phase.OVER
		scene._show_score()
		scene._show_result(0)
		await _frames(40)
		await RenderingServer.frame_post_draw
		ShotStage.save(stage, "user://shots/volei_%s_resultado.png" % label)
		stage.queue_free()
		for pick in scene.SCENES.size():
			stage = ShotStage.make(self, SIZES[label])
			scene = load("res://scenes/volley_match.tscn").instantiate()
			scene.scenery = pick
			stage.add_child(scene)
			scene.pad.set_process(false)
			await _frames(30)
			await RenderingServer.frame_post_draw
			ShotStage.save(stage, "user://shots/volei_%s_%s_saque.png" % [label, scene.SCENES[pick]["model"]])
			for moment: String in ["espera", "ponto"]:
				_stage(scene, moment)
				await _frames(34)
				await RenderingServer.frame_post_draw
				ShotStage.save(stage, "user://shots/volei_%s_%s_%s.png" % [label, scene.SCENES[pick]["model"], moment])
			stage.queue_free()
	get_tree().quit()


func _stage(scene: Node3D, moment: String) -> void:
	var sim: VolleySim = scene.sim
	var me: VolleySim.Athlete = scene.me
	# Só a bola e os jogadores: a cena é montada à mão.
	sim.goal = 0
	sim.phase = VolleySim.Phase.RALLY
	me.pos = Vector3(-3.2, 0.0, 0.0)
	me.vel = Vector3.ZERO
	me.dive = 0.0
	me.down = 0.0
	me.swing_time = 99.0
	scene.pad.stick = Vector2.ZERO
	match moment:
		"espera":
			sim.throw_ball(Vector3(4.6, 2.2, 0.0), Vector2(-4.0, 1.0), 4.0)
		"corrida":
			sim.throw_ball(Vector3(4.6, 2.2, 0.0), Vector2(-2.0, 2.2), 4.0)
			me.pos = Vector3(-5.0, 0.0, -1.5)
			scene.pad.stick = Vector2(1.0, 0.9).normalized()
		"passe":
			sim.throw_ball(Vector3(-2.8, 1.0, 0.1), Vector2(-2.8, 0.1), 1.2)
			scene.pad._hit = true
		"levantamento":
			sim.throw_ball(Vector3(-2.9, 1.7, 0.1), Vector2(-2.9, 0.1), 1.9)
			sim.touches = 1
			scene.pad._hit = true
		"armado", "cortada":
			sim.throw_ball(Vector3(-1.0, 3.3, 0.2), Vector2(-1.0, 0.2), 3.6)
			sim.touches = 2
			me.pos = Vector3(-1.5, 1.1, 0.0)
			me.vel = Vector3(0.0, 3.0, 0.0)
			if moment == "cortada":
				me.pos.y = 1.3
				me.vel.y = 1.0
				scene.pad.stick = Vector2(0.5, 0.8)
				scene.pad._hit = true
		"mergulho":
			sim.throw_spike(Vector3(-0.5, 2.6, 0.0), Vector2(-4.6, 2.3), 13.0)
			scene.pad._hit = true
		"fundo":
			# O canto mais perto dos controles.
			me.pos = Vector3(-7.4, 0.0, 3.6)
			sim.throw_ball(Vector3(4.6, 2.2, 0.0), Vector2(-5.6, 2.6), 4.3)
		"ponto":
			sim.goal = 7
			sim.score = [2, 3]
			sim.throw_spike(Vector3(1.0, 1.0, 1.0), Vector2(5.0, 2.4), 14.0)
			for i: int in [2, 3]:
				sim.athletes[i].pos = Vector3(1.6 + i * 0.6, 0.0, -2.6)
				sim.athletes[i].vel = Vector3.ZERO
				sim.athletes[i].down = 0.4


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame
