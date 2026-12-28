extends Control

## A aba Jogos: a coleção, com os favoritos na frente.
##
## ## O que a tela é
##
## O cabeçalho com o logo e o nome de quem está jogando, o cartão de voltar para a
## partida guardada (quando há uma), a grade de jogos e as abas na base. Escolher
## um jogo abre a **página dele** (`scenes/game_page.tscn`), com o modo e os
## ajustes.
##
## ## Grade de blocos na cor do jogo
##
## Foi lista, grade de três colunas e cardápio em linhas. A grade de três
## quebrava "Batalha Naval" em duas linhas; o cardápio lia bem e não convidava.
## Duas colunas resolvem os dois: o nome cabe inteiro, e cada jogo tem cor e
## tamanho de coisa que se quer tocar (`GameTile`).
##
## Na tela larga (computador, navegador, tablet deitado: `AppTabs.is_wide`) a
## grade tem quatro colunas. Com duas, cada bloco teria 500 px de largura para 112
## de altura: uma faixa de cor com o nome perdido num canto.
##
## Os favoritos vêm na frente da grade, e a estrela mora no canto do bloco.
##
## Na tela larga, à direita do catálogo, ficam os amigos e as missões de hoje
## (`MenuAside`): o que no celular são as gavetas da barra de cima.
##
## ## Para onde esta tela leva
##
## Para a página do jogo, para as outras duas abas, e para a partida guardada. Ela
## é a raiz: o gesto de voltar fecha as camadas que estiverem abertas e, sem
## nenhuma, sai do app — é o que o Android promete quando não sobrou tela.
##
## Acrescentar um jogo continua sendo acrescentar uma entrada em `Game.GAMES`.

const JOIN_SCENE := "res://scenes/join.tscn"
const SETTINGS_SCENE := "res://scenes/settings.tscn"
const SHOP_SCENE := "res://scenes/shop.tscn"
## Quanto a conversa aberta pela notificação espera a conta entrar.
const CHAT_WAIT_SECONDS := 10.0

## Duas colunas de favorito: o cartão precisa de largura para a peça aparecer, e
## três deles num celular de 432 px voltariam ao problema da grade.
## Altura do bloco de destaque, o primeiro da grade quando a conta é ímpar.
const FEATURED_HEIGHT := 116.0
## Colunas da grade no celular e na tela larga.
const COLUMNS := 2
const WIDE_COLUMNS := 4
## O bloco mais estreito em que o nome mais comprido cabe (`GameTile.TITLE_MIN`).
const TILE_MIN_WIDTH := 136.0

var _leaving := false
## A tela de versão nova obrigatória, enquanto está na tela.
var _gate: UpdateGate = null
## Os presentes que o menu já avisou nesta sessão (ver `_show_gifts`).
static var _gifts_seen: Array = []
## Com quantas colunas a grade foi montada, para remontar só quando isso muda.
var _columns := 0
## A coluna da direita, enquanto a tela está larga.
var _aside: MenuAside = null
var _missions: MissionsPanel = null
var _toast: Banner = null
## O convite para proteger a conta, e o `EmailPanel` que ele abre.
var _nudge: BottomSheet = null
var _email: EmailPanel = null


