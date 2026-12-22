extends Node3D

## O vôlei de praia, 2 contra 2 (plano "Cascapp vôlei de praia arcade"): o jogador e
## um bot, à esquerda, contra dois bots.
##
## A cena só liga as peças: a conta (`VolleySim`, um passo por tick de física, com o
## saque, os pontos e o limite), quem decide (o controle na tela ou um `VolleyBot`),
## os avatares, a câmera, o placar e o cartão do fim. A câmera é parada, de lado e do
## alto: a rede fica no meio da tela e a quadra inteira aparece. Ela não segue nada, e
## a leitura da bola vem da sombra e do círculo que marca onde ela cai.
##
## Cada partida sorteia um cenário ([constant SCENES]), nunca o da anterior. Ele muda só
## o que se vê e o som da queda: a quadra e a conta são as mesmas.

## Os cenários (`art/volley/build_volley.py`): o modelo, a luz ambiente e a do sol, a cor
## do que levanta do chão, a da sombra da bola e se o chão é duro.
const SCENES := [
	{"model": "beach", "ambient": Color("fff3dc"), "fill": 0.55, "sun": Color.WHITE, "power": 0.75, "dust": Color("cf9f55"), "shadow": Color(0.2, 0.12, 0.04, 0.55), "hard": false},
	{"model": "luau", "ambient": Color("cfd0ff"), "fill": 0.6, "sun": Color("dfe4ff"), "power": 0.6, "dust": Color("e0cfe6"), "shadow": Color(0.08, 0.05, 0.2, 0.6), "hard": false},
	{"model": "plaza", "ambient": Color("fff3dc"), "fill": 0.55, "sun": Color.WHITE, "power": 0.75, "dust": Color("f1e6cf"), "shadow": Color(0.05, 0.12, 0.14, 0.55), "hard": true},
	{"model": "snow", "ambient": Color("eaf3ff"), "fill": 0.55, "sun": Color("fff6e6"), "power": 0.7, "dust": Color("8fb4d4"), "shadow": Color(0.08, 0.16, 0.32, 0.5), "hard": false},
	{"model": "table", "ambient": Color("ffeed6"), "fill": 0.55, "sun": Color("fff1da"), "power": 0.75, "dust": Color("8fd0a4"), "shadow": Color(0.02, 0.12, 0.05, 0.6), "hard": true},
]
const SKY := Color("9fe0f2")

const CAMERA_AT := Vector3(0.0, 9.8, 15.0)
const CAMERA_LOOK := Vector3(0.0, 0.4, 0.0)
const FOV := 32.0

## A cor de cada time.
const TEAM_COLORS := [Color("ff5c4a"), Color("3a7be8")]
## A distância do placar de cada time até o meio da tela.
const SCORE_X := 190.0
## O que se escreve no alto a cada jogada que vale a pena ver.
const KIND_TEXT := {VolleySim.Kind.SPIKE: "Cortada!", VolleySim.Kind.BLOCK: "Bloqueio!"}

## Para as provas, antes de entrar na árvore: se o jogador também é da máquina, o nível
## (-1 é o escolhido, `Game.bot_level`), o limite (0 é o escolhido), a semente da
## primeira partida (0 sorteia) e o cenário (-1 sorteia).
var autopilot := false
var level := -1
var points := 0
var match_seed := 0
var scenery := -1

## O cenário da última partida, que o sorteio pula. Vale entre uma entrada e outra na cena.
static var last_scenery := -1

var sim := VolleySim.new()
var me: VolleySim.Athlete = null
var players: Array[VolleyPlayer] = []
var pad: VolleyPad = null
var camera: Camera3D = null
var bots: Array[VolleyBot] = []

