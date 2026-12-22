extends Control

## A página de um jogo (`Game.game_id`): tudo o que se decide antes de jogar.
##
## Uma cena só para todos: o que muda de um jogo para o outro vem do catálogo, e
## acrescentar um jogo continua sendo acrescentar uma entrada em `Game.GAMES`.
##
## A faixa na cor do jogo diz onde se está; os modos e os ajustes (`GameSetup`)
## rolam, com os amigos online e as salas abertas do jogo embaixo; o botão de
## começar fica no rodapé, sempre à vista.
##
## É a tela anterior da sala e da partida: quem sai de uma delas volta para cá
## (`Nav.GAME_SCENE`), e daqui para a coleção.

const JOIN_SCENE := "res://scenes/join.tscn"

const FRIEND_PHOTO := 52.0
const FRIEND_WIDTH := 84.0

var setup: GameSetup = null
var rooms: RoomList = null

## Os amigos online e as salas: só existem onde o jogo tem partida em rede.
var _online := VBoxContainer.new()
var _friends := VBoxContainer.new()
var _friend_row := HFlowContainer.new()
var _friends_empty: Label = null
var _rooms_header: Label = null
var _leaving := false


func _ready() -> void:
	# Window.theme não desce para os Controls; o tema entra pela raiz da cena.
	theme = AppTheme.shared()
	%BackButton.pressed.connect(go_back)
	%StarButton.pressed.connect(_toggle_favorite)
	%StarButton.draw.connect(func() -> void:
		GameTile.draw_star(%StarButton, %StarButton.size * 0.5, Prefs.is_favorite(Game.game_id), AppTheme.TEXT)
	)
	%RulesButton.pressed.connect(open_rules)
	%Art.draw.connect(_draw_art)
	AppTheme.band_back(%BackButton)
	AppTheme.band_button(%StarButton)
	AppTheme.band_button(%RulesButton)
	%Title.add_theme_font_override("font", AppTheme.display(700))
	%Title.add_theme_font_size_override("font_size", AppTheme.SIZE_DISPLAY_XL)
	%Meta.add_theme_font_override("font", AppTheme.font(800))
	%Meta.add_theme_font_size_override("font_size", AppTheme.SIZE_BODY_S)

	# Quem caiu da partida e saiu dela chega aqui: a volta é oferecida na hora.
	var card := ResumeCard.pending()
	if card != null and card.game_id == Game.game_id:
		card.resume_pressed.connect(_enter_room)
		%Content.add_child(card)
	elif card != null:
		card.free()

	setup = GameSetup.new()
	setup.confirmed.connect(_launch)
	%Content.add_child(setup)
	%Footer.add_child(setup.start)
	_build_online()

	# O convite da gaveta de amigos já escolheu o modo: numa sala.
	_show_game(Game.Mode.ONLINE if not Friends.pending_invite.is_empty() else -1)
	# O jogo pode sair do ar, ou voltar, com a página dele na tela.
	Account.games_changed.connect(func() -> void: _show_game(setup.mode))
	Account.fetch_games()

	# Com a página aberta o app acompanha quem entra e sai.
	Friends.changed.connect(_fill_friends)
	Friends.watching = true
	Friends.refresh()
	_fill_friends()


## Só quem vai abrir a sala leva o convite adiante. Voltar, jogar de outro jeito
## ou aceitar o convite de outra pessoa desiste dele.
func _exit_tree() -> void:
	Friends.watching = false
	if Game.mode != Game.Mode.ONLINE:
		Friends.pending_invite = ""


func _show_game(mode: int) -> void:
	var ink := AppTheme.TEXT if Game.is_off(Game.game_id) else AppTheme.ACCENT_INK
	%Band.add_theme_stylebox_override("panel", AppTheme.band(_color()))
	%Title.text = Game.game_title()
	%Title.add_theme_color_override("font_color", ink)
	%Meta.text = GameSetup.meta_text(Game.game_id)
	%Meta.add_theme_color_override("font_color", ink)
	%StarButton.tooltip_text = "Favoritar %s" % Game.game_title()
	%RulesButton.visible = GameRulesDoc.load_for(Game.game_id) != null
	%Art.queue_redraw()
	setup.setup(Game.game_id, mode)
	_online.visible = Game.mode_available(Game.Mode.ONLINE, Game.game_id)
	rooms.set_process(_online.visible)
	%RoomsPill.visible = %RoomsPill.visible and _online.visible


## A cor do jogo, ou o cinza de quando ele está fora do ar, como no bloco.
func _color() -> Color:
	var color: Color = AppTheme.GAME_COLORS.get(String(Game.game_id), AppTheme.SURFACE_HIGH)
	return color.lerp(AppTheme.SURFACE_TOP, 0.75) if Game.is_off(Game.game_id) else color


func _draw_art() -> void:
	var ink := AppTheme.TEXT if Game.is_off(Game.game_id) else AppTheme.ACCENT_INK
	GameTile.draw_art(%Art, Game.game_id, %Art.size * 0.5, %Art.size.y * 0.4, ink, _color())


func _toggle_favorite() -> void:
	Prefs.toggle_favorite(Game.game_id)
	%StarButton.queue_redraw()


