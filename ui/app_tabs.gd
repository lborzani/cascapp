class_name AppTabs
extends Control

## As abas da base da tela: Jogos · Online · Loja · Você.
##
## Substituem a gaveta e a engrenagem do topo. Os dois ficavam no canto de cima —
## o lugar mais longe do polegar num celular — e "Multiplayer" só existia dentro da
## gaveta, que é onde uma função se esconde de quem não sabe que ela existe. Na
## base, os lugares do app estão sempre à vista e ao alcance.
##
## Uma pílula solta do chão, com a aba aberta preenchida de limão. Desenhada
## inteira aqui, com as áreas de toque calculadas da largura, em vez de três
## botões: a pílula é um desenho só, e o toque vale na faixa toda, margem incluída.
##
## Quem navega é a tela. A barra só diz qual aba foi tocada — é o que permite a
## mesma barra servir às cenas todas sem saber para onde cada uma leva. O som do
## toque também é da tela: o componente não conhece autoload, e é isso que deixa
## testá-lo sem eles.
##
## ## Tela larga: a coluna da esquerda
##
## No computador, no navegador e no tablet deitado, a mesma barra vira a coluna
## da esquerda, com o logo em cima e as abas uma embaixo da outra. Embaixo, numa
## tela larga, ela seria uma faixa de 1.200 px com quatro palavras perdidas; à
## esquerda é onde todo app de computador põe os seus lugares.
##
## Quem decide é a própria barra, pelo tamanho do viewport (`is_wide`), e não
## cada tela: as quatro telas de aba declaram a barra no fim do `VBox`, e é ela
## que, na tela larga, embrulha esse `VBox` numa linha (`Wide`) e se põe à
## esquerda dele — e desfaz ao estreitar. Assim nenhuma `.tscn` muda, e uma tela
## de aba nova ganha a coluna sem saber que ela existe.
##
## Com o mouse, a linha embaixo do ponteiro acende um degrau e o cursor vira a
## mão: no celular não há "passar por cima", no computador é o que diz o que se
## pode clicar.

signal picked(route: StringName)
## A barra foi para a esquerda (`true`) ou voltou para baixo. Com `true`, o pai da
## barra é a linha `Wide`, onde a tela pode pôr uma coluna à direita do conteúdo;
## com `false`, a linha ainda existe e some logo depois, levando o que estiver nela.
signal docked(side: bool)

const GAMES := &"games"
const ONLINE := &"online"
const SHOP := &"shop"
const YOU := &"you"
const ROUTES: Array[StringName] = [GAMES, ONLINE, SHOP, YOU]
const LABELS := {GAMES: "Jogos", ONLINE: "Online", SHOP: "Loja", YOU: "Você"}
const ICONS := {GAMES: LineIcon.DICE, ONLINE: LineIcon.GLOBE, SHOP: LineIcon.BAG, YOU: LineIcon.PERSON}

const HEIGHT := 80.0
## A pílula dentro da faixa: recuada dos lados e do chão.
const PILL_HEIGHT := 60.0
const PILL_SIDE := 20.0
const PILL_BOTTOM := 12.0
## Folga entre a pílula e o preenchimento da aba aberta.
const INSET := 6.0
const LABEL_SIZE := 15
## O ícone à esquerda do rótulo (`LineIcon`): lado do quadrado e folga até o texto.
const ICON := 16.0
const ICON_GAP := 5.0
## Opacidade de uma aba que não pode ser aberta neste build — Online sem servidor.
## Apagada e não escondida: uma aba que some parece uma aba que foi removida.
const DISABLED_ALPHA := 0.35

## A partir de que largura (em unidades da base, não pixels) a barra vai para a
## esquerda. 720 e não "deitado": com `stretch/aspect="expand"` o celular em pé dá
## ~432, e a janela de computador, ~1.200; um tablet em pé (~430 a 580) fica com
## a barra de baixo, que é a do polegar.
const WIDE_MIN_WIDTH := 720.0
## A coluna da esquerda.
const SIDE_WIDTH := 232.0
const SIDE_PAD := 16.0
## Fundo da coluna: um degrau **abaixo** da noite, e não acima. Acima ela viraria
## um painel disputando atenção com o conteúdo; abaixo, é a moldura dele.
const SIDE_FILL := Color("0f0d22")
## O logo e o nome no topo da coluna.
const BRAND_TOP := 28.0
const BRAND_MARK := 36.0
const BRAND_SIZE := 24
## Do topo da coluna até a primeira aba.
const ROWS_TOP := 100.0
const ROW_HEIGHT := 48.0
const ROW_GAP := 8.0
const SIDE_LABEL_SIZE := 16
const SIDE_ICON := 20.0
## Do canto da linha até o ícone, e do ícone até o rótulo.
const SIDE_ICON_LEFT := 16.0
const SIDE_ICON_GAP := 14.0

