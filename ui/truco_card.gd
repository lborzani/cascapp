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


## A figura: uma moldura alta no miolo com o retrato da figura em pé, da
## cintura para cima. A letra fica só nos cantos — repeti-la no meio era ler
## "K" duas vezes e não ver rei nenhum.
##
## Um retrato só, e não o busto espelhado do baralho antigo: espremido numa
## carta de celular, o espelhado virava duas manchas encostadas. Em pé, com
## rosto de pele, cabelo e o que vai na cabeça em dourado, cada figura se
## lê de relance — coroa e barba no rei, tiara e cabelo comprido na dama,
## boné no valete.
static func _face(
	canvas: CanvasItem, rank: int, suit: int, center: Vector2, rotation: float,
	height: float, ink: Color, opacity: float
) -> void:
	var panel := Vector2(height * 0.145, height * 0.43)
	canvas.draw_style_box(
		AppTheme.box(Color(ink, ink.a * 0.07), int(height * 0.035), Color(ink, ink.a * 0.5), maxi(1, int(height * 0.01))),
		Rect2(-panel, panel * 2.0)
	)
	_portrait(canvas, rank, suit, height, panel, ink, opacity)
	canvas.draw_set_transform(center, rotation, Vector2.ONE)


const GOLD := Color("e0a53a")
const SKIN := Color("f3cda8")
const HAIR := Color("4a3128")


## O retrato, de baixo para cima: tronco na cor do naipe com o naipe no peito,
## pescoço, cabelo de trás (a dama), rosto, barba (o rei), cabelo da frente e,
## por cima de tudo, o que vai na cabeça.
static func _portrait(
	canvas: CanvasItem, rank: int, suit: int, height: float, panel: Vector2, ink: Color, opacity: float
) -> void:
	var paper := Color(AppTheme.PAPER, opacity)
	var gold := Color(GOLD, opacity)
	var skin := Color(SKIN, opacity)
	var hair := Color(HAIR, opacity)
	var line := maxf(height * 0.009, 1.0)
	var head := Vector2(0.0, -height * 0.1)
	var radius := height * 0.095
	var bottom := panel.y - height * 0.03
	# A dama: o cabelo comprido fica atrás de tudo e cai até os ombros.
	if rank == 4:
		canvas.draw_style_box(
			AppTheme.box(hair, int(radius * 0.9)),
			Rect2(head + Vector2(-radius * 1.22, -radius * 1.15), Vector2(radius * 2.44, radius * 3.0))
		)
	# O tronco: ombros arredondados descendo até o pé da moldura.
	var shoulder := radius * 1.2
	var collar := head.y + radius * 0.85
	var body := PackedVector2Array([Vector2(-panel.x + height * 0.02, bottom)])
	for step in 9:
		var angle := PI + PI * 0.5 * float(step) / 8.0
		body.append(Vector2(-radius * 0.4, collar + shoulder) + Vector2(cos(angle), sin(angle)) * shoulder)
	for step in 9:
		var angle := PI * 1.5 + PI * 0.5 * float(step) / 8.0
		body.append(Vector2(radius * 0.4, collar + shoulder) + Vector2(cos(angle), sin(angle)) * shoulder)
	body.append(Vector2(panel.x - height * 0.02, bottom))
	UnoCardArt.fill(canvas, body, ink)
	# O pescoço e a gola em V.
	canvas.draw_rect(Rect2(Vector2(-radius * 0.38, head.y + radius * 0.6), Vector2(radius * 0.76, collar - head.y - radius * 0.55)), skin)
	UnoCardArt.fill(canvas, PackedVector2Array([
		Vector2(-radius * 0.55, collar), Vector2(radius * 0.55, collar), Vector2(0.0, collar + radius * 0.8),
	]), skin)
	draw_suit(canvas, suit, Vector2(0.0, (collar + radius * 0.8 + bottom) * 0.5), height * 0.055, paper)
	# O rosto.
	canvas.draw_circle(head, radius, skin, true, -1.0, true)
	# O rei: barba cheia do queixo às bochechas, com bigode; a boca fica de fora.
	if rank == 6:
		var beard := PackedVector2Array()
		for step in 13:
			var angle := PI * float(step) / 12.0
			beard.append(head + Vector2(cos(angle) * radius * 1.0, radius * 0.15 + sin(angle) * radius * 1.15))
		UnoCardArt.fill(canvas, beard, hair)
		canvas.draw_circle(head + Vector2(0.0, radius * 0.52), radius * 0.2, skin, true, -1.0, true)
		for side: float in [-1.0, 1.0]:
			canvas.draw_circle(head + Vector2(side * radius * 0.18, radius * 0.3), radius * 0.17, hair, true, -1.0, true)
	else:
		canvas.draw_arc(head + Vector2(0.0, radius * 0.3), radius * 0.28, PI * 0.15, PI * 0.85, 8, Color(hair, opacity * 0.8), line, true)
	# Olhos e bochechas.
	for side: float in [-1.0, 1.0]:
		canvas.draw_circle(head + Vector2(side * radius * 0.36, -radius * 0.08), maxf(radius * 0.11, 1.0), hair, true, -1.0, true)
		if rank != 6:
			canvas.draw_circle(head + Vector2(side * radius * 0.58, radius * 0.28), radius * 0.14, Color(RED, opacity * 0.25), true, -1.0, true)
	# O cabelo da frente: uma calota que desce um pouco pelos lados e fecha numa
	# franja de lado, com a ponta no meio da testa.
	var fringe := PackedVector2Array()
	var low := 0.55 if rank == 4 else 0.45
	for step in 15:
		var angle := PI - 0.2 + (PI + 0.4) * float(step) / 14.0
		fringe.append(head + Vector2(cos(angle), sin(angle)) * radius * 1.04)
	fringe.append(head + Vector2(radius * 0.8, -radius * 0.24))
	fringe.append(head + Vector2(radius * 0.25, -radius * low))
	fringe.append(head + Vector2(-radius * 0.8, -radius * 0.24))
	UnoCardArt.fill(canvas, fringe, hair)
	var top := head - Vector2(0.0, radius * 1.0)
	match rank:
		6:
			_crown(canvas, top - Vector2(0.0, radius * 0.35), radius * 1.0, gold, 3)
		4:
			_crown(canvas, top - Vector2(0.0, radius * 0.1), radius * 0.72, gold, 5)
		_:
			_cap(canvas, top + Vector2(0.0, radius * 0.05), radius * 1.15, gold)


