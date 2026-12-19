class_name TrucoCardArt
extends RefCounted

## Desenha uma carta do baralho de truco por código, num `CanvasItem` qualquer.
##
## O mesmo molde de `UnoCardArt`: funções estáticas que recebem o canvas, para a
## mão, a mesa e a vira passarem pelo mesmo desenho.
##
## O **verso é o do Uno** (`UnoCardArt.draw_back`), e de propósito: é o verso
## que o baralho da loja troca, e quem comprou um baralho vê o dele aqui também.
## A face é outra — papel claro, o valor no canto e o naipe grande no meio.
##
## Os naipes são polígonos, e não texto: as fontes do app não trazem ♠♥♦♣, e um
## naipe que vira quadradinho num aparelho é uma carta ilegível.

const ASPECT := UnoCardArt.ASPECT
const RED := Color("d8344a")
const BLACK := Color("1d1a33")
## A marca da manilha: o limão do app, que é "isto vale mais" no resto da tela.
const MANILHA_MARK := AppTheme.ACCENT
const VEIL := Color(0.04, 0.035, 0.09, 0.55)
const SHADOW := Color(0, 0, 0, 0.45)


static func width_for(height: float) -> float:
	return height * ASPECT


static func ink_of(card_code: int) -> Color:
	var suit := TrucoRules.suit_of(card_code)
	return RED if suit == TrucoRules.Suit.OUROS or suit == TrucoRules.Suit.COPAS else BLACK


## `manilha` acende a carta com a marca de manilha. `rim` troca a borda (o limão
## da carta que pode ser jogada, ou o dourado de quem levou a vaza).
static func draw_card(
	canvas: CanvasItem, card_code: int, center: Vector2, height: float,
	rotation := 0.0, dim := false, opacity := 1.0, rim := Color(0, 0, 0, 0), manilha := false
) -> void:
	if height <= 0.0 or opacity <= 0.0:
		return
	var half := Vector2(height * ASPECT, height) * 0.5
	canvas.draw_set_transform(center + Vector2(0.0, height * 0.04), rotation, Vector2.ONE)
	UnoCardArt.round_rect(canvas, Vector2.ZERO, half, Color(SHADOW, SHADOW.a * opacity))
	canvas.draw_set_transform(center, rotation, Vector2.ONE)
	if rim.a > 0.0:
		UnoCardArt.round_rect(canvas, Vector2.ZERO, half + Vector2.ONE * height * 0.035, Color(rim, opacity))
	UnoCardArt.round_rect(canvas, Vector2.ZERO, half, Color(AppTheme.PAPER, opacity))

	var ink := Color(ink_of(card_code), opacity)
	var suit := TrucoRules.suit_of(card_code)
	var label := TrucoRules.rank_label(card_code)
	var corner := Vector2(-half.x + height * 0.13, -half.y + height * 0.14)
	_text(canvas, label, height * 0.2, ink, corner)
	draw_suit(canvas, suit, corner + Vector2(0.0, height * 0.16), height * 0.075, ink)
	var far := -corner
	_text(canvas, label, height * 0.2, ink, far - Vector2(0.0, height * 0.02))
	draw_suit(canvas, suit, far - Vector2(0.0, height * 0.17), height * 0.075, ink)

	var rank := TrucoRules.rank_of(card_code)
	if rank >= 4 and rank <= 6:
		# Figura: a letra grande sobre um naipe claro. Sem retrato — retrato pequeno
		# num celular é mancha, e a letra é o que se lê.
		draw_suit(canvas, suit, Vector2(0.0, height * 0.02), height * 0.3, Color(ink, opacity * 0.16))
		_text(canvas, label, height * 0.4, ink, Vector2(0.0, height * 0.02))
	else:
		draw_suit(canvas, suit, Vector2(0.0, height * 0.02), height * 0.22, ink)

	if manilha:
		var tag := Vector2(0.0, -half.y + height * 0.02)
		canvas.draw_circle(tag, height * 0.075, Color(MANILHA_MARK, opacity), true, -1.0, true)
		canvas.draw_arc(tag, height * 0.075, 0.0, TAU, 20, Color(BLACK, opacity), maxf(height * 0.012, 1.0), true)
		_star(canvas, tag, height * 0.05, Color(BLACK, opacity))
	if dim:
		UnoCardArt.round_rect(canvas, Vector2.ZERO, half, Color(VEIL, VEIL.a * opacity))
	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