func _ready() -> void:
	# Chegou ao menu: a versão baixada por OTA, se houver, abre (`Patcher`).
	Patcher.confirm()
	# Window.theme não desce para os Controls; o tema entra pela raiz da cena.
	theme = AppTheme.shared()
	Game.reset_to_menu()
	if _resume_pending_scan():
		return

	%AppBar.greet(Prefs.player_name(), Account.local_portrait())
	%AppBar.action_pressed.connect(_open_settings)
	%AppBar.friends_pressed.connect(_open_friends)
	%AppBar.coins_pressed.connect(_open_shop)
	%AppBar.missions_pressed.connect(_open_missions.bind(""))
	%AppBar.set_missions_ready(Account.missions_ready())
	Account.missions_changed.connect(func() -> void: %AppBar.set_missions_ready(Account.missions_ready()))
	Account.missions_changed.connect(_show_events)
	_show_events()
	# Quem volta de uma partida andou nas missões, e o evento pode ter começado.
	Account.fetch_missions()
	%AppBar.set_coins(Account.coins)
	Account.wallet_changed.connect(func() -> void: %AppBar.set_coins(Account.coins))
	# Foto trocada na aba Você, ou baixada da conta depois de reinstalar.
	Account.avatar_changed.connect(func() -> void: %AppBar.greet(Prefs.player_name(), Account.local_portrait()))

	# A pílula dos amigos acompanha quem está online, sem abrir a gaveta.
	var count_online := func() -> void:
		%AppBar.set_online(Friends.online.size())
		%AppBar.set_alerts(Friends.alerts())
	Friends.changed.connect(count_online)
	count_online.call()

	%Tabs.current = AppTabs.GAMES
	# Sem servidor de partidas não há sala para procurar. A aba continua lá,
	# apagada: uma aba que some parece uma aba que foi removida.
	if not Net.relay_available():
		%Tabs.disabled = [AppTabs.ONLINE] as Array[StringName]
	%Tabs.picked.connect(_go_tab)
	%Tabs.docked.connect(_dock_aside)

	_fill_games()
	Account.games_changed.connect(_fill_games)
	# A janela do computador muda de largura com o app aberto: a grade acompanha.
	get_viewport().size_changed.connect(func() -> void:
		if is_inside_tree() and grid_columns(get_viewport_rect().size) != _columns:
			_fill_games()
	)
	_offer_rejoin()
	_greet()
	# O bônus do dia chega pela entrada na conta, antes ou depois do menu abrir.
	Account.wallet_changed.connect(_show_daily)
	_show_daily()
	Account.gifts_changed.connect(_show_gifts)
	_show_gifts()
	_check_update()
	_open_chat_launch()
	_show_news()
	# A conta entra depois do menu abrir na abertura fria: o convite espera ela.
	Account.signed_in_changed.connect(func(now: bool) -> void:
		if now:
			_nudge_protect()
	)
	_nudge_protect()


# --- catálogo -----------------------------------------------------------------


## A coleção inteira vem de `Game.GAMES`, e não de cartões desenhados na cena.
##
## Uma grade de blocos, sem filtro nem categoria: a coleção cabe numa tela, e um
## filtro para sete jogos esconde mais do que acha. Os favoritos vêm primeiro, na
## ordem em que foram guardados.
func _fill_games() -> void:
	# `remove_child` antes do `queue_free`: o segundo só apaga no fim do quadro.
	for child in %GameList.get_children():
		%GameList.remove_child(child)
		child.queue_free()

	var ids: Array[StringName] = Game.favorite_games()
	for id in Game.games_in():
		if not ids.has(id):
			ids.append(id)
	_show_count(ids.size())
	if ids.is_empty():
		_add_hint("Nenhum jogo disponível neste aparelho.")
		return

	_columns = grid_columns(get_viewport_rect().size)
	var lead := featured_count(ids.size(), _columns)
	if lead > 0:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", AppTheme.SPACE_M)
		%GameList.add_child(row)
		for index in lead:
			var featured := _tile(ids.pop_front())
			featured.custom_minimum_size.y = FEATURED_HEIGHT
			# O destaque diz por que é destaque, e no xadrez o Elo de quem joga.
			if featured.favorite:
				featured.tag = "Seu favorito"
				if featured.game_id == Game.CHESS and Account.elo > 0:
					featured.tag += " · Elo %d" % Account.elo
			row.add_child(featured)
	var grid := GridContainer.new()
	grid.columns = _columns
	grid.add_theme_constant_override("h_separation", AppTheme.SPACE_M)
	grid.add_theme_constant_override("v_separation", AppTheme.SPACE_M)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	%GameList.add_child(grid)
	for id in ids:
		grid.add_child(_tile(id))


