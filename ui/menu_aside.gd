class_name MenuAside
extends MarginContainer

## A coluna da direita do menu na tela larga: os amigos e as missões de hoje.
##
## No celular os dois moram em gavetas — a pílula "Amigos" e o alvo das missões,
## na barra de cima —, porque a tela é estreita e o polegar não alcança uma coluna.
## No computador a largura sobra, e deixar à vista quem está online e quanto falta
## para cada missão é o que faz alguém convidar um amigo ou jogar mais uma.
##
## É um resumo, não uma segunda gaveta: até `MAX_FRIENDS` amigos, com quem está
## online primeiro, e só as missões do dia. O resto continua onde sempre esteve —
## "Ver todos" abre a gaveta de amigos, "Ver todas" abre as missões, e tocar num
## amigo abre a conversa com ele, como na gaveta.
##
## Quem abre as gavetas é a tela: a coluna só avisa (`friend_pressed`,
## `friends_pressed`, `missions_pressed`), como a barra de cima.

signal friend_pressed(id: String)
signal friends_pressed
signal missions_pressed

const WIDTH := 300.0
const PAD := 20.0
## Quantos amigos cabem sem rolar, numa janela de computador comum.
const MAX_FRIENDS := 5
const PHOTO := 40.0
const DOT := 12.0
const ROW_HEIGHT := 60.0

var _friends: VBoxContainer = null
var _online: Label = null
var _missions: VBoxContainer = null
var _ready_count: Label = null
## "Ver todos" dos amigos, que diz quantos pedidos de amizade esperam na gaveta.
var _all_friends: Button = null
## Um resgate por vez: o botão fica apagado até o servidor responder.
var _busy := false


func _init() -> void:
	custom_minimum_size.x = WIDTH
	size_flags_vertical = SIZE_EXPAND_FILL
	add_theme_constant_override("margin_left", int(PAD))
	add_theme_constant_override("margin_right", int(PAD) - 12)
	add_theme_constant_override("margin_top", 16)
	add_theme_constant_override("margin_bottom", 16)


func _ready() -> void:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	# Folga para a barra de rolagem não encostar nos cartões.
	var gutter := MarginContainer.new()
	gutter.size_flags_horizontal = SIZE_EXPAND_FILL
	gutter.add_theme_constant_override("margin_right", 12)
	scroll.add_child(gutter)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", AppTheme.SPACE_XL)
	gutter.add_child(column)

	var friends := _section("Amigos", "Ver todos", friends_pressed)
	_online = friends[1]
	_friends = friends[2]
	_all_friends = friends[3]
	column.add_child(friends[0])
	var missions := _section("Missões de hoje", "Ver todas", missions_pressed)
	_ready_count = missions[1]
	_missions = missions[2]
	column.add_child(missions[0])

	Friends.changed.connect(fill_friends)
	Account.missions_changed.connect(fill_missions)
	Account.signed_in_changed.connect(_on_signed_in)
	fill_friends()
	fill_missions()


## A linha fina à esquerda que separa a coluna do conteúdo, como a da barra.
func _draw() -> void:
	draw_rect(Rect2(0.0, 0.0, 1.0, size.y), AppTheme.LINE_SOFT)


func _on_signed_in(_now: bool) -> void:
	fill_friends()
	fill_missions()


## Título, um número pequeno à direita, a lista, e o botão que abre o resto.
## Devolve `[seção, número, lista, botão]`.
func _section(title: String, more: String, more_signal: Signal) -> Array:
	var section := VBoxContainer.new()
	section.add_theme_constant_override("separation", AppTheme.SPACE_M)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", AppTheme.SPACE_S)
	section.add_child(header)
	var name := Label.new()
	name.text = title
	name.size_flags_horizontal = SIZE_EXPAND_FILL
	name.add_theme_font_override("font", AppTheme.display(600))
	name.add_theme_font_size_override("font_size", AppTheme.SIZE_DISPLAY_M + 2)
	header.add_child(name)
	var count := Label.new()
	count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	count.add_theme_font_override("font", AppTheme.font(700))
	count.add_theme_font_size_override("font_size", AppTheme.SIZE_CAPTION + 1)
	header.add_child(count)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", AppTheme.SPACE_S)
	section.add_child(rows)
	var button := Button.new()
	button.text = more
	button.theme_type_variation = &"GhostButton"
	button.custom_minimum_size.y = 40.0
	button.focus_mode = FOCUS_NONE
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	button.pressed.connect(func() -> void: more_signal.emit())
	section.add_child(button)
	return [section, count, rows, button]


# --- amigos -------------------------------------------------------------------


