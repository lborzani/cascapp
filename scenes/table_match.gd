class_name TableMatch
extends Control

## O que toda partida de mesa faz igual em rede: receber o lance de outro
## aparelho, refazer a partida pelo histórico na volta da conexão, passar uma
## cadeira para a máquina e devolvê-la. Ludo, Uno, Truco, Metrópole, boliche e
## sinuca estendem esta cena.
##
## Um jogo novo de mesa:
##
## - responde [method _ruleset], [method _actor], [method _champion] e
##   [method _seat_name];
## - desenha em [method _refresh], e lá chama [method _drain_incoming] e, com
##   [method _bot_is_due], a vez da máquina;
## - aplica em [method _play_remote] o lance que veio da rede, já conferido;
## - mostra o fim em [method _finish] e em [method _on_opponent_left];
## - cria `_banner` e chama [method _take_seats] no `_ready`, e
##   `Net.claim_sync()` no fim dele.
##
## O xadrez e as damas (`match.gd`), a batalha naval, o kart e o vôlei têm outro
## ciclo e não passam por aqui.

var _state: MatchState = null
var _banner: Banner = null
## Um lance está sendo mostrado. Enquanto isso a mesa não aceita outro.
var _busy := false
## Alguém saiu para valer, ou o link caiu. Nos dois casos a mesa para de aceitar
## toque — a diferença é que o segundo pode voltar.
var _abandoned := false
var _link_down := false
## Cadeiras jogadas por máquina. No solo são todas menos a sua; em rede, as que
## sobraram vazias e as de quem saiu. É uma **cópia** da lista do [code]Net[/code]: o array
## dele é o mesmo objeto, e sem o `duplicate` quem sai já apareceria como máquina
## no aviso de saída.
var _bot_seats := PackedInt32Array()
## Uma vez de bot já foi agendada. Sem isto, cada `_refresh` durante a vez dele
## marcaria outra jogada, e o bot jogaria várias vezes de uma vez.
var _bot_pending := false
## De quantos em quantos passos de física a mira sai para os outros: 15 vezes por
## segundo.
const AIM_EVERY := 4
## A mira mandada por último neste lance, e os passos de física desde o começo
## dele (o carimbo da mira; ver [method _send_aim]).
var _aim_sent := PackedFloat32Array()
var _aim_ply := -1
var _aim_tick := 0
## Lances que chegaram da rede e ainda não foram aplicados. Ver
## [method _on_remote_move].
var _incoming: Array[Dictionary] = []
var _draining := false


# --- o que cada jogo responde -------------------------------------------------


func _ruleset() -> Ruleset:
	return null


## O assento que decide agora. Quase sempre é o da vez; em Metrópole, com uma
## proposta na mesa, é quem a recebeu.
func _actor() -> int:
	return 0


## Quem venceu, -2 no empate, ou -1 com a partida em curso.
func _champion() -> int:
	return -1


## Como o assento é chamado nos avisos.
func _seat_name(_seat: int) -> String:
	return ""


func _refresh() -> void:
	pass


func _play_remote(_move: Move) -> void:
	pass


func _finish(_winner: int) -> void:
	pass


## Ninguém mais volta: a partida acabou.
func _on_opponent_left() -> void:
	pass


## O histórico refez a partida: some da tela o que era da posição antiga. Roda
## antes do `_refresh`.
func _clear_view() -> void:
	pass


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


## A cena ainda está viva e a partida ainda aceita lance. Chamado depois de toda
## espera: entre o começo e o fim de uma delas o jogador pode ter saído, e mexer na
## mesa de uma cena liberada é mexer em nós que já não existem.
func _alive() -> bool:
	return is_inside_tree() and not _abandoned


# --- cadeiras -----------------------------------------------------------------


## Diz quem senta onde e, em rede, passa a ouvir o [code]Net[/code].
func _take_seats(seats: int) -> void:
	if Game.mode == Game.Mode.SOLO:
		Game.local_seat = 0
		for seat in range(1, seats):
			_bot_seats.append(seat)
	if Game.mode != Game.Mode.ONLINE:
		return
	Game.local_seat = Net.local_seat
	_bot_seats = Net.bot_seats.duplicate()
	Net.move_received.connect(_on_remote_move)
	Net.opponent_left.connect(_on_opponent_left)
	Net.seat_left.connect(_on_seat_left)
	Net.seat_returned.connect(_on_seat_returned)
	Net.link_lost.connect(_on_link_lost)
	Net.link_restored.connect(_on_link_restored)
	Net.sync_received.connect(_apply_sync)
	# Os nomes chegam **depois** da tela: quem entra se apresenta no `ready` e quem
	# volta no `resumed`, e os dois caem no meio de uma partida já desenhada.
	Net.names_changed.connect(_on_names_changed)
	# A cópia local da lista envelhece: uma cadeira pode deixar de ser de máquina no
	# meio da partida, quando alguém senta nela.
	Net.bots_changed.connect(_adopt_bot_seats)


