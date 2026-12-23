class_name PoolSeat
extends Control

## Um jogador na faixa lateral da sinuca: o retrato, o nome, o que falta e a
## canaleta com as bolas que ele já tirou.
##
## Medido em 1/266 da própria altura, que é a mesma régua dos controles da
## [PoolView] (a cena dá a este controle a faixa de 84 a 350).

const TALL := 266.0
const FACE := 58.0
const PER_ROW := 4

var title := "":
	set(value):
		title = value
		_coaster.player_name = value
		queue_redraw()
var detail := "":
	set(value):
		detail = value
		queue_redraw()
## O visual (`Cosmetics`) de quem senta aqui: a moldura e a cor do nome.
var look := {}:
	set(value):
		if value == look:
			return
		look = value
		_coaster.frame = Cosmetics.frame_of(value)
		set_process(ProfileStyle.animated_name(value))
		queue_redraw()
var photo: Texture2D = null:
	set(value):
		photo = value
		_coaster.photo = value
var tint := AppTheme.COASTER:
	set(value):
		tint = value
		_coaster.fill = value
var active := false:
	set(value):
		if value and not active:
			Motion.nudge(self)
		active = value
		queue_redraw()
## As bolas da canaleta: um número da Bola 8 ou uma cor do mata-mata, e quantas
## casas ela tem.
var taken: Array = []:
	set(value):
		taken = value
		queue_redraw()
var slots := 7

var _coaster := Coaster.new()
var _time := 0.0


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	_coaster.custom_minimum_size = Vector2.ZERO
	add_child(_coaster)
	resized.connect(_layout)
	set_process(false)


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


## Onde a reação do chat aparece (`ChatButton`).
func face() -> Control:
	return _coaster


## Pixels por unidade da régua, e quanto a faixa estica as medidas.
func _unit() -> float:
	return size.y / TALL * clampf(size.x / (size.y / TALL) / 137.0, 0.86, 1.04)


func _layout() -> void:
	var side := FACE * 2.0 * _unit()
	_coaster.size = Vector2(side, side)
	_coaster.position = Vector2((size.x - side) * 0.5, 0.0)
	queue_redraw()


func _draw() -> void:
	var u := _unit()
	var middle := size.x * 0.5
	var y := FACE * 2.0 * u
	if active:
		# Por fora do retrato, e não o anel da bolacha: aquele encolhe o rosto.
		draw_arc(Vector2(middle, FACE * u), (FACE + 3.0) * u, 0.0, TAU, 64, AppTheme.ACCENT, 7.0 * u, true)
	var display := AppTheme.display(600)
	var body := int(roundf(25.0 * u))
	var wide := minf(size.x - 4.0, display.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, body).x)
	ProfileStyle.draw_name(
		self, display, Vector2(middle - wide * 0.5, y + 26.0 * u), title, wide + 1.0, body,
		AppTheme.TEXT if active else AppTheme.TEXT_DIM, look, _time
	)
	draw_string(
		AppTheme.font(800), Vector2(0.0, y + 49.0 * u), detail, HORIZONTAL_ALIGNMENT_CENTER, size.x,
		int(roundf(19.0 * u)), AppTheme.ACCENT if active else AppTheme.TEXT_DIM
	)

	var gap := 29.5 * u
	var tray := Rect2(middle - gap * 2.0 - 3.0 * u, y + 59.0 * u, gap * 4.0 + 6.0 * u, gap * 2.0 + 8.0 * u)
	draw_style_box(AppTheme.box(Color(0.03, 0.016, 0.07, 0.62), int(18.0 * u)), tray)
	for index in slots:
		var row := index / PER_ROW
		var in_row := mini(PER_ROW, slots - row * PER_ROW)
		var at := Vector2(
			middle + (index % PER_ROW - (in_row - 1) * 0.5) * gap,
			tray.position.y + 4.0 * u + (row + 0.5) * gap
		)
		if index >= taken.size():
			draw_circle(at, 11.5 * u, Color(AppTheme.TEXT_DIM, 0.16), true, -1.0, true)
		elif taken[index] is Color:
			PoolBall.draw_plain(self, at, 13.5 * u, taken[index])
		else:
			PoolBall.draw_number(self, at, 13.5 * u, taken[index])