func fill_friends() -> void:
	_clear(_friends)
	# Os pedidos de amizade recebidos só aparecem na gaveta. No celular a pílula
	# "Amigos" de cima avisa com uma bolinha; aqui ela está escondida, e o aviso
	# passa para o botão que abre a gaveta.
	var asked := (Friends.requests.get("incoming", []) as Array).size()
	_all_friends.text = "Ver todos"
	if asked > 0:
		_all_friends.text += " · %d %s" % [asked, "pedido" if asked == 1 else "pedidos"]
	_all_friends.theme_type_variation = &"AccentButton" if asked > 0 else &"GhostButton"
	var online := Friends.online.size()
	_online.visible = online > 0
	_online.text = "%d online" % online
	_online.add_theme_color_override("font_color", AppTheme.SUCCESS)
	if not Account.signed_in():
		_friends.add_child(_note("Os amigos precisam da conta, e ela ainda não entrou. Confira a internet."))
		return
	var list := Friends.sorted()
	if list.is_empty():
		_friends.add_child(_note("Ninguém por aqui ainda. Troque o código de amigo com quem joga com você."))
		return
	for friend: Dictionary in list.slice(0, MAX_FRIENDS):
		_friends.add_child(_friend_row(friend))


func _friend_row(friend: Dictionary) -> Control:
	var id := str(friend.get("id", ""))
	var status: Variant = Friends.status_of(id)
	var look := Cosmetics.clean(friend.get("look", {}))
	var row := Button.new()
	row.set_meta(&"friend_id", id)
	row.theme_type_variation = &"GhostButton"
	row.custom_minimum_size.y = ROW_HEIGHT
	row.focus_mode = FOCUS_NONE
	row.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	row.tooltip_text = "Conversar com %s" % str(friend.get("name", ""))
	row.pressed.connect(func() -> void: friend_pressed.emit(id))

	var line := HBoxContainer.new()
	line.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	line.offset_left = 10.0
	line.offset_right = -10.0
	line.mouse_filter = MOUSE_FILTER_IGNORE
	line.add_theme_constant_override("separation", AppTheme.SPACE_M)
	row.add_child(line)

	var photo_box := Control.new()
	photo_box.custom_minimum_size = Vector2(PHOTO, PHOTO)
	photo_box.size_flags_vertical = SIZE_SHRINK_CENTER
	photo_box.mouse_filter = MOUSE_FILTER_IGNORE
	line.add_child(photo_box)
	var coaster := Coaster.new()
	coaster.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	coaster.mouse_filter = MOUSE_FILTER_IGNORE
	coaster.player_name = str(friend.get("name", ""))
	coaster.photo = Account.portrait(id, str(friend.get("avatar", "")), look)
	coaster.frame = Cosmetics.frame_of(look)
	photo_box.add_child(coaster)
	if status != null:
		var dot := Panel.new()
		dot.name = "OnlineDot"
		dot.mouse_filter = MOUSE_FILTER_IGNORE
		dot.add_theme_stylebox_override("panel", AppTheme.box(AppTheme.SUCCESS, int(DOT * 0.5), AppTheme.SURFACE, 2))
		dot.position = Vector2(PHOTO - DOT, PHOTO - DOT)
		dot.size = Vector2(DOT, DOT)
		photo_box.add_child(dot)

	var words := VBoxContainer.new()
	words.size_flags_horizontal = SIZE_EXPAND_FILL
	words.size_flags_vertical = SIZE_SHRINK_CENTER
	words.mouse_filter = MOUSE_FILTER_IGNORE
	words.add_theme_constant_override("separation", 0)
	line.add_child(words)
	var name := Label.new()
	name.text = str(friend.get("name", ""))
	name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name.add_theme_font_override("font", AppTheme.font(800))
	name.add_theme_font_size_override("font_size", AppTheme.SIZE_BODY - 1)
	ProfileStyle.paint_name(name, look)
	words.add_child(name)
	var state := Label.new()
	state.name = "Status"
	state.text = Friends.status_text(status)
	state.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	state.theme_type_variation = &"Caption"
	if status != null:
		state.add_theme_color_override("font_color", AppTheme.SUCCESS)
	words.add_child(state)

	var unread := Friends.unread_of(id)
	if unread > 0:
		var badge := Label.new()
		badge.name = "Unread"
		badge.text = str(unread) if unread < 100 else "99+"
		badge.size_flags_vertical = SIZE_SHRINK_CENTER
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		badge.custom_minimum_size = Vector2(22, 22)
		badge.add_theme_font_override("font", AppTheme.font(800))
		badge.add_theme_font_size_override("font_size", AppTheme.SIZE_CAPTION)
		badge.add_theme_color_override("font_color", AppTheme.TEXT)
		var pill := AppTheme.box(AppTheme.DANGER, 11)
		pill.content_margin_left = 6
		pill.content_margin_right = 6
		pill.content_margin_top = 1
		pill.content_margin_bottom = 1
		badge.add_theme_stylebox_override("normal", pill)
		line.add_child(badge)
	return row


