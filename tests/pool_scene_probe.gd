extends Node

## A cena da sinuca, com autoloads e nós de verdade.
##
##   godot --headless --path . res://tests/pool_scene_probe.tscn
##
## As regras e a física são cobertas por `pool_probe.gd`. O que se verifica aqui
## é a camada que o teste de regra não alcança, e que é onde uma partida trava
## sem nada falhar:
##
## - **a escolha da bola.** Sem tacadeira, com qual bola se taca é metade da
##   jogada, e quem a escolhe é o dedo. Se o toque pegar a bola errada — ou a do
##   adversário — o lance sai inteiro e a regra não tem como saber que não era
##   aquele que o jogador queria;
## - **o gesto vira lance.** A tela converte o dedo em direção e força; se a
##   conversão estiver invertida, a bola vai para o lado contrário e nenhum teste
##   de regra percebe;
## - **a força é do dedo, não do aparelho:** o mesmo empurrão dá a mesma força em
##   60 e em 120 Hz;
## - **o ponto de contato**, que é a conta de que a mira inteira depende;
## - **a tela só aceita toque quando é a vez**, e nunca enquanto a mesa anda;
## - **a branca na mão recusa lugar ocupado** — a única validação de posição do
##   jogo, e só na Bola 8;
## - **a 8 pede a caçapa cantada**: tocar numa caçapa canta, e a tacada sem
##   canto não vira lance;
## - **os avatares** reagem ao que a tacada causou, e parados quase não gastam
##   quadro;
## - **a volta da rede** devolve as bolas caídas para a faixa certa;
## - **o som** de cada batida sai no quadro em que ela aparece, e calado fica calado;
## - **a tacada do outro**: a máquina e o outro aparelho apontam, puxam e empurram
##   antes de as bolas andarem, e a mesa termina igual nos dois lados.

const MATCH_SCENE := preload("res://scenes/pool_match.tscn")

## Teto de tempo da suíte inteira.
##
## Não é paciência, é **modo de falhar**. Uma sonda de cena que espera animação
## pendura o processo quando alguma coisa não acontece — e um processo pendurado
## não é um teste que falhou, é um teste que ninguém sabe que existe: sai sem
## mensagem, sem código de erro, e morre no tempo limite da esteira meia hora
## depois. Com o relógio, a mesma situação vira uma linha dizendo onde parou.
const DEADLINE := 90.0

var _failures := 0
var _done := false


