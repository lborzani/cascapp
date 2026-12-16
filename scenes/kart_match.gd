extends Node3D

## A corrida de kart: o jogador e 5 bots, 3 voltas na pista de teste (Fase 3 do
## plano "Cascapp kart com os avatares").
##
## A cena só liga as peças: a conta da corrida (`KartRace`: voltas, checkpoints,
## posições, ajuda a quem está atrás), quem dirige cada kart (o controle na tela
## ou um `KartBot`), a câmera atrás do jogador, o `KartHud` e o cartão do fim.
## A largada é uma grade de 3 filas de 2 atrás da linha, com o jogador em último.
##
## A pista de teste é montada aqui, de uma linha central (`Curve3D`): asfalto,
## zebra e mureta dos dois lados, com uma subida e uma descida. A colisão é a
## mesma malha do asfalto e da mureta. Na Fase 4 as pistas do Blender entram no
## lugar dela, com a linha central no `.json` de cada uma.

const ROAD_WIDTH := 10.0
const WALL_HEIGHT := 0.9
const WALL_THICK := 0.5
## De quanto em quanto (m) a linha central vira uma fatia da malha.
const STEP := 2.0
## A pista de teste: (x, altura, z), em volta fechada, de onde a largada sai para -z.
const TRACK := [
	Vector3(0, 0, 40), Vector3(0, 0, -30), Vector3(10, 0, -58), Vector3(38, 1.5, -66), Vector3(64, 3.5, -52),
	Vector3(72, 3.5, -24), Vector3(58, 1.5, -4), Vector3(44, 0, 8), Vector3(56, 0, 30), Vector3(48, 0, 54),
	Vector3(24, 0, 66), Vector3(4, 0, 60),
]

## A câmera: atrás e acima do kart, e o ponto para onde ela olha, à frente dele.
const CAMERA_BACK := 3.8
const CAMERA_UP := 1.9
const CAMERA_LOOK_AHEAD := 3.0
const CAMERA_LOOK_UP := 0.7
const FOV := 68.0
const FOV_BOOST := 80.0

## Quantos correm. O jogador é o último: larga em último, na fila de trás.
const RACERS := 6
## A cor de cada kart (e da roupa do piloto); a do jogador é a última.
const COLORS := [Color("3a7be8"), Color("f2c230"), Color("3cb371"), Color("9b59d0"), Color("f08a24"), Color("e8443a")]
## A contagem da largada (s) e quanto tempo o "Vai!" fica na tela.
const COUNTDOWN := 3.0
const GO_SHOWN := 0.8

## Para as provas, antes de entrar na árvore: quantos correm, se o kart do
## jogador também é da máquina, o nível (-1 é o escolhido, `Game.bot_level`) e
## a semente da primeira corrida.
var racers := RACERS
var autopilot := false
var level := -1
var race_seed := 1

var curve := Curve3D.new()
var karts: Array[Kart] = []
var bots: Array[KartBot] = []
var race: KartRace = null
## O kart do jogador (o último de `karts`).
var kart: Kart = null
var player := 0
var pad: KartPad = null
var hud: KartHud = null
var camera: Camera3D = null
var _camera_yaw := 0.0
## A contagem que falta (s), e o tempo que o "Vai!" ainda fica na tela.
var _count := 0.0
var _go := 0.0
var _result: Control = null
var _result_title: Label = null
var _result_rows: GridContainer = null
var _leave: LeaveButton = null


func _ready() -> void:
	Orientation.to_landscape(get_tree())
	_build_world()
	_build_track()
	for i in racers:
		var each := Kart.new()
		add_child(each)
		karts.append(each)
	player = racers - 1
	kart = karts[player]
	camera = Camera3D.new()
	camera.fov = FOV
	camera.far = 400.0
	add_child(camera)
	_build_ui()
	start_race()


func _exit_tree() -> void:
	Orientation.reset(get_tree())