# --- missões ------------------------------------------------------------------


func fill_missions() -> void:
	_clear(_missions)
	var ready := Account.missions_ready()
	_ready_count.visible = ready > 0
	_ready_count.text = "%d pronta" % ready if ready == 1 else "%d prontas" % ready
	_ready_count.add_theme_color_override("font_color", AppTheme.ACCENT)
	if not Account.signed_in():
		_missions.add_child(_note("As missões precisam da conta, e ela ainda não entrou."))
		return
	var daily := Account.missions.filter(func(m: Dictionary) -> bool:
		return m.get("track") == MissionsPanel.DAILY
	)
	if daily.is_empty():
		_missions.add_child(_note("As missões de hoje ainda não chegaram."))
		return
	for mission: Dictionary in daily:
		_missions.add_child(_mission_card(mission))


## A missão em pouco espaço: o texto, a barra, quanto falta e o prêmio. O botão de
## resgatar só aparece quando há o que resgatar — "Em andamento" em toda linha
## seria ruído repetido três vezes.
func _mission_card(mission: Dictionary) -> Control:
	var card := PanelContainer.new()
	var box := AppTheme.box(AppTheme.SURFACE, AppTheme.RADIUS)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		box.set_content_margin(side, 12)
	card.add_theme_stylebox_override("panel", box)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	card.add_child(column)

	var title := str(mission.get("title", ""))
	var name := Label.new()
	name.text = title if not title.is_empty() else MissionsPanel.describe(mission)
	name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name.add_theme_font_override("font", AppTheme.font(800))
	name.add_theme_font_size_override("font_size", AppTheme.SIZE_BODY_S + 1)
	column.add_child(name)

	var target := maxi(1, int(mission.get("target", 1)))
	var progress := mini(target, int(mission.get("progress", 0)))
	var claimed: bool = mission.get("claimed", false)
	var complete := progress >= target
	column.add_child(_bar(float(progress) / target, complete))

	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", AppTheme.SPACE_S)
	column.add_child(bottom)
	var count := Label.new()
	count.size_flags_horizontal = SIZE_EXPAND_FILL
	count.theme_type_variation = &"Caption"
	count.text = "Resgatada" if claimed else "%d de %d" % [progress, target]
	bottom.add_child(count)
	var prize := Label.new()
	prize.text = MissionsPanel.prize_text(mission)
	prize.add_theme_font_override("font", AppTheme.font(800))
	prize.add_theme_font_size_override("font_size", AppTheme.SIZE_CAPTION)
	prize.add_theme_color_override("font_color", AppTheme.TEXT_DIM if claimed else AppTheme.ACCENT)
	bottom.add_child(prize)

	if complete and not claimed:
		var claim := Button.new()
		claim.name = "Claim"
		claim.text = "Resgatar"
		claim.theme_type_variation = &"PrimaryButton"
		claim.custom_minimum_size.y = 40.0
		claim.focus_mode = FOCUS_NONE
		claim.mouse_default_cursor_shape = CURSOR_POINTING_HAND
		claim.disabled = _busy
		claim.pressed.connect(_claim.bind(mission))
		column.add_child(claim)
	return card


func _bar(ratio: float, complete: bool) -> Control:
	var track := Panel.new()
	track.custom_minimum_size = Vector2(0, 6)
	track.add_theme_stylebox_override("panel", AppTheme.box(AppTheme.SURFACE_HIGH, 3))
	var fill := Panel.new()
	fill.add_theme_stylebox_override("panel", AppTheme.box(AppTheme.SUCCESS if complete else AppTheme.ACCENT, 3))
	fill.anchor_bottom = 1.0
	fill.anchor_right = clampf(ratio, 0.0, 1.0)
	fill.visible = ratio > 0.0
	track.add_child(fill)
	return track


func _claim(mission: Dictionary) -> void:
	Sound.play(Sound.Cue.TAP)
	_busy = true
	fill_missions()
	await Account.claim_mission(str(mission.get("key", "")))
	_busy = false
	# O `claim_mission` já pediu as missões de novo, e o `missions_changed` redesenha;
	# isto cobre a resposta sem conta, que não muda nada mas destrava o botão.
	if is_inside_tree():
		fill_missions()


# --- comum --------------------------------------------------------------------


func _note(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = &"Hint"
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _clear(box: Container) -> void:
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()
