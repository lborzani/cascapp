extends Node3D

## O vôlei de praia, 2 contra 2 (plano "Cascapp vôlei de praia arcade"): o jogador e
## um bot, à esquerda, contra dois bots.
##
## A cena só liga as peças: a conta (`VolleySim`, um passo por tick de física, com o
## saque, os pontos e o limite), quem decide (o controle na tela ou um `VolleyBot`),
## os avatares, a câmera, o placar e o cartão do fim. A câmera é parada, de lado e do
## alto: a rede fica no meio da tela e a quadra inteira aparece. Ela não segue nada, e
## a leitura da bola vem da sombra e do círculo que marca onde ela cai.
##
## Cada partida sorteia um cenário ([constant SCENES]), nunca o da anterior. Ele muda só
## o que se vê e o som da queda: a quadra e a conta são as mesmas.
##
## Em rede ([member link]) são quatro cadeiras, e as vazias são de bots. [member places] diz
## quem senta em cada lugar da quadra. Um aparelho é o juiz e os outros o seguem: ver
## [VolleyNet], que também roda a partida sozinha. A tela desenha sempre a `view` dela.
##
## O jogo começa quando todos carregaram a quadra. Quem cai vira bot na hora; se era o juiz,
## a próxima pessoa segue do último estado que recebeu. Quem volta diz que carregou, recebe
## de quem ficou qual é a partida e quem é o juiz ([method _send_go]) e entra como convidado,
## mesmo que antes fosse ele o juiz. O bot joga até a primeira entrada de quem voltou.

## Os cenários (`art/volley/build_volley.py`): o modelo, a luz ambiente e a do sol, a cor
## do que levanta do chão, a da sombra da bola e se o chão é duro.
const SCENES := [
	{"model": "beach", "ambient": Color("fff3dc"), "fill": 0.55, "sun": Color.WHITE, "power": 0.75, "dust": Color("cf9f55"), "shadow": Color(0.2, 0.12, 0.04, 0.55), "hard": false},
	{"model": "luau", "ambient": Color("cfd0ff"), "fill": 0.6, "sun": Color("dfe4ff"), "power": 0.6, "dust": Color("e0cfe6"), "shadow": Color(0.08, 0.05, 0.2, 0.6), "hard": false},
	{"model": "plaza", "ambient": Color("fff3dc"), "fill": 0.55, "sun": Color.WHITE, "power": 0.75, "dust": Color("f1e6cf"), "shadow": Color(0.05, 0.12, 0.14, 0.55), "hard": true},
	{"model": "snow", "ambient": Color("eaf3ff"), "fill": 0.55, "sun": Color("fff6e6"), "power": 0.7, "dust": Color("8fb4d4"), "shadow": Color(0.08, 0.16, 0.32, 0.5), "hard": false},
	{"model": "table", "ambient": Color("ffeed6"), "fill": 0.55, "sun": Color("fff1da"), "power": 0.75, "dust": Color("8fd0a4"), "shadow": Color(0.02, 0.12, 0.05, 0.6), "hard": true},
]
const SKY := Color("9fe0f2")

const CAMERA_AT := Vector3(0.0, 9.8, 15.0)
const CAMERA_LOOK := Vector3(0.0, 0.4, 0.0)
const FOV := 32.0
## A proporção em que o `FOV`, que é o da altura, mostra a quadra e quem saca. Numa
## tela mais quadrada a largura desta é que fica, e sobra em cima e embaixo.
const FULL_ASPECT := 16.0 / 9.0

## A cor de cada time.
const TEAM_COLORS := [Color("ff5c4a"), Color("3a7be8")]
## A distância do placar de cada time até o meio da tela.
const SCORE_X := 190.0
## Em rede: quanto se espera por quem ainda carrega a quadra (ms), de quantos em quantos
## ticks cada um diz que carregou, e quantos ticks sem o juiz até dizer que se espera.
const WAIT_LIMIT := 10000
const LOADED_EVERY := 30
const STALLED := 30
## O começo da partida enquanto se espera a sala. Não basta ser negativo: ver `kart_match.gd`.
const WAITING := -(1 << 40)
## O que se escreve no alto a cada jogada que vale a pena ver.
const KIND_TEXT := {VolleySim.Kind.SPIKE: "Cortada!", VolleySim.Kind.BLOCK: "Bloqueio!"}

## Para as provas, antes de entrar na árvore: se o jogador também é da máquina, o nível
## (-1 é o escolhido, `Game.bot_level`), o limite (0 é o escolhido), a semente da
## primeira partida (0 sorteia) e o cenário (-1 sorteia).
var autopilot := false
var level := -1
var points := 0
var match_seed := 0
var scenery := -1

