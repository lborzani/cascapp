extends Control

## Ajustes: o que vale para o app inteiro, e não para uma partida.
##
## A aba Você: a foto (que se troca tocando nela), o nome com o Elo e o código
## de amigo embaixo, a grade de atalhos (histórico, treino, missões, presentes,
## aberturas) e os interruptores. Cada número aparece uma vez só, no
## atalho que ele conta: nada de fileira de números repetindo os atalhos.
##
## O **nome** salva sozinho, ao sair do campo ou ao confirmar no teclado, e não a
## cada tecla: gravar em disco a cada letra digitada é dez escritas para uma
## decisão. Não há botão "Salvar" — ele valia só para o nome, ao lado de
## interruptores que já gravavam sozinhos, e ninguém sabia o que ele salvava. Os
## **interruptores** salvam na hora, porque um interruptor não tem momento de
## confirmar — ele já é a decisão, e quem desligou o som e saiu pelo "Voltar"
## esperaria encontrá-lo desligado.

const MENU_SCENE := "res://scenes/main_menu.tscn"
const JOIN_SCENE := "res://scenes/join.tscn"
const SHOP_SCENE := "res://scenes/shop.tscn"

## Diâmetro da bolacha do ícone num atalho, e o ícone de cada um pelo nome do nó.
const SHORTCUT_BADGE := 34.0
const SHORTCUT_ICONS := {
	"HistoryButton": LineIcon.CLOCK, "TrainingButton": LineIcon.TARGET,
	"MissionsButton": LineIcon.FLAG, "GiftsButton": LineIcon.GIFT,
	"OpeningsButton": LineIcon.BOOK, "ProtectButton": LineIcon.SHIELD, "AvatarButton": LineIcon.PERSON,
}

var _sound_switch: SwitchRow = null
var _haptics_switch: SwitchRow = null
var _history: HistoryPanel = null
var _news: ChangelogPanel = null
var _training: TrainingPanel = null
var _openings: OpeningsPanel = null
## A capa da loja atrás da foto e do nome (`_wrap_profile`), e a margem em volta
## deles, que só existe com capa.
var _profile_cover: Panel = null
var _profile_pad: MarginContainer = null
var _missions: MissionsPanel = null
var _missions_button: Button = null
var _gifts: GiftsPanel = null
var _avatar: AvatarPanel = null
var _gifts_button: Button = null
var _email: EmailPanel = null
## "Proteja sua conta", ou o e-mail que já protege.
var _protect_button: Button = null
## O APK da versão nova que a busca manual achou; vazio enquanto não achou.


## O lápis no canto da foto, como no protótipo: diz que tocar ali troca a foto.
func _add_edit_badge() -> void:
	var badge := Control.new()
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.custom_minimum_size = Vector2(28, 28)
	badge.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	badge.offset_left = -26
	badge.offset_top = -26
	badge.offset_right = 2
	badge.offset_bottom = 2
	badge.draw.connect(func() -> void:
		var center := badge.size * 0.5
		badge.draw_circle(center, 14.0, AppTheme.PAPER)
		# Um lápis em diagonal: corpo e ponta.
		var a := center + Vector2(-5.0, 5.0)
		var b := center + Vector2(5.0, -5.0)
		badge.draw_line(a, b, AppTheme.PAPER_INK, 3.0, true)
		badge.draw_line(a, a + Vector2(-2.0, 2.0), AppTheme.PAPER_INK, 2.0, true)
	)
	%Avatar.add_child(badge)


