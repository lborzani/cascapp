class_name RuleArt
extends Control

## Os desenhos do "Como jogar", um método por cartão.
##
## O nome no `.tres` é o do método: `truco_vira` chama `art_truco_vira`. Acrescentar
## um desenho é acrescentar um método, e o `ui_kit_probe` reclama do cartão que
## citar um que não existe.
##
## Tudo é medido a partir do meio, num palco de 180 × 80 (380 × 70 no cartão largo): a
## sobra dos lados é só fundo. Usa a arte do próprio jogo sempre que ela existe, para
## a regra mostrar a mesma carta e a mesma peça que a mesa mostra.
##
## Sem autoload, como o resto da folha.

const HEIGHT := 84.0
const WIDE_HEIGHT := 76.0

const GOOD := AppTheme.ACCENT
const BAD := AppTheme.DANGER
const INK := AppTheme.TEXT

## As cores dos times do vôlei (`VolleyMatch.TEAM_COLORS`), que puxa autoload.
const TEAM_A := Color("ff5c4a")
const TEAM_B := Color("3a7be8")
const SAND := Color("e8c98a")
const SKY := Color("5aaed0")

var art: StringName = &""
var tint := AppTheme.SURFACE_HIGH

## O meio do desenho, refeito a cada `_draw`.
var _mid := Vector2.ZERO
var _icons: Array = []


static func exists(drawing: StringName) -> bool:
	for method in (RuleArt as Script).get_script_method_list():
		if method["name"] == "art_%s" % drawing:
			return true
	return false


func _init(drawing: StringName = &"", color := AppTheme.SURFACE_HIGH, wide := false) -> void:
	art = drawing
	tint = color
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size.y = WIDE_HEIGHT if wide else HEIGHT
	resized.connect(queue_redraw)


func _draw() -> void:
	_mid = size * 0.5
	draw_rect(Rect2(Vector2.ZERO, size), tint.lerp(AppTheme.BACKGROUND, 0.72))
	if has_method("art_%s" % art):
		call("art_%s" % art)
	_round_corners()


## Os cantos de cima na cor da folha, por cima do desenho: o recorte do `Control` é
## reto, e `clip_children` custaria uma camada por cartão.
func _round_corners() -> void:
	var r := float(AppTheme.RADIUS)
	for corner: Vector2 in [Vector2.ZERO, Vector2(1, 0)]:
		var tip := corner * size
		var center := tip + (Vector2(0.5, 0.5) - corner).sign() * r
		var points := PackedVector2Array([tip])
		for step in 9:
			var angle := (tip - center).angle() + PI * 0.25 * (step / 4.0 - 1.0)
			points.append(center + Vector2.from_angle(angle) * r)
		draw_colored_polygon(points, AppTheme.SURFACE)


# --- traços comuns ---

func _at(x: float, y: float) -> Vector2:
	return _mid + Vector2(x, y)


