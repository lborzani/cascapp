class_name AvatarBust
extends Node

## O busto do avatar (cabeça e ombros) como textura, para a bolacha de quem não
## tem foto (`Coaster.photo`, por `Account.portrait`).
##
## Renderizado uma vez por visual num `SubViewport` de fundo transparente: a cor
## da bolacha aparece atrás. A textura nasce vazia e ganha a imagem quando o
## quadro sai, e toda bolacha que a usa se atualiza junto. O mesmo visual reusa a
## textura da memória e, depois de fechar o app, o PNG de `user://busts/`. Sem
## tela (os testes), não renderiza: a textura fica vazia.

const SIZE := 256
const DIR := "user://busts"
## A câmera de frente e um pouco de lado, enquadrando do peito ao alto da cabeça
## (no espaço do avatar: -Z é a frente dele).
const CAMERA := Vector3(0.12, 1.36, -0.95)
const LOOK_AT := Vector3(0.0, 1.33, 0.0)
const FOV := 32.0
## Sobe quando o enquadramento ou a luz mudam: entra na chave, e o PNG velho do
## disco deixa de valer.
const VERSION := 2

static var _rig: AvatarBust = null
static var _textures := {}

var _viewport: SubViewport = null
var _model: AvatarModel = null
## Os bustos à espera: [chave, visual]. Um por quadro.
var _queue: Array = []
var _busy := false


## A textura do busto de um visual (`Cosmetics`): sempre a mesma para o mesmo visual.
static func texture(look: Dictionary) -> Texture2D:
	var key := key_of(look)
	if _textures.has(key):
		return _textures[key]
	var picture := ImageTexture.create_from_image(Image.create(1, 1, false, Image.FORMAT_RGBA8))
	_textures[key] = picture
	var path := "%s/%s.png" % [DIR, key]
	if FileAccess.file_exists(path):
		var image := Image.load_from_file(path)
		if image != null and not image.is_empty():
			picture.set_image(image)
			return picture
	if DisplayServer.get_name() != "headless":
		_rig_node()._queue.append([key, look.duplicate()])
	return picture


## O que aparece no busto, numa chave curta (o nome do PNG): cabelo, chapéu,
## óculos, a parte de cima e as cores da pele, do cabelo e da roupa de cima. Calça
## e calçado não entram no quadro.
static func key_of(look: Dictionary) -> String:
	var parts: Array[String] = [str(VERSION)]
	for slot: String in [Cosmetics.HAIR, Cosmetics.HAT, Cosmetics.FACE, Cosmetics.TOP]:
		parts.append(Cosmetics.avatar_item(look, slot))
	for slot: String in [Cosmetics.SKIN, Cosmetics.HAIR_COLOR, Cosmetics.TOP_COLOR]:
		parts.append(Cosmetics.color_of(look, slot).to_html(false))
	return ",".join(parts).md5_text()


static func _rig_node() -> AvatarBust:
	if _rig == null or not is_instance_valid(_rig):
		_rig = AvatarBust.new()
		(Engine.get_main_loop() as SceneTree).root.add_child.call_deferred(_rig)
	return _rig


func _ready() -> void:
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(SIZE, SIZE)
	_viewport.transparent_bg = true
	_viewport.own_world_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_viewport)
	var environment := Environment.new()
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("c4bdd8")
	environment.ambient_light_energy = 0.7
	var world := WorldEnvironment.new()
	world.environment = environment
	_viewport.add_child(world)
	for light_at: Array in [[Vector3(-1.4, 2.4, -2.2), 1.4], [Vector3(1.8, 1.6, -1.2), 0.45]]:
		var light := DirectionalLight3D.new()
		light.light_energy = light_at[1]
		light.transform = Transform3D(Basis.looking_at(LOOK_AT - (light_at[0] as Vector3)), light_at[0])
		_viewport.add_child(light)
	var camera := Camera3D.new()
	camera.fov = FOV
	camera.transform = Transform3D(Basis.looking_at(LOOK_AT - CAMERA), CAMERA)
	_viewport.add_child(camera)
	_model = AvatarModel.new()
	_viewport.add_child(_model)


func _process(_delta: float) -> void:
	if not _busy and not _queue.is_empty():
		_render(_queue.pop_front())


func _render(job: Array) -> void:
	_busy = true
	_model.dress(job[1], Color(Cosmetics.COLORS[Cosmetics.TOP_COLOR][0]))
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var image := _viewport.get_texture().get_image()
	if image != null and not image.is_empty():
		(_textures[job[0]] as ImageTexture).set_image(image)
		DirAccess.make_dir_recursive_absolute(DIR)
		image.save_png("%s/%s.png" % [DIR, job[0]])
	_busy = false
