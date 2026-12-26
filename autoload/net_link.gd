extends Node

## Autoload `Net`: o link entre os dois jogadores.
##
## Um caminho só: **a sala no relay** (`net/relay_bridge.gd`). Os dois aparelhos
## discam para fora, para um servidor comum, e o código de 6 caracteres é o nome
## da sala. Funciona de qualquer lugar com internet — um no Wi-Fi de casa, o
## outro no 4G — e é o único arranjo que atravessa NAT sem malabarismo.
##
## O que trafega é um dicionário por evento. Os dois aparelhos rodam o mesmo
## ruleset determinístico e validam cada lance recebido contra a própria lista de
## lances legais, então nenhum lado precisa confiar no tabuleiro do outro — nem
## no relay no meio, que por isso pode ser um servidor burro sem regra de jogo.
##
## **Houve outros dois caminhos, e os dois saíram.**
##
## O *Nearby Connections* ligava Bluetooth e Wi-Fi por conta própria — só de
## abrir a tela de entrar numa partida o Wi-Fi era ligado à força — e pedia
## permissão de localização. Um jogo de tabuleiro não justifica mexer nos rádios
## de quem está jogando.
##
## O *ENet sobre IP* ligava os dois aparelhos direto, com descoberta por UDP na
## rede local e um hotspot como reserva. Funcionava, e mesmo assim atrapalhava:
## quando o anfitrião aparecia na rede local, o convidado gastava três tentativas
## de conexão a endereços que o Wi-Fi doméstico costuma bloquear (isolamento de
## clientes) antes de chegar ao relay — e a tela relatava endereços IP, que não é
## o que alguém quer ler para entrar numa sala. Um caminho a mais só vale o preço
## quando alcança alguém que os outros não alcançam; este não alcançava.

signal opponent_joined(remote_side: int)
## A mesa encheu e todo mundo se apresentou. É o `opponent_joined` dos jogos de
## mais de dois: com quatro na sala, "o oponente chegou" não é um evento — o que
## importa é a mesa estar pronta, e quem começa é regra do jogo.
##
## Os dois existem porque respondem coisas diferentes: o de dois carrega a cor
## do outro, que é o que xadrez e damas precisam saber. Aqui a identidade de
## cada um é o próprio assento.
signal table_ready(seats: int)
signal opponent_left
## Um assento se desfez numa mesa de **mais de dois**, e a partida continua sem
## ele.
##
## É o `opponent_left` das mesas grandes, e existe porque aquele encerra a
## partida — o que numa mesa de seis significa que um 4G caindo acaba o jogo das
## outras cinco pessoas. Aqui a cadeira vira máquina e os que ficaram seguem
## jogando, que é a mesma saída que a sala oferece quando ela não enche.
##
## Numa mesa de dois não é emitido: lá não sobra mesa para continuar.
signal seat_left(seat: int)
## `data["seat"]` é **quem mandou**, carimbado pelo servidor.
##
## Vai junto porque a legalidade do lance não responde de quem ele é: numa mesa
## de quatro, um lance legal para o jogador da vez é legal olhando só o tabuleiro,
## venha ele de quem vier. Sem este campo, qualquer assento joga a vez de
## qualquer outro.
## Alguém se apresentou, e os cartões da mesa precisam ser repintados.
##
## Os nomes chegam **depois** da tela: quem entra anuncia o dele no `ready`, quem
## volta no `resumed`, e os dois podem cair no meio de uma partida já desenhada.
## Sem este aviso o cartão só se corrigia no lance seguinte — e numa mesa parada
## esperando alguém, nunca: era exatamente a hora em que se quer saber quem
## chegou.
##
## Sem argumento de propósito. Quem escuta redesenha a mesa inteira, que é o que
## faria de qualquer jeito — mandar o assento levaria cada tela a implementar uma
## atualização parcial para pintar quatro rótulos.
signal names_changed
## A partida de xadrez contou para o Elo. `[{"seat", "elo", "delta"}, ...]`.
signal rated(ratings: Array)
## A lista de cadeiras de máquina mudou no meio da partida.
##
## Ela muda nos dois sentidos: uma cadeira **vira** máquina quando alguém some de
## vez ([method _drop_seat]), e **deixa** de ser quando um humano senta nela —
## o caso de quem entra numa sala que começou com bots, ou de quem volta depois
## de ter sido dado como perdido.
##
## As cenas guardam a própria cópia da lista, porque a consultam a cada tique de
## decisão. Sem este aviso a cópia envelhece: o jogador novo continua sendo jogado
## pela máquina, e o cartão dele continua escrito "(bot)" com uma pessoa sentada
## ali.
signal bots_changed
## Uma cadeira de máquina voltou a ser de gente: quem tinha caído voltou, ou
## alguém sentou numa mesa que começou com bots. Emitido depois de
## `bots_changed`, com a lista já atualizada — quem escuta lê o nome de gente, e
## não o do bot.
##
## É o par de `seat_left`. Sem ele, a volta era silenciosa: o cartão perdia o
## "(bot)" e ninguém na mesa ficava sabendo que a pessoa estava de volta.
signal seat_returned(seat: int)
signal move_received(data: Dictionary)
## Um quadro da jogada do boliche em curso: `{n, k, x, seat}` (ver `send_frame`).
signal frame_received(data: Dictionary)
## O que outro aparelho mandou por `send_live`, uma vez só, pelo caminho que
## chegou primeiro.
signal live_received(seat: int, kind: int, stamp: int, body: PackedByteArray)
signal join_failed(reason: String)
## Revanche é convite, não ordem: quem pede espera, e quem recebe decide. Antes
## um toque em "Revanche" reiniciava a partida dos dois lados na hora, e o outro
## jogador era arrastado para um tabuleiro novo sem ter sido consultado.
signal rematch_requested
## `white` é o assento que joga de brancas na revanche, dito por quem aceitou.
## Quem recebe adota em vez de inverter a própria: inverter em cada aparelho
## dependia de todos terem visto o mesmo fim (quem assiste com o relógio atrasado
## não via a queda no tempo), e um que ficasse para trás sentava pela fila com a
## mesma cor do outro. -1 é aparelho de versão sem o campo.
signal rematch_accepted(white: int)
signal rematch_declined
## Um jogador desistiu da partida em `ply`, sem sair da sala.
signal resigned(seat: int, ply: int)
## Proposta de empate e a resposta: `kind` é `draw` (proposta), `draw_ok` ou
## `draw_no`. `ply` é o lance em que ela vale: um lance jogado no meio a anula.
signal draw_message(kind: String, ply: int, seat: int)
## O transporte caiu mas a sessão ainda pode voltar. O tabuleiro deve congelar e
## dizer isso, não declarar a partida encerrada.
signal link_lost
## De volta na mesma sessão. Os dois lados trocam a lista de lances em seguida.
signal link_restored
signal sync_received(moves: Array, clocks: Array)
## De qual partida é o último `sync` que chegou, lido por quem trata
## `sync_received`: o assento das brancas (-1 = não disse) e se ela já acabou.
## Só o histórico não diz se é a partida de antes ou a revanche, e quem perdeu o
## aceite da revanche numa queda voltava jogando com a cor antiga. Campo, e não
## argumento do sinal, porque os outros jogos não usam e ficam como estão.
var sync_white := -1
var sync_done := false
## A frota do oponente, na batalha naval. Chega uma vez por partida, antes do
## primeiro tiro — e de novo depois de uma reconexão, porque ela não está na
## lista de lances e portanto o replay do `sync` não a reconstrói.
signal fleet_received(cells: PackedInt32Array)
## O anfitrião não conseguiu abrir a sala. Sem sala o código na tela não leva a
## lugar nenhum, então isto é fatal para a partida — e quem precisa saber é quem
## tentou abrir.
signal relay_unavailable(reason: String)
## Espectador: a mesa chegou e a partida pode ser aberta. O histórico vem pelo
## `sync_received` — guardado até a cena chamar [method claim_sync], como o de
## quem entra numa partida em curso.
signal watch_started
## Jogador: quantos assistem agora. Para o contador da barra.
signal watchers_changed(count: int)
## Jogador: alguém começou a assistir e **este** aparelho é quem descreve a
## partida a ele. A cena responde com [method send_watch_state], porque é ela, e
## não este arquivo, quem tem o histórico de lances.
signal watcher_joined
## A fila de quem joga a próxima mudou. Também em [member queue_names] e
## [member queue_position].
signal queue_changed
## O assento `seat` trocou de dono pela fila, e os papéis já estão trocados aqui
## quando isto sai: quem cedeu é espectador, quem sentou é jogador, com as cores
## da partida que acabou. A cena começa a próxima como uma revanche — e é a
## revanche que troca as cores.
signal seat_swapped(seat: int)
## Alguém disse algo no chat da partida, este aparelho inclusive. `entry` é
## `{"seat", "kind", "id", "text"}` (ver `ChatLog`), e o histórico inteiro está
## em [member chat].
signal chat_received(entry: Dictionary)
## Um sinal do truco (ver `TrucoRules.SIGNALS`) que `seat` fez, por um índice
## ainda não conferido: a tela confere e decide quem vê. Não vem para quem
## mandou, nem para quem assiste.
signal truco_signal_received(seat: int, id: int)

