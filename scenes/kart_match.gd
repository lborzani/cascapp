extends Node3D

## A corrida de kart: o jogador e 5 bots, 3 voltas (plano "Cascapp kart com
## os avatares").
##
## A cena só liga as peças: a conta da corrida (`KartRace`: voltas, checkpoints,
## posições, ajuda a quem está atrás), quem dirige cada kart (o controle na tela
## ou um `KartBot`), a câmera atrás do jogador, o `KartHud` e o cartão do fim.
## A largada é uma grade de 3 filas de 2 atrás da linha, com o jogador em último.
##
## A pista vem do Blender (`art/kart/build_tracks.py`): o `.glb` com o asfalto, a
## mureta e o cenário, e o `.json` com a linha central e as cores do céu.

const TRACK_PATH := "res://assets/kart/tracks/%s"
const ROAD_WIDTH := 10.0
## A esta distância da câmera (m, até o meio do bloco) os prédios trocam para a
## versão simples, com um terço dos triângulos.
const SIMPLE_FROM := 65.0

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
## a semente da primeira corrida (0 sorteia).
var racers := RACERS
var autopilot := false
var level := -1
var race_seed := 0
## A pista (`track` de `Game.KART_TRACKS`); vazia é a escolhida na página do jogo.
var track := ""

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
var _result_header: ResultHeader = null
var _held := false
var _result_rows: GridContainer = null
var _leave: LeaveButton = null


func _ready() -> void:
	Orientation.to_landscape(get_tree())
	# Só aqui a tela principal desenha 3D; ao sair, volta como estava.
	get_viewport().msaa_3d = Viewport.MSAA_2X
	Game.begin_match()
	if race_seed == 0:
		race_seed = randi_range(1, 1 << 20)
	if track.is_empty():
		track = Game.KART_TRACKS[Game.kart_track]["track"]
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(TRACK_PATH % track + ".json"))
	_build_world(data)
	_build_track(data)
	for i in racers:
		var each := Kart.new()
		add_child(each)
		karts.append(each)
	player = racers - 1
	kart = karts[player]
	camera = Camera3D.new()
	camera.fov = FOV
	camera.far = 700.0
	add_child(camera)
	_build_ui()
	start_race()


func _exit_tree() -> void:
	get_viewport().msaa_3d = Viewport.MSAA_DISABLED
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
		if i != player:
			karts[i].pilot_shadow(false)
	_count = COUNTDOWN
	_go = 0.0
	_result.visible = false
	_camera_yaw = kart.physics.yaw
	_place_camera(1.0)


func _physics_process(_delta: float) -> void:
	# A pergunta de sair para a corrida: quem respondeu "continuar" volta de onde estava.
	if _leave.asking() != _held:
		_held = _leave.asking()
		for each in karts:
			each.hold(_held)
	if _held:
		return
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
		var frame := _frame(offsets[i])
		if each.global_position.y < frame[0].y - 2.0:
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
	var mine := order.find(player) + 1
	_result_title.text = "Você venceu!" if mine == 1 else "%dº lugar" % mine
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
	# O prêmio é o dos outros jogos: 1º paga como vitória, 2º e 3º como empate e o
	# resto como derrota.
	var mood := ResultHeader.Mood.WIN if mine == 1 else (ResultHeader.Mood.DRAW if mine <= 3 else ResultHeader.Mood.LOSS)
	var time_stat := [KartHud.clock(race.finish_time(player)), "tempo"]
	_result_header.place = mine
	_result_header.celebrate(mood, [time_stat])
	Game.record_result(mood, [["%dº" % mine, "lugar"], time_stat])


func _again() -> void:
	Game.restart_match()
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


func _build_world(data: Dictionary) -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(String(data["sky"]))
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(String(data["ambient"]))
	environment.ambient_light_energy = 0.4
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-55.0), deg_to_rad(35.0), 0.0)
	# No modo do celular a luz com sombra é somada já em sRGB, e 0,85 estourava os claros.
	sun.light_energy = 0.45 if RenderingServer.get_current_rendering_method() == "gl_compatibility" else 0.85
	sun.shadow_enabled = true
	# Só os karts fazem sombra, e uma cascata basta: com quatro e o cenário, a
	# sombra custava o dobro da imagem no celular.
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 30.0
	add_child(sun)


func _build_track(data: Dictionary) -> void:
	var points: Array = data["points"]
	var count := points.size()
	var at := func(i: int) -> Vector3:
		var p: Array = points[posmod(i, count)]
		return Vector3(p[0], p[1], p[2])
	for i in count + 1:
		var handle: Vector3 = (at.call(i + 1) - at.call(i - 1)) / 6.0
		curve.add_point(at.call(i), -handle, handle)
	curve.bake_interval = 0.5

	var model: Node3D = (load(TRACK_PATH % track + ".glb") as PackedScene).instantiate()
	add_child(model)
	# A cor vem nos vértices, em sRGB: linear, o modo do celular a escurece.
	var paint := StandardMaterial3D.new()
	paint.vertex_color_use_as_albedo = true
	paint.vertex_color_is_srgb = true
	paint.roughness = 0.9
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	# A colisão é a malha do asfalto e da mureta; o cenário fica sem física.
	var faces := PackedVector3Array()
	for node: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		node.material_override = paint
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if node.name.begins_with("road") or node.name.begins_with("wall"):
			faces.append_array(node.mesh.get_faces())
		# Onde o tampo do tabuleiro já é o chão, o asfalto só tem colisão.
		if node.name == "road_ghost":
			node.visible = false
		if node.name.begins_with("detail_"):
			var far: MeshInstance3D = model.find_child(node.name.replace("detail_", "simple_"), true, false)
			# A mesma caixa nos dois: a distância é até o meio dela, e a troca é no mesmo quadro.
			far.custom_aabb = node.get_aabb()
			node.visibility_range_end = SIMPLE_FROM
			far.visibility_range_begin = SIMPLE_FROM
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
	get_tree().change_scene_to_file(Nav.GAME_SCENE)


## O cartão do fim: de um lado a posição, o prêmio e os botões; do outro, a tabela
## dos 6. Lado a lado porque a tela deitada não tem altura para os dois.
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
	var halves := HBoxContainer.new()
	halves.add_theme_constant_override("separation", AppTheme.SPACE_L)
	margin.add_child(halves)
	column.custom_minimum_size.x = 250
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	halves.add_child(column)
	_result_title = Label.new()
	_result_title.theme_type_variation = &"Display"
	_result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_result_title)
	_result_rows = GridContainer.new()
	_result_rows.columns = 3
	_result_rows.add_theme_constant_override("h_separation", AppTheme.SPACE_M)
	_result_rows.add_theme_constant_override("v_separation", 0)
	_result_rows.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	halves.add_child(_result_rows)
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
	again.text = "Correr de novo"
	again.theme_type_variation = &"PrimaryButton"
	again.pressed.connect(_again)
	GameLock.guard(again, Game.KART)
	buttons.add_child(again)
