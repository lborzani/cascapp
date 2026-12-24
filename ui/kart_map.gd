class_name KartMap
extends Control

## O minimapa da corrida: a pista vista de cima e um ponto por corredor, na cor do kart
## dele. O do jogador é maior, com aro branco, e fica por cima dos outros.
##
## O traçado é desenhado uma vez por pista; a cada quadro só os pontos mudam.

## O lado da caixa em que a pista cabe, e a folga para os pontos da borda.
const SIDE := 144.0
const PAD := 9.0
## De quanto em quanto a linha central vira um ponto do traçado (m).
const STEP := 4.0

var colors: Array = []
var player := 0

var _line := PackedVector2Array()
var _scale := 1.0
var _origin := Vector2.ZERO
var _spots := PackedVector2Array()
var _dots: Control = null


func _init(curve: Curve3D) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dots = Control.new()
	_dots.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dots.draw.connect(_draw_dots)
	add_child(_dots)
	trace(curve)


## Troca a pista do mapa.
func trace(curve: Curve3D) -> void:
	_line.clear()
	_spots.clear()
	var area := Rect2()
	for i in int(curve.get_baked_length() / STEP):
		var at := curve.sample_baked(i * STEP)
		_line.append(Vector2(at.x, at.z))
		area = Rect2(_line[0], Vector2.ZERO) if i == 0 else area.expand(_line[i])
	_scale = (SIDE - PAD * 2.0) / maxf(area.size.x, area.size.y)
	_origin = area.position
	custom_minimum_size = area.size * _scale + Vector2.ONE * PAD * 2.0
	size = custom_minimum_size
	for i in _line.size():
		_line[i] = (_line[i] - _origin) * _scale + Vector2.ONE * PAD
	_line.append(_line[0])
	queue_redraw()


## Onde o ponto `at` do mundo cai no mapa.
func spot(at: Vector3) -> Vector2:
	return (Vector2(at.x, at.z) - _origin) * _scale + Vector2.ONE * PAD


## Os corredores, na ordem de [member colors].
func show_racers(places: Array[Vector3]) -> void:
	_spots.clear()
	for at in places:
		_spots.append(spot(at))
	_dots.queue_redraw()


func _draw() -> void:
	draw_polyline(_line, Color(0, 0, 0, 0.55), 9.0, true)
	draw_polyline(_line, Color(1, 1, 1, 0.9), 4.0, true)
	# A linha de chegada, atravessada na pista.
	var side := (_line[1] - _line[0]).normalized().orthogonal() * 6.0
	draw_line(_line[0] - side, _line[0] + side, Color("ffd25a"), 3.0, true)


func _draw_dots() -> void:
	for i in _spots.size():
		if i != player:
			_dots.draw_circle(_spots[i], 5.5, Color(0, 0, 0, 0.7), true, -1.0, true)
			_dots.draw_circle(_spots[i], 4.5, colors[i], true, -1.0, true)
	if player < _spots.size():
		_dots.draw_circle(_spots[player], 7.0, Color(0, 0, 0, 0.7), true, -1.0, true)
		_dots.draw_circle(_spots[player], 6.2, Color.WHITE, true, -1.0, true)
		_dots.draw_circle(_spots[player], 4.2, colors[player], true, -1.0, true)