func _ready() -> void:
	_watchdog()
	Game.start_hotseat(Game.POOL)

	_probe_stroke()
	await _probe_opening()
	await _probe_layout()
	await _probe_pick()
	await _probe_shot()
	await _probe_aim()
	await _probe_touch()
	await _probe_fine_aim()
	await _probe_spin()
	await _probe_hand()
	await _probe_drag_hand()
	await _probe_cue_skin()
	await _probe_call()
	await _probe_moods()
	await _probe_sync()
	await _probe_sound()
	await _probe_strike()
	await _probe_online()
	await _probe_whole_game()

	_done = true
	if _failures == 0:
		print("OK — cena da sinuca consistente.")
	else:
		printerr("%d teste(s) falharam." % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _watchdog() -> void:
	await get_tree().create_timer(DEADLINE, true, false, true).timeout
	if _done or not is_inside_tree():
		return
	printerr("A sonda passou de %.0fs sem terminar." % DEADLINE)
	get_tree().quit(1)


## O gesto do taco, sem tela: puxa `pull`, espera e empurra a `speed`, com o dedo
## lido `hz` vezes por segundo a partir de `phase` ms. Medidas do [CueStroke].
static func _push(hz: float, pull: float, speed: float, phase := 0.0, push := true) -> float:
	var stroke := CueStroke.new(400.0, 1000.0)
	var down := pull / 600.0 * 1000.0
	var hold := 120.0
	var ends := down + hold + (pull / speed * 1000.0 + 40.0 if push else 0.0)
	var ms := phase
	while ms < ends:
		var y := 400.0 + pull * minf(1.0, ms / down)
		if ms >= down + hold:
			y = 400.0 + pull - speed * (ms - down - hold) / 1000.0
		var power := stroke.move(y, 1000.0 + ms)
		if power != CueStroke.WAITING:
			return power
		ms += 1000.0 / hz
	return stroke.lift()


func _probe_stroke() -> void:
	print("o gesto do taco")
	var last := 0.0
	for speed: float in [500.0, 900.0, 1500.0, 2400.0, 3300.0]:
		var low := 1.0
		var high := 0.0
		for hz: float in [60.0, 90.0, 120.0, 240.0]:
			for phase: float in [0.0, 3.0, 7.0, 11.0]:
				var power := _push(hz, 180.0, speed, phase)
				low = minf(low, power)
				high = maxf(high, power)
		_check(high - low < 0.05, "%d por segundo: a mesma força de 60 a 240 Hz (%.3f a %.3f)" % [speed, low, high])
		_check(low > last, "e mais velocidade é mais força")
		last = high
	_equals(_push(120.0, 180.0, 1500.0, 0.0, false), CueStroke.GAVE_UP, "puxar e soltar sem empurrar desiste")
	_equals(_push(120.0, 180.0, 150.0), CueStroke.GAVE_UP, "voltar devagar também")
	_equals(_push(120.0, CueStroke.ARM * 0.8, 1500.0), CueStroke.GAVE_UP, "e um puxão pequeno demais não arma o taco")
	_check(_push(120.0, 60.0, 3300.0) < 0.5, "puxada curta limita a força (%.2f)" % _push(120.0, 60.0, 3300.0))
	_check(_push(120.0, 210.0, 4000.0) > 0.97, "puxada inteira e empurrão rápido é força cheia")


func _probe_opening() -> void:
	print("abertura")
	var scene := await _open(PoolRules.Format.KNOCKOUT)
	_check(scene._state != null, "a partida nasce montada")
	_equals(
		PoolRules.ball_count(scene._state), PoolRules.KNOCKOUT_PER_GROUP * 2,
		"cinco contra cinco, e sem branca"
	)
	_check(scene._view.enabled, "e a mesa aceita mira")
	_equals(scene._rules.trace_every, PoolRules.TRACE_EVERY, "com a fita da tacada ligada")
	scene.free()


## A mesa no tamanho aprovado, nada por cima de nada, e a conta da tela igual à da
## câmera: se as duas divergirem, a mira aponta para o lado da bola desenhada.
func _probe_layout() -> void:
	print("a tela")
	var scene := await _open(PoolRules.Format.EIGHT_BALL)
	var view: PoolView = scene._view
	for shape: Vector2 in [Vector2(936, 432), Vector2(768, 432), Vector2(870, 432), Vector2(1000, 432)]:
		scene._view.get_parent().get_parent().set_anchors_preset(Control.PRESET_TOP_LEFT)
		scene._view.get_parent().get_parent().size = shape
		await get_tree().process_frame
		await get_tree().process_frame
		_equals(view.size, shape, "a vista ocupa a tela")
		# Em pixels de um celular de 720 de altura.
		var ball := PoolRules.BALL_RADIUS * 2.0 * view._scale * 720.0 / shape.y
		_check(ball > (32.0 if shape.x > 900.0 else 26.0), "bola de %.0f px" % ball)
		var frame := PoolView.FRAME * view._scale
		var table := Rect2(view._origin, Vector2(2.0, 1.0) * view._scale).grow(frame)
		_check(Rect2(Vector2.ZERO, shape).encloses(table), "a mesa cabe inteira")
		# Fora destas duas distâncias, a câmera corta o taco e o pano perde a sombra.
		var high: float = view._camera.position.y
		_check(view._camera.near < high - 0.2, "a câmera não corta o taco nem a madeira")
		_check(view._lamp.directional_shadow_max_distance > high + 0.05, "e a sombra chega ao pano")
		var parts: Array[Rect2] = [table.grow(-1.0), view._wheel, view._strip]
		parts.append(Rect2(view._spin_center, Vector2.ZERO).grow(view._spin_radius))
		for node: Control in scene._seats + scene._corners:
			parts.append(Rect2(node.position, node.size))
		var clash := ""
		for a in parts.size():
			if not Rect2(Vector2(-0.5, -0.5), shape + Vector2.ONE).encloses(parts[a]):
				clash += " %d sai da tela" % a
			for b in a:
				if parts[a].grow(-0.5).intersects(parts[b]):
					clash += " %d sobre %d" % [a, b]
		_check(clash.is_empty(), "%s: nada se cobre%s" % [shape, clash])
		# A janela sem tela é minúscula, e o arredondamento dela entortaria a conta.
		view._viewport.size = Vector2i(shape)
		for spot: Vector2 in [Vector2.ZERO, Vector2(2.0, 1.0), Vector2(0.4, 0.8)]:
			var seen := view._camera.unproject_position(Vector3(spot.x, PoolRules.BALL_RADIUS, spot.y))
			if seen.distance_to(view._to_screen(spot)) > 0.75:
				_check(false, "a câmera põe %s em %s, e a conta em %s" % [spot, seen, view._to_screen(spot)])
	scene.free()


## O dedo escolhe com qual bola se taca, e só entre as próprias.
##
## É o que o mata-mata trouxe de novo. Um toque que pegasse a bola do adversário
## montaria um lance que a regra recusa — e o jogador veria a tela não responder
## sem saber por quê.
func _probe_pick() -> void:
	print("escolha da bola")
	var scene := await _open(PoolRules.Format.KNOCKOUT)
	var view: PoolView = scene._view

	var mine := PoolRules.shootable(scene._state)
	_equals(mine.size(), PoolRules.KNOCKOUT_PER_GROUP, "há cinco bolas para escolher")
	_check(view._shooter_ball() in mine, "e a tela começa com uma delas")

	# Tocar numa bola própria troca a escolha.
	var wanted: int = mine[3]
	_tap(view, view._to_screen(PoolRules.position_of(scene._state, wanted)))
	_equals(view._shooter_ball(), wanted, "tocar numa bola minha passa a tacada para ela")
	_check(view._fingers.is_empty(), "e não começa a mirar no mesmo toque")
	_check(view._cue.visible, "e o taco já está atrás dela")

	# Tocar numa do adversário não escolhe nada: ela não é tacável.
	var theirs := PoolRules.KNOCKOUT_PER_GROUP
	_tap(view, view._to_screen(PoolRules.position_of(scene._state, theirs)))
	_equals(view._shooter_ball(), wanted, "tocar numa do adversário não troca a escolha")

	# A escolhida que cai deixa de valer: a tela não pode apontar o taco para um
	# buraco na vez seguinte.
	var live := PackedByteArray(scene._state.meta[PoolRules.LIVE])
	live[wanted] = 0
	scene._state.meta[PoolRules.LIVE] = live
	_check(view._shooter_ball() != wanted, "a bola que caiu deixa de ser a escolhida")
	_check(view._shooter_ball() in mine, "e a tela cai numa que ainda está na mesa")
	scene.free()


## O dedo mira e o empurrão taca, na direção em que o taco apontava.
func _probe_shot() -> void:
	print("o empurrão vira tacada")
	var scene := await _open(PoolRules.Format.KNOCKOUT)
	var view: PoolView = scene._view
	var sent := []
	view.shot_aimed.connect(func(ball: int, direction: Vector2, power: float, spin: Vector2, _pocket: int, _spot: Vector2) -> void:
		sent.append([ball, direction, power, spin])
	)

	# Lido **antes** do arrasto: `_play` aplica o lance no mesmo quadro em que o
	# gesto termina, e só depois começa a esperar a animação. Ler a posição entre
	# as duas coisas é ler a mesa já resolvida e concluir que nada se mexeu.
	var shooter := view._shooter_ball()
	var before := PoolRules.position_of(scene._state, shooter)

	var cue := view._cue_screen()
	_check(view._cue.visible, "na vez, o taco aparece sem ninguém tocar")
	# Um toque à direita da bola aponta o taco para lá, e não taca.
	_tap(view, cue + Vector2(120.0, 0.0))
	_equals(sent.size(), 0, "mirar sozinho não taca")
	_check(view._aim.x > 0.999, "e o taco aponta para o dedo")
	# Arrastar gira pelo ângulo que o dedo andou em volta da bola, de onde ele estiver.
	view._press(0, cue + Vector2(200.0, 0.0), 0.0)
	view._drag(0, cue + Vector2(200.0, 0.0).rotated(0.2), 20.0)
	view._release(0, cue + Vector2(200.0, 0.0).rotated(0.2))
	_check(absf(view._aim.angle() - 0.2) < 0.001, "o arrasto gira a mira o mesmo ângulo do dedo")
	_tap(view, cue + Vector2(120.0, 0.0))
	# Puxar e soltar desiste, e o taco volta para trás da bola.
	var rest := view._cue.position.x
	view._press(1, view._strip.get_center(), 0.0)
	view._drag(1, view._strip.get_center() + Vector2(0.0, 130.0 * view._k), 200.0)
	_check(view._cue.position.x < rest - 0.1, "puxar recua o taco da mesa")
	view._drag(1, view._strip.get_center() + Vector2(0.0, 130.0 * view._k), 400.0)
	view._release(1, view._strip.get_center() + Vector2(0.0, 130.0 * view._k))
	_equals(sent.size(), 0, "soltar sem empurrar desiste")
	_near(view._cue.position.x, rest, "e o taco volta")
	view._press(1, view._strip.get_center(), 0.0)
	_shove(view, 1)
	_equals(sent.size(), 1, "empurrar pede uma tacada")
	if sent.is_empty():
		scene.free()
		return
	_equals(sent[0][0], shooter, "e ela diz com qual bola")
	var direction: Vector2 = sent[0][1]
	_check(direction.x > 0.9, "na direção que o taco apontava (%s)" % direction)
	_check(float(sent[0][2]) > 0.95, "com a força do empurrão (%.2f)" % sent[0][2])
	_check(
		PoolRules.position_of(scene._state, shooter) != before,
		"e a bola escolhida sai do lugar"
	)
	_equals(scene._state.ply, 1, "com a tacada virando um lance no histórico")

	_check(not view.enabled, "com a mesa andando, a mira fecha")
	_check(not scene._rules.trace_spots.is_empty(), "e a fita da tacada tem quadros")
	# Segunda tacada no meio da primeira: recusada, e é o que impede uma mesa que
	# ainda anda de receber outro lance por cima.
	scene._on_shot_aimed(shooter, Vector2.RIGHT, 1.0)
	_equals(scene._state.ply, 1, "e uma segunda tacada no meio da primeira é recusada")

	await get_tree().create_timer(view.remaining_animation() + 0.6).timeout
	_check(view.remaining_animation() == 0.0, "a mesa para sozinha")

	# A mesa 3D termina onde a regra terminou: cada bola na posição do estado, e
	# as que caíram fora da mesa. É a fita que move as bolas, e uma fita mal
	# reproduzida deixaria o desenho num lugar e a partida noutro.
	var apart := ""
	for ball in PoolRules.ball_count(scene._state):
		var node: MeshInstance3D = view._balls[ball]
		var spot := PoolRules.position_of(scene._state, ball)
		if node.visible != PoolRules.is_live(scene._state, ball):
			apart = "bola %d visível=%s" % [ball, node.visible]
		elif node.visible and node.position.distance_to(Vector3(spot.x, PoolRules.BALL_RADIUS, spot.y)) > 0.0001:
			apart = "bola %d em %s" % [ball, node.position]
	_check(apart.is_empty(), "a mesa 3D termina na mesa da regra (%s)" % [
		"ok" if apart.is_empty() else apart
	])
	scene.free()


## O ponto de contato, que é a conta de que a mira inteira depende.
##
## A bola que taca **não** para a dois raios medidos ao longo da mira: ela para
## quando os dois centros ficam a duas bolas de distância, e no triângulo formado
## pela linha de mira, pela perpendicular e pela linha dos centros isso é
## Pitágoras. Na batida frontal os dois números coincidem — é de raspão que eles
## se separam, e é de raspão que a seta da bola atingida muda de lado.
func _probe_aim() -> void:
	print("ponto de contato")
	var scene := await _open(PoolRules.Format.KNOCKOUT)
	var view: PoolView = scene._view
	var radius := PoolRules.BALL_RADIUS
	var touch := radius * 2.0

	# Frontal: a do adversário um pouco à direita da nossa, na mesma altura.
	_place(scene, Vector2(0.4, 0.5), Vector2(1.0, 0.5))
	var head := view._impact(Vector2.RIGHT)
	_equals(head["ball"], 1, "a bola em frente é a atingida")
	_near(head["stop"], 0.6 - touch, "e na batida frontal ela para a duas bolas")

	# De raspão: a bola deslocada de um raio para o lado. O cateto que falta é
	# sqrt((2r)² - r²) = r·sqrt(3), e não 2r — a diferença é de meio raio.
	_place(scene, Vector2(0.4, 0.5), Vector2(1.0, 0.5 + radius))
	var clip := view._impact(Vector2.RIGHT)
	_equals(clip["ball"], 1, "de raspão ela continua sendo a atingida")
	_near(clip["stop"], 0.6 - radius * sqrt(3.0), "e a tacadeira para mais tarde que a dois raios")
	_check(float(clip["stop"]) > 0.6 - touch, "que é depois de onde a conta ingênua a punha")

	# Fora do corredor: passa raspando por fora e não conta como batida.
	_place(scene, Vector2(0.4, 0.5), Vector2(1.0, 0.5 + touch * 1.05))
	_equals(view._impact(Vector2.RIGHT)["ball"], -1, "e o que passa por fora não é batida")

	scene.free()


## Os dedos pelo caminho do sistema (a janela, e não `_press`), com o relógio de
## verdade: um dedo mira enquanto o outro taca, e uma gaveta aberta segura os dois.
func _probe_touch() -> void:
	print("toque de verdade")
	var scene := await _open(PoolRules.Format.KNOCKOUT)
	scene.set_anchors_preset(Control.PRESET_TOP_LEFT)
	scene.size = Vector2(936.0, 432.0)
	await get_tree().process_frame
	await get_tree().process_frame
	var view: PoolView = scene._view
	var sent := []
	view.shot_aimed.connect(func(_ball: int, direction: Vector2, power: float, _spin: Vector2, _pocket: int, _spot: Vector2) -> void:
		sent.append([direction, power])
	)
	var send := func(finger: int, at: Vector2, down: Variant) -> void:
		# A vista enche a cena, que começa em (0, 0).
		var event: InputEvent
		if down == null:
			event = InputEventScreenDrag.new()
		else:
			event = InputEventScreenTouch.new()
			event.pressed = down
		event.index = finger
		event.position = at
		get_viewport().push_input(event, true)

	var strip := view._strip.get_center()
	var cue := view._to_screen(view._ball_spot(view._shooter_ball()))
	send.call(1, strip, true)
	send.call(0, cue + Vector2(100.0, 0.0), true)
	send.call(0, cue + Vector2(100.0, 0.0).rotated(0.3), null)
	send.call(0, cue + Vector2(100.0, 0.0).rotated(0.3), false)
	var aimed := view._aim
	_equals(view._fingers.size(), 1, "o dedo da mira saiu e o do taco ficou")
	for step in 5:
		send.call(1, strip + Vector2(0.0, 25.0 * (step + 1) * view._k), null)
		OS.delay_msec(8)
	OS.delay_msec(90)
	for step in 12:
		send.call(1, strip + Vector2(0.0, (125.0 - 14.0 * step) * view._k), null)
		OS.delay_msec(8)
	send.call(1, strip, false)
	_equals(sent.size(), 1, "o empurrão do dedo taca uma vez só")
	if not sent.is_empty():
		_check((sent[0][0] as Vector2).is_equal_approx(aimed), "na mira do outro dedo")
		_check(sent[0][1] > 0.2 and sent[0][1] < 0.75, "com força média (%.2f)" % sent[0][1])
	scene.free()

	scene = await _open(PoolRules.Format.KNOCKOUT)
	scene.set_anchors_preset(Control.PRESET_TOP_LEFT)
	scene.size = Vector2(936.0, 432.0)
	await get_tree().process_frame
	await get_tree().process_frame
	view = scene._view
	send.call(0, view.size * 0.5, true)
	_equals(view._fingers.size(), 1, "a mesa livre aceita o dedo")
	send.call(0, view.size * 0.5, false)
	var drawer := MatchBar.rules_of(view)
	await get_tree().process_frame
	await get_tree().process_frame
	send.call(0, view.size * 0.5, true)
	_check(view._fingers.is_empty(), "com as regras abertas, o dedo não mexe na mesa")
	send.call(0, view.size * 0.5, false)
	if is_instance_valid(drawer):
		drawer.free()
	scene.free()


## A roda gira a mira devagar, dois dedos valem ao mesmo tempo, e a tacada sai na
## mira ajustada.
func _probe_fine_aim() -> void:
	print("mira fina")
	var scene := await _open(PoolRules.Format.KNOCKOUT)
	var view: PoolView = scene._view
	var sent := []
	view.shot_aimed.connect(func(_ball: int, direction: Vector2, _power: float, _spin: Vector2, _pocket: int, _spot: Vector2) -> void:
		sent.append(direction)
	)
	var before := view._aim
	var at := view._wheel.get_center()
	view._press(1, view._strip.get_center(), 0.0)
	view._press(0, at, 0.0)
	view._drag(0, at + Vector2(0.0, 50.0 * view._k), 20.0)
	view._release(0, at + Vector2(0.0, 50.0 * view._k))
	_near(before.angle_to(view._aim), 50.0 * PoolView.FINE_RATE, "a roda gira a mira devagar, com o outro dedo no taco")
	var aimed := view._aim
	_shove(view, 1)
	_check(not sent.is_empty() and (sent[0] as Vector2).is_equal_approx(aimed), "a tacada sai na mira ajustada")
	scene.free()


## O efeito: arrastar o ponto na bola branca da faixa, e ele viaja no lance.
func _probe_spin() -> void:
	print("efeito")
	var scene := await _open(PoolRules.Format.KNOCKOUT)
	var view: PoolView = scene._view
	var sent := []
	view.shot_aimed.connect(func(_ball: int, _direction: Vector2, _power: float, spin: Vector2, _pocket: int, _spot: Vector2) -> void:
		sent.append(spin)
	)
	# O ponto anda em 0,8 do raio desenhado. Embaixo do centro é puxada: negativa.
	var reach := view._spin_radius * 0.8
	_tap(view, view._spin_center + Vector2(0.0, reach * 0.8))
	_check(view._spin.distance_to(Vector2(0.0, -0.8)) < 0.01, "tocar embaixo do centro é puxada (%s)" % view._spin)
	_tap(view, view._spin_center + Vector2(reach * 0.05, 0.0))
	_equals(view._spin, Vector2.ZERO, "perto do centro é sem efeito")
	view._press(0, view._spin_center, 0.0)
	view._drag(0, view._spin_center + Vector2(reach * 3.0, 0.0), 20.0)
	view._release(0, view._spin_center + Vector2(reach * 3.0, 0.0))
	_check(absf(view._spin.x - PoolView.SPIN_EDGE) < 0.001, "arrastar para fora deixa o ponto na borda, à direita")

	view._press(1, view._strip.get_center(), 0.0)
	_shove(view, 1)
	_equals(sent.size(), 1, "o empurrão taca")
	_check(not sent.is_empty() and (sent[0] as Vector2).x > 0.94, "com o efeito escolhido")
	var path := PackedInt32Array(scene._state.history[-1].get("p", []))
	_check(path.size() == PoolRules.PATH_SIZE and path[PoolRules.SIDE_AT] > 940, "e o lance leva o efeito (%s)" % path)
	_equals(view._spin, Vector2.ZERO, "e o efeito volta a zero para a próxima tacada")
	scene.free()


## A branca na mão recusa lugar ocupado. É a única validação de posição do jogo, e
## sem ela dá para largar a branca dentro de outra bola — as duas explodem no
## primeiro passo da simulação.
##
## Só na Bola 8: sem tacadeira não há o que pôr de volta. Na quebra, só atrás da
## linha de cabeceira.
func _probe_hand() -> void:
	print("branca na mão")
	var knockout := await _open(PoolRules.Format.KNOCKOUT)
	knockout._state.meta[PoolRules.HAND] = 1
	_check(
		not PoolRules.ball_in_hand(knockout._state),
		"no mata-mata não existe branca na mão, nem marcada à força"
	)
	knockout.free()

	var scene := await _open(PoolRules.Format.EIGHT_BALL)
	_check(PoolRules.ball_in_hand(scene._state), "a Bola 8 abre com a branca na mão")
	var beyond := Vector2(PoolRules.HEAD_STRING + 0.2, PoolRules.TABLE_HEIGHT * 0.3)
	_check(
		scene._rules.validate(scene._state, PoolRules.placement(beyond).path) == null,
		"na quebra, além da linha não"
	)
	scene._state.meta[PoolRules.HAND] = PoolRules.HAND_ANYWHERE
	scene._refresh()

	var occupied := PoolRules.position_of(scene._state, 1)
	_check(
		scene._rules.validate(scene._state, PoolRules.placement(occupied).path) == null,
		"em cima de outra bola, não"
	)
	var free_spot := Vector2(PoolRules.TABLE_WIDTH * 0.2, PoolRules.TABLE_HEIGHT * 0.5)
	_check(
		scene._rules.validate(scene._state, PoolRules.placement(free_spot).path) != null,
		"no pano vazio, sim"
	)
	# E tacar enquanto a branca está na mão não é lance: a ordem é pôr e depois
	# tacar, e a tela que oferecesse as duas deixaria a bola em dois lugares.
	_check(
		scene._rules.validate(scene._state, PoolRules.shot(0, Vector2.RIGHT, 1.0).path) == null,
		"e tacar antes de pôr, não"
	)
	scene.free()


## A quebra pelo dedo: arrasta-se a branca, ela não passa da linha nem entra noutra
## bola, e a tacada manda os dois lances, pôr e tacar.
func _probe_drag_hand() -> void:
	print("arrastar a branca")
	var scene := await _open(PoolRules.Format.EIGHT_BALL)
	var view: PoolView = scene._view
	_check(view._cue.visible, "com a branca na mão o taco já aparece")
	var grab := func(view: PoolView, to: Vector2) -> void:
		view._press(0, view._to_screen(view._hand_spot), 0.0)
		view._drag(0, view._to_screen(to), 20.0)
		view._release(0, view._to_screen(to))
	var aim := view._aim
	grab.call(view, Vector2(0.3, 0.3))
	_check(view._hand_spot.distance_to(Vector2(0.3, 0.3)) < 0.002, "a branca vai com o dedo")
	_check(view._aim.is_equal_approx(aim), "sem mexer na mira")
	grab.call(view, Vector2(1.2, 0.4))
	_check(view._hand_spot.x <= PoolRules.HEAD_STRING, "e não passa da linha na quebra")
	_equals(scene._state.ply, 0, "nada disso é lance ainda")
	var spot := view._hand_spot
	view._press(1, view._strip.get_center(), 0.0)
	_shove(view, 1)
	_equals(scene._state.ply, 2, "a tacada manda os dois: pôr e tacar")
	_check(
		PoolRules.spot_of(scene._rules.validate(
			scene._rules.initial_state(), PackedInt32Array(scene._state.history[0].get("p", []))
		)).distance_to(spot) < 0.0001,
		"com a branca onde ela foi solta"
	)
	scene.free()

	scene = await _open(PoolRules.Format.EIGHT_BALL)
	view = scene._view
	scene._state.meta[PoolRules.HAND] = PoolRules.HAND_ANYWHERE
	scene._refresh()
	var eight := PoolRules.position_of(scene._state, 8)
	grab.call(view, eight)
	_check(view._hand_spot.distance_to(eight) >= PoolRules.BALL_RADIUS * 2.0, "e ela não entra em outra bola")
	scene.free()


## Na 8, a tacada só sai com a caçapa cantada: tocar numa caçapa canta, e o canto
## viaja no lance.
func _probe_call() -> void:
	print("cantar a caçapa da 8")
	var scene := await _open(PoolRules.Format.EIGHT_BALL)
	var view: PoolView = scene._view
	var state: MatchState = scene._state
	# A branca embaixo da 8, que está embaixo da caçapa do meio de cima; as lisas
	# do assento 0 já acabaram, sobra uma listrada do outro.
	state.meta[PoolRules.POS] = PackedFloat64Array([1.0, 0.45, 1.0, 0.25, 0.3, 0.8])
	state.meta[PoolRules.LIVE] = PackedByteArray([1, 1, 1])
	state.meta[PoolRules.KIND] = PackedInt32Array([0, 8, 10])
	state.meta[PoolRules.HAND] = 0
	state.meta[PoolRules.BREAK] = 0
	state.meta[PoolRules.GROUPS] = PackedInt32Array([PoolRules.SOLIDS, PoolRules.STRIPES])
	scene._refresh()
	_check(PoolRules.needs_call(state), "com o grupo limpo, a tacada é da 8")

	var sent := []
	view.shot_aimed.connect(func(_ball: int, _direction: Vector2, _power: float, _spin: Vector2, pocket: int, _spot: Vector2) -> void:
		sent.append(pocket)
	)
	var pull := func() -> void:
		view._press(1, view._strip.get_center(), 0.0)
		_shove(view, 1)

	pull.call()
	_equals(sent, [-1], "sem cantar, a tela pede a tacada sem caçapa")
	_equals(state.ply, 0, "e a cena não a aceita")

	var hole := view._hole_of(PoolRules.POCKETS[1])
	var at := view._to_screen(Vector2(hole.x, hole.z))
	_tap(view, at)
	_equals(view._called, 1, "tocar na caçapa do meio de cima a canta")
	_check(view._aim != Vector2.ZERO, "e não mexe na mira")
	pull.call()
	_equals(sent.back(), 1, "a tacada leva a caçapa cantada")
	_equals(state.ply, 1, "e vira lance")
	scene.free()


## Quem vibra e quem lamenta, por acontecimento.
func _probe_moods() -> void:
	print("os avatares reagem")
	const WAIT := PoolAvatar.Mood.WAIT
	const STUDY := PoolAvatar.Mood.STUDY
	const CHEER := PoolAvatar.Mood.CHEER
	const LAMENT := PoolAvatar.Mood.LAMENT
	var scene := await _open(PoolRules.Format.KNOCKOUT)
	var both := func() -> Array:
		return [scene._seats[0].avatar.mood(), scene._seats[1].avatar.mood()]
	_equals(both.call(), [STUDY, WAIT], "quem tem a vez estuda a mesa, e o outro espera")
	_check(scene._seats[0].avatar.look == Account.look, "o do dono veste o visual dele")

	scene._react(0, [0, 0])
	_equals(both.call(), [STUDY, WAIT], "errar sem falta não muda ninguém")
	_sink_one(scene, 1)
	scene._react(0, [0, 0])
	_equals(both.call(), [CHEER, WAIT], "tirou uma do adversário: vibra")
	var avatar: PoolAvatar = scene._seats[0].avatar
	avatar._process(PoolAvatar.REACTION + 0.1)
	_equals(avatar.mood(), STUDY, "e a reação passa")
	_sink_one(scene, 0)
	scene._react(0, [1, 0])
	_equals(both.call(), [LAMENT, CHEER], "derrubou a própria: lamenta, e o outro vibra")
	scene._finish(1)
	scene._seats[0].avatar._process(60.0)
	_equals(both.call(), [LAMENT, CHEER], "no fim, quem ganhou vibra e quem perdeu lamenta, sem prazo")
	scene._restart()
	_equals(both.call(), [STUDY, WAIT], "e a revanche começa do zero")

	# Quanto do tempo os dois gastam: respirando, poucas poses por segundo; e a mesa
	# parada não é redesenhada.
	avatar = scene._seats[0].avatar
	_equals(_steps_in_a_second(avatar) <= 16, true, "respirando, até 16 poses por segundo")
	avatar.react(CHEER)
	_check(_steps_in_a_second(avatar) >= 59, "vibrando, uma por quadro")
	_check(
		scene._view._viewport.render_target_update_mode != SubViewport.UPDATE_ALWAYS,
		"e a mesa parada não é redesenhada a cada quadro"
	)
	scene.free()

	scene = await _open(PoolRules.Format.EIGHT_BALL)
	scene._state.meta[PoolRules.HAND] = PoolRules.HAND_ANYWHERE
	scene._react(1, [0, 0])
	_equals(scene._seats[1].avatar.mood(), LAMENT, "na Bola 8, quem faz falta lamenta")
	scene.free()


## Tira da mesa a primeira bola viva do grupo.
static func _sink_one(scene: Node, group: int) -> void:
	for ball in PoolRules.ball_count(scene._state):
		if PoolRules.group_of_ball(scene._state, ball) == group and PoolRules.is_live(scene._state, ball):
			scene._state.meta[PoolRules.LIVE][ball] = 0
			return


static func _steps_in_a_second(avatar: PoolAvatar) -> int:
	var steps := 0
	for frame in 60:
		var before := avatar._time
		avatar._process(1.0 / 60.0)
		steps += int(avatar._time != before)
	return steps


## Quem volta de uma queda refaz a mesa pelo histórico: as bolas que já caíram
## aparecem na faixa de quem as tirou.
func _probe_sync() -> void:
	print("a volta da rede")
	var scene := await _open(PoolRules.Format.KNOCKOUT)
	var rules := PoolRules.new()
	rules.format = PoolRules.Format.KNOCKOUT
	var far := rules.initial_state()
	var history: Array = []
	while history.size() < 12 and PoolRules.trophies(far, 0).size() + PoolRules.trophies(far, 1).size() < 2:
		var move := PoolBot.choose(far, 2)
		history.append(move.to_dict())
		rules.apply_move(far, move)
	scene._seats[0].avatar.react(PoolAvatar.Mood.CHEER, INF)
	# A máquina pensava na mesa velha, e na nova a vez é do outro.
	var machine := 1 - PoolRules.turn_of(far)
	scene._bot_seats = PackedInt32Array([machine])
	scene._state.meta[PoolRules.TURN] = machine
	scene._refresh()
	_check(scene._bot_pending, "a máquina pensa quando a rede volta")
	scene._apply_sync(history, [])
	_check(not scene._bot.thinking() and not scene._bot_pending, "e larga a mesa velha")
	_equals(scene._state.ply, history.size(), "o histórico refez a partida (%d tacadas)" % history.size())
	var total := 0
	for seat in 2:
		var expected := PoolRules.trophies(far, seat).size()
		total += expected
		_equals(scene._seats[seat].taken.size(), expected, "assento %d: %d na canaleta" % [seat, expected])
	_check(total >= 2, "com bolas de verdade para conferir (%d)" % total)
	_check(scene._seats[0].avatar.mood() != PoolAvatar.Mood.CHEER, "e a reação da mesa velha não fica")
	scene.free()


## O som na hora da batida: o taco, a bola que cai na caçapa do meio, e a que tacou
## indo de raspão até a tabela.
func _probe_sound() -> void:
	print("o som da mesa")
	const NEEDED := [Sound.Cue.STROKE, Sound.Cue.CLACK, Sound.Cue.POCKET, Sound.Cue.RAIL]
	var was := Prefs.sound_on()
	for on: bool in [true, false]:
		Prefs.set_sound(on)
		Sound.refresh()
		var scene := await _open(PoolRules.Format.KNOCKOUT)
		var view: PoolView = scene._view
		var from := Vector2(1.4, 0.8)
		var target := Vector2(1.0, 0.25)
		_place(scene, from, target)
		Sound._played.clear()
		scene._on_shot_aimed(0, (target + Vector2(0.0, PoolRules.BALL_RADIUS * 2.0) - from).normalized(), 0.5)
		var events: PackedFloat64Array = scene._rules.trace_events
		var due := {}
		for at in range(0, events.size(), PoolRules.EVENT_SIZE):
			var cue: int = PoolView.EVENT_CUES[int(events[at + 1])]
			if not due.has(cue) and events[at + 3] > PoolView.HUSH:
				due[cue] = int(events[at])
		var heard := {}
		var late := ""
		var shown := 0
		while view._playing:
			for cue: int in NEEDED:
				if not heard.has(cue) and Sound._played.has(cue):
					heard[cue] = true
					# A batida cabe entre o retrato do quadro anterior e o deste.
					var step := int(view._frame) * PoolRules.TRACE_EVERY
					if due.has(cue) and (due[cue] >= step or due[cue] < shown):
						late += " %d no passo %d, tela em %d" % [cue, due[cue], step]
			shown = int(view._frame) * PoolRules.TRACE_EVERY
			await get_tree().process_frame
		if on:
			_equals(due.size(), 3, "a tacada tem bola, tabela e caçapa")
			_equals(heard.size(), NEEDED.size(), "e as quatro batidas soam")
			_check(late.is_empty(), "cada uma no quadro em que aparece%s" % late)
		else:
			_check(Sound._played.is_empty(), "com o som desligado, nada toca")
		scene.free()
	Prefs.set_sound(true)
	var volumes := []
	for strength: float in [0.2, 1.0]:
		await get_tree().process_frame
		Sound.play(Sound.Cue.CLACK, strength)
		var loud := -INF
		for voice in Sound._voices:
			if voice.stream == Sound._streams[Sound.Cue.CLACK] and voice.playing:
				loud = maxf(loud, voice.volume_db)
		volumes.append(loud)
	_check(volumes[1] - volumes[0] > 10.0, "batida forte soa mais alto que a fraca (%s dB)" % [volumes])
	Prefs.set_sound(was)
	Sound.refresh()


## A máquina taca à vista: o taco aponta, recua e empurra com a mesa de antes, e só
## então as bolas andam.
func _probe_strike() -> void:
	print("a tacada da máquina")
	var scene := await _open(PoolRules.Format.KNOCKOUT)
	var view: PoolView = scene._view
	scene._bot_seats = PackedInt32Array([1])
	scene._state.meta[PoolRules.TURN] = 1
	scene._refresh()
	_check(view.watching and not view.enabled and view._cue.visible, "na vez dela o taco está na mesa, e o dedo não manda")
	view._press(0, view._to_screen(Vector2(1.0, 0.5)), 0.0)
	_check(view._fingers.is_empty(), "nem mira nem taca")
	var alive := 0
	while scene._bot.thinking():
		alive += 1
		await get_tree().process_frame
	_check(alive > 3 and scene._state.ply == 0, "e a tela anda enquanto ela pensa (%d quadros)" % alive)
	while scene._state.ply == 0:
		await get_tree().process_frame
	var move: Move = scene._rules.validate(
		_knockout_opening(1), PackedInt32Array(scene._state.history[0].get("p", []))
	)
	var opening := _knockout_opening(1)
	var ball := PoolRules.ball_of(move)
	var deepest := 0.0
	var last_aim := Vector2.ZERO
	var still := true
	var frames := 0
	while not view._playing and frames < 600:
		deepest = maxf(deepest, view._pulled())
		last_aim = view._aim
		still = still and view._ball_spot(ball).is_equal_approx(PoolRules.position_of(opening, ball))
		# Um aviso no meio (alguém trocou de nome) não estraga a cena.
		scene._refresh()
		frames += 1
		await get_tree().process_frame
	_check(view._playing, "a tacada sai")
	_check(deepest > 0.25, "depois de o taco recuar (%.2f)" % deepest)
	_check(last_aim.distance_to(PoolRules.velocity_of(move).normalized()) < 0.01, "apontado para onde a bola vai")
	_check(still, "com as bolas paradas até o contato")
	_check(not view.watching and not view._cue.visible, "e o taco sai da frente")

	# A partida trocada no meio da batida não herda o taco da outra.
	scene._restart()
	scene._state.meta[PoolRules.TURN] = 1
	scene._refresh()
	while scene._state.ply == 0:
		await get_tree().process_frame
	_check(view._strike != null, "outra batida em curso")
	scene._bot_seats = PackedInt32Array()
	scene._restart()
	var aim := view._aim
	await get_tree().create_timer(0.5).timeout
	_check(view._strike == null and view.enabled and view._aim == aim, "a revanche no meio dela começa limpa")
	_check(not scene._busy and scene._state.ply == 0, "e sem a tacada velha")

	# O mesmo com ela ainda pensando, e a tela fechada no meio da conta.
	scene._bot_seats = PackedInt32Array([1])
	scene._state.meta[PoolRules.TURN] = 1
	scene._refresh()
	await get_tree().process_frame
	_check(scene._bot.thinking(), "ela pensa de novo")
	scene._restart()
	_check(not scene._bot.thinking() and not scene._bot_pending, "a revanche larga a conta velha")
	await get_tree().create_timer(1.0).timeout
	_check(scene._state.ply == 0 and view.enabled, "e a vez é de quem abre")
	scene._state.meta[PoolRules.TURN] = 1
	scene._refresh()
	await get_tree().process_frame
	_check(scene._bot.thinking(), "e a tela fecha com ela pensando")
	scene.free()


## A mesa de abertura do mata-mata, com a vez de `seat`.
static func _knockout_opening(seat: int) -> MatchState:
	var rules := PoolRules.new()
	rules.format = PoolRules.Format.KNOCKOUT
	var opening := rules.initial_state()
	opening.meta[PoolRules.TURN] = seat
	return opening


## Dois aparelhos: a Ana mira e taca no dela, e aqui (a Bia) se vê a mira andar e a
## mesma mesa no fim.
func _probe_online() -> void:
	print("em rede")
	var far := await _open(PoolRules.Format.EIGHT_BALL)
	Game.mode = Game.Mode.ONLINE
	Net.connected = true
	Net.local_seat = 1
	Net.seats = 2
	Net.bot_seats = PackedInt32Array()
	Net.player_names = {0: "Ana", 1: "Bia"}
	var option := Net.option
	Net.option = PoolRules.Format.EIGHT_BALL
	var scene := await _open(PoolRules.Format.EIGHT_BALL)
	var view: PoolView = scene._view
	var ana: PoolView = far._view
	_check(view.watching and view._cue.visible and not view.enabled, "na vez da Ana, o taco dela está na mesa")
	_check(view._aim.is_equal_approx(ana._aim), "na mesma mira de partida dos dois lados")
	var send := func(seat: int, tick: int, aim: PackedFloat32Array) -> void:
		Net.live_received.emit(seat, Net.AIM_KIND, tick, aim.to_byte_array())
	send.call(1, 4, ana.aim_state())
	_equals(view._remote, null, "mira de quem não tem a vez é ignorada")
	var broken := ana.aim_state()
	broken[2] = NAN
	send.call(0, 4, broken)
	_equals(view._remote, null, "e mira que não é número também")

	# A Ana põe a branca noutro lugar, gira, escolhe efeito e puxa.
	for tick in range(1, 13):
		var t := tick / 12.0
		ana._hand_spot = Vector2(0.45, 0.5 - 0.2 * t)
		ana._aim = Vector2.RIGHT.rotated(0.3 * t)
		ana._spin = Vector2(0.4 * t, -0.3 * t)
		ana._guest_pull = maxf(0.0, t * 2.0 - 1.0)
		send.call(0, tick * 4, ana.aim_state())
		await get_tree().create_timer(4.0 / 60.0).timeout
	await get_tree().create_timer(0.5).timeout
	_check(view._aim.is_equal_approx(ana._aim), "a mira anda com a dela")
	_check(view._hand_spot.distance_to(ana._hand_spot) < 0.001, "a branca na mão também")
	_near(view._pulled(), 1.0, "e o taco recua junto")
	_check(not view.is_processing(), "com a mira parada, a mesa para de ser redesenhada")

	var place := PoolRules.placement(ana._hand_spot)
	var shot := PoolRules.shot(0, ana._aim, 0.8, ana._spin)
	for move: Move in [place, shot]:
		var checked: Move = far._rules.validate(far._state, move.path)
		far._rules.apply_move(far._state, checked)
		Net.move_received.emit({"p": checked.path, "n": far._state.ply - 1, "seat": 0})
	while scene._state.ply < 2:
		await get_tree().process_frame
	# Nada de `print` até a bola andar: ele trava o quadro, e o empurrão é curto.
	var pulled := view._pulled()
	var since := Time.get_ticks_msec()
	while not view._playing and Time.get_ticks_msec() - since < 3000:
		await get_tree().process_frame
	var took := Time.get_ticks_msec() - since
	_check(pulled > 0.5, "a batida parte do taco já puxado, sem puxar de novo")
	_check(took > 40 and took < 350, "e o empurrão se vê, sem demora (%d ms)" % took)
	while scene._busy:
		await get_tree().process_frame
	_equals(scene._state.meta[PoolRules.POS], far._state.meta[PoolRules.POS], "a mesa termina igual nos dois lados")

	# Na vez daqui, a mira sai enquanto muda, e parada não vai nada.
	scene._state.meta[PoolRules.TURN] = 1
	scene._refresh()
	_check(view.enabled and not view.watching, "na vez da Bia, a mesa aceita o dedo")
	await get_tree().create_timer(0.3).timeout
	var copies: int = Net.live_stats["copies"]
	view._aim = view._aim.rotated(0.1)
	await get_tree().create_timer(0.3).timeout
	_equals(Net.live_stats["copies"], copies + 1, "a mira que mudou sai daqui")
	await get_tree().create_timer(0.3).timeout
	_equals(Net.live_stats["copies"], copies + 1, "e parada não sai")

	Net.link_lost.emit()
	_check(not view.enabled and not view.watching, "sem rede, a mesa espera")
	Net.link_restored.emit()
	_check(view.enabled, "e volta com ela")
	Net.opponent_left.emit()
	_check(not view.enabled and not view.watching, "o outro saiu: a partida para")
	Net.connected = false
	Net.local_seat = 0
	Net.player_names = {}
	Net.option = option
	Game.start_hotseat(Game.POOL)
	scene.free()
	far.free()


## Uma partida inteira de cada formato, pela cena, com as máquinas nos dois
## lugares e o relógio acelerado: a vez que não passa é uma partida travada, e
## nenhum teste de lance avulso a pega.
func _probe_whole_game() -> void:
	print("partida inteira")
	for format: int in [PoolRules.Format.KNOCKOUT, PoolRules.Format.EIGHT_BALL]:
		var scene := await _open(format)
		scene._bot_seats = PackedInt32Array([0, 1])
		Engine.time_scale = 40.0
		scene._refresh()
		var since := Time.get_ticks_msec()
		while not scene._overlay.visible and Time.get_ticks_msec() - since < 30000:
			await get_tree().process_frame
		Engine.time_scale = 1.0
		_check(scene._overlay.visible, "formato %d: a partida chega ao fim (%d lances em %.1f s)" % [
			format, scene._state.ply, (Time.get_ticks_msec() - since) / 1000.0
		])
		_equals(scene._view.hint, "", "e a placa se cala")
		scene.free()


# --- utilidades ---------------------------------------------------------------


## O taco da loja: o de quem tem a vez, pelo visual dele; o assento 0 do aparelho
## é o dono, e o segundo jogador fica com o de sempre.
func _probe_cue_skin() -> void:
	print("taco da loja")
	Account.look = {"cue": "cue_gold"}
	var scene := await _open(PoolRules.Format.KNOCKOUT)
	var view: PoolView = scene._view
	var gold: Texture2D = Cosmetics.cue_skin(Account.look)["art"]
	_equals(view.cue_look, {"cue": "cue_gold"}, "na vez do dono, o taco é o dele")
	var dressed := _cue_surfaces(view)
	_equals(dressed.size(), 4, "haste, junta, antebraço e cabo vestidos")
	_check(dressed.all(func(m: Material) -> bool: return m is ShaderMaterial and m.get_shader_parameter("skin") == gold), "com a textura do ouro")
	scene._state.meta[PoolRules.TURN] = 1
	scene._refresh()
	_equals(view.cue_look, {}, "na vez do segundo jogador, o de sempre")
	_equals(_cue_surfaces(view).size(), 0, "e os materiais do modelo voltam")
	Account.look = {}
	scene.free()


## Os materiais que o taco da loja pôs por cima do modelo.
static func _cue_surfaces(view: PoolView) -> Array:
	var found := []
	for mesh_instance: MeshInstance3D in view._cue.find_children("*", "MeshInstance3D", true, false):
		for i in mesh_instance.mesh.get_surface_count():
			var material := mesh_instance.get_surface_override_material(i)
			if material != null:
				found.append(material)
	return found


## Um toque com o primeiro dedo.
static func _tap(view: PoolView, at: Vector2) -> void:
	view._press(0, at, 0.0)
	view._release(0, at)


## O dedo que já está na faixa puxa até o fim e empurra a força cheia.
static func _shove(view: PoolView, finger: int) -> void:
	var at := view._strip.get_center()
	var pull := CueStroke.REACH * view._k
	view._drag(finger, at + Vector2(0.0, pull), 300.0)
	for step in 12:
		view._drag(finger, at + Vector2(0.0, pull * (1.0 - (step + 1) / 6.0)), 400.0 + step * 8.0)


func _open(wanted: int) -> Node:
	Game.pool_format = wanted
	var scene := MATCH_SCENE.instantiate()
	add_child(scene)
	await get_tree().process_frame
	# Um quadro não basta: a mesa é desenhada depois do primeiro `_layout`, e o
	# gesto depende da escala que ele calcula.
	await get_tree().process_frame
	return scene


## Uma mesa de duas bolas, posta à mão: a primeira é nossa e a segunda do
## adversário. As sondas de mira não querem o arranjo inicial — elas querem uma
## geometria que dê para conferir com uma conta de papel.
func _place(scene: Node, mine: Vector2, theirs: Vector2) -> void:
	scene._state.meta[PoolRules.POS] = PackedFloat64Array([
		mine.x, mine.y, theirs.x, theirs.y
	])
	scene._state.meta[PoolRules.LIVE] = PackedByteArray([1, 1])
	scene._state.meta[PoolRules.KIND] = PackedInt32Array([0, 1])
	scene._view._shooter = 0
	scene._view.state = scene._state


func _near(actual: float, expected: float, label: String) -> void:
	_check(
		absf(actual - expected) < 0.0005,
		"%s (esperado %.4f, obtido %.4f)" % [label, expected, actual]
	)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   %s" % label)
	else:
		_failures += 1
		printerr("  FAIL %s" % label)


func _equals(actual: Variant, expected: Variant, label: String) -> void:
	_check(actual == expected, "%s (esperado %s, obtido %s)" % [label, expected, actual])