## A sala, ou nulo fora de rede. A prova põe a de cada aparelho.
var link: Node = null
## A cadeira de cada lugar da quadra (0 e 1 à esquerda, 2 e 3 à direita), a deste aparelho
## e o lugar dela.
var places: Array = [0, 1, 2, 3]
var seat := 0
var mine := 0

## O cenário da última partida, que o sorteio pula. Vale entre uma entrada e outra na cena.
static var last_scenery := -1

var sim := VolleySim.new()
var me: VolleySim.Athlete = null
var players: Array[VolleyPlayer] = []
var pad: VolleyPad = null
var camera: Camera3D = null
var bots: Array[VolleyBot] = []

var _net: VolleyNet = null
## A cadeira do juiz.
var _judge := 0
## Os lugares em que um bot joga agora: os das cadeiras vazias, e o de quem voltou e ainda
## não mandou nada.
var _machine := [false, false, false, false]
## O número da partida nesta sala, e os ticks da cena, que partem do relógio do aparelho:
## quem fecha o app e volta não repete carimbo, que o canal joga fora.
var _number := 1
var _tick := 0
## Quando a cena abriu e quando a partida começou, no relógio do aparelho (ms).
var _opened := 0
var _start_at := WAITING
## Quem já carregou a quadra.
var _loaded := {}
## Este aparelho caiu, e ainda não sabe quem é o juiz agora.
var _resync := false
## A rede não volta mais: o resto da partida é só daqui.
var _alone := false
## O primeiro estado do juiz ainda não chegou.
var _fresh := false
## Há quantos ticks o juiz não dá notícia.
var _stalled := 0
## O visual que cada lugar veste, e a semente dos visuais dos bots, a mesma na sala inteira.
var _dressed := {}
var _look_seed := 0

## Onde estavam os jogadores e a bola no tick anterior, para desenhar entre os dois.
var _was: Array[Vector3] = []
var _diving := [false, false, false, false]
var _ball_was := Vector3.ZERO
var _ball: Node3D = null
var _spin := Basis.IDENTITY
var _shadows: Array[MeshInstance3D] = []
var _ball_shadow: MeshInstance3D = null
var _marker: MeshInstance3D = null
var _fx: VolleyFx = null
## O cenário da vez, a cor das malhas dele, e a luz, que muda com ele.
var _place: Node3D = null
var _paint: StandardMaterial3D = null
var _light: Environment = null
var _sun: DirectionalLight3D = null
var _hard_floor := false
## A espuma (só onde há mar), que vai e volta, e quem assiste, que pula no ponto.
var _foam: Node3D = null
var _crowd: Node3D = null
var _cheer := 0.0
var _time := 0.0
## O anel no pé de quem segura o aparelho.
var _foot: MeshInstance3D = null
var _scores: Array[Label] = []
var _word: Label = null
## O placar grande no meio, a cada ponto.
var _count: Label = null
var _count_pop: Tween = null
var _word_left := 0.0
var _leave: LeaveButton = null
var _result: Control = null
var _result_title: Label = null
var _result_header: ResultHeader = null
var _again_button: Button = null
var _banner: Banner = null


func _ready() -> void:
	if Game.mode == Game.Mode.ONLINE:
		_enter_room()
	Orientation.to_landscape(get_tree())
	get_viewport().msaa_3d = Viewport.MSAA_2X
	Game.begin_match()
	_build_world()
	_build_court()
	if match_seed == 0:
		match_seed = randi_range(1, 1 << 20)
	_look_seed = match_seed
	for i in 4:
		var athlete := sim.add(i / 2, Vector2.ZERO)
		var player := VolleyPlayer.new()
		add_child(player)
		players.append(player)
		_was.append(Vector3.ZERO)
		_shadows.append(_disc(0.42, Color(0.25, 0.16, 0.05, 0.35)))
	_foot = _ring(0.46, 0.54, AppTheme.ACCENT)
	_build_ui()
	start_match()