func open_rules() -> RulesPage:
	return RulesPage.open(self, Game.game_id)


func _launch(mode: int) -> void:
	if _leaving:
		return
	_leaving = true
	GameSetup.launch(get_tree(), mode)


# --- amigos e salas -----------------------------------------------------------


func _build_online() -> void:
	_online.add_theme_constant_override("separation", AppTheme.SPACE_L)
	%Content.add_child(_online)

	_friends.add_theme_constant_override("separation", AppTheme.SPACE_S)
	_online.add_child(_friends)
	_friends.add_child(_header("Chamar um amigo"))
	_friends_empty = Label.new()
	_friends_empty.theme_type_variation = &"Hint"
	_friends_empty.text = "Nenhum amigo livre online agora."
	_friends.add_child(_friends_empty)
	_friend_row.add_theme_constant_override("h_separation", AppTheme.SPACE_S)
	_friend_row.add_theme_constant_override("v_separation", AppTheme.SPACE_S)
	_friends.add_child(_friend_row)

	_rooms_header = _header("Salas abertas")
	_online.add_child(_rooms_header)
	rooms = RoomList.new()
	rooms.game_id = Game.game_id
	rooms.enter_requested.connect(_enter_room)
	rooms.watch_requested.connect(_watch_room)
	rooms.counted.connect(_on_rooms_counted)
	_online.add_child(rooms)

	# As salas ficam abaixo dos ajustes: a pílula na faixa diz que há gente
	# esperando sem empurrar os modos para baixo do dedo.
	AppTheme.band_button(%RoomsPill)
	%RoomsPill.pressed.connect(func() -> void:
		create_tween().tween_property(%Scroll, "scroll_vertical", int(_online.position.y + _rooms_header.position.y), Motion.ENTER_TIME)
	)


func _header(text: String) -> Label:
	var label := Label.new()
	label.theme_type_variation = &"SectionHeader"
	label.text = text
	return label


func _on_rooms_counted(count: int) -> void:
	%RoomsPill.visible = count > 0 and _online.visible
	%RoomsPill.text = " %d %s " % [count, "sala" if count == 1 else "salas"]


## Quem está online e fora de sala. Sem conta ou sem amigos a seção some: não há
## quem chamar, e adicionar amigo mora na gaveta.
func _fill_friends() -> void:
	for child in _friend_row.get_children():
		_friend_row.remove_child(child)
		child.queue_free()
	_friends.visible = not Friends.list.is_empty()
	for friend: Dictionary in Friends.sorted():
		var status: Variant = Friends.status_of(str(friend.get("id", "")))
		if status is Dictionary and str(status.get("room", "")).is_empty():
			_friend_row.add_child(_friend_tile(friend))
	_friends_empty.visible = _friend_row.get_child_count() == 0


func _friend_tile(friend: Dictionary) -> Button:
	var id := str(friend.get("id", ""))
	var look := Cosmetics.clean(friend.get("look", {}))
	var tile := Button.new()
	tile.set_meta(&"friend_id", id)
	tile.theme_type_variation = &"GhostButton"
	tile.focus_mode = Control.FOCUS_NONE
	tile.custom_minimum_size = Vector2(FRIEND_WIDTH, FRIEND_PHOTO + 36.0)
	tile.tooltip_text = "Chamar %s" % friend.get("name", "")
	var coaster := Coaster.new()
	coaster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	coaster.position = Vector2((FRIEND_WIDTH - FRIEND_PHOTO) * 0.5, 8.0)
	coaster.size = Vector2(FRIEND_PHOTO, FRIEND_PHOTO)
	coaster.player_name = str(friend.get("name", ""))
	coaster.photo = Account.portrait(id, str(friend.get("avatar", "")), look)
	coaster.frame = Cosmetics.frame_of(look)
	tile.add_child(coaster)
	var name_label := Label.new()
	name_label.text = str(friend.get("name", ""))
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.add_theme_font_override("font", AppTheme.font(800))
	name_label.add_theme_font_size_override("font_size", AppTheme.SIZE_CAPTION)
	name_label.position = Vector2(4.0, FRIEND_PHOTO + 11.0)
	name_label.size = Vector2(FRIEND_WIDTH - 8.0, 20.0)
	tile.add_child(name_label)
	tile.pressed.connect(_invite.bind(id))
	return tile


## Abre uma sala privada com os ajustes da página; o convite sai quando ela
## existir no servidor (`scenes/pairing.gd`).
func _invite(friend_id: String) -> void:
	if _leaving:
		return
	Friends.pending_invite = friend_id
	Game.listed_room = false
	_launch(Game.Mode.ONLINE)


func _watch_room(code: String) -> void:
	_join({"code": code, "watch": true})


func _enter_room(game_id: StringName, code: String) -> void:
	_join({"game": game_id, "code": code})


## Pela tela de entrar, como na inicial: é ela que sabe esperar a mesa responder.
func _join(info: Dictionary) -> void:
	if _leaving:
		return
	_leaving = true
	Game.join_info = info
	get_tree().change_scene_to_file(JOIN_SCENE)


func go_back() -> void:
	if _leaving:
		return
	_leaving = true
	get_tree().change_scene_to_file(Nav.MENU_SCENE)
