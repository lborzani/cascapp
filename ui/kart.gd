class_name Kart
extends CharacterBody3D

## Um kart na pista: o modelo (o padrão ou o da loja, ver [method dress]), o piloto sentado e a
## conta de [KartPhysics].
##
## Quem dirige (o controle na tela, o teclado ou, depois, o bot) escreve
## [member steer], [member gas], [member brake] e [member drift]; o kart dá um
## passo da conta por tick de física e anda com `move_and_slide`, que cuida do
## chão, da rampa e da mureta. A batida volta para a conta por [method KartPhysics.bump].
##
## O resto é desenho: rodas que giram e esterçam, o volante, o kart inclinado com
## o chão, o pulinho e as faíscas do drift, a chama do turbo. A pose do piloto
## vem pronta do Blender (`assets/kart/kart.json`, três poses: curva para a
## esquerda, reto e curva para a direita) e aqui só é interpolada pelo volante.

## O kart padrão e a pasta dos da loja: `.glb` com o modelo, `.json` com a pose.
const DEFAULT := "res://assets/kart/kart"
const SKINS := "res://assets/kart/skins/"
## Os pneus das peças, soltos, e o nome de cada peça de [constant KartTune.SLOTS] no arquivo.
const TIRES := "res://assets/kart/tires.glb"
const TIRE_NAMES := ["", "grip", "slick"]
## O aerofólio de cada peça: nós do próprio kart, de que só um aparece. O da Padrão é o de
## fábrica, que só o Fórmula tem.
const WING_NAMES := ["wing", "wing_low", "wing_high"]
## Até esta distância da câmera (m) o piloto muda de pose.
const POSE_RANGE := 30.0
## Faíscas do drift por nível de carga: sem carga, nível 1 e nível 2.
const SPARK_COLORS := [Color("e8e2d0"), Color("4fc3ff"), Color("ff9b2f")]

## O que quem dirige manda neste tick. `steer` de -1 (direita) a 1 (esquerda).
var steer := 0.0
var gas := false
var brake := false
var drift := false

## Quem calcula este kart é outro aparelho: ele só vai para onde [method follow] manda.
var remote := false
## A pista tem rampas de salto. Nas outras o kart não sabe voar: a lombada que o tira do chão
## por um tick não muda a conta.
var leaps := false
## O quanto a rampa embaixo dele sobe por metro (`KartHazards.slope`), a cada tick.
var slope := 0.0

var physics := KartPhysics.new()
var pilot: AvatarModel = null

## O modelo na tela e de onde ele veio (caminho sem extensão).
var _model: Node3D = null
var _source := ""
var _data := {}
var _poses := {}
## O desenho fica num nó filho, para inclinar com o chão sem mexer no corpo.
var _visual: Node3D = null
var _wheels := {}
var _wheel_base := {}
## A malha de fábrica de cada roda, e os materiais do kart pelo fim do nome (`tire`,
## `metal`...): o pneu trocado usa os dele.
var _wheel_mesh := {}
var _materials := {}
var _steer_node: Node3D = null
var _steer_rest := Quaternion.IDENTITY
var _paint: StandardMaterial3D = null
var _tag: NameTag = null
var _spin := 0.0
## O volante na tela anda atrás do comando, para a pose não pular.
var _shown_steer := 0.0
var _hop := 0.0
var _grown := 1.0
var _was_drifting := false
var _against_wall := false
## A velocidade para cima com que ele deixaria a rampa agora.
var _rise := 0.0
## A normal do chão de um kart remoto, que não encosta em nada.
var _remote_up := Vector3.UP
## O corpo nos dois últimos ticks de física, para [method smooth].
var _prev := Transform3D.IDENTITY
var _curr := Transform3D.IDENTITY
## A inclinação do desenho (chão e drift), relativa ao corpo.
var _lean := Basis.IDENTITY
var _sparks: Array[CPUParticles3D] = []
var _flame: CPUParticles3D = null


func _init() -> void:
	floor_snap_length = 0.4
	floor_max_angle = deg_to_rad(40.0)
	# Uma cápsula deitada ao longo do kart: o fundo redondo passa liso pelas
	# emendas da malha do chão, onde uma caixa tropeçaria.
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.42
	capsule.height = 1.7
	shape.shape = capsule
	shape.rotation.x = PI / 2.0
	shape.position = Vector3(0.0, 0.42, 0.05)
	add_child(shape)


