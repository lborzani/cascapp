extends Node3D

## O vôlei de praia, 2 contra 2 (plano "Cascapp vôlei de praia arcade"): o jogador e
## um bot, à esquerda, contra dois bots.
##
## A cena só liga as peças: a conta (`VolleySim`, um passo por tick de física, com o
## saque, os pontos e o limite), quem decide (o controle na tela ou um `VolleyBot`),
## os avatares, a câmera, o placar e o cartão do fim. A câmera é parada, de lado e do
## alto: a rede fica no meio da tela e a quadra inteira aparece. Ela não segue nada, e
## a leitura da bola vem da sombra e do círculo que marca onde ela cai.

const SAND := Color("ecd39b")
const SAND_COURT := Color("f4e0b0")
const SEA := Color("38b6c9")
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
## (-1 é o escolhido, `Game.bot_level`), o limite (0 é o escolhido) e a semente da
## primeira partida (0 sorteia).
var autopilot := false
var level := -1
var points := 0
var match_seed := 0

var sim := VolleySim.new()
var me: VolleySim.Athlete = null
var players: Array[VolleyPlayer] = []
var pad: VolleyPad = null
var camera: Camera3D = null
var bots: Array[VolleyBot] = []

## Onde estavam os jogadores e a bola no tick anterior, para desenhar entre os dois.
var _was: Array[Vector3] = []
var _ball_was := Vector3.ZERO
var _ball: Node3D = null
var _spin := Basis.IDENTITY
var _shadows: Array[MeshInstance3D] = []
var _ball_shadow: MeshInstance3D = null
var _marker: MeshInstance3D = null
## O anel no pé de quem joga.
var _mine: MeshInstance3D = null
var _scores: Array[Label] = []
var _word: Label = null
var _word_left := 0.0
var _leave: LeaveButton = null
var _result: Control = null
var _result_title: Label = null
var _result_header: ResultHeader = null


func _ready() -> void:
	Orientation.to_landscape(get_tree())
	get_viewport().msaa_3d = Viewport.MSAA_2X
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
	var chosen := level if level >= 0 else Game.bot_level
	bots.clear()
	for i in 4:
		# O parceiro nunca joga no Fácil: errar por você não é ajuda.
		bots.append(VolleyBot.new(maxi(chosen, 1) if i < 2 else chosen, match_seed * 31 + i))
	sim.start_match(points if points > 0 else Game.volley_points, 0)
	_keep()
	_show_score()
	_result.visible = false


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
		me.stick = pad.stick
		me.hit = hit
		me.jump = jump
	sim.step()
	for event in sim.events:
		match event["type"]:
			"hit":
				if event["dive"]:
					_say("Peixinho!")
				elif KIND_TEXT.has(event["kind"]):
					_say(KIND_TEXT[event["kind"]])
			"point":
				_show_score()
				_say("Ponto!" if event["team"] == 0 else "Ponto deles")
			"over":
				_show_result(event["team"])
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
	if travel.length() > 0.001 and travel.length() < 1.0:
		var axis := Vector3.UP.cross(travel)
		if axis.length() > 0.0001:
			_spin = Basis(axis.normalized(), travel.length() * 1.6) * _spin
			_ball.basis = _spin.orthonormalized()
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


# --- o mundo --------------------------------------------------------------------

func _build_world() -> void:
	camera = Camera3D.new()
	camera.fov = FOV
	add_child(camera)
	camera.look_at_from_position(CAMERA_AT, CAMERA_LOOK)
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = SKY
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("fff3dc")
	environment.ambient_light_energy = 0.55
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-50.0), deg_to_rad(-25.0), 0.0)
	sun.light_energy = 0.75
	add_child(sun)


## A quadra simples; a praia de verdade vem do Blender depois.
func _build_court() -> void:
	_box(Vector3(80.0, 0.1, 40.0), Vector3(0.0, -0.06, 8.0), SAND)
	_box(Vector3(80.0, 0.1, 40.0), Vector3(0.0, -0.08, -28.5), SEA)
	var x := VolleySim.HALF_X
	var z := VolleySim.HALF_Z
	_box(Vector3(x * 2.0, 0.02, z * 2.0), Vector3.ZERO, SAND_COURT)
	for side: float in [-1.0, 1.0]:
		_box(Vector3(x * 2.0 + 0.08, 0.03, 0.08), Vector3(0.0, 0.005, z * side), Color.WHITE)
		_box(Vector3(0.08, 0.03, z * 2.0), Vector3(x * side, 0.005, 0.0), Color.WHITE)
		_box(Vector3(0.12, VolleySim.NET_H + 0.25, 0.12), Vector3(0.0, (VolleySim.NET_H + 0.25) / 2.0, (z + 0.35) * side), Color("8a5a33"))
	_box(Vector3(0.05, 0.12, z * 2.0 + 0.6), Vector3(0.0, VolleySim.NET_H - 0.06, 0.0), Color("ffd23f"))
	var net := _box(Vector3(0.02, 0.75, z * 2.0 + 0.6), Vector3(0.0, VolleySim.NET_H - 0.48, 0.0), Color(1.0, 1.0, 1.0, 0.35))
	(net.mesh.surface_get_material(0) as StandardMaterial3D).transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	_ball = Node3D.new()
	add_child(_ball)
	for slice: Array in [[Color("ffffff"), 0.0], [Color("ffd23f"), PI / 2.0]]:
		# Duas meias bolas de cores diferentes: o giro se vê.
		var half := SphereMesh.new()
		half.radius = VolleySim.BALL_R
		half.height = VolleySim.BALL_R * 2.0
		half.radial_segments = 16
		half.rings = 8
		half.material = _paint(slice[0])
		var node := MeshInstance3D.new()
		node.mesh = half
		node.scale = Vector3.ONE if slice[1] == 0.0 else Vector3(1.015, 1.015, 0.55)
		_ball.add_child(node)
	_ball_shadow = _disc(0.26, Color(0.2, 0.12, 0.04, 0.55))
	_marker = _ring(0.3, 0.37, Color("ff3d2e"))
	_marker.visible = false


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


func _box(size: Vector3, at: Vector3, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = _paint(color)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = at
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


static func _paint(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.95
	return material


static func _flat(color: Color) -> StandardMaterial3D:
	var material := _paint(color)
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


# O prêmio e o histórico (`Game.begin_match`, `Game.record_result`) entram na Fase 4,
# quando o servidor conhecer o vôlei.
func _show_result(winner: int) -> void:
	_result_title.text = "Vocês venceram!" if winner == 0 else "Eles venceram"
	_result.visible = true
	_result_header.celebrate(ResultHeader.Mood.WIN if winner == 0 else ResultHeader.Mood.LOSS, [["%d x %d" % [sim.score[0], sim.score[1]], "placar"]])


func _again() -> void:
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
