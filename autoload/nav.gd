extends Node

## Autoload `Nav`: o botão de voltar do sistema, ligado à tela que está aberta.
##
## No Android o gesto de voltar chega ao app como
## `NOTIFICATION_WM_GO_BACK_REQUEST`, e o padrão do Godot é
## `quit_on_go_back = true` — **fecha o app**, de qualquer tela, sem consultar
## ninguém. Era o que acontecia aqui: o gesto mais natural do aparelho matava o
## processo no meio de uma partida em rede, e quem estava do outro lado via um
## abandono.
##
## O app tem uma pilha de navegação de verdade — inicial → jogo → ajustes →
## tabuleiro —, só que ela não está guardada em lugar nenhum: cada tela já sabe
## para onde volta, e o botão "Voltar" dela é essa resposta escrita. Este arquivo
## não inventa uma segunda pilha para o gesto consultar; ele entrega o gesto ao
## mesmo caminho que o botão da tela já percorria. Duas pilhas seriam duas
## respostas para "onde eu estava", e a que ficasse desatualizada mandaria o
## jogador para uma tela que ele nunca abriu.
##
## ## Por que um autoload, e não `_notification` em cada cena
##
## `quit_on_go_back` mora no `SceneTree`, e o `quit()` dele roda junto com a
## notificação — não depois. Uma cena que escrevesse o tratador certo e
## esquecesse de desligar a bandeira fecharia o app assim mesmo, e esquecer seria
## o normal: a bandeira é global e a cena é local. Desligada uma vez aqui, nenhuma
## tela precisa saber que ela existe.
##
## ## O contrato: `go_back()` na raiz da cena
##
## Cada tela declara um método público `go_back()`. Quem não declara **volta à
## tela inicial**, e não fecha o app: uma tela nova que esqueça o método vira um
## incômodo, e não a perda da partida de quem está do outro lado. `scene_probe.gd`
## varre `res://scenes/` e reprova quem faltar, então o incômodo também não chega
## ao aparelho.
##
## A única tela que **fecha** o app é a inicial, e ela fecha porque é a raiz: ali
## o gesto chegou ao fim da pilha, e sair para o sistema é o que o Android
## promete. O comportamento antigo não estava errado — estava aplicado em todo
## lugar.

const MENU_SCENE := "res://scenes/main_menu.tscn"
## A página do jogo (`Game.game_id`): para onde se volta da sala e da partida.
## Quem sai está escolhendo **como** jogar de novo, e não navegando do zero.
const GAME_SCENE := "res://scenes/game_page.tscn"
## Quanto o dedo anda, em pixels da base (432 de largura), antes de a lista
## entender arrasto e não toque. 8 é ~20 px num celular comum.
const SCROLL_DEADZONE := Tap.SLOP

## Quadro do último gesto atendido. Existe porque o mesmo "voltar" pode chegar
## duas vezes no mesmo quadro — pela notificação e pelo atalho de teclado — e duas
## trocas de cena empilhadas deixam a segunda mandando numa tela que a primeira já
## descartou.
##
## Só o mesmo quadro: dois toques seguidos de verdade são duas voltas, e é isso
## que se espera de quem quer atravessar a pilha depressa.
var _served_frame := -1


func _ready() -> void:
	get_tree().quit_on_go_back = false
	get_tree().node_added.connect(_let_scroll_through)
	get_tree().scene_changed.connect(_enter_scene)
	# A cena de abertura não passa pelo `scene_changed`; adiado porque, no
	# `_ready` dos autoloads, ela ainda não entrou na árvore.
	_log_screen.call_deferred()


## Migalha para o relato de crash (`CrashReport`): a última tela no log.
func _log_screen() -> void:
	var current := get_tree().current_scene
	if current != null:
		print("tela: ", current.scene_file_path)


## Ao entrar numa partida, a cor do jogo cobre a tela e sobe, revelando a mesa —
## a troca de cena do protótipo (320 ms). É a única passagem que muda de lugar
## de verdade: do cardápio para a mesa de um jogo.
const COVER_TIME := 0.32
var _cover: ColorRect = null


func _cover_if_match(scene: Control) -> void:
	var entry: Dictionary = Game.entry_of(Game.game_id)
	if scene.scene_file_path.is_empty() or str(entry.get("scene", "")) != scene.scene_file_path:
		return
	if _cover == null:
		var layer := CanvasLayer.new()
		layer.layer = 100
		add_child(layer)
		_cover = ColorRect.new()
		_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# Âncoras antes do `add_child`.
		_cover.set_anchors_preset(Control.PRESET_FULL_RECT)
		layer.add_child(_cover)
	_cover.color = AppTheme.GAME_COLORS.get(String(Game.game_id), AppTheme.SURFACE)
	_cover.visible = true
	_cover.position.y = 0.0
	var tween := _cover.create_tween()
	tween.tween_property(_cover, "position:y", -_cover.size.y, COVER_TIME) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tween.tween_callback(func() -> void: _cover.visible = false)