## Onde estavam os jogadores e a bola no tick anterior, para desenhar entre os dois.
var _was: Array[Vector3] = []
var _diving := [false, false, false, false]
var _ball_was := Vector3.ZERO
var _ball: Node3D = null
var _spin := Basis.IDENTITY
var _shadows: Array[MeshInstance3D] = []
var _ball_shadow: MeshInstance3D = null
var _marker: MeshInstance3D = null
var _fx: VolleyFx = null
## O cenário da vez, a cor das malhas dele, e a luz, que muda com ele.
var _place: Node3D = null
var _paint: StandardMaterial3D = null
var _light: Environment = null
var _sun: DirectionalLight3D = null
var _hard_floor := false
## A espuma (só onde há mar), que vai e volta, e quem assiste, que pula no ponto.
var _foam: Node3D = null
var _crowd: Node3D = null
var _cheer := 0.0
var _time := 0.0
## O anel no pé de quem joga.
var _mine: MeshInstance3D = null
var _scores: Array[Label] = []
var _word: Label = null
## O placar grande no meio, a cada ponto.
var _count: Label = null
var _count_pop: Tween = null
var _word_left := 0.0
var _leave: LeaveButton = null
var _result: Control = null
var _result_title: Label = null
var _result_header: ResultHeader = null


func _ready() -> void:
	Orientation.to_landscape(get_tree())
	get_viewport().msaa_3d = Viewport.MSAA_2X
	Game.begin_match()
	_build_world()
	_build_court()
	if match_seed == 0:
		match_seed = randi_range(1, 1 << 20)
	for i in 4:
		var athlete := sim.add(i / 2, Vector2.ZERO)
		var player := VolleyPlayer.new()
		add_child(player)
		player.dress(Game.seat_look(Game.local_seat) if i == 0 else Cosmetics.random_look(match_seed * 31 + i), TEAM_COLORS[athlete.team])
		players.append(player)
		_was.append(Vector3.ZERO)
		_shadows.append(_disc(0.42, Color(0.25, 0.16, 0.05, 0.35)))
	me = sim.athletes[0]
	_mine = _ring(0.46, 0.54, AppTheme.ACCENT)
	_build_ui()
	start_match()


## Do zero a zero, com o time do jogador sacando.
func start_match() -> void:
	_change_scenery()
	var chosen := level if level >= 0 else Game.bot_level
	bots.clear()
	for i in 4:
		# O parceiro nunca joga no Fácil: errar por você não é ajuda.
		bots.append(VolleyBot.new(maxi(chosen, 1) if i < 2 else chosen, match_seed * 31 + i))
	sim.start_match(points if points > 0 else Game.volley_points, 0)
	_keep()
	_show_score()
	_result.visible = false
	_moods(-1)


func _exit_tree() -> void:
	get_viewport().msaa_3d = Viewport.MSAA_DISABLED
	Orientation.reset(get_tree())


func _physics_process(_delta: float) -> void:
	if _leave.asking():
		pad.take_hit()
		pad.take_jump()
		# Parado, o desenho não pode ficar indo e voltando entre os dois ticks.
		_keep()
		return
	_keep()
	for i in sim.athletes.size():
		if i > 0 or autopilot:
			bots[i].think(sim, i)
	# Sempre lidos: um aperto que ninguém gastou não pode valer depois.
	var hit := pad.take_hit()
	var jump := pad.take_jump()
	if not autopilot:
		# O segundo toque seguido não sai: diz por quê, em vez de parecer que falhou.
		if hit and sim.live and sim.last == 0 and sim.touches in [1, 2] and sim.since_touch >= VolleySim.RETOUCH and sim.reaches(me):
			_say("Agora é a dupla!")
		me.stick = pad.stick
		me.hit = hit
		me.jump = jump
	sim.step()
	for event in sim.events:
		match event["type"]:
			"hit":
				_show_hit(event)
				if event["dive"]:
					_say("Peixinho!")
				elif KIND_TEXT.has(event["kind"]):
					_say(KIND_TEXT[event["kind"]])
			"land":
				var hard := sim.hard
				_fx.sand(Vector3(event["at"].x, 0.0, event["at"].y), 1.0 if hard else 0.4)
				Sound.play(Sound.Cue.BUMP if _hard_floor else Sound.Cue.SAND)
			"point":
				_show_score()
				_show_point(event["team"])
				_say("Ponto!" if event["team"] == 0 else "Ponto deles")
			"over":
				_show_result(event["team"])
	_show_feet()
	if sim.phase == VolleySim.Phase.SERVE:
		_moods(-1)
	if sim.phase == VolleySim.Phase.SERVE and sim.server == 0 and not autopilot:
		_say("BATER para sacar")