## Espera entre dois sinais deste aparelho, e o intervalo mínimo aceito de um
## mesmo assento ao receber. Sinal é um por mão; o teto só barra a enxurrada.
const SIGNAL_COOLDOWN_MS := 1500
const SIGNAL_GAP_MS := 1000

const HOST_SIDE := Board.Side.WHITE

## Um pouco além da carência da sala no servidor (90s). Se o outro lado não
## voltou até aqui, a sala já não o espera mais, e continuar dizendo
## "reconectando" seria prometer uma volta que o servidor não pode entregar.
##
## É a rede de segurança do `bye`: quem sai avisa, mas quem tem o app encerrado
## pelo sistema, fica sem bateria ou perde a rede de vez não avisa nada.
##
## Só numa mesa de **dois**. Numa maior não há espera a limitar: a cadeira de quem
## some vira máquina na hora (ver [method _on_relay_peer_gone]).
const ABSENCE_LIMIT := 95.0

## Teto de lances num `sync` recebido. A partida mais longa que este app produz —
## Metrópole até a falência, com seis — não passa de alguns milhares de linhas de
## histórico, e cada uma é revalidada e reaplicada do outro lado.
const SYNC_LIMIT := 20000

var is_host := false
var connected := false
var local_side := Board.Side.WHITE
## Nosso lugar na mesa (0 é quem abriu) e quantos lugares ela tem.
##
## Num jogo de dois, o assento **é** a cor: 0 joga de brancas. Num de quatro, o
## assento é a identidade inteira — a cor do Ludo é o próprio índice —, e
## `local_side` deixa de significar alguma coisa. Por isso os dois campos
## convivem em vez de um tentar servir aos dois casos.
var local_seat := 0
var seats := 2
## Assentos que uma máquina joga: os que ninguém ocupou quando quem abriu começou
## sem esperar a mesa encher, e os de quem caiu numa mesa de mais de dois, até ele
## voltar. A lista viaja no `welcome` e no `resume` — todo mundo precisa saber
## quais cores são de máquina, e **quem** as joga tem de ser um aparelho só.
##
## Esse aparelho é o menor assento humano ([method bot_driver]). Dois aparelhos
## rolando o dado do mesmo bot dariam dois lances diferentes para a mesma vez, e
## as partidas divergem no primeiro deles.
var bot_seats := PackedInt32Array()
var game_id := &"chess"
## Índice em `Game.TIME_CONTROLS`. O anfitrião preenche antes de abrir a sala e o
## convidado recebe no `welcome`: dois relógios diferentes não seriam a mesma
## partida, então esta é a única resposta possível.
var time_control := 0
## Um número por jogo, decidido por quem abre e entregue a todos no `welcome`.
##
## Hoje é o limite de rodadas de Metrópole, que é o que separa uma partida de
## meia hora de uma de três — e duas mesas com limites diferentes não seriam a
## mesma partida, exatamente como dois relógios diferentes.
##
## Genérico de propósito, e sem nome de jogo: este arquivo não conhece jogo
## nenhum, e o dia em que outro precisar de um número seu, o campo já existe. O
## que ele **não** é é um canal de configuração — uma segunda coisa a sincronizar
## seria uma segunda coisa que pode chegar errada, e a partida em si continua
## viajando inteira dentro dos lances.
var option := 0

## Este aparelho só assiste: não tem assento, não manda nada e não aparece para
## os jogadores a não ser no contador.
var is_spectator := false
## Assento que joga de brancas, do ponto de vista do espectador. Jogador não
## precisa dele: deriva do próprio assento e da própria cor (`match.gd`).
var white_seat := 0
## Quantos assistem à nossa partida. Só tem sentido para jogador.
var watcher_count := 0
## O espectador já recebeu a mesa ao menos uma vez nesta sala.
var _watch_started := false
## Apelidos na fila de quem joga a próxima, em ordem, e a nossa posição nela
## (0 é o próximo; -1 fora da fila).
var queue_names := PackedStringArray()
var queue_position := -1

## Histórico que chegou antes de existir tela para recebê-lo. Ver o tratador de
## `sync` e [method claim_sync].
var _pending_sync := {}
## A frota do outro lado que chegou antes da tela, pelo mesmo motivo.
var _pending_fleet := PackedInt32Array()

var _expected_code := ""
var _relay_wired := false
var _relay: RelayBridge = null
## Verdadeiro depois que os dois lados completaram um aperto de mão. Uma
## reconexão posterior retoma a mesma partida em vez de começar outra.
var _session_started := false
## O oponente foi embora para valer. Impede que a ausência seja anunciada duas
## vezes — pelo `bye` e depois pelo `peer_left` que vem logo atrás dele.
var _opponent_gone := false
## Invalida a contagem de ausência em curso. Cada sumiço abre uma contagem nova;
## a volta do oponente, ou uma saída nossa, descarta a que estava correndo.
var _absence_token := 0
## Assentos que já responderam ao `welcome`. Só o assento 0 usa: é ele que sabe
## quando a mesa inteira está pronta. Num jogo de dois isto tem um elemento e a
## conta é a mesma de sempre.
var _ready_seats := {}
## O chat desta sala. Um novo a cada saída ([method leave]); a revanche, que é a
## mesma sala, continua a conversa.
var chat := ChatLog.new()
var _last_signal := -SIGNAL_COOLDOWN_MS
## Por assento, quando chegou o último sinal aceito.
var _signal_at := {}


## Resolvido por caminho, e não pelo identificador do autoload `Pairing`: este
## script precisa compilar onde autoloads não existem, como o runner headless.
##
## Um filho direto ganha do autoload. É assim que os testes headless levantam
## dois links no mesmo processo — `/root/Pairing` é um nó só e serviria a um.
func _relay_bridge() -> RelayBridge:
	if _relay == null:
		_relay = get_node_or_null("RelayBridge") as RelayBridge
	if _relay == null:
		_relay = get_node_or_null("/root/Pairing/RelayBridge") as RelayBridge
	return _relay


## Sair avisa antes de fechar. Um socket que simplesmente some é indistinguível
## de uma queda de rede, e o outro lado ficaria em "reconectando" esperando uma
## volta que não vem — foi exatamente esse o sintoma: quem ficava na partida
## nunca via "o oponente saiu".
func leave() -> void:
	if connected:
		_send_direct({"t": "bye"})
	_close_relay()
	_stop_live()
	# A partida sem internet acaba aqui. Quem abre a próxima pelo Bluetooth liga
	# de novo; quem entra por um convite de amigo ou pelo cartão de voltar não
	# herda o modo da partida anterior.
	if _relay_bridge() != null:
		_relay_bridge().via_bluetooth = false
	is_host = false
	connected = false
	_session_started = false
	_opponent_gone = false
	_absence_token += 1
	_expected_code = ""
	_ready_seats = {}
	player_names = {}
	looks = {}
	verified_seats = {}
	_pending_sync = {}
	_pending_fleet = PackedInt32Array()
	is_spectator = false
	_watch_started = false
	white_seat = 0
	watcher_count = 0
	queue_names = PackedStringArray()
	queue_position = -1
	chat = ChatLog.new()
	_last_signal = -SIGNAL_COOLDOWN_MS
	_signal_at = {}


## Uma reação, uma frase pronta ou um texto digitado, pelos índices de
## `ChatLog.EMOTES` e `ChatLog.PHRASES`. Falso quando nada saiu: sem conexão,
## ainda na espera do `ChatLog.COOLDOWN_MS` ou nada a dizer.
##
## Espectador fala também, como plateia (`ChatLog.AUDIENCE`) e com o apelido.
##
## Quem mandou também recebe o [signal chat_received]: a tela escuta um sinal só
## para a própria mensagem e para a dos outros.
func send_emote(id: int) -> bool:
	return _say({"e": id})


func send_phrase(id: int) -> bool:
	return _say({"q": id})


func send_text(text: String) -> bool:
	return _say({"s": text})


func _say(body: Dictionary) -> bool:
	if not connected:
		return false
	var seat := local_seat
	if is_spectator:
		seat = ChatLog.AUDIENCE
		body["n"] = player_name
	var entry := chat.say(seat, body, Time.get_ticks_msec())
	if entry.is_empty():
		return false
	entry["mine"] = true
	# O envelope do espectador é mudo (`_send_direct`), menos a conversa: dele o
	# relay só repassa o `chat`.
	if is_spectator:
		if _relay_bridge() != null:
			_relay_bridge().send(ChatLog.wire(entry))
	else:
		_send(ChatLog.wire(entry))
	chat_received.emit(entry)
	return true


