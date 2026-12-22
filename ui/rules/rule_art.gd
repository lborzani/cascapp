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
