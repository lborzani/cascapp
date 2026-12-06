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
	var hip := _bone_rest_origin("thigh_" + side) + shift
	var thigh := _bone_rest_origin("shin_" + side).distance_to(_bone_rest_origin("thigh_" + side))
	var shin := _bone_rest_origin("foot_" + side).distance_to(_bone_rest_origin("shin_" + side))
	var to := ankle - hip
	var reach := minf(to.length(), thigh + shin - 0.0001)
	var along := to.normalized()
	var bend := (knee - along * knee.dot(along)).normalized()
	var angle := acos(clampf((thigh * thigh + reach * reach - shin * shin) / (2.0 * thigh * reach), -1.0, 1.0))
	var knee_at := hip + (along * cos(angle) + bend * sin(angle)) * thigh
	var thigh_turn := aim("thigh_" + side, Quaternion.IDENTITY, knee_at - hip)
	return [thigh_turn, aim("shin_" + side, thigh_turn, hip + along * reach - knee_at)]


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