## Um sinal do truco para a mesa. `bot_seat` é o bot em nome de quem este
## aparelho fala, e só vale de quem dirige os bots. Falso quando nada saiu: sem
## conexão, espectador ou ainda na espera do [constant SIGNAL_COOLDOWN_MS] (que
## não vale para o bot, que faz um sinal por mão).
func send_truco_signal(id: int, bot_seat := -1) -> bool:
	if not connected or is_spectator:
		return false
	var message := {"t": "sinal", "g": id}
	if bot_seat >= 0:
		message["b"] = bot_seat
	else:
		var now := Time.get_ticks_msec()
		if now - _last_signal < SIGNAL_COOLDOWN_MS:
			return false
		_last_signal = now
	_send(message)
	return true


## O sinal que chegou, com o remetente de verdade: o `from` do servidor, ou o bot
## em nome de quem o dono dos bots falou.
func _take_signal(message: Dictionary, from_seat: int) -> void:
	if is_spectator:
		return
	var id: Variant = message.get("g")
	if typeof(id) != TYPE_INT and typeof(id) != TYPE_FLOAT:
		return
	var seat := from_seat
	if message.has("b"):
		var bot: Variant = message["b"]
		if typeof(bot) != TYPE_INT and typeof(bot) != TYPE_FLOAT:
			return
		seat = int(bot)
		if from_seat != bot_driver() or not bot_seats.has(seat):
			return
	if seat < 0 or seat == local_seat:
		return
	var now := Time.get_ticks_msec()
	if _signal_at.has(seat) and now - int(_signal_at[seat]) < SIGNAL_GAP_MS:
		return
	_signal_at[seat] = now
	truco_signal_received.emit(seat, int(id))


## `clocks` é `[brancas, pretas]` em segundos, ou vazio sem relógio.
##
## Os dois relógios viajam, não só o de quem jogou, e isso é exatamente certo: o
## lado que **não** está para jogar não correu em nenhum dos dois aparelhos desde
## a última troca, então a cópia que o adversário tem dele está atual. Uma
## mensagem por lance zera a deriva dos dois.
func send_move(data: Dictionary, index: int, clocks: Array = []) -> void:
	# `n` é o índice do lance na partida. Torna o lance idempotente, que é o que
	# impede uma reconexão de reaplicar um lance que o outro lado já tem.
	_send({
		"t": "move",
		"p": Array(data.get("p", [])),
		"pr": data.get("pr", 0),
		"n": index,
		"c": clocks,
	})


## Um quadro da jogada do boliche: a pose da bola e dos pinos (`BowlingLane.snapshot`)
## no passo de física `step` do lance `index`.
##
## Sai 15 vezes por segundo do aparelho que roda a física, para os outros verem a
## jogada enquanto ela acontece, e igual à de quem jogou. Não é lance: não entra no
## histórico, e perdido não faz falta, porque o lance que vem no fim traz a máscara.
##
## Vai pelo canal de tempo real (`send_live`). A cópia pelo relay sai no formato
## de antes, que as versões sem canal entendem.
func send_frame(index: int, step: int, poses: PackedInt32Array, sure := false) -> void:
	send_live(FRAME_KIND, (index << 16) | step, poses.to_byte_array(), sure,
		{"t": "frame", "n": index, "k": step, "x": Array(poses)})


# --- tempo real ----------------------------------------------------------------
#
# O que se substitui sozinho (a pose dos pinos, a posição do kart) vai pelo canal
# UDP (`LiveLink`, servidor em `live/`), e o que tem de chegar segue no relay.
# Quem não está no canal (rede que bloqueia UDP, versão antiga, Bluetooth, o
# servidor fora do ar) recebe uma cópia pelo relay, e quem recebe pelos dois
# caminhos fica só com o primeiro.

## Quanto passou por cada caminho nesta sala: recebidos por UDP, pelo relay, e
## cópias mandadas pelo relay. Para a linha de depuração e os testes.
var live_stats := {"udp": 0, "relay": 0, "copies": 0}
## O `kind` dos quadros do boliche (`send_frame`), que saem por `frame_received`.
const FRAME_KIND := 1
## O `kind` da mira do boliche antes do arremesso (ver `bowling_match.gd`).
const AIM_KIND := 2
var _live: LiveLink = null
var _live_wanted := false
var _live_offer := {}
## O que já chegou, para a cópia do outro caminho não entrar duas vezes.
var _live_seen := {}
var _live_order: Array[String] = []
## A cópia do outro caminho chega em segundos: a memória não precisa ser longa.
const LIVE_SEEN := 256


## A cena que manda ou recebe em tempo real liga o canal. Os outros jogos não
## precisam dele, e não gastam bateria e dados com a sessão aberta.
func open_live() -> void:
	_live_wanted = true
	_start_live()


## O canal responde agora. Falso também em sala sem canal.
func live_working() -> bool:
	return _live != null and _live.working()


## Manda `body` (no máximo uns mil bytes) para todos da sala. `kind` diz o que
## é (2 a 255, à escolha do jogo) e `stamp` quando, no relógio de quem manda,
## em geral o passo de física. Com `sure`, vai pelo relay e chega com certeza:
## para o primeiro e o último quadro de uma jogada. `relay` troca a cópia pelo
## relay por uma mensagem própria (a de `send_frame`).
func send_live(kind: int, stamp: int, body: PackedByteArray, sure := false, relay := {}) -> void:
	if is_spectator or not connected:
		return
	var by_udp := not sure and live_working()
	if by_udp:
		_live.send(kind, stamp, body)
	if not by_udp or _someone_off_live():
		live_stats["copies"] += 1
		_send(relay if not relay.is_empty() else {"t": "live", "k": kind, "s": stamp, "b": Marshalls.raw_to_base64(body)})


## Alguém na sala que o canal não alcança. Pelo assento, e a plateia pelo número.
func _someone_off_live() -> bool:
	for seat in _relay_bridge().present_seats():
		if seat != local_seat and not _live.reaches(seat, 0):
			return true
	return watcher_count > 0 and not _live.reaches(LiveLink.AUDIENCE, watcher_count)


func _on_udp_offered(host: String, port: int, ticket: String) -> void:
	_live_offer = {"host": host, "port": port, "ticket": ticket}
	_start_live()


func _start_live() -> void:
	# O navegador não tem UDP: o canal só gastaria tentativas e erros no console,
	# e o relay já leva tudo (quem joga do celular manda a cópia, ver `send_live`).
	if not _live_wanted or _live_offer.is_empty() or OS.has_feature("web"):
		return
	if _live == null:
		_live = LiveLink.new()
		_live.name = "LiveLink"
		_live.received.connect(func(seat: int, kind: int, stamp: int, body: PackedByteArray):
			_take_live(seat, kind, stamp, body, "udp"))
		add_child(_live)
	_live.open(_live_offer["host"], _live_offer["port"], _live_offer["ticket"])


func _stop_live() -> void:
	_live_wanted = false
	_live_offer = {}
	if _live != null:
		_live.close()
		_live.queue_free()
		_live = null
	_live_seen = {}
	_live_order = []
	live_stats = {"udp": 0, "relay": 0, "copies": 0}


func _take_live(seat: int, kind: int, stamp: int, body: PackedByteArray, path: String) -> void:
	var key := "%d:%d:%d" % [seat, kind, stamp]
	if _live_seen.has(key):
		return
	_live_seen[key] = true
	_live_order.append(key)
	if _live_order.size() > LIVE_SEEN:
		_live_seen.erase(_live_order.pop_front())
	live_stats[path] += 1
	if kind == FRAME_KIND:
		frame_received.emit({"n": stamp >> 16, "k": stamp & 0xFFFF, "x": body.to_int32_array(), "seat": seat})
	else:
		live_received.emit(seat, kind, stamp, body)


## O mar posicionado, casa a casa.
##
## Mandar a frota inteira dá ao adversário a informação que o jogo esconde, e
## isso é aceito de propósito: é o **desenho** que esconde, não o modelo. A
## alternativa — guardar o segredo de verdade e responder tiro a tiro "acertou" —
## obrigaria a confiar na resposta do outro lado, que é uma porta bem maior para
## trapaça do que um cliente modificado que espia. E quebraria a reconexão, que
## reconstrói a partida repetindo lances em cima de uma posição conhecida.
func send_fleet(cells: PackedInt32Array) -> void:
	_send({"t": "fleet", "f": Array(cells)})


## Espectador pede (ou desiste de) jogar a próxima. Vai direto ao relay: o
## envelope do jogo continua mudo para quem assiste.
func request_next(on: bool) -> void:
	if is_spectator and _relay_bridge() != null:
		_relay_bridge().request_next(on, player_name)


## Jogador cede o assento ao primeiro da fila. A troca chega pelo
## [signal seat_swapped], para os dois lados e para quem assiste.
func yield_seat() -> void:
	if not is_spectator and _relay_bridge() != null:
		_relay_bridge().yield_seat()


func send_rematch() -> void:
	_send({"t": "rematch"})


func send_rematch_accept(white := -1) -> void:
	_send({"t": "rematch_ok", "w": white})


