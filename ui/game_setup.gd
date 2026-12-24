class_name GameSetup
extends VBoxContainer

## Como jogar este jogo: o modo, os ajustes do modo e o botão que termina.
##
## É o miolo da página do jogo (`scenes/game_page.tscn`). O modo é um cartão por
## opção no topo (`ModeCard`) e os ajustes **daquele modo** ficam logo abaixo.
##
## Abre no modo em que o jogo foi jogado da última vez (`Prefs.last_mode`), e na
## primeira vez no que começa na hora: contra o bot. Jogo repetido são dois
## toques — o bloco e o botão.
##
## Cada seção aparece só onde significa alguma coisa: damas não pergunta ritmo,
## uma partida contra o bot não pergunta quem pode entrar, e o Ludo não pergunta
## quantos são. Uma escolha oferecida onde ela não vale é pior que escolha
## nenhuma — o jogador mexe nela, nada acontece, e passa a desconfiar do resto.
##
## **Não navega.** Avisa `confirmed(mode)`, e o caminho de verdade está em
## [method launch].

signal confirmed(mode: int)

const PAIRING_SCENE := "res://scenes/pairing.tscn"

var mode := Game.Mode.HOTSEAT
var game_id: StringName = &""
## O botão de começar. Fora da coluna: a página o põe no rodapé, à vista por mais
## que os ajustes rolem.
var start: Button = null

## Um cartão por modo, na ordem de `_modes`.
var _mode_box: VBoxContainer = null
var _modes: Array[int] = []
var _sections := {}
var _players: HBoxContainer = null
var _clock: VBoxContainer = null
var _formats: GridContainer = null
var _teams: HBoxContainer = null
var _levels: HBoxContainer = null
var _title_label: Label = null
var _elo_label: Label = null
var _sides: HBoxContainer = null
var _opponent: HBoxContainer = null
var _visibility: HBoxContainer = null
## O campeonato de kart: a escolha entre ele e a corrida avulsa, e as pistas sorteadas.
var _kinds: HBoxContainer = null
var _races: VBoxContainer = null
## O kart contra bots: itens na corrida ou não e, no app de teste, o lugar do botão deles.
var _items: HBoxContainer = null
var _item_button: HBoxContainer = null
## O botão da garagem do kart, que diz as peças em uso.
var _garage: Button = null
var _cup: KartCup = null
## O que a sala correria: o guardado é só contra bots.
var _room_cup: KartCup = null
var _cup_on := false
## O campeonato mostrado veio do disco: ficou no meio e continua de onde parou.
var _cup_saved := false
var _unavailable: Label = null


## Os modos que este jogo oferece **neste build**, na ordem da página. Duas
## perguntas separadas: o catálogo aceita o modo, e o aparelho consegue executá-lo
## (uma sala precisa de servidor).
static func modes_for(id: StringName) -> Array[int]:
	# Do que começa na hora para o que precisa de mais gente: bot, mesmo celular,
	# sala. Lista aqui dentro e não em constante: `Game` é autoload, e autoload não
	# entra em constante.
	var order: Array[int] = [Game.Mode.SOLO, Game.Mode.TRAINING, Game.Mode.HOTSEAT, Game.Mode.ONLINE]
	var available: Array[int] = []
	for candidate in order:
		if Game.mode_available(candidate, id):
			available.append(candidate)
	return available


## O caminho depois do botão.
static func launch(tree: SceneTree, chosen_mode: int) -> void:
	if chosen_mode == Game.Mode.ONLINE:
		Game.mode = Game.Mode.ONLINE
		Game.role = Game.Role.HOST
		tree.change_scene_to_file(PAIRING_SCENE)
		return
	if chosen_mode == Game.Mode.TRAINING:
		Game.start_training(Game.game_id)
	elif chosen_mode == Game.Mode.SOLO:
		Game.start_solo(Game.game_id)
	else:
		Game.start_hotseat(Game.game_id)
	tree.change_scene_to_file(Game.match_scene())


