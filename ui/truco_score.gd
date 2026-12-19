class_name TrucoScore
extends Control

## A faixa de cima da mesa: a vira, o placar, quanto a mão vale e as vazas.
##
## Tudo o que muda **por mão** e não por carta mora aqui, fora do feltro: a vira e
## a manilha valem a mão inteira, e a mesa embaixo fica só com o que está sendo
## jogado agora.

const HEIGHT := 70.0

var state: MatchState = null:
	set(value):
		state = value
		queue_redraw()

## O time de quem olha. O placar é sempre "Nós" à esquerda.
var local_team := 0:
	set(value):
		local_team = value
		queue_redraw()

## Mano a mano diz "Você" e "Ele"; em duplas, "Nós" e "Eles".
var duo := false:
	set(value):
		duo = value
		queue_redraw()


func _init() -> void:
	custom_minimum_size = Vector2(0, HEIGHT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func _draw() -> void:
	draw_style_box(AppTheme.box(AppTheme.SURFACE, 16), Rect2(Vector2.ZERO, size))
	if state == null:
		return
	var mid := size.y * 0.5

	# A vira, e o que ela faz.
	var vira := TrucoRules.vira_of(state)
	var card_height := size.y - 14.0
	var card_x := 10.0 + TrucoCardArt.width_for(card_height) * 0.5
	if vira >= 0:
		TrucoCardArt.draw_card(self, vira, Vector2(card_x, mid), card_height)
	var text_x := card_x + TrucoCardArt.width_for(card_height) * 0.5 + 8.0
	var small := AppTheme.font(700)
	draw_string(small, Vector2(text_x, mid - 6.0), "Vira", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, AppTheme.TEXT_DIM)
	var manilha := TrucoRules.manilha_of(state)
	if manilha >= 0:
		draw_string(
			AppTheme.font(800), Vector2(text_x, mid + 14.0), "Manilha %s" % TrucoRules.RANKS[manilha],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 14, AppTheme.ACCENT
		)

	# O placar no meio.
	var ours := TrucoRules.score_of(state, local_team)
	var theirs := TrucoRules.score_of(state, 1 - local_team)
	var big := AppTheme.display(900)
	var score_text := "%d × %d" % [ours, theirs]
	var score_size := 28
	var width := big.get_string_size(score_text, HORIZONTAL_ALIGNMENT_LEFT, -1, score_size).x
	var center_x := size.x * 0.55
	draw_string(
		big, Vector2(center_x - width * 0.5, mid + 4.0), score_text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, score_size, AppTheme.TEXT
	)
	var names := "Nós · Eles" if duo else "Você · Ele"
	var names_width := small.get_string_size(names, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	draw_string(
		small, Vector2(center_x - names_width * 0.5, mid + 22.0), names,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 12, AppTheme.TEXT_DIM
	)

	# Quanto vale, e as três vazas.
	var value := TrucoRules.value_of(state)
	var worth := "Vale %d" % value
	var pill_font := AppTheme.font(800)
	var pill_width := pill_font.get_string_size(worth, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + 20.0
	var right := size.x - 10.0
	var pill := Rect2(right - pill_width, mid - 26.0, pill_width, 24.0)
	draw_style_box(AppTheme.box(AppTheme.DANGER if value > 1 else AppTheme.SURFACE_HIGH, 12), pill)
	draw_string(
		pill_font, Vector2(pill.position.x + 10.0, pill.position.y + 17.0), worth,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 14, AppTheme.ACCENT_INK if value > 1 else AppTheme.TEXT
	)
	var rounds := TrucoRules.rounds_of(state)
	for index in 3:
		var dot := Vector2(right - pill_width + 10.0 + index * ((pill_width - 20.0) * 0.5), mid + 16.0)
		var color := AppTheme.SURFACE_TOP
		if index < rounds.size():
			var result := rounds[index]
			if result == TrucoRules.TIE:
				color = AppTheme.TEXT_DIM
			elif result == local_team:
				color = AppTheme.ACCENT
			else:
				color = AppTheme.DANGER
		draw_circle(dot, 6.0, color, true, -1.0, true)
