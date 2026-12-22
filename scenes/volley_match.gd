extends Node3D

## O vôlei de praia (plano "Cascapp vôlei de praia arcade").
##
## Fase 1: só o treino. O jogador está sozinho na quadra da esquerda, e uma máquina
## do outro lado lança bolas. A partida entra na fase seguinte.
##
## A cena liga as peças: a conta (`VolleySim`, um passo por tick de física), o
## controle na tela, os avatares e a câmera. A câmera é parada, de lado e do alto:
## a rede fica no meio da tela e a quadra inteira aparece. Ela não segue nada, e a
## leitura da bola vem da sombra e do círculo que marca onde ela cai.

const SAND := Color("ecd39b")
const SAND_COURT := Color("f4e0b0")
const SEA := Color("38b6c9")
const SKY := Color("9fe0f2")

const CAMERA_AT := Vector3(0.0, 9.8, 15.0)
const CAMERA_LOOK := Vector3(0.0, 0.4, 0.0)
const FOV := 32.0

## A cor de cada time.
const TEAM_COLORS := [Color("ff5c4a"), Color("3a7be8")]
## A máquina: de onde lança e quanto espera depois que a bola morre (s).
const FEED_AT := Vector3(4.6, 2.2, 0.0)
const FEED_WAIT := 1.3
## A cada tantas bolas, uma vem forte, para treinar o mergulho.
const FEED_HARD := 4

const KIND_TEXT := {
	VolleySim.Kind.PASS: "Passe", VolleySim.Kind.SET: "Levantamento",
	VolleySim.Kind.OVER: "Por cima", VolleySim.Kind.SPIKE: "Cortada!",
}

var sim := VolleySim.new()
var me: VolleySim.Athlete = null
var players: Array[VolleyPlayer] = []
var pad: VolleyPad = null
var camera: Camera3D = null
var feed_rng := RandomNumberGenerator.new()

## Onde estavam os jogadores e a bola no tick anterior, para desenhar entre os dois.
var _was: Array[Vector3] = []
var _ball_was := Vector3.ZERO
var _ball: Node3D = null
var _spin := Basis.IDENTITY
var _shadows: Array[MeshInstance3D] = []
var _ball_shadow: MeshInstance3D = null
var _marker: MeshInstance3D = null
var _word: Label = null
var _word_left := 0.0
var _wait := 1.0
var _fed := 0
var _leave: LeaveButton = null


func _ready() -> void:
	Orientation.to_landscape(get_tree())
	get_viewport().msaa_3d = Viewport.MSAA_2X
	feed_rng.randomize()
	_build_world()
	_build_court()
	me = sim.add(0, Vector2(-3.2, 0.0))
	for athlete in sim.athletes:
		var player := VolleyPlayer.new()
		add_child(player)
		player.dress(Game.seat_look(Game.local_seat) if athlete == me else Cosmetics.random_look(randi()), TEAM_COLORS[athlete.team])
		players.append(player)
		_was.append(athlete.pos)
		_shadows.append(_disc(0.42, Color(0.25, 0.16, 0.05, 0.35)))
	sim.ball = Vector3(4.6, VolleySim.BALL_R, 0.0)
	_ball_was = sim.ball
	_build_ui()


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
	_feed()
	me.stick = pad.stick
	me.hit = pad.take_hit()
	me.jump = pad.take_jump()
	sim.step()
	for event in sim.events:
		if event["type"] == "hit":
			_say("Peixinho!" if event["dive"] else str(KIND_TEXT[event["kind"]]))
		elif event["type"] == "land":
			_wait = FEED_WAIT
			if event["at"].x > 0.0:
				_say("Ponto!")


func _keep() -> void:
	for i in sim.athletes.size():
		_was[i] = sim.athletes[i].pos
	_ball_was = sim.ball


## A máquina de bolas: espera a anterior morrer e lança outra num lugar sorteado.
func _feed() -> void:
	if sim.live:
		return
	_wait -= VolleySim.DT
	if _wait > 0.0:
		return
	_fed += 1
	var target := Vector2(-feed_rng.randf_range(1.6, 5.4), feed_rng.randf_range(-2.4, 2.4))
	if _fed % FEED_HARD == 0:
		sim.throw_spike(FEED_AT + Vector3(-3.0, 0.8, 0.0), target, VolleySim.SPIKE_SLOW)
	else:
		sim.throw_ball(FEED_AT, target, 4.0)
	_ball_was = sim.ball


func _process(delta: float) -> void:
	var f := Engine.get_physics_interpolation_fraction()
	for i in players.size():
		var at := _was[i].lerp(sim.athletes[i].pos, f)
		players[i].follow(sim.athletes[i], at, delta)
		_shadows[i].position = Vector3(at.x, 0.02, at.z)
		_shadows[i].scale = Vector3.ONE * (1.0 - 0.25 * clampf(at.y, 0.0, 1.5))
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


## A quadra simples da Fase 1; a praia de verdade vem do Blender depois.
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
	var ring := TorusMesh.new()
	ring.inner_radius = 0.3
	ring.outer_radius = 0.37
	ring.rings = 32
	ring.ring_segments = 4
	ring.material = _flat(Color("ff3d2e"))
	_marker = MeshInstance3D.new()
	_marker.mesh = ring
	_marker.visible = false
	add_child(_marker)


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


## O gesto de voltar pergunta, como o botão de sair.
func go_back() -> void:
	_leave.ask()


func _quit() -> void:
	Game.reset_to_menu()
	get_tree().change_scene_to_file(Nav.GAME_SCENE)