func _is_bot(seat: int) -> bool:
	return _bot_seats.has(seat)


## Este aparelho é o que joga pelos bots. No solo não há outro; em rede é o menor
## assento humano (`Net.bot_driver`), e os demais só veem os lances dele chegarem.
## Dois aparelhos escolhendo o lance do mesmo bot dariam dois lances para a mesma
## vez, e as partidas divergiriam no primeiro deles.
func _drives_bots() -> bool:
	return Game.mode != Game.Mode.ONLINE or Net.drives_bots()


## É a vez de uma máquina que este aparelho joga, e nada impede que ela jogue.
func _bot_is_due() -> bool:
	return (
		_is_bot(_actor()) and _drives_bots() and not _bot_pending
		and not _busy and not _link_down and not _abandoned
		and _champion() == -1
	)


## Quem tem o direito de mandar o lance deste assento: ele mesmo, se for humano; o
## aparelho que joga pelas máquinas, se não for. A legalidade do lance não responde
## isso — um lance legal para o jogador da vez é legal olhando só a mesa, venha ele
## de quem vier —, e sem esta conferência qualquer assento joga a vez de qualquer
## outro.
func _sender_for(seat: int) -> int:
	return Net.bot_driver() if _is_bot(seat) else seat


## A máquina, nos avisos de saída e de volta.
func _bot_words() -> PackedStringArray:
	return ["Um bot", "do bot"]


## Um jogador saiu de uma mesa de mais de dois: a cadeira dele vira máquina e a
## partida continua. Encerrar seria o que `_on_opponent_left` faz, e numa mesa de
## seis isso é o 4G de uma pessoa acabando o jogo das outras cinco.
##
## O link volta junto: a ausência tinha congelado a mesa esperando uma volta que
## não veio.
func _on_seat_left(seat: int) -> void:
	if _abandoned:
		return
	# O nome sai **antes** de `_bot_seats` ser atualizada: depois dela o assento já
	# é máquina, e o aviso diria "Bot 3 saiu".
	var who := _seat_name(seat)
	_bot_seats = Net.bot_seats.duplicate()
	_link_down = false
	_banner.show_message(
		"%s saiu. %s joga até a volta." % [who, _bot_words()[0]], Banner.Kind.ALERT
	)
	_refresh()


## A cadeira deixou de ser máquina: quem tinha caído voltou, ou alguém sentou numa
## que a mesa começou sem. A lista já chegou atualizada, então o nome lido aqui é
## o de gente.
func _on_seat_returned(seat: int) -> void:
	if _abandoned:
		return
	_bot_seats = Net.bot_seats.duplicate()
	_banner.show_message(
		"%s assumiu o lugar %s." % [_seat_name(seat), _bot_words()[1]], Banner.Kind.INFO
	)
	_refresh()


## A lista de máquinas mudou no meio da partida. Redesenhar junto não é enfeite: o
## cartão diz "(bot)", a barra diz de quem é a vez, e as duas leem esta lista.
func _adopt_bot_seats() -> void:
	_bot_seats = Net.bot_seats.duplicate()
	_refresh()


func _on_names_changed() -> void:
	_refresh()


# --- lances de fora -----------------------------------------------------------


## Lance de outro aparelho, enfileirado antes de ser aplicado.
##
## A fila existe porque uma vez pode durar segundos aqui — dado girando, peão
## andando, um aviso na tela —, e nesse tempo o aparelho de quem joga em seguida já
## pode ter mandado o dele. Aplicar direto o descartaria, e um lance descartado é
## uma partida que diverge em silêncio.
func _on_remote_move(data: Dictionary) -> void:
	if _abandoned:
		return
	_incoming.append({
		"n": int(data.get("n", -1)),
		"p": PackedInt32Array(data.get("p", [])),
		"seat": int(data.get("seat", -1)),
	})
	_drain_incoming()


