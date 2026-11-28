class_name MonopolyCity
extends Node3D

## A maquete de cidade em volta do tabuleiro do Metrópole, e o skyline do miolo.
##
## ## A cidade em volta
##
## Quarteirões numa grade, cada um com um modelo do kit de `art/metropole`
## (casario, prédio de varandas, boteco, torre) e às vezes uma árvore, ou uma
## praça com coreto. Um marco por canto: o morro do Rio, o elevador de Salvador
## e o teatro de Manaus. Em volta do tabuleiro, o calçadão de ondas. A grade é
## sorteada com semente fixa: a mesma cidade em todo aparelho e em toda partida.
##
## Os prédios crescem de perto para longe. A câmera fica alta, do lado de fora da
## fileira do peão, e um prédio alto logo atrás do tabuleiro taparia justamente a
## fileira que ela quer mostrar: na primeira volta de quarteirões só entra o que é
## baixo, e as torres só lá no fundo.
##
## Cada prédio vira a frente para **fora** do tabuleiro. A câmera fica do lado de
## fora da fileira, e a volta de quarteirões que ela mais mostra é a de baixo do
## quadro: virados para o tabuleiro, todos mostravam os fundos.
##
## Cada modelo é um `MultiMeshInstance3D`, com a cor gravada nos vértices e um
## material só: um draw call por modelo, por mais cores que ele tenha. Sem
## sombra: a sombra de centenas de prédios não diz nada a quem joga.
##
## ## O skyline do miolo
##
## Uma torre por grupo de cor, nos dois cantos livres do miolo. A altura dela é o
## quanto se construiu naquele grupo na partida: a cidade do meio cresce com o
## jogo, e encolhe quando alguém vende. Grupo sem construção não tem torre.

const KIT := "res://assets/metropole/%s.glb"

## Lado de um quarteirão com a rua, em unidades (uma casa de borda mede uma).
const CELL := 2.2
## Calçada dentro do quarteirão. O que sobra da célula é rua.
const BLOCK := 1.8
## Até onde a cidade vai, a partir do centro. Era 26, e o anel de fora já saía
## apagado pela neblina: eram metade dos prédios, desenhados quase invisíveis.
## Cada `MultiMesh` cobre a cidade inteira e nunca sai do quadro, então tudo o
## que está aqui é desenhado sempre — o raio é o custo.
const REACH := 19.0
## Onde começa a calçada do primeiro quarteirão, na maior das duas direções.
## Antes dele: a moldura (até 6,37), o calçadão e uma rua.
const CLEAR := 7.8
## A moldura de madeira do tabuleiro termina aqui; o calçadão começa nela.
const FRAME_EDGE := 6.37
const PROMENADE := 0.9
const SEED := 1985
## Uma célula em cada tantas vira praça; num lote comum, a chance de uma árvore.
const PARK_CHANCE := 0.14
const TREE_CHANCE := 0.45

const SIDEWALK := Color("9a8f7c")
const PARK := Color("5f9e48")

## O que pode ir em cada volta de quarteirões, de perto para longe.
const NEAR := ["casario_0", "casario_1", "casario_2", "boteco"]
const MIDDLE := ["casario_0", "casario_1", "casario_2", "boteco", "predio_0", "predio_1", "predio_2", "predio_3"]
const FAR := ["predio_0", "predio_1", "predio_2", "predio_3", "torre_0", "torre_1", "casario_1"]
const TREES := ["ipe_amarelo", "ipe_roxo", "palmeira"]
## Os marcos, pelo lote (coluna em x, linha em z): no meio do lado da cidade
## deles, na primeira volta. É o trecho que a câmera mostra embaixo do quadro
## quando o peão está naquele lado: Manaus no de baixo (+z), Salvador no de cima
## (-z) e o Rio no da direita (+x). Nos cantos diagonais ficavam fora do quadro,
## e na segunda volta, debaixo da barra de cima.
const LANDMARKS := {
	Vector2i(0, 4): "teatro", Vector2i(0, -4): "elevador", Vector2i(4, 0): "morro",
}

## Torres do miolo: quanto cada construção levanta, e a altura de quem tem pouco.
const TOWER_BASE := 0.3
const TOWER_PER_BUILDING := 0.14
const TOWER_SIZE := 0.86
## Centro de cada grupo de torres e o passo entre elas.
const TOWER_SPOTS := [Vector2(2.7, -2.7), Vector2(-2.7, 2.7)]
const TOWER_STEP := 0.62
## Velocidade da subida e da descida, em unidades por segundo.
const TOWER_SPEED := 1.6