## Quantos blocos vão para a linha de destaque em cima da grade.
##
## No celular, com a conta ímpar, o primeiro ocupa a largura toda: a grade de duas
## colunas fecha sem buraco, e o jogo mais querido ganha o bloco maior.
##
## Na tela larga, nenhum. Um bloco só na largura toda virava uma faixa de 800 px
## por 116, e com duas ou três sobras a linha de cima tinha blocos de três
## larguras diferentes das de baixo. Numa grade de computador a última linha pela
## metade é o normal, e é o que fica.
static func featured_count(games: int, columns: int) -> int:
	return games % columns if columns <= COLUMNS else 0


## Duas colunas no celular; na tela larga, até quatro: quantas couberem ao lado da
## barra e da coluna de amigos com "Batalha naval" inteiro no bloco.
static func grid_columns(viewport: Vector2) -> int:
	if not AppTabs.is_wide(viewport):
		return COLUMNS
	var room := viewport.x - AppTabs.SIDE_WIDTH - MenuAside.WIDTH - AppTheme.SCREEN_PAD * 2.0
	return clampi(int((room + AppTheme.SPACE_M) / (TILE_MIN_WIDTH + AppTheme.SPACE_M)), COLUMNS, WIDE_COLUMNS)


## "7 na mesa", à direita do título, como no protótipo.
func _show_count(count: int) -> void:
	var header: Control = %CatalogTitle.get_parent()
	var label: Label = header.get_node_or_null(^"Count")
	if label == null:
		label = Label.new()
		label.name = "Count"
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_font_override("font", AppTheme.font(700))
		label.add_theme_font_size_override("font_size", 13)
		label.add_theme_color_override("font_color", AppTheme.TEXT_DIM)
		header.add_child(label)
	label.visible = count > 0
	label.text = "%d na mesa" % count


func _tile(id: StringName) -> GameTile:
	var tile := GameTile.new()
	tile.game_id = id
	tile.favorite = Prefs.is_favorite(id)
	tile.maintenance = Game.is_off(id)
	tile.unavailable = not tile.maintenance and not Game.playable(id)
	tile.pressed.connect(_open_game.bind(id))
	tile.favorite_toggled.connect(_toggle_favorite.bind(id, tile))
	return tile


## O que dizer quando não há jogo nenhum. Uma tela em branco parece defeito; uma frase explica o que falta fazer.
func _add_hint(text: String) -> void:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = &"Hint"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.y = 120.0
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	%GameList.add_child(label)


## A estrela acende ou apaga na hora; a grade **não** se reordena.
##
## Reordenar aqui tiraria o bloco de baixo do dedo que acabou de tocá-lo. A ordem
## nova vale a partir da próxima vez que a tela for montada.
func _toggle_favorite(id: StringName, tile: GameTile) -> void:
	tile.favorite = Prefs.toggle_favorite(id)
	Sound.play(Sound.Cue.TAP)


# --- página do jogo -----------------------------------------------------------


func _open_game(id: StringName) -> void:
	if _leaving:
		return
	_leaving = true
	Sound.play(Sound.Cue.TAP)
	Game.game_id = id
	get_tree().change_scene_to_file(Nav.GAME_SCENE)


# --- navegação ----------------------------------------------------------------


func _go_tab(route: StringName) -> void:
	Sound.play(Sound.Cue.TAP)
	match route:
		AppTabs.ONLINE:
			_open_join()
		AppTabs.SHOP:
			if not _leaving:
				_leaving = true
				get_tree().change_scene_to_file(SHOP_SCENE)
		AppTabs.YOU:
			_open_settings()


## Aqui o gesto de voltar chegou ao fim da pilha: esta é a primeira tela, e não há
## anterior. Fechar é a resposta certa — é o que o Android promete quando não
## sobrou tela — e é a única tela do app onde ela é certa.
##
## Antes disso, as camadas: com a gaveta ou as boas-vindas abertas, o gesto fecha
## elas.
func go_back() -> void:
	# A versão nova obrigatória não tem "voltar": a única saída é fechar o app.
	if _gate != null:
		get_tree().quit()
		return
	var news := _news()
	if news != null:
		news.close()
		return
	if is_instance_valid(_email):
		_email.close()
		return
	if is_instance_valid(_nudge):
		_nudge.close()
		return
	var drawer := _drawer()
	if drawer != null:
		drawer.close()
		return
	if is_instance_valid(_missions):
		_missions.close()
		return
	var welcome := _welcome()
	if welcome != null:
		welcome.finish()
		return
	get_tree().quit()