func _word(text: String, at: Vector2, font_size: int, color := INK) -> void:
	var face := AppTheme.display(700)
	var span := face.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	draw_string(face, at + Vector2(-span.x * 0.5, font_size * 0.36), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


func _arrow(from: Vector2, to: Vector2, color := GOOD, width := 3.0) -> void:
	var way := (to - from).normalized()
	draw_line(from, to - way * width * 2.0, color, width, true)
	_arrow_head(to, way, color, width)


func _arrow_head(to: Vector2, way: Vector2, color: Color, width: float) -> void:
	var side := way.orthogonal() * width * 1.9
	UnoCardArt.fill(self, PackedVector2Array([to, to - way * width * 3.4 + side, to - way * width * 3.4 - side]), color)


## Um voo de `from` a `to` subindo `lift`, em pontos, com a seta no fim.
func _flight(from: Vector2, to: Vector2, lift: float, color := INK, head := true) -> void:
	var top := (from + to) * 0.5 - Vector2(0.0, lift * 2.0)
	var last := from
	for step in range(1, 13):
		var t := step / 13.0
		last = from.lerp(top, t).lerp(top.lerp(to, t), t)
		draw_circle(last, 1.6, color, true, -1.0, true)
	if head:
		_arrow_head(to, (to - last).normalized(), color, 2.6)


func _check(at: Vector2, r := 9.0) -> void:
	draw_circle(at, r, GOOD, true, -1.0, true)
	draw_polyline(PackedVector2Array([
		at + Vector2(-0.45, 0.02) * r, at + Vector2(-0.1, 0.38) * r, at + Vector2(0.48, -0.32) * r,
	]), AppTheme.ACCENT_INK, r * 0.26, true)


func _cross(at: Vector2, r := 9.0) -> void:
	draw_circle(at, r, BAD, true, -1.0, true)
	for side: float in [-1.0, 1.0]:
		draw_line(at + Vector2(-0.36 * side, -0.36) * r, at + Vector2(0.36 * side, 0.36) * r, INK, r * 0.26, true)


## Um botão redondo da tela do jogo, com o nome dele.
func _button(text: String, at: Vector2, r := 17.0) -> void:
	draw_circle(at, r, Color(AppTheme.BACKGROUND, 0.9), true, -1.0, true)
	draw_arc(at, r, 0.0, TAU, 32, GOOD, 2.0, true)
	_word(text, at, 9, GOOD)


# --- truco ---

func _card(suit: int, rank: String, at: Vector2, height: float, turn := 0.0, dim := false, manilha := false) -> void:
	TrucoCardArt.draw_card(
		self, TrucoRules.card(suit, TrucoRules.RANKS.find(rank)), at, height, turn, dim, 1.0,
		GOOD if manilha else Color(0, 0, 0, 0), manilha
	)


func art_truco_vira() -> void:
	_card(TrucoRules.Suit.COPAS, "3", _at(-62, 6), 50.0, -0.22)
	_card(TrucoRules.Suit.ESPADAS, "K", _at(-22, 6), 50.0, 0.22)
	_card(TrucoRules.Suit.OUROS, "A", _at(-42, 2), 50.0)
	TrucoCardArt.draw_back(self, _at(64, 0), 50.0, 0.0, 1.0, {})
	_card(TrucoRules.Suit.PAUS, "7", _at(36, 0), 50.0, -0.1)


func art_truco_order() -> void:
	var count := TrucoRules.RANKS.size()
	for index in count:
		var suit: int = [TrucoRules.Suit.ESPADAS, TrucoRules.Suit.COPAS][index % 2]
		_card(suit, TrucoRules.RANKS[index], _at((index - (count - 1) * 0.5) * 36.0, 10.0 - index * 2.2), 44.0)


func art_truco_manilha() -> void:
	_card(TrucoRules.Suit.COPAS, "7", _at(-150, 0), 56.0)
	_arrow(_at(-122, 0), _at(-92, 0))
	var suits := [TrucoRules.Suit.OUROS, TrucoRules.Suit.ESPADAS, TrucoRules.Suit.COPAS, TrucoRules.Suit.PAUS]
	for index in suits.size():
		var x := -60.0 + index * 70.0
		_card(suits[index], "Q", _at(x, 0), 56.0, 0.0, false, true)
		if index > 0:
			_word("<", _at(x - 35.0, 0), 18)


func art_truco_tricks() -> void:
	for index in 3:
		var x := (index - 1) * 58.0
		var mine := index != 1
		_card(TrucoRules.Suit.PAUS, ["3", "5", "A"][index], _at(x - 8, 5), 42.0, -0.12, not mine)
		_card(TrucoRules.Suit.OUROS, ["J", "2", "6"][index], _at(x + 9, 5), 42.0, 0.12, mine)
		if mine:
			_check(_at(x, -24))
		else:
			_cross(_at(x, -24))


func art_truco_raise() -> void:
	var steps := ["1", "3", "6", "9", "12"]
	var names := ["", "TRUCO!", "SEIS!", "NOVE!", "DOZE!"]
	for index in steps.size():
		var at := _at((index - 2) * 74.0, 12)
		var r := 15.0 + index * 1.6
		draw_circle(at, r, GOOD if index > 0 else AppTheme.SURFACE_TOP, true, -1.0, true)
		_word(steps[index], at, 17, AppTheme.ACCENT_INK if index > 0 else INK)
		_word(names[index], at - Vector2(0, 34), 12)
		if index > 0:
			_arrow(at - Vector2(74.0 - r - 2.0, 0), at - Vector2(r + 5.0, 0), INK, 2.2)


# --- vôlei ---

## A praia de lado, com a rede em `net`.
func _beach(net := 0.0) -> void:
	draw_rect(Rect2(Vector2.ZERO, size), SKY)
	draw_rect(Rect2(0, _mid.y + 26, size.x, size.y), SAND)
	if is_nan(net):
		return
	draw_line(_at(net, 30), _at(net, -16), AppTheme.BACKGROUND, 3.0)
	draw_rect(Rect2(_at(net - 3, -16), Vector2(6, 22)), Color(INK, 0.85))


## Um jogador de lado: os pés em `feet`, os braços apontados para `reach`.
func _player(feet: Vector2, team: Color, reach := Vector2(8, -2), me := false, lean := 0.0) -> void:
	if me:
		draw_set_transform(Vector2(feet.x, _mid.y + 31), 0.0, Vector2(1.0, 0.34))
		draw_arc(Vector2.ZERO, 14.0, 0.0, TAU, 28, Color("2fa84a"), 4.0, true)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var skin := Color("8a5a3a")
	var up := Vector2.UP.rotated(lean)
	var hip := feet + up * 14.0
	var neck := hip + up * 14.0
	for side: float in [-1.0, 1.0]:
		draw_line(hip, feet + up.orthogonal() * side * 5.0, skin, 4.5, true)
	draw_line(hip, neck, team, 11.0, true)
	draw_circle(hip, 5.5, team, true, -1.0, true)
	draw_circle(neck, 5.5, team, true, -1.0, true)
	draw_line(neck, neck + reach, skin, 4.0, true)
	draw_circle(neck + reach, 2.6, skin, true, -1.0, true)
	draw_circle(neck + up * 9.5, 6.5, skin, true, -1.0, true)


func _volleyball(at: Vector2, r := 7.0) -> void:
	draw_circle(at, r + 1.2, AppTheme.BACKGROUND, true, -1.0, true)
	draw_circle(at, r, Color("fff4cf"), true, -1.0, true)
	for k in 3:
		draw_arc(at + Vector2.from_angle(TAU * k / 3.0) * r, r * 0.8, TAU * k / 3.0 + 2.1, TAU * k / 3.0 + 4.1, 8, Color("e0a030"), 1.4, true)


func _landing(at: Vector2, r := 15.0) -> void:
	draw_set_transform(at, 0.0, Vector2(1.0, 0.36))
	draw_circle(Vector2.ZERO, r, Color("ff3d2e", 0.25), true, -1.0, true)
	draw_arc(Vector2.ZERO, r, 0.0, TAU, 32, Color("ff3d2e"), 4.0, true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func art_volley_serve() -> void:
	_beach(14)
	_player(_at(-58, 31), TEAM_A, Vector2(9, -12), true)
	_flight(_at(-38, -16), _at(58, 24), 22.0)
	_volleyball(_at(-44, -12))
	_landing(_at(62, 31))
	_button("BATER", _at(-20, 10))


func art_volley_landing() -> void:
	_beach(NAN)
	_landing(_at(40, 31), 20.0)
	_flight(_at(84, -34), _at(41, 20), 2.0, INK, false)
	_volleyball(_at(66, -18))
	_player(_at(-44, 31), TEAM_A, Vector2(10, 4), true, 0.22)
	_arrow(_at(-20, 14), _at(14, 14), GOOD, 4.0)


func art_volley_touches() -> void:
	_beach(66)
	_player(_at(-64, 31), TEAM_A, Vector2(10, 0), true)
	_player(_at(-8, 31), TEAM_A, Vector2(5, -12))
	_player(_at(42, 18), TEAM_A, Vector2(7, -14), true)
	_flight(_at(-50, -2), _at(-6, -14), 14.0)
	_flight(_at(2, -18), _at(44, -26), 9.0)
	_arrow(_at(58, -24), _at(92, 14), INK, 2.6)
	for index in 3:
		var at := _at([-82.0, -27.0, 24.0][index], 14.0)
		draw_circle(at, 8.0, GOOD, true, -1.0, true)
		_word(str(index + 1), at, 12, AppTheme.ACCENT_INK)


func art_volley_spike() -> void:
	_beach(18)
	_player(_at(-16, 12), TEAM_A, Vector2(10, -16), true)
	_arrow(_at(-32, 24), _at(-32, 0), GOOD, 3.4)
	_volleyball(_at(4, -32))
	_arrow(_at(14, -26), _at(66, 22), BAD, 3.6)
	_button("PULAR", _at(-68, 12))
	_button("BATER", _at(-68, -23))


func art_volley_dive() -> void:
	_beach(NAN)
	_player(_at(-36, 24), TEAM_A, Vector2(16, 1), true, 1.35)
	_volleyball(_at(26, 17))
	_landing(_at(28, 31), 13.0)
	for y: float in [8.0, 16.0, 24.0]:
		draw_line(_at(-62, y), _at(-46, y), Color(INK, 0.8), 2.0, true)
	_button("BATER", _at(66, -14))


func art_volley_block() -> void:
	_beach(0)
	_player(_at(-13, 14), TEAM_A, Vector2(5, -17), true)
	_player(_at(34, 12), TEAM_B, Vector2(-10, -15))
	_volleyball(_at(11, -30))
	_arrow(_at(-29, 26), _at(-29, 2), GOOD, 3.4)
	_button("PULAR", _at(-66, -8))


# --- tabuleiros ---

func _grid(corner: Vector2, columns: int, rows: int, cell: float, dark_first := false) -> void:
	for row in rows:
		for column in columns:
			var dark := (row + column) % 2 == (0 if dark_first else 1)
			draw_rect(
				Rect2(corner + Vector2(column, row) * cell, Vector2.ONE * cell),
				AppTheme.BOARD_DARK if dark else AppTheme.BOARD_LIGHT
			)


## O meio de uma casa da grade de [method _grid].
func _cell(corner: Vector2, column: float, row: float, cell: float) -> Vector2:
	return corner + Vector2(column + 0.5, row + 0.5) * cell


func _mark_cell(corner: Vector2, column: int, row: int, cell: float, color := GOOD) -> void:
	draw_rect(Rect2(corner + Vector2(column, row) * cell, Vector2.ONE * cell).grow(-1.0), color)


func _piece(kind: int, white: bool, at: Vector2, cell: float, opacity := 1.0) -> void:
	var side := Board.Side.WHITE if white else Board.Side.BLACK
	PieceRenderer.draw_piece(self, Board.piece(side, kind), at, cell, opacity)


## Uma peça no meio de um tabuleiro de 5 × 5, com as casas dela acesas. `limit` é
## até onde ela anda em cada direção.
func _moves(x: float, kind: int, ways: Array, limit: int) -> void:
	var cell := 14.0
	var corner := _at(x - cell * 2.5, -cell * 2.5)
	_grid(corner, 5, 5, cell)
	for way: Vector2i in ways:
		for step in range(1, limit + 1):
			var to := Vector2i(2, 2) + way * step
			if Rect2i(0, 0, 5, 5).has_point(to):
				_mark_cell(corner, to.x, to.y, cell)
	_piece(kind, true, _cell(corner, 2, 2, cell), cell * 1.8)


const STRAIGHT := [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]
const DIAGONAL := [Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]
const JUMPS := [
	Vector2i(1, 2), Vector2i(2, 1), Vector2i(-1, 2), Vector2i(-2, 1),
	Vector2i(1, -2), Vector2i(2, -1), Vector2i(-1, -2), Vector2i(-2, -1),
]


func art_chess_lines() -> void:
	_moves(-120, Board.Kind.ROOK, STRAIGHT, 4)
	_moves(0, Board.Kind.BISHOP, DIAGONAL, 4)
	_moves(120, Board.Kind.QUEEN, STRAIGHT + DIAGONAL, 4)


func art_chess_steps() -> void:
	_moves(-120, Board.Kind.KNIGHT, JUMPS, 1)
	_moves(0, Board.Kind.KING, STRAIGHT + DIAGONAL, 1)
	# O peão: em limão por onde anda, em coral onde captura.
	var cell := 14.0
	var corner := _at(120 - cell * 2.5, -cell * 2.5)
	_grid(corner, 5, 5, cell)
	for row: int in [1, 2]:
		_mark_cell(corner, 2, row, cell)
	for column: int in [1, 3]:
		_mark_cell(corner, column, 2, cell, BAD)
	_piece(Board.Kind.PAWN, true, _cell(corner, 2, 3, cell), cell * 1.8)


func art_chess_check() -> void:
	var cell := 26.0
	var corner := _at(-cell * 3, -cell * 1.5)
	_grid(corner, 6, 3, cell)
	_mark_cell(corner, 4, 1, cell, BAD)
	_mark_cell(corner, 5, 2, cell)
	_arrow(_cell(corner, 0.6, 1, cell), _cell(corner, 3.6, 1, cell), BAD, 3.4)
	_piece(Board.Kind.ROOK, false, _cell(corner, 0, 1, cell), cell * 1.1)
	_piece(Board.Kind.KING, true, _cell(corner, 4, 1, cell), cell * 1.1)
	_arrow(_cell(corner, 4.35, 1.35, cell), _cell(corner, 5.1, 2.1, cell), AppTheme.BACKGROUND, 3.0)


func art_chess_promotion() -> void:
	var cell := 26.0
	var corner := _at(-78, -cell * 1.5)
	_grid(corner, 2, 3, cell)
	_mark_cell(corner, 0, 0, cell)
	_piece(Board.Kind.PAWN, true, _cell(corner, 0, 1, cell), cell * 1.1)
	_arrow(_cell(corner, 0, 0.55, cell), _cell(corner, 0, -0.25, cell), AppTheme.BACKGROUND, 3.0)
	_arrow(_at(-18, 0), _at(12, 0))
	_piece(Board.Kind.QUEEN, true, _at(48, 0), 58.0)


func art_chess_castle() -> void:
	var cell := 36.0
	var corner := _at(-cell * 2, -8)
	_grid(corner, 4, 1, cell)
	_piece(Board.Kind.KING, true, _cell(corner, 0, 0, cell), cell, 0.3)
	_piece(Board.Kind.ROOK, true, _cell(corner, 3, 0, cell), cell, 0.3)
	_piece(Board.Kind.ROOK, true, _cell(corner, 1, 0, cell), cell)
	_piece(Board.Kind.KING, true, _cell(corner, 2, 0, cell), cell)
	_flight(_cell(corner, 0, -0.5, cell), _cell(corner, 2, -0.5, cell), 17.0, GOOD)
	_flight(_cell(corner, 3, -0.5, cell), _cell(corner, 1, -0.5, cell), 25.0)


func art_chess_passant() -> void:
	var cell := 26.0
	var corner := _at(-cell * 2, -cell * 1.5)
	_grid(corner, 4, 3, cell)
	_mark_cell(corner, 2, 1, cell)
	_piece(Board.Kind.PAWN, false, _cell(corner, 2, 0, cell), cell, 0.35)
	_piece(Board.Kind.PAWN, false, _cell(corner, 2, 2, cell), cell)
	_piece(Board.Kind.PAWN, true, _cell(corner, 1, 2, cell), cell)
	_arrow(_cell(corner, 3, 0, cell), _cell(corner, 3, 2.2, cell), AppTheme.BACKGROUND, 2.6)
	_arrow(_cell(corner, 1.3, 1.7, cell), _cell(corner, 2, 1, cell), AppTheme.BACKGROUND, 3.0)
	_cross(_cell(corner, 2.4, 1.7, cell), 7.0)


# --- damas ---

func _man(white: bool, at: Vector2, opacity := 1.0, cell := 28.0) -> void:
	_piece(Board.Kind.MAN, white, at, cell, opacity)


func art_checkers_move() -> void:
	var corner := _at(-65, -39)
	_grid(corner, 5, 3, 26.0, true)
	for column: int in [1, 3]:
		_mark_cell(corner, column, 1, 26.0)
		_arrow(_cell(corner, 2, 2, 26.0), _cell(corner, column, 1, 26.0), AppTheme.BACKGROUND)
	_man(true, _cell(corner, 2, 2, 26.0))


func art_checkers_capture() -> void:
	var corner := _at(-65, -39)
	_grid(corner, 5, 3, 26.0, true)
	_mark_cell(corner, 3, 1, 26.0, Color(BAD, 0.55))
	_mark_cell(corner, 4, 0, 26.0)
	_man(true, _cell(corner, 2, 2, 26.0))
	_man(false, _cell(corner, 3, 1, 26.0))
	_flight(_cell(corner, 2, 1.5, 26.0), _cell(corner, 4, 0, 26.0), 12.0, AppTheme.BACKGROUND)
	_cross(_cell(corner, 3.4, 1.4, 26.0), 7.0)


func art_checkers_chain() -> void:
	var corner := _at(-65, -39)
	_grid(corner, 5, 3, 26.0, true)
	_mark_cell(corner, 2, 0, 26.0, Color(GOOD, 0.5))
	_mark_cell(corner, 4, 2, 26.0)
	_man(true, _cell(corner, 0, 2, 26.0))
	_man(false, _cell(corner, 1, 1, 26.0), 0.6)
	_man(false, _cell(corner, 3, 1, 26.0), 0.6)
	_arrow(_cell(corner, 0.3, 1.7, 26.0), _cell(corner, 2, 0, 26.0), AppTheme.BACKGROUND)
	_arrow(_cell(corner, 2, 0, 26.0), _cell(corner, 4, 2, 26.0), AppTheme.BACKGROUND)


func art_checkers_most() -> void:
	var cell := 24.0
	var corner := _at(-cell * 3.5, -cell * 1.5)
	_grid(corner, 7, 3, cell, true)
	_mark_cell(corner, 6, 2, cell)
	for at: Vector2 in [Vector2(1, 1), Vector2(3, 1), Vector2(5, 1)]:
		_man(false, _cell(corner, at.x, at.y, cell), 0.6, cell)
	_man(true, _cell(corner, 2, 2, cell), 1.0, cell)
	_arrow(_cell(corner, 1.8, 1.8, cell), _cell(corner, 0.3, 0.3, cell), Color(AppTheme.BACKGROUND, 0.5), 2.4)
	_arrow(_cell(corner, 2.2, 1.8, cell), _cell(corner, 4, 0, cell), AppTheme.BACKGROUND)
	_arrow(_cell(corner, 4, 0, cell), _cell(corner, 5.9, 1.9, cell), AppTheme.BACKGROUND)
	_cross(_cell(corner, 0, 0, cell), 8.0)
	_check(_cell(corner, 6, 0.6, cell))


func art_checkers_crown() -> void:
	var corner := _at(-78, -39)
	_grid(corner, 2, 3, 26.0, true)
	_mark_cell(corner, 0, 0, 26.0)
	_man(true, _cell(corner, 1, 1, 26.0))
	_arrow(_cell(corner, 0.8, 0.8, 26.0), _cell(corner, 0, 0, 26.0), AppTheme.BACKGROUND)
	_arrow(_at(-18, 0), _at(12, 0))
	_piece(Board.Kind.DAME, true, _at(48, 0), 58.0)


func art_checkers_dame() -> void:
	var cell := 16.0
	var corner := _at(-cell * 4, -cell * 2.5)
	_grid(corner, 8, 5, cell)
	for step: int in [3, 4]:
		_mark_cell(corner, 1 + step, 4 - step, cell)
	_piece(Board.Kind.MAN, false, _cell(corner, 3, 2, cell), cell * 1.2, 0.7)
	_arrow(_cell(corner, 1.6, 3.4, cell), _cell(corner, 5.1, -0.1, cell), AppTheme.BACKGROUND, 2.6)
	_piece(Board.Kind.DAME, true, _cell(corner, 1, 4, cell), cell * 1.5)


# --- batalha naval ---

func _sea(corner: Vector2, columns: int, rows: int, cell: float) -> void:
	for row in rows:
		for column in columns:
			draw_rect(
				Rect2(corner + Vector2(column, row) * cell, Vector2.ONE * cell),
				AppTheme.WATER if (row + column) % 2 == 0 else AppTheme.WATER_ALT
			)


## Um navio deitado, com a popa em `from` (o meio da primeira casa).
func _ship(from: Vector2, length: int, cell: float, sunk := false) -> void:
	for index in length:
		var part := "stern" if index == 0 else ("bow" if index == length - 1 else "mid")
		draw_texture_rect(
			WatersView._hull_texture(part),
			Rect2(from + Vector2(index * cell, 0) - Vector2.ONE * cell * 0.5, Vector2.ONE * cell), false,
			Color(1.0, 0.55, 0.5) if sunk else Color.WHITE
		)


func _hit(at: Vector2, r: float) -> void:
	UnoCardArt.fill(self, PackedVector2Array([
		at + Vector2(0, -r), at + Vector2(r, 0), at + Vector2(0, r), at + Vector2(-r, 0),
	]), BAD)


func _miss(at: Vector2, r: float) -> void:
	draw_arc(at, r, 0.0, TAU, 24, Color(AppTheme.SPLASH, 0.85), 2.4, true)


func art_battleship_fleet() -> void:
	var cell := 24.0
	draw_rect(Rect2(Vector2.ZERO, size), AppTheme.WATER_ALT)
	var x := -174.0
	for length: int in [4, 3, 3, 2]:
		_ship(_at(x + cell * 0.5, -8), length, cell)
		_word(str(length), _at(x + length * cell * 0.5, 20), 15, GOOD)
		x += length * cell + 20.0


func art_battleship_seas() -> void:
	var cell := 18.0
	for index in 2:
		var corner := _at(-20, -39 + index * 42)
		_sea(corner, 5, 2, cell)
		_word(["Dele", "Seu"][index], corner + Vector2(-36, cell), 15, [BAD, GOOD][index])
		if index == 0:
			_hit(_cell(corner, 1, 0, cell), 6.0)
			_miss(_cell(corner, 3, 1, cell), 5.0)
		else:
			_ship(_cell(corner, 1, 1, cell), 3, cell)
			_miss(_cell(corner, 0, 0, cell), 5.0)


func art_battleship_aim() -> void:
	var cell := 26.0
	var corner := _at(-cell * 3, -cell * 1.5)
	_sea(corner, 6, 3, cell)
	var target := _cell(corner, 2, 1, cell)
	draw_arc(target, 10.0, 0.0, TAU, 32, GOOD, 3.4, true)
	_finger(target + Vector2(1, 3))
	_word("2×", _cell(corner, 4.4, 1, cell), 22, GOOD)


func art_battleship_marks() -> void:
	var cell := 40.0
	for index in 2:
		var corner := _at(-54 + index * 68, -32)
		draw_rect(Rect2(corner, Vector2.ONE * cell), AppTheme.WATER)
		var at := corner + Vector2.ONE * cell * 0.5
		if index == 0:
			_hit(at, 12.0)
		else:
			_miss(at, 8.0)
		_word(["Acertou", "Água"][index], at + Vector2(0, 32), 13)


func art_battleship_sunk() -> void:
	var cell := 28.0
	var corner := _at(-cell * 3, -cell * 1.5)
	_sea(corner, 6, 3, cell)
	_ship(_cell(corner, 1, 1, cell), 4, cell, true)
	for column in 4:
		_hit(_cell(corner, 1 + column, 1, cell), 6.0)


## O dedo que toca: a ponta fica em `tip`.
func _finger(tip: Vector2) -> void:
	var way := Vector2(0.35, 1.0).normalized()
	for layer in 2:
		var grow := 2.0 if layer == 0 else 0.0
		var color := AppTheme.BACKGROUND if layer == 0 else INK
		draw_circle(tip, 4.5 + grow, color, true, -1.0, true)
		draw_line(tip, tip + way * 20.0, color, 9.0 + grow * 2.0, true)
		draw_circle(tip + way * 24.0 + Vector2(3, 0), 9.5 + grow, color, true, -1.0, true)


# --- dado, ludo ---

const PIPS := {
	1: [Vector2.ZERO], 2: [Vector2(-1, -1), Vector2(1, 1)], 3: [Vector2(-1, -1), Vector2.ZERO, Vector2(1, 1)],
	4: [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)],
	5: [Vector2(-1, -1), Vector2(1, -1), Vector2.ZERO, Vector2(-1, 1), Vector2(1, 1)],
	6: [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 0), Vector2(1, 0), Vector2(-1, 1), Vector2(1, 1)],
}