## Põe todos na grade e começa a contagem. Cada corrida sorteia outros visuais
## e outras faixas para os bots.
func start_race() -> void:
	var chosen := level if level >= 0 else Game.bot_level
	race = KartRace.new(curve.get_baked_length(), racers)
	bots.clear()
	for i in racers:
		var seed_value := race_seed * 31 + i
		bots.append(KartBot.new(chosen, ROAD_WIDTH * 0.5, seed_value))
		var spot := _grid(i)
		karts[i].place(spot[0], spot[1])
		_drive(karts[i], 0.0, false, false, false)
		var look := Game.seat_look(Game.local_seat) if i == player else Cosmetics.random_look(seed_value)
		karts[i].dress(look, COLORS[i + RACERS - racers])
	_count = COUNTDOWN
	_go = 0.0
	_result.visible = false
	_camera_yaw = kart.physics.yaw
	_place_camera(1.0)


func _physics_process(_delta: float) -> void:
	var dt := KartPhysics.DT
	if _count > 0.0:
		_count -= dt
		hud.show_count(str(ceili(_count)) if _count > 0.0 else "Vai!")
		if _count <= 0.0:
			_go = GO_SHOWN
		return
	if _go > 0.0:
		_go -= dt
		if _go <= 0.0:
			hud.show_count("")
	race.time += dt
	var offsets: Array[float] = []
	var spots: Array[Vector3] = []
	for each in karts:
		offsets.append(curve.get_closest_offset(each.global_position))
		spots.append(each.global_position)
	for i in racers:
		race.update(i, offsets[i])
	for i in racers:
		var each := karts[i]
		# Caiu da pista: volta para a linha central, onde estava.
		if each.global_position.y < -3.0:
			var frame := _frame(offsets[i])
			each.place(frame[0] + Vector3.UP * 0.5, frame[2])
		var human := i == player and not autopilot
		each.physics.top_scale = (1.0 if human else bots[i].top_speed()) * (1.0 + race.assist(i))
		if human and not race.finished(i):
			_drive(each, pad.steer, pad.gas, pad.brake, pad.drift)
			continue
		# Os bots, e o jogador depois da chegada, que segue no piloto automático.
		var others := spots.duplicate()
		others.remove_at(i)
		var bot := bots[i]
		bot.think(spots[i], each.physics, curve, offsets[i], others)
		_drive(each, bot.steer, bot.gas, bot.brake, bot.drift)
	if not _result.visible and race.finished(player):
		_show_result()


func _process(delta: float) -> void:
	_place_camera(delta)
	var time := race.finish_time(player) if race.finished(player) else race.time
	hud.show_race(race.place_of(player), racers, race.lap_of(player), KartRace.LAPS, time, kart.physics.speed)


func _drive(each: Kart, steer: float, gas: bool, brake: bool, drift: bool) -> void:
	each.steer = steer
	each.gas = gas
	each.brake = brake
	each.drift = drift


## O lugar `i` da grade (0 é a pole): filas de 2 atrás da linha, desencontradas.
## Devolve o ponto e para onde olhar.
func _grid(i: int) -> Array:
	var row := i / 2
	var column := i % 2
	var frame := _frame(curve.get_baked_length() - 8.0 - row * 6.0 - column * 3.0)
	var side: Vector3 = frame[1]
	return [frame[0] + side * (-2.4 if column == 0 else 2.4) + Vector3.UP * 0.3, frame[2]]


func _name_of(i: int) -> String:
	return Prefs.player_name() if i == player else "Máquina %d" % (i + 1)


## O fim do jogador: a posição dele e a tabela dos 6. Quem ainda corre entra
## com o tempo estimado (`KartRace.finish_time`), marcado com "~".
func _show_result() -> void:
	var order: Array[int] = []
	for i in racers:
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool: return race.finish_time(a) < race.finish_time(b))
	_result_title.text = "Você chegou em %dº" % (order.find(player) + 1)
	for child in _result_rows.get_children():
		child.queue_free()
	for place in order.size():
		var i := order[place]
		var time := KartHud.clock(race.finish_time(i))
		for text: String in ["%dº" % (place + 1), _name_of(i), time if race.finished(i) else "~" + time]:
			var cell := Label.new()
			cell.text = text
			if i == player:
				cell.add_theme_color_override("font_color", AppTheme.ACCENT)
			_result_rows.add_child(cell)
	_result.visible = true