func _drawer() -> FriendsDrawer:
	for child in get_children():
		if child is FriendsDrawer and not child.is_queued_for_deletion():
			return child as FriendsDrawer
	return null


## O app abriu (ou voltou) pelo toque na notificação de mensagem de amigo
## (`PushService.kt`): a conversa daquele amigo, por cima da gaveta.
func _open_chat_launch() -> void:
	if not OS.has_feature("template") or not Engine.has_singleton(UpdateGate.APP_PLUGIN):
		return
	var friend: String = Engine.get_singleton(UpdateGate.APP_PLUGIN).takeChatLaunch()
	if not friend.is_empty():
		open_chat(friend)


## Abre a gaveta e a conversa com `friend`. Na abertura fria a conta ainda está
## entrando: espera até [constant CHAT_WAIT_SECONDS] por ela e pela lista, para
## a conversa nascer com o nome e as mensagens.
func open_chat(friend: String) -> void:
	var waited := 0.0
	while not Account.signed_in() and waited < CHAT_WAIT_SECONDS:
		await get_tree().process_frame
		waited += get_process_delta_time()
	if Account.signed_in() and Friends.profile_of(friend).is_empty():
		await Friends.refresh()
	if not is_inside_tree() or _leaving:
		return
	_open_friends()
	var drawer := _drawer()
	if drawer != null:
		drawer.open_chat(friend)


## Um cartão por evento, acima dos jogos e abaixo da partida guardada.
func _show_events() -> void:
	for child in %Content.get_children():
		if child is EventCard:
			%Content.remove_child(child)
			child.queue_free()
	for event: Dictionary in Account.events:
		var card := EventCard.new()
		card.event = event
		card.pressed.connect(_open_missions.bind(str(event.get("key", ""))))
		%Content.add_child(card)
		%Content.move_child(card, %CatalogTitle.get_parent().get_index())


## As missões da aba Você, aqui numa folha que sobe por cima desta tela. Com
## `event_key`, já na aba daquele evento.
func _open_missions(event_key := "") -> void:
	Sound.play(Sound.Cue.TAP)
	_missions = MissionsPanel.new()
	_missions.sheet = true
	_missions.first_event = event_key
	add_child(_missions)


## As moedas do topo levam à aba Loja: a loja mora num lugar só.
func _open_shop() -> void:
	if _leaving:
		return
	Sound.play(Sound.Cue.TAP)
	_leaving = true
	get_tree().change_scene_to_file(SHOP_SCENE)


func _open_friends() -> FriendsDrawer:
	if _leaving or _drawer() != null:
		return null
	Sound.play(Sound.Cue.TAP)
	var drawer := FriendsDrawer.new()
	drawer.watch_requested.connect(_watch_friend)
	drawer.invite_requested.connect(_invite_friend)
	add_child(drawer)
	return drawer


## Um amigo da coluna da direita: a gaveta abre já na conversa com ele, como
## tocar nele dentro da gaveta.
func _open_friend(id: String) -> void:
	var drawer := _open_friends()
	if drawer != null:
		drawer.open_chat(id)


## A barra de abas foi para a esquerda ou voltou: a coluna da direita entra na
## mesma linha (`AppTabs.docked`), à direita do conteúdo, ou sai com ela.
func _dock_aside(side: bool) -> void:
	%AppBar.show_shortcuts(not side)
	if not side:
		if _aside != null:
			_aside.queue_free()
			_aside = null
		return
	if _aside != null:
		return
	_aside = MenuAside.new()
	_aside.friend_pressed.connect(_open_friend)
	_aside.friends_pressed.connect(_open_friends)
	_aside.missions_pressed.connect(_open_missions)
	%Tabs.get_parent().add_child(_aside)


