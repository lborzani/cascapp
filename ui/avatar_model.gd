class_name AvatarModel
extends Node3D

## O avatar low-poly (`assets/avatar/avatar.glb`, gerado por
## `art/avatar/build_avatar.py`): o esqueleto de 17 ossos, o corpo em quatro peças
## e todas as roupas. Aqui ele é vestido pelo visual (`Cosmetics`) e posto numa
## pose.
##
## A pose é a mesma conta do `apply_pose` do script do Blender: um giro por osso,
## no espaço do esqueleto e contado a partir do repouso; osso sem giro acompanha o
## pai. Assim uma pose diz "o braço aponta para lá", e não o ângulo local de cada
## junta. No esqueleto, +Y é para cima, -Z é a frente do avatar e +X o lado
## direito dele.

const SCENE := preload("res://assets/avatar/avatar.glb")
## Os materiais que o visual pinta (as cores livres de `Cosmetics.COLORS`).
const PAINTED := ["skin", "hair", "top", "bottom"]

var skeleton: Skeleton3D = null
var _meshes := {}
var _paint := {}
## O giro de cada osso (nome -> Quaternion) e o deslocamento do quadril da pose atual.
var _turns := {}
var _shift := Vector3.ZERO
## A rotação de repouso de cada osso no espaço do esqueleto, os ossos de pai para
## filho, e onde o quadril fica em repouso.
var _rest: Array[Quaternion] = []
var _order: Array[int] = []
var _hips := -1
var _hips_origin := Vector3.ZERO


func _ready() -> void:
	var model := SCENE.instantiate()
	add_child(model)
	skeleton = model.find_children("*", "Skeleton3D", true, false)[0]
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		_meshes[String(mesh.name)] = mesh
		# Uma cópia de cada material pintável por avatar: o glb é um só para todos.
		for surface in mesh.mesh.get_surface_count():
			var source := mesh.mesh.surface_get_material(surface) as StandardMaterial3D
			if source == null or not source.resource_name in PAINTED:
				continue
			if not _paint.has(source.resource_name):
				_paint[source.resource_name] = source.duplicate()
			mesh.set_surface_override_material(surface, _paint[source.resource_name])
	skeleton.reset_bone_poses()
	for bone in skeleton.get_bone_count():
		_rest.append(skeleton.get_bone_global_rest(bone).basis.get_rotation_quaternion())
	var queue := Array(skeleton.get_parentless_bones())
	while not queue.is_empty():
		var bone: int = queue.pop_front()
		_order.append(bone)
		queue.append_array(skeleton.get_bone_children(bone))
	_hips = skeleton.find_bone("hips")
	_hips_origin = skeleton.get_bone_rest(_hips).origin
	dress({}, Color(Cosmetics.COLORS[Cosmetics.TOP_COLOR][0]))


## Veste o visual. `top` é a cor da roupa de cima de quem não escolheu (a do assento).
func dress(look: Dictionary, top: Color) -> void:
	var shown := {}
	var hat := Cosmetics.avatar_item(look, Cosmetics.HAT)
	for slot: String in Cosmetics.AVATAR_SLOTS:
		var id := Cosmetics.avatar_item(look, slot)
		# Com chapéu, o cabelo é a versão achatada, que cabe por baixo dele.
		if slot == Cosmetics.HAIR and not hat.is_empty():
			id += "__hat"
		if _meshes.has(id):
			shown[id] = true
	# O corpo coberto some (o que cada roupa esconde vem do Blender, nos extras do glb).
	var hidden := {}
	for id: String in shown:
		var extras: Variant = (_meshes[id] as Node).get_meta("extras", {})
		if extras is Dictionary:
			for part in str((extras as Dictionary).get("hides", "")).split(",", false):
				hidden[part] = true
	for name: String in _meshes:
		(_meshes[name] as Node3D).visible = not hidden.has(name) if name.begins_with("body_") else shown.has(name)
	_tint("skin", Cosmetics.color_of(look, Cosmetics.SKIN))
	_tint("hair", Cosmetics.color_of(look, Cosmetics.HAIR_COLOR))
	_tint("top", Cosmetics.color_of(look, Cosmetics.TOP_COLOR, top))
	_tint("bottom", Cosmetics.color_of(look, Cosmetics.BOTTOM_COLOR))


func _tint(material: String, color: Color) -> void:
	if _paint.has(material):
		(_paint[material] as StandardMaterial3D).albedo_color = color


## Se uma peça (osso do corpo, item) está à mostra; para os testes.
func showing(mesh: String) -> bool:
	return _meshes.has(mesh) and (_meshes[mesh] as Node3D).visible


## Põe o esqueleto na pose. `turns`: {osso: giro no espaço do esqueleto, a partir
## do repouso}; osso fora dele acompanha o pai. `shift` desloca o quadril.
func pose(turns: Dictionary, shift := Vector3.ZERO) -> void:
	_turns = turns
	_shift = shift
	_apply()


func _apply() -> void:
	var world: Array[Quaternion] = []
	world.resize(_rest.size())
	for bone in _order:
		var parent := skeleton.get_bone_parent(bone)
		var parent_w := world[parent] if parent >= 0 else Quaternion.IDENTITY
		var turn: Quaternion = _turns.get(skeleton.get_bone_name(bone), parent_w)
		world[bone] = turn
		var local := turn * _rest[bone]
		if parent >= 0:
			local = (parent_w * _rest[parent]).inverse() * local
		skeleton.set_bone_pose_rotation(bone, local)
	skeleton.set_bone_pose_position(_hips, _hips_origin + _shift)