## Altura do tampo, onde as torres pousam.
var base_y := 0.0

var _towers: MultiMeshInstance3D = null
## Altura mostrada e altura alvo de cada torre, por grupo de cor.
var _shown := PackedFloat32Array()
var _wanted := PackedFloat32Array()


func _ready() -> void:
	_build_blocks()
	_build_promenade()
	_build_towers()
	set_process(false)


## O que se construiu na partida decide a altura das torres.
func show_state(state: MatchState) -> void:
	if state == null or _towers == null:
		return
	for group in MonopolyBoard.Group.BLUE + 1:
		var built := 0
		for tile in MonopolyBoard.group_tiles(group):
			built += MonopolyRules.houses_on(state, tile)
		_wanted[group] = 0.0 if built == 0 else TOWER_BASE + built * TOWER_PER_BUILDING
	set_process(true)


func _process(delta: float) -> void:
	var moving := false
	for group in _shown.size():
		var next := move_toward(_shown[group], _wanted[group], delta * TOWER_SPEED)
		if next != _shown[group]:
			_shown[group] = next
			moving = true
	_place_towers()
	if not moving:
		set_process(false)


## A malha de um modelo do kit, lida do .glb uma vez por processo.
static var _meshes := {}


static func kit_mesh(name: String) -> Mesh:
	if _meshes.has(name):
		return _meshes[name]
	var mesh: Mesh = null
	var scene := load(KIT % name) as PackedScene
	if scene != null:
		var root := scene.instantiate()
		var found := root.find_children("*", "MeshInstance3D", true, false)
		if root is MeshInstance3D:
			found.insert(0, root)
		if not found.is_empty():
			mesh = (found[0] as MeshInstance3D).mesh
		root.free()
	_meshes[name] = mesh
	return mesh


## O material de todo o kit: a cor vem dos vértices.
static func kit_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 0.75
	# A cor dos vértices chega do Blender em linear, que é o que o material espera:
	# `vertex_color_is_srgb` aqui escurece tudo duas vezes.
	material.metallic_specular = 0.25
	return material


# --- montagem -----------------------------------------------------------------


func _build_blocks() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = SEED
	var slabs: Array[Transform3D] = []
	var slab_colors: Array[Color] = []
	## nome do modelo → transforms
	var placed := {}

	var steps := int(ceil(REACH / CELL))
	for row in range(-steps, steps + 1):
		for column in range(-steps, steps + 1):
			var center := Vector2(column, row) * CELL
			var reach := maxf(absf(center.x), absf(center.y)) - BLOCK * 0.5
			if reach < CLEAR or center.length() > REACH:
				continue
			# A frente dos modelos (+Z) aponta para fora do tabuleiro.
			var facing := snappedf(atan2(center.x, center.y), PI * 0.5)
			var ring := int((reach - CLEAR) / CELL)
			var lot := Vector2i(column, row)
			if LANDMARKS.has(lot):
				_put(placed, LANDMARKS[lot], center, facing)
				continue
			var park := random.randf() < PARK_CHANCE
			slabs.append(_box(center, Vector3(BLOCK, 0.05, BLOCK), 0.0))
			slab_colors.append(PARK if park else SIDEWALK)
			if park:
				_put(placed, "coreto", center, facing)
				for k in 3:
					var angle := k * TAU / 3.0 + random.randf()
					var spot := center + Vector2(cos(angle), sin(angle)) * 0.6
					_put(placed, TREES[random.randi() % TREES.size()], spot, random.randf() * TAU)
				continue
			var choices: Array = NEAR if ring == 0 else MIDDLE if ring < 3 else FAR
			_put(placed, choices[random.randi() % choices.size()], center, facing)
			if random.randf() < TREE_CHANCE:
				# Árvore num canto de trás do lote, longe da frente que encara o tabuleiro.
				var back := Vector2(-sin(facing), -cos(facing)) * 0.65
				var side := Vector2(cos(facing), -sin(facing)) * (0.62 if random.randf() < 0.5 else -0.62)
				_put(placed, TREES[random.randi() % TREES.size()], center + back + side, random.randf() * TAU)

	add_child(_multimesh(_unit_box(), slabs, slab_colors, _paint(0.9)))
	var material := kit_material()
	for name: String in placed:
		var mesh := kit_mesh(name)
		if mesh == null:
			push_warning("Metrópole: modelo %s não encontrado." % name)
			continue
		add_child(_multimesh(mesh, placed[name], [], material))


