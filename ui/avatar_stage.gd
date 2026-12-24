class_name AvatarStage
extends SubViewportContainer

## O avatar em 3D, balançando devagar de um lado para o outro: a prévia da loja,
## de como um item fica no avatar de quem compra. No enquadramento do kart, ele
## aparece sentado no do visual.

## O enquadramento: o corpo inteiro, do peito para cima (itens de cabeça), ou no kart.
enum Framing { BODY, HEAD, KART }

## Onde a câmera fica e para onde olha em cada enquadramento (no espaço do
## avatar: -Z é a frente dele).
const SHOTS := {
	Framing.BODY: [Vector3(0.0, 1.0, -3.3), Vector3(0.0, 0.78, 0.0)],
	Framing.HEAD: [Vector3(0.0, 1.36, -1.3), Vector3(0.0, 1.3, 0.0)],
	Framing.KART: [Vector3(0.0, 1.5, -3.7), Vector3(0.0, 0.52, 0.0)],
}
const FOV := 32.0
## O quanto o avatar vira para cada lado (rad), e a velocidade.
const SWAY := 0.55
const SWAY_SPEED := 0.7
## O kart balança em volta do 3/4, que mostra a frente e o lado.
const KART_TURN := 0.75

var look := {}:
	set(value):
		look = value
		if _model != null:
			_model.call("dress", look, Color(Cosmetics.COLORS[Cosmetics.TOP_COLOR][0]))
var framing := Framing.BODY
## Para onde o kart olha, no meio do balanço. A garagem o vira para mostrar o aerofólio.
var kart_turn := KART_TURN

var fov := FOV

## Um [AvatarModel] ou, no enquadramento do kart, um [Kart]: os dois têm `dress`.
var _model: Node3D = null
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
	camera.fov = fov
	camera.transform = Transform3D(Basis.looking_at(shot[1] - shot[0]), shot[0])
	viewport.add_child(camera)
	_model = Kart.new() if framing == Framing.KART else AvatarModel.new()
	viewport.add_child(_model)
	if _model is Kart:
		_model.hold(true)
	look = look


func _process(delta: float) -> void:
	_time += delta
	var turn := sin(_time * SWAY_SPEED) * SWAY
	if _model is Kart:
		_model.place(Vector3.ZERO, Vector3.FORWARD.rotated(Vector3.UP, kart_turn + turn))
		_model.steer = sin(_time * SWAY_SPEED * 2.0)
		return
	_model.rotation.y = turn
