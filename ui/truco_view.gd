class_name TrucoView
extends Control

## A mesa do truco: as mãos dos outros de costas, a vaza no meio, e os gritos.
##
## O jogador local fica sempre embaixo. Com dois, o adversário fica em frente;
## com quatro, o parceiro fica em frente e os adversários dos lados — como numa
## mesa de verdade, e é isso que deixa ler as duplas sem legenda.
##
## Cada carta da vaza fica no lado de quem a jogou, entre ele e o meio. É a mesma
## leitura da mesa de bar: olhando a carta, sabe-se de quem ela é.
##
## ## A vaza que acabou de fechar
##
## Quando a última carta de uma vaza cai, as regras já limparam a mesa. A cena
## pede para a vista **congelar** a vaza fechada (`frozen`) por um instante, com a
## carta que levou destacada — sem isso a quarta carta sumiria no mesmo quadro em
## que é jogada, e ninguém veria quem levou.

## Quanto uma carta leva para chegar da mão à mesa.
const FLIGHT := 0.28
## Quanto um grito fica na tela.
const SHOUT_TIME := 1.3
const MAX_BACKS := 3

var state: MatchState = null:
	set(value):
		state = value
		_track()
		queue_redraw()

var local_seat := 0:
	set(value):
		local_seat = value
		queue_redraw()

## A vaza fechada que a cena quer mostrar no lugar da mesa, ou vazio.
var frozen := PackedInt32Array():
	set(value):
		frozen = value
		_track()
		queue_redraw()
var frozen_winner := -1

## Assento cuja mão aparece de frente (o parceiro, na mão de onze), ou -1.
var reveal_seat := -1:
	set(value):
		reveal_seat = value
		queue_redraw()

var hint := "":
	set(value):
		hint = value
		queue_redraw()
var hint_lit := false:
	set(value):
		hint_lit = value
		queue_redraw()

## O baralho da loja de cada assento, para o verso das mãos dos outros.
var seat_decks := {}

var _card_height := 0.0
## A última carta vista em cada assento, e quando ela chegou.
var _seen := PackedInt32Array()
var _arrived := {}
var _shouts: Array[Dictionary] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	set_process(false)


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


## Anota as cartas que apareceram na mesa desde o último desenho, para elas
## voarem da mão de quem jogou.
func _track() -> void:
	if state == null:
		return
	var shown := _shown_table()
	if _seen.size() != shown.size():
		_seen = shown.duplicate()
		return
	for seat in shown.size():
		if shown[seat] >= 0 and _seen[seat] != shown[seat]:
			_arrived[seat] = _now()
			set_process(true)
	_seen = shown.duplicate()


func _process(_delta: float) -> void:
	var now := _now()
	var busy := false
	for seat in _arrived:
		if now - float(_arrived[seat]) < FLIGHT:
			busy = true
	var alive: Array[Dictionary] = []
	for shout_entry in _shouts:
		if now - float(shout_entry["at"]) < SHOUT_TIME:
			alive.append(shout_entry)
	_shouts = alive
	busy = busy or not _shouts.is_empty()
	queue_redraw()
	if not busy:
		set_process(false)


## Um grito ("TRUCO!", "SEIS!", "CORRO!") ao lado de quem gritou.
func shout(seat: int, text: String, hot := true) -> void:
	_shouts.append({"seat": seat, "text": text, "at": _now(), "hot": hot})
	set_process(true)


func _shown_table() -> PackedInt32Array:
	if not frozen.is_empty():
		return frozen
	return TrucoRules.table_of(state) if state != null else PackedInt32Array()


# --- geometria ----------------------------------------------------------------


func _count() -> int:
	return TrucoRules.seats_of(state) if state != null else 2


## Posição relativa do assento: 0 embaixo, e depois no sentido do jogo.
func _place(seat: int) -> int:
	var count := _count()
	var steps := posmod(seat - local_seat, count)
	if count == 2:
		return 0 if steps == 0 else 2
	return steps


## Para que lado da mesa o assento fica: baixo, direita, cima, esquerda.
static func _direction(place: int) -> Vector2:
	return [Vector2(0, 1), Vector2(1, 0), Vector2(0, -1), Vector2(-1, 0)][place]


func _center() -> Vector2:
	return Vector2(size.x * 0.5, size.y * 0.5)


func _layout() -> void:
	_card_height = minf(size.y * 0.25, size.x * 0.21 / TrucoCardArt.ASPECT)


func card_height() -> float:
	_layout()
	return _card_height


func _back_height() -> float:
	return _card_height * 0.72


## Onde a carta de um assento pousa na vaza.
func _slot(seat: int) -> Vector2:
	var place := _place(seat)
	var direction := _direction(place)
	if place == 0 or place == 2:
		return _center() + direction * _card_height * 0.66
	return _center() + direction * TrucoCardArt.width_for(_card_height) * 1.15


## Onde fica a mão de um assento (a dos outros, de costas).
func _hand_center(seat: int) -> Vector2:
	var back := _back_height()
	match _place(seat):
		0:
			return Vector2(size.x * 0.5, size.y + _card_height)
		1:
			return Vector2(size.x - back * 0.55, _center().y)
		2:
			return Vector2(size.x * 0.5, back * 0.62)
		_:
			return Vector2(back * 0.55, _center().y)


## O meio da mão de um assento, em coordenadas globais. Para os gritos e o chat.
func seat_point(seat: int) -> Vector2:
	_layout()
	return get_global_transform() * _hand_center(seat)