func _ready() -> void:
	# Window.theme não desce para os Controls; o tema entra pela raiz da cena.
	theme = AppTheme.shared()

	%NameEdit.max_length = Prefs.NAME_LIMIT
	# Campo vazio quando ainda não há escolha, com o padrão só no placeholder: um
	# "Você" dentro do campo parece nome digitado, e ninguém troca o que já
	# parece escolhido.
	%NameEdit.text = Prefs.player_name() if Prefs.has_name() else ""
	%NameEdit.placeholder_text = Prefs.DEFAULT_NAME
	%NameEdit.text_submitted.connect(func(_text: String): _save())
	%NameEdit.focus_exited.connect(_save)

	%Tabs.current = AppTabs.YOU
	if not Net.relay_available():
		%Tabs.disabled = [AppTabs.ONLINE] as Array[StringName]
	%Tabs.picked.connect(_go_tab)

	_sound_switch = _switch("Som", "Peça, dado, carta e vitória", Prefs.sound_on(), _toggle_sound)
	_switch("Música", "Só na tela inicial", Prefs.music_on(), _toggle_music)
	_haptics_switch = _switch("Vibração", "Um toque curto na sua vez", Prefs.haptics_on(), _toggle_haptics)
	_switch(
		"Mostrar lances possíveis", "Bolinhas nas casas de destino",
		Prefs.show_targets(), Prefs.set_show_targets
	)
	_switch("Planejar lance (premove)", "Só no xadrez online", Prefs.premove_on(), Prefs.set_premove)
	_switch(
		"Tabuleiro do oponente", "Online, a metade dele com a skin dele",
		Prefs.opponent_board_on(), Prefs.set_opponent_board
	)

	%Avatar.ring = AppTheme.ACCENT
	_add_edit_badge()
	%Version.text = "Versão %s" % AppVersion.text()
	for link: Button in [%NewsButton, %UpdateButton]:
		for state: String in ["font_color", "font_hover_color"]:
			link.add_theme_color_override(state, AppTheme.ACCENT)
		link.add_theme_font_size_override("font_size", AppTheme.SIZE_BODY_S)
	# A grade de atalhos, dois por linha. A proteção, enquanto falta, é um convite
	# numa linha inteira logo abaixo; protegida, some.
	_missions_button = _shortcut("MissionsButton", _open_missions)
	_gifts_button = _shortcut("GiftsButton", _open_gifts)
	var openings := _shortcut("OpeningsButton", _open_openings)
	openings.set_meta(&"title", "Aberturas")
	openings.set_meta(&"detail", "%d linhas" % Openings.LINES.size())
	var avatar := _shortcut("AvatarButton", _open_avatar)
	avatar.set_meta(&"title", "Avatar")
	avatar.set_meta(&"detail", "Pele, cabelo e roupa")
	_protect_button = Button.new()
	_protect_button.name = "ProtectButton"
	_protect_button.custom_minimum_size = Vector2(0, 76)
	_protect_button.focus_mode = Control.FOCUS_NONE
	_protect_button.theme_type_variation = &"IconButton"
	_protect_button.pressed.connect(_open_email)
	_protect_button.draw.connect(_draw_shortcut.bind(_protect_button))
	%Shortcuts.add_sibling(_protect_button)
	Account.signed_in_changed.connect(_refresh_protect.unbind(1))
	for shortcut: Button in [%HistoryButton, %TrainingButton]:
		shortcut.draw.connect(_draw_shortcut.bind(shortcut))
	%StatusLabel.text = _status_text()
	_refresh_games()
	%HistoryButton.pressed.connect(_open_history)
	%TrainingButton.pressed.connect(_open_training)
	%UpdateButton.pressed.connect(_check_updates)
	%NewsButton.pressed.connect(_open_news)
	# Sonda do Bluetooth sem internet: ferramenta de teste, nunca no build de release.
	if OS.is_debug_build() and Pairing.ble.is_available():
		var probe := Button.new()
		probe.text = "Teste de Bluetooth (depuração)"
		probe.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/ble_probe.tscn"))
		%NewsButton.add_sibling(probe)
	# A própria bolacha é o botão de trocar a foto; sem seletor de arquivo no
	# aparelho, ela só mostra.
	%PhotoButton.disabled = not DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE)
	%PhotoButton.pressed.connect(_pick_photo)
	Account.avatar_changed.connect(_update_preview)
	_wrap_profile()
	Account.wallet_changed.connect(_refresh_games)
	Account.missions_changed.connect(_refresh_games)
	Account.gifts_changed.connect(_refresh_games)
	# A moldura comprada ou trocada na loja já aparece na foto daqui.
	Account.wallet_changed.connect(_update_preview)
	_update_preview()