func _ready() -> void:
	# Fora da hierarquia de transformação: o desenho segue [method smooth], e não
	# o corpo, que só muda a cada tick de física.
	_visual = Node3D.new()
	_visual.top_level = true
	add_child(_visual)
	pilot = AvatarModel.new()
	_visual.add_child(pilot)
	_load_model(DEFAULT)
	_fit(KartTune.picks(""))
	_build_fx()


## Troca o modelo e tudo o que vem com ele: rodas, volante, pintura e pose.
func _load_model(source: String) -> void:
	if source == _source:
		return
	_source = source
	if _model != null:
		_model.free()
	_wheels = {}
	_wheel_base = {}
	_wheel_mesh = {}
	_materials = {}
	_paint = null
	_data = JSON.parse_string(FileAccess.get_file_as_string(source + ".json"))
	for key: String in _data["poses"]:
		var turns := {}
		var raw: Dictionary = _data["poses"][key]["turns"]
		for bone: String in raw:
			var q: Array = raw[bone]
			turns[bone] = Quaternion(q[0], q[1], q[2], q[3])
		var s: Array = _data["poses"][key]["shift"]
		_poses[key] = {"turns": turns, "shift": Vector3(s[0], s[1], s[2])}

	_model = (load(source + ".glb") as PackedScene).instantiate()
	_visual.add_child(_model)
	for node: Node3D in _model.find_children("*", "MeshInstance3D", true, false):
		var key := String(node.name)
		if key.begins_with("wheel_"):
			_wheels[key] = node
			_wheel_base[key] = node.quaternion
			_wheel_mesh[key] = (node as MeshInstance3D).mesh
		elif key == "steer":
			_steer_node = node
			_steer_rest = node.quaternion
		_take_paint(node as MeshInstance3D)
	_pose_pilot()


## Uma cópia da pintura (`kart_paint`) por kart, para [method dress] pintar só este.
func _take_paint(mesh: MeshInstance3D) -> void:
	for surface in mesh.mesh.get_surface_count():
		var source := mesh.mesh.surface_get_material(surface) as StandardMaterial3D
		if source != null:
			_materials[_short(source)] = source
		# O Blender renomeia para `kart_paint.001` quando o nome já existe no arquivo.
		if source == null or not source.resource_name.begins_with("kart_paint"):
			continue
		if _paint == null:
			_paint = source.duplicate()
		mesh.set_surface_override_material(surface, _paint)


## O fim do nome de um material: `formula_tire.001` é `tire`.
static func _short(material: Material) -> String:
	return material.resource_name.get_slice(".", 0).get_slice("_", material.resource_name.get_slice_count("_") - 1)


## Põe as peças: a conta delas, o pneu esticado até a roda deste kart e o aerofólio. O
## motor não aparece. As três Padrão deixam o kart como ele é vendido.
func _fit(picks: Array[int]) -> void:
	physics.tune = KartTune.of(picks)
	for i in WING_NAMES.size():
		var wing := _model.find_child(WING_NAMES[i], true, false) as Node3D
		if wing != null:
			wing.visible = i == picks[2]
	var tires: Node = null if picks[1] == 0 else (load(TIRES) as PackedScene).instantiate()
	for key: String in _wheels:
		var wheel: MeshInstance3D = _wheels[key]
		var stock: Mesh = _wheel_mesh[key]
		var radius := float(_data["wheels"][key])
		wheel.mesh = stock if tires == null else (tires.find_child(TIRE_NAMES[picks[1]], true, false) as MeshInstance3D).mesh
		wheel.scale = Vector3.ONE if tires == null else Vector3(stock.get_aabb().end.x, radius, radius)
		for surface in wheel.mesh.get_surface_count():
			wheel.set_surface_override_material(surface, null if tires == null else _materials.get(_short(wheel.mesh.surface_get_material(surface))))
	if tires != null:
		tires.free()


## Veste o piloto, troca o kart pelo do visual e põe as peças dele. Só o padrão pega a cor
## do assento: os da loja não têm `kart_paint`.
func dress(look: Dictionary, color: Color) -> void:
	var skin := Cosmetics.kart_of(look)
	_load_model(DEFAULT if skin.is_empty() else SKINS + skin)
	_fit(KartTune.picks(str(look.get(Cosmetics.KART_PARTS, ""))))
	pilot.dress(look, color)
	if _paint != null:
		_paint.albedo_color = color


## O nome de quem dirige, em cima do kart. Vazio some.
func tag(text: String) -> void:
	if _tag == null:
		if text.is_empty():
			return
		_tag = NameTag.new()
		_tag.position.y = 1.75
		_visual.add_child(_tag)
	_tag.text = text