func _die(value: int, at: Vector2, side := 34.0) -> void:
	draw_style_box(
		AppTheme.box(AppTheme.PAPER, int(side * 0.22)), Rect2(at - Vector2.ONE * side * 0.5, Vector2.ONE * side)
	)
	for pip: Vector2 in PIPS[value]:
		draw_circle(at + pip * side * 0.26, side * 0.09, AppTheme.PAPER_INK, true, -1.0, true)


## A ficha do Ludo: o disco da cor com a peça do assento dentro.
func _token(seat: int, at: Vector2, r := 11.0, opacity := 1.0) -> void:
	draw_circle(at, r + 1.6, Color(AppTheme.BACKGROUND, opacity), true, -1.0, true)
	draw_circle(at, r, Color(LudoView.COLORS[seat], opacity), true, -1.0, true)
	PieceRenderer.draw_piece(
		self, Board.piece(Board.Side.WHITE, LudoView.TOKEN_KINDS[seat]), at, r * 1.7, opacity, 1.0, false, AppTheme.BACKGROUND
	)


## Uma fila de casas da trilha a partir de `from`, com as cores de `paint` por índice.
func _track(from: Vector2, count: int, cell: float, paint := {}) -> void:
	for index in count:
		draw_style_box(
			AppTheme.box(paint.get(index, AppTheme.PAPER), 4),
			Rect2(from + Vector2(index * cell, 0) - Vector2.ONE * (cell * 0.5 - 1.0), Vector2.ONE * (cell - 2.0))
		)