func _keep() -> void:
	for i in sim.athletes.size():
		_was[i] = sim.athletes[i].pos
	_ball_was = sim.ball


func _process(delta: float) -> void:
	var f := Engine.get_physics_interpolation_fraction()
	for i in players.size():
		var at := _was[i].lerp(sim.athletes[i].pos, f)
		players[i].follow(sim.athletes[i], at, delta)
		_shadows[i].position = Vector3(at.x, 0.02, at.z)
		_shadows[i].scale = Vector3.ONE * (1.0 - 0.25 * clampf(at.y, 0.0, 1.5))
	_mine.position = Vector3(players[0].position.x, 0.03, players[0].position.z)
	var ball := _ball_was.lerp(sim.ball, f)
	var travel := ball - _ball.position
	_ball.position = ball
	_fx.follow(ball, sim.ball_vel.length() if sim.live else 0.0, delta)
	_time += delta
	if _foam != null:
		_foam.position.z = 0.22 * sin(_time * 0.9)
	_cheer = maxf(0.0, _cheer - delta)
	_crowd.position.y = 0.22 * absf(sin(_time * 9.0)) * minf(1.0, _cheer * 2.0)
	if travel.length() > 0.001 and travel.length() < 1.0:
		var axis := Vector3.UP.cross(travel)
		if axis.length() > 0.0001:
			_spin = Basis(axis.normalized(), travel.length() * 1.6) * _spin
			_ball.basis = _spin.orthonormalized().scaled(Vector3.ONE * VolleySim.BALL_R)
	# A sombra encolhe com a altura; o círculo aperta quando a bola chega.
	_ball_shadow.position = Vector3(ball.x, 0.03, ball.z)
	_ball_shadow.scale = Vector3.ONE * (1.0 - 0.45 * clampf(ball.y / 5.0, 0.0, 1.0))
	_marker.visible = sim.live
	if sim.live:
		var spot := sim.landing()
		_marker.position = Vector3(spot.x, 0.035, spot.y)
		_marker.scale = Vector3.ONE * lerpf(0.75, 1.7, clampf(sim.time_to_land() / 1.2, 0.0, 1.0))
	if _word_left > 0.0:
		_word_left -= delta
		_word.modulate.a = clampf(_word_left / 0.25, 0.0, 1.0)


func _say(text: String) -> void:
	_word.text = text
	_word_left = 0.9


func _show_score() -> void:
	for team in 2:
		_scores[team].text = str(sim.score[team])


## O golpe: o som, e o estalo quando ele é forte.
func _show_hit(event: Dictionary) -> void:
	if event["kind"] in [VolleySim.Kind.SPIKE, VolleySim.Kind.BLOCK]:
		_fx.smash(sim.ball)
		Sound.play(Sound.Cue.SMASH)
	else:
		Sound.play(Sound.Cue.BUMP)