func send_rematch_decline() -> void:
	_send({"t": "rematch_no"})


func send_resign(ply: int) -> void:
	_send({"t": "resign", "n": ply})


## `kind`: `draw`, `draw_ok` ou `draw_no`.
func send_draw(kind: String, ply: int) -> void:
	_send({"t": kind, "n": ply})


## Como a partida de xadrez acabou, para o relay arbitrar o Elo. `winner_seat`
## -1 é empate. Fora do relay (rede local, NFC) não há árbitro, e nada sai.
func send_result(winner_seat: int, white_seat: int, plies: int, moves_hash: String) -> void:
	if _relay_bridge() != null and not is_spectator:
		_relay_bridge().send_result(winner_seat, white_seat, plies, moves_hash)


## A lista de lances inteira, mandada pelos dois lados depois de uma reconexão.
## Quem estiver atrás replaya a diferença; os dois rodam o mesmo ruleset
## determinístico, então a posição é reconstruída em vez de transferida.
func send_sync(moves: Array, clocks: Array = [], white := -1, done := false) -> void:
	_send({"t": "sync", "m": moves, "c": clocks, "w": white, "d": done})


## O histórico que chegou traz lance que `mine` não tem. Mais curto, é o pedido de
## quem perdeu um lance: responde com o nosso, senão ele fica parado para sempre.
func sync_is_news(moves: Array, mine: Array) -> bool:
	if moves.size() < mine.size():
		send_sync(mine)
	return moves.size() > mine.size()


## Puxa o histórico que chegou cedo demais, se houver.
##
## Toda cena de partida chama isto **depois** de se ligar em `sync_received` e de
## montar o próprio estado inicial. É a outra metade da correção de quem entra
## numa partida em curso: sem ela o histórico chega antes da cena e some, e o
## recém chegado joga um tabuleiro no início contra três que estão no meio.
func claim_sync() -> void:
	# A frota antes: sem ela o histórico da batalha naval não tem onde cair.
	if not _pending_fleet.is_empty():
		var fleet := _pending_fleet
		_pending_fleet = PackedInt32Array()
		fleet_received.emit(fleet)
	if _pending_sync.is_empty():
		return
	var pending := _pending_sync
	_pending_sync = {}
	sync_received.emit(pending["m"], pending["c"])


func _send(message: Dictionary) -> void:
	if not connected:
		return
	_send_direct(message)


## Usado também durante o aperto de mão, antes de `connected` valer.
##
## Espectador não fala: a cena é a mesma dos jogadores, e qualquer caminho dela
## que mande algo (resync, revanche, bye) morre aqui.
func _send_direct(message: Dictionary) -> void:
	if is_spectator:
		return
	if _relay_bridge() != null:
		_relay_bridge().send(message)


## Ponto único do protocolo.
##
## `from_seat` vem do servidor, não da mensagem: o relay carimba o remetente ao
## repassar (`relay_bridge.gd`), então ele é a única coisa aqui que um cliente
## modificado não consegue forjar. É por isso que ele viaja adiante em vez de
## ser descartado.
func _handle_message(message: Dictionary, from_seat: int) -> void:
	# Da plateia só vale a conversa. O relay já filtra; um `bye` de -1 aqui
	# derrubaria um assento que não existe.
	if from_seat == ChatLog.AUDIENCE and str(message.get("t", "")) != "chat":
		return
	if is_spectator and _handle_as_spectator(message, from_seat):
		return
	match str(message.get("t", "")):
		"welcome":
			_on_welcome(message)
		"ready":
			# O assento vem do **servidor** e não da mensagem: o campo `seat` que o
			# convidado manda serve à contagem do aperto de mão, mas guardar o nome
			# por ele deixaria qualquer um renomear o vizinho.
			_remember_name(from_seat, message.get("name"))
			_remember_look(from_seat, message.get("look"))
			_on_ready(int(message.get("seat", 1)))
		"look":
			_remember_look(from_seat, message.get("look"))
			names_changed.emit()
		"resume":
			# A lista inteira vem de volta: quem reabriu o app perdeu os nomes que
			# aprendeu, e o `resume` é o único aperto de mão que ele vê.
			_remember_names(message.get("names"))
			_remember_looks(message.get("looks"))
			# O relay entrega a mesma mensagem à mesa inteira, e quem responde é só
			# quem voltou: um `resumed` de quem nunca saiu faria quem recebeu mandar
			# o histórico inteiro uma vez por aparelho da mesa.
			if not _session_started:
				# Nunca esteve nesta partida — ou esteve, e o processo morreu. Para ele
				# o `resume` **é** o convite, e a tela de entrar só sai do lugar com o
				# `table_ready`.
				_mark_connected()
				_send_direct({"t": "resumed", "name": player_name, "look": player_look})
				_adopt_table(message)
				if seats == 2:
					opponent_joined.emit(Board.opponent(local_side))
				else:
					table_ready.emit(seats)
			elif not connected:
				# Caiu e voltou com a partida em memória: o `resume` é o aviso de que
				# o link voltou, mais a lista de máquinas, que mudou enquanto ele
				# estava fora.
				_mark_connected()
				_send_direct({"t": "resumed", "name": player_name, "look": player_look})
				_adopt_bots(message)
				link_restored.emit()
			else:
				# Outro assento voltou. Daqui só muda quem é máquina — e quem dirige
				# os bots precisa saber para parar de jogar por uma cadeira que
				# acabou de receber gente.
				_adopt_bots(message)
		"resumed":
			# O nome é de todos: quem voltou se apresenta à mesa inteira, e não só a
			# quem o recebeu.
			_remember_name(from_seat, message.get("name"))
			_remember_look(from_seat, message.get("look"))
			# O histórico sai de quem recebeu, e de mais ninguém.
			if _session_started and _greeter(from_seat) == local_seat:
				_mark_connected()
				link_restored.emit()
		"move":
			move_received.emit({
				"p": _packed(message.get("p")),
				"pr": int(message.get("pr", 0)),
				"n": int(message.get("n", -1)),
				"c": _list(message.get("c")),
				"seat": from_seat,
			})
		"live":
			_take_live(from_seat, int(message.get("k", -1)), int(message.get("s", -1)), Marshalls.base64_to_raw(str(message.get("b", ""))), "relay")
		"frame":
			var index := int(message.get("n", -1))
			var step := int(message.get("k", -1))
			if index >= 0 and step >= 0 and step <= 0xFFFF:
				_take_live(from_seat, FRAME_KIND, (index << 16) | step, _packed(message.get("x")).to_byte_array(), "relay")
		"sync":
			var history := _list(message.get("m"))
			# Teto no histórico recebido. Ele é replayado lance a lance do outro
			# lado, e uma lista de um milhão de entradas trava o aparelho por
			# minutos — a partida mais longa possível não passa de alguns milhares.
			if history.size() > SYNC_LIMIT:
				push_warning("Histórico recebido grande demais (%d); ignorado." % history.size())
				return
			var clocks := _list(message.get("c"))
			sync_white = int(message.get("w", -1))
			sync_done = bool(message.get("d", false))
			# Guardado quando ainda não há tela para receber.
			#
			# Quem entra numa partida em curso responde o `resume` na hora, e o
			# anfitrião devolve o histórico em poucos milissegundos — antes de a
			# cena da partida existir, porque ela só é montada depois do
			# `table_ready`. Emitido no vazio, o histórico se perdia e o recém
			# chegado abria um tabuleiro no início enquanto os outros jogavam.
			if sync_received.get_connections().is_empty():
				_pending_sync = {"m": history, "c": clocks}
				return
			sync_received.emit(history, clocks)
		"fleet":
			var fleet := _packed(message.get("f"))
			if fleet_received.get_connections().is_empty():
				_pending_fleet = fleet
				return
			fleet_received.emit(fleet)
		"rematch":
			rematch_requested.emit()
		"rematch_ok":
			rematch_accepted.emit(int(message.get("w", -1)))
		"rematch_no":
			rematch_declined.emit()
		"resign":
			resigned.emit(from_seat, int(message.get("n", -1)))
		"draw", "draw_ok", "draw_no":
			draw_message.emit(str(message.get("t")), int(message.get("n", -1)), from_seat)
		"bye":
			_drop_seat(from_seat)
		"sinal":
			_take_signal(message, from_seat)
		"chat":
			# Para todos, quem assiste inclusive; e de todos, a plateia inclusive.
			var entry := chat.receive(from_seat, message, Time.get_ticks_msec())
			if not entry.is_empty():
				chat_received.emit(entry)


