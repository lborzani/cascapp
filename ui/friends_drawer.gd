class_name FriendsDrawer
extends Control

## A barra lateral de amigos: desliza da direita, por cima da tela, com cada amigo
## — foto, nome, se está online e o que está fazendo.
##
## Os dados são do `Friends` (lista do PocketBase, online pelo relay); esta camada
## só desenha e redesenha quando eles mudam. Enquanto ela está aberta o `Friends`
## pergunta ao relay a cada poucos segundos — fechada, ninguém está olhando.
##
## Amigo jogando xadrez ou damas tem "Assistir"; amigo online fora de sala tem
## "Convidar", que pergunta o jogo aqui mesmo. A gaveta só pede: quem troca de
## tela é a tela que a abriu (`watch_requested`, `invite_requested`).
##
## Tocar no card abre a conversa (`FriendChat`); o banner no topo dela abre o
## perfil (`FriendProfile`), com os números e as partidas dele. Pedido de amizade recebido aparece no topo, com Aceitar e
## Recusar.
##
## Gerenciar amigos (código, QR, remover) continua no painel da aba Você: o
## "Adicionar amigo" daqui abre aquele painel por cima, e a lista volta
## atualizada quando ele fecha.

signal closed
## Assistir à sala `code` de um amigo.
signal watch_requested(code: String)
## Abrir uma sala de `game` e chamar o amigo `friend_id` para ela.
signal invite_requested(friend_id: String, game: StringName)

const SLIDE := 0.22
const MAX_WIDTH := 340.0
const WIDTH_RATIO := 0.86
const PHOTO := 44.0
const DOT := 12.0

var _slider: Control = null
var _rows: VBoxContainer = null
var _note: Label = null
var _width := MAX_WIDTH
## Id do amigo sendo convidado: a lista dá lugar à escolha do jogo.
var _inviting := ""


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP
	_width = minf(MAX_WIDTH, get_viewport_rect().size.x * WIDTH_RATIO)

	var scrim := ColorRect.new()
	scrim.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	scrim.color = AppTheme.SCRIM
	# Tocar fora fecha ao soltar: arrastar pelo fundo não fecha a gaveta.
	var scrim_press := Tap.Press.new()
	scrim.gui_input.connect(func(event: InputEvent) -> void:
		if scrim_press.feed(event):
			close()
	)
	add_child(scrim)

	# Quem anda é o suporte de tela cheia, e não o painel ancorado (ver
	# `BottomSheet`: escrever `position` num `Control` ancorado reescreve os offsets).
	_slider = Control.new()
	_slider.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_slider.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_slider)

	var panel := PanelContainer.new()
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.anchor_top = 0.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -_width
	var style := AppTheme.box(AppTheme.SURFACE, 0)
	style.border_width_left = 2
	style.border_color = AppTheme.LINE_SOFT
	panel.add_theme_stylebox_override("panel", style)
	_slider.add_child(panel)

	var safe := SafeAreaMargin.new()
	panel.add_child(safe)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", AppTheme.SPACE_M)
	safe.add_child(column)

	var header := HBoxContainer.new()
	var title := Label.new()
	title.text = "Amigos"
	title.theme_type_variation = &"Title"
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(title)
	var close_button := IconButton.new()
	close_button.kind = IconButton.Kind.CLOSE
	close_button.pressed.connect(close)
	header.add_child(close_button)
	column.add_child(_padded(header))

	_note = _text("", &"Subtitle")
	_note.visible = false
	column.add_child(_padded(_note))

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	column.add_child(scroll)
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", AppTheme.SPACE_S)
	scroll.add_child(_padded(_rows))

	var add := Button.new()
	add.text = "Adicionar amigo"
	add.theme_type_variation = &"GhostButton"
	add.custom_minimum_size = Vector2(0, 44)
	add.pressed.connect(_open_panel)
	column.add_child(_padded(add))

	Friends.changed.connect(_fill)
	Account.remote_avatar_loaded.connect(_fill)
	Friends.watching = true
	_fill()
	Friends.refresh()
	Friends.refresh_unread()

	_slider.position.x = _width
	modulate.a = 0.0
	var slide := create_tween().set_parallel()
	slide.tween_property(self, "modulate:a", 1.0, SLIDE * 0.6)
	slide.tween_property(_slider, "position:x", 0.0, SLIDE).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _exit_tree() -> void:
	Friends.watching = false


## Fecha o painel de amigos, se aberto por cima, e depois a gaveta: é o que o
## gesto de voltar faz, uma camada por vez.
func close() -> void:
	var children := get_children()
	children.reverse()
	for child in children:
		if (child is FriendsPanel or child is FriendProfile or child is FriendChat) and not child.is_queued_for_deletion():
			child.close()
			return
	if is_queued_for_deletion():
		return
	closed.emit()
	queue_free()


