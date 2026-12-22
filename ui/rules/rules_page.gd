class_name RulesPage
extends BottomSheet

## "Como jogar": a página inteira das regras de um jogo.
##
## Abre por cima de qualquer tela — da página do jogo, pelo botão, e da partida, pela
## gaveta de regras da mesa — e lê tudo de um [GameRulesDoc]. Objetivo em cima,
## porque é a primeira pergunta de quem nunca jogou; passos numerados, porque são
## uma sequência de verdade; e os avisos por último, porque só fazem sentido para
## quem já entendeu os passos.
##
## Um jogo com mais de um formato (a sinuca) ganha abas no topo, e cada aba é uma
## página inteira: os dois formatos discordam até no que é a bola que taca.
##
## Sem autoload: tudo o que a página precisa vem do recurso, e é o que deixa ela
## ser provada sem cena.


## Largura máxima do texto. Deitada, a tela tem o dobro disso, e uma linha de
## regra da largura da tela é uma linha que ninguém acompanha até o fim.
const MAX_WIDTH := 880.0
## Dali para cima (deitado) cabem quatro cartões por linha; abaixo, dois.
const WIDE_SCREEN := 700.0

var doc: GameRulesDoc = null
var format := 0

var _id: StringName = &""

var _title: Label = null
var _segments: SegmentedControl = null
var _content: VBoxContainer = null
var _grid: GridContainer = null


## Abre as regras de `id` por cima de `host`. `chosen_format` é o formato que
## abre selecionado — o da mesa, quando quem abre é uma partida.
static func open(host: Node, id: StringName, chosen_format := 0) -> RulesPage:
	var page := RulesPage.new()
	host.add_child(page)
	page._id = id
	page.show_rules(GameRulesDoc.load_for(id), chosen_format)
	return page


## O `Control` mais alto acima de `node`. Subir a árvore em vez de usar a cena
## corrente: a mesma página roda dentro de uma partida no app e dentro de um nó de
## teste no probe.
static func host_of(node: Node) -> Node:
	var best: Node = node
	var cursor: Node = node
	while cursor != null:
		if cursor is Control:
			best = cursor
		cursor = cursor.get_parent()
	return best


func _init() -> void:
	# O `_init` da `BottomSheet` monta a folha; o de quem herda não o chama sozinho.
	super()
	# A folha sobe até perto do topo e fica centrada, com a largura de leitura.
	top = 0.08
	max_width = MAX_WIDTH
	# Acima do painel de fim de partida e da escolha de cor do curinga: a página é
	# uma consulta, e uma consulta que aparece atrás do que se queria consultar
	# não foi aberta.
	z_index = 90
	# O gesto de voltar fecha a página antes de chegar à tela de baixo. Ver
	# `nav.gd`.
	add_to_group(&"back_layer")

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", AppTheme.SPACE_M)
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(column)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", AppTheme.SPACE_M)
	column.add_child(header)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", 0)
	header.add_child(words)
	var caption := Label.new()
	caption.theme_type_variation = &"Caption"
	caption.text = "COMO JOGAR"
	words.add_child(caption)
	_title = Label.new()
	_title.theme_type_variation = &"Title"
	words.add_child(_title)
	var close_button := IconButton.new()
	close_button.kind = IconButton.Kind.CLOSE
	close_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	close_button.pressed.connect(dismiss)
	header.add_child(close_button)

	_segments = SegmentedControl.new()
	_segments.selected.connect(_on_format)
	column.add_child(_segments)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", AppTheme.SPACE_S)
	scroll.add_child(_content)


func show_rules(rules: GameRulesDoc, chosen_format := 0) -> void:
	doc = rules
	if doc == null:
		_title.text = "Sem regras"
		_segments.visible = false
		_fill("", PackedStringArray(), [], PackedStringArray())
		return
	_title.text = doc.title.to_upper()
	var labels := PackedStringArray()
	for block in doc.formats:
		labels.append(block.title)
	format = clampi(chosen_format, 0, maxi(0, labels.size() - 1))
	_segments.visible = labels.size() > 1
	if _segments.visible:
		_segments.setup(labels, format)
	_refresh()


func _on_format(index: int) -> void:
	format = index
	_refresh()


func _refresh() -> void:
	if doc.formats.is_empty():
		_fill(doc.objective, doc.steps, doc.cards, doc.notes)
		return
	var block: GameRulesFormat = doc.formats[format]
	_fill(block.objective, block.steps, block.cards, block.notes)


func _fill(
	objective: String, steps: PackedStringArray, cards: Array[GameRulesCard], notes: PackedStringArray
) -> void:
	for child in _content.get_children():
		_content.remove_child(child)
		child.queue_free()

	if not objective.is_empty():
		var goal := _paragraph(objective, &"Subtitle")
		goal.add_theme_color_override("font_color", AppTheme.TEXT)
		_content.add_child(goal)

	if not cards.is_empty():
		_add_cards(cards)
		_add_details(notes)
		return

	if not steps.is_empty():
		_content.add_child(_heading("Como se joga"))
		for index in steps.size():
			_content.add_child(_numbered(index + 1, steps[index]))

	if not notes.is_empty():
		_content.add_child(_heading("Vale saber"))
		for note in notes:
			_content.add_child(_numbered(0, note))


