extends SceneTree

## O avatar.glb importado (gerado por `art/avatar/build_avatar.py`).
##
##   godot --headless --path . --import
##   godot --headless --path . --script res://tests/avatar_import_probe.gd
##
## Cobra o que a Godot precisa para vestir e posar o avatar: um Skeleton3D com os
## 17 ossos de nome fixo, toda malha com pele (corpo, itens e os cabelos achatados
## `__hat`), os quatro materiais que o visual pinta e o que cada roupa esconde do
## corpo (`hides`, que vem do Blender nos extras do glTF).

const BONES := [
	"hips", "spine", "chest", "neck", "head",
	"upper_arm_r", "forearm_r", "hand_r", "thigh_r", "shin_r", "foot_r",
	"upper_arm_l", "forearm_l", "hand_l", "thigh_l", "shin_l", "foot_l",
]
const PAINTED := ["skin", "hair", "top", "bottom"]


func _init() -> void:
	var failures: Array[String] = []
	var scene := load("res://assets/avatar/avatar.glb") as PackedScene
	if scene == null:
		print("FALHOU: o glb não carregou")
		quit(1)
		return
	var root := scene.instantiate()
	var skeletons := root.find_children("*", "Skeleton3D", true, false)
	if skeletons.size() != 1:
		failures.append("esqueletos: %d" % skeletons.size())
	var skeleton := skeletons[0] as Skeleton3D
	var bones: Array[String] = []
	for i in skeleton.get_bone_count():
		bones.append(skeleton.get_bone_name(i))
	for bone: String in BONES:
		if not bone in bones:
			failures.append("falta o osso " + bone)
	if bones.size() != BONES.size():
		failures.append("ossos: %d" % bones.size())
	var names: Array[String] = []
	var materials := {}
	var unskinned: Array[String] = []
	for mesh: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		names.append(String(mesh.name))
		if mesh.skin == null:
			unskinned.append(String(mesh.name))
		for s in mesh.mesh.get_surface_count():
			var material := mesh.mesh.surface_get_material(s)
			if material:
				materials[material.resource_name] = true
	var hides := {}
	for mesh: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var extras: Variant = mesh.get_meta("extras", null)
		if extras is Dictionary and (extras as Dictionary).has("hides"):
			hides[String(mesh.name)] = extras["hides"]
	if str(hides.get("top_tee", "")) != "body_torso" or str(hides.get("bottom_jeans", "")) != "body_legs":
		failures.append("hides nos extras: %s" % str(hides))
	for name: String in PAINTED:
		if not materials.has(name):
			failures.append("falta o material " + name)
	if not unskinned.is_empty():
		failures.append("sem pele: %s" % ", ".join(unskinned))
	names.sort()
	print("ossos (%d): %s" % [bones.size(), ", ".join(bones)])
	print("malhas (%d): %s" % [names.size(), ", ".join(names)])
	print("materiais: %s" % ", ".join(materials.keys()))
	print("escondem: %s" % str(hides))
	root.free()
	if failures.is_empty():
		print("OK")
		quit(0)
	else:
		print("FALHOU: " + "; ".join(failures))
		quit(1)