## `true` enquanto a barra está à esquerda.
var side := false

var current: StringName = GAMES:
	set(value):
		current = value
		queue_redraw()

var disabled: Array[StringName] = []:
	set(value):
		disabled = value
		queue_redraw()


var _press := Tap.Press.new()
## A aba embaixo do ponteiro, na coluna. Vazio sem mouse por cima.
var _hover: StringName = &""
## O `VBox` da tela, que a barra embrulha na tela larga e devolve ao estreitar.
var _column: Control = null


func _init() -> void:
	custom_minimum_size.y = HEIGHT
	mouse_filter = Control.MOUSE_FILTER_STOP


func _ready() -> void:
	get_viewport().size_changed.connect(_fit)
	# Adiado: no `_ready` a tela ainda está montando os filhos, e a engine recusa
	# mudar de pai no meio disso. O adiado roda antes do primeiro quadro.
	_fit.call_deferred()


## Tela larga é a que tem largura de sobra para uma coluna ao lado do conteúdo.
static func is_wide(viewport: Vector2) -> bool:
	return viewport.x >= WIDE_MIN_WIDTH and viewport.x > viewport.y


func _fit() -> void:
	if not is_inside_tree():
		return
	var wide := is_wide(get_viewport_rect().size)
	if wide == side:
		return
	if wide:
		_dock_side()
	else:
		_dock_bottom()


## `Safe/VBox[…, Tabs]` vira `Safe/Wide[Tabs, VBox[…]]`.
func _dock_side() -> void:
	var column := get_parent() as Control
	var holder := column.get_parent() if column != null else null
	if holder == null or column is HBoxContainer:
		return
	var row := HBoxContainer.new()
	row.name = "Wide"
	row.add_theme_constant_override("separation", 0)
	holder.add_child(row)
	holder.move_child(row, column.get_index())
	column.reparent(row, false)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reparent(row, false)
	row.move_child(self, 0)
	_column = column
	side = true
	custom_minimum_size = Vector2(SIDE_WIDTH, 0.0)
	queue_redraw()
	docked.emit(true)


## O contrário de `_dock_side`: a barra volta ao fim do `VBox`, e a linha some.
func _dock_bottom() -> void:
	var row := get_parent()
	if _column == null or row == null or row.name != &"Wide":
		return
	var holder := row.get_parent()
	docked.emit(false)
	reparent(_column, false)
	_column.move_child(self, -1)
	_column.reparent(holder, false)
	holder.move_child(_column, row.get_index())
	row.queue_free()
	_column = null
	side = false
	_hover = &""
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	custom_minimum_size = Vector2(0.0, HEIGHT)
	queue_redraw()


func route_at(point: Vector2) -> StringName:
	if size.x <= 0.0:
		return &""
	if side:
		for index in ROUTES.size():
			if _side_row(index).has_point(point):
				return ROUTES[index]
		return &""
	var index := clampi(int(point.x / (size.x / ROUTES.size())), 0, ROUTES.size() - 1)
	return ROUTES[index]


## A linha de cada aba na coluna.
func _side_row(index: int) -> Rect2:
	return Rect2(
		SIDE_PAD, ROWS_TOP + index * (ROW_HEIGHT + ROW_GAP), size.x - SIDE_PAD * 2.0, ROW_HEIGHT
	)


## A aba em que se está não navega — tocar nela de novo recarregaria a própria tela
## para chegar exatamente onde se estava —, e a desabilitada não responde.
func pick(route: StringName) -> void:
	if route == current or route in disabled or not ROUTES.has(route):
		return
	picked.emit(route)


