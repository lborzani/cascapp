class_name ReportSheet
extends BottomSheet

## A folha do relato de erro: o que aconteceu, com as palavras do jogador, e o que
## vai junto. O vídeo e o log são guardados ao abrir (`MatchReport.begin`).
##
## Começa perto do topo e com o campo em cima: o teclado do celular sobe de baixo e
## cobriria um campo no rodapé (ver `ChatPanel`).

const THANKS_TIME := 1.8

var input: LineEdit = null
var send: Button = null
var _hint: Label = null
var _title: Label = null
## A chave do rascunho; vazia enquanto o vídeo está sendo fechado.
var _draft := ""
var _sent := false


func _init() -> void:
	# O `_init` da `BottomSheet` monta a folha; o de quem herda não o chama sozinho.
	super()
	top = 0.08
	max_width = 480.0
	z_index = 90

	_title = Label.new()
	_title.theme_type_variation = &"Title"
	_title.text = "Algo deu errado?"
	body.add_child(_title)

	input = LineEdit.new()
	input.placeholder_text = "O que aconteceu? (opcional)"
	input.max_length = MatchReport.MESSAGE_MAX
	input.custom_minimum_size.y = 52
	input.text_submitted.connect(func(_text: String) -> void: _submit())
	body.add_child(input)

	send = Button.new()
	send.theme_type_variation = &"PrimaryButton"
	send.custom_minimum_size.y = 52
	send.text = "Enviar relato"
	send.focus_mode = FOCUS_NONE
	send.disabled = true
	send.pressed.connect(_submit)
	body.add_child(send)

	_hint = Label.new()
	_hint.theme_type_variation = &"Hint"
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.text = "Vai junto: o modelo do celular, o registro técnico do app e, no Android, um vídeo dos últimos 2 minutos da partida. O vídeo mostra só o jogo, incluindo o que aparecer do chat."
	body.add_child(_hint)

	closed.connect(_on_closed)


func _ready() -> void:
	super()
	add_to_group(&"back_layer")
	var key := await MatchReport.begin()
	if not is_open():
		MatchReport.discard(key)
		return
	_draft = key
	send.disabled = false


## O gesto de voltar (`Nav.go_back`).
func dismiss() -> void:
	close()


func _submit() -> void:
	if _draft.is_empty() or _sent:
		return
	_sent = true
	MatchReport.commit(_draft, input.text)
	input.release_focus()
	input.visible = false
	send.visible = false
	_title.text = "Obrigado!"
	_hint.text = "O relato segue sozinho, mesmo que a internet caia. Pode continuar jogando."
	var timer := create_tween()
	timer.tween_interval(THANKS_TIME)
	timer.tween_callback(close)


func _on_closed() -> void:
	remove_from_group(&"back_layer")
	if not _sent and not _draft.is_empty():
		MatchReport.discard(_draft)
