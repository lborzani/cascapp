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
	var rank := TrucoRules.rank_of(card_code)

	# O canto é o que se lê: o valor grande e o naipe logo embaixo. O de baixo é o
	# mesmo canto girado meia volta, como num baralho de verdade — de qualquer lado
	# que a carta seja olhada, o valor está em pé.
	_corner(canvas, label, suit, height, half, ink)
	canvas.draw_set_transform(center, rotation + PI, Vector2.ONE)
	_corner(canvas, label, suit, height, half, ink)
	canvas.draw_set_transform(center, rotation, Vector2.ONE)

	if rank >= 4 and rank <= 6:
		_face(canvas, rank, suit, center, rotation, height, ink, opacity)
	elif rank == 7:
		# O ás: o naipe grande, com um anel fino em volta.
		canvas.draw_arc(Vector2(0.0, height * 0.01), height * 0.2, 0.0, TAU, 48, Color(ink, ink.a * 0.35), maxf(height * 0.012, 1.0), true)
		draw_suit(canvas, suit, Vector2(0.0, height * 0.0), height * 0.12, ink)
	else:
		# Número: o naipe do meio menor que o valor do canto, para não competir.
		draw_suit(canvas, suit, Vector2(0.0, -height * 0.01), height * 0.13, ink)

	if manilha:
		# No canto de cima à direita, o único que o valor não ocupa.
		var tag := Vector2(half.x - height * 0.11, -half.y + height * 0.11)
		canvas.draw_circle(tag, height * 0.07, Color(MANILHA_MARK, opacity), true, -1.0, true)
		canvas.draw_arc(tag, height * 0.07, 0.0, TAU, 20, Color(BLACK, opacity), maxf(height * 0.012, 1.0), true)
		_star(canvas, tag, height * 0.047, Color(BLACK, opacity))
	if dim:
		UnoCardArt.round_rect(canvas, Vector2.ZERO, half, Color(VEIL, VEIL.a * opacity))
	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## O valor e o naipe no canto de cima à esquerda, na transformada corrente.
static func _corner(canvas: CanvasItem, label: String, suit: int, height: float, half: Vector2, ink: Color) -> void:
	var at := Vector2(-half.x + height * 0.105, -half.y + height * 0.125)
	# O "Q" e o "J" são mais largos que os números: um pouco menores, para caber.
	var span := height * (0.21 if label.length() == 1 and label.is_valid_int() else 0.19)
	_text(canvas, label, span, ink, at)
	draw_suit(canvas, suit, at + Vector2(0.0, height * 0.135), height * 0.05, ink)


## A figura: uma moldura alta no miolo, com um emblema na cor do naipe e o
## naipe embaixo, separados por um traço. A letra fica só nos cantos.
##
## Emblema e não retrato: rosto, cabelo e barba numa carta de celular viram
## desenho animado. As três figuras são três coroas, da mais simples à mais
## cheia — o aro com uma pedra no valete, a tiara na dama, a coroa alta no
## rei —, e a hierarquia se lê sem olhar o canto.
static func _face(
	canvas: CanvasItem, rank: int, suit: int, center: Vector2, rotation: float,
	height: float, ink: Color, opacity: float
) -> void:
	var panel := Vector2(height * 0.145, height * 0.43)
	canvas.draw_style_box(
		AppTheme.box(Color(ink, ink.a * 0.06), int(height * 0.035), Color(ink, ink.a * 0.45), maxi(1, int(height * 0.01))),
		Rect2(-panel, panel * 2.0)
	)
	var unit := height * 0.12
	var at := Vector2(0.0, -height * 0.1)
	match rank:
		6:
			_crown(canvas, at, unit, ink, [0.8, 1.15, 0.8])
		4:
			_crown(canvas, at, unit * 0.92, ink, [0.45, 0.7, 0.95, 0.7, 0.45])
		_:
			_circlet(canvas, at, unit * 0.9, ink)
	var rule := maxf(height * 0.008, 1.0)
	canvas.draw_line(Vector2(-height * 0.07, height * 0.07), Vector2(height * 0.07, height * 0.07), Color(ink, ink.a * 0.5), rule, true)
	draw_suit(canvas, suit, Vector2(0.0, height * 0.2), height * 0.075, ink)
	canvas.draw_set_transform(center, rotation, Vector2.ONE)


## Coroa sobre uma base reta: uma ponta por altura em `tips` (em unidades de
## `unit`, a partir da base), cada uma com uma bolinha na ponta.
static func _crown(canvas: CanvasItem, at: Vector2, unit: float, ink: Color, tips: Array) -> void:
	var base := at + Vector2(0.0, unit * 0.45)
	var count := tips.size()
	var outline := PackedVector2Array([base + Vector2(-unit, 0.0)])
	var points: Array[Vector2] = []
	for index in count:
		var x := -unit + 2.0 * unit * float(index) / float(count - 1)
		var tip := base + Vector2(x, -unit * float(tips[index]))
		points.append(tip)
		outline.append(tip)
		if index < count - 1:
			var next_x := -unit + 2.0 * unit * float(index + 1) / float(count - 1)
			outline.append(base + Vector2((x + next_x) * 0.5, -unit * 0.32))
	outline.append(base + Vector2(unit, 0.0))
	UnoCardArt.fill(canvas, outline, ink)
	canvas.draw_rect(Rect2(base + Vector2(-unit, unit * 0.1), Vector2(unit * 2.0, unit * 0.22)), ink)
	for tip in points:
		canvas.draw_circle(tip, unit * 0.12, ink, true, -1.0, true)


## O aro do valete: uma faixa com uma pedra redonda no meio (losango
## confundiria com o naipe de ouros).
static func _circlet(canvas: CanvasItem, at: Vector2, unit: float, ink: Color) -> void:
	var band := at + Vector2(0.0, unit * 0.3)
	canvas.draw_rect(Rect2(band + Vector2(-unit, -unit * 0.16), Vector2(unit * 2.0, unit * 0.36)), ink)
	canvas.draw_circle(band - Vector2(0.0, unit * 0.48), unit * 0.3, ink, true, -1.0, true)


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