## Os cartões em meias linhas: dois comuns ou um largo. Em pé cabe uma meia por
## linha; deitado, duas.
func _add_cards(cards: Array[GameRulesCard]) -> void:
	_grid = GridContainer.new()
	_grid.columns = _halves()
	_grid.add_theme_constant_override("h_separation", AppTheme.SPACE_S)
	_grid.add_theme_constant_override("v_separation", AppTheme.SPACE_S)
	_content.add_child(_grid)
	var pair: HBoxContainer = null
	for card in cards:
		if card.wide:
			_grid.add_child(_card(card))
			pair = null
			continue
		if pair == null:
			pair = HBoxContainer.new()
			pair.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			pair.add_theme_constant_override("separation", AppTheme.SPACE_S)
			_grid.add_child(pair)
			pair.add_child(_card(card))
		else:
			pair.add_child(_card(card))
			pair = null


func _halves() -> int:
	return 2 if size.x >= WIDE_SCREEN else 1


func _card(card: GameRulesCard) -> Control:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# O dedo que arrasta em cima do cartão rola a folha.
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	var style := AppTheme.box(AppTheme.SURFACE_HIGH, AppTheme.RADIUS)
	style.set_content_margin_all(0)
	style.content_margin_bottom = AppTheme.SPACE_S
	panel.add_theme_stylebox_override("panel", style)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", AppTheme.SPACE_XS)
	panel.add_child(column)
	column.add_child(RuleArt.new(
		card.art, AppTheme.GAME_COLORS.get(String(_id), AppTheme.SURFACE_TOP), card.wide
	))
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", AppTheme.SPACE_S)
	margin.add_theme_constant_override("margin_right", AppTheme.SPACE_S)
	column.add_child(margin)
	var words := VBoxContainer.new()
	words.add_theme_constant_override("separation", 0)
	margin.add_child(words)
	var title := _paragraph(card.title, &"")
	title.add_theme_font_override("font", AppTheme.display(700))
	title.add_theme_color_override("font_color", AppTheme.ACCENT)
	words.add_child(title)
	var text := _paragraph(card.text, &"")
	text.add_theme_font_size_override("font_size", AppTheme.SIZE_BODY_S)
	text.add_theme_constant_override("line_spacing", -2)
	words.add_child(text)
	return panel


## Os casos raros, fechados: quem está aprendendo não precisa deles, e quem os procura
## no meio de uma discussão sabe que procura.
func _add_details(notes: PackedStringArray) -> void:
	if notes.is_empty():
		return
	var toggle := Button.new()
	toggle.name = "Details"
	toggle.theme_type_variation = &"GhostButton"
	toggle.text = "Ver detalhes"
	_content.add_child(toggle)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", AppTheme.SPACE_S)
	list.visible = false
	_content.add_child(list)
	for note in notes:
		list.add_child(_note(note))
	toggle.pressed.connect(func() -> void:
		list.visible = not list.visible
		toggle.text = "Esconder detalhes" if list.visible else "Ver detalhes"
		if list.visible:
			# O botão fica no pé da folha: sem rolar, a lista abriria fora da vista.
			await get_tree().process_frame
			(_content.get_parent() as ScrollContainer).scroll_vertical = int(toggle.position.y)
	)


## "Nome: regra", com o nome em cima.
func _note(note: String) -> Control:
	var block := VBoxContainer.new()
	block.add_theme_constant_override("separation", 0)
	var parts := note.split(": ", true, 1)
	if parts.size() > 1:
		var title := _paragraph(parts[0], &"")
		title.add_theme_font_override("font", AppTheme.font(700))
		title.add_theme_font_size_override("font_size", AppTheme.SIZE_BODY_S)
		block.add_child(title)
	var text := _paragraph(parts[-1].left(1).to_upper() + parts[-1].substr(1), &"Subtitle")
	text.add_theme_font_size_override("font_size", AppTheme.SIZE_BODY_S)
	block.add_child(text)
	return block


func _notification(what: int) -> void:
	# Virar o aparelho com a folha aberta.
	if what == NOTIFICATION_RESIZED and is_instance_valid(_grid):
		_grid.columns = _halves()


func _heading(text: String) -> Label:
	var label := Label.new()
	label.theme_type_variation = &"SectionHeader"
	label.text = text
	return label


func _paragraph(text: String, variation: StringName) -> Label:
	var label := Label.new()
	label.theme_type_variation = variation
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.text = text
	return label


## Uma linha com marca à esquerda: o número do passo, em mono amarelo, ou um traço
## de giz nos avisos — que não têm ordem, e numerá-los inventaria uma.
func _numbered(number: int, text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", AppTheme.SPACE_S)
	var mark := Label.new()
	mark.custom_minimum_size.x = 22
	mark.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	if number > 0:
		mark.text = str(number)
		mark.add_theme_font_override("font", AppTheme.mono(600))
		mark.add_theme_color_override("font_color", AppTheme.ACCENT)
	else:
		mark.text = "—"
		mark.add_theme_color_override("font_color", AppTheme.TEXT_DIM)
	mark.add_theme_font_size_override("font_size", AppTheme.SIZE_BODY)
	row.add_child(mark)
	var body := _paragraph(text, &"")
	body.add_theme_font_size_override("font_size", AppTheme.SIZE_BODY)
	row.add_child(body)
	return row


## Fecha a página. Público porque o gesto de voltar chega aqui por `nav.gd`.
func dismiss() -> void:
	remove_from_group(&"back_layer")
	close()