func _gui_input(event: InputEvent) -> void:
	if side and event is InputEventMouseMotion:
		_point_at(route_at((event as InputEventMouseMotion).position))
	# Por [Tap]: um clique chega duas vezes, e trocar de cena duas vezes seguidas
	# deixa a segunda mandando numa tela que a primeira já descartou. Ao soltar,
	# para o gesto do Android de subir pela base da tela não trocar de aba.
	if not _press.feed(event):
		return
	accept_event()
	pick(route_at(_press.origin))


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT:
		_point_at(&"")


func _point_at(route: StringName) -> void:
	var live := not route.is_empty() and route != current and route not in disabled
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if live else Control.CURSOR_ARROW
	var hover := route if live else &""
	if hover != _hover:
		_hover = hover
		queue_redraw()


func _draw() -> void:
	if side:
		_draw_side()
		return
	var pill := Rect2(
		PILL_SIDE, size.y - PILL_BOTTOM - PILL_HEIGHT, size.x - PILL_SIDE * 2.0, PILL_HEIGHT
	)
	draw_style_box(AppTheme.box(AppTheme.SURFACE_HIGH, int(PILL_HEIGHT * 0.5)), pill)
	var width := pill.size.x / ROUTES.size()
	var face := AppTheme.display(600)
	for index in ROUTES.size():
		var route := ROUTES[index]
		var slot := Rect2(pill.position.x + width * index, pill.position.y, width, pill.size.y)
		var ink := AppTheme.TEXT_DIM
		if route == current:
			ink = AppTheme.ACCENT_INK
			var chosen := slot.grow(-INSET)
			draw_style_box(AppTheme.box(AppTheme.ACCENT, int(chosen.size.y * 0.5)), chosen)
		if route in disabled:
			ink = Color(ink, DISABLED_ALPHA)
		var label := String(LABELS[route])
		var text_width := face.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE).x
		var left := slot.get_center().x - (ICON + ICON_GAP + text_width) * 0.5
		LineIcon.draw(self, ICONS[route], Vector2(left + ICON * 0.5, slot.get_center().y), ICON, ink)
		draw_string(
			face, Vector2(left + ICON + ICON_GAP, slot.get_center().y + LABEL_SIZE * 0.36),
			label, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE, ink
		)


func _draw_side() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), SIDE_FILL)
	draw_rect(Rect2(size.x - 1.0, 0.0, 1.0, size.y), AppTheme.LINE_SOFT)

	var mark := Rect2(SIDE_PAD + 12.0, BRAND_TOP, BRAND_MARK, BRAND_MARK)
	draw_style_box(AppTheme.box(AppTheme.ACCENT, 11), mark)
	LineIcon.draw(self, LineIcon.DICE, mark.get_center(), BRAND_MARK * 0.55, AppTheme.ACCENT_INK)
	var brand := AppTheme.display(600)
	draw_string(
		brand, Vector2(mark.end.x + 10.0, mark.get_center().y + BRAND_SIZE * 0.36),
		"Cascapp", HORIZONTAL_ALIGNMENT_LEFT, -1, BRAND_SIZE, AppTheme.TEXT
	)

	var face := AppTheme.display(600)
	for index in ROUTES.size():
		var route := ROUTES[index]
		var row := _side_row(index)
		var ink := AppTheme.TEXT_DIM
		if route == current:
			ink = AppTheme.ACCENT_INK
			draw_style_box(AppTheme.box(AppTheme.ACCENT, AppTheme.RADIUS), row)
		elif route == _hover:
			ink = AppTheme.TEXT
			draw_style_box(AppTheme.box(AppTheme.SURFACE_HIGH, AppTheme.RADIUS), row)
		if route in disabled:
			ink = Color(ink, DISABLED_ALPHA)
		var icon_at := Vector2(row.position.x + SIDE_ICON_LEFT + SIDE_ICON * 0.5, row.get_center().y)
		LineIcon.draw(self, ICONS[route], icon_at, SIDE_ICON, ink)
		draw_string(
			face,
			Vector2(icon_at.x + SIDE_ICON * 0.5 + SIDE_ICON_GAP, row.get_center().y + SIDE_LABEL_SIZE * 0.36),
			String(LABELS[route]), HORIZONTAL_ALIGNMENT_LEFT, -1, SIDE_LABEL_SIZE, ink
		)
