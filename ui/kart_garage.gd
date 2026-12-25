class_name KartGarage
extends BottomSheet

## A garagem: as três peças do kart ([KartTune]), o que cada uma dá e tira, e o kart em 3D
## com elas.
##
## Abre por cima da página do kart. Cada toque já vale (`Account.set_kart_parts`), com ou
## sem servidor; ao fechar, a montagem sobe para a conta numa gravação só.

## Quanto o 3D ocupa em cima dos encaixes.
const STAGE_HEIGHT := 184.0
const STAGE_FOV := 27.0
## O kart de costas em 3/4, para o aerofólio.
const REAR_TURN := PI - AvatarStage.KART_TURN
const WING := 2

var _picks: Array[int] = []
var _stage: AvatarStage = null
var _scroll: ScrollContainer = null
## Por encaixe, `{atributo: [barra, rótulo do número]}`.
var _bars: Array[Dictionary] = []
var _turning: Tween = null


static func open(host: Node) -> KartGarage:
	var garage := KartGarage.new()
	host.add_child(garage)
	return garage


func _init() -> void:
	super()
	top = 0.06
	max_width = 560.0
	z_index = 90
	add_to_group(&"back_layer")
	closed.connect(func() -> void: Account.push_kart_parts())
	_picks = KartTune.picks(str(Account.look.get(Cosmetics.KART_PARTS, "")))

	var header := HBoxContainer.new()
	body.add_child(header)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", 0)
	header.add_child(words)
	words.add_child(_label("GARAGEM", &"Caption"))
	words.add_child(_label("MONTE O KART", &"Title"))
	var close_button := IconButton.new()
	close_button.kind = IconButton.Kind.CLOSE
	close_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	close_button.pressed.connect(dismiss)
	header.add_child(close_button)

	_stage = AvatarStage.new()
	_stage.framing = AvatarStage.Framing.KART
	_stage.fov = STAGE_FOV
	_stage.custom_minimum_size.y = STAGE_HEIGHT
	_stage.look = Account.look
	body.add_child(_stage)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(_scroll)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", AppTheme.SPACE_M)
	_scroll.add_child(column)
	for slot in KartTune.SLOTS.size():
		column.add_child(_slot(slot))
	var hint := _label("Peças grátis: cada uma dá de um lado e tira do outro.", &"Hint")
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(hint)


## Deitada, por cima da corrida que acabou, o kart fica ao lado das peças.
func _ready() -> void:
	var screen := get_viewport_rect().size
	if screen.x > screen.y:
		max_width = 860.0
		var halves := HBoxContainer.new()
		halves.size_flags_vertical = Control.SIZE_EXPAND_FILL
		halves.add_theme_constant_override("separation", AppTheme.SPACE_L)
		body.add_child(halves)
		for half: Control in [_stage, _scroll]:
			half.reparent(halves, false)
			half.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	super()


## Um encaixe: o nome, as peças e uma barra por atributo que elas mexem.
func _slot(slot: int) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", AppTheme.SPACE_XS)
	box.add_child(_label(str(KartTune.SLOTS[slot]["label"]).to_upper(), &"Caption"))
	var parts: Array = KartTune.SLOTS[slot]["parts"]
	var tabs := SegmentedControl.new()
	tabs.setup(PackedStringArray(parts.map(func(part: Dictionary) -> String: return part["label"])), _picks[slot])
	tabs.selected.connect(_pick.bind(slot))
	box.add_child(tabs)
	_bars.append({})
	for attribute: String in KartTune.NAMES:
		if parts.any(func(part: Dictionary) -> bool: return part.has(attribute)):
			box.add_child(_bar(slot, attribute))
	_fill(slot)
	return box


func _bar(slot: int, attribute: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", AppTheme.SPACE_S)
	var name_label := _label(KartTune.NAMES[attribute], &"Hint")
	name_label.custom_minimum_size.x = 140.0
	row.add_child(name_label)
	var bar := ProgressBar.new()
	bar.max_value = 1.0
	bar.step = 0.0
	bar.show_percentage = false
	bar.custom_minimum_size.y = 8.0
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_theme_stylebox_override("background", _paint(AppTheme.SURFACE_TOP))
	row.add_child(bar)
	var number := _label("", &"Hint")
	number.custom_minimum_size.x = 48.0
	number.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(number)
	_bars[slot][attribute] = [bar, number]
	return row


## A barra de cada atributo do encaixe: a Padrão fica no meio, e a peça que mais mexe nele
## chega perto da ponta. O número diz o tamanho de verdade.
func _fill(slot: int) -> void:
	for attribute: String in _bars[slot]:
		var gains: Array = range(KartTune.SLOTS[slot]["parts"].size()).map(func(pick: int) -> float: return KartTune.gain(slot, pick, attribute))
		var gain: float = gains[_picks[slot]]
		var most: float = gains.map(func(each: float) -> float: return absf(each)).max()
		var color := AppTheme.TEXT_DIM if is_zero_approx(gain) else (AppTheme.ACCENT if gain > 0.0 else AppTheme.DANGER)
		var bar: ProgressBar = _bars[slot][attribute][0]
		bar.value = 0.5 + 0.4 * gain / most
		bar.add_theme_stylebox_override("fill", _paint(color))
		var number: Label = _bars[slot][attribute][1]
		# Meio por cento precisa da casa decimal; o resto, não.
		number.text = "0%" if is_zero_approx(gain) else ("%+.1f%%" if absf(gain) < 0.01 - 0.0001 else "%+.0f%%") % (gain * 100.0)
		number.text = number.text.replace(".", ",").replace("-", "−")
		number.add_theme_color_override("font_color", color)


func _pick(pick: int, slot: int) -> void:
	Sound.play(Sound.Cue.TAP)
	_picks[slot] = pick
	Account.set_kart_parts(KartTune.text_of(_picks))
	_stage.look = Account.look
	_fill(slot)
	if _turning != null:
		_turning.kill()
	_turning = create_tween()
	_turning.tween_property(_stage, "kart_turn", REAR_TURN if slot == WING else AvatarStage.KART_TURN, 0.5).set_trans(Tween.TRANS_SINE)


## A caixa da barra. Sem folga por dentro: a do tema engrossaria a barra.
static func _paint(color: Color) -> StyleBoxFlat:
	var box := AppTheme.box(color, 4)
	box.set_content_margin_all(0.0)
	return box


static func _label(text: String, variation: StringName) -> Label:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = variation
	return label


## Fecha a garagem. Público porque o gesto de voltar chega aqui por `nav.gd`.
func dismiss() -> void:
	remove_from_group(&"back_layer")
	close()