## A partida da sala: os pontos, o nível dos bots, os times e a semente vieram de quem a
## abriu.
func _enter_room() -> void:
	if link == null:
		link = Net
	seat = link.local_seat
	points = Game.volley_points_of(link.option)
	level = Game.volley_level_of(link.option)
	match_seed = Game.volley_seed_of(link.option)
	places = _seating()
	_opened = Time.get_ticks_msec()
	_tick = int(Time.get_unix_time_from_system()) * 60 & 0x7FFFFF
	link.live_received.connect(_on_live)
	link.link_lost.connect(_on_link_lost)
	link.link_restored.connect(_on_link_restored)
	link.opponent_left.connect(_on_link_over)
	link.seat_left.connect(func(who: int) -> void:
		_settle()
		_banner.show_message("%s saiu. Um bot joga até a volta." % _person(who), Banner.Kind.ALERT))
	link.seat_returned.connect(func(who: int) -> void:
		if who != seat:
			_banner.show_message("%s entrou no lugar do bot." % _person(who), Banner.Kind.INFO))
	# O nome e o visual de quem senta no meio chegam depois da cadeira.
	link.names_changed.connect(_dress.bind(false))
	link.open_live()


## Do zero a zero, com o time da esquerda sacando.
func start_match() -> void:
	_change_scenery()
	mine = places.find(seat)
	me = sim.athletes[mine]
	var chosen := level if level >= 0 else Game.bot_level
	bots.clear()
	for i in 4:
		# O parceiro de alguém nunca joga no Fácil: errar por você não é ajuda.
		var helps := not (_is_bot(places[i]) and _is_bot(places[i ^ 1]))
		bots.append(VolleyBot.new(maxi(chosen, 1) if helps else chosen, match_seed * 31 + i))
		_machine[i] = _is_bot(places[i]) or (link != null and i != mine and not _loaded.has(places[i]))
	sim.start_match(points if points > 0 else Game.volley_points, 0)
	_net = VolleyNet.new(sim, mine)
	_start_at = WAITING
	_judge = seat
	_resync = false
	_fresh = true
	_stalled = 0
	_dress(true)
	_keep()
	_show_score()
	_result.visible = false
	_moods(-1)


## Quem senta em cada lugar: as pessoas pela ordem das cadeiras, e os bots depois. Rivais, a
## segunda pessoa vai para o outro lado da rede.
func _seating() -> Array:
	var bot := func(who: int) -> bool: return link.bot_seats.has(who)
	var order := range(4).filter(func(who: int) -> bool: return not bot.call(who)) + range(4).filter(bot)
	return [order[0], order[2], order[1], order[3]] if Game.volley_rivals_of(link.option) else order


## Veste os quatro. Só `all` (a partida começa) troca o visual das cadeiras de bot: quem caiu
## continua com o dele.
func _dress(all: bool) -> void:
	for i in 4:
		var who: int = places[i]
		var look: Dictionary = {}
		if link == null:
			look = Game.seat_look(Game.local_seat) if i == mine else Cosmetics.random_look(_look_seed * 31 + i)
		elif not link.bot_seats.has(who):
			look = link.look_of(who)
		elif all:
			look = Cosmetics.random_look(_look_seed * 31 + who)
		else:
			continue
		if _dressed.get(i) != look:
			_dressed[i] = look
			players[i].dress(look, TEAM_COLORS[sim.athletes[i].team])


# --- a rede ---------------------------------------------------------------------

## A cadeira é de um bot agora. Fora de rede, todas menos a daqui.
func _is_bot(who: int) -> bool:
	return who != seat and (link == null or _alone or link.bot_seats.has(who))


func _judging() -> bool:
	return _judge == seat


## Quem se senta (ou se sentava) na cadeira `who`, mesmo que agora seja de um bot.
func _person(who: int) -> String:
	var known: String = link.name_of(who)
	return known if not known.is_empty() else "Jogador %d" % (who + 1)


## Antes do saque: cada um avisa que carregou, e o menor assento com gente começa quando
## todos avisaram ou a espera acabou.
func _wait_start() -> void:
	_say("Esperando…")
	if _tick % LOADED_EVERY == 1:
		_say_loaded()
	if _first_person() != seat:
		return
	if range(4).all(func(who: int) -> bool: return who == seat or _is_bot(who) or _loaded.has(who)) or Time.get_ticks_msec() - _opened > WAIT_LIMIT:
		start_match()
		_begin(0)
		_send_go()


func _say_loaded() -> void:
	link.send_live(VolleyNet.LOADED, _tick, PackedByteArray([int(_start_at == WAITING)]), true)


func _first_person(but := -1) -> int:
	for who in 4:
		if who != but and not _is_bot(who):
			return who
	return seat


## A partida já corre há `elapsed` ms. Cada uma da sala tem o seu prêmio; quem volta para a
## mesma não começa outra: o começo guardado no aparelho já é o dela.
func _begin(elapsed: int) -> void:
	_start_at = Time.get_ticks_msec() - elapsed
	if Game.match_started_at < int(Time.get_unix_time_from_system()) - elapsed / 1000 - 2:
		Game.restart_match()