func _init() -> void:
	add_theme_constant_override("separation", AppTheme.SPACE_M)

	_mode_box = VBoxContainer.new()
	_mode_box.add_theme_constant_override("separation", AppTheme.SPACE_S)
	add_child(_mode_box)

	_players = HBoxContainer.new()
	_players.add_theme_constant_override("separation", AppTheme.SPACE_S)
	add_child(_wrap("players", "Jogadores", _players))

	_clock = VBoxContainer.new()
	_clock.add_theme_constant_override("separation", AppTheme.SPACE_S)
	add_child(_wrap("clock", "Ritmo", _clock))

	_kinds = HBoxContainer.new()
	_kinds.add_theme_constant_override("separation", AppTheme.SPACE_S)
	add_child(_wrap("kind", "O que correr", _kinds))

	_garage = _chip("", _open_garage)
	_garage.theme_type_variation = &"ChipButton"
	add_child(_wrap("garage", "Seu kart", _garage))

	_formats = GridContainer.new()
	_formats.columns = 2
	_formats.add_theme_constant_override("h_separation", AppTheme.SPACE_S)
	_formats.add_theme_constant_override("v_separation", AppTheme.SPACE_S)
	add_child(_wrap("format", "Formato", _formats))

	_teams = HBoxContainer.new()
	_teams.add_theme_constant_override("separation", AppTheme.SPACE_S)
	add_child(_wrap("teams", "Se entrar só mais uma pessoa", _teams))

	_opponent = HBoxContainer.new()
	_opponent.add_theme_constant_override("separation", AppTheme.SPACE_S)
	add_child(_wrap("opponent", "Do outro lado", _opponent))

	_levels = HBoxContainer.new()
	_levels.add_theme_constant_override("separation", AppTheme.SPACE_S)
	add_child(_wrap("level", "Nível do bot", _levels))

	_items = HBoxContainer.new()
	_items.add_theme_constant_override("separation", AppTheme.SPACE_S)
	add_child(_wrap("items", "Itens", _items))

	_item_button = HBoxContainer.new()
	_item_button.add_theme_constant_override("separation", AppTheme.SPACE_S)
	add_child(_wrap("item_button", "Botão do item (só no teste)", _item_button))

	_races = VBoxContainer.new()
	_races.add_theme_constant_override("separation", AppTheme.SPACE_S)
	add_child(_wrap("races", "As quatro corridas", _races))

	_sides = HBoxContainer.new()
	_sides.add_theme_constant_override("separation", AppTheme.SPACE_S)
	add_child(_wrap("side", "Você joga de", _sides))

	_visibility = HBoxContainer.new()
	_visibility.add_theme_constant_override("separation", AppTheme.SPACE_S)
	add_child(_wrap("visibility", "Quem pode entrar", _visibility))

	_unavailable = Label.new()
	_unavailable.theme_type_variation = &"Hint"
	_unavailable.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_unavailable.visible = false
	add_child(_unavailable)

	start = Button.new()
	start.theme_type_variation = &"PrimaryButton"
	start.custom_minimum_size.y = 60
	start.add_theme_font_size_override("font_size", AppTheme.SIZE_DISPLAY_M + 2)
	start.pressed.connect(func() -> void:
		Prefs.remember_mode(game_id, mode)
		_choose_cup()
		confirmed.emit(mode)
	)


## Legenda mais grupo, guardados juntos: esconder a escolha sem esconder o rótulo
## dela deixaria um "Ritmo" flutuando sobre a seção seguinte.
func _wrap(key: String, caption: String, control: Control) -> VBoxContainer:
	var section := VBoxContainer.new()
	section.add_theme_constant_override("separation", AppTheme.SPACE_XS)
	var label := Label.new()
	label.text = caption.to_upper()
	label.theme_type_variation = &"Caption"
	section.add_child(label)
	section.add_child(control)
	_sections[key] = section
	return section