func _yard(seat: int, at: Vector2, side := 60.0) -> void:
	draw_style_box(AppTheme.box(LudoView.COLORS[seat], 10), Rect2(at - Vector2.ONE * side * 0.5, Vector2.ONE * side))
	draw_style_box(AppTheme.box(AppTheme.PAPER, 6), Rect2(at - Vector2.ONE * side * 0.36, Vector2.ONE * side * 0.72))


func art_ludo_exit() -> void:
	_yard(0, _at(-12, 0))
	for spot: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1)]:
		_token(0, _at(-12, 0) + spot * 10.5, 7.5)
	_die(6, _at(-66, 0))
	_arrow(_at(22, 0), _at(46, 0))
	_track(_at(66, 0), 1, 32.0, {0: LudoView.COLORS[0]})
	_token(0, _at(66, 0))


func art_ludo_again() -> void:
	_die(6, _at(-42, 4), 42.0)
	_flight(_at(-34, -22), _at(38, -20), 12.0, GOOD)
	_die(3, _at(42, 4), 42.0)


func art_ludo_walk() -> void:
	_die(3, _at(-70, -20), 30.0)
	_track(_at(-65, 22), 6, 26.0)
	_token(1, _at(-39, 20), 10.0, 0.4)
	for hop in 3:
		_flight(_at(-39 + hop * 26, 8), _at(-13 + hop * 26, 8), 9.0, GOOD, hop == 2)
	_token(1, _at(39, 20), 10.0)