## Pela tela de entrar, como a partida guardada: é ela que sabe esperar a sala
## responder e dizer por que não deu.
func _watch_friend(code: String) -> void:
	if _leaving:
		return
	_leaving = true
	Game.join_info = {"code": code, "watch": true}
	get_tree().change_scene_to_file(JOIN_SCENE)


## A página do jogo já em Online, para escolher o ritmo; o convite sai quando a
## sala abrir (`scenes/pairing.gd`). Voltar da página desiste do convite.
func _invite_friend(friend_id: String, game: StringName) -> void:
	Friends.pending_invite = friend_id
	Game.listed_room = false
	_open_game(game)


func _welcome() -> WelcomePanel:
	for child in get_children():
		if child is WelcomePanel:
			return child as WelcomePanel
	return null


func _open_join() -> void:
	if _leaving:
		return
	_leaving = true
	get_tree().change_scene_to_file(JOIN_SCENE)


func _open_settings() -> void:
	if _leaving:
		return
	_leaving = true
	get_tree().change_scene_to_file(SETTINGS_SCENE)


# --- partida guardada e boas-vindas -------------------------------------------


## A partida de onde este aparelho caiu, no topo de tudo.
##
## Acima do resto porque é a única coisa na tela com gente esperando: os outros
## jogadores estão numa mesa com uma máquina no lugar de quem caiu. O catálogo
## continua abaixo para quem prefere começar outra.
func _offer_rejoin() -> void:
	var card := ResumeCard.pending()
	if card == null:
		return
	card.resume_pressed.connect(_rejoin)
	# Irmão da grade, e não filho dela: a grade é refeita quando os favoritos
	# mudam, e o cartão sumiria junto.
	%Content.add_child(card)
	%Content.move_child(card, 0)


## Pela tela de entrar, e não direto daqui: é ela que sabe esperar a mesa
## responder, mostrar a espera e dizer por que não deu. O `join_info` é o mesmo
## caminho de um QR lido antes de o Android recolher o app.
func _rejoin(game_id: StringName, code: String) -> void:
	if _leaving:
		return
	_leaving = true
	Game.join_info = {"game": game_id, "code": code}
	get_tree().change_scene_to_file(JOIN_SCENE)


## A tela de boas-vindas da primeira abertura.
##
## Aqui e não numa cena própria antes do menu: ela é uma pergunta sobre o
## aparelho, não uma etapa do caminho. Como camada, o jogador já vê a coleção
## atrás dela — o app se apresenta enquanto pergunta.
##
## Depois do `_resume_pending_scan()`, que sai da função antes: quem abriu o app
## por um QR está no meio de entrar numa partida, e uma pergunta atravessada aí é
## uma pergunta na hora errada.
func _greet() -> void:
	if not WelcomePanel.pending():
		return
	var welcome := WelcomePanel.new()
	welcome.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(welcome)
	welcome.open()
	# O nome sai daqui, e o cabeçalho já foi escrito com o padrão: quem acabou de
	# se apresentar deve ver a saudação com o nome que escolheu.
	welcome.tree_exited.connect(func() -> void:
		if is_inside_tree():
			%AppBar.greet(Prefs.player_name(), Account.local_portrait())
	)


## Presente novo na caixa: avisa uma vez por presente, e não a cada volta ao menu.
func _show_gifts() -> void:
	var fresh := Account.gifts.filter(func(gift: Dictionary) -> bool:
		return str(gift.get("id", "")) not in _gifts_seen
	)
	if fresh.is_empty():
		return
	for gift: Dictionary in fresh:
		_gifts_seen.append(str(gift.get("id", "")))
	if _toast == null:
		_toast = Banner.new()
		$Safe.add_child(_toast)
	var text := "Você ganhou um presente!" if Account.gifts.size() == 1 else "Você tem %d presentes para abrir!" % Account.gifts.size()
	_toast.show_message(text + " Abra na aba Você.", Banner.Kind.INFO)


func _show_daily() -> void:
	if Account.daily_notice <= 0:
		return
	if _toast == null:
		_toast = Banner.new()
		$Safe.add_child(_toast)
	_toast.show_message("Bônus do dia: +%d moedas." % Account.daily_notice, Banner.Kind.INFO)
	Account.daily_notice = 0