func _go_tab(route: StringName) -> void:
	_save()
	Sound.play(Sound.Cue.TAP)
	match route:
		AppTabs.GAMES:
			get_tree().change_scene_to_file(MENU_SCENE)
		AppTabs.ONLINE:
			get_tree().change_scene_to_file(JOIN_SCENE)
		AppTabs.SHOP:
			get_tree().change_scene_to_file(SHOP_SCENE)


## Os dois interruptores gravam **na hora**, e não no "Salvar".
##
## O botão de salvar é do nome, que é um campo de texto e precisa de um momento
## de confirmar. Um interruptor não tem esse momento: ele já é a decisão, e quem
## desligou o som e saiu pelo "Voltar" esperaria encontrá-lo desligado.
##
## O de som toca ao ser **ligado**. É a única forma de responder "ligado como?"
## sem mandar o jogador abrir uma partida para descobrir.
func _toggle_sound(value: bool) -> void:
	Prefs.set_sound(value)
	Sound.refresh()
	if value:
		Sound.play(Sound.Cue.CASH)


func _toggle_music(value: bool) -> void:
	Prefs.set_music(value)
	Sound.refresh()


func _toggle_haptics(value: bool) -> void:
	Prefs.set_haptics(value)
	# A vibração só se prova vibrando, e ela não sai do `Sound` sem um sinal que a
	# tenha. O toque é o mais curto dos quatro que vibram.
	if value:
		Sound.play(Sound.Cue.TAP)


## Que build é este e o que ele consegue fazer.
##
## Estava no rodapé da tela inicial, sob a lista de jogos. Saiu de lá porque é
## diagnóstico: responde "por que não tem sala nenhuma?" e "por que o botão de
## câmera não aparece?", que são perguntas que se fazem **depois** de estranhar
## alguma coisa — e o rodapé da primeira tela é o lugar mais caro do app para uma
## resposta que quase ninguém procura.
func _status_text() -> String:
	var parts := PackedStringArray()
	parts.append("On-line: %s" % ("sim" if Net.relay_available() else "não"))
	parts.append("NFC: %s" % ("sim" if Pairing.nfc.is_available() else "não"))
	parts.append("Câmera: %s" % ("sim" if Pairing.qr_scanner.is_available() else "não"))
	return "   •   ".join(parts)


func _save() -> void:
	Prefs.set_player_name(%NameEdit.text)
	_update_preview()
	# Sem esperar: o nome já valeu no aparelho, e a conta acompanha quando der.
	Account.push_name(Prefs.player_name())


## Um atalho da grade: cartão de duas linhas (`_draw_shortcut`).
func _shortcut(node_name: String, open: Callable) -> Button:
	var button := Button.new()
	button.name = node_name
	button.custom_minimum_size = Vector2(0, 76)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.focus_mode = Control.FOCUS_NONE
	button.theme_type_variation = &"IconButton"
	button.pressed.connect(open)
	button.draw.connect(_draw_shortcut.bind(button))
	%Shortcuts.add_child(button)
	return button


## Põe a fileira da foto e do nome dentro de um cartão que pode ter a capa da
## loja atrás (`ProfileCover`). A fileira vem da cena; o cartão nasce aqui.
func _wrap_profile() -> void:
	var row: Control = %PhotoButton.get_parent()
	var content := row.get_parent()
	var index := row.get_index()
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_profile_cover = ProfileCover.rounded({}, AppTheme.RADIUS_LARGE, ProfileCover.CARD_SHADE)
	card.add_child(_profile_cover)
	_profile_pad = MarginContainer.new()
	card.add_child(_profile_pad)
	# Tirar da árvore apaga o dono dos nós, e com ele os `%nomes` (`%Preview`,
	# `%NameEdit`): o dono volta depois da mudança.
	var owned: Array[Node] = [row]
	owned.append_array(row.find_children("*", "", true, false).filter(func(node: Node) -> bool: return node.owner == self))
	content.remove_child(row)
	_profile_pad.add_child(row)
	content.add_child(card)
	content.move_child(card, index)
	for node in owned:
		node.owner = self