## A sombra do piloto custa mais que a do kart; a dos bots fica só a do kart.
func pilot_shadow(on: bool) -> void:
	for mesh: MeshInstance3D in pilot.find_children("*", "MeshInstance3D", true, false):
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Põe o kart parado em `at`, olhando para `facing` (no chão).
func place(at: Vector3, facing: Vector3) -> void:
	physics = KartPhysics.new(physics.tune)
	physics.yaw = atan2(-facing.x, -facing.z)
	_rise = 0.0
	global_position = at
	rotation = Vector3(0.0, physics.yaw, 0.0)
	velocity = Vector3.ZERO
	_prev = global_transform
	_curr = global_transform


## Para o kart onde está (a pergunta de sair), ou o solta.
func hold(on: bool) -> void:
	set_physics_process(not on)
	# Sem tick novo, o desenho ficaria indo e voltando entre os dois últimos.
	_prev = _curr


## Um tick do kart que outro aparelho calcula: a pose (`KartNet.sample`) e a normal do
## chão ali. A conta fica em dia com ela: é dela que saem as faíscas, a chama e as
## rodas, e é de onde este aparelho segue se passar a mandar no kart.
func follow(pose: Dictionary, up: Vector3) -> void:
	physics.yaw = pose["yaw"]
	physics.speed = pose["speed"]
	physics.slip = pose["slip"]
	physics.drift_dir = pose["drift"]
	physics.drift_time = [0.0, KartPhysics.CHARGE_1, KartPhysics.CHARGE_2, KartPhysics.CHARGE_2][pose["charge"]]
	physics.boost_time = 0.1 if pose["boost"] else 0.0
	steer = pose["steer"]
	_remote_up = up
	velocity = physics.velocity()
	global_position = pose["at"]
	rotation = Vector3(0.0, physics.yaw, 0.0)
	_prev = _curr
	_curr = global_transform


## O kart entre o tick de física anterior e o atual, na fração em que o quadro
## está. A física anda a 60 Hz e a tela do celular a 60, 90 ou 120: desenhar o
## corpo direto faz o kart (e a câmera atrás dele) andar aos solavancos.
func smooth() -> Transform3D:
	return _prev.interpolate_with(_curr, Engine.get_physics_interpolation_fraction())


func _physics_process(delta: float) -> void:
	if remote:
		return
	var grounded := is_on_floor()
	if leaps:
		if grounded and slope > 0.0:
			_rise = KartPhysics.leap(slope, physics.speed)
		elif _rise > 0.0:
			# O meio do kart passou do fim da rampa: ele sai voando, mesmo com a traseira ainda nela.
			grounded = false
			velocity.y = _rise
			_rise = 0.0
		physics.airborne = not grounded
	physics.step(steer, gas, brake, drift)
	rotation.y = physics.yaw
	var gravity: float = KartPhysics.FALL if leaps else ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)
	var fall: float = velocity.y - gravity * delta
	velocity = physics.velocity()
	velocity.y = 0.0 if grounded else fall
	move_and_slide()
	# A mureta: a batida mais de frente do tick volta para a conta.
	var worst: KinematicCollision3D = null
	var touching := false
	for i in get_slide_collision_count():
		var hit := get_slide_collision(i)
		if hit.get_normal().y >= 0.5:
			continue
		# Outro kart não é mureta: encostar nele não freia de vez, só não deixa
		# a conta passar da velocidade real (abaixo).
		if hit.get_collider() is Kart:
			touching = true
		elif worst == null or hit.get_normal().dot(physics.forward()) < worst.get_normal().dot(physics.forward()):
			worst = hit
	# A batida conta no primeiro toque. Encostado, a velocidade da conta fica
	# presa à real e um pouco: o kart contra a mureta não junta velocidade
	# parado, mas guarda o bastante para o volante virar e tirá-lo dali.
	if worst != null and not _against_wall:
		physics.bump(worst.get_normal())
	elif worst != null or touching:
		var real := get_real_velocity()
		physics.speed = clampf(physics.speed, -Vector2(real.x, real.z).length() - 2.0, Vector2(real.x, real.z).length() + 2.0)
	_against_wall = worst != null
	_prev = _curr
	_curr = global_transform