## Conta qual é a partida: é o começo para quem espera por ele, e o que põe em dia quem
## voltou. O placar e a bola vêm no estado do juiz.
func _send_go() -> void:
	var go := [_number, match_seed, Time.get_ticks_msec() - _start_at, _judge] + places
	link.send_live(VolleyNet.GO, KartNet.stamp(_number, _tick), PackedInt32Array(go).to_byte_array(), true)


func _take_go(body: PackedByteArray) -> void:
	if body.size() != 32:
		return
	var go := Array(body.to_int32_array())
	var order := go.slice(4)
	var sorted := order.duplicate()
	sorted.sort()
	if sorted != [0, 1, 2, 3] or go[3] < 0 or go[3] > 3:
		return
	var waiting := _start_at == WAITING
	var same: bool = go[0] == _number and go[1] == match_seed
	# A partida que já corre aqui, ou uma anterior: resposta a outro aparelho.
	if not waiting and (go[0] < _number or (same and not _resync)):
		return
	var judged := _judging()
	if waiting or not same:
		_number = go[0]
		match_seed = go[1]
		places = order
		start_match()
		_begin(maxi(go[2], 0))
	_resync = false
	_judge = go[3]
	# O juiz que só perdeu a rede, sem ninguém notar, segue de onde parou. Os outros entram
	# de novo na partida, pelo próximo estado.
	if not (judged and _judging()):
		_net = VolleyNet.new(sim, mine)
		_fresh = true


## O juiz saiu (ou reabriu o app, e não sabe mais de nada): a próxima pessoa assume.
func _elect(but := -1) -> void:
	_judge = _first_person(but)
	if _judging():
		_net.take_over()


## Acerta quem joga em cada lugar e quem é o juiz pelas cadeiras de agora.
func _settle() -> void:
	if _start_at == WAITING:
		return
	if _resync and (_alone or (link.connected and range(4).all(func(who: int) -> bool: return who == seat or _is_bot(who)))):
		# Sem mais ninguém na sala, não há a quem perguntar.
		_resync = false
	if _is_bot(_judge) and not _resync:
		_elect()
	for i in 4:
		if _is_bot(places[i]) or (_judging() and i != mine and not _machine[i] and _net.gone(i)):
			if not _machine[i]:
				_machine[i] = true
				_net.forget(i)
		elif _machine[i] and _net.hears(i):
			_machine[i] = false


func _on_live(from: int, kind: int, stamp: int, body: PackedByteArray) -> void:
	var here := stamp >> KartNet.RACE_SHIFT == _number & 0xFF and _start_at != WAITING
	match kind:
		VolleyNet.LOADED:
			_loaded[from] = true
			if _start_at != WAITING:
				if from == _judge and body == PackedByteArray([1]):
					_elect(from)
				# Todos respondem, e não só o juiz: pode ser justo ele que voltou.
				_send_go()
		VolleyNet.GO:
			_take_go(body)
		VolleyNet.INPUT:
			if here and _judging() and not _is_bot(from):
				_net.take_input(places.find(from), stamp & 0xFFFFFF, body)
		VolleyNet.STATE:
			if here and from == _judge and not _judging():
				_net.take_state(stamp & 0xFFFFFF, body)
				if _fresh and _net.confirmed >= 0:
					_catch_up()


## O primeiro estado: o que já aconteceu não se anuncia, só se mostra.
func _catch_up() -> void:
	_fresh = false
	_show_score(_net.view.score)
	if _net.view.phase == VolleySim.Phase.OVER and not _result.visible:
		_show_result(int(_net.view.score[1] > _net.view.score[0]))


func _on_link_lost() -> void:
	_resync = true
	_banner.show_message("Sem conexão. Tentando voltar…", Banner.Kind.DANGER, true)


## Também chega a quem não caiu, quando é ele que recebe a volta de outro.
func _on_link_restored() -> void:
	if _resync:
		_banner.show_message("Conexão de volta.", Banner.Kind.INFO)


## O app foi para segundo plano e congela: o juiz passa a vez antes, ou a partida pararia
## para todos até o relay notar. Na volta ele pergunta como ela está e entra como convidado.
func _notification(what: int) -> void:
	if what != NOTIFICATION_APPLICATION_PAUSED or link == null or _start_at == WAITING:
		return
	if _judging() and not _resync and _first_person(seat) != seat:
		link.send_live(VolleyNet.LOADED, _tick, PackedByteArray([1]), true)
		_resync = true