func _section(key: String) -> Control:
	return _sections.get(key) as Control


## Mostra as escolhas de `id`. Chamar de novo troca de jogo ou refaz as mesmas.
func setup(id: StringName, preferred_mode := -1) -> void:
	game_id = id
	Game.game_id = id
	_modes = modes_for(id)

	_clear(_mode_box)
	for candidate in _modes:
		var card := ModeCard.new()
		var words := _mode_words(candidate, id)
		card.badge = words[0]
		card.badge_color = words[1]
		card.title = words[2]
		card.detail = words[3]
		card.pressed.connect(select_mode.bind(candidate))
		_mode_box.add_child(card)
	# Um modo só não é escolha: o cartão sairia marcado e sozinho.
	_mode_box.visible = _modes.size() > 1
	_unavailable.visible = _modes.is_empty()
	_unavailable.text = (
		Game.off_notice(id) if Game.is_off(id) else "Este jogo não tem nenhum modo disponível neste build."
	)
	start.disabled = _modes.is_empty()

	_build_players()
	_build_clock()
	_build_formats()
	_build_cup()
	_build_teams()
	_build_levels()
	_build_sides()
	_build_opponent()
	_build_visibility()

	# Quem pediu um modo manda (o convite de amigo pede Online); depois vem o
	# último modo deste jogo; e na primeira vez, o primeiro da lista.
	var wanted := Game.Mode.HOTSEAT
	if preferred_mode in _modes:
		wanted = preferred_mode
	elif Prefs.last_mode(id) in _modes:
		wanted = Prefs.last_mode(id)
	elif not _modes.is_empty():
		wanted = _modes[0]
	select_mode(wanted)


func select_mode(chosen: int) -> void:
	mode = chosen
	for index in _mode_box.get_child_count():
		(_mode_box.get_child(index) as ModeCard).chosen = _modes[index] == chosen
	var online := chosen == Game.Mode.ONLINE
	var solo := chosen == Game.Mode.SOLO
	var training := chosen == Game.Mode.TRAINING
	# Nível e cor só existem onde há escolha: o bot do Ludo é uma heurística fixa,
	# e lá as cores são quatro e vêm do assento, não de um par de botões.
	var tunable := (solo or (training and Game.training_bot)) and Game.bot_levels(game_id)
	_section("players").visible = not Game.players_range(game_id).is_empty()
	# Treino não tem relógio: é para pensar e voltar atrás.
	_section("clock").visible = Game.supports_clock(game_id) and not training
	_section("opponent").visible = training
	var cup := _cup_chosen()
	_section("kind").visible = (solo or online) and game_id == Game.KART
	_section("races").visible = cup
	_section("garage").visible = game_id == Game.KART
	# Em rede os itens ainda não existem.
	_section("items").visible = solo and game_id == Game.KART
	_section("item_button").visible = _section("items").visible and OS.is_debug_build() and Prefs.kart_items()
	if cup:
		_fill_races()
	_section("format").visible = not Game.formats_of(game_id).is_empty() and not cup
	_section("teams").visible = online and game_id == Game.VOLLEY
	# Na sala de um jogo com bots de nível (kart, vôlei), quem abre escolhe o das cadeiras vazias.
	# O campeonato que ficou no meio já tem o seu.
	_section("level").visible = (tunable and not (cup and _cup_saved)) or (online and Game.bot_levels(game_id) and Game.players_of(game_id) > 2)
	# Brancas e pretas só nos jogos em que a moeda as decide: o kart tem nível e não
	# tem lado.
	_section("side").visible = tunable and Game.entry_of(game_id).get("coin_toss", false)
	_section("visibility").visible = online
	# O botão diz o que vai acontecer, com as palavras do cartão escolhido.
	start.visible = not Game.is_off(game_id)
	if not start.visible:
		for section: Control in _sections.values():
			section.visible = false
	if cup and solo:
		start.text = "Continuar campeonato" if _cup_saved else "Começar campeonato"
		return
	start.text = "Criar sala" if online else ("Jogar contra o bot" if solo else ("Treinar" if training else "Jogar aqui"))