## A linha sob o nome: o Elo, as taças de kart e o código de amigo (o que se dita para
## alguém adicionar você). Sem nenhum deles, que o nome salva sozinho.
func _update_preview() -> void:
	%Preview.text = preview_text(Account.elo, Account.friend_code, Account.kart_cups)
	# A bolacha é a mesma que os outros vão ver na mesa.
	%Avatar.player_name = Prefs.player_name()
	%Avatar.photo = Account.local_portrait()
	%Avatar.frame = Cosmetics.frame_of(Account.look)
	if _profile_cover != null:
		var has_cover := not Cosmetics.item_of(Account.look, Cosmetics.BANNER).is_empty()
		_profile_cover.visible = has_cover
		(_profile_cover.get_child(0) as ProfileCover).look = Account.look
		for side: String in ["left", "top", "right", "bottom"]:
			_profile_pad.add_theme_constant_override("margin_" + side, 14 if has_cover else 0)


## Uma linha do cartão de interruptores. `save` grava a escolha; quem precisa de
## mais (o som toca ao ligar) passa a própria função.
func _switch(label: String, about: String, start: bool, save: Callable) -> SwitchRow:
	var row := SwitchRow.new()
	row.setup(label, start, about)
	row.switched.connect(save)
	%Switches.add_child(row)
	return row


static func preview_text(elo: int, code: String, cups := 0) -> String:
	var parts := PackedStringArray()
	if elo > 0:
		parts.append("Elo %d" % elo)
	if cups > 0:
		parts.append(KartCup.trophies_text(cups))
	if not code.is_empty():
		parts.append("código de amigo %s" % code)
	return " · ".join(parts) if not parts.is_empty() else "Salva sozinho"


