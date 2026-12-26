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
## Pela rede a coluna tem também a conversa (`hold_chat`): duas abas, "Lances" e
## "Chat", no lugar do título. O chat aqui é o mesmo da gaveta do celular
## (`ChatBody`), aberto ao lado da mesa em vez de por cima dela; com a aba de
## lances à vista, o que chega conta na aba ("Chat · 2").
##
## A fileira de encerrar é a da partida (`_end_row` de `match.gd`), trazida para
## cá por `hold_end_row`: as mesmas opções e o mesmo toque duplo de confirmar.

const WIDTH := 340.0
const PAD := 20.0

## Tocar num lance da lista: a tela vai até a posição depois dele (`ply` lances).
signal move_picked(ply: int)

const TAB_MOVES := 0
const TAB_CHAT := 1

var moves: MoveList = null
## A conversa, quando a partida é pela rede (`hold_chat`).
var chat: ChatBody = null
var _scroll: ScrollContainer = null
var _column: VBoxContainer = null
var _title: Label = null
var _card: PanelContainer = null
var _chat_card: PanelContainer = null
var _tabs: SegmentedControl = null
## "Olhando o lance 2" enquanto a tela mostra uma posição passada.
var _viewing_hint: Label = null
## Mensagens que chegaram com a aba de lances à vista.
var _unread := 0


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
	_title = Label.new()
	_title.text = "Lances"
	_title.add_theme_font_override("font", AppTheme.display(600))
	_title.add_theme_font_size_override("font_size", AppTheme.SIZE_DISPLAY_M + 2)
	_column.add_child(_title)

	_card = _make_card(6)
	_column.add_child(_card)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_card.add_child(_scroll)
	moves = MoveList.new()
	moves.size_flags_horizontal = SIZE_EXPAND_FILL
	moves.changed.connect(_follow_last)
	moves.picked.connect(func(ply: int) -> void: move_picked.emit(ply))
	_scroll.add_child(moves)

	_viewing_hint = Label.new()
	_viewing_hint.visible = false
	_viewing_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_viewing_hint.add_theme_font_size_override("font_size", AppTheme.SIZE_BODY_S)
	_viewing_hint.add_theme_color_override("font_color", AppTheme.TEXT_DIM)
	_column.add_child(_viewing_hint)


## A posição que a tela mostra: quantos lances até ela, ou -1 na de agora.
func show_viewing(ply: int) -> void:
	moves.viewing = ply
	_viewing_hint.visible = ply >= 0
	if ply == 0:
		_viewing_hint.text = "Olhando o começo · End volta"
	elif ply > 0 and ply <= moves.moves.size():
		# Como na súmula: "2. Cf3" para as brancas, "2… Cc6" para as pretas.
		var turn := ceili(ply / 2.0)
		var mark := "." if ply % 2 == 1 else "…"
		_viewing_hint.text = "Olhando %d%s %s · End volta" % [turn, mark, moves.moves[ply - 1]]
	if ply >= 0 and chat_shown():
		show_moves()


func _make_card(margin: int) -> PanelContainer:
	var card := PanelContainer.new()
	card.size_flags_vertical = SIZE_EXPAND_FILL
	var box := AppTheme.box(AppTheme.SURFACE, AppTheme.RADIUS_LARGE)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		box.set_content_margin(side, margin)
	card.add_theme_stylebox_override("panel", box)
	return card


## Põe a conversa na coluna: as abas no lugar do título, e a aba de lances à vista.
func hold_chat() -> void:
	if chat != null:
		return
	_title.visible = false
	_tabs = SegmentedControl.new()
	_column.add_child(_tabs)
	_column.move_child(_tabs, _title.get_index())
	_tabs.selected.connect(func(index: int) -> void: show_chat(false) if index == TAB_CHAT else show_moves())
	_chat_card = _make_card(12)
	_chat_card.visible = false
	_column.add_child(_chat_card)
	_column.move_child(_chat_card, _card.get_index() + 1)
	chat = ChatBody.new()
	chat.inline = true
	_chat_card.add_child(chat)
	Net.chat_received.connect(_on_chat)
	_refresh_tabs()


## A aba de conversa, e o cursor no campo com `focus` (Enter na partida).
func show_chat(focus: bool) -> void:
	if chat == null:
		return
	_card.visible = false
	_chat_card.visible = true
	_unread = 0
	_refresh_tabs()
	if focus:
		chat.focus_input()


func show_moves() -> void:
	if chat == null:
		return
	_chat_card.visible = false
	_card.visible = true
	chat.release_input()
	_refresh_tabs()


## A conversa à vista: o `ChatButton` não conta nem avisa o que já está aqui.
func chat_shown() -> bool:
	return chat != null and _chat_card.visible


func unread() -> int:
	return _unread


func _on_chat(entry: Dictionary) -> void:
	if chat_shown() or entry.get("mine", false):
		return
	_unread += 1
	_refresh_tabs()


func _refresh_tabs() -> void:
	var label := "Chat" if _unread == 0 else "Chat · %d" % mini(_unread, 99)
	_tabs.setup(PackedStringArray(["Lances", label]), TAB_CHAT if chat_shown() else TAB_MOVES)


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
	## Tocou num lance: `ply` é quantos lances até ele, ele incluído.
	signal picked(ply: int)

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
	## A posição que a tela mostra ao andar pelos lances: quantos lances até ela,
	## ou -1 na de agora. O lance que levou a ela ganha um contorno.
	var viewing := -1:
		set(value):
			viewing = value
			queue_redraw()
	var _press := Tap.Press.new()
	var _hover := -1

	func _init() -> void:
		custom_minimum_size.y = ROW
		mouse_filter = Control.MOUSE_FILTER_PASS

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseMotion:
			var over := move_at(event.position)
			if over != _hover:
				_hover = over
				mouse_default_cursor_shape = CURSOR_POINTING_HAND if over >= 0 else CURSOR_ARROW
				queue_redraw()
			return
		if _press.feed(event):
			var index := move_at(_press.origin)
			if index >= 0:
				picked.emit(index + 1)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_EXIT and _hover >= 0:
			_hover = -1
			queue_redraw()

	## O lance (índice em `moves`) sob o ponto, ou -1.
	func move_at(point: Vector2) -> int:
		if moves.is_empty() or point.y < 0.0 or point.x < SIDE_PAD + NUMBER:
			return -1
		var column := (size.x - SIDE_PAD * 2.0 - NUMBER) * 0.5
		var half := int((point.x - SIDE_PAD - NUMBER) / column)
		if half > 1:
			return -1
		var index := int(point.y / ROW) * 2 + half
		return index if index < moves.size() else -1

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
		var pill := Rect2(x - 4.0, at.y + ROW * 0.5 - 13.0, minf(text_width + symbol_width + 16.0, width), 26.0)
		if index == viewing - 1:
			draw_style_box(AppTheme.box(Color(0, 0, 0, 0), 8, AppTheme.TEXT, 2), pill)
		elif index == _hover and not last:
			draw_style_box(AppTheme.box(AppTheme.SURFACE_HIGH, 8), pill)
		if last:
			var fill := AppTheme.DANGER if check else AppTheme.ACCENT
			draw_style_box(AppTheme.box(fill, 8), pill.grow(-2.0) if index == viewing - 1 else pill)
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