# --- versão nova ---------------------------------------------------------------


## Versão nova obrigatória: a guardada de uma consulta anterior vale na hora, sem
## rede; e o GitHub é consultado no máximo a cada dez minutos.
##
## Só em build exportado: pelo editor a versão é a do `project.godot`, que não
## acompanha as releases, e a tela apareceria em toda execução. Falha de rede, de
## API ou de JSON é silêncio — e não conta como consultada, então a próxima volta
## ao menu tenta de novo.
func _check_update() -> void:
	# No navegador a versão é a da página: recarregar já traz a nova. A tela de
	# versão nova ofereceria um APK, e o pacote por OTA nem baixa (o GitHub não
	# libera o download para outra origem).
	if OS.has_feature("web"):
		return
	var from_notice := _watch_updates()
	var pending := Prefs.pending_update()
	if not pending.is_empty():
		if AppVersion.compare(str(pending.get("version", "")), AppVersion.text()) > 0:
			_show_gate(pending)
		else:
			# Instalou: a versão guardada foi alcançada.
			Prefs.set_pending_update({})
	var now := int(Time.get_unix_time_from_system())
	if not OS.has_feature("template") or not (from_notice or UpdateCheck.due(now)):
		return
	UpdateCheck.fetch(self, func(releases: Variant) -> void:
		if releases == null:
			return
		Prefs.set_update_checked(now)
		_offer_update(releases, from_notice)
	)


## O aviso de versão nova com o app fechado: a consulta em segundo plano do
## plugin `GodotApp` (`UpdateWorker.kt`), e a permissão de notificar pedida uma
## vez, depois das boas-vindas. Diz se o app abriu pelo toque nessa notificação —
## aí a consulta sai na hora e o download começa sozinho.
func _watch_updates() -> bool:
	if not OS.has_feature("template") or not Engine.has_singleton(UpdateGate.APP_PLUGIN):
		return false
	var app := Engine.get_singleton(UpdateGate.APP_PLUGIN)
	app.watchUpdates(UpdateCheck.URL, AppVersion.text())
	if Prefs.welcomed():
		app.askToNotify()
	return app.takeUpdateLaunch()


func _notification(what: int) -> void:
	# Voltou do segundo plano, talvez pelo toque na notificação de versão nova ou
	# de mensagem de amigo.
	# Adiados: durante a notificação o Godot não deixa a cena ganhar filhos (a
	# consulta e a gaveta nasceriam fora da árvore).
	if what == NOTIFICATION_APPLICATION_RESUMED and is_node_ready():
		_check_update.call_deferred()
		_open_chat_launch.call_deferred()


## A resposta do GitHub, já lida. Recebe a lista pronta, e não a busca, para o
## teste de cena injetá-la sem rede. Sem versão nova (inclusive release apagada
## depois de vista), a guardada e a tela saem.
func _offer_update(releases: Array, start := false) -> void:
	var offer := UpdateCheck.offer(releases, AppVersion.text(), Patcher.apk_version)
	Prefs.set_pending_update(offer)
	if offer.is_empty():
		if _gate != null:
			_gate.queue_free()
			_gate = null
		return
	_show_gate(offer, start)


## "Novidades da X" na primeira abertura de uma versão, do `CHANGELOG.md` do APK.
##
## Não na instalação nova: quem nunca usou o app está nas boas-vindas, e "o que
## mudou" não muda nada para ele. App de antes desta marca (`seen` vazio, mas já
## deu as boas-vindas) é atualização, e mostra. Com a tela de versão nova na
## frente também não: as novidades que importam são as da próxima.
func _show_news(installed := AppVersion.text()) -> void:
	var seen := Prefs.seen_version()
	Prefs.set_seen_version(installed)
	if _gate != null or not Prefs.welcomed():
		return
	if not seen.is_empty() and AppVersion.compare(installed, seen) <= 0:
		return
	var items := Changelog.items_of(Changelog.bundled(), installed)
	if items.is_empty():
		return
	var panel := ChangelogPanel.new()
	panel.sections = [{"version": installed, "items": items}]
	add_child(panel)