## Toda tela entra do mesmo jeito: sobe um pouco e acende.
##
## Era um fade de 0,16 s escrito em oito cenas (e esquecido nas outras). Aqui
## vale para todas, inclusive as que ainda não existem, e o ritmo mora em
## [Motion] como o resto do movimento do app.
func _enter_scene() -> void:
	_log_screen()
	var scene := get_tree().current_scene as Control
	if scene == null:
		return
	_cover_if_match(scene)
	scene.modulate.a = 0.0
	var tween := scene.create_tween().set_parallel()
	tween.tween_property(scene, "modulate:a", 1.0, Motion.ENTER_TIME)
	tween.tween_property(scene, "position:y", scene.position.y, Motion.ENTER_TIME) \
		.from(scene.position.y + Motion.ENTER_RISE) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


## Botão dentro de lista que rola deixa o arrasto passar para a lista.
##
## O filtro padrão de um botão é `STOP`: ele fica com o toque, e o
## `ScrollContainer` em volta nunca vê o dedo andar. Arrastar começando em cima
## de um item (a fileira de jogos do Online, os lances da revisão) não rolava.
## Com `PASS` o toque chega aos dois: o botão aperta num toque simples, e quando o
## dedo anda a lista começa a rolar e cancela o aperto
## (`NOTIFICATION_SCROLL_BEGIN`), então arrastar não aperta nada sem querer.
##
## O `scroll_deadzone` padrão é 0, e com o toque chegando à lista isso vira o
## defeito oposto: o dedo treme 2 ou 3 px num toque simples, a lista "começa a
## rolar" e cancela o aperto. A folga devolve o toque a quem só tocou.
##
## Aqui, e não em cada lista: toda lista nova com botão nasceria com o defeito.
func _let_scroll_through(node: Node) -> void:
	var scroll := node as ScrollContainer
	if scroll != null and scroll.scroll_deadzone == 0:
		scroll.scroll_deadzone = SCROLL_DEADZONE
		return
	var button := node as BaseButton
	if button == null:
		if node is Control:
			_pass_drag_to_scroll(node)
		return
	# Todo botão afunda no toque. Aqui pelo mesmo motivo do arrasto: botão novo
	# já nasce com isso. Quem desenha o próprio aperto marca `no_press`.
	# A marca evita ligar duas vezes o botão que sai da árvore e volta.
	if not button.has_meta(&"no_press") and not button.has_meta(&"press_bound"):
		button.set_meta(&"press_bound", true)
		button.button_down.connect(Motion.press.bind(button, true))
		button.button_up.connect(Motion.press.bind(button, false))
	# Todo botão também faz o clique, pelo mesmo motivo. Quem já toca um som
	# próprio no aperto marca `no_click`.
	if not button.has_meta(&"no_click") and not button.has_meta(&"click_bound"):
		button.set_meta(&"click_bound", true)
		button.pressed.connect(Sound.play.bind(Sound.Cue.TAP))
	_pass_drag_to_scroll(button)


## Não é só botão: `Panel`, `PanelContainer`, `ColorRect` e `Control` puro também
## nascem em `STOP`. Um cartão desses dentro da lista (o do histórico, o do amigo)
## virava zona morta: arrastar começando nele não rolava. Quem consome o toque de
## propósito chama `accept_event()`, e isso para o evento mesmo em `PASS`.
## A barra de rolagem fica de fora: o arrasto nela é dela.
func _pass_drag_to_scroll(control: Control) -> void:
	if control.mouse_filter != Control.MOUSE_FILTER_STOP or control is ScrollBar:
		return
	var parent := control.get_parent()
	while parent != null:
		# Botão dentro de botão (a estrela no bloco do jogo) fica com o toque. O de
		# fora já deixa o arrasto chegar à lista; deixando passar também o de dentro,
		# o mesmo toque chegava ao botão de fora e valia pelos dois — favoritar abria
		# o jogo junto.
		if parent is BaseButton:
			return
		if parent is ScrollContainer:
			control.mouse_filter = Control.MOUSE_FILTER_PASS
			return
		parent = parent.get_parent()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		go_back()


## `ui_cancel` é o Esc, e está aqui para o gesto ser **exercitável fora do
## Android**. Sem ele, a única forma de verificar a volta seria exportar um APK e
## tocar na tela — que é o tipo de conferência que não acontece toda vez.
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		go_back()


## Entrega o gesto à tela aberta, ou volta ao menu se ela não souber recebê-lo.
func go_back() -> void:
	var tree := get_tree()
	if tree == null:
		return
	var frame := Engine.get_process_frames()
	if frame == _served_frame:
		return
	_served_frame = frame

	# Uma camada aberta por cima da tela — a página de regras, a gaveta da mesa —
	# fecha antes de a tela ouvir o gesto: voltar é sair do que está na frente, e
	# quem está na frente é ela.
	var layers := tree.get_nodes_in_group(&"back_layer")
	if not layers.is_empty():
		layers[layers.size() - 1].call(&"dismiss")
		return
	var screen := tree.current_scene
	if screen != null and screen.has_method(&"go_back"):
		screen.call(&"go_back")
		return
	Game.reset_to_menu()
	tree.change_scene_to_file(MENU_SCENE)