func _fill() -> void:
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()

	var note := ""
	if not Account.signed_in():
		note = "Sem conexão com a sua conta agora. Os amigos aparecem quando ela voltar."
	elif not Net.relay_available():
		note = "Sem servidor de partidas: não dá para ver quem está online."
	elif Friends.list.is_empty() and Friends.alerts() == 0:
		note = "Nenhum amigo ainda. Troque códigos com quem joga com você."
	_note.text = note
	_note.visible = not note.is_empty()

	if not _inviting.is_empty():
		_fill_games()
		return
	for request: Dictionary in Friends.requests.get("incoming", []):
		_rows.add_child(_request_row(request))
	for friend: Dictionary in Friends.sorted():
		_rows.add_child(_row(friend))


## Pedido recebido no topo da gaveta, com Aceitar e Recusar ali mesmo.
func _request_row(request: Dictionary) -> Control:
	var profile: Dictionary = request.get("profile", {})
	var card := PanelContainer.new()
	card.set_meta(&"request_id", str(request.get("id", "")))
	card.add_theme_stylebox_override("panel", AppTheme.box(AppTheme.SURFACE_HIGH, AppTheme.RADIUS, AppTheme.ACCENT, 1))
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", AppTheme.SPACE_S)
	card.add_child(column)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", AppTheme.SPACE_M)
	column.add_child(line)
	var coaster := Coaster.new()
	coaster.custom_minimum_size = Vector2(PHOTO, PHOTO)
	coaster.player_name = str(profile.get("name", ""))
	coaster.photo = Account.portrait(str(profile.get("id", "")), str(profile.get("avatar", "")),
		Cosmetics.clean(profile.get("look", {})))
	line.add_child(coaster)
	var words := _text("%s quer ser seu amigo" % str(profile.get("name", "Alguém")), &"Hint")
	words.size_flags_horizontal = SIZE_EXPAND_FILL
	words.size_flags_vertical = SIZE_SHRINK_CENTER
	line.add_child(words)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", AppTheme.SPACE_S)
	column.add_child(buttons)
	for pair in [["Aceitar", &"PrimaryButton", true], ["Recusar", &"GhostButton", false]]:
		var button := Button.new()
		button.text = pair[0]
		button.theme_type_variation = pair[1]
		button.custom_minimum_size = Vector2(0, 40)
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		button.pressed.connect(func() -> void:
			Sound.play(Sound.Cue.TAP)
			for other in buttons.get_children():
				other.disabled = true
			Friends.answer_request(str(request.get("id", "")), pair[2])
		)
		buttons.add_child(button)
	return card


## A escolha do jogo do convite, no lugar da lista. Só jogos que abrem sala.
func _fill_games() -> void:
	var prompt := _text("Chamar %s para…" % Friends.name_of(_inviting), &"Hint")
	_rows.add_child(prompt)
	for id in invite_games():
		var button := Button.new()
		button.text = Game.game_title(id)
		button.custom_minimum_size = Vector2(0, 48)
		button.set_meta(&"game", id)
		button.pressed.connect(_invite.bind(id))
		_rows.add_child(button)
	var back := Button.new()
	back.text = "Cancelar"
	back.theme_type_variation = &"GhostButton"
	back.custom_minimum_size = Vector2(0, 44)
	back.pressed.connect(func() -> void:
		_inviting = ""
		_fill()
	)
	_rows.add_child(back)


static func invite_games() -> Array[StringName]:
	var ids: Array[StringName] = []
	for id in Game.games_in():
		if Game.mode_available(Game.Mode.ONLINE, id):
			ids.append(id)
	return ids


func _invite(game: StringName) -> void:
	Sound.play(Sound.Cue.TAP)
	var friend := _inviting
	_inviting = ""
	invite_requested.emit(friend, game)
	close()