## Conta sem e-mail confirmado: uma vez por dia, a folha que explica por que
## proteger e leva ao `EmailPanel`. Não por cima das boas-vindas, da versão nova
## nem das novidades; nesses dias fica para a próxima abertura.
func _nudge_protect() -> void:
	if not Account.signed_in() or not Account.contact_email.is_empty() or not Prefs.welcomed():
		return
	var today := Time.get_date_string_from_system()
	if Prefs.protect_nudged() == today or _gate != null or _news() != null or is_instance_valid(_nudge):
		return
	Prefs.set_protect_nudged(today)

	_nudge = BottomSheet.new()
	_nudge.top = -1.0
	var title := Label.new()
	title.text = "Proteja sua conta"
	title.theme_type_variation = &"Title"
	_nudge.body.add_child(title)
	var why := Label.new()
	why.text = "Hoje sua conta está presa a este celular. Se ele for formatado, trocado ou perdido, você perde moedas, itens, amigos e partidas. Com um e-mail confirmado, você recupera tudo em qualquer celular."
	why.theme_type_variation = &"Subtitle"
	why.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_nudge.body.add_child(why)
	var how := Label.new()
	how.text = "Leva um minuto: mandamos um código para o seu e-mail, e ele não vira senha nem é mostrado a ninguém."
	how.theme_type_variation = &"Hint"
	how.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_nudge.body.add_child(how)
	var protect := Button.new()
	protect.text = "Proteger com e-mail"
	protect.theme_type_variation = &"PrimaryButton"
	protect.custom_minimum_size.y = 52
	protect.pressed.connect(func() -> void:
		_nudge.close()
		_open_email()
	)
	_nudge.body.add_child(protect)
	var later := Button.new()
	later.text = "Agora não"
	later.theme_type_variation = &"GhostButton"
	later.custom_minimum_size.y = 44
	later.pressed.connect(func() -> void: _nudge.close())
	_nudge.body.add_child(later)
	add_child(_nudge)


## O mesmo `EmailPanel` da aba Você.
func _open_email() -> void:
	Sound.play(Sound.Cue.TAP)
	_email = EmailPanel.new()
	# Voltou para a conta antiga: nome, foto e moedas são outros.
	_email.recovered.connect(func() -> void: get_tree().reload_current_scene.call_deferred())
	add_child(_email)


func _news() -> ChangelogPanel:
	for child in get_children():
		if child is ChangelogPanel and not child.is_queued_for_deletion():
			return child as ChangelogPanel
	return null


## `start`: veio da notificação, e o download começa sem esperar o toque.
func _show_gate(offer: Dictionary, start := false) -> void:
	if _gate == null or _gate.offer.get("version") != offer.get("version"):
		if _gate != null:
			_gate.queue_free()
		_gate = UpdateGate.new()
		_gate.offer = offer
		# Por último, por cima das boas-vindas e do cartão de voltar.
		add_child(_gate)
	if start:
		_gate.start()


## Um QR lido numa execução anterior do processo. Se o Android recolheu o app
## enquanto a câmera estava aberta, o resultado sobreviveu no plugin e o pareamento
## continua na tela de entrar, em vez de o jogador voltar ao menu sem entender o
## que aconteceu.
##
## O convite por link do navegador segue o mesmo caminho.
func _resume_pending_scan() -> bool:
	# Na abertura fria a árvore ainda está montando o menu: a troca espera o quadro.
	var linked := Pairing.take_link_code()
	if not linked.is_empty():
		Game.join_info = {"code": linked}
		get_tree().change_scene_to_file.call_deferred(JOIN_SCENE)
		return true
	var pending := Pairing.qr_scanner.take_pending()
	if pending.is_empty():
		return false
	var info := Pairing.parse_payload(pending)
	if info.is_empty():
		return false
	Game.join_info = info
	get_tree().change_scene_to_file.call_deferred(JOIN_SCENE)
	return true