## O selo, a cor dele, o nome e a linha de um modo: [selo, cor, título, detalhe].
func _mode_words(candidate: int, id: StringName) -> Array:
	var many := Game.players_of(id) > 2
	match candidate:
		Game.Mode.ONLINE:
			return ["Sala", AppTheme.GAME_COLORS["battleship"], "Online", "Cria uma sala e chama por código"]
		Game.Mode.TRAINING:
			return [
				"Treino", AppTheme.GAME_COLORS["checkers"],
				"Treino", "Volta lances e vê a nota de cada um",
			]
		Game.Mode.SOLO:
			return [
				"Bot", AppTheme.GAME_COLORS["chess"],
				"Contra bots" if many else "Contra o bot", "Começa na hora, sem esperar ninguém",
			]
		_:
			return [
				"1x1" if not many else "Mesa", AppTheme.GAME_COLORS["ludo"],
				"No mesmo celular", "Passa o aparelho a cada jogada",
			]


## "2 jogadores · tabuleiro", para o cabeçalho da página.
static func meta_text(id: StringName) -> String:
	if Game.is_off(id):
		return "Em manutenção"
	var span := Game.players_range(id)
	var players := (
		choices_text(id) + " jogadores" if not span.is_empty()
		else "%d jogadores" % Game.players_of(id)
	)
	var category := ""
	for entry: Dictionary in Game.CATEGORIES:
		if entry["id"] == Game.category_of(id):
			category = String(entry["label"]).to_lower()
	return players if category.is_empty() else "%s · %s" % [players, category]


## "2 a 6" onde a mesa é um intervalo, "2 ou 4" onde ela é uma lista curta.
static func choices_text(id: StringName) -> String:
	var choices := Game.players_choices(id)
	if choices.size() == 2 and int(choices[1]) - int(choices[0]) > 1:
		return "%d ou %d" % [int(choices[0]), int(choices[1])]
	return "%d a %d" % [int(choices[0]), int(choices[choices.size() - 1])]


## Os botões saem das listas do catálogo, e não desenhados um a um: acrescentar um
## ritmo ou um formato passa a ser uma linha de lista, sem mexer em layout.
func _chip(label: String, on_press: Callable) -> Button:
	var button := Button.new()
	button.text = label
	button.custom_minimum_size = Vector2(0, 46)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", AppTheme.SIZE_BODY)
	button.pressed.connect(on_press)
	return button


## Os botões do grupo em ordem, mesmo quando vêm em linhas (o ritmo).
func _mark(group: Node, index: int) -> void:
	var buttons := group.find_children("*", "Button", true, false)
	for position in buttons.size():
		var button: Button = buttons[position]
		button.theme_type_variation = &"ChipSelected" if position == index else &"ChipButton"


func _clear(group: Node) -> void:
	for child in group.get_children():
		group.remove_child(child)
		child.queue_free()


func _build_players() -> void:
	_clear(_players)
	for count: int in Game.players_choices(game_id):
		_players.add_child(_chip(str(count), _select_players.bind(count)))
	if not Game.players_choices(game_id).is_empty():
		_select_players(Game.players_of(game_id))


func _select_players(count: int) -> void:
	Game.table_size = count
	var choices := Game.players_choices(game_id)
	if choices.is_empty():
		return
	_mark(_players, choices.find(count))


func _build_clock() -> void:
	_clear(_clock)
	if not Game.supports_clock(game_id):
		return
	# Linhas cheias, e não grade: cinco ritmos numa grade de três deixavam a
	# segunda linha com dois chips e um buraco no lugar do terceiro. Em linhas,
	# cada uma se estica até a borda — três em cima, dois embaixo, sem vão.
	var count := Game.TIME_CONTROLS.size()
	var per_row := ceili(float(count) / ceili(count / 3.0))
	var row: HBoxContainer = null
	for index in count:
		if index % per_row == 0:
			row = HBoxContainer.new()
			row.add_theme_constant_override("separation", AppTheme.SPACE_S)
			_clock.add_child(row)
		row.add_child(_chip(str(Game.TIME_CONTROLS[index]["label"]), _select_clock.bind(index)))
	_select_clock(Game.time_control)