## Onde a etiqueta de nome de um assento fica, dado o tamanho dela.
func seat_tag_spot(seat: int, tag: Vector2) -> Vector2:
	_layout()
	var hand := _hand_center(seat)
	var back := _back_height()
	match _place(seat):
		# Os dos lados embaixo da mão, e o de frente ao lado dela: assim os três
		# nunca disputam o mesmo canto de cima.
		1:
			return Vector2(size.x - tag.x - 4.0, hand.y + back * 1.2)
		2:
			return Vector2(hand.x - back * 1.05 - tag.x, hand.y - tag.y * 0.5)
		3:
			return Vector2(4.0, hand.y + back * 1.2)
	return Vector2(-1000, -1000)


# --- desenho ------------------------------------------------------------------


func _draw() -> void:
	_layout()
	if state == null:
		return
	_draw_felt()
	for seat in _count():
		if seat != local_seat:
			_draw_hand(seat)
	_draw_table()
	_draw_hint()
	_draw_shouts()


func _draw_felt() -> void:
	var center := _center()
	var half := Vector2(size.x * 0.44, size.y * 0.40)
	draw_set_transform(center, 0.0, Vector2(half.x / half.y, 1.0))
	draw_circle(Vector2.ZERO, half.y, AppTheme.SURFACE, true, -1.0, true)
	draw_arc(Vector2.ZERO, half.y, 0.0, TAU, 64, AppTheme.SURFACE_HIGH, 3.0, true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_hand(seat: int) -> void:
	var hand := TrucoRules.hand_of(state, seat)
	var place := _place(seat)
	var center := _hand_center(seat)
	var rotation := 0.0 if place == 2 else PI * 0.5
	var along := Vector2(1, 0) if place == 2 else Vector2(0, 1)
	var count := mini(hand.size(), MAX_BACKS)
	var skin: Dictionary = seat_decks.get(seat, {})
	if seat == reveal_seat:
		var height := _card_height * 0.82
		var step := TrucoCardArt.width_for(height) * 0.8
		for index in hand.size():
			var offset := (index - (hand.size() - 1) * 0.5) * step
			TrucoCardArt.draw_card(
				self, hand[index], center + Vector2(offset, height * 0.2), height, 0.0, false, 1.0,
				Color(0, 0, 0, 0), TrucoRules.is_manilha(state, hand[index])
			)
		return
	var back := _back_height()
	var step := TrucoCardArt.width_for(back) * 0.42
	for index in count:
		var offset := (index - (count - 1) * 0.5) * step
		var tilt := (index - (count - 1) * 0.5) * 0.12
		TrucoCardArt.draw_back(self, center + along * offset, back, rotation + tilt, 1.0, skin)


func _draw_table() -> void:
	var shown := _shown_table()
	var now := _now()
	var leader := TrucoRules.leader_of(state)
	# Na ordem em que se jogou: a última carta fica por cima.
	for step in shown.size():
		var seat := (leader + step) % shown.size()
		var code := shown[seat]
		if code < 0:
			continue
		var target := _slot(seat)
		var at := target
		var height := _card_height
		var rotation := (float(posmod(seat * 7 + code, 9)) - 4.0) * 0.025
		if _arrived.has(seat):
			var t := clampf((now - float(_arrived[seat])) / FLIGHT, 0.0, 1.0)
			var eased := 1.0 - pow(1.0 - t, 3.0)
			at = _hand_center(seat).lerp(target, eased)
			rotation *= eased
		var won := not frozen.is_empty() and seat == frozen_winner
		var lost := not frozen.is_empty() and frozen_winner >= 0 and seat != frozen_winner
		TrucoCardArt.draw_card(
			self, code, at, height, rotation, lost, 1.0,
			AppTheme.ACCENT if won else Color(0, 0, 0, 0), TrucoRules.is_manilha(state, code)
		)


func _draw_hint() -> void:
	if hint.is_empty():
		return
	var font := AppTheme.font(800)
	var font_size := 14
	var width := font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 28.0
	var middle := Vector2(size.x * 0.5, size.y - 16.0)
	var rect := Rect2(middle - Vector2(width * 0.5, 14.0), Vector2(width, 28.0))
	draw_style_box(AppTheme.box(AppTheme.ACCENT if hint_lit else AppTheme.SURFACE_HIGH, 14), rect)
	draw_string(
		font, Vector2(rect.position.x + 14.0, middle.y + 5.0), hint,
		HORIZONTAL_ALIGNMENT_LEFT, -1, font_size,
		AppTheme.ACCENT_INK if hint_lit else AppTheme.TEXT_DIM
	)


func _draw_shouts() -> void:
	var now := _now()
	var font := AppTheme.display(900)
	for entry in _shouts:
		var t := (now - float(entry["at"])) / SHOUT_TIME
		var seat: int = entry["seat"]
		var text: String = entry["text"]
		var anchor := _hand_center(seat)
		if _place(seat) == 0:
			anchor = Vector2(size.x * 0.5, size.y - _card_height * 0.5)
		anchor = anchor.lerp(_center(), 0.45)
		var pop := minf(t * 6.0, 1.0)
		var fade := 1.0 - clampf((t - 0.75) / 0.25, 0.0, 1.0)
		var font_size := int(30.0 * (0.7 + 0.3 * pop))
		var measure := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		var rect := Rect2(anchor - measure * 0.5 - Vector2(16, 6), measure + Vector2(32, 12))
		var fill: Color = AppTheme.DANGER if entry["hot"] else AppTheme.SURFACE_TOP
		draw_style_box(AppTheme.box(Color(fill, fade), int(rect.size.y * 0.5)), rect)
		draw_string(
			font, Vector2(rect.position.x + 16.0, anchor.y + measure.y * 0.3), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, font_size,
			Color(AppTheme.ACCENT_INK if entry["hot"] else AppTheme.TEXT, fade)
		)