## Esvazia a fila, um lance por vez, esperando cada animação terminar.
func _drain_incoming() -> void:
	if _draining or _busy or _abandoned or _incoming.is_empty():
		return
	_draining = true
	while not _incoming.is_empty() and not _abandoned and is_inside_tree():
		var entry: Dictionary = _incoming.pop_front()
		# Tudo é conferido na hora de aplicar, e não na de receber: uma reconexão
		# reenvia o que o outro lado não sabe que chegou, e a fila pode ter andado
		# desde então, com a vez junto.
		var index := int(entry["n"])
		if index >= 0 and index < _state.ply:
			continue
		if index > _state.ply:
			# Falta lance no meio. Pedir o histórico é mais barato que adivinhar, e
			# aplicar por cima do buraco separa as partidas em silêncio. O
			# `_apply_sync` reconstrói e limpa a fila.
			Net.send_sync(_state.history, [])
			break
		var sender := int(entry["seat"])
		var allowed := _sender_for(_actor())
		if sender != allowed:
			push_warning(
				"Lance do assento %d recusado: a vez é de quem o assento %d joga."
				% [sender, allowed]
			)
			continue
		var move := _ruleset().validate(_state, entry["p"])
		if move == null:
			push_warning("Lance de rede recusado pelas regras locais: %s" % [entry["p"]])
			continue
		await _play_remote(move)
	_draining = false


# --- a mira ao vivo -----------------------------------------------------------
#
# Boliche e sinuca: quem joga mira por segundos, e os outros veem essa mira
# enquanto ela muda. Não é lance: perdida, não faz falta.


## Liga a mira ao vivo. Quem a usa chama no `_ready`, depois de
## [method _take_seats], responde [method _show_aim], e chama [method _send_aim] a
## cada passo de física em que a mesa aceita mira.
func _open_aim() -> void:
	if Game.mode != Game.Mode.ONLINE:
		return
	Net.live_received.connect(_on_live)
	Net.open_live()


## Manda a mira daqui, se ela mudou.
func _send_aim(aim: PackedFloat32Array) -> void:
	if Game.mode != Game.Mode.ONLINE or _busy:
		return
	if _aim_ply != _state.ply:
		_aim_ply = _state.ply
		_aim_tick = 0
		_aim_sent = PackedFloat32Array()
	_aim_tick += 1
	if _aim_tick % AIM_EVERY != 0 or _aim_tick > 0xFFFF or aim == _aim_sent:
		return
	_aim_sent = aim
	Net.send_live(Net.AIM_KIND, (_state.ply << 16) | _aim_tick, aim.to_byte_array())


## A mira de quem tem a vez em outro aparelho, no lance de agora.
func _on_live(seat: int, kind: int, stamp: int, body: PackedByteArray) -> void:
	if kind != Net.AIM_KIND or _abandoned or _busy or stamp >> 16 != _state.ply:
		return
	if seat != _sender_for(_actor()):
		return
	_show_aim(float(stamp & 0xFFFF) / Engine.physics_ticks_per_second, body.to_float32_array())


## Mostra a mira de fora; `at` é o segundo dela no relógio de quem mandou.
func _show_aim(_at: float, _aim: PackedFloat32Array) -> void:
	pass


# --- a volta da rede ----------------------------------------------------------


## Reconexão: os dois lados trocam o histórico e quem estiver atrás repete a
## diferença. O acaso mora na semente (que veio no `welcome`) e dentro dos lances,
## então repetir a lista devolve exatamente a mesma mesa — sem isso, nenhuma
## partida de dado ou de baralho sobreviveria a uma queda.
func _apply_sync(moves: Array, _clocks: Array) -> void:
	if not Net.sync_is_news(moves, _state.history):
		return
	var rules := _ruleset()
	var rebuilt := rules.initial_state()
	for data in moves:
		var checked := rules.validate(rebuilt, Move.from_dict(data).path)
		if checked == null:
			_on_sync_refused()
			return
		rules.apply_move(rebuilt, checked)

	_state = rebuilt
	_busy = false
	_incoming.clear()
	_clear_view()
	_refresh()
	_after_sync()


func _on_sync_refused() -> void:
	push_warning("Histórico recebido não bate com as regras; ignorado.")


## O último lance pode ter chegado pelo histórico: a tela de fim sai daqui.
func _after_sync() -> void:
	var champion := _champion()
	if champion != -1:
		_finish(champion)


func _on_link_lost() -> void:
	_link_down = true
	_refresh()


func _on_link_restored() -> void:
	_link_down = false
	Net.send_sync(_state.history, [])
	_refresh()


# --- sair ---------------------------------------------------------------------


func _leave() -> void:
	Game.reset_to_menu()
	get_tree().change_scene_to_file(Nav.GAME_SCENE)
