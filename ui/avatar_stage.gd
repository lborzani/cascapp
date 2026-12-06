class_name AvatarStage
extends SubViewportContainer

## O avatar em 3D, balançando devagar de um lado para o outro: a prévia da loja,
## de como um item fica no avatar de quem compra.

## O enquadramento: o corpo inteiro, ou do peito para cima (itens de cabeça).
enum Framing { BODY, HEAD }

## Onde a câmera fica e para onde olha em cada enquadramento (no espaço do
## avatar: -Z é a frente dele).
const SHOTS := {
	Framing.BODY: [Vector3(0.0, 1.0, -3.3), Vector3(0.0, 0.78, 0.0)],
	Framing.HEAD: [Vector3(0.0, 1.36, -1.3), Vector3(0.0, 1.3, 0.0)],
}
const FOV := 32.0
## O quanto o avatar vira para cada lado (rad), e a velocidade.
const SWAY := 0.55
const SWAY_SPEED := 0.7

var look := {}:
	set(value):
		look = value
		if _model != null:
			_model.dress(look, Color(Cosmetics.COLORS[Cosmetics.TOP_COLOR][0]))
var framing := Framing.BODY

var _model: AvatarModel = null
var _time := 0.0


func _ready() -> void:
	stretch = true
	var viewport := SubViewport.new()
	viewport.transparent_bg = true
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_4X
	add_child(viewport)
	var shot: Array = SHOTS[framing]
	AvatarModel.light_rig(viewport, shot[1])
	var camera := Camera3D.new()
	camera.fov = FOV
	camera.transform = Transform3D(Basis.looking_at(shot[1] - shot[0]), shot[0])
	viewport.add_child(camera)
	_model = AvatarModel.new()
	viewport.add_child(_model)
	look = look


func _process(delta: float) -> void:
	_time += delta
	_model.rotation.y = sin(_time * SWAY_SPEED) * SWAY
