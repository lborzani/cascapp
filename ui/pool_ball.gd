class_name PoolBall
extends RefCounted

## A bola de sinuca desenhada chapada, fora da mesa 3D: na canaleta do jogador,
## na caçapa cantada e nos cartões de regra.

const IVORY := Color("f2eae0")


## Uma bola da Bola 8 pelo número. De 9 a 15 é marfim com a faixa da cor.
static func draw_number(canvas: CanvasItem, at: Vector2, radius: float, number: int) -> void:
	var tint: Color = PoolRules.BALL_COLORS[(number - 1) % PoolRules.BALL_COLORS.size()]
	var striped := number > PoolRules.EIGHT
	draw_plain(canvas, at, radius, IVORY if striped else tint)
	if striped:
		canvas.draw_colored_polygon(_band(at, radius, 0.6), tint)
	canvas.draw_circle(at, radius * 0.58, AppTheme.PAPER, true, -1.0, true)
	var font := AppTheme.font(800)
	var body := maxi(6, int(radius * (0.95 if number < 10 else 0.82)))
	var baseline := (font.get_ascent(body) - font.get_descent(body)) * 0.5
	canvas.draw_string(
		font, at + Vector2(-radius, baseline), str(number),
		HORIZONTAL_ALIGNMENT_CENTER, radius * 2.0, body, AppTheme.PAPER_INK
	)


## Uma bola lisa sem número, como as do mata-mata.
static func draw_plain(canvas: CanvasItem, at: Vector2, radius: float, tint: Color) -> void:
	canvas.draw_circle(at, radius, tint, true, -1.0, true)
	canvas.draw_arc(at, radius, 0.0, TAU, 24, Color(0, 0, 0, 0.35), 1.0, true)


## A faixa horizontal de um círculo, entre `-half` e `half` do raio na vertical.
static func _band(center: Vector2, radius: float, half: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	var reach := asin(half)
	for side: float in [0.0, PI]:
		for step in 9:
			points.append(center + Vector2.from_angle(side + lerpf(-reach, reach, step / 8.0)) * radius)
	return points