func _again() -> void:
	race_seed += 1
	start_race()


## A câmera segue o rumo do kart com atraso (as curvas se sentem) e abre o campo
## de visão no turbo.
func _place_camera(delta: float) -> void:
	# Segue o kart interpolado (`Kart.smooth`), não o corpo: o corpo só anda a cada
	# tick de física, e a câmera atrás dele tremia. A suavização é `1 - e^(-k·dt)`,
	# que dá o mesmo atraso a 60, 90 ou 120 quadros por segundo.
	var body := kart.smooth()
	_camera_yaw = lerp_angle(_camera_yaw, body.basis.get_euler().y, 1.0 - exp(-delta * 5.0))
	var back := Vector3(sin(_camera_yaw), 0.0, cos(_camera_yaw))
	var at := body.origin
	var wanted := at + back * CAMERA_BACK + Vector3.UP * CAMERA_UP
	camera.global_position = camera.global_position.lerp(wanted, 1.0 - exp(-delta * 10.0)) if delta < 1.0 else wanted
	camera.look_at(at - back * CAMERA_LOOK_AHEAD + Vector3.UP * CAMERA_LOOK_UP)
	camera.fov = lerpf(camera.fov, FOV_BOOST if kart.physics.boost_time > 0.0 else FOV, 1.0 - exp(-delta * 4.0))


func _build_world() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("9fd3f2")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("c9d6e8")
	environment.ambient_light_energy = 0.4
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-55.0), deg_to_rad(35.0), 0.0)
	sun.light_energy = 0.85
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 40.0
	add_child(sun)
	# A grama embaixo de tudo, longe do asfalto: a linha central sobe e desce um
	# pouco entre os pontos (a curva é cúbica), e a grama não pode cobri-la.
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(400, 400)
	ground.mesh = plane
	ground.position = Vector3(36, -0.6, 0)
	ground.material_override = _flat(Color("6fae4f"))
	add_child(ground)


func _build_track() -> void:
	var count := TRACK.size()
	for i in count:
		var p: Vector3 = TRACK[i]
		var handle: Vector3 = (TRACK[(i + 1) % count] - TRACK[(i - 1 + count) % count]) / 6.0
		curve.add_point(p, -handle, handle)
	curve.add_point(TRACK[0], -(TRACK[1] - TRACK[count - 1]) / 6.0, Vector3.ZERO)
	curve.bake_interval = 0.5

	var road := SurfaceTool.new()
	road.begin(Mesh.PRIMITIVE_TRIANGLES)
	var curb := SurfaceTool.new()
	curb.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wall := SurfaceTool.new()
	wall.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces := PackedVector3Array()
	var length := curve.get_baked_length()
	var slices := ceili(length / STEP)
	var half := ROAD_WIDTH * 0.5
	for i in slices:
		var fa := _frame(length * i / slices)
		var fb := _frame(length * (i + 1) / slices)
		var a: Vector3 = fa[0]
		var sa: Vector3 = fa[1]
		var b: Vector3 = fb[0]
		var sb: Vector3 = fb[1]
		faces.append_array(_quad(road, a - sa * half, b - sb * half, b + sb * half, a + sa * half))
		# Zebra só nas bordas, alternando vermelho e branco.
		var stripe := Color("e94b3c") if i % 2 == 0 else Color("f4f1ea")
		var lift := Vector3.UP * 0.02
		for side: float in [-1.0, 1.0]:
			var inner := half - 0.6
			_quad(curb, a + sa * side * inner + lift, b + sb * side * inner + lift,
					b + sb * side * half + lift, a + sa * side * half + lift, stripe)
			# A mureta: a face de dentro, o topo e a de fora.
			var a0 := a + sa * side * half
			var b0 := b + sb * side * half
			var a1 := a0 + sa * side * WALL_THICK
			var b1 := b0 + sb * side * WALL_THICK
			var h := Vector3.UP * WALL_HEIGHT
			faces.append_array(_quad(wall, a0, b0, b0 + h, a0 + h))
			_quad(wall, a0 + h, b0 + h, b1 + h, a1 + h)
			faces.append_array(_quad(wall, a1, b1, b1 + h, a1 + h))
	for tool: SurfaceTool in [road, curb, wall]:
		tool.generate_normals()
	_add_mesh(road.commit(), _flat(Color("4a4d57")))
	_add_mesh(curb.commit(), _flat(Color.WHITE, true))
	_add_mesh(wall.commit(), _flat(Color("e7e3ef")))
	# A linha de largada.
	var start := _frame(0.0)
	var line := SurfaceTool.new()
	line.begin(Mesh.PRIMITIVE_TRIANGLES)
	var s0: Vector3 = start[0] + Vector3.UP * 0.03
	var s1: Vector3 = start[1] * half
	var f: Vector3 = start[2] * 0.6
	_quad(line, s0 - s1, s0 - s1 + f, s0 + s1 + f, s0 + s1)
	line.generate_normals()
	_add_mesh(line.commit(), _flat(Color.WHITE))

	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var trimesh := ConcavePolygonShape3D.new()
	trimesh.backface_collision = true
	trimesh.set_faces(faces)
	shape.shape = trimesh
	body.add_child(shape)
	add_child(body)