func _select_clock(index: int) -> void:
	Game.time_control = index
	_mark(_clock, index)


func _build_formats() -> void:
	_clear(_formats)
	var formats := Game.formats_of(game_id)
	# As pistas do kart são cartões com miniatura, três por linha; os outros formatos, chips.
	var tracks: bool = not formats.is_empty() and formats[0].has("track")
	_formats.columns = 3 if tracks else 2
	(_section("format").get_child(0) as Label).text = "PISTA" if tracks else ("PONTOS" if game_id == Game.VOLLEY else "FORMATO")
	for index in formats.size():
		var chip := _chip(str(formats[index]["label"]), _select_format.bind(index))
		if tracks:
			_picture(chip, formats[index]["track"])
		_formats.add_child(chip)
	if not formats.is_empty():
		_select_format(_format_index())


## A miniatura de uma pista de kart em cima do nome dela.
func _picture(chip: Button, track: String) -> void:
	chip.icon = load("res://assets/kart/tracks/%s.png" % track)
	chip.expand_icon = true
	chip.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	chip.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	chip.custom_minimum_size.y = 112


## Corrida ou campeonato. A página abre no campeonato que ficou no meio, ou no último
## escolhido; o sorteio vale enquanto ela estiver aberta.
func _build_cup() -> void:
	_clear(_kinds)
	_clear(_items)
	_clear(_item_button)
	if game_id != Game.KART:
		return
	# As pistas enchem a página: o nível vem antes, para não ficar escondido embaixo delas.
	move_child(_section("level"), _section("kind").get_index() + 1)
	move_child(_section("items"), _section("level").get_index() + 1)
	move_child(_section("item_button"), _section("items").get_index() + 1)
	_items.add_child(_chip("Ligados", _select_items.bind(true)))
	_items.add_child(_chip("Desligados", _select_items.bind(false)))
	_mark(_items, int(not Prefs.kart_items()))
	_item_button.add_child(_chip("Perto do ▲", _select_item_button.bind(false)))
	_item_button.add_child(_chip("Perto do volante", _select_item_button.bind(true)))
	_mark(_item_button, int(Prefs.kart_item_left()))
	_show_parts()
	_kinds.add_child(_chip("Corrida", _select_cup.bind(false)))
	_kinds.add_child(_chip("Campeonato", _select_cup.bind(true)))
	if _cup == null:
		_cup = KartCup.restore(Prefs.kart_cup())
		_cup_saved = _cup != null
		_cup_on = _cup_saved or Game.kart_cup != null
		if not _cup_saved:
			_draw_cup()
		_room_cup = KartCup.new(randi_range(1, 1 << 20), Game.bot_level)
	_mark(_kinds, int(_cup_on))


func _select_items(on: bool) -> void:
	Prefs.set_kart_items(on)
	_mark(_items, int(not on))
	select_mode(mode)


## Qual dos dois lugares do botão fica se decide no celular; depois disto, a escolha sai.
func _select_item_button(left: bool) -> void:
	Prefs.set_kart_item_left(left)
	_mark(_item_button, int(left))


func _open_garage() -> void:
	Sound.play(Sound.Cue.TAP)
	# As peças já valem a cada toque: ao fechar, só o botão muda.
	KartGarage.open(RulesPage.host_of(self)).closed.connect(_show_parts)


func _show_parts() -> void:
	var picks := KartTune.picks(str(Account.look.get(Cosmetics.KART_PARTS, "")))
	var words := range(picks.size()).map(func(slot: int) -> String:
		return "%s %s" % [KartTune.SLOTS[slot]["label"], KartTune.SLOTS[slot]["parts"][picks[slot]]["label"]])
	_garage.text = " · ".join(words) if picks.any(func(pick: int) -> bool: return pick > 0) else "Montar o kart"