func _on_link_over() -> void:
	_alone = true
	_settle()
	_banner.show_message("A conexão não voltou. Os bots terminam a partida com você.", Banner.Kind.DANGER)


func _exit_tree() -> void:
	get_viewport().msaa_3d = Viewport.MSAA_DISABLED
	Orientation.reset(get_tree())


func _physics_process(_delta: float) -> void:
	_tick += 1
	# Mesmo parado: senão o desenho fica indo e voltando entre os dois ticks.
	_keep()
	# Sempre lidos: um aperto que ninguém gastou não pode valer depois.
	var stick := pad.stick
	var hit := pad.take_hit()
	var jump := pad.take_jump()
	if link != null:
		_settle()
		if _start_at == WAITING:
			_wait_start()
			return
		if _resync and link.connected and _tick % LOADED_EVERY == 0:
			_say_loaded()
	if _leave.asking():
		# A pergunta de sair para a partida, menos em rede: lá só para quem perguntou.
		if link == null:
			return
		stick = Vector2.ZERO
		hit = false
		jump = false
	elif autopilot:
		bots[mine].think(_net.view, mine)
		var a := _net.view.athletes[mine]
		stick = a.stick
		hit = a.hit
		jump = a.jump
	elif hit and sim.live and sim.last == mine and sim.touches in [1, 2] and sim.since_touch >= VolleySim.RETOUCH and sim.reaches(me):
		# O segundo toque seguido não sai: diz por quê, em vez de parecer que falhou.
		_say("Agora é a dupla!")
	if _judging():
		# O juiz sem rede para: jogando sozinho, ele pontuaria contra quem não responde.
		if _resync:
			return
		_judge_step(stick, hit, jump)
	elif _net.guest_step(stick, hit, jump):
		_stalled = 0
		# Pelo tick da cena: o da partida para enquanto o relógio se acerta com o do juiz, e o
		# mesmo pacote iria a cada tick. O relay expulsa quem passa de 40 por segundo.
		if _tick % VolleyNet.EVERY == 0:
			link.send_live(VolleyNet.INPUT, KartNet.stamp(_number, _net.tick - 1), _net.input_body())
	else:
		_stalled += 1
		if _stalled > STALLED:
			_say("Esperando…")
	var view := _net.view
	for event in _net.take_events():
		match event["type"]:
			"hit":
				_show_hit(event)
				if event["dive"]:
					_say("Peixinho!")
				elif KIND_TEXT.has(event["kind"]):
					_say(KIND_TEXT[event["kind"]])
			"land":
				var hard := view.hard
				_fx.sand(Vector3(event["at"].x, 0.0, event["at"].y), 1.0 if hard else 0.4)
				_fx.squash(Vector3.UP, 1.0 if hard else 0.6)
				Sound.play(Sound.Cue.BUMP if _hard_floor else Sound.Cue.SAND)
			"point":
				_show_score()
				_show_point(event["team"])
				_say("Ponto!" if event["team"] == me.team else "Ponto deles")
			"over":
				_show_result(event["team"])
	_show_feet()
	if view.phase == VolleySim.Phase.SERVE:
		_moods(-1)
		if view.server == mine and not autopilot and _stalled == 0:
			_say("BATER para sacar")


## Um tick da partida neste aparelho: quem joga aqui, os bots, e as entradas dos outros.
func _judge_step(stick: Vector2, hit: bool, jump: bool) -> void:
	var remote := []
	for i in 4:
		if i == mine:
			continue
		if _machine[i]:
			bots[i].think(sim, i)
		else:
			remote.append(i)
	me.stick = stick
	me.hit = hit
	me.jump = jump
	if not autopilot:
		# Um bot pode ter jogado por este lugar, no passo dele.
		me.pace = 1.0
	_net.judge_step(remote)
	if link != null and _net.tick % VolleyNet.EVERY == 0:
		link.send_live(VolleyNet.STATE, KartNet.stamp(_number, _net.tick), _net.state_body())


func _keep() -> void:
	for i in 4:
		_was[i] = _net.view.athletes[i].pos
	_ball_was = _net.view.ball


