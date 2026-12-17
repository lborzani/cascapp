class_name MatchAside
extends MarginContainer

## A coluna da direita da partida de xadrez e damas na tela larga: os lances e o
## que encerra a partida.
##
## No celular o tabuleiro ocupa a largura toda e o que sobra vai embaixo dele, em
## faixas: os lances numa linha só (`MoveStrip`, que corta o começo da partida
## quando não cabe) e "Propor empate · Desistir". No computador a largura sobra e
## a altura falta: o tabuleiro fica no meio com a altura toda, e as faixas viram
## esta coluna — onde a partida inteira cabe em lista, uma volta por linha, como
## numa súmula.
##
## A fileira de encerrar é a da partida (`_end_row` de `match.gd`), trazida para
## cá por `hold_end_row`: as mesmas opções e o mesmo toque duplo de confirmar.

const WIDTH := 340.0
const PAD := 20.0

var moves: MoveList = null
var _scroll: ScrollContainer = null
var _column: VBoxContainer = null


func _init() -> void:
	custom_minimum_size.x = WIDTH
	size_flags_vertical = SIZE_EXPAND_FILL
	add_theme_constant_override("margin_left", int(PAD))
	add_theme_constant_override("margin_right", int(PAD))
	add_theme_constant_override("margin_top", 12)
	add_theme_constant_override("margin_bottom", 16)

	_column = VBoxContainer.new()
	_column.add_theme_constant_override("separation", AppTheme.SPACE_M)
	add_child(_column)
	var title := Label.new()
	title.text = "Lances"
	title.add_theme_font_override("font", AppTheme.display(600))
	title.add_theme_font_size_override("font_size", AppTheme.SIZE_DISPLAY_M + 2)
	_column.add_child(title)

	var card := PanelContainer.new()
	card.size_flags_vertical = SIZE_EXPAND_FILL
	var box := AppTheme.box(AppTheme.SURFACE, AppTheme.RADIUS_LARGE)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		box.set_content_margin(side, 6)
	card.add_theme_stylebox_override("panel", box)
	_column.add_child(card)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	card.add_child(_scroll)
	moves = MoveList.new()
	moves.size_flags_horizontal = SIZE_EXPAND_FILL
	moves.changed.connect(_follow_last)
	_scroll.add_child(moves)


## A linha fina à esquerda que separa a coluna do tabuleiro.
func _draw() -> void:
	draw_rect(Rect2(0.0, 0.0, 1.0, size.y), AppTheme.LINE_SOFT)


## Põe a fileira de encerrar a partida no pé da coluna.
func hold_end_row(row: Control) -> void:
	row.reparent(_column, false)
	_column.move_child(row, -1)


## Com a lista maior que a caixa, o lance novo aparece: a rolagem desce até ele.
func _follow_last() -> void:
	await get_tree().process_frame
	if is_instance_valid(_scroll):
		_scroll.scroll_vertical = int(_scroll.get_v_scroll_bar().max_value)


## Os lances em súmula: o número da volta, o lance das brancas e o das pretas, uma
## volta por linha. O último lance tem fundo — coral se deu xeque, como na faixa
## do celular —, e o símbolo do veredito vem colado no lance, na cor dele.
class MoveList:
	extends Control

	signal changed

	const ROW := 36.0
	const NUMBER := 44.0
	const FONT_SIZE := 15
	const SIDE_PAD := 10.0

	var moves := PackedStringArray():
		set(value):
			var grew := value.size() != moves.size()
			moves = value
			custom_minimum_size.y = maxf(ROW, ceilf(moves.size() / 2.0) * ROW)
			queue_redraw()
			if grew:
				changed.emit()
	var verdicts := {}:
		set(value):
			verdicts = value
			queue_redraw()
	var check := false:
		set(value):
			check = value
			queue_redraw()

	func _init() -> void:
		custom_minimum_size.y = ROW
		mouse_filter = Control.MOUSE_FILTER_PASS

	func _draw() -> void:
		var face := AppTheme.mono(600)
		if moves.is_empty():
			draw_string(
				AppTheme.font(800), Vector2(SIDE_PAD, ROW * 0.5 + 5.0), "Nenhum lance ainda",
				HORIZONTAL_ALIGNMENT_LEFT, size.x - SIDE_PAD * 2.0, FONT_SIZE - 1, AppTheme.TEXT_DIM
			)
			return
		var column := (size.x - SIDE_PAD * 2.0 - NUMBER) * 0.5
		for turn in ceili(moves.size() / 2.0):
			var top := turn * ROW
			if turn % 2 == 1:
				draw_rect(Rect2(0.0, top, size.x, ROW), Color(AppTheme.TEXT, 0.03))
			var baseline := top + ROW * 0.5 + 5.0
			draw_string(
				face, Vector2(SIDE_PAD, baseline), "%d." % (turn + 1),
				HORIZONTAL_ALIGNMENT_LEFT, NUMBER, FONT_SIZE, AppTheme.TEXT_DIM
			)
			for half in 2:
				var index := turn * 2 + half
				if index >= moves.size():
					break
				_draw_move(face, index, Vector2(SIDE_PAD + NUMBER + column * half, top), column)

	func _draw_move(face: Font, index: int, at: Vector2, width: float) -> void:
		var text := moves[index]
		var symbol: String = GameReview.SYMBOL[verdicts[index]] if verdicts.has(index) else ""
		var text_width := face.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
		var symbol_width := 0.0
		if not symbol.is_empty():
			symbol_width = 2.0 + face.get_string_size(symbol, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
		var ink := AppTheme.TEXT
		var last := index == moves.size() - 1
		var x := at.x
		if last:
			var fill := AppTheme.DANGER if check else AppTheme.ACCENT
			draw_style_box(
				AppTheme.box(fill, 8),
				Rect2(x - 4.0, at.y + ROW * 0.5 - 13.0, minf(text_width + symbol_width + 16.0, width), 26.0)
			)
			x += 4.0
			ink = AppTheme.ACCENT_INK
		var baseline := at.y + ROW * 0.5 + 5.0
		draw_string(face, Vector2(x, baseline), text, HORIZONTAL_ALIGNMENT_LEFT, width - 8.0, FONT_SIZE, ink)
		if not symbol.is_empty():
			var tint: Color = ink if last else ReviewPanel.VERDICT_COLOR[verdicts[index]]
			draw_string(
				face, Vector2(x + text_width + 2.0, baseline), symbol,
				HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, tint
			)