## Um atalho: um cartão com o nome e uma linha que conta. Na meia largura a
## linha pode não caber: corta com reticências. O texto mora
## em `meta` e não no `text` do botão, que não sabe ter duas linhas de pesos
## diferentes.
func _draw_shortcut(button: Button) -> void:
	button.draw_style_box(
		AppTheme.box(AppTheme.SURFACE, AppTheme.RADIUS_LARGE), Rect2(Vector2.ZERO, button.size)
	)
	var lit: bool = button.get_meta(&"lit", false)
	# O ícone numa bolacha à esquerda: é ele que o olho acha antes de ler.
	var badge := Vector2(12.0 + SHORTCUT_BADGE * 0.5, button.size.y * 0.5)
	button.draw_circle(badge, SHORTCUT_BADGE * 0.5, AppTheme.ACCENT_SOFT if lit else AppTheme.SURFACE_HIGH)
	LineIcon.draw(
		button, SHORTCUT_ICONS.get(String(button.name), LineIcon.FLAG), badge, 16.0,
		AppTheme.ACCENT if lit else AppTheme.TEXT
	)
	var left := 12.0 + SHORTCUT_BADGE + 8.0
	var room := button.size.x - left - 10.0
	button.draw_string(
		AppTheme.display(600), Vector2(left, button.size.y * 0.5 - 2.0), str(button.get_meta(&"title", "")),
		HORIZONTAL_ALIGNMENT_LEFT, room, 18, AppTheme.TEXT
	)
	var font := AppTheme.font(700)
	var detail := str(button.get_meta(&"detail", ""))
	while detail.length() > 1 and font.get_string_size(detail, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x > room:
		detail = detail.left(-2) + "…"
	button.draw_string(
		font, Vector2(left, button.size.y * 0.5 + 17.0), detail,
		HORIZONTAL_ALIGNMENT_LEFT, room, 13, AppTheme.ACCENT if lit else AppTheme.TEXT_DIM
	)


# --- foto -----------------------------------------------------------------------


## O seletor do sistema (no Android, o da galeria). A foto é recortada e
## comprimida aqui mesmo, e sobe para a conta quando der — ver `Account`.
func _pick_photo() -> void:
	Sound.play(Sound.Cue.TAP)
	DisplayServer.file_dialog_show(
		"Escolher foto", "", "", false, DisplayServer.FILE_DIALOG_MODE_OPEN_FILE,
		PackedStringArray(["*.jpg,*.jpeg,*.png,*.webp;Fotos;image/jpeg,image/png,image/webp"]),
		_on_photo_picked
	)


func _on_photo_picked(picked: bool, paths: PackedStringArray, _filter: int) -> void:
	if not picked or paths.is_empty():
		return
	var webp := Avatar.compress(FileAccess.get_file_as_bytes(paths[0]))
	if webp.is_empty():
		%Preview.text = "Essa imagem não abriu. Tente uma foto JPEG ou PNG."
		return
	Account.set_avatar(webp)


## O gesto de voltar é o botão "Voltar", e não o "Salvar": quem sai pelo gesto
## sai sem confirmar o campo de texto, como sairia pelo botão. Os interruptores
## já gravaram sozinhos, então o que se perde é no máximo um nome digitado pela
## metade e nunca confirmado.
func go_back() -> void:
	if is_instance_valid(_history):
		_history.close()
		return
	if is_instance_valid(_news) and not _news.is_queued_for_deletion():
		_news.close()
		return
	if is_instance_valid(_training):
		_training.close()
		return
	if is_instance_valid(_missions):
		_missions.close()
		return
	if is_instance_valid(_gifts):
		_gifts.close()
		return
	if is_instance_valid(_email):
		_email.close()
		return
	if is_instance_valid(_openings):
		_openings.close()
		return
	_leave()


# --- atualização ----------------------------------------------------------------


## Procura versão nova na hora, sem a espera do menu: quem toca aqui quer a
## resposta. Achou, é a mesma tela obrigatória do menu, por cima desta.
func _check_updates() -> void:
	Sound.play(Sound.Cue.TAP)
	%UpdateButton.disabled = true
	%UpdateButton.text = "Procurando…"
	UpdateCheck.fetch(self, _show_update)


func _show_update(releases: Variant) -> void:
	%UpdateButton.disabled = false
	%UpdateButton.text = "Atualizar"
	%UpdateResult.visible = true
	if not releases is Array:
		%UpdateResult.text = "Não deu para consultar agora. Confira a internet e tente de novo."
		return
	Prefs.set_update_checked(int(Time.get_unix_time_from_system()))
	var offer := UpdateCheck.offer(releases, AppVersion.text(), Patcher.apk_version)
	Prefs.set_pending_update(offer)
	if offer.is_empty():
		%UpdateResult.text = "Você já está na versão mais recente (%s)." % AppVersion.text()
		return
	%UpdateResult.text = "Versão %s disponível." % offer["version"]
	var gate := UpdateGate.new()
	gate.offer = offer
	add_child(gate)


## Todas as versões do `CHANGELOG.md` que veio no APK, sem rede.
func _open_news() -> void:
	Sound.play(Sound.Cue.TAP)
	_news = ChangelogPanel.new()
	_news.sections = Changelog.parse(Changelog.bundled())
	add_child(_news)


## Por cima desta tela, e não uma cena: fechar volta para cá como estava.
func _open_history() -> void:
	_history = HistoryPanel.new()
	# Uma revisão aberta lá dentro pode ter mandado erros para o treino.
	_history.closed.connect(_refresh_games)
	add_child(_history)


func _open_openings() -> void:
	Sound.play(Sound.Cue.TAP)
	_openings = OpeningsPanel.new()
	add_child(_openings)


func _open_training() -> void:
	Sound.play(Sound.Cue.TAP)
	_training = TrainingPanel.new()
	_training.closed.connect(_refresh_games)
	add_child(_training)


func _open_gifts() -> void:
	Sound.play(Sound.Cue.TAP)
	_gifts = GiftsPanel.new()
	add_child(_gifts)


## O editor de cores do avatar. A foto da tela já acompanha: a cor gravada vem de
## volta por `Account.wallet_changed`, que refaz a prévia.
func _open_avatar() -> void:
	Sound.play(Sound.Cue.TAP)
	_avatar = AvatarPanel.new()
	add_child(_avatar)


func _open_missions() -> void:
	Sound.play(Sound.Cue.TAP)
	_missions = MissionsPanel.new()
	add_child(_missions)


## Os números da tela: os três blocos do topo e a linha de cada atalho. "Treino"
## conta o que vence hoje, e não o baralho inteiro: o número é o convite, e um
## convite para 40 desafios que só voltam no mês que vem é mentira.
func _refresh_games() -> void:
	var games := Prefs.history().size()
	var due := Training.due(Prefs.training(), int(Time.get_unix_time_from_system())).size()
	_update_preview()
	%HistoryButton.set_meta(&"title", "Histórico")
	%HistoryButton.set_meta(&"detail", history_detail(games))
	%TrainingButton.set_meta(&"title", "Treino")
	%TrainingButton.set_meta(&"detail", training_detail(due))
	%TrainingButton.set_meta(&"lit", due > 0)
	%HistoryButton.queue_redraw()
	%TrainingButton.queue_redraw()
	var ready := Account.missions_ready()
	_missions_button.set_meta(&"title", "Missões")
	_missions_button.set_meta(&"detail", missions_detail(ready, Account.events.size()))
	_missions_button.set_meta(&"lit", ready > 0)
	_missions_button.queue_redraw()
	var closed := Account.gifts.size()
	_gifts_button.set_meta(&"title", "Presentes")
	_gifts_button.set_meta(&"detail", gifts_detail(closed))
	_gifts_button.set_meta(&"lit", closed > 0)
	_gifts_button.queue_redraw()
	_refresh_protect()


static func gifts_detail(closed: int) -> String:
	if closed == 1:
		return "1 presente para abrir"
	if closed > 1:
		return "%d presentes para abrir" % closed
	return "Dos amigos"


## A linha das missões: o que está pronto para resgatar vem antes de tudo.
static func missions_detail(ready: int, events: int) -> String:
	var parts := PackedStringArray()
	if ready == 1:
		parts.append("1 pronta")
	elif ready > 1:
		parts.append("%d prontas" % ready)
	else:
		parts.append("Do dia e conquistas")
	if events == 1:
		parts.append("1 evento")
	elif events > 1:
		parts.append("%d eventos" % events)
	return " · ".join(parts)


## Protegida, a linha só mostra o e-mail; sem conta, avisa e não abre nada:
## proteger precisa do servidor.
func _refresh_protect() -> void:
	if not Account.contact_email.is_empty():
		_protect_button.set_meta(&"title", "Conta protegida")
		_protect_button.set_meta(&"detail", Account.masked_email(Account.contact_email))
		_protect_button.set_meta(&"lit", false)
		_protect_button.visible = false
		return
	_protect_button.visible = true
	if not Account.signed_in():
		_protect_button.set_meta(&"title", "Proteja sua conta")
		_protect_button.set_meta(&"detail", "Precisa de internet")
		_protect_button.set_meta(&"lit", false)
	else:
		_protect_button.set_meta(&"title", "Proteja sua conta")
		_protect_button.set_meta(&"detail", "Não perca nada se formatar o celular")
		_protect_button.set_meta(&"lit", true)
	_protect_button.queue_redraw()


func _open_email() -> void:
	if not Account.signed_in() or not Account.contact_email.is_empty():
		return
	Sound.play(Sound.Cue.TAP)
	_email = EmailPanel.new()
	_email.closed.connect(_refresh_protect)
	# Voltou para a conta antiga: nome, foto e números são outros. Remontar a
	# tela é mais curto que atualizar cada pedaço.
	_email.recovered.connect(func() -> void: get_tree().reload_current_scene.call_deferred())
	add_child(_email)


static func history_detail(games: int) -> String:
	if games <= 0:
		return "Reveja e revise"
	return "%d partida%s" % [games, "" if games == 1 else "s"]


static func training_detail(due: int) -> String:
	if due <= 0:
		return "Nada para hoje"
	return "%d desafio%s hoje" % [due, "" if due == 1 else "s"]


func _leave() -> void:
	get_tree().change_scene_to_file(MENU_SCENE)