func art_ludo_capture() -> void:
	_track(_at(-72, 18), 4, 30.0)
	_token(0, _at(-42, 16))
	_arrow(_at(-26, 16), _at(-8, 16), AppTheme.BACKGROUND)
	_token(3, _at(12, 16))
	_yard(3, _at(66, -6), 46.0)
	_flight(_at(14, 0), _at(56, -10), 13.0, BAD)


func art_ludo_safe() -> void:
	_track(_at(-51, 0), 4, 34.0, {0: LudoView.COLORS[2]})
	UnoCardArt.fill(self, PackedVector2Array([_at(17, -9), _at(26, 0), _at(17, 9), _at(8, 0)]), Color(0, 0, 0, 0.3))
	_token(0, _at(-56, -4), 9.0)
	_token(3, _at(-46, 5), 9.0)
	_check(_at(-51, -28))
	_check(_at(17, -28))


func art_ludo_home() -> void:
	var red: Color = LudoView.COLORS[0]
	_track(_at(-70, 0), 5, 25.0, {0: red, 1: red, 2: red, 3: red, 4: red})
	for seat in 4:
		var way: Vector2 = LudoView.GOAL_SIDE[seat]
		UnoCardArt.fill(self, PackedVector2Array([
			_at(74, 0), _at(74, 0) + (way + way.orthogonal()) * 30.0, _at(74, 0) + (way - way.orthogonal()) * 30.0,
		]), LudoView.COLORS[seat])
	_token(0, _at(-20, 0), 10.0)
	_flight(_at(-20, -13), _at(56, -10), 11.0, GOOD)


# --- metrópole ---

const PLAYER := Color("ffc229")
const RIVAL := Color("39c6ff")


func _deed(at: Vector2, color: Color, tall := 58.0) -> void:
	var box := Rect2(at - Vector2(tall * 0.36, tall * 0.5), Vector2(tall * 0.72, tall))
	draw_style_box(AppTheme.box(AppTheme.PAPER, 5), box)
	draw_rect(Rect2(box.position + Vector2(3, 3), Vector2(box.size.x - 6, tall * 0.26)), color)
	for line in 3:
		var y := box.position.y + tall * (0.45 + line * 0.15)
		draw_line(Vector2(box.position.x + 7, y), Vector2(box.end.x - 7, y), Color(AppTheme.PAPER_INK, 0.3), 2.0)


func _money(text: String, at: Vector2, color := AppTheme.SUCCESS) -> void:
	var wide := 16.0 + text.length() * 8.5
	draw_style_box(AppTheme.box(color, 6), Rect2(at - Vector2(wide * 0.5, 11), Vector2(wide, 22)))
	_word(text, at, 14, AppTheme.ACCENT_INK)


func _pawn(at: Vector2, color: Color) -> void:
	UnoCardArt.fill(self, PackedVector2Array([
		at + Vector2(-4, -8), at + Vector2(4, -8), at + Vector2(10, 14), at + Vector2(-10, 14),
	]), color)
	draw_circle(at + Vector2(0, -12), 8.0, color, true, -1.0, true)


func _house(at: Vector2, color: Color, side := 16.0) -> void:
	draw_rect(Rect2(at - Vector2(side * 0.5, side * 0.2), Vector2(side, side * 0.7)), color)
	UnoCardArt.fill(self, PackedVector2Array([
		at + Vector2(-side * 0.65, -side * 0.18), at + Vector2(0, -side * 0.7), at + Vector2(side * 0.65, -side * 0.18),
	]), color.lightened(0.15))


func _street(group: int) -> Color:
	return MonopolyBoard.GROUP_COLORS[group]


func art_monopoly_buy() -> void:
	_pawn(_at(-62, 6), PLAYER)
	_money("M 60", _at(-18, -16))
	_arrow(_at(-40, 8), _at(8, 8))
	_deed(_at(46, 0), _street(MonopolyBoard.Group.ORANGE))
	_check(_at(68, -26))


func art_monopoly_rent() -> void:
	_pawn(_at(-62, 6), PLAYER)
	_arrow(_at(-40, 8), _at(8, 8), BAD)
	_money("M", _at(-18, -14), Color("ff8fa3"))
	_deed(_at(38, 0), _street(MonopolyBoard.Group.RED))
	_pawn(_at(66, 12), RIVAL)


func art_monopoly_group() -> void:
	for index in 3:
		_deed(_at(-60 + index * 40, 0), _street(MonopolyBoard.Group.PINK), 50.0)
	_word("×2", _at(64, 0), 26, GOOD)


func art_monopoly_build() -> void:
	for index in 4:
		_house(_at(-72 + index * 22, 4), Color("59d36b"))
	_arrow(_at(16, 2), _at(38, 2))
	_house(_at(62, 6), Color("ff5c4a"), 32.0)


func art_monopoly_doubles() -> void:
	_die(4, _at(-66, 0), 32.0)
	_die(4, _at(-30, 0), 32.0)
	_arrow(_at(-8, 0), _at(16, 0))
	_word("3ª", _at(32, 0), 17, BAD)
	_bars(_at(66, 0), 40.0)


## A cela: o fundo escuro e as grades.
func _bars(at: Vector2, side: float, inmate := Color(0, 0, 0, 0)) -> void:
	var box := Rect2(at - Vector2.ONE * side * 0.5, Vector2.ONE * side)
	draw_style_box(AppTheme.box(Color(AppTheme.BACKGROUND, 0.75), 4, Color("c9c4e0"), 3), box)
	if inmate.a > 0.0:
		_pawn(at + Vector2(0, 4), inmate)
	for index in 3:
		var x := box.position.x + side * (index + 1) * 0.25
		draw_line(Vector2(x, box.position.y), Vector2(x, box.end.y), Color("c9c4e0"), 3.0)