func _draw_cup() -> void:
	_cup = KartCup.new(randi_range(1, 1 << 20), Game.bot_level)
	_cup_saved = false


func _cup_chosen() -> bool:
	return _cup_on and mode in [Game.Mode.SOLO, Game.Mode.ONLINE] and game_id == Game.KART


func _select_cup(on: bool) -> void:
	_cup_on = on
	_mark(_kinds, int(on))
	select_mode(mode)


## As pistas do campeonato, na ordem. No que ficou no meio, as que já foram ficam
## apagadas, e uma linha diz como está a tabela. O da sala é outro, sempre novo.
func _fill_races() -> void:
	_clear(_races)
	var online := mode == Game.Mode.ONLINE
	var cup := _room_cup if online else _cup
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", AppTheme.SPACE_S)
	grid.add_theme_constant_override("v_separation", AppTheme.SPACE_S)
	for index in KartCup.RACES:
		var entry: Dictionary = Game.KART_TRACKS[cup.tracks[index]]
		var card := _chip("%d. %s" % [index + 1, entry["label"]], func() -> void: pass)
		_picture(card, entry["track"])
		card.theme_type_variation = &"ChipButton"
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if index < cup.rounds.size():
			card.modulate.a = 0.4
		grid.add_child(card)
	if _cup_saved and not online:
		var note := Label.new()
		note.theme_type_variation = &"Hint"
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var me := KartCup.POINTS.size() - 1
		note.text = "Próxima: corrida %d de %d, no nível %s." % [_cup.rounds.size() + 1, KartCup.RACES, Bot.level_label(Game.KART, _cup.level)]
		if not _cup.rounds.is_empty():
			note.text += " Você está em %dº, com %d pontos." % [_cup.standings().find(me) + 1, _cup.points_of(me)]
		_races.add_child(note)
		var other := _chip("Sortear outro campeonato", func() -> void:
			_draw_cup()
			select_mode(mode))
		other.theme_type_variation = &"GhostButton"
		_races.add_child(other)
	_races.add_child(grid)


## Leva a escolha para a corrida. O campeonato novo toma o lugar do guardado só aqui.
func _choose_cup() -> void:
	Game.kart_cup = null
	if not _cup_chosen():
		return
	if mode == Game.Mode.ONLINE:
		Game.kart_cup = _room_cup
		return
	Game.kart_cup = _cup
	if _cup_saved:
		Game.bot_level = _cup.level
	_cup.level = Game.bot_level
	Prefs.set_kart_cup(_cup.save())


## O que fica guardado é o **valor** — o número de rodadas, a regra da sinuca —, e
## não o índice: é ele que as regras leem e que viaja pela rede, e guardar o índice
## obrigaria os dois lados a concordar sobre a ordem de uma lista de tela.
func _format_index() -> int:
	var formats := Game.formats_of(game_id)
	var wanted := Game.format_value(game_id)
	for index in formats.size():
		if int(formats[index]["value"]) == wanted:
			return index
	return 0


func _select_format(index: int) -> void:
	var formats := Game.formats_of(game_id)
	if formats.is_empty():
		return
	var safe := clampi(index, 0, formats.size() - 1)
	Game.set_format(int(formats[safe]["value"]), game_id)
	_mark(_formats, safe)


## A sala de vôlei com duas pessoas: do mesmo lado da rede, ou uma de cada lado.
func _build_teams() -> void:
	_clear(_teams)
	_teams.add_child(_chip("Juntos", _select_teams.bind(false)))
	_teams.add_child(_chip("Rivais", _select_teams.bind(true)))
	_select_teams(Game.volley_rivals)


func _select_teams(rivals: bool) -> void:
	Game.volley_rivals = rivals
	_mark(_teams, int(rivals))