## Para onde um osso aponta em repouso (da cabeça dele para a do primeiro filho).
func rest_dir(bone: String) -> Vector3:
	var index := skeleton.find_bone(bone)
	var child := skeleton.get_bone_children(index)[0]
	return (skeleton.get_bone_global_rest(child).origin - skeleton.get_bone_global_rest(index).origin).normalized()


## O giro que aponta `bone` para `target` (no espaço do esqueleto), a partir de
## onde o pai o levou (`parent_w`, o giro do pai). Mantém a torção que vem do pai.
func aim(bone: String, parent_w: Quaternion, target: Vector3) -> Quaternion:
	return Quaternion(parent_w * rest_dir(bone), target.normalized()) * parent_w


## Coxa e canela de `side` ("l" ou "r") que levam o tornozelo até `ankle` (no
## espaço do esqueleto), com o quadril deslocado de `shift` e o joelho dobrando
## para o lado de `knee`. Devolve [giro da coxa, giro da canela].
func leg_to(side: String, shift: Vector3, ankle: Vector3, knee := Vector3.FORWARD) -> Array:
	return _two_bones(["thigh_" + side, "shin_" + side, "foot_" + side], Quaternion.IDENTITY, _bone_rest_origin("thigh_" + side) + shift, ankle, knee)


## Braço e antebraço de `side` que levam o pulso até `wrist` (no espaço do esqueleto),
## ou o mais perto dele que o braço alcança. O ombro sai do tronco em `turns` e `shift`, e
## o cotovelo dobra para o lado de `elbow`. Devolve [giro do braço, giro do antebraço].
func arm_to(side: String, turns: Dictionary, shift: Vector3, wrist: Vector3, elbow: Vector3) -> Array:
	return _two_bones(["upper_arm_" + side, "forearm_" + side, "hand_" + side], turns.get("chest", Quaternion.IDENTITY), joint("upper_arm_" + side, turns, shift), wrist, elbow)


## Os dois ossos de `chain` (o terceiro é a ponta) de `root` até `target`, com a junta do
## meio dobrando para `bend_to`.
func _two_bones(chain: Array, parent_w: Quaternion, root: Vector3, target: Vector3, bend_to: Vector3) -> Array:
	var first := _bone_rest_origin(chain[1]).distance_to(_bone_rest_origin(chain[0]))
	var second := _bone_rest_origin(chain[2]).distance_to(_bone_rest_origin(chain[1]))
	var to := target - root
	var reach := clampf(to.length(), absf(first - second) + 0.0001, first + second - 0.0001)
	var along := to.normalized()
	var bend := (bend_to - along * bend_to.dot(along)).normalized()
	var angle := acos(clampf((first * first + reach * reach - second * second) / (2.0 * first * reach), -1.0, 1.0))
	var middle := root + (along * cos(angle) + bend * sin(angle)) * first
	var turn := aim(chain[0], parent_w, middle - root)
	return [turn, aim(chain[1], turn, root + along * reach - middle)]


## Onde a cabeça de `bone` fica, no espaço do esqueleto, numa pose que ainda não foi posta.
func joint(bone: String, turns: Dictionary, shift: Vector3) -> Vector3:
	var index := skeleton.find_bone(bone)
	var at := skeleton.get_bone_global_rest(index).origin
	var parent := skeleton.get_bone_parent(index)
	if parent < 0:
		return at + shift
	var turn := Quaternion.IDENTITY
	var up := parent
	# Osso sem giro acompanha o pai.
	while up >= 0:
		if turns.has(skeleton.get_bone_name(up)):
			turn = turns[skeleton.get_bone_name(up)]
			break
		up = skeleton.get_bone_parent(up)
	return joint(skeleton.get_bone_name(parent), turns, shift) + turn * (at - skeleton.get_bone_global_rest(parent).origin)


func _bone_rest_origin(bone: String) -> Vector3:
	return skeleton.get_bone_global_rest(skeleton.find_bone(bone)).origin


## A luz do avatar fora do jogo (o busto do perfil, a prévia da loja): luz
## ambiente e duas direcionais, uma forte de frente e outra fraca do lado,
## apontadas para `target`. Vai dentro de `parent` (um `SubViewport` com mundo próprio).
static func light_rig(parent: Node, target: Vector3) -> void:
	var environment := Environment.new()
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("c4bdd8")
	environment.ambient_light_energy = 0.7
	var world := WorldEnvironment.new()
	world.environment = environment
	parent.add_child(world)
	for light_at: Array in [[Vector3(-1.4, 2.4, -2.2), 1.4], [Vector3(1.8, 1.6, -1.2), 0.45]]:
		var light := DirectionalLight3D.new()
		light.light_energy = light_at[1]
		light.transform = Transform3D(Basis.looking_at(target - (light_at[0] as Vector3)), light_at[0])
		parent.add_child(light)


## Onde um osso está agora, no mundo (a cabeça dele).
func bone_position(bone: String) -> Vector3:
	return skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(bone)).origin
