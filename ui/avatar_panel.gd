class_name AvatarPanel
extends Control

## O editor do avatar: as cores livres (pele, cabelo, parte de cima e de baixo),
## com o busto ao vivo.
##
## Por cima da tela "Você", como as missões e os presentes. Tocar numa cor troca o
## busto na hora e grava na conta (`Account.equip`): a cor é um encaixe do visual,
## grátis, e o servidor guarda e repassa aos outros como o resto do visual. Os
## cabelos, as roupas e os acessórios chegam com a loja do avatar.

signal closed

## As fileiras: [encaixe de cor, rótulo].
const ROWS := [
	[Cosmetics.SKIN, "Pele"],
	[Cosmetics.HAIR_COLOR, "Cabelo"],
	[Cosmetics.TOP_COLOR, "Parte de cima"],
	[Cosmetics.BOTTOM_COLOR, "Parte de baixo"],
]
const SWATCH := 40.0
const PREVIEW := 168.0

## O visual que a prévia mostra: o da conta, com as cores tocadas aqui.
var draft := {}
var _preview: Coaster = null
var _swatches := {}
var _toast: Banner = null


func _ready() -> void:
	draft = Account.look.duplicate()
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var background := ColorRect.new()
	background.color = AppTheme.BACKGROUND
	background.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(background)

	var safe := SafeAreaMargin.new()
	for side in ["left", "top", "right", "bottom"]:
		safe.add_theme_constant_override("margin_" + side, 16)
	safe.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(safe)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	safe.add_child(column)

	var header := HBoxContainer.new()
	var title := Label.new()
	title.text = "Seu avatar"
	title.theme_type_variation = &"Title"
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(title)
	var close_button := Button.new()
	close_button.text = "Fechar"
	close_button.theme_type_variation = &"GhostButton"
	close_button.custom_minimum_size = Vector2(0, 44)
	close_button.pressed.connect(close)
	header.add_child(close_button)
	column.add_child(header)

	var hint := Label.new()
	hint.text = "As cores são grátis. Cabelos, roupas e acessórios chegam com a loja."
	hint.theme_type_variation = &"Hint"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(hint)

	_preview = Coaster.new()
	_preview.custom_minimum_size = Vector2(PREVIEW, PREVIEW)
	_preview.size_flags_horizontal = SIZE_SHRINK_CENTER
	_preview.fill = AppTheme.SURFACE_HIGH
	_preview.player_name = Prefs.player_name()
	var screen := get_viewport_rect().size
	var halves: BoxContainer = column
	if screen.x > screen.y:
		# Deitada, por cima de uma partida: o busto ao lado das cores.
		halves = HBoxContainer.new()
		halves.size_flags_vertical = SIZE_EXPAND_FILL
		halves.add_theme_constant_override("separation", AppTheme.SPACE_L)
		_preview.size_flags_vertical = SIZE_SHRINK_CENTER
		column.add_child(halves)
	halves.add_child(_preview)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	halves.add_child(scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 16)
	scroll.add_child(rows)
	for row: Array in ROWS:
		rows.add_child(_row(row[0], row[1]))

	_toast = Banner.new()
	safe.add_child(_toast)
	_show()


## O que o voltar do sistema chama.
func close() -> void:
	closed.emit()
	queue_free()


func _row(slot: String, label_text: String) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	var label := Label.new()
	label.text = label_text
	label.theme_type_variation = &"Hint"
	box.add_child(label)
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 10)
	flow.add_theme_constant_override("v_separation", 10)
	box.add_child(flow)
	var buttons: Array[Button] = []
	for index in (Cosmetics.COLORS[slot] as Array).size():
		var swatch := Button.new()
		swatch.custom_minimum_size = Vector2(SWATCH, SWATCH)
		swatch.focus_mode = FOCUS_NONE
		swatch.tooltip_text = label_text
		swatch.pressed.connect(_pick.bind(slot, index))
		flow.add_child(swatch)
		buttons.append(swatch)
	_swatches[slot] = buttons
	return box


## Tocou numa cor: a prévia troca na hora, e a conta grava.
func _pick(slot: String, index: int) -> void:
	var id := "%s_%d" % [slot, index]
	if str(draft.get(slot, "")) == id:
		return
	Sound.play(Sound.Cue.TAP)
	draft[slot] = id
	_show()
	if not await Account.equip(slot, id):
		_toast.show_message("Sem conta ou sem conexão: a cor não foi guardada.", Banner.Kind.ALERT)


## A prévia e o anel da cor escolhida em cada fileira.
func _show() -> void:
	_preview.photo = AvatarBust.texture(draft)
	for slot: String in _swatches:
		var chosen := Cosmetics.color_of(draft, slot)
		var colors: Array = Cosmetics.COLORS[slot]
		for index in colors.size():
			var swatch: Button = _swatches[slot][index]
			var color := Color(colors[index])
			var picked := draft.has(slot) and color.is_equal_approx(chosen)
			for state in ["normal", "hover", "pressed", "disabled"]:
				var box := StyleBoxFlat.new()
				box.bg_color = color
				box.set_corner_radius_all(int(SWATCH / 2.0))
				box.set_border_width_all(3 if picked else 1)
				box.border_color = AppTheme.ACCENT if picked else Color(AppTheme.TEXT, 0.2)
				swatch.add_theme_stylebox_override(state, box)