func art_monopoly_go() -> void:
	draw_style_box(AppTheme.box(Color("cfe0b4"), 6), Rect2(_at(-26, -30), Vector2(52, 60)))
	_word("PARTIDA", _at(0, -16), 10, AppTheme.PAPER_INK)
	_arrow(_at(16, 8), _at(-18, 8), Color("c04a3e"), 5.0)
	_pawn(_at(-60, 6), PLAYER)
	_money("+200", _at(60, 0))


func art_monopoly_jail() -> void:
	_bars(_at(-52, 0), 56.0, PLAYER)
	_money("M 50", _at(4, 0))
	_die(2, _at(48, 0), 26.0)
	_die(2, _at(78, 0), 26.0)


func art_monopoly_pot() -> void:
	for index in 7:
		var at := _at([6, 30, 54, 18, 42, 26, 38][index], [22, 24, 22, 10, 11, -2, -12][index])
		draw_circle(at + Vector2(0, 2), 12.0, Color("b98412"), true, -1.0, true)
		draw_circle(at, 12.0, Color("ffd25a"), true, -1.0, true)
		_word("M", at, 12, Color("7a5407"))
	_pawn(_at(-64, 8), PLAYER)
	_arrow(_at(-12, 8), _at(-44, 8))


# --- uno ---

func _uno(color: int, value: int, at: Vector2, height := 52.0, turn := 0.0, dim := false) -> void:
	UnoCardArt.draw_card(self, UnoRules.card(color, value), at, height, turn, dim)


func art_uno_match() -> void:
	_uno(UnoRules.CardColor.RED, 5, _at(-66, 0), 58.0)
	_arrow(_at(-42, 0), _at(-24, 0))
	var cards := [[UnoRules.CardColor.RED, 9], [UnoRules.CardColor.BLUE, 5], [UnoRules.CardColor.GREEN, 2]]
	for index in 3:
		var at := _at(index * 36, 6)
		_uno(cards[index][0], cards[index][1], at, 46.0, 0.0, index == 2)
		if index < 2:
			_check(at + Vector2(0, -30), 8.0)
		else:
			_cross(at + Vector2(0, -30), 8.0)


func art_uno_wild() -> void:
	_uno(UnoRules.CardColor.WILD, UnoRules.WILD, _at(-40, 0), 62.0)
	_arrow(_at(-12, 0), _at(10, 0))
	for index in 4:
		draw_circle(_at(32 + (index % 2) * 28, -14 + (index / 2) * 28), 11.0, UnoCardArt.COLORS[index], true, -1.0, true)


func art_uno_actions() -> void:
	var cards := [
		[UnoRules.CardColor.RED, UnoRules.SKIP, "Pula"],
		[UnoRules.CardColor.GREEN, UnoRules.REVERSE, "Inverte"],
		[UnoRules.CardColor.BLUE, UnoRules.DRAW_TWO, "Compra 2"],
		[UnoRules.CardColor.WILD, UnoRules.WILD_FOUR, "Compra 4"],
	]
	for index in cards.size():
		var x := (index - 1.5) * 88.0
		_uno(cards[index][0], cards[index][1], _at(x, -10), 48.0)
		_word(cards[index][2], _at(x, 27), 13)


func art_uno_draw() -> void:
	for index in 3:
		UnoCardArt.draw_back(self, _at(-46 - index * 3, 2 - index * 3), 54.0)
	_arrow(_at(-22, 0), _at(12, 0))
	_uno(UnoRules.CardColor.YELLOW, 3, _at(42, 0), 54.0, 0.08)


func art_uno_shout() -> void:
	_uno(UnoRules.CardColor.BLUE, 8, _at(-60, 4), 52.0, -0.16)
	_uno(UnoRules.CardColor.GREEN, 1, _at(-34, 4), 52.0, 0.16)
	draw_style_box(AppTheme.box(BAD, 20), Rect2(_at(6, -20), Vector2(76, 40)))
	_word("UNO!", _at(44, 0), 22, INK)


func art_uno_stack() -> void:
	_uno(UnoRules.CardColor.RED, UnoRules.DRAW_TWO, _at(-62, 0), 54.0, -0.08)
	_uno(UnoRules.CardColor.GREEN, UnoRules.DRAW_TWO, _at(-32, 0), 54.0, 0.0)
	_uno(UnoRules.CardColor.BLUE, UnoRules.DRAW_TWO, _at(-2, 0), 54.0, 0.08)
	_arrow(_at(24, 0), _at(44, 0), BAD)
	_word("+6", _at(66, 0), 26, BAD)


func art_uno_doubt() -> void:
	_uno(UnoRules.CardColor.WILD, UnoRules.WILD_FOUR, _at(-46, 0), 60.0, -0.08)
	_word("?", _at(0, 0), 46, GOOD)
	UnoCardArt.draw_back(self, _at(38, 4), 48.0, -0.12)
	UnoCardArt.draw_back(self, _at(58, 4), 48.0, 0.12)


# --- sinuca ---

const FELT := Color("1f7a4f")
const WOOD := Color("6b3f22")


## O pano, com a tabela em cima e uma caçapa em `pocket`.
func _felt(pocket := Vector2.INF) -> void:
	draw_rect(Rect2(Vector2.ZERO, size), FELT)
	draw_rect(Rect2(0, 0, size.x, 8), WOOD)
	if pocket != Vector2.INF:
		draw_circle(pocket, 13.0, Color("0b0918"), true, -1.0, true)


func _ball(at: Vector2, color: Color, text := "", r := 9.0) -> void:
	draw_circle(at + Vector2(1, 2), r, Color(0, 0, 0, 0.35), true, -1.0, true)
	draw_circle(at, r, color, true, -1.0, true)
	if text.is_empty():
		draw_circle(at + Vector2(-0.35, -0.4) * r, r * 0.24, Color(1, 1, 1, 0.6), true, -1.0, true)
		return
	draw_circle(at, r * 0.62, AppTheme.PAPER, true, -1.0, true)
	_word(text, at, int(r * 1.15), AppTheme.PAPER_INK)


func _cue(tip: Vector2, way: Vector2) -> void:
	draw_line(tip, tip - way * 60.0, Color("d9a866"), 5.0, true)
	draw_line(tip, tip - way * 6.0, AppTheme.PAPER, 5.0, true)


func _mine() -> Color:
	return PoolRules.GROUP_COLORS[0]


func _theirs() -> Color:
	return PoolRules.GROUP_COLORS[1]


const WHITE_BALL := Color("f2eae0")


func art_pool_setup() -> void:
	_felt()
	for index in 5:
		_ball(_at(-56 + index * 28, -20), _theirs())
		_ball(_at(-56 + index * 28, 26), _mine())
	draw_arc(_at(0, 26), 13.0, 0.0, TAU, 28, GOOD, 2.6, true)
	_word("Suas", _at(0, 4), 12, GOOD)


func art_pool_shoot() -> void:
	_felt()
	# A faixa do taco, à direita como na tela: puxa para baixo e empurra para cima.
	var strip := Rect2(_at(50, -28), Vector2(30, 68))
	draw_style_box(AppTheme.box(AppTheme.BACKGROUND, 9), strip)
	_ball(_at(65, -17), WHITE_BALL, "", 8.0)
	draw_line(_at(65, 2), _at(65, 36), Color("d9a866"), 5.0, true)
	_arrow(_at(38, -20), _at(38, 14), INK, 2.4)
	_arrow(_at(24, 34), _at(24, -12))
	var way := Vector2(1.0, -0.35).normalized()
	_ball(_at(-52, 14), WHITE_BALL)
	for step in 6:
		draw_circle(_at(-52, 14) + way * (17.0 + step * 9.0), 1.7, GOOD, true, -1.0, true)