## O que o espectador trata diferente dos jogadores. Devolve falso para o resto —
## lance, histórico, revanche e `bye` —, que segue o caminho de sempre: a cena
## do espectador é a mesma dos jogadores e recebe os mesmos sinais.
func _handle_as_spectator(message: Dictionary, from_seat: int) -> bool:
	match str(message.get("t", "")):
		"welcome":
			# A partida começou com o espectador já na sala. Quem joga de brancas
			# saiu na moeda; versão sem o campo é quem abriu.
			_begin_watch(message, int(message.get("w", 0)), [], [])
		"watch_state":
			var history := _list(message.get("m"))
			if history.size() > SYNC_LIMIT:
				return true
			_begin_watch(message, int(message.get("w", 0)), history, _list(message.get("c")))
		"resume":
			# Um jogador voltou. Para quem assiste só os nomes interessam; o resto do
			# `resume` é convite a jogar, e espectador não joga.
			_remember_names(message.get("names"))
			_remember_looks(message.get("looks"))
		"resumed":
			_remember_name(from_seat, message.get("name"))
			_remember_look(from_seat, message.get("look"))
			# Quem tinha caído voltou: o tabuleiro de quem assiste descongela.
			if _watch_started and not connected:
				connected = true
				link_restored.emit()
		_:
			return false
	return true


## A mesa e o histórico, para quem assiste. Chega pelo `welcome` (partida que
## começa com o espectador já na sala) ou pelo `watch_state` (partida em curso).
## Um segundo `watch_state` — outro espectador entrou — vira um resync comum.
func _begin_watch(message: Dictionary, white: int, history: Array, clocks: Array) -> void:
	_adopt_table(message)
	white_seat = white
	sync_white = -1
	_mark_connected()
	if sync_received.get_connections().is_empty():
		_pending_sync = {"m": history, "c": clocks}
	else:
		sync_received.emit(history, clocks)
	if not _watch_started:
		_watch_started = true
		watch_started.emit()


## A partida inteira para quem acabou de chegar para assistir. O relay entrega a
## todos os espectadores; quem já estava em dia descarta como resync repetido.
func send_watch_state(moves: Array, clocks: Array, white: int) -> void:
	var state := _welcome()
	state["t"] = "watch_state"
	state["m"] = moves
	state["c"] = clocks
	state["w"] = white
	_send(state)


## Uma lista vinda da rede, ou vazia.
##
## O que chega aqui saiu de um `JSON.parse_string`, então o **tipo** de cada
## campo é escolha de quem mandou: um `"p"` que venha texto ou número faz a
## conversão direta virar erro de execução no meio do tratador de mensagem. Os
## dois converters abaixo existem só para isso — o conteúdo continua sendo
## conferido pelas regras do jogo, que é onde essa conferência pertence.
static func _list(value: Variant) -> Array:
	return Array(value) if value is Array else []


## Elemento a elemento, e não `PackedInt32Array(array)`: a conversão em bloco
## também é erro de execução quando **um** item não é número, e um lance com uma
## string no meio é exatamente o que um cliente adulterado manda. Lista suja
## inteira vira vazia, e as regras recusam a vazia como recusariam qualquer
## caminho impossível.
static func _packed(value: Variant) -> PackedInt32Array:
	var numbers := PackedInt32Array()
	for item in _list(value):
		if not (item is int or item is float):
			return PackedInt32Array()
		numbers.append(int(item))
	return numbers


## Um assento se desfez para valer. Numa mesa de dois isso acaba a partida; numa
## mesa maior, a cadeira vira máquina e quem ficou continua jogando.
##
## A diferença não é de grau. `opponent_left` foi escrito quando toda sala tinha
## dois lugares, e aplicá-lo a uma mesa de seis significa que um 4G caindo acaba
## o jogo das outras cinco pessoas — que é o que acontecia até aqui, porque o
## assento de quem sumiu chegava e era descartado.
## Tira uma cadeira da lista de máquinas. É o inverso de [method _drop_seat], e
## acontece quando um humano senta nela.
func _release_bot_seat(seat: int) -> void:
	var at := bot_seats.find(seat)
	if at < 0:
		return
	bot_seats.remove_at(at)
	bots_changed.emit()
	seat_returned.emit(seat)


func _drop_seat(seat: int) -> void:
	if seats <= 2:
		_end_session()
		return
	if seat < 0 or bot_seats.has(seat):
		return
	bot_seats.append(seat)
	# A sessão **não** cai: os outros continuam.
	# `seat_left` **antes** de `bots_changed`. Quem escuta os dois guarda a própria
	# cópia da lista e a relê no `bots_changed`; na ordem inversa o aviso de saída
	# já lia a cadeira como máquina e dizia "Jogador 3 (bot) saiu".
	seat_left.emit(seat)
	bots_changed.emit()
	_settle_empty_table()


## Este aparelho voltou de uma queda e não há mais ninguém na sala: quem mandaria
## o `resume` foi embora enquanto ele estava fora, e esperar por ele é esperar para
## sempre. Mesa de dois espera a carência, como quando é o outro que cai; na maior
## as cadeiras viram máquina na hora e a partida segue.
func _settle_empty_table() -> void:
	if connected or not _session_started or _opponent_gone or is_spectator or _relay_bridge() == null:
		return
	for seat in _relay_bridge().present_seats():
		if seat != local_seat:
			return
	if seats <= 2:
		_on_relay_peer_gone(1 - local_seat)
		return
	for seat in seats:
		if seat != local_seat and not bot_seats.has(seat):
			# Termina aqui: o `_drop_seat` volta a esta função para a próxima.
			_drop_seat(seat)
			return
	_mark_connected()
	link_restored.emit()


## Este aparelho é o que joga pelos bots: o **menor assento que ainda é humano**.
##
## Era "o assento 0, sempre", e isso deixou de bastar quando um assento pode
## virar máquina no meio da partida — se quem sai é o 0, ninguém sobra para rolar
## o dado das máquinas e a mesa para de andar sozinha.
##
## Continua sendo um aparelho só, que é o que importa: dois rolando o dado do
## mesmo bot dariam dois lances para a mesma vez.
func bot_driver() -> int:
	for seat in seats:
		if not bot_seats.has(seat):
			return seat
	return 0


func drives_bots() -> bool:
	return local_seat == bot_driver()


## O oponente foi embora e não volta. Diferente de `link_lost`, que congela o
## tabuleiro esperando uma reconexão.
func _end_session() -> void:
	if _opponent_gone:
		return
	_opponent_gone = true
	connected = false
	_absence_token += 1
	opponent_left.emit()


func _mark_connected() -> void:
	connected = true
	_session_started = true


## O carimbo das regras, colado no código do `welcome`. Muda quando a mesma
## tacada passa a dar outra mesa, ou quando o número da sala muda de formato (as
## pistas do kart): duas versões na mesma partida divergiriam já no começo. A versão
## sem o carimbo lê "Código incorreto" e sai; a nova diz
## o que houve (ver [method _on_welcome]).
##
## A atualização obrigatória não basta: o app aberto só pergunta de tempos em
## tempos, e a versão do navegador não pergunta.
## ponytail: só o convite confere; quem assiste e senta pela fila passa.
const RULES_STAMP := {&"pool": "/2", &"kart": "/5"}


## Tudo o que os outros precisam para jogar a mesma partida: qual jogo, quantos
## são e em que ritmo.
##
## `side` continua indo, e só é lido em mesa de dois: lá o assento e a cor são a
## mesma coisa dita de duas formas, e quem recebe usa a que já usava. Numa mesa
## de quatro a cor de cada um é o próprio assento, e um campo com uma cor só não
## teria como responder pelos três.
func _welcome() -> Dictionary:
	return {
		"t": "welcome",
		"code": _expected_code + str(RULES_STAMP.get(game_id, "")),
		"game": String(game_id),
		"side": Board.opponent(HOST_SIDE),
		"seats": seats,
		"bots": Array(bot_seats),
		"tc": time_control,
		"opt": option,
		"names": _name_list(),
		"looks": _look_list(),
		# O assento das brancas. A revanche troca as cores, e quem volta com o
		# processo morto não tem como saber disso: sem este campo ele tirava a cor
		# do assento e voltava com as peças da primeira partida.
		"w": _white_seat_now(),
	}


## Quem joga de brancas agora. Quem joga lê do próprio lado, que a revanche
## troca; quem assiste já guarda em `white_seat`.
func _white_seat_now() -> int:
	if seats != 2 or is_spectator:
		return white_seat
	return local_seat if local_side == Board.Side.WHITE else 1 - local_seat


# --- nomes --------------------------------------------------------------------


## Quem é quem na mesa: assento → nome escolhido no aparelho de cada um.
##
## Até aqui cada aparelho só sabia o **próprio** nome, e todos os outros eram
## "Oponente" ou "Jogador 3" — numa mesa de seis, cinco desconhecidos numerados.
##
## Quem anuncia é cada um, e o anúncio vai junto do aperto de mão que já existia:
## quem abre manda a lista inteira no `welcome`, e quem entra devolve o próprio
## nome no `ready`. Como o relay entrega a mensagem a **todos** os presentes, o
## `ready` de um convidado também chega aos outros convidados — não é preciso o
## anfitrião repassar nada.
##
## Não é um segundo canal a sincronizar: se um nome se perder, a partida continua
## exatamente igual e o cartão volta a dizer "Jogador 3". Nome é enfeite, e é por
## isso que ele pode viajar por fora do histórico de lances.
var player_names := {}
## Assentos cujo nome o relay conferiu na conta, cada um com o perfil público da
## conta (ver [method profile_of]). O apelido que o aparelho do outro mandar
## depois não passa por cima do nome confirmado.
var verified_seats := {}

## Como **este** aparelho se apresenta.
##
## Campo, e não uma leitura de `Prefs` na hora de mandar. Os dois motivos:
##
## - este arquivo é transporte, e o resto da configuração de sessão já mora aqui
##   como campo (`game_id`, `time_control`, `option`). Ir buscar preferência de
##   app no meio do protocolo é a camada errada perguntando;
## - `Prefs` é **estático**, um cache por processo. Os testes de rede levantam
##   quatro links no mesmo processo, e com a leitura direta os quatro se
##   apresentavam com o último nome gravado — o que fez o primeiro teste destes
##   sair com os nomes trocados entre si.
##
## Preenchido em `host_relay`/`join_relay` a partir do `Prefs` quando ninguém o
## escreveu, que é o caso do app. Ali não tem como esquecer.
var player_name := ""


## O visual (`Cosmetics`) de cada assento, como cada aparelho disse no aperto de
## mão, pelo mesmo caminho do nome: `ready`, `resumed` e a lista no `welcome`.
## Enfeite como o nome: confiado (o servidor não confere o de ninguém aqui) e,
## se se perder, a bola volta à cor do assento.
var looks := {}
## O visual **deste** aparelho. Como [member player_name]: preenchido do `Prefs`
## quando ninguém o escreveu, e os testes de rede escrevem o deles antes.
var player_look := {}


## Como este assento se chama, ou vazio se ninguém disse.
func name_of(seat: int) -> String:
	return str(player_names.get(seat, ""))


## Este aparelho passou a usar o visual `look`. Numa sala, os outros ficam sabendo na
## hora; fora dela, o próximo aperto de mão o leva.
func wear(look: Dictionary) -> void:
	if look == player_look:
		return
	player_look = look
	# Sem cadeira ainda (o próprio visual entra em `looks` com ela), não há a quem contar.
	if is_spectator or not looks.has(local_seat):
		return
	_remember_look(local_seat, look)
	_send_look()
	names_changed.emit()


func _send_look() -> void:
	_send_direct({"t": "look", "look": player_look})


## O visual deste assento, ou vazio (o padrão) se ninguém disse.
func look_of(seat: int) -> Dictionary:
	return looks.get(seat, {})



func _look_list() -> Array:
	var pairs := []
	for seat in looks:
		pairs.append([seat, looks[seat]])
	return pairs


func _remember_look(seat: int, raw: Variant) -> void:
	if seat >= 0:
		looks[seat] = Cosmetics.clean(raw)


func _remember_looks(raw: Variant) -> void:
	for entry in _list(raw):
		# O próprio visual quem sabe é este aparelho: a lista pode ter saído antes de a
		# última troca chegar a quem a mandou.
		if entry is Array and (entry as Array).size() == 2 and int(entry[0]) != local_seat:
			_remember_look(int(entry[0]), entry[1])


## `{"user", "avatar", "elo"}` da conta confirmada no assento, ou vazio. `avatar`
## é o nome do arquivo na conta (vazio sem foto) e `elo` o do xadrez (0 sem).
func profile_of(seat: int) -> Dictionary:
	return verified_seats.get(seat, {})


func _name_list() -> Array:
	var pairs := []
	for seat in player_names:
		pairs.append([seat, player_names[seat]])
	return pairs


func _remember_name(seat: int, raw: Variant) -> void:
	var clean := _clean_name(raw)
	if seat < 0 or clean.is_empty() or verified_seats.has(seat):
		return
	if str(player_names.get(seat, "")) == clean:
		return
	player_names[seat] = clean
	names_changed.emit()


func _remember_names(raw: Variant) -> void:
	for entry in _list(raw):
		if entry is Array and (entry as Array).size() == 2:
			_remember_name(int(entry[0]), entry[1])


## Nome vindo da rede, limpo antes de ser exibido.
##
## O que chega aqui é texto escolhido por **outra pessoa** e desenhado na nossa
## tela. Sem limite de tamanho ele estica um cartão até estourar a coluna; com
## quebra de linha ou caractere de controle ele empurra o resto da faixa para
## fora do lugar. Corta no mesmo limite do campo local e descarta tudo o que não
## for imprimível.
##
## O que isto **não** resolve é alguém se chamar como outro — apelido é apelido, e
## nenhuma limpeza distingue homônimo de impostor.
static func _clean_name(raw: Variant) -> String:
	if not (raw is String):
		return ""
	var text := ""
	for character in (raw as String):
		if character.unicode_at(0) >= 32:
			text += character
	return text.strip_edges().substr(0, Prefs.NAME_LIMIT)


## Começa a partida. Só quem abriu pode, e só antes de começar.
##
## A mesa cheia espera por esta chamada: dá tempo de ver quem entrou. As cadeiras
## em `empty_seats` viram máquina, que é a resposta para a sala que não enche —
## três amigos numa mesa de quatro esperando um quarto que não vem.
##
## Falso quando ainda falta alguém que não está em `empty_seats`. Pode ser chamada
## de novo se alguém cair no meio do aperto de mão.
func start_table(empty_seats := PackedInt32Array()) -> bool:
	if not is_host or _session_started or _relay_bridge() == null:
		return false
	if _relay_bridge().seats_taken() + empty_seats.size() < seats:
		return false
	bot_seats = empty_seats
	_ready_seats = {}
	_send_direct(_welcome())
	return true


## A descrição da mesa, aplicada a partir do que o anfitrião mandou.
##
## Extraída porque **dois** apertos de mão a entregam: o `welcome` de quem chega
## numa sala que ainda enche, e o `resume` de quem chega numa partida já em curso.
## Enquanto isso morava só dentro do `welcome`, o segundo caso ficava sem jogo,
## sem número de assentos e sem saber quais cadeiras são de máquina — e a tela de
## entrar não tinha o que abrir.
## Só a lista de cadeiras de máquina. É o único campo da mesa que muda depois de
## a partida começar, e por isso é o único que vale reaplicar num `resume` a quem
## já estava jogando.
func _adopt_bots(message: Dictionary) -> void:
	if not message.has("bots"):
		return
	var arriving := PackedInt32Array(message.get("bots", []))
	if arriving == bot_seats:
		return
	var released := PackedInt32Array()
	for seat in bot_seats:
		if not arriving.has(seat):
			released.append(seat)
	bot_seats = arriving
	bots_changed.emit()
	for seat in released:
		seat_returned.emit(seat)


func _adopt_table(message: Dictionary) -> void:
	game_id = StringName(str(message.get("game", game_id)))
	seats = int(message.get("seats", 2))
	bot_seats = PackedInt32Array(message.get("bots", []))
	time_control = int(message.get("tc", 0))
	option = int(message.get("opt", 0))
	_remember_names(message.get("names"))
	_remember_looks(message.get("looks"))
	# A cor sai do **nosso assento**, e não do campo `side` da mensagem.
	#
	# `side` descreve o convidado, porque quem mandava a mesa era sempre o
	# anfitrião. Agora quem recebe um assento de volta é quem ficou, e numa mesa de
	# dois o anfitrião que caiu é recebido pelo convidado: lido do campo, ele
	# voltava jogando com as peças do outro. O assento vem do servidor antes de
	# qualquer mensagem, e para um convidado as duas respostas são a mesma.
	if seats == 2:
		local_side = HOST_SIDE if local_seat == 0 else Board.opponent(HOST_SIDE)
		# Quem mandou sabe quem está de brancas depois de uma revanche. Versão sem
		# o campo fica com a conta do assento, como antes.
		if message.has("w"):
			white_seat = int(message["w"])
			local_side = Board.Side.WHITE if local_seat == white_seat else Board.Side.BLACK


## O aperto de mão, do lado de quem chegou. O código prova que se entrou *nesta*
## sala; divergência é recusada em vez de jogada.
func _on_welcome(message: Dictionary) -> void:
	if is_host:
		return
	var code := str(message.get("code", ""))
	if code != _expected_code + str(RULES_STAMP.get(StringName(str(message.get("game", ""))), "")):
		join_failed.emit(
			"Os dois aparelhos precisam da mesma versão do app." if code.begins_with(_expected_code)
			else "Código incorreto."
		)
		leave()
		return
	_adopt_table(message)
	_mark_connected()
	# O assento vai na resposta: quem abriu precisa saber **quem** respondeu para
	# contar até a mesa inteira. Numa mesa de dois a conta é a mesma de sempre.
	#
	# O nome vai junto, e o relay entrega a **todos** — então este `ready` é o que
	# apresenta este jogador aos outros convidados também, não só a quem abriu.
	_send_direct({"t": "ready", "seat": local_seat, "name": player_name, "look": player_look})
	if seats == 2:
		opponent_joined.emit(Board.opponent(local_side))
	else:
		table_ready.emit(seats)


## Resposta ao `welcome`, contada por quem abriu. A partida começa quando todos
## os outros assentos responderam — com dois, no primeiro; com quatro, no
## terceiro. Começar antes seria começar sem alguém que a sala está esperando.
func _on_ready(seat: int) -> void:
	if not is_host:
		return
	_ready_seats[seat] = true
	# Só os humanos respondem. Esperar por um assento de máquina seria esperar
	# para sempre, que é o que acontecia antes de a conta descontar os bots.
	if _ready_seats.size() < seats - 1 - bot_seats.size():
		return
	if connected:
		return
	_mark_connected()
	if seats == 2:
		opponent_joined.emit(Board.opponent(local_side))
	else:
		table_ready.emit(seats)


# --- sala no relay ------------------------------------------------------------


func relay_available() -> bool:
	return _relay_bridge() != null and _relay_bridge().is_configured()


## `seats` é a capacidade da mesa. Sai do catálogo (`Game.players_of`) e não
## daqui: quantos jogadores um jogo tem é regra dele, e este arquivo não conhece
## jogo nenhum.
##
## `white` é o assento que joga de brancas numa mesa de dois. Também sai de quem
## chama: xadrez e damas tiram na moeda (`pairing.gd`), o resto fica com quem
## abriu. Chega aos outros no `"w"` do `welcome`.
func host_relay(id: StringName, code: String, listed := false, seats := 2, white := 0) -> void:
	if not _wire_relay():
		relay_unavailable.emit("Servidor de partidas indisponível neste build.")
		return
	is_host = true
	game_id = id
	white_seat = white
	local_side = Board.Side.WHITE if white == 0 else Board.Side.BLACK
	local_seat = 0
	self.seats = seats
	bot_seats = PackedInt32Array()
	_ready_seats = {}
	_expected_code = code
	_default_name()
	# Depois do `_default_name()`: o apelido que vai para a lista é o mesmo que os
	# outros jogadores vão ver no cartão durante a partida, e lê-lo antes mandaria
	# vazio para quem nunca escreveu um nome.
	_relay_bridge().host_room(code, id, listed, time_control, seats, player_name)


## A chave do assento que o servidor nos deu, ou vazio fora de sala. `Game` a
## guarda em disco para a volta depois de o processo morrer.
func seat_key() -> String:
	return _relay_bridge().seat_key() if _relay_bridge() != null else ""


## A partida acabou para este aparelho porque **o outro** foi embora — numa mesa de
## dois. Diferente de uma queda nossa, que ainda tem para onde voltar.
func session_ended() -> bool:
	return _opponent_gone


## Código da sala desta partida, ou vazio fora de rede.
##
## `_expected_code` já existia como a conferência de quem entra na sala certa; o
## que faltava era alguém poder **ler** o código depois. A tela de partida mostra
## para o caso de um aparelho cair: quem caiu volta digitando isto, e sem ele o
## código só existia na tela de pareamento, que ninguém vê mais depois que a
## partida começa.
func room_code() -> String:
	return _expected_code


## Endereço da lista pública de salas, ou vazio sem relay configurado.
func rooms_url() -> String:
	return _relay_bridge().rooms_url() if _relay_bridge() != null else ""


func live_url() -> String:
	return _relay_bridge().live_url() if _relay_bridge() != null else ""


## Entra para assistir. A tela de entrar espera o `watch_started`; recusa
## (sala inexistente, espectadores demais) chega pelo `join_failed`.
func watch_relay(code: String) -> void:
	if not _wire_relay():
		join_failed.emit("Servidor de partidas indisponível neste build.")
		return
	is_host = false
	is_spectator = true
	_watch_started = false
	local_seat = -1
	seats = 2
	bot_seats = PackedInt32Array()
	player_names = {}
	looks = {}
	verified_seats = {}
	_expected_code = code
	# Quem assiste também tem nome: é o que a fila mostra se ele pedir a vez.
	_default_name()
	_relay_bridge().watch_room(code)


func join_relay(code: String, id: StringName, key := "") -> void:
	if not _wire_relay():
		join_failed.emit("Servidor de partidas indisponível neste build.")
		return
	is_host = false
	game_id = id
	# A capacidade real vem do `welcome`: quem entra não sabe de que tamanho é a
	# mesa até quem abriu contar. Dois é o palpite que vale para três dos quatro
	# jogos, e ele é substituído antes de qualquer partida começar.
	seats = 2
	bot_seats = PackedInt32Array()
	_ready_seats = {}
	_expected_code = code
	_default_name()
	_relay_bridge().join_room(code, key)


## Preenche o nome com o dos ajustes quando ninguém o escreveu.
##
## Nos dois pontos em que uma sessão nasce, e não numa terceira função que cada
## tela nova teria de lembrar de chamar. `Prefs.player_name()` nunca devolve
## vazio — ele tem um padrão —, então vazio aqui significa "ninguém escreveu", e
## é só nesse caso que o campo é preenchido: os testes de rede escrevem o deles
## antes, e não querem o do arquivo.
func _default_name() -> void:
	if player_name.is_empty():
		player_name = Prefs.player_name()
	if player_look.is_empty():
		player_look = Prefs.look()


func _wire_relay() -> bool:
	if _relay_wired:
		return true
	if _relay_bridge() == null:
		return false
	_relay_wired = true
	_relay_bridge().seated.connect(_on_relay_seated)
	_relay_bridge().peer_present.connect(_on_relay_peer_present)
	_relay_bridge().peer_arrived.connect(_on_relay_peer_arrived)
	_relay_bridge().peer_gone.connect(_on_relay_peer_gone)
	_relay_bridge().message_received.connect(_handle_message)
	_relay_bridge().failed.connect(_on_relay_failed)
	_relay_bridge().state_changed.connect(_on_relay_state_changed)
	_relay_bridge().watching.connect(_on_relay_watching)
	_relay_bridge().watchers_changed.connect(_on_relay_watchers)
	_relay_bridge().identity.connect(_on_relay_identity)
	_relay_bridge().queue_changed.connect(_on_relay_queue)
	_relay_bridge().swapped.connect(_on_relay_swapped)
	_relay_bridge().rated.connect(func(ratings: Array): rated.emit(ratings))
	_relay_bridge().udp_offered.connect(_on_udp_offered)
	return true


## O relay confirmou que assistimos. O jogo vem daqui; a mesa, do primeiro
## `welcome` ou `watch_state`. Numa reconexão, é o aviso de que o link voltou —
## o histórico atualizado chega logo atrás, porque a nossa volta muda o contador
## e quem descreve a partida responde a ele.
func _on_relay_watching(game: String, capacity: int) -> void:
	game_id = StringName(game)
	seats = capacity
	if _watch_started and not connected:
		connected = true
		link_restored.emit()


## O contador mudou. Com alguém assistindo, quem descreve a partida manda a foto
## dela — a cada mudança, e não só quando aumenta: uma saída e uma entrada ao
## mesmo tempo deixam o número igual, e o recém chegado ficaria sem partida.
## Quem já estava em dia descarta a repetida.
func _on_relay_watchers(count: int) -> void:
	watcher_count = count
	watchers_changed.emit(count)
	if count > 0 and _session_started and not is_spectator and _greeter(-1) == local_seat:
		watcher_joined.emit()


func _on_relay_queue(names: PackedStringArray, position: int) -> void:
	queue_names = PackedStringArray()
	for raw in names:
		var clean := _clean_name(raw)
		queue_names.append(clean if not clean.is_empty() else "Alguém")
	queue_position = position
	queue_changed.emit()


## O assento `seat` trocou de dono. Os papéis trocam aqui com as cores da partida
## que acabou; a cena começa a próxima como revanche, e é ela que inverte as cores
## — para os jogadores pelo `local_side`, para quem assiste pelo `white_seat`.
##
## Nenhum aperto de mão novo: a sessão continua a mesma, e quem sentou já tinha a
## mesa (`_adopt_table`) desde que começou a assistir.
func _on_relay_swapped(seat: int, raw_name: String, key: String, watchers: int) -> void:
	if seats != 2 or seat < 0 or seat > 1:
		return
	if not key.is_empty() and is_spectator:
		# Sentamos.
		local_side = HOST_SIDE if white_seat == seat else Board.opponent(HOST_SIDE)
		local_seat = seat
		is_spectator = false
		watcher_count = watchers
		watchers_changed.emit(watchers)
	elif key.is_empty() and not is_spectator and seat == local_seat:
		# Cedemos.
		white_seat = local_seat if local_side == HOST_SIDE else 1 - local_seat
		is_spectator = true
		is_host = false
		local_seat = -1
		_watch_started = true
	# O nome de antes era de quem saiu; o confirmado pela conta chega depois, pelo
	# `identity` de quem sentou.
	verified_seats.erase(seat)
	player_names.erase(seat)
	looks.erase(seat)
	_remember_name(seat, player_name if seat == local_seat else raw_name)
	if seat == local_seat:
		_remember_look(seat, player_look)
	names_changed.emit()
	seat_swapped.emit(seat)


## Nosso lugar, confirmado pelo servidor — inclusive depois de uma reconexão,
## quando ele vem igual.
##
## Num jogo de dois o assento **é** a cor, e derivá-la aqui é ter uma fonte só:
## antes quem abria escrevia a sua em `host_relay` e quem entrava lia a do
## `welcome`, e as duas podiam discordar se o aperto de mão mudasse.
##
## `is_host` **não** sai daqui. Ele é o papel no aperto de mão — quem abriu a sala
## e manda o `welcome` —, e é decidido por quem chamou `host_relay`. Derivado do
## assento, o anfitrião que caía e voltava pelo código sentava no 0, se achava
## dono de uma sala por abrir e mandava um `welcome` novo: partida nova, com outra
## semente, enquanto os outros três seguiam na antiga.
func _on_relay_seated(seat: int, capacity: int) -> void:
	local_seat = seat
	seats = capacity
	# O próprio nome entra na lista aqui, e não no aperto de mão: é aqui que este
	# aparelho descobre **qual assento ele é**, e sem isso quem abre mandaria um
	# `welcome` sem se apresentar.
	_remember_name(seat, player_name)
	_remember_look(seat, player_look)
	if not _session_started:
		_send_look()
	# Só antes de a partida começar. Depois a cor é a da partida (moeda, revanche),
	# que este aparelho já tem; refazer pelo assento a apagava a cada reconexão.
	# Para quem entra é um palpite: o `welcome` ou o `resume` trazem a certa.
	if seats == 2 and not _session_started:
		local_side = Board.Side.WHITE if seat == white_seat else Board.Side.BLACK
	_settle_empty_table()


## Alguém sentou. A mesa cheia **não** começa sozinha: quem abriu é que manda o
## `welcome`, em [method start_table].
func _on_relay_peer_present(seat: int) -> void:
	# Voltou dentro da carência: a contagem de ausência em curso perde a validade.
	_absence_token += 1
	# O relay conta a quem chega o visual de quando cada conta entrou na sala, e ele
	# pode ter mudado desde então.
	if not _session_started:
		_send_look()
	# Depois de a partida começar, quem chega é recebido em
	# [method _on_relay_peer_arrived] — e por quem ficou, não por quem abriu.
	if not is_host or _session_started:
		return
	# Sentou numa cadeira que o `welcome` acabou de dar a uma máquina, com o aperto
	# de mão ainda em curso: a cadeira é dele, e a mesa inteira precisa saber.
	var at := bot_seats.find(seat)
	if at >= 0:
		bot_seats.remove_at(at)
		_send_direct(_welcome())


## Alguém chegou com a partida em curso: quem voltou de uma queda, ou quem senta
## numa cadeira de máquina. Um aparelho só responde — ver [method _greeter].
## Nome conferido pelo relay: vale por cima do apelido que o aparelho mandou.
func _on_relay_identity(seat: int, raw_name: String, profile := {}) -> void:
	var clean := _clean_name(raw_name)
	if seat < 0 or clean.is_empty():
		return
	var changed: bool = verified_seats.get(seat) != profile or str(player_names.get(seat, "")) != clean
	verified_seats[seat] = profile
	player_names[seat] = clean
	# O visual da conta chega aqui já na sala de espera; o `ready` da partida
	# manda o do aparelho por cima, como sempre.
	var look: Variant = profile.get("look", {})
	if look is Dictionary and not (look as Dictionary).is_empty() and not looks.has(seat):
		_remember_look(seat, look)
	if changed:
		names_changed.emit()


func _on_relay_peer_arrived(seat: int) -> void:
	# Pode ser outra pessoa no mesmo assento: o nome confirmado era do anterior.
	# Se for a mesma de volta, o relay confirma de novo logo em seguida.
	verified_seats.erase(seat)
	# Numa mesa de dois que já acabou para quem ficou, receber de volta abriria
	# uma partida do lado de lá contra uma tela de "a partida acabou" do lado de cá.
	if not _session_started or _opponent_gone or _greeter(seat) != local_seat:
		return
	# Um humano sentando numa cadeira de máquina a **retoma**.
	#
	# Vale para quem volta e para quem chega pela primeira vez numa mesa que
	# começou com bots. Sem esta linha ele entrava e continuava sendo jogado pela
	# máquina, com "(bot)" escrito no cartão e uma pessoa sentada ali — e o
	# aparelho que dirige os bots seguiria jogando por ele.
	#
	# A lista atualizada sai no `resume` logo abaixo, que o relay entrega a
	# **todos**: quem dirige as máquinas precisa parar de jogar por esta cadeira
	# no mesmo instante em que ela deixa de ser de máquina.
	_release_bot_seat(seat)
	# O `resume` carrega a **mesa inteira**, e não só os nomes.
	#
	# Ele nasceu para o aparelho que perdeu o Wi-Fi e voltou: aquele ainda tem
	# tudo em memória e só precisa saber que o link voltou. Mas o mesmo `resume` é
	# o que chega a quem **teve o app fechado e entrou de novo**, e esse não sabe
	# nada — nem qual jogo, nem de quantos é a mesa, nem quais cadeiras são de
	# máquina. Sem os campos ele sentava e ficava parado na tela de entrar, porque
	# nada dizia a ele que havia partida para abrir.
	var returning := _welcome()
	returning["t"] = "resume"
	_send_direct(returning)


## Quem recebe um assento que chega no meio da partida: o **menor assento humano
## presente na sala**, sem contar quem está chegando.
##
## Era "quem abriu a sala, sempre", e isso deixava sem resposta justamente o caso
## em que quem abriu é quem caiu: ninguém mais sabia receber, e ele voltava para
## uma sala muda. Todo aparelho que está na partida tem a mesa inteira em
## memória — jogo, semente, ritmo, máquinas e nomes —, então qualquer um pode
## descrevê-la. O que precisa ser único é **quem** descreve, e "o menor presente"
## é uma conta que todos fazem igual sem combinar nada.
##
## Presença vem do relay e não de `bot_seats` sozinha: numa mesa de dois quem cai
## não vira máquina, e é só a presença que diz que ele não está.
##
## -1 quando não sobrou ninguém para receber.
func _greeter(arriving: int) -> int:
	var present := PackedInt32Array()
	if _relay_bridge() != null:
		present = _relay_bridge().present_seats()
	for seat in seats:
		if seat == arriving or bot_seats.has(seat):
			continue
		if seat == local_seat or present.has(seat):
			return seat
	return -1


## O outro lado sumiu sem avisar. A sala fica de pé no servidor durante a
## carência, então isto congela a partida em vez de encerrá-la — mas só até a
## carência acabar. Sem esse limite o tabuleiro ficava em "reconectando" para
## sempre, que é o que acontecia quando o oponente fechava o app.
##
## Numa mesa de **mais de dois** não há espera: a cadeira vira máquina na hora, e
## volta a ser de quem caiu quando ele voltar ([method _on_relay_peer_arrived]).
## Congelar três pessoas por até noventa segundos à espera de uma é o 4G de uma
## acabando o jogo das outras — e trocar de Wi-Fi para dados custa ao bot, no
## máximo, uma jogada que o histórico entrega de volta para quem voltou.
##
## Numa mesa de dois a espera continua: ali não sobra partida para uma máquina
## preservar, e um bot jogando no lugar de quem caiu decidiria o resultado de um
## contra um.
func _on_relay_peer_gone(seat: int) -> void:
	if not _session_started:
		# Na espera a cadeira fica livre: quem sentar nela não herda o nome nem o visual.
		player_names.erase(seat)
		looks.erase(seat)
		verified_seats.erase(seat)
		names_changed.emit()
		return
	if _opponent_gone or bot_seats.has(seat):
		return
	if seats > 2:
		_drop_seat(seat)
		return
	if connected:
		connected = false
		link_lost.emit()

	_absence_token += 1
	var token := _absence_token
	await get_tree().create_timer(ABSENCE_LIMIT).timeout
	# O token muda se o oponente voltou, se saímos, ou se o `bye` chegou nesse
	# meio tempo. Só a contagem ainda válida desfaz o assento.
	if token == _absence_token and not connected:
		_drop_seat(seat)


func _on_relay_state_changed(state: RelayBridge.State) -> void:
	if state == RelayBridge.State.RECONNECTING and connected:
		connected = false
		link_lost.emit()


## A ponte só desiste depois de esgotar a janela de reconexão, então quando isto
## chega no meio da partida o oponente realmente foi embora.
func _on_relay_failed(reason: String) -> void:
	if _session_started:
		connected = false
		opponent_left.emit()
	elif is_host:
		push_warning("Não foi possível abrir a sala: %s" % reason)
		relay_unavailable.emit(reason)
	else:
		join_failed.emit(reason)


func _close_relay() -> void:
	if _relay_wired and _relay_bridge() != null:
		_relay_bridge().leave()
