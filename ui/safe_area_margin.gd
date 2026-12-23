class_name SafeAreaMargin
extends MarginContainer

## Afasta o conteúdo do notch da câmera e da barra de navegação.
##
## O export está em modo *edge to edge*, ou seja, o app desenha por baixo das
## barras do sistema. Isso é bom para o fundo — a tela inteira fica escura em vez
## de emoldurada — e péssimo para o conteúdo, que some atrás do recorte da câmera
## e dos botões de navegação. A correção é manter o fundo até a borda e recuar
## apenas o que precisa ser lido e tocado, que é exatamente o que este container
## faz com os filhos.
##
## Só em celular. No desktop `get_display_safe_area()` vem em coordenadas
## globais: num segundo monitor abaixo do primeiro ela começa em y=900, e isso
## era lido como um notch de 900 px que empurrava a tela inteira para fora da
## janela. Janela de desktop não tem notch.

## Sobe a margem de baixo até o topo do teclado virtual quando ele abre. No
## Android o Godot desenha o teclado **por cima** da tela, sem encolher a janela:
## quem tem campo de texto embaixo (a conversa com o amigo) precisa disto, ou o
## jogador digita sem ver o campo.
var follow_keyboard := false

var _base := {}
var _keyboard := 0


func _ready() -> void:
	for side in ["left", "top", "right", "bottom"]:
		_base[side] = get_theme_constant("margin_" + side)
	_apply()
	get_window().size_changed.connect(_apply)
	# Virar o aparelho deitado de um lado para o outro troca o lado do notch sem
	# mudar o tamanho da janela.
	DisplayServer.orientation_changed.connect(_on_orientation_changed)
	set_process(follow_keyboard and OS.has_feature("mobile"))


## O teclado não avisa quando abre ou fecha: pergunta-se a altura a cada quadro,
## e só se refaz a margem quando ela muda.
func _on_orientation_changed(_orientation: int) -> void:
	_apply.call_deferred()


func _process(_delta: float) -> void:
	var height := DisplayServer.virtual_keyboard_get_height()
	if height != _keyboard:
		_keyboard = height
		_apply()


func _apply() -> void:
	# Trocar a base de escala (`Orientation._set_base`) emite `size_changed` na
	# janela, e isso acontece **dentro** do `_exit_tree` da partida que está
	# saindo: o container já saiu da árvore e `get_viewport_rect()` grita. Quem
	# está saindo não tem margem a ajustar, então voltar aqui é a resposta certa —
	# sem isto, toda troca de tela deitada escreve quatro erros no log, e um log
	# com erro de rotina é um log em que ninguém repara no erro de verdade.
	if not is_inside_tree():
		return
	var insets := _safe_area_insets()
	add_theme_constant_override("margin_left", int(_base["left"] + insets.position.x))
	add_theme_constant_override("margin_top", int(_base["top"] + insets.position.y))
	add_theme_constant_override("margin_right", int(_base["right"] + insets.size.x))
	# O teclado cobre a barra de navegação: com ele aberto, vale o maior dos dois.
	var bottom := maxf(insets.size.y, keyboard_inset(_keyboard, DisplayServer.window_get_size().y, get_viewport_rect().size.y))
	add_theme_constant_override("margin_bottom", int(_base["bottom"] + bottom))


## A altura do teclado (pixels de tela) em unidades da interface, que com
## `stretch/canvas_items` não são as mesmas.
static func keyboard_inset(keyboard_px: int, window_height: int, viewport_height: float) -> float:
	if keyboard_px <= 0 or window_height <= 0:
		return 0.0
	return keyboard_px * viewport_height / float(window_height)


## Devolve as sobras em coordenadas do viewport: `position` é o recuo em cima e à
## esquerda, `size` o recuo embaixo e à direita. A conversão importa porque o
## projeto usa `stretch/canvas_items`, então pixel de tela não é pixel de UI.
func _safe_area_insets() -> Rect2:
	if not OS.has_feature("mobile"):
		return Rect2()
	var window := DisplayServer.window_get_size()
	if window.x <= 0 or window.y <= 0:
		return Rect2()
	var safe := DisplayServer.get_display_safe_area()
	if safe.size.x <= 0 or safe.size.y <= 0:
		return Rect2()

	var viewport := get_viewport_rect().size
	var scale := Vector2(viewport.x / float(window.x), viewport.y / float(window.y))
	return Rect2(
		Vector2(maxf(0.0, safe.position.x), maxf(0.0, safe.position.y)) * scale,
		Vector2(
			maxf(0.0, window.x - safe.end.x),
			maxf(0.0, window.y - safe.end.y)
		) * scale
	)