static func draw_back(
	canvas: CanvasItem, center: Vector2, height: float, rotation := 0.0, opacity := 1.0, skin := {}
) -> void:
	UnoCardArt.draw_back(canvas, center, height, rotation, opacity, Color(0, 0, 0, 0), skin)


## Um naipe centrado em `at`, de "raio" `size`, na transformada corrente do canvas.
static func draw_suit(canvas: CanvasItem, suit: int, at: Vector2, size: float, color: Color) -> void:
	match suit:
		TrucoRules.Suit.OUROS:
			UnoCardArt.fill(canvas, PackedVector2Array([
				at + Vector2(0, -size * 1.15), at + Vector2(size * 0.8, 0),
				at + Vector2(0, size * 1.15), at + Vector2(-size * 0.8, 0),
			]), color)
		TrucoRules.Suit.COPAS:
			_heart(canvas, at, size, color, false)
		TrucoRules.Suit.ESPADAS:
			_heart(canvas, at, size, color, true)
			_stem(canvas, at, size, color)
		TrucoRules.Suit.PAUS:
			var r := size * 0.48
			canvas.draw_circle(at + Vector2(0, -size * 0.5), r, color, true, -1.0, true)
			canvas.draw_circle(at + Vector2(-size * 0.52, size * 0.18), r, color, true, -1.0, true)
			canvas.draw_circle(at + Vector2(size * 0.52, size * 0.18), r, color, true, -1.0, true)
			canvas.draw_circle(at + Vector2(0, size * 0.05), r * 0.6, color, true, -1.0, true)
			_stem(canvas, at, size, color)


## Coração; de cabeça para baixo é a espada.
static func _heart(canvas: CanvasItem, at: Vector2, size: float, color: Color, flip: bool) -> void:
	var up := -1.0 if flip else 1.0
	var r := size * 0.52
	var lobe_y := -size * 0.3 * up
	canvas.draw_circle(at + Vector2(-size * 0.48, lobe_y), r, color, true, -1.0, true)
	canvas.draw_circle(at + Vector2(size * 0.48, lobe_y), r, color, true, -1.0, true)
	UnoCardArt.fill(canvas, PackedVector2Array([
		at + Vector2(-size * 0.98, lobe_y + size * 0.12 * up),
		at + Vector2(size * 0.98, lobe_y + size * 0.12 * up),
		at + Vector2(0, size * 1.05 * up),
	]), color)


static func _stem(canvas: CanvasItem, at: Vector2, size: float, color: Color) -> void:
	UnoCardArt.fill(canvas, PackedVector2Array([
		at + Vector2(-size * 0.12, size * 0.2), at + Vector2(size * 0.12, size * 0.2),
		at + Vector2(size * 0.42, size * 1.1), at + Vector2(-size * 0.42, size * 1.1),
	]), color)


static func _star(canvas: CanvasItem, at: Vector2, radius: float, color: Color) -> void:
	var points := PackedVector2Array()
	for step in 10:
		var angle := -PI * 0.5 + PI * float(step) / 5.0
		points.append(at + Vector2(cos(angle), sin(angle)) * (radius if step % 2 == 0 else radius * 0.45))
	UnoCardArt.fill(canvas, points, color)


static func _text(canvas: CanvasItem, label: String, span: float, ink: Color, at: Vector2) -> void:
	var font := AppTheme.display(800)
	var size := int(maxf(span, 6.0))
	var measure := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size)
	var rise := font.get_ascent(size) - font.get_descent(size)
	canvas.draw_string(
		font, at + Vector2(-measure.x * 0.5, rise * 0.5), label, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size, ink
	)
