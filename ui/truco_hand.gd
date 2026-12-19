class_name TrucoHand
extends Control

## A mão do jogador: três cartas lado a lado, grandes.
##
## Três cartas não precisam do leque do Uno — cabem inteiras na largura, e uma
## carta inteira é a vira, o naipe e o valor lidos de uma vez. Na sua vez elas
## sobem e ganham a borda limão; fora dela ficam apagadas.

signal card_tapped(card: int)

const LIFT := 0.12
const GAP := 0.14

var cards := PackedInt32Array():
	set(value):
		cards = value
		queue_redraw()

## A manilha da mão, para a estrela das cartas que são.
var manilha := -1:
	set(value):
		manilha = value
		queue_redraw()

var enabled := false:
	set(value):
		enabled = value
		queue_redraw()

var _spots: Array[Vector2] = []
var _card_height := 0.0
var _press := Tap.Press.new()


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	mouse_filter = Control.MOUSE_FILTER_STOP


func _layout() -> void:
	_spots.clear()
	var count := cards.size()
	_card_height = minf(size.y * 0.84, size.x / (3.0 + GAP * 2.0) / TrucoCardArt.ASPECT)
	var width := TrucoCardArt.width_for(_card_height)
	var step := width * (1.0 + GAP)
	var base := size.y * 0.5 + _card_height * LIFT * 0.5
	for index in count:
		var offset := (index - (count - 1) * 0.5) * step
		var lift := -_card_height * LIFT if enabled else 0.0
		_spots.append(Vector2(size.x * 0.5 + offset, base + lift))


func _draw() -> void:
	_layout()
	for index in cards.size():
		var code := cards[index]
		TrucoCardArt.draw_card(
			self, code, _spots[index], _card_height, 0.0, not enabled, 1.0,
			AppTheme.ACCENT if enabled else Color(0, 0, 0, 0), TrucoRules.rank_of(code) == manilha
		)


## Onde uma carta da mão está, em coordenadas globais.
func spot_of(card: int) -> Vector2:
	_layout()
	var index := cards.find(card)
	var local := _spots[index] if index >= 0 else size * 0.5
	return get_global_transform() * local


func _gui_input(event: InputEvent) -> void:
	if not enabled or not _press.feed(event):
		return
	var half := Vector2(TrucoCardArt.width_for(_card_height), _card_height) * 0.5
	for index in range(_spots.size() - 1, -1, -1):
		if Rect2(_spots[index] - half, half * 2.0).has_point(_press.origin):
			card_tapped.emit(cards[index])
			accept_event()
			return