func _process(delta: float) -> void:
	var view := _net.view
	var f := Engine.get_physics_interpolation_fraction()
	var ball := _ball_was.lerp(view.ball, f)
	for i in players.size():
		var at := _was[i].lerp(view.athletes[i].pos, f)
		players[i].follow(view, i, at, ball, delta)
		if link != null:
			players[i].tag.text = "" if i == mine or _is_bot(places[i]) else _person(places[i])
		_shadows[i].position = Vector3(at.x, 0.02, at.z)
		_shadows[i].scale = Vector3.ONE * (1.0 - 0.25 * clampf(at.y, 0.0, 1.5))
	if link != null and _result.visible:
		_refresh_again()
	_foot.position = Vector3(players[mine].position.x, 0.03, players[mine].position.z)
	var travel := ball - _ball.position
	_ball.position = ball
	_fx.follow(ball, view.ball_vel.length() if view.live else 0.0, delta)
	_time += delta
	if _foam != null:
		_foam.position.z = 0.22 * sin(_time * 0.9)
	_cheer = maxf(0.0, _cheer - delta)
	_crowd.position.y = 0.22 * absf(sin(_time * 9.0)) * minf(1.0, _cheer * 2.0)
	if travel.length() > 0.001 and travel.length() < 1.0:
		var axis := Vector3.UP.cross(travel)
		if axis.length() > 0.0001:
			_spin = (Basis(axis.normalized(), travel.length() * 1.6) * _spin).orthonormalized()
	_ball.basis = _fx.ball_shape() * _spin.scaled(Vector3.ONE * VolleySim.BALL_R)
	# A sombra encolhe com a altura; o círculo aperta quando a bola chega.
	_ball_shadow.position = Vector3(ball.x, 0.03, ball.z)
	_ball_shadow.scale = Vector3.ONE * (1.0 - 0.45 * clampf(ball.y / 5.0, 0.0, 1.0))
	_marker.visible = view.live
	if view.live:
		var spot := view.landing()
		_marker.position = Vector3(spot.x, 0.035, spot.y)
		_marker.scale = Vector3.ONE * lerpf(0.75, 1.7, clampf(view.time_to_land() / 1.2, 0.0, 1.0))
	if _word_left > 0.0:
		_word_left -= delta
		_word.modulate.a = clampf(_word_left / 0.25, 0.0, 1.0)


func _say(text: String) -> void:
	_word.text = text
	_word_left = 0.9


func _show_score(score: Array = sim.score) -> void:
	for team in 2:
		_scores[team].text = str(score[team])


## O golpe: o braço na bola, o som, e o estalo quando ele é forte.
func _show_hit(event: Dictionary) -> void:
	players[event["who"]].strike(event["kind"], _net.view.ball)
	_fx.squash(_net.view.ball_vel, _net.view.ball_vel.length() / 14.0)
	if event["kind"] in [VolleySim.Kind.SPIKE, VolleySim.Kind.BLOCK]:
		_fx.smash(_net.view.ball)
		Sound.play(Sound.Cue.SMASH)
	else:
		Sound.play(Sound.Cue.BUMP)


## O ponto: apito, o placar grande e cada time com a cara do que aconteceu.
func _show_point(team: int) -> void:
	Sound.play(Sound.Cue.WHISTLE)
	_moods(team)
	_cheer = 1.6
	_count.text = "%d x %d" % [sim.score[0], sim.score[1]]
	_count.add_theme_color_override("font_color", TEAM_COLORS[team].lightened(0.15))
	_count.pivot_offset = _count.size / 2.0
	_count.scale = Vector2.ONE * 0.3
	_count.modulate.a = 1.0
	if _count_pop != null:
		_count_pop.kill()
	_count_pop = create_tween()
	_count_pop.tween_property(_count, "scale", Vector2.ONE, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_count_pop.tween_interval(0.6)
	_count_pop.tween_property(_count, "modulate:a", 0.0, 0.2)


## Quem ganhou o ponto comemora e quem perdeu lamenta; -1 é ninguém. A reação sai do placar:
## é a mesma em todos os aparelhos, e os dois do time nunca repetem.
func _moods(winner: int) -> void:
	var turn: int = sim.score[0] * 5 + sim.score[1] * 7
	for i in players.size():
		var team := sim.athletes[i].team
		players[i].react(0 if winner < 0 else (1 if team == winner else -1), turn + sim._members(team).find(i))


## A areia do mergulho e de quem cai do pulo.
func _show_feet() -> void:
	for i in players.size():
		var a := _net.view.athletes[i]
		if a.dive > 0.0 and not _diving[i]:
			_fx.sand(a.pos, 0.6)
		elif _was[i].y > 0.05 and a.pos.y <= 0.0:
			_fx.sand(a.pos, 0.1)
		_diving[i] = a.dive > 0.0


# --- o mundo --------------------------------------------------------------------

func _build_world() -> void:
	camera = Camera3D.new()
	camera.fov = FOV
	add_child(camera)
	camera.look_at_from_position(CAMERA_AT, CAMERA_LOOK)
	get_viewport().size_changed.connect(_fit_camera)
	_fit_camera()
	_light = Environment.new()
	_light.background_mode = Environment.BG_COLOR
	_light.background_color = SKY
	_light.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	var world := WorldEnvironment.new()
	world.environment = _light
	add_child(world)
	_sun = DirectionalLight3D.new()
	_sun.rotation = Vector3(deg_to_rad(-50.0), deg_to_rad(-25.0), 0.0)
	add_child(_sun)


func _fit_camera() -> void:
	var view := get_viewport().get_visible_rect().size
	if view.x >= view.y * FULL_ASPECT:
		camera.keep_aspect = Camera3D.KEEP_HEIGHT
		camera.fov = FOV
	else:
		camera.keep_aspect = Camera3D.KEEP_WIDTH
		camera.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(FOV) * 0.5) * FULL_ASPECT))


