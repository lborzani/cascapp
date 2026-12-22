class_name RoomList
extends VBoxContainer

## As salas públicas esperando gente e as partidas ao vivo, perguntadas ao relay de
## tempos em tempos: de todos os jogos na aba Online, de um só na página do jogo
## ([member game_id]).
##
## Não entra em sala nenhuma: avisa qual foi tocada, e quem mostra decide.

signal enter_requested(game_id: StringName, code: String)
signal watch_requested(code: String)
## Quantas salas esperando gente estão na lista, a cada resposta.
signal counted(rooms: int)

## Uma sala aberta é uma pessoa esperando; a lista tem de acompanhar isso sem
## que ninguém precise puxar para atualizar. Curto o bastante para parecer vivo,
## longo o bastante para não virar uma requisição por segundo.
const REFRESH := 6.0
## Jogos que já sabem receber espectador: os que usam `match.gd`. Os outros
## recebem quem assiste no relay, mas nenhuma tela deles mostraria a partida.
const WATCHABLE: Array[StringName] = [Game.CHESS, Game.CHECKERS]

## Só as salas deste jogo, ou vazio para todas. Escrito antes do `add_child`.
var game_id: StringName = &""
var rows := VBoxContainer.new()
var live_caption := HBoxContainer.new()
var live_rows := VBoxContainer.new()

var _empty := Label.new()
var _rooms_request := HTTPRequest.new()
var _live_request := HTTPRequest.new()
var _timer := 0.0


func _init() -> void:
	add_theme_constant_override("separation", AppTheme.SPACE_L)
	rows.add_theme_constant_override("separation", 10)
	add_child(rows)
	_empty.theme_type_variation = &"Hint"
	_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows.add_child(_empty)

	live_caption.visible = false
	live_caption.add_theme_constant_override("separation", AppTheme.SPACE_S)
	add_child(live_caption)
	# O ponto de "Ao vivo" pulsa: é a única seção da tela que está acontecendo agora.
	var dot := Control.new()
	dot.name = "Dot"
	dot.custom_minimum_size = Vector2(12, 12)
	dot.size_flags_vertical = SIZE_SHRINK_CENTER
	dot.draw.connect(func() -> void: dot.draw_circle(dot.size * 0.5, 5.0, AppTheme.DANGER))
	live_caption.add_child(dot)
	var label := Label.new()
	label.theme_type_variation = &"SectionHeader"
	label.text = "Ao vivo"
	live_caption.add_child(label)
	live_rows.add_theme_constant_override("separation", 10)
	add_child(live_rows)

	add_child(_rooms_request)
	add_child(_live_request)
	_rooms_request.request_completed.connect(_on_rooms_fetched)
	_live_request.request_completed.connect(_on_live_fetched)


func _ready() -> void:
	var dot := live_caption.get_node(^"Dot")
	var pulse := dot.create_tween().set_loops()
	pulse.tween_property(dot, "modulate:a", 0.35, 0.7)
	pulse.tween_property(dot, "modulate:a", 1.0, 0.7)
	_fetch()


func _process(delta: float) -> void:
	_timer -= delta
	if _timer <= 0.0:
		_fetch()


## Só salas que pediram para aparecer, e só enquanto esperam alguém — o servidor
## já filtra as cheias e as órfãs, então o que chega aqui é sempre entrável.
func _fetch() -> void:
	_timer = REFRESH
	var address := Net.rooms_url()
	if address.is_empty():
		return
	# Uma requisição por vez: a anterior é abandonada em vez de enfileirada, e o
	# resultado velho não interessa mais.
	_rooms_request.cancel_request()
	_rooms_request.request(address)
	_live_request.cancel_request()
	_live_request.request(Net.live_url())


## Para de perguntar e larga a pergunta que já saiu: os prints plantam a lista, e a
## resposta de verdade a apagaria.
func freeze() -> void:
	set_process(false)
	_rooms_request.cancel_request()
	_live_request.cancel_request()


func _on_rooms_fetched(
	_result: int, code: int, _headers: PackedStringArray, body: PackedByteArray
) -> void:
	if code != 200:
		_show_placeholder("Não consegui falar com o servidor de partidas.")
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if parsed is not Dictionary:
		_show_placeholder("Resposta inesperada do servidor.")
		return
	show_rooms(Array(parsed.get("rooms", [])))


## Pública porque é o que a folha de prints planta para fotografar a lista cheia
## sem depender de haver partidas abertas de verdade no relay.
func show_rooms(rooms: Array) -> void:
	var wanted := rooms.filter(_wanted)
	if wanted.is_empty():
		# Curto de propósito: a saída, criar a própria sala, já está na tela.
		_show_placeholder("Nenhuma sala aberta agora.")
		return
	_clear()
	_empty.visible = false
	for entry: Dictionary in wanted:
		var card := _card(entry)
		# Um relay antigo não conta quem abriu, e o cartão volta a ser só o jogo.
		card.age_seconds = int(entry.get("age", 0))
		# Um relay antigo não conta assentos; dois é o que ele quis dizer.
		card.seats = int(entry.get("seats", 2))
		card.taken = int(entry.get("taken", 1))
		card.pressed.connect(func() -> void: enter_requested.emit(card.game_id, card.code))
		rows.add_child(card)
	counted.emit(wanted.size())


## Partidas públicas em andamento. Um relay antigo responde 404 em `/live`, e aí
## a seção simplesmente não aparece — ela não é o caminho principal de tela nenhuma.
func _on_live_fetched(
	_result: int, code: int, _headers: PackedStringArray, body: PackedByteArray
) -> void:
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8()) if code == 200 else null
	show_live(Array(parsed.get("rooms", [])) if parsed is Dictionary else [])


## Pública pelo mesmo motivo de [method show_rooms]: dá para plantar a lista.
func show_live(rooms: Array) -> void:
	for child in live_rows.get_children():
		live_rows.remove_child(child)
		child.queue_free()
	for entry: Variant in rooms.filter(_wanted):
		if not WATCHABLE.has(StringName(str(entry.get("game", "")))):
			continue
		var card := _card(entry)
		card.watchers = int(entry.get("watchers", 0))
		card.pressed.connect(func() -> void: watch_requested.emit(card.code))
		live_rows.add_child(card)
	live_caption.visible = live_rows.get_child_count() > 0


func _wanted(entry: Variant) -> bool:
	return entry is Dictionary and (game_id.is_empty() or str(entry.get("game", "")) == String(game_id))


func _card(entry: Dictionary) -> RoomCard:
	var card := RoomCard.new()
	card.code = str(entry.get("code", ""))
	card.game_id = StringName(str(entry.get("game", Game.CHESS)))
	card.clock_label = Game.clock_label_for(int(entry.get("tc", 0)))
	card.host_name = str(entry.get("host", ""))
	return card


func _clear() -> void:
	for child in rows.get_children():
		if child is RoomCard:
			rows.remove_child(child)
			child.queue_free()


func _show_placeholder(message: String) -> void:
	_clear()
	_empty.text = message
	_empty.visible = true
	counted.emit(0)