## O ponto da linha central em `offset`, o lado (para a direita de quem corre, no
## chão) e a frente.
func _frame(offset: float) -> Array:
	var length := curve.get_baked_length()
	var at := curve.sample_baked(fposmod(offset, length), true)
	var ahead := curve.sample_baked(fposmod(offset + 0.5, length), true)
	var forward := (ahead - at).normalized()
	var side := forward.cross(Vector3.UP).normalized()
	return [at, side, forward]


## Dois triângulos de `a b c d` (em volta) com a face para cima / para dentro;
## devolve os vértices, para a colisão.
func _quad(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, color := Color.WHITE) -> PackedVector3Array:
	var tris := PackedVector3Array([a, c, b, a, d, c])
	for v in tris:
		tool.set_color(color)
		tool.add_vertex(v)
	return tris


func _add_mesh(mesh: Mesh, material: Material) -> void:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	add_child(node)


func _flat(color: Color, vertex_colors := false) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.9
	material.vertex_color_use_as_albedo = vertex_colors
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = AppTheme.shared()
	layer.add_child(root)
	pad = KartPad.new()
	root.add_child(pad)
	hud = KartHud.new()
	root.add_child(hud)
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



## O gesto de voltar pergunta, como o botão de sair. Com o resultado na tela,
## sai direto: não há corrida a proteger atrás dele.
func go_back() -> void:
	if _result.visible:
		_quit()
		return
	_leave.ask()


func _quit() -> void:
	Game.reset_to_menu()
	get_tree().change_scene_to_file(Nav.MENU_SCENE)


## O cartão do fim: a posição do jogador, a tabela dos 6 e os botões.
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
	panel.custom_minimum_size = Vector2(340, 0)
	_result.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", AppTheme.SPACE_S)
	margin.add_child(column)
	_result_title = Label.new()
	_result_title.theme_type_variation = &"Display"
	_result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_result_title)
	_result_rows = GridContainer.new()
	_result_rows.columns = 3
	_result_rows.add_theme_constant_override("h_separation", AppTheme.SPACE_M)
	_result_rows.add_theme_constant_override("v_separation", 0)
	_result_rows.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(_result_rows)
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
	again.text = "Correr de novo"
	again.theme_type_variation = &"PrimaryButton"
	again.pressed.connect(_again)
	buttons.add_child(again)
