class_name ChatBody
extends VBoxContainer

## O miolo da conversa da partida: as reações, as frases prontas, o campo de texto
## e o histórico. Mora em dois lugares, com a mesma lógica de mandar:
##
## - **Na gaveta** (`ChatPanel`, celular): o campo em cima e a mensagem mais nova
##   colada nele. O teclado do celular sobe de baixo e cobriria um campo no rodapé.
##   Mandar fecha a gaveta (`sent`): é uma reação no meio da jogada.
## - **Na coluna da partida** (`MatchAside`, tela larga, `inline`): a conversa como
##   num mensageiro de computador — o histórico em cima, da mais antiga para a mais
##   nova, e o campo no pé. Não há teclado virtual a fugir, e a coluna fica aberta:
##   o campo continua com o foco depois de mandar, para a próxima.

## A mensagem saiu (o relay aceitou e a espera entre duas mensagens não barrou).
signal sent

const EMOTE_SIZE := 40.0
const EMOTE_FONT := 24

## Na coluna da tela larga, e não na gaveta. Decide a ordem; ver o comentário da
## classe. Definir antes de entrar na árvore.
var inline := false
## Reações por fileira.
var emote_columns := 4

var _rows: VBoxContainer = null
var _scroll: ScrollContainer = null
var _input: LineEdit = null
## O que fica desligado durante a espera entre duas mensagens.
var _senders: Array[BaseButton] = []
var _ready_to_send := true


func _ready() -> void:
	add_theme_constant_override("separation", AppTheme.SPACE_M)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", AppTheme.SPACE_S)
	_scroll.add_child(_rows)
	if inline:
		_rows.alignment = BoxContainer.ALIGNMENT_END
		add_child(_scroll)
		add_child(_emotes(emote_columns))
		add_child(_phrases())
		add_child(_text_row())
	else:
		add_child(_emotes(emote_columns))
		add_child(_phrases())
		add_child(_text_row())
		add_child(_scroll)
	for entry: Dictionary in Net.chat.entries:
		_add_row(entry)
	Net.chat_received.connect(_add_row)
	_refresh_senders()


## A espera acaba sozinha, e a conexão cai e volta sem avisar: olhar a cada quadro
## é mais curto que ligar dois sinais e um temporizador.
func _process(_delta: float) -> void:
	_refresh_senders()


## Põe o cursor no campo, para escrever sem clicar nele (Enter na partida).
func focus_input() -> void:
	if _input != null:
		_input.grab_focus()


## Larga o campo (a aba de conversa saiu de vista).
func release_input() -> void:
	if _input != null and _input.has_focus():
		_input.release_focus()


func _refresh_senders() -> void:
	var can := Net.connected and Net.chat.can_send(Time.get_ticks_msec())
	if can == _ready_to_send:
		return
	_ready_to_send = can
	for button in _senders:
		button.disabled = not can


## Grade e não fluxo: o fluxo deixava sete numa linha e uma sozinha na outra.
func _emotes(columns: int) -> Control:
	var grid := GridContainer.new()
	grid.columns = columns
	grid.add_theme_constant_override("h_separation", AppTheme.SPACE_XS)
	grid.add_theme_constant_override("v_separation", AppTheme.SPACE_XS)
	for index in ChatLog.EMOTES.size():
		var button := Button.new()
		button.text = ChatLog.EMOTES[index]
		# O quadrado sem folga dos botões da barra: com a folga do botão comum,
		# as oito não cabem numa fileira nem na gaveta deitada.
		MatchBar.frame_button(button)
		button.focus_mode = FOCUS_NONE
		button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
		button.custom_minimum_size = Vector2(EMOTE_SIZE, EMOTE_SIZE)
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", EMOTE_FONT)
		button.pressed.connect(_send.bind(Net.send_emote.bind(index)))
		_senders.append(button)
		grid.add_child(button)
	return grid


func _phrases() -> Control:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", AppTheme.SPACE_XS)
	flow.add_theme_constant_override("v_separation", AppTheme.SPACE_XS)
	for index in ChatLog.PHRASES.size():
		var button := Button.new()
		button.text = ChatLog.PHRASES[index]
		button.theme_type_variation = &"GhostButton"
		button.focus_mode = FOCUS_NONE
		button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
		button.custom_minimum_size.y = 36
		button.add_theme_font_size_override("font_size", AppTheme.SIZE_BODY_S)
		button.pressed.connect(_send.bind(Net.send_phrase.bind(index)))
		_senders.append(button)
		flow.add_child(button)
	return flow


func _text_row() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", AppTheme.SPACE_S)
	_input = LineEdit.new()
	_input.max_length = ChatLog.TEXT_LIMIT
	_input.placeholder_text = "Mensagem"
	_input.size_flags_horizontal = SIZE_EXPAND_FILL
	_input.add_theme_font_size_override("font_size", AppTheme.SIZE_BODY)
	_input.text_submitted.connect(func(_text: String) -> void: _send_text())
	# Esc com o cursor no campo larga o campo, e não sai da partida: quem aperta
	# Esc digitando quer parar de digitar. O segundo Esc já chega ao `Nav`.
	_input.gui_input.connect(func(event: InputEvent) -> void:
		if event.is_action_pressed(&"ui_cancel"):
			_input.release_focus()
			_input.accept_event()
	)
	row.add_child(_input)
	var send := Button.new()
	send.text = "Enviar"
	send.theme_type_variation = &"PrimaryButton"
	send.focus_mode = FOCUS_NONE
	send.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	send.custom_minimum_size = Vector2(0, 44)
	send.pressed.connect(_send_text)
	_senders.append(send)
	row.add_child(send)
	return row


func _send_text() -> void:
	if _send(Net.send_text.bind(_input.text)):
		_input.clear()
		if inline:
			_input.grab_focus()


## Avisa só quando a mensagem saiu: na espera ou com o campo vazio, o texto
## digitado não se perde.
func _send(say: Callable) -> bool:
	if not say.call():
		return false
	sent.emit()
	return true


## Uma linha por mensagem: quem disse, e o que disse. `Label` puro, e nunca
## `RichTextLabel`: o texto vem de outro aparelho, e um `[url]` ou um `[img]`
## dentro dele não pode virar marcação.
func _add_row(entry: Dictionary) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", AppTheme.SPACE_S)
	var who := Label.new()
	who.text = ChatPanel.speaker(entry)
	who.add_theme_font_override("font", AppTheme.font(700))
	who.add_theme_font_size_override("font_size", AppTheme.SIZE_BODY_S)
	who.add_theme_color_override("font_color", AppTheme.TEXT_DIM)
	row.add_child(who)
	var said := Label.new()
	said.text = str(entry["text"])
	said.size_flags_horizontal = SIZE_EXPAND_FILL
	said.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if int(entry["kind"]) == ChatLog.Kind.EMOTE:
		said.add_theme_font_size_override("font_size", EMOTE_FONT)
	row.add_child(said)
	_rows.add_child(row)
	if inline:
		# A mais nova embaixo, colada no campo, e a rolagem desce até ela.
		_follow_last.call_deferred()
	else:
		# A mais nova em cima, colada no campo de onde as mensagens saem.
		_rows.move_child(row, 0)


func _follow_last() -> void:
	await get_tree().process_frame
	if is_instance_valid(_scroll):
		_scroll.scroll_vertical = int(_scroll.get_v_scroll_bar().max_value)