func _process(delta: float) -> void:
	var drifting := physics.drift_dir != 0
	if drifting and not _was_drifting:
		_hop = 1.0
	_was_drifting = drifting
	_hop = maxf(0.0, _hop - delta * 5.0)
	# No drift o piloto segura a curva: a pose fica do lado dele.
	var wanted := physics.drift_dir * 0.65 + steer * 0.35 if drifting else steer
	_shown_steer = move_toward(_shown_steer, wanted, delta * 4.0)

	# O kart inclina com o chão e escorrega de lado no drift (o corpo aponta
	# para dentro da curva; a conta já anda com o rumo menos o escorregão).
	var up := _remote_up if remote else (get_floor_normal() if is_on_floor() else Vector3.UP)
	if physics.airborne:
		# No ar o nariz acompanha o arco.
		up = (Vector3.UP - physics.forward() * clampf(velocity.y / maxf(physics.speed, 4.0), -0.4, 0.4)).normalized()
	# Subindo em outro kart, o motor diz "no chão" e devolve uma normal zerada.
	if up.is_zero_approx():
		up = Vector3.UP
	var local_up := (global_basis.inverse() * up).normalized()
	var tilt := Quaternion(Vector3.UP, local_up)
	var target := Basis(tilt * Quaternion(Vector3.UP, physics.slip * 0.6))
	_lean = _lean.slerp(target, 1.0 - exp(-delta * 10.0))
	# Derrubado, dá duas voltas; de rainha, cresce.
	var turned := _lean
	if physics.spin_time > 0.0:
		turned = _lean * Basis(Vector3.UP, TAU * 2.0 * physics.spin_time / KartPhysics.SPIN_TIME)
	_grown = move_toward(_grown, 1.25 if physics.queen_time > 0.0 else 1.0, delta)
	_visual.global_transform = smooth() * Transform3D(turned.scaled(Vector3.ONE * _grown), Vector3(0.0, sin(_hop * PI) * 0.12, 0.0))

	_spin -= physics.speed * delta
	var radius: Dictionary = _data["wheels"]
	var turn := deg_to_rad(float(_data["wheel_steer_deg"])) * _shown_steer
	for key: String in _wheels:
		var wheel: Node3D = _wheels[key]
		var q := Quaternion(Vector3.RIGHT, _spin / float(radius[key])) * (_wheel_base[key] as Quaternion)
		if key.begins_with("wheel_f"):
			q = Quaternion(Vector3.UP, turn) * q
		wheel.quaternion = q
	var column: Array = _data["column"]
	var axis := Vector3(column[0], column[1], column[2]).normalized()
	_steer_node.quaternion = Quaternion(axis, deg_to_rad(-float(_data["steer_deg"])) * _shown_steer) * _steer_rest
	# De longe a pose do piloto não se vê: fica a última.
	var eye := get_viewport().get_camera_3d()
	if eye == null or eye.global_position.distance_squared_to(global_position) < POSE_RANGE * POSE_RANGE:
		_pose_pilot()

	var level := physics.charge_level()
	for spark in _sparks:
		spark.emitting = drifting and physics.speed > KartPhysics.DRIFT_STALL
		spark.color = SPARK_COLORS[level]
	_flame.emitting = physics.boost_time > 0.0 or physics.queen_time > 0.0


func _pose_pilot() -> void:
	var side := "left" if _shown_steer >= 0.0 else "right"
	var f := absf(_shown_steer)
	var from: Dictionary = _poses["straight"]
	var to: Dictionary = _poses[side]
	var turns := {}
	for bone: String in from["turns"]:
		turns[bone] = (from["turns"][bone] as Quaternion).slerp(to["turns"][bone], f)
	pilot.pose(turns, (from["shift"] as Vector3).lerp(to["shift"], f))


## As faíscas atrás das rodas de trás e a chama do turbo no escapamento. Partícula
## de CPU: no `gl_compatibility` do celular é a que funciona sem surpresa.
func _build_fx() -> void:
	for x: float in [-0.48, 0.48]:
		var spark := particles(0.16, 0.035)
		spark.position = Vector3(x, 0.04, 0.6)
		spark.direction = Vector3(0.0, 0.6, 1.0)
		spark.spread = 35.0
		spark.initial_velocity_min = 2.0
		spark.initial_velocity_max = 4.0
		spark.gravity = Vector3(0.0, -9.0, 0.0)
		_visual.add_child(spark)
		_sparks.append(spark)
	_flame = particles(0.22, 0.09)
	_flame.position = Vector3(0.0, 0.42, 0.82)
	_flame.direction = Vector3(0.0, 0.3, 1.0)
	_flame.spread = 12.0
	_flame.initial_velocity_min = 3.0
	_flame.initial_velocity_max = 5.0
	_flame.gravity = Vector3.ZERO
	_flame.color = Color("ffb547")
	_visual.add_child(_flame)


static func particles(life: float, size: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.amount = 24
	p.lifetime = life
	p.local_coords = false
	var mesh := BoxMesh.new()
	mesh.size = Vector3.ONE * size
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	mesh.material = material
	p.mesh = mesh
	return p
