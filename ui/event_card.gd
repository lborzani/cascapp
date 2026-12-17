class_name EventCard
extends Button

## O evento no ar, na tela inicial: o nome, até quando vai e como andam as
## missões dele. O cartão inteiro é o toque que abre as missões do evento.
##
## O fundo é a capa de perfil que o próprio evento dá de prêmio: a vila nevada no
## Natal, sem um desenho à parte por evento. Evento sem capa fica com a aurora.

const HEIGHT := 96.0
const PAD := 16
const FALLBACK := "banner_aurora"

## Como vem do servidor (`Account.events`): `key`, `name` e `ends`.
var event := {}


func _ready() -> void:
	custom_minimum_size = Vector2(0, HEIGHT)
	theme_type_variation = &"IconButton"  # sem caixa do tema: a capa é o fundo
	focus_mode = FOCUS_NONE
	var missions := Account.missions.filter(func(m: Dictionary) -> bool: return m.get("event") == event.get("key"))
	var cover := ProfileCover.rounded({"banner": cover_of(missions)}, AppTheme.RADIUS_LARGE)
	cover.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(cover)
	# Escuro do lado do texto, para ele não sumir na neve nem na lua.
	var dim := TextureRect.new()
	var gradient := GradientTexture2D.new()
	gradient.gradient = Gradient.new()
	gradient.gradient.set_color(0, Color(AppTheme.BACKGROUND, 0.85))
	gradient.gradient.set_color(1, Color(AppTheme.BACKGROUND, 0.0))
	gradient.fill_from = Vector2(0.35, 0.0)
	dim.texture = gradient
	dim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	dim.mouse_filter = MOUSE_FILTER_IGNORE
	dim.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	cover.add_child(dim)

	var words := VBoxContainer.new()
	words.set_anchors_and_offsets_preset(PRESET_FULL_RECT, PRESET_MODE_MINSIZE, PAD)
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.add_theme_constant_override("separation", 0)
	words.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(words)
	var now := Time.get_unix_time_from_system()
	var ends := int(event.get("ends", 0))
	words.add_child(_line("EVENTO" if now < ends else "EVENTO ENCERRADO", AppTheme.font(700), 12, AppTheme.ACCENT))
	words.add_child(_line(str(event.get("name", "")), AppTheme.display(600), 22, AppTheme.TEXT))
	words.add_child(_line(detail(missions, ends, now), AppTheme.font(600), 13, AppTheme.TEXT))


func _line(value: String, face: Font, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = value
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.add_theme_font_override("font", face)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = MOUSE_FILTER_IGNORE
	return label


## A capa que as missões do evento pagam, se este app a conhece.
static func cover_of(missions: Array) -> String:
	for mission: Dictionary in missions:
		for item in MissionsPanel.rewards(mission):
			if Cosmetics.ITEMS.get(item, {}).get("slot", "") == Cosmetics.BANNER:
				return item
	return FALLBACK


## "2 de 11 missões · até 03/01, 23:59". O prêmio à espera vem na frente de tudo:
## é o que tem prazo, ainda mais depois do fim.
static func detail(missions: Array, ends: int, now: float) -> String:
	var done := missions.filter(func(m: Dictionary) -> bool: return m.get("progress", 0) >= m.get("target", 1))
	var waiting := done.filter(func(m: Dictionary) -> bool: return not m.get("claimed", false)).size()
	var over := now >= ends
	var until := "até " + MissionsPanel.when(ends + (MissionsPanel.CLAIM_SECONDS if over else 0))
	if waiting > 0:
		return "%d %s · %s" % [waiting, "prêmio para resgatar" if waiting == 1 else "prêmios para resgatar", until]
	return "%d de %d missões · %s" % [done.size(), missions.size(), until]