## A bola e o que se desenha em volta dela. O cenário entra com a partida.
func _build_court() -> void:
	# A cor vem nos vértices, em sRGB: linear, o modo do celular a escurece.
	_paint = StandardMaterial3D.new()
	_paint.vertex_color_use_as_albedo = true
	_paint.vertex_color_is_srgb = true
	_paint.roughness = 0.95
	_paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ball = _model("ball")
	_ball.scale = Vector3.ONE * VolleySim.BALL_R
	_fx = VolleyFx.new()
	_fx.camera = camera
	add_child(_fx)
	_ball_shadow = _disc(0.26, Color(0.2, 0.12, 0.04, 0.55))
	_marker = _ring(0.3, 0.37, Color("ff3d2e"))
	_marker.visible = false


func _model(file: String) -> Node3D:
	var model: Node3D = (load("res://assets/volley/%s.glb" % file) as PackedScene).instantiate()
	add_child(model)
	for node: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		node.material_override = _paint
	return model


## Sorteia o cenário da partida, menos o da anterior, e troca o que está na tela.
func _change_scenery() -> void:
	var pick := scenery
	if pick < 0 and link != null:
		# O mesmo em todos os aparelhos. A revanche soma um à semente, e por isso muda.
		pick = match_seed % SCENES.size()
	elif pick < 0:
		pick = (last_scenery + randi_range(1, SCENES.size() - 1)) % SCENES.size() if last_scenery >= 0 else randi() % SCENES.size()
	last_scenery = pick
	var look: Dictionary = SCENES[pick]
	if _place != null and _place.scene_file_path.get_file() == look["model"] + ".glb":
		return
	if _place != null:
		_place.queue_free()
	_place = _model(look["model"])
	_foam = _place.get_node_or_null("foam")
	_crowd = _place.get_node("crowd")
	_light.ambient_light_color = look["ambient"]
	_light.ambient_light_energy = look["fill"]
	_sun.light_color = look["sun"]
	_sun.light_energy = look["power"]
	_hard_floor = look["hard"]
	_fx.dust(look["dust"])
	((_ball_shadow.mesh as CylinderMesh).material as StandardMaterial3D).albedo_color = look["shadow"]


## Um anel deitado na areia.
func _ring(inner: float, outer: float, color: Color) -> MeshInstance3D:
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner
	mesh.outer_radius = outer
	mesh.rings = 32
	mesh.ring_segments = 4
	mesh.material = _flat(color)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	add_child(node)
	return node


## Um disco deitado na areia (as sombras).
func _disc(radius: float, color: Color) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = 0.004
	mesh.radial_segments = 20
	mesh.rings = 0
	mesh.material = _flat(color)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	add_child(node)
	return node


static func _flat(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if color.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material


# --- a tela ---------------------------------------------------------------------

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = AppTheme.shared()
	layer.add_child(root)
	pad = VolleyPad.new()
	root.add_child(pad)
	_word = Label.new()
	_word.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_word.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_word.offset_top = 14.0
	_word.add_theme_font_override("font", AppTheme.display())
	_word.add_theme_font_size_override("font_size", 34)
	_word.add_theme_color_override("font_color", Color.WHITE)
	_word.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	_word.add_theme_constant_override("outline_size", 8)
	_word.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_word)
	_count = _word.duplicate()
	_count.set_anchors_preset(Control.PRESET_CENTER)
	_count.grow_vertical = Control.GROW_DIRECTION_BOTH
	_count.add_theme_font_size_override("font_size", 92)
	_count.add_theme_constant_override("outline_size", 20)
	_count.add_theme_color_override("font_outline_color", Color.WHITE)
	_count.modulate.a = 0.0
	root.add_child(_count)
	for team in 2:
		_scores.append(_score_badge(root, team))
	_leave = LeaveButton.new()
	_leave.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_leave.offset_left = -60.0
	_leave.offset_right = -16.0
	_leave.offset_top = 12.0
	_leave.offset_bottom = 56.0
	_leave.confirmed.connect(_quit)
	root.add_child(_leave)
	var report := ReportButton.new()
	report.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	report.offset_left = -112.0
	report.offset_right = -68.0
	report.offset_top = 12.0
	report.offset_bottom = 56.0
	root.add_child(report)
	_build_result(root)
	_banner = Banner.new()
	_banner.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_banner.offset_left = 130.0
	_banner.offset_right = -130.0
	_banner.offset_top = 64.0
	root.add_child(_banner)


