class_name ChatPanel
extends Control

## A conversa da partida: a gaveta do balão da barra.
##
## Entra pela direita, como a gaveta de regras, e deixa a mesa à vista atrás dela.
## Em cima ficam as reações e as frases prontas, que são o que se usa no meio de
## uma jogada; embaixo delas, o campo de texto; e por último o histórico, da mais
## nova para a mais antiga.
##
## O campo mora **em cima**, e não no rodapé como nos aplicativos de mensagem: o
## teclado do celular sobe de baixo e cobriria um campo no rodapé. Em cima ele não
## cobre nada, e a gaveta não precisa medir o teclado de cada aparelho.
##
## O miolo (reações, frases, campo e histórico) é o `ChatBody`, o mesmo da coluna
## da partida na tela larga.
##
## Mandar fecha a gaveta. Isto é uma reação no meio de uma partida, não uma
## conversa: quem reagiu quer voltar à mesa, e a própria mensagem aparece no aviso
## embaixo da barra (ver `ChatButton`).
##
## Quem assiste fala também, como plateia: o nome dele sai com "(plateia)", para
## ninguém confundir quem torce com quem joga.

signal closed

const SLIDE := 0.22
const MAX_WIDTH := 340.0
## Deitada a tela é baixa e larga: mais largura põe as reações numa fileira só, e
## a altura que sobra vai para o histórico.
const MAX_WIDTH_LANDSCAPE := 460.0
const WIDTH_RATIO := 0.86

## O miolo da conversa.
var body: ChatBody = null
var _slider: Control = null


static func open(host: Node) -> ChatPanel:
	var panel := ChatPanel.new()
	host.add_child(panel)
	return panel


## Quem disse: "Você", o nome que o assento deu, "Jogador N" ou alguém da plateia.
static func speaker(entry: Dictionary) -> String:
	if entry.get("mine", false):
		return "Você"
	var seat := int(entry["seat"])
	if seat == ChatLog.AUDIENCE:
		var watcher := str(entry.get("name", ""))
		return "Plateia" if watcher.is_empty() else "%s (plateia)" % watcher
	var known := Net.name_of(seat)
	return known if not known.is_empty() else "Jogador %d" % (seat + 1)


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP
	z_index = 90
	add_to_group(&"back_layer")
	var screen := get_viewport_rect().size
	var width := minf(MAX_WIDTH_LANDSCAPE if screen.x > screen.y else MAX_WIDTH, screen.x * WIDTH_RATIO)

	var scrim := ColorRect.new()
	scrim.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	scrim.color = Color(AppTheme.SCRIM, 0.35)
	# Tocar fora fecha ao soltar: arrastar pelo fundo não fecha a conversa.
	var scrim_press := Tap.Press.new()
	scrim.gui_input.connect(func(event: InputEvent) -> void:
		if scrim_press.feed(event):
			dismiss()
	)
	add_child(scrim)

	# Quem anda é o suporte de tela cheia, e não o painel ancorado: escrever
	# `position` num `Control` ancorado reescreve os offsets (ver `FriendsDrawer`).
	_slider = Control.new()
	_slider.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_slider.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_slider)

	var panel := PanelContainer.new()
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -width
	var style := AppTheme.box(AppTheme.SURFACE, 0)
	style.border_width_left = 2
	style.border_color = AppTheme.LINE_SOFT
	style.content_margin_left = AppTheme.SPACE_L
	style.content_margin_right = AppTheme.SPACE_L
	style.content_margin_top = AppTheme.SPACE_M
	style.content_margin_bottom = AppTheme.SPACE_M
	panel.add_theme_stylebox_override("panel", style)
	_slider.add_child(panel)

	var safe := SafeAreaMargin.new()
	panel.add_child(safe)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", AppTheme.SPACE_M)
	safe.add_child(column)

	var header := HBoxContainer.new()
	var title := Label.new()
	title.theme_type_variation = &"SectionHeader"
	title.text = "Conversa"
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(title)
	var close_button := IconButton.new()
	close_button.kind = IconButton.Kind.CLOSE
	close_button.pressed.connect(dismiss)
	header.add_child(close_button)
	column.add_child(header)

	body = ChatBody.new()
	body.emote_columns = 8 if screen.x > screen.y else 4
	body.size_flags_vertical = SIZE_EXPAND_FILL
	body.sent.connect(dismiss)
	column.add_child(body)

	_slider.position.x = width
	modulate.a = 0.0
	var slide := create_tween().set_parallel()
	slide.tween_property(self, "modulate:a", 1.0, SLIDE * 0.6)
	slide.tween_property(_slider, "position:x", 0.0, SLIDE).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func dismiss() -> void:
	if is_queued_for_deletion():
		return
	remove_from_group(&"back_layer")
	closed.emit()
	queue_free()