func _build_levels() -> void:
	_clear(_levels)
	if not Game.bot_levels(game_id):
		return
	if game_id == Game.CHESS:
		_build_titles()
		return
	for index in Bot.LEVELS.size():
		_levels.add_child(_chip(Bot.level_label(game_id, index), _select_level.bind(index)))
	_select_level(Game.bot_level)


func _select_level(index: int) -> void:
	Game.bot_level = index
	_mark(_levels, index)


## Xadrez: oito títulos não cabem como chips numa linha, então é um seletor —
## − título e Elo + —, do iniciante ao grande mestre.
func _build_titles() -> void:
	_title_label = Label.new()
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.add_theme_font_override("font", AppTheme.font(800))
	_title_label.add_theme_font_size_override("font_size", AppTheme.SIZE_BODY)
	_elo_label = Label.new()
	_elo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_elo_label.theme_type_variation = &"Caption"
	var middle := VBoxContainer.new()
	middle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	middle.alignment = BoxContainer.ALIGNMENT_CENTER
	middle.add_child(_title_label)
	middle.add_child(_elo_label)
	var down := _chip("−", func(): _select_title(Game.chess_level - 1))
	var up := _chip("+", func(): _select_title(Game.chess_level + 1))
	for arrow in [down, up]:
		arrow.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		arrow.custom_minimum_size = Vector2(56, 46)
		arrow.add_theme_font_size_override("font_size", AppTheme.SIZE_DISPLAY_L)
	_levels.add_child(down)
	_levels.add_child(middle)
	_levels.add_child(up)
	_select_title(Game.chess_level)


func _select_title(index: int) -> void:
	Game.chess_level = clampi(index, 0, Bot.CHESS_LEVELS.size() - 1)
	_title_label.text = Bot.level_label(Game.CHESS, Game.chess_level)
	_elo_label.text = Bot.level_elo(Game.CHESS, Game.chess_level)
	_levels.get_child(0).disabled = Game.chess_level == 0
	_levels.get_child(2).disabled = Game.chess_level == Bot.CHESS_LEVELS.size() - 1


func _build_sides() -> void:
	_clear(_sides)
	if not Game.bot_levels(game_id):
		return
	_sides.add_child(_chip("Brancas", _select_side.bind(Board.Side.WHITE)))
	_sides.add_child(_chip("Pretas", _select_side.bind(Board.Side.BLACK)))
	_select_side(Board.opponent(Game.bot_side))


## A cor escolhida é a do **jogador**; o que fica guardado é a do bot. Guardar a do
## bot é o que faz `Game.bot_turn()` responder sem precisar saber quem é quem.
func _select_side(side: int) -> void:
	Game.bot_side = Board.opponent(side)
	_mark(_sides, 0 if side == Board.Side.WHITE else 1)


func _build_opponent() -> void:
	_clear(_opponent)
	_opponent.add_child(_chip("Bot", _select_opponent.bind(true)))
	_opponent.add_child(_chip("Ninguém, jogo os dois", _select_opponent.bind(false)))
	_select_opponent(Game.training_bot)


func _select_opponent(bot: bool) -> void:
	Game.training_bot = bot
	_mark(_opponent, 0 if bot else 1)
	# Nível e cor aparecem ou somem junto.
	if mode == Game.Mode.TRAINING:
		select_mode(mode)


func _build_visibility() -> void:
	_clear(_visibility)
	_visibility.add_child(_chip("Só com o código", _select_visibility.bind(false)))
	_visibility.add_child(_chip("Qualquer um", _select_visibility.bind(true)))
	_select_visibility(Game.listed_room)


## Privada é o padrão, e continua sendo depois de cada partida: o código é um
## segredo, e quem abre para um amigo não deve receber um estranho por não ter
## reparado numa opção.
func _select_visibility(listed: bool) -> void:
	Game.listed_room = listed
	_mark(_visibility, 1 if listed else 0)