## O placar de um time: o número na cor dele, do lado da tela em que ele joga.
func _score_badge(root: Control, team: int) -> Label:
	var badge := Label.new()
	badge.set_anchors_preset(Control.PRESET_CENTER_TOP)
	var middle := -SCORE_X if team == 0 else SCORE_X
	badge.offset_left = middle - 32.0
	badge.offset_right = middle + 32.0
	badge.offset_top = 10.0
	badge.offset_bottom = 58.0
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge.add_theme_font_override("font", AppTheme.display())
	badge.add_theme_font_size_override("font_size", 32)
	badge.add_theme_color_override("font_color", Color.WHITE)
	var box := StyleBoxFlat.new()
	box.bg_color = TEAM_COLORS[team].darkened(0.15)
	box.border_color = Color.WHITE
	box.set_border_width_all(3)
	box.set_corner_radius_all(14)
	badge.add_theme_stylebox_override("normal", box)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(badge)
	return badge


## O cartão do fim: quem venceu, o placar e os botões.
func _build_result(root: Control) -> void:
	_result = Control.new()
	_result.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result.visible = false
	root.add_child(_result)
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(AppTheme.BACKGROUND, 0.6)
	_result.add_child(dim)
	var panel := PaperCard.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_result.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", AppTheme.SPACE_S)
	column.custom_minimum_size.x = 280
	margin.add_child(column)
	_result_title = Label.new()
	_result_title.theme_type_variation = &"Display"
	_result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_result_title)
	_result_header = ResultHeader.attach(_result_title, _result_title, _result)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", AppTheme.SPACE_S)
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(buttons)
	var out := Button.new()
	out.text = "Sair"
	out.theme_type_variation = &"GhostButton"
	out.pressed.connect(_quit)
	buttons.add_child(out)
	_again_button = Button.new()
	_again_button.text = "Jogar de novo"
	_again_button.theme_type_variation = &"PrimaryButton"
	_again_button.pressed.connect(_again)
	GameLock.guard(_again_button, Game.VOLLEY)
	buttons.add_child(_again_button)
	if link != null:
		column.add_child(ShopPanel.offer(_again_button, root))


func _show_result(winner: int) -> void:
	var won := winner == me.team
	_result_title.text = "Vocês venceram!" if won else "Eles venceram"
	_result.visible = true
	if won:
		Sound.play(Sound.Cue.WIN)
	var mood := ResultHeader.Mood.WIN if won else ResultHeader.Mood.LOSS
	# O placar de quem segura o aparelho vem primeiro.
	var stats := [["%d x %d" % [sim.score[me.team], sim.score[1 - me.team]], "placar"]]
	_result_header.celebrate(mood, stats)
	Game.record_result(mood, stats)


func _again() -> void:
	match_seed += 1
	if link == null:
		Game.restart_match()
		start_match()
		return
	_number += 1
	places = _seating()
	start_match()
	_begin(0)
	_send_go()


## Em rede, a próxima partida é de quem abriu a sala; sem ele, da próxima pessoa. Quem a
## começa é o juiz dela.
func _refresh_again() -> void:
	_again_button.visible = not _alone
	var starter := _first_person()
	_again_button.disabled = starter != seat or _resync
	_again_button.text = "Jogar de novo" if starter == seat else "Esperando %s" % _person(starter)
	GameLock.apply(_again_button, Game.VOLLEY)


## O gesto de voltar pergunta, como o botão de sair. Com o resultado na tela, sai direto.
func go_back() -> void:
	if _result.visible:
		_quit()
		return
	_leave.ask()


func _quit() -> void:
	Game.reset_to_menu()
	get_tree().change_scene_to_file(Nav.GAME_SCENE)