## O ponto: apito, o placar grande e cada time com a cara do que aconteceu.
func _show_point(team: int) -> void:
	Sound.play(Sound.Cue.WHISTLE)
	_moods(team)
	_cheer = 1.6
	_count.text = "%d x %d" % [sim.score[0], sim.score[1]]
	_count.add_theme_color_override("font_color", TEAM_COLORS[team].lightened(0.15))
	_count.pivot_offset = _count.size / 2.0
	_count.scale = Vector2.ONE * 0.3
	_count.modulate.a = 1.0
	if _count_pop != null:
		_count_pop.kill()
	_count_pop = create_tween()
	_count_pop.tween_property(_count, "scale", Vector2.ONE, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_count_pop.tween_interval(0.6)
	_count_pop.tween_property(_count, "modulate:a", 0.0, 0.2)


## Quem ganhou o ponto comemora e quem perdeu lamenta; -1 é ninguém.
func _moods(winner: int) -> void:
	for i in players.size():
		players[i].mood = 0 if winner < 0 else (1 if sim.athletes[i].team == winner else -1)


## A areia do mergulho e de quem cai do pulo.
func _show_feet() -> void:
	for i in players.size():
		var a := sim.athletes[i]
		if a.dive > 0.0 and not _diving[i]:
			_fx.sand(a.pos, 0.6)
		elif _was[i].y > 0.05 and a.pos.y <= 0.0:
			_fx.sand(a.pos, 0.1)
		_diving[i] = a.dive > 0.0


# --- o mundo --------------------------------------------------------------------

func _build_world() -> void:
	camera = Camera3D.new()
	camera.fov = FOV
	add_child(camera)
	camera.look_at_from_position(CAMERA_AT, CAMERA_LOOK)
	_light = Environment.new()
	_light.background_mode = Environment.BG_COLOR
	_light.background_color = SKY
	_light.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	var world := WorldEnvironment.new()
	world.environment = _light
	add_child(world)
	_sun = DirectionalLight3D.new()
	_sun.rotation = Vector3(deg_to_rad(-50.0), deg_to_rad(-25.0), 0.0)
	add_child(_sun)


## A bola e o que se desenha em volta dela. O cenário entra com a partida.
func _build_court() -> void:
	# A cor vem nos vértices, em sRGB: linear, o modo do celular a escurece.
	_paint = StandardMaterial3D.new()
	_paint.vertex_color_use_as_albedo = true
	_paint.vertex_color_is_srgb = true
	_paint.roughness = 0.95
	_paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ball = _model("ball")
	_ball.scale = Vector3.ONE * VolleySim.BALL_R
	_fx = VolleyFx.new()
	_fx.camera = camera
	add_child(_fx)
	_ball_shadow = _disc(0.26, Color(0.2, 0.12, 0.04, 0.55))
	_marker = _ring(0.3, 0.37, Color("ff3d2e"))
	_marker.visible = false


func _model(file: String) -> Node3D:
	var model: Node3D = (load("res://assets/volley/%s.glb" % file) as PackedScene).instantiate()
	add_child(model)
	for node: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		node.material_override = _paint
	return model


## Sorteia o cenário da partida, menos o da anterior, e troca o que está na tela.
func _change_scenery() -> void:
	var pick := scenery
	if pick < 0:
		pick = (last_scenery + randi_range(1, SCENES.size() - 1)) % SCENES.size() if last_scenery >= 0 else randi() % SCENES.size()
	last_scenery = pick
	var look: Dictionary = SCENES[pick]
	if _place != null:
		_place.queue_free()
	_place = _model(look["model"])
	_foam = _place.get_node_or_null("foam")
	_crowd = _place.get_node("crowd")
	_light.ambient_light_color = look["ambient"]
	_light.ambient_light_energy = look["fill"]
	_sun.light_color = look["sun"]
	_sun.light_energy = look["power"]
	_hard_floor = look["hard"]
	_fx.dust(look["dust"])
	((_ball_shadow.mesh as CylinderMesh).material as StandardMaterial3D).albedo_color = look["shadow"]


## Um anel deitado na areia.
func _ring(inner: float, outer: float, color: Color) -> MeshInstance3D:
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner
	mesh.outer_radius = outer
	mesh.rings = 32
	mesh.ring_segments = 4
	mesh.material = _flat(color)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	add_child(node)
	return node


## Um disco deitado na areia (as sombras).
func _disc(radius: float, color: Color) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = 0.004
	mesh.radial_segments = 20
	mesh.rings = 0
	mesh.material = _flat(color)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	add_child(node)
	return node


static func _flat(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if color.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material


# --- a tela ---------------------------------------------------------------------

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = AppTheme.shared()
	layer.add_child(root)
	pad = VolleyPad.new()
	root.add_child(pad)
	_word = Label.new()
	_word.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_word.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_word.offset_top = 14.0
	_word.add_theme_font_override("font", AppTheme.display())
	_word.add_theme_font_size_override("font_size", 34)
	_word.add_theme_color_override("font_color", Color.WHITE)
	_word.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	_word.add_theme_constant_override("outline_size", 8)
	_word.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_word)
	_count = _word.duplicate()
	_count.set_anchors_preset(Control.PRESET_CENTER)
	_count.grow_vertical = Control.GROW_DIRECTION_BOTH
	_count.add_theme_font_size_override("font_size", 92)
	_count.add_theme_constant_override("outline_size", 20)
	_count.add_theme_color_override("font_outline_color", Color.WHITE)
	_count.modulate.a = 0.0
	root.add_child(_count)
	for team in 2:
		_scores.append(_score_badge(root, team))
	_leave = LeaveButton.new()
	_leave.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_leave.offset_left = -60.0
	_leave.offset_right = -16.0
	_leave.offset_top = 12.0
	_leave.offset_bottom = 56.0
	_leave.confirmed.connect(_quit)
	root.add_child(_leave)
	var report := ReportButton.new()
	report.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	report.offset_left = -112.0
	report.offset_right = -68.0
	report.offset_top = 12.0
	report.offset_bottom = 56.0
	root.add_child(report)
	_build_result(root)


## O placar de um time: o número na cor dele, do lado da tela em que ele joga.
func _score_badge(root: Control, team: int) -> Label:
	var badge := Label.new()
	badge.set_anchors_preset(Control.PRESET_CENTER_TOP)
	var middle := -SCORE_X if team == 0 else SCORE_X
	badge.offset_left = middle - 32.0
	badge.offset_right = middle + 32.0
	badge.offset_top = 10.0
	badge.offset_bottom = 58.0
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge.add_theme_font_override("font", AppTheme.display())
	badge.add_theme_font_size_override("font_size", 32)
	badge.add_theme_color_override("font_color", Color.WHITE)
	var box := StyleBoxFlat.new()
	box.bg_color = TEAM_COLORS[team].darkened(0.15)
	box.border_color = Color.WHITE
	box.set_border_width_all(3)
	box.set_corner_radius_all(14)
	badge.add_theme_stylebox_override("normal", box)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(badge)
	return badge


## O cartão do fim: quem venceu, o placar e os botões.
func _build_result(root: Control) -> void:
	_result = Control.new()
	_result.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result.visible = false
	root.add_child(_result)
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(AppTheme.BACKGROUND, 0.6)
	_result.add_child(dim)
	var panel := PaperCard.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_result.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", AppTheme.SPACE_S)
	column.custom_minimum_size.x = 280
	margin.add_child(column)
	_result_title = Label.new()
	_result_title.theme_type_variation = &"Display"
	_result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_result_title)
	_result_header = ResultHeader.attach(_result_title, _result_title, _result)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", AppTheme.SPACE_S)
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(buttons)
	var out := Button.new()
	out.text = "Sair"
	out.theme_type_variation = &"GhostButton"
	out.pressed.connect(_quit)
	buttons.add_child(out)
	var again := Button.new()
	again.text = "Jogar de novo"
	again.theme_type_variation = &"PrimaryButton"
	again.pressed.connect(_again)
	GameLock.guard(again, Game.VOLLEY)
	buttons.add_child(again)


func _show_result(winner: int) -> void:
	_result_title.text = "Vocês venceram!" if winner == 0 else "Eles venceram"
	_result.visible = true
	if winner == 0:
		Sound.play(Sound.Cue.WIN)
	var mood := ResultHeader.Mood.WIN if winner == 0 else ResultHeader.Mood.LOSS
	var stats := [["%d x %d" % [sim.score[0], sim.score[1]], "placar"]]
	_result_header.celebrate(mood, stats)
	Game.record_result(mood, stats)


func _again() -> void:
	Game.restart_match()
	match_seed += 1
	start_match()


## O gesto de voltar pergunta, como o botão de sair. Com o resultado na tela, sai direto.
func go_back() -> void:
	if _result.visible:
		_quit()
		return
	_leave.ask()


func _quit() -> void:
	Game.reset_to_menu()
	get_tree().change_scene_to_file(Nav.GAME_SCENE)