## Guarda um modelo no lote, com a base na calçada.
static func _put(placed: Dictionary, name: String, spot: Vector2, angle: float, scale := 1.0) -> void:
	if not placed.has(name):
		placed[name] = [] as Array[Transform3D]
	(placed[name] as Array[Transform3D]).append(Transform3D(
		Basis(Vector3.UP, angle).scaled(Vector3.ONE * scale), Vector3(spot.x, 0.05, spot.y)
	))


## O calçadão de ondas pretas e brancas em volta da moldura: quatro tiras.
func _build_promenade() -> void:
	var texture := load("res://assets/metropole/calcadao.png") as Texture2D
	var material := StandardMaterial3D.new()
	material.albedo_texture = texture
	material.roughness = 0.85
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var length := (FRAME_EDGE + PROMENADE) * 2.0
	# As ondas correm ao longo da tira: um quarto da textura na largura (umas cinco
	# faixas, mais fino que isso vira moiré de longe), e a
	# mesma escala no comprimento, para a onda não esticar.
	material.uv1_scale = Vector3(length / PROMENADE * 0.25, 0.25, 1.0)
	for side in 4:
		var angle := side * PI * 0.5
		var strip := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = Vector2(length, PROMENADE)
		strip.mesh = plane
		strip.material_override = material
		strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var offset := FRAME_EDGE + PROMENADE * 0.5
		strip.position = Vector3(sin(angle) * offset, 0.012, cos(angle) * offset)
		strip.rotation.y = angle
		add_child(strip)


## A torre de cada grupo de cor, quatro em cada canto livre do miolo.
func _build_towers() -> void:
	var count := MonopolyBoard.Group.BLUE + 1
	_shown.resize(count)
	_wanted.resize(count)
	var mesh := MultiMesh.new()
	mesh.transform_format = MultiMesh.TRANSFORM_3D
	mesh.use_colors = true
	mesh.mesh = _unit_box()
	mesh.instance_count = count
	for group in count:
		mesh.set_instance_color(group, MonopolyBoard.GROUP_COLORS[group])
	_towers = MultiMeshInstance3D.new()
	_towers.multimesh = mesh
	_towers.material_override = _paint(0.5)
	add_child(_towers)
	_place_towers()


func _place_towers() -> void:
	var mesh := _towers.multimesh
	for group in _shown.size():
		var height := _shown[group]
		var spot := _tower_spot(group)
		# Altura zero não desenha: escala nula esconde a torre sem mexer na lista.
		var scale := Vector3(TOWER_SIZE * 0.5, height, TOWER_SIZE * 0.5) if height > 0.0 else Vector3.ZERO
		mesh.set_instance_transform(group, Transform3D(
			Basis.from_scale(scale), Vector3(spot.x, base_y + height * 0.5, spot.y)
		))


## Os quatro primeiros grupos (os baratos) num canto, os quatro caros no outro.
static func _tower_spot(group: int) -> Vector2:
	var corner: Vector2 = TOWER_SPOTS[group / 4]
	var slot := group % 4
	var offset := Vector2(-1.0 if slot % 2 == 0 else 1.0, -1.0 if slot < 2 else 1.0) * TOWER_STEP * 0.5
	return corner + offset


# --- peças ------------------------------------------------------------------------


static func _box(center: Vector2, size: Vector3, floor_y: float) -> Transform3D:
	return Transform3D(Basis.from_scale(size), Vector3(center.x, floor_y + size.y * 0.5, center.y))


static func _unit_box() -> Mesh:
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	return box


## A cor de cada instância vem da lista, e o material só diz que é fosco.
static func _paint(roughness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = roughness
	material.metallic_specular = 0.2
	return material


## Um `MultiMesh` com as transformações dadas. Com cores, uma por instância;
## sem cores, quem pinta é o próprio modelo.
func _multimesh(
	mesh: Mesh, transforms: Array[Transform3D], colors: Array, material: Material
) -> MultiMeshInstance3D:
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.use_colors = not colors.is_empty()
	multi.mesh = mesh
	multi.instance_count = transforms.size()
	for index in transforms.size():
		multi.set_instance_transform(index, transforms[index])
		if multi.use_colors:
			multi.set_instance_color(index, colors[index])
	var node := MultiMeshInstance3D.new()
	node.multimesh = multi
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node
