extends Node

## As animações do vôlei em tiras: cada jogada é uma linha de quadros, de perto e de lado,
## do gesto antes do golpe até o corpo voltar.
##
##   godot --path . --fixed-fps 60 res://tests/volley_motion_sheet.tscn
##
## Saem em `user://shots/volei_anim_*.png`, uma folha por grupo. Precisa de janela (pode ser escondida).

const ShotStage := preload("res://tests/shot_stage.gd")
const CELL := Vector2i(200, 225)
const COLUMNS := 10

## As folhas: em cada uma, as jogadas de cima para baixo e de quantos em quantos ticks sai
## uma foto.
const SHEETS := {
	"andar": {"espera": 9, "corrida": 3, "lado": 3, "recuo": 3, "pulo": 7},
	"golpes": {"passe": 3, "levantamento": 3, "para_la": 3, "cortada": 4},
	"extremos": {"bloqueio": 3, "mergulho": 7, "saque": 6},
	"ponto": {"pula": 5, "punho": 5, "gira": 5, "danca": 5, "cabisbaixo": 5, "maos_na_cabeca": 5, "maos_no_joelho": 5},
	"bola": {"achata": 1, "quica": 1},
}

## Os ticks antes da primeira foto: o golpe cai no meio da tira.
const SKIP := {"passe": 26, "levantamento": 38, "para_la": 38, "cortada": 32, "bloqueio": 4, "achata": 49, "quica": 42}


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute("user://shots")
	var stage := ShotStage.make(self, Vector2i(CELL.x * 2, CELL.y * 2))
	var scene: Node3D = load("res://scenes/volley_match.tscn").instantiate()
	scene.scenery = 0
	scene.match_seed = 7
	stage.add_child(scene)
	scene.pad.set_process(false)
	for layer: CanvasLayer in scene.find_children("*", "CanvasLayer", true, false):
		layer.visible = false
	await _frames(20)
	for sheet: String in SHEETS:
		var moves: Dictionary = SHEETS[sheet]
		var page := Image.create_empty(CELL.x * COLUMNS, CELL.y * moves.size(), false, Image.FORMAT_RGBA8)
		for row in moves.size():
			var move: String = moves.keys()[row]
			_reset(scene)
			await _frames(30)
			_stage(scene, move)
			for tick in int(SKIP.get(move, 0)):
				_drive(scene, move, tick)
				await get_tree().physics_frame
			for column in COLUMNS:
				var me: Vector3 = scene.players[0].position
				scene.camera.fov = 30.0
				scene.camera.look_at_from_position(Vector3(me.x + 1.2, 2.4, me.z + 9.5), Vector3(me.x + 0.3, 1.7, me.z))
				await RenderingServer.frame_post_draw
				var shot := stage.get_texture().get_image()
				shot.convert(Image.FORMAT_RGBA8)
				shot.resize(CELL.x, CELL.y, Image.INTERPOLATE_LANCZOS)
				page.blit_rect(shot, Rect2i(Vector2i.ZERO, CELL), Vector2i(CELL.x * column, CELL.y * row))
				for tick in int(moves[move]):
					_drive(scene, move, int(SKIP.get(move, 0)) + column * int(moves[move]) + tick)
					await get_tree().physics_frame
		page.save_png("user://shots/volei_anim_%s.png" % sheet)
	get_tree().quit()


## Só a bola e o jogador: os outros três esperam longe.
func _reset(scene: Node3D) -> void:
	var sim: VolleySim = scene.sim
	sim.goal = 0
	sim.phase = VolleySim.Phase.RALLY
	sim.live = false
	sim.last = -1
	sim.touches = 0
	sim.ball = Vector3(5.0, VolleySim.BALL_R, -2.6)
	sim.ball_vel = Vector3.ZERO
	scene._moods(-1)
	for i in 4:
		var a := sim.athletes[i]
		a.pos = Vector3(-3.2, 0.0, 1.0) if i == 0 else Vector3(a.side() * 6.5, 0.0, -3.6)
		a.vel = Vector3.ZERO
		a.dive = 0.0
		a.down = 0.0
		a.buffer = 0.0
		a.swing_time = 99.0
	scene.pad.stick = Vector2.ZERO