## Coroa de `points` pontas: três é o rei, cinco (mais baixa) é a dama.
static func _crown(canvas: CanvasItem, at: Vector2, unit: float, ink: Color, points: int) -> void:
	var outline := PackedVector2Array([at + Vector2(-unit, unit * 0.55)])
	var tips: Array[Vector2] = []
	for index in points:
		var x := -unit + 2.0 * unit * float(index) / float(points - 1)
		var tip := at + Vector2(x, -unit * (0.75 if index % 2 == 0 else 0.45))
		tips.append(tip)
		outline.append(tip)
		if index < points - 1:
			var next_x := -unit + 2.0 * unit * float(index + 1) / float(points - 1)
			outline.append(at + Vector2((x + next_x) * 0.5, unit * 0.05))
	outline.append(at + Vector2(unit, unit * 0.55))
	UnoCardArt.fill(canvas, outline, ink)
	for tip in tips:
		canvas.draw_circle(tip, unit * 0.14, ink, true, -1.0, true)


## O boné do valete: copa redonda e a aba para um lado.
static func _cap(canvas: CanvasItem, at: Vector2, unit: float, ink: Color) -> void:
	var dome := PackedVector2Array()
	for step in 13:
		var angle := PI + PI * float(step) / 12.0
		dome.append(at + Vector2(cos(angle) * unit * 0.85, sin(angle) * unit * 0.7 + unit * 0.35))
	UnoCardArt.fill(canvas, dome, ink)
	canvas.draw_style_box(
		AppTheme.box(ink, int(unit * 0.15)),
		Rect2(at + Vector2(-unit * 0.85, unit * 0.25), Vector2(unit * 2.05, unit * 0.3))
	)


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
