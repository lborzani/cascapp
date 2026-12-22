extends Control

## A página de um jogo (`Game.game_id`): tudo o que se decide antes de jogar.
##
## Uma cena só para todos: o que muda de um jogo para o outro vem do catálogo, e
## acrescentar um jogo continua sendo acrescentar uma entrada em `Game.GAMES`.
##
## A faixa na cor do jogo diz onde se está; os modos e os ajustes (`GameSetup`)
## rolam; o botão de começar fica no rodapé, sempre à vista.
##
## É a tela anterior da sala e da partida: quem sai de uma delas volta para cá
## (`Nav.GAME_SCENE`), e daqui para a coleção.

const JOIN_SCENE := "res://scenes/join.tscn"

var setup: GameSetup = null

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
		card.resume_pressed.connect(_rejoin)
		%Content.add_child(card)
	elif card != null:
		card.free()

	setup = GameSetup.new()
	setup.confirmed.connect(_launch)
	%Content.add_child(setup)
	%Footer.add_child(setup.start)

	# O convite da gaveta de amigos já escolheu o modo: numa sala.
	_show_game(Game.Mode.ONLINE if not Friends.pending_invite.is_empty() else -1)
	# O jogo pode sair do ar, ou voltar, com a página dele na tela.
	Account.games_changed.connect(func() -> void: _show_game(setup.mode))
	Account.fetch_games()


## Só quem vai abrir a sala leva o convite adiante. Voltar, jogar de outro jeito
## ou aceitar o convite de outra pessoa desiste dele.
func _exit_tree() -> void:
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


## Pela tela de entrar, como na inicial: é ela que sabe esperar a mesa responder.
func _rejoin(game_id: StringName, code: String) -> void:
	if _leaving:
		return
	_leaving = true
	Game.join_info = {"game": game_id, "code": code}
	get_tree().change_scene_to_file(JOIN_SCENE)


func go_back() -> void:
	if _leaving:
		return
	_leaving = true
	get_tree().change_scene_to_file(Nav.MENU_SCENE)