func art_pool_first() -> void:
	_felt()
	_ball(_at(-50, 10), _mine())
	_arrow(_at(-36, 6), _at(18, -10))
	_ball(_at(32, -14), _theirs())
	_check(_at(52, -22), 8.0)
	_arrow(_at(-37, 14), _at(16, 24), Color(BAD, 0.9), 2.4)
	_ball(_at(30, 26), _mine())
	_cross(_at(50, 26), 8.0)


func art_pool_pot() -> void:
	_felt(_at(62, -30))
	_ball(_at(-56, 22), _mine())
	_arrow(_at(-43, 17), _at(-8, 2), INK, 2.4)
	_ball(_at(6, -4), _theirs())
	_arrow(_at(18, -9), _at(52, -25))
	_word("+1 vez", _at(44, 18), 15, GOOD)


func art_pool_own() -> void:
	_felt(_at(62, -30))
	_ball(_at(16, -8), _mine())
	_arrow(_at(27, -13), _at(52, -25), BAD)
	_ball(_at(-50, 20), _mine())
	_cross(_at(18, 14), 9.0)


func art_pool_white() -> void:
	_felt()
	_cue(_at(-62, 8), Vector2.RIGHT)
	_ball(_at(-50, 8), WHITE_BALL)
	# O triângulo, com a 8 no meio.
	var numbers := [1, 9, 2, 3, 8, 10]
	var at := 0
	for row in 3:
		for slot in row + 1:
			PoolBall.draw_number(self, _at(4 + row * 22, 6 + (slot - row * 0.5) * 25), 11.0, numbers[at])
			at += 1


func art_pool_groups() -> void:
	_felt()
	for index in 3:
		PoolBall.draw_number(self, _at(-66 + index * 24, -8), 11.0, index + 1)
		PoolBall.draw_number(self, _at(18 + index * 24, -8), 11.0, index + 9)
	_word("lisas", _at(-42, 24), 14, GOOD)
	_word("listradas", _at(42, 24), 14, INK)


func art_pool_eight() -> void:
	_felt(_at(56, -28))
	draw_arc(_at(56, -28), 17.0, 0.0, TAU, 32, GOOD, 3.0, true)
	PoolBall.draw_number(self, _at(-30, 18), 14.0, 8)
	_arrow(_at(-12, 9), _at(38, -18))


func art_pool_foul() -> void:
	_felt(_at(-52, -30))
	_ball(_at(-20, 16), WHITE_BALL)
	_arrow(_at(-26, 6), _at(-44, -20), BAD)
	_ball(_at(38, -2), WHITE_BALL, "", 12.0)
	draw_arc(_at(38, -2), 18.0, 0.0, TAU, 32, GOOD, 2.6, true)
	_word("na mão do outro", _at(34, 30), 12)


func art_pool_spin() -> void:
	_felt()
	var at := _at(-44, 4)
	draw_circle(at, 28.0, AppTheme.PAPER, true, -1.0, true)
	for way: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		draw_circle(at + way * 16.0, 4.0, Color(BAD, 1.0 if way == Vector2.DOWN else 0.35), true, -1.0, true)
	_ball(_at(66, 4), WHITE_BALL, "", 11.0)
	_ball(_at(30, 4), WHITE_BALL, "", 9.0)
	_flight(_at(62, -8), _at(20, -6), 10.0, GOOD)


# --- boliche ---

const LANE := Color("d9a866")


## A pista em perspectiva, com os pinos no fundo.
func _lane(pins := true) -> void:
	UnoCardArt.fill(self, PackedVector2Array([_at(-22, -30), _at(22, -30), _at(56, 42), _at(-56, 42)]), LANE)
	for index in 3:
		var x := (index - 1) * 0.5
		draw_line(_at(x * 22, -30), _at(x * 56, 42), Color(0, 0, 0, 0.12), 1.5, true)
	if pins:
		for x: float in [-15.0, -5.0, 5.0, 15.0]:
			_pin(_at(x, -26), 8.0)


func _pin(at: Vector2, r: float) -> void:
	draw_circle(at + Vector2(0, r * 0.55), r * 0.52, AppTheme.PAPER, true, -1.0, true)
	draw_circle(at + Vector2(0, -r * 0.55), r * 0.36, AppTheme.PAPER, true, -1.0, true)
	draw_line(at + Vector2(0, -r * 0.4), at + Vector2(0, r * 0.3), AppTheme.PAPER, r * 0.5)
	draw_line(at + Vector2(-r * 0.26, -r * 0.18), at + Vector2(r * 0.26, -r * 0.18), Color("ff5c4a"), r * 0.18)


func _bowl(at: Vector2, r := 13.0) -> void:
	draw_circle(at, r, Color("4f8bff"), true, -1.0, true)
	for spot: Vector2 in [Vector2(-0.3, -0.35), Vector2(0.1, -0.45), Vector2(-0.05, -0.02)]:
		draw_circle(at + spot * r, r * 0.13, AppTheme.BACKGROUND, true, -1.0, true)


## A barra de baixo da tela do boliche.
func _bar(at: Vector2, wide: float) -> Rect2:
	var bar := Rect2(at - Vector2(wide * 0.5, 7), Vector2(wide, 14))
	draw_style_box(AppTheme.box(AppTheme.BACKGROUND, 10), bar.grow(3.0))
	return bar


func art_bowling_place() -> void:
	_lane()
	_bowl(_at(0, 24))
	_arrow(_at(-18, 24), _at(-46, 24), AppTheme.BACKGROUND, 3.6)
	_arrow(_at(18, 24), _at(46, 24), AppTheme.BACKGROUND, 3.6)


func art_bowling_aim() -> void:
	_lane()
	_bowl(_at(-14, 28), 11.0)
	_arrow(_at(-11, 15), _at(6, -18), Color("3d7a10"), 3.6)
	_finger(_at(10, 2))


func art_bowling_spin() -> void:
	_lane()
	_bowl(_at(22, 26), 11.0)
	var line := PackedVector2Array()
	for step in 17:
		var t := step / 16.0
		line.append(_at(22, 14).lerp(_at(30, -14), t).lerp(_at(30, -14).lerp(_at(2, -20), t), t))
	draw_polyline(line, Color("3d7a10"), 3.6, true)
	_arrow_head(_at(0, -21), Vector2(-1.0, -0.2).normalized(), Color("3d7a10"), 3.6)


func art_bowling_power() -> void:
	var bar := _bar(_at(0, -16), 140.0)
	draw_style_box(AppTheme.box(GOOD, 7), Rect2(bar.position, Vector2(94, 14)))
	_arrow(_at(14, 4), _at(52, 4), INK, 2.4)
	_arrow(_at(-14, 4), _at(-52, 4), INK, 2.4)
	draw_circle(_at(0, 24), 14.0, GOOD, true, -1.0, true)
	_finger(_at(2, 20))


func art_bowling_release() -> void:
	var bar := _bar(_at(0, 12), 150.0)
	draw_rect(Rect2(bar.get_center() - Vector2(24, 7), Vector2(48, 14)), Color(GOOD, 0.35))
	draw_rect(Rect2(bar.get_center() - Vector2(9, 7), Vector2(18, 14)), AppTheme.SUCCESS)
	draw_line(_at(2, 0), _at(2, 24), AppTheme.PAPER, 4.0, true)
	_bowl(_at(0, -22), 12.0)
	_flight(_at(-20, -18), _at(-62, -22), -7.0, INK)
	_flight(_at(20, -18), _at(62, -22), -7.0, INK)