func _stage(scene: Node3D, move: String) -> void:
	var sim: VolleySim = scene.sim
	var me: VolleySim.Athlete = scene.me
	match move:
		"espera":
			sim.throw_ball(Vector3(4.6, 2.2, 0.0), Vector2(-3.0, 1.0), 4.0)
		"passe":
			sim.throw_ball(Vector3(-0.6, 2.6, 1.0), Vector2(-2.9, 1.0), 2.9)
		"levantamento":
			sim.throw_ball(Vector3(-4.6, 1.0, 1.0), Vector2(-2.7, 1.0), 2.9)
			sim.touches = 1
		"para_la":
			sim.throw_ball(Vector3(-4.6, 1.0, 1.0), Vector2(-2.7, 1.0), 2.9)
			sim.touches = 2
		"cortada":
			me.pos = Vector3(-1.9, 0.0, 1.0)
			sim.throw_ball(Vector3(-3.6, 1.5, 1.0), Vector2(-0.6, 1.0), 4.0)
			sim.touches = 2
		"bloqueio":
			me.pos = Vector3(-0.6, 0.0, 1.0)
		"mergulho":
			sim.throw_spike(Vector3(-0.3, 2.8, 1.0), Vector2(-5.6, 1.6), 12.0)
		"saque":
			sim.server = 0
			sim.phase = VolleySim.Phase.SERVE
			me.pos = Vector3(-6.5, 0.0, 1.0)
			sim.goal = 7
			sim._clock = 0.0
		"pula", "punho", "gira", "danca":
			scene.players[0].react(1, ["pula", "punho", "gira", "danca"].find(move))
		"cabisbaixo", "maos_na_cabeca", "maos_no_joelho":
			scene.players[0].react(-1, ["cabisbaixo", "maos_na_cabeca", "maos_no_joelho"].find(move))
		"achata":
			_stage(scene, "cortada")
		"quica":
			sim.throw_ball(Vector3(-2.2, 1.2, 1.0), Vector2(-2.2, 1.0), 1.5)


## O que o jogador faz em cada tick da tira.
func _drive(scene: Node3D, move: String, tick: int) -> void:
	var sim: VolleySim = scene.sim
	match move:
		"corrida":
			scene.pad.stick = Vector2(1.0, 0.0) if tick < 20 else Vector2.ZERO
		"lado":
			scene.pad.stick = Vector2(0.0, -1.0) if tick < 20 else Vector2.ZERO
		"recuo":
			scene.pad.stick = Vector2(-1.0, 0.0) if tick < 20 else Vector2.ZERO
		"passe", "levantamento", "para_la":
			# Aperta quando a bola chega à altura do gesto.
			var height := 1.0 if move == "passe" else 1.9
			if sim.last != 0 and sim.ball_vel.y < 0.0 and sim.ball.y < height and sim.reaches(scene.me):
				scene.pad._hit = true
		"cortada", "achata":
			if tick == 36:
				scene.pad._jump = true
			if tick > 40 and sim.last != 0 and sim.reaches(scene.me) and sim.ball.y < scene.me.pos.y + 2.15:
				scene.pad._hit = true
		"bloqueio":
			if tick == 4:
				scene.pad._jump = true
				sim.throw_spike(Vector3(2.8, 3.3, 1.0), Vector2(-5.5, 1.0), 10.0)
				sim.last = 2
				sim.hard = true
		"pulo":
			if tick == 4:
				scene.pad._jump = true
		"mergulho":
			if tick == 6:
				scene.pad._hit = true
		"saque":
			if tick == 26:
				scene.pad._hit = true


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame
