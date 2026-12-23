class_name JoinPanel
extends VBoxContainer

## Entrar numa partida que já existe: a lista de salas abertas, o código de 6
## caracteres, o QR e o NFC — os quatro caminhos, num nó só.
##
## Era a metade "convidado" da tela de pareamento, e morava atrás da escolha do
## jogo: para chegar aqui era preciso dizer "xadrez" ou "damas" antes. Ordem
## errada — quem entra joga o que o anfitrião abriu, e o jogador descobria isso
## ao chegar numa lista onde a única sala aberta era do outro jogo. Agora a
## pergunta some: cada sala já diz de que jogo é, e o aperto de mão traz o jogo
## junto com o ritmo.
##
## Componente e não tela: `scenes/join.tscn` o mostra inteiro, e ele não sabe o
## que tem em volta. O que ele **não** faz é trocar de cena — quando o anfitrião
## responde, quem navega é a tela, que é quem sabe de onde o jogador veio.
##
## O **NFC fica ligado o tempo todo** em que a tela está aberta, quando o
## aparelho tem. Era um botão "Encostar (NFC)": o jogador tocava nele e só então
## encostava os aparelhos — dois passos para uma tecnologia cujo gesto inteiro é
## encostar, e um botão que não fazia nada visível, o que fazia metade das
## pessoas tocar de novo achando que não tinha pegado. No lugar dele ficou uma
## frase dizendo que já está ligado, que é a única coisa que o botão realmente
## comunicava.
##
## A câmera continua atrás de um toque, e a diferença não é de gosto: ler NFC não
## acende nada nem pede permissão em tempo de execução, e a câmera faz as duas
## coisas. Rádio que custa é rádio que se liga quando pedem.
##
## O campo do código vem **antes** da lista, e não depois: quem chega aqui com um
## código na mão sabe exatamente o que quer, e é o caminho que funciona mesmo com
## a sala privada — a lista só mostra as públicas.

## Erro que muda o que o jogador deve fazer: código errado, sala cheia, leitura
## de outro app. Vai para o toast da tela, e não para a linha de status daqui —
## o rodapé é onde uma mensagem morre sem ninguém ver.
signal failed(message: String)

## Tocou em "Criar a minha". Criar sala é pela página de um jogo, e os jogos moram
## na aba Jogos: a tela leva para lá — o painel não navega, como nenhum componente
## do app. Um caminho só para criar, em vez de dois.
signal create_requested

## Trava contra dois toques seguidos em "Entrar", ou um QR lido no meio de uma
## tentativa que ainda não respondeu.
var _joining := false:
	set(value):
		_joining = value
		# Quem já está entrando não precisa da lista: ela para de perguntar.
		%Rooms.set_process(not value)
## Código da sala para onde se está **voltando** com a chave guardada, ou vazio. É o
## que transforma um "nenhuma partida com esse código" genérico em "essa partida já
## acabou" — e o que diz que a cadeira guardada pode ser esquecida.
var _rejoining := ""
var _resume_card: ResumeCard = null


func _ready() -> void:
	# Sem servidor de partidas o painel inteiro sai. Uma lista permanentemente
	# vazia com um campo de código que não leva a lugar nenhum lê como app
	# quebrado; o rodapé da tela já diz `On-line: não` uma vez.
	visible = Net.relay_available()
	if not visible:
		return

	Net.join_failed.connect(_on_join_failed)
	Pairing.payload_received.connect(join_payload)
	Pairing.payload_rejected.connect(_on_payload_rejected)
	Pairing.relay.state_changed.connect(_on_relay_state_changed)
	Pairing.relay.seated.connect(func(_seat: int, _capacity: int): _show_waiting())
	Pairing.relay.peer_present.connect(func(_seat: int): _show_waiting())
	Pairing.relay.peer_gone.connect(func(_seat: int): _show_waiting())
	Pairing.relay.watching.connect(_on_watching)
	Pairing.nfc.failed.connect(_fail)
	Pairing.qr_scanner.failed.connect(_fail)

	%Rooms.enter_requested.connect(_enter_room)
	%Rooms.watch_requested.connect(_watch_room)
	# Não há botão de entrar: a sexta casa entra. Quem acabou de digitar o código
	# inteiro não deveria ter de procurar um botão.
	%CodeInput.completed.connect(func(_code: String) -> void: _join_by_code())
	%ScanButton.pressed.connect(_start_scan)
	# O mesmo código, pelo Bluetooth: dois celulares lado a lado, sem internet. Só
	# onde há rádio para isso.
	%BluetoothButton.visible = Pairing.ble.is_available()
	%BluetoothButton.pressed.connect(_join_by_code.bind(true))
	%CreateLink.add_theme_color_override("font_color", AppTheme.ACCENT)
	%CreateLink.add_theme_color_override("font_hover_color", AppTheme.ACCENT)
	%CreateLink.add_theme_font_size_override("font_size", AppTheme.SIZE_BODY_S)
	%CreateLink.pressed.connect(func() -> void: create_requested.emit())
	%ScanButton.visible = Pairing.qr_scanner.is_available()

	_set_hint()
	_clear_status()

	# O NFC escuta desde já: o gesto dele é encostar, e um botão antes disso é um
	# passo que não faz nada visível.
	if Pairing.nfc.is_available():
		Pairing.nfc.listen()

	_offer_rejoin()


## O mesmo cartão da tela inicial, no topo do painel. Quem caiu e vem direto para
## Online procurar a partida é exatamente quem precisa dele.
func _offer_rejoin() -> void:
	var pending := Prefs.pending_rejoin(int(Time.get_unix_time_from_system()))
	if pending.is_empty():
		return
	_resume_card = ResumeCard.new()
	_resume_card.game_id = pending["game"]
	_resume_card.code = pending["code"]
	_resume_card.left_at = pending["left"]
	_resume_card.resume_pressed.connect(func(id: StringName, code: String) -> void:
		_enter_room(id, code)
	)
	_resume_card.dismissed.connect(_drop_rejoin)
	add_child(_resume_card)
	move_child(_resume_card, 0)


func _drop_rejoin() -> void:
	Prefs.forget_rejoin()
	if _resume_card != null:
		_resume_card.queue_free()
		_resume_card = null


## Tudo o que este painel acendeu é apagado aqui. Um link já estabelecido
## sobrevive — o socket do relay em particular *é* a partida, e pertence a `Net`.
func _exit_tree() -> void:
	Pairing.nfc.stop()
	Pairing.qr_scanner.stop()


# --- os quatro caminhos -------------------------------------------------------


func _join_by_code(bluetooth := false) -> void:
	var code: String = %CodeInput.code
	if code.length() != Pairing.CODE_LENGTH:
		_fail("O código tem %d caracteres." % Pairing.CODE_LENGTH)
		return
	# Sem jogo junto: quem digita um código não sabe — nem precisa saber — o que o
	# anfitrião abriu, e o aperto de mão é quem responde isso.
	_enter_room(Game.game_id, code, bluetooth)


## Assistir. A tela troca de cena no `Net.watch_started`; recusa (sala que não
## existe, espectadores demais) volta pelo `join_failed`, como a de entrar.
func _watch_room(code: String) -> void:
	if _joining:
		_fail("Já estou tentando entrar numa sala. Espere terminar para tentar outra.")
		return
	_joining = true
	Game.mode = Game.Mode.ONLINE
	# Assistir só existe pela internet.
	Pairing.relay.via_bluetooth = false
	_set_status("Entrando para assistir a sala %s…" % code)
	Net.watch_relay(code)


## O relay confirmou a sala. Jogo que ainda não tem tela de espectador é recusado
## aqui, antes de esperar por uma partida que nunca seria desenhada.
func _on_watching(game_id: String, _capacity: int) -> void:
	if not _joining or RoomList.WATCHABLE.has(StringName(game_id)):
		return
	Net.leave()
	_on_join_failed("Assistir ainda não está disponível para %s." % Game.game_title(StringName(game_id)))


func _start_scan() -> void:
	_set_status("Abrindo a câmera…")
	Pairing.qr_scanner.start()


## Um QR lido ou uma tag NFC. O payload traz o jogo junto com o código, então
## quem leu um QR de xadrez segue o anfitrião mesmo tendo aberto o app pensando
## em damas.
##
## Público porque a tela também chama: um QR lido antes de o Android recolher o
## app sobrevive no plugin, e o pareamento continua por aqui.
func join_payload(info: Dictionary) -> void:
	# Assistir a um amigo, vindo da gaveta de amigos do menu.
	if info.get("watch", false):
		_watch_room(str(info.get("code", "")))
		return
	# O QR ou o toque de uma sala sem internet já diz que é pelo Bluetooth.
	_enter_room(
		StringName(str(info.get("game", Game.game_id))), str(info.get("code", "")),
		info.get("bluetooth", false)
	)


func _enter_room(id: StringName, code: String, bluetooth := false) -> void:
	if code.is_empty():
		return
	if _joining:
		_fail("Já estou tentando entrar numa sala. Espere terminar para tentar outra.")
		return
	_joining = true
	if bluetooth:
		var problem: String = await Pairing.ble.prepare()
		if not is_inside_tree():
			return
		if not problem.is_empty():
			_joining = false
			_fail(problem)
			return
	# Explícito nos dois sentidos: a ponte é a mesma, e o modo da última partida
	# não pode decidir por onde vai esta.
	Pairing.relay.via_bluetooth = bluetooth
	Game.mode = Game.Mode.ONLINE
	Game.role = Game.Role.GUEST
	Game.game_id = id
	_set_status("Procurando a sala %s…" % code)
	# Qualquer caminho até a sala leva a chave, se este aparelho tiver uma para ela:
	# o cartão de voltar, o código digitado, a sala tocada na lista ou o QR. Quem
	# caiu não precisa saber qual deles devolve a cadeira certa.
	var key := Prefs.rejoin_key(code)
	_rejoining = code.to_upper() if not key.is_empty() else ""
	Net.join_relay(code, id, key)


# --- retorno ------------------------------------------------------------------


func _on_relay_state_changed(state: RelayBridge.State) -> void:
	if Net.connected or not _joining:
		return
	match state:
		RelayBridge.State.CONNECTING:
			_set_status(
				"Procurando a partida pelo Bluetooth…" if Pairing.relay.via_bluetooth
				else "Falando com o servidor…"
			)
		# Mesa cheia também é espera: quem começa é quem abriu a sala.
		RelayBridge.State.WAITING, RelayBridge.State.LINKED:
			_show_waiting()
		RelayBridge.State.RECONNECTING:
			_set_status("Conexão instável; tentando de novo…")
		_:
			pass


## Quem já está na sala, enquanto ela não enche.
##
## Numa mesa de quatro, "aguardando" sem número é uma espera sem fim aparente:
## quem entrou não sabe se falta um ou três. Numa de dois o número não diz nada
## que a frase já não diga.
##
## Chamado também quando alguém chega ou sai, e não só na troca de estado: entre
## o segundo e o quarto jogador o estado continua sendo `WAITING`, e sem isso o
## contador ficava congelado em "1 de 4".
## A espera saiu da linha de status e virou painel, e o painel é da **cena**.
##
## A linha dizia o número e não dizia em que partida se entrou — que é a dúvida de
## quem digitou um código que alguém mandou por mensagem. E ela é pequena no meio
## de uma tela que, durante a espera, não tem mais nada para tocar: lia como app
## travado.
##
## Quem desenha é a cena porque o painel cobre a tela inteira, e este nó é uma
## faixa dentro dela. O sinal leva o que o relay já sabe assim que dá a cadeira —
## jogo, código e lotação —, tudo antes de o anfitrião ter dito qualquer coisa.
signal waiting(game_id: StringName, code: String, present: PackedInt32Array, capacity: int, local_seat: int)
signal waiting_ended


func _show_waiting() -> void:
	if not _joining:
		return
	# Quem assiste não tem cadeira na mesa que enche: só espera ela começar.
	if Net.is_spectator:
		_set_status("Na sala. A partida começa quando os jogadores chegarem…")
		return
	# Pedida e ainda não dada, a cadeira não diz de que jogo é a sala.
	if Pairing.relay.game().is_empty():
		return
	var capacity := Pairing.relay.capacity()
	waiting.emit(
		Pairing.relay.game(), Pairing.relay.room_code(), Pairing.relay.present_seats(),
		capacity, Pairing.relay.seat()
	)
	if capacity > 2:
		_set_status("Na sala: %d de %d jogadores." % [Pairing.relay.seats_taken(), capacity])
	else:
		_set_status("Entrou na sala. Aguardando o anfitrião…")


func _on_join_failed(reason: String) -> void:
	_joining = false
	waiting_ended.emit()
	_clear_status()
	if not _rejoining.is_empty():
		_rejoining = ""
		# Recusa que não muda tentando de novo: a sala acabou, ou a cadeira foi de
		# outra pessoa e a mesa encheu. A partida guardada deixa de ser oferecida —
		# um cartão que sempre leva ao mesmo erro é pior que cartão nenhum.
		match Pairing.relay.refusal():
			"room_not_found":
				_drop_rejoin()
				reason = "Essa partida já acabou — a sala foi fechada."
			"room_full":
				_drop_rejoin()
				reason = "Sua cadeira foi ocupada e a mesa está cheia."
	_fail(reason)


## Desistiu da espera. Larga a cadeira em vez de só fechar o painel: o servidor a
## reservou, e uma cadeira ocupada por ninguém deixa a sala "cheia" com gente de
## menos até a carência expirar.
func give_up() -> void:
	_joining = false
	%CodeInput.clear()
	waiting_ended.emit()
	_clear_status()
	Net.leave()


## A linha de status só existe **enquanto algo acontece**. Parada, ela dizia
## "escolha uma sala ou digite o código" embaixo de uma lista de salas e de um
## campo de código — instrução para quem já está olhando para os dois, e uma
## terceira linha de texto numa região que já tinha duas.
##
## Sumir e não esvaziar: uma linha vazia continua ocupando altura, e o espaço
## abre e fecha sozinho a cada mensagem.
func _clear_status() -> void:
	%Status.text = ""
	%Status.visible = false


func _set_status(message: String) -> void:
	%Status.text = message
	%Status.visible = true


## Algo foi decodificado, só não era nosso — um QR qualquer, ou um anfitrião
## rodando um build antigo. Dizer isso é melhor que parecer um leitor morto.
func _on_payload_rejected(text: String) -> void:
	var preview := text.substr(0, 40)
	if text.length() > 40:
		preview += "…"
	_fail("Código lido, mas não é de uma partida deste jogo: \"%s\"" % preview)


func _fail(message: String) -> void:
	failed.emit(message)


## A linha ao lado dos botões do código: diz o que a tela faz sozinha. Não há
## botão de entrar, então é aqui que o jogador descobre que a sexta letra entra —
## e, onde o aparelho tem NFC, que encostar os dois também serve.
func _set_hint() -> void:
	%Hint.text = "Entra sozinho na sexta letra."
	if Pairing.nfc.is_available():
		%Hint.text += " Ou encoste os aparelhos."