func art_bowling_score() -> void:
	for index in 2:
		var at := _at(-42 + index * 84, 0)
		draw_style_box(AppTheme.box(AppTheme.PAPER, 6), Rect2(at - Vector2(32, 30), Vector2(64, 60)))
		draw_style_box(AppTheme.box(AppTheme.GAME_COLORS["bowling"], 4), Rect2(at + Vector2(4, -26), Vector2(24, 24)))
		_word(["X", "/"][index], at + Vector2(16, -14), 19, INK)
		if index == 1:
			_word("7", at + Vector2(-14, -14), 19, AppTheme.PAPER_INK)
		_word(["10 + 2 bolas", "10 + 1 bola"][index], at + Vector2(0, 16), 10, AppTheme.PAPER_INK)


# --- kart ---

const ROAD := Color("4a4a5c")
const SPARKS := [Color("4fc3ff"), Color("ff9b2f")]


func _road() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("4f9a57"))
	draw_rect(Rect2(0, _mid.y - 32, size.x, 64), ROAD)
	for index in int(size.x / 14.0) + 1:
		var color := Color("ff5c4a") if index % 2 == 0 else INK
		for y: float in [-35.0, 31.0]:
			draw_rect(Rect2(index * 14.0, _mid.y + y, 14.0, 4.0), color)


## Um kart visto de cima, com o bico para `turn`.
func _kart(at: Vector2, color: Color, turn := 0.0, scale_by := 1.0) -> void:
	draw_set_transform(at, turn, Vector2.ONE * scale_by)
	for x: float in [-9.0, 9.0]:
		for y: float in [-8.0, 8.0]:
			draw_rect(Rect2(x - 4, y - 2.5, 8, 5), AppTheme.BACKGROUND)
	draw_style_box(AppTheme.box(color, 5), Rect2(-14, -6.5, 28, 13))
	draw_circle(Vector2(-3, 0), 5.0, INK, true, -1.0, true)
	draw_circle(Vector2(-2, 0), 3.4, AppTheme.BACKGROUND, true, -1.0, true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _pedal(up: bool, at: Vector2) -> void:
	draw_circle(at, 17.0, Color(AppTheme.BACKGROUND, 0.9), true, -1.0, true)
	draw_arc(at, 17.0, 0.0, TAU, 32, GOOD, 2.0, true)
	var way := Vector2.UP if up else Vector2.DOWN
	UnoCardArt.fill(self, PackedVector2Array([at + way * 8.0, at - way * 6.0 + Vector2(8, 0), at - way * 6.0 - Vector2(8, 0)]), GOOD)


func art_kart_start() -> void:
	_road()
	for index in 6:
		var mine := index == 5
		var color: Color = GOOD if mine else [Color("ff5c4a"), Color("39c6ff"), Color("ffc229"), Color("9b7bff"), Color("f7a8c4")][index]
		_kart(_at(34 - (index / 2) * 40, -13 + (index % 2) * 26), color)
	for index in 6:
		draw_rect(Rect2(_at(60 + (index % 2) * 5, -30 + index * 10), Vector2(5, 10)), INK)
	draw_arc(_at(-46, 13), 20.0, 0.0, TAU, 32, GOOD, 2.4, true)


func art_kart_drive() -> void:
	var at := _at(-48, 0)
	draw_arc(at, 26.0, 0.0, TAU, 40, INK, 7.0, true)
	for index in 3:
		draw_line(at, at + Vector2.from_angle(PI * 0.5 + TAU * index / 3.0 - 0.4) * 24.0, INK, 5.0, true)
	draw_circle(at + Vector2.from_angle(-PI * 0.5 - 0.4) * 26.0, 5.0, Color("ffd25a"), true, -1.0, true)
	draw_circle(at, 7.0, INK, true, -1.0, true)
	_pedal(false, _at(26, 8))
	_pedal(true, _at(68, -4))


func _spray(at: Vector2, away: Vector2, color: Color) -> void:
	for index in 7:
		var way := away.rotated((index - 3) * 0.16)
		draw_circle(at + way * (7.0 + (index * 5) % 13), 2.4 - (index % 3) * 0.4, color, true, -1.0, true)


func art_kart_drift() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("4f9a57"))
	draw_arc(_at(-20, 74), 80.0, -PI, 0.0, 48, INK, 62.0, true)
	draw_arc(_at(-20, 74), 80.0, -PI, 0.0, 48, ROAD, 54.0, true)
	var at := _at(12, 2)
	_spray(at + Vector2(-14, -10), Vector2(-1.0, -0.35), SPARKS[0])
	_spray(at + Vector2(-16, 6), Vector2(-1.0, 0.1), SPARKS[0])
	_kart(at, GOOD, 0.95, 1.25)
	_button("DRIFT", _at(68, -18))


func art_kart_turbo() -> void:
	_road()
	for index in 2:
		var at := _at(24, -14 + index * 28)
		var reach := 26.0 + index * 24.0
		UnoCardArt.fill(self, PackedVector2Array([
			at + Vector2(-13, -5), at + Vector2(-13, 5), at + Vector2(-13 - reach, 0),
		]), SPARKS[index])
		_kart(at, GOOD)
		_arrow(at + Vector2(20, 0), at + Vector2(38 + index * 10, 0), INK, 2.4)


func art_kart_items() -> void:
	_road()
	_kart(_at(-66, 0), GOOD)
	_arrow(_at(-48, 0), _at(-36, 0), INK, 2.4)
	draw_style_box(AppTheme.box(Color("ffd25a"), 5), Rect2(_at(-32, -12), Vector2(24, 24)))
	_word("?", _at(-20, 0), 17, AppTheme.BACKGROUND)
	# Guardados aqui: o desenho não segura a textura, e solta ela sai branca.
	_icons = KartItems.NAMES.map(func(item: String) -> Texture2D: return load(KartPad.ICONS % item))
	for index in _icons.size():
		draw_texture_rect(_icons[index], Rect2(_at(-2 + index % 4 * 21, -23 + index / 4 * 24), Vector2(22, 22)), false)


func art_kart_track() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("4f9a57"))
	for layer in 2:
		var box := StyleBoxFlat.new()
		box.draw_center = false
		box.set_corner_radius_all(32)
		box.border_color = [INK, ROAD][layer]
		box.set_border_width_all([20, 16][layer])
		draw_style_box(box, Rect2(_at(-72, -36), Vector2(144, 72)).grow(-2.0 * layer))
	_kart(_at(-40, 26), GOOD, PI)
	_flight(_at(-44, 14), _at(-44, -14), 0.0, BAD)
	_cross(_at(-26, 0), 8.0)


func art_kart_podium() -> void:
	var medals := [Color("c9d1e0"), Color("ffd25a"), Color("d98b3a")]
	for index in 3:
		var tall: float = [26.0, 38.0, 18.0][index]
		var x := (index - 1) * 42.0
		draw_style_box(AppTheme.box(medals[index], 4), Rect2(_at(x - 20, 40 - tall), Vector2(40, tall + 6)))
		_word(["2", "1", "3"][index], _at(x, 40 - tall * 0.5), 17, AppTheme.BACKGROUND)
		for coin in [2, 3, 1][index]:
			var at := _at(x, 32 - tall - coin * 6)
			draw_circle(at + Vector2(0, 2), 8.0, Color("b98412"), true, -1.0, true)
			draw_circle(at, 8.0, Color("ffd25a"), true, -1.0, true)