func _row(friend: Dictionary) -> Control:
	var id := str(friend.get("id", ""))
	var status: Variant = Friends.status_of(id)
	var card := PanelContainer.new()
	card.set_meta(&"friend_id", id)
	card.add_theme_stylebox_override("panel", AppTheme.box(AppTheme.SURFACE_HIGH, AppTheme.RADIUS))
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", AppTheme.SPACE_M)
	# O visual da loja do amigo: a capa é o fundo do cartão.
	var look := Cosmetics.clean(friend.get("look", {}))
	ProfileCover.dress_card(card, line, look, AppTheme.RADIUS)

	# A bolinha verde por cima do canto da foto, como nos mensageiros.
	var photo_box := Control.new()
	photo_box.custom_minimum_size = Vector2(PHOTO, PHOTO)
	photo_box.mouse_filter = MOUSE_FILTER_PASS
	photo_box.size_flags_vertical = SIZE_SHRINK_CENTER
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
		dot.add_theme_stylebox_override("panel", AppTheme.box(AppTheme.SUCCESS, int(DOT * 0.5), AppTheme.SURFACE_HIGH, 2))
		dot.position = Vector2(PHOTO - DOT, PHOTO - DOT)
		dot.size = Vector2(DOT, DOT)
		photo_box.add_child(dot)

	var words := VBoxContainer.new()
	words.size_flags_horizontal = SIZE_EXPAND_FILL
	words.size_flags_vertical = SIZE_SHRINK_CENTER
	words.add_theme_constant_override("separation", 0)
	var name_label := _text(str(friend.get("name", "")), &"")
	name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.add_theme_font_override("font", AppTheme.font(800))
	name_label.add_theme_font_size_override("font_size", AppTheme.SIZE_BODY)
	ProfileStyle.paint_name(name_label, look)
	words.add_child(name_label)
	var title_label := ProfileStyle.title_label(look)
	if title_label != null:
		# Como o nome: corta com reticências. Inteiro, um título longo ("Testador
		# Fundador") com a pílula e o botão alargava a gaveta além da tela.
		title_label.autowrap_mode = TextServer.AUTOWRAP_OFF
		title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		words.add_child(title_label)
	var status_label := _text(Friends.status_text(status), &"Caption")
	status_label.name = "Status"
	status_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if status != null:
		status_label.add_theme_color_override("font_color", AppTheme.SUCCESS)
	words.add_child(status_label)
	line.add_child(words)

	# Mensagens não lidas: a contagem numa pílula vermelha no canto de cima da foto,
	# como a bolinha de online embaixo. Na linha, antes do botão, ela espremia o
	# nome e o status do amigo de título longo.
	var unread := Friends.unread_of(id)
	if unread > 0:
		var badge := Label.new()
		badge.name = "Unread"
		badge.text = str(unread) if unread < 100 else "99+"
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		badge.custom_minimum_size = Vector2(20, 20)
		badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		badge.mouse_filter = MOUSE_FILTER_IGNORE
		badge.add_theme_font_override("font", AppTheme.font(800))
		badge.add_theme_font_size_override("font_size", AppTheme.SIZE_CAPTION)
		badge.add_theme_color_override("font_color", AppTheme.TEXT)
		var pill := AppTheme.box(AppTheme.DANGER, 10, AppTheme.SURFACE_HIGH, 2)
		pill.content_margin_left = 5
		pill.content_margin_right = 5
		pill.content_margin_top = 0
		pill.content_margin_bottom = 0
		badge.add_theme_stylebox_override("normal", pill)
		photo_box.add_child(badge)
		badge.size = Vector2(maxf(20.0, badge.get_combined_minimum_size().x), 20.0)
		badge.position = Vector2(PHOTO - badge.size.x * 0.6, -badge.size.y * 0.3)

	var action := _action(id, status)
	if action != null:
		line.add_child(action)
	# Tocar no card (fora do botão) abre a conversa. Ao soltar: arrastar a lista
	# não abre nada.
	var press := Tap.Press.new()
	card.gui_input.connect(func(event: InputEvent) -> void:
		if press.feed(event):
			Sound.play(Sound.Cue.TAP)
			open_chat(id)
	)
	return card


func open_profile(id: String) -> FriendProfile:
	Sound.play(Sound.Cue.TAP)
	var profile := FriendProfile.new()
	profile.friend_id = id
	# Convidar volta para a lista (a escolha do jogo): fecha o perfil e a conversa
	# embaixo dele.
	profile.invite_requested.connect(func(friend: String) -> void:
		for child in get_children():
			if child is FriendProfile or child is FriendChat:
				child.close()
		_inviting = friend
		_fill()
	)
	add_child(profile)
	return profile


func open_chat(id: String) -> FriendChat:
	var chat := FriendChat.new()
	chat.friend_id = id
	chat.profile_requested.connect(open_profile)
	add_child(chat)
	return chat


## "Assistir" para quem está jogando algo que tem tela de espectador; "Convidar"
## para quem está online e fora de sala; nada para o resto.
func _action(id: String, status: Variant) -> Button:
	if not status is Dictionary or not Net.relay_available():
		return null
	var room := str(status.get("room", ""))
	var button := Button.new()
	button.name = "Action"
	button.custom_minimum_size = Vector2(0, 40)
	button.size_flags_vertical = SIZE_SHRINK_CENTER
	if room.is_empty():
		button.text = "Convidar"
		button.theme_type_variation = &"PrimaryButton"
		button.pressed.connect(func() -> void:
			Sound.play(Sound.Cue.TAP)
			_inviting = id
			_fill()
		)
		return button
	if bool(status.get("playing", false)) and JoinPanel.WATCHABLE.has(StringName(str(status.get("game", "")))):
		button.text = "Assistir"
		button.theme_type_variation = &"GhostButton"
		button.pressed.connect(func() -> void:
			Sound.play(Sound.Cue.TAP)
			watch_requested.emit(room)
			close()
		)
		return button
	button.free()
	return null


func _open_panel() -> void:
	Sound.play(Sound.Cue.TAP)
	var panel := FriendsPanel.new()
	panel.closed.connect(Friends.refresh)
	add_child(panel)


func _padded(content: Control) -> MarginContainer:
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = SIZE_EXPAND_FILL
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, AppTheme.SPACE_L)
	margin.add_child(content)
	return margin


func _text(value: String, variation: StringName) -> Label:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if variation != &"":
		label.theme_type_variation = variation
	return label
