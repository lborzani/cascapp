extends Node3D

## A corrida de kart: o jogador e 5 bots, nas voltas que a pista pede (planos "Cascapp
## kart com os avatares" e "Cascapp kart campeonato, peças e itens").
##
## A cena só liga as peças: a conta da corrida (`KartRace`: voltas, checkpoints,
## posições, ajuda a quem está atrás), quem dirige cada kart (o controle na tela
## ou um `KartBot`), a câmera atrás do jogador, o `KartHud` e o cartão do fim.
## A largada é uma grade de 3 filas de 2 atrás da linha, com o jogador em último.
##
## Em rede ([member link]) são sempre seis: a cadeira `i` da sala é o kart `i`, e a vazia é
## de um bot. Cada aparelho calcula o próprio kart, e o menor assento humano
## (`Net.bot_driver`) também os dos bots; os outros chegam prontos por [KartNet]. O tempo
## de chegada é o de quem calcula o kart. A contagem começa quando todos carregaram a
## pista, e a pergunta de sair não para ninguém.
##
## Quem cai vira bot de onde estava: o kart passa a quem dirige os bots, que segue da
## última pose. Quem volta (ou senta na cadeira de um bot) diz que carregou, recebe a
## corrida inteira de quem ficou ([method _send_go]) e só então pega o kart de volta; até a
## primeira pose dele chegar, quem o dirigia continua. Ver [member _holders].
##
## Os itens ([KartItems]) são de quem abre a corrida ligar ou não, na página do jogo. Aqui a
## cena leva a eles o lugar de cada kart e mostra o que aconteceu ([method _tell]). Em rede
## viajam o lançamento e o golpe ([method _send_news]); quem calcula o kart decide se ele foi
## atingido, e o caminho do que foi lançado cada aparelho calcula.
##
## No campeonato ([member cup]) são quatro corridas nesta cena, cada uma na sua pista
## ([method _open_track]), com os mesmos bots. Cada chegada vai para o disco, e a corrida
## interrompida recomeça do início.
##
## A pista vem do Blender (`art/kart/build_tracks.py`): o `.glb` com o asfalto, a
## mureta e o cenário, e o `.json` com a linha central, a largura, as voltas e as cores
## do céu.

const TRACK_PATH := "res://assets/kart/tracks/%s"
## O tamanho aproximado de cada trecho da volta (m), que decide quantos checkpoints ela tem.
const SECTION := 60.0
## A esta distância da câmera (m, até o meio do bloco) os prédios trocam para a
## versão simples, com um terço dos triângulos.
const SIMPLE_FROM := 65.0

## A câmera: atrás e acima do kart, e o ponto para onde ela olha, à frente dele.
const CAMERA_BACK := 3.8
const CAMERA_UP := 1.9
const CAMERA_LOOK_AHEAD := 3.0
const CAMERA_LOOK_UP := 0.7
const FOV := 68.0
const FOV_BOOST := 80.0

## Quantos correm. O jogador é o último: larga em último, na fila de trás.
const RACERS := 6
## A cor de cada kart (e da roupa do piloto); a do jogador é a última.
const COLORS := [Color("3a7be8"), Color("f2c230"), Color("3cb371"), Color("9b59d0"), Color("f08a24"), Color("e8443a")]
## A contagem da largada (s) e quanto tempo o "Vai!" fica na tela.
const COUNTDOWN := 3.0
## Quanto a tela entre duas corridas do campeonato fica, antes da contagem (s).
const INTRO := 4.0
const GO_SHOWN := 0.8
## Em rede: quanto se espera por quem ainda carrega a pista (ms), de quantos em quantos
## ticks cada um diz que carregou, e quanto o resultado espera pela chegada de quem cruzou
## a linha quase junto (s).
const WAIT_LIMIT := 10000
const LOADED_EVERY := 30
## Sem uma pose de alguém por isto (ticks), os karts dele passam adiante até ele voltar: o
## relay leva até 50 s para notar um app em segundo plano.
const GONE := 60
const RESULT_WAIT := 0.7
## A largada enquanto se espera a sala. Não basta ser negativa: o relógio conta desde que o
## app abriu, e quem o reabre no meio da corrida entra numa que largou antes disso.
const WAITING := -(1 << 40)
## A próxima corrida espera todas as pessoas chegarem, mas não mais que isto depois de
## quem a começa (s).
const AGAIN_WAIT := 30.0

## Para as provas, antes de entrar na árvore: quantos correm, se o kart do
## jogador também é da máquina, o nível (-1 é o escolhido, `Game.bot_level`) e
## a semente da primeira corrida (0 sorteia).
var racers := RACERS
var autopilot := false
var level := -1
var race_seed := 0
## A pista (`track` de `Game.KART_TRACKS`); vazia é a escolhida na página do jogo.
var track := ""
## O campeonato, ou nulo na corrida avulsa. Fora das provas, o escolhido na página.
var cup: KartCup = null

## A corrida tem itens. Em rede, quem abriu a sala decide.
var with_items := Prefs.kart_items()

## A sala, ou nulo fora de rede. A prova põe a de cada aparelho.
var link: Node = null

var curve := Curve3D.new()
## A largura do asfalto (m) e as voltas, da pista escolhida.
var road_width := 10.0
var laps := 3
var karts: Array[Kart] = []
var bots: Array[KartBot] = []
var race: KartRace = null
## Os itens da corrida, ou nulo sem eles.
var items: KartItems = null
## O kart do jogador (o último de `karts`).
var kart: Kart = null
var player := 0
var pad: KartPad = null
var hud: KartHud = null
var map: KartMap = null
var camera: Camera3D = null
## O que muda com a pista: o céu, o sol, o modelo e a colisão.
var _stage: Node3D = null
var _items_view: KartItemView = null
## As rampas e os obstáculos da pista, ou nulo nas que não têm.
var hazards: KartHazards = null
var _balls: Array[MeshInstance3D] = []
## O tick da última notícia dos itens que saiu daqui.
var _news_at := 0
## A tinta das pistas e a das luzes acesas. São da cena, e não da pista: soltas na troca,
## o shader era compilado de novo, e a tela parava mais de um segundo na largada.
var _paint: StandardMaterial3D = null
var _glow: StandardMaterial3D = null
var _camera_yaw := 0.0
## A contagem que falta (s), e o tempo que o "Vai!" ainda fica na tela.
var _count := 0.0
var _go := 0.0
## A contagem inteira desta corrida, com a tela de entre corridas. Em rede é a mesma em
## todos: sai das corridas que já acabaram.
var _lead := COUNTDOWN
var _intro: ColorRect = null
var _intro_face: TextureRect = null
var _intro_round: Label = null
var _intro_name: Label = null
var _intro_rows: GridContainer = null
var _result: Control = null
var _result_title: Label = null
var _result_header: ResultHeader = null
var _held := false
var _result_rows: GridContainer = null
var _podium: HBoxContainer = null
var _bonus: Label = null
var _leave: LeaveButton = null
var _net: KartNet = null
## O número da corrida nesta sala, e os ticks da cena. Em rede eles partem do relógio do
## aparelho: quem fecha o app e volta não repete carimbo, que o canal joga fora.
var _number := 1
var _tick := 0
## Quando a cena abriu e quando a corrida larga, no relógio do aparelho (ms).
var _opened := 0
var _start_at := WAITING
## Quem já carregou a pista.
var _loaded := {}
## O tick da última pose de cada cadeira.
var _heard: Array[int] = []
## Quem calcula cada kart agora. Em geral é [method _rightful]; na volta de alguém, quem o
## dirigia fica até a primeira pose de quem voltou.
var _holders: Array = []
## Este aparelho caiu, e ainda não sabe como a corrida ficou sem ele.
var _resync := false
## O app está em segundo plano. O Android ainda dá uns quadros antes de o congelar, e
## neles este aparelho não pode retomar os karts.
var _paused := false
## A rede não volta mais: o resto da corrida é só daqui.
var _alone := false
## O visual que cada kart veste.
var _dressed := {}
## Quantos já tinham chegado quando a tabela do fim foi escrita.
var _ranked := 0
## A classificação desta corrida já entrou no campeonato. Em rede, quem a fecha é o
## aparelho que dirige os bots: a dos que ainda correm é estimada, e cada um estima a sua.
var _closed := false
var _again_button: Button = null
var _banner: Banner = null


func _ready() -> void:
	if Game.mode == Game.Mode.ONLINE:
		_enter_room()
	elif cup == null:
		cup = Game.kart_cup
	if cup != null:
		_take_cup()
	Orientation.to_landscape(get_tree())
	# Só aqui a tela principal desenha 3D; ao sair, volta como estava.
	get_viewport().msaa_3d = Viewport.MSAA_2X
	Game.begin_match()
	if race_seed == 0:
		race_seed = randi_range(1, 1 << 20)
	if track.is_empty():
		track = Game.KART_TRACKS[Game.kart_track]["track"]
	_open_track()
	for i in racers:
		var each := Kart.new()
		add_child(each)
		karts.append(each)
	player = racers - 1 if link == null else link.local_seat
	kart = karts[player]
	camera = Camera3D.new()
	camera.fov = FOV
	camera.far = 700.0
	# O padrão, 5 cm, gasta a profundidade do celular de perto, e o fundo da pista pisca.
	camera.near = 0.3
	add_child(camera)
	_build_ui()
	start_race()


func _exit_tree() -> void:
	get_viewport().msaa_3d = Viewport.MSAA_DISABLED
	Orientation.reset(get_tree())


## A corrida da sala: a pista, o nível dos bots e a semente vieram de quem a abriu.
func _enter_room() -> void:
	if link == null:
		link = Net
	racers = RACERS
	cup = Game.kart_cup_of(link.option)
	track = Game.KART_TRACKS[Game.kart_track_of(link.option)]["track"]
	level = Game.kart_level_of(link.option)
	race_seed = Game.kart_seed_of(link.option)
	with_items = Game.kart_items_of(link.option)
	_opened = Time.get_ticks_msec()
	_tick = int(Time.get_unix_time_from_system()) * 60 & 0x7FFFFF
	link.live_received.connect(_on_live)
	link.link_lost.connect(_on_link_lost)
	link.link_restored.connect(_on_link_restored)
	link.opponent_left.connect(_on_link_over)
	link.seat_left.connect(func(seat: int) -> void:
		_banner.show_message("%s saiu. Um bot dirige até a volta." % _person(seat), Banner.Kind.ALERT))
	link.seat_returned.connect(func(seat: int) -> void:
		if seat != player:
			_banner.show_message("%s assumiu o kart do bot." % _person(seat), Banner.Kind.INFO))
	# O nome e o visual de quem senta no meio chegam depois da cadeira.
	link.names_changed.connect(_dress_people)
	link.open_live()


## A corrida de agora do campeonato.
func _take_cup() -> void:
	level = cup.level
	race_seed = cup.race_seed()
	track = Game.KART_TRACKS[cup.track()]["track"]


## Troca a pista pela da corrida de agora do campeonato.
func _change_track() -> void:
	_take_cup()
	_open_track()
	map.trace(curve)


## Monta a pista [member track] no lugar da que estiver aberta.
func _open_track() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(TRACK_PATH % track + ".json"))
	road_width = data["width"]
	laps = int(data["laps"])
	if _stage != null:
		_stage.free()
	_stage = Node3D.new()
	add_child(_stage)
	curve = Curve3D.new()
	_build_world(data)
	_build_track(data)
	hazards = null
	_balls.clear()
	if data.has("pieces"):
		hazards = KartHazards.new(data, curve, racers)
		_build_balls()


## Põe todos na grade e começa a contagem. Cada corrida sorteia outras faixas para os
## bots e, fora do campeonato, outros visuais.
func start_race() -> void:
	var chosen := level if level >= 0 else Game.bot_level
	var length := curve.get_baked_length()
	race = KartRace.new(length, racers, maxi(12, roundi(length / SECTION)), laps)
	bots.clear()
	_net = KartNet.new(racers)
	_ranked = 0
	_closed = false
	_start_at = WAITING
	_resync = false
	_heard.resize(racers)
	_heard.fill(_tick)
	if link != null:
		_holders = range(racers).map(_rightful)
	var grid := _grid_order()
	for i in racers:
		var seed_value := race_seed * 31 + i
		bots.append(KartBot.new(chosen, road_width * 0.5, seed_value))
		var spot := _grid(grid.find(i))
		karts[i].place(spot[0], spot[1])
		# Já na contagem o placar mostra o lugar na grade.
		race.update(i, curve.get_closest_offset(spot[0]))
		karts[i].leaps = hazards != null
		karts[i].slope = 0.0
		_drive(karts[i], 0.0, false, false, false)
		_dressed[i] = _look_of(i, seed_value if cup == null else cup.seed_value * 31 + i)
		karts[i].dress(_dressed[i], COLORS[i + RACERS - racers])
		if i != player:
			karts[i].pilot_shadow(false)
	_open_items()
	_lead = COUNTDOWN + (INTRO if cup != null and not cup.rounds.is_empty() else 0.0)
	_count = _lead
	_go = 0.0
	_result.visible = false
	_podium.visible = false
	_bonus.visible = false
	_bonus.text = ""
	if _lead > COUNTDOWN:
		_show_intro()
	elif cup != null:
		_banner.show_message("Corrida %d de %d: %s" % [cup.rounds.size() + 1, KartCup.RACES, _track_name()], Banner.Kind.INFO)
	_camera_yaw = kart.physics.yaw
	_place_camera(1.0)


## Os itens desta corrida: caixas novas, mãos vazias.
func _open_items() -> void:
	items = null
	if _items_view != null:
		_items_view.free()
		_items_view = null
	pad.item = KartPad.NO_ITEMS
	if not with_items:
		return
	items = KartItems.new(race, curve, road_width * 0.5, race_seed, hazards)
	_items_view = KartItemView.new(items, curve, karts, _paint, hazards)
	add_child(_items_view)
	pad.item = KartItems.NONE


## A pista da corrida de agora do campeonato, por extenso.
func _track_name() -> String:
	return Game.KART_TRACKS[cup.track()]["label"]


## Quem larga em cada lugar da grade. Sozinho, o jogador é o último; no campeonato, vale
## a tabela. Em rede, a semente embaralha a primeira corrida, e os bots vão na frente das
## pessoas.
func _grid_order() -> Array:
	if cup != null and (link == null or not cup.rounds.is_empty()):
		return cup.grid()
	var order := range(racers)
	if link == null:
		return order
	var rng := RandomNumberGenerator.new()
	rng.seed = race_seed
	for i in range(racers - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var other: int = order[i]
		order[i] = order[j]
		order[j] = other
	var machine := func(i: int) -> bool: return link.bot_seats.has(i)
	return order.filter(machine) + order.filter(func(i: int) -> bool: return not machine.call(i))


func _look_of(i: int, seed_value: int) -> Dictionary:
	# No campeonato, como o nome, a cadeira de quem caiu guarda o visual e as peças.
	if link != null and (not link.bot_seats.has(i) or (cup != null and not link.name_of(i).is_empty())):
		return link.look_of(i)
	if link == null and i == player:
		return Game.seat_look(Game.local_seat)
	var look := Cosmetics.random_look(seed_value)
	look[Cosmetics.KART_PARTS] = KartTune.draw(seed_value)
	return look


## Quem deve calcular o kart `i`: a pessoa da cadeira ou, na de um bot, quem os dirige.
func _rightful(i: int) -> int:
	if not _out(i):
		return i
	for seat in racers:
		if not _out(seat):
			return seat
	return player


## Ninguém calcula nada na cadeira `seat` agora: é de um bot, ou a pessoa está calada há
## tempo demais. Sem rede aqui, o silêncio dos outros não diz nada.
func _out(seat: int) -> bool:
	if seat == player:
		return false
	if _alone or link.bot_seats.has(seat):
		return true
	return not _resync and (seat < 0 or _tick - _heard[seat] > GONE)


## Este aparelho calcula o kart `i`.
func _mine(i: int) -> bool:
	return link == null or _holders[i] == player


# --- a rede ---------------------------------------------------------------------

## Antes da largada: cada um avisa que carregou, e quem dirige os bots dá a largada
## quando todos avisaram ou a espera acabou.
func _wait_start() -> void:
	hud.show_count("Esperando os outros…")
	if _tick % LOADED_EVERY == 1:
		_say_loaded()
	if not link.drives_bots() and not _alone:
		return
	var all := range(racers).all(func(i: int) -> bool: return _mine(i) or link.bot_seats.has(i) or _loaded.has(i))
	if all or Time.get_ticks_msec() - _opened > WAIT_LIMIT:
		_start(0)


func _say_loaded() -> void:
	link.send_live(KartNet.LOADED, _tick, PackedByteArray([1]), true)


## O kart `i` passa a `seat`. O que chegou do anterior vinha com outro relógio.
func _hand(i: int, seat: int) -> void:
	if _holders[i] != seat:
		_holders[i] = seat
		_net.forget(i)


## A largada, daqui a uma contagem menos o tempo que já passou dela (ms).
func _start(elapsed: int) -> void:
	_start_at = Time.get_ticks_msec() - elapsed + int(_lead * 1000.0)
	_count = _left()
	if _count <= 0.0:
		hud.show_count("")
	# Cada corrida da sala é uma partida, com o seu prêmio. Quem volta para a mesma não
	# começa outra: o começo guardado no aparelho já é o dela.
	if Game.match_started_at < int(Time.get_unix_time_from_system()) - elapsed / 1000 - 2:
		Game.restart_match()
	if elapsed == 0:
		_send_go()


## Conta a corrida inteira: qual é, há quanto tempo a contagem começou, como está o
## campeonato, onde está cada kart e o que há na pista. É a largada para quem espera por
## ela, o que põe em dia quem voltou e, no campeonato, a classificação que fechou.
func _send_go() -> void:
	var elapsed := Time.get_ticks_msec() - _start_at + int(_lead * 1000.0)
	var body := PackedInt32Array([_number, race_seed, elapsed]).to_byte_array()
	body.append_array(cup.pack() if cup != null else PackedByteArray([0]))
	for i in racers:
		body.append_array(KartNet.pack(i, karts[i], race.racers[i], items))
	if items != null:
		body.append_array(KartNet.pack_items(items))
	link.send_live(KartNet.GO, KartNet.stamp(_number, _tick), body, true)


func _take_go(body: PackedByteArray) -> void:
	var poses_at := 13 + body[12] * KartCup.POINTS.size() if body.size() > 12 else 0
	if body.size() < maxi(poses_at, 13) or _paused:
		return
	var heard_at := Time.get_ticks_msec()
	var go := body.slice(0, 12).to_int32_array()
	var rounds := KartCup.unpack(body.slice(13, poses_at))
	var before := _races_before(go[0])
	if cup != null and rounds.size() != before and rounds.size() != before + 1:
		return
	var waiting := _start_at == WAITING
	var same := go[0] == _number and go[1] == race_seed
	# A corrida que já corre aqui, ou uma anterior: resposta a outro aparelho. Dela só
	# interessa a classificação que fechou. Quem perdeu a rede aceita a que os outros
	# correm, mesmo anterior: a largada que deu sem saber da queda não chegou a ninguém.
	if not waiting and not _resync and (same or go[0] < _number):
		if same and cup != null and not _closed and rounds.size() > before:
			_take_rounds(rounds)
		return
	if not same:
		_number = go[0]
		race_seed = go[1]
		if cup != null:
			# A semente de cada corrida é a do campeonato mais as que vieram antes.
			cup = KartCup.new(race_seed - before, cup.level)
			cup.rounds = rounds.slice(0, before)
			_change_track()
		start_race()
	if cup != null:
		_take_rounds(rounds)
	_resync = false
	# Abrir a pista leva tempo, e a contagem dos outros já corria.
	var elapsed := maxi(go[2], 1) + Time.get_ticks_msec() - heard_at
	_start(elapsed)
	if elapsed > _lead * 1000.0:
		var poses_end := poses_at + racers * KartNet.SIZE
		_adopt(KartNet.unpack(body.slice(poses_at, poses_end)), waiting or not same or _holders[player] != player)
		if items != null:
			KartNet.take_items(items, body.slice(poses_end))
	_heard.fill(_tick)
	_holders = range(racers).map(_rightful)
	_net = KartNet.new(racers)


## Quantas corridas do mesmo campeonato vieram antes da corrida `number` da sala: todo
## campeonato vai até o fim.
func _races_before(number: int) -> int:
	return posmod(number - 1, KartCup.RACES)


## O campeonato como a sala o conta, com ou sem a classificação da corrida de agora.
func _take_rounds(rounds: Array) -> void:
	cup.rounds = rounds
	_closed = false
	if rounds.size() > _races_before(_number):
		_close()


## A classificação da corrida fechou. O bônus não espera o cartão: quem ainda corre pode ver
## a sala começar outro campeonato antes de chegar.
func _close() -> void:
	_closed = true
	if _result.visible:
		_show_table()
	if cup.over():
		_claim_bonus()


## Os karts como quem ficou na corrida os vê. O daqui só vai para o lugar que o bot o
## levou se este aparelho perdeu a corrida (`all`); quem só ficou sem rede continua de onde
## está, a não ser que o bot já tenha chegado por ele.
func _adopt(poses: Array[Dictionary], all: bool) -> void:
	for pose in poses:
		var i: int = pose["seat"]
		if i >= racers:
			continue
		var keep := i == player and not all
		if keep and (pose["finish"] < 0.0 or race.finished(i)):
			continue
		_score(i, pose)
		if keep:
			continue
		if items != null:
			items.mirror(i, pose, karts[i].physics)
		# Duas vezes: o desenho anda entre as duas últimas poses.
		karts[i].follow(pose, Vector3.UP)
		karts[i].follow(pose, Vector3.UP)
	_camera_yaw = kart.physics.yaw
	_place_camera(1.0)


func _score(i: int, pose: Dictionary) -> void:
	var racer := race.racers[i]
	racer.lap = pose["lap"]
	racer.next = pose["next"] % race.sections
	racer.distance = pose["distance"]
	racer.finish = pose["finish"]


func _on_link_lost() -> void:
	_resync = true
	_banner.show_message("Sem conexão. Tentando voltar…", Banner.Kind.DANGER, true)


## Também chega a quem não caiu, quando é ele que recebe a volta de outro.
func _on_link_restored() -> void:
	if _resync:
		_banner.show_message("Conexão de volta.", Banner.Kind.INFO)


## O app foi para segundo plano e congela: os karts daqui passam adiante já, sem esperar o
## silêncio. Na volta este aparelho pergunta como a corrida está, e retoma os dele.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_RESUMED:
		_paused = what == NOTIFICATION_APPLICATION_PAUSED
	if what != NOTIFICATION_APPLICATION_PAUSED or link == null or _start_at == WAITING:
		return
	if _resync or _alone or link.bot_seats.size() == racers - 1:
		return
	link.send_live(KartNet.LOADED, _tick, PackedByteArray([0]), true)
	_resync = true
	_holders.fill(-1)


func _on_link_over() -> void:
	_alone = true
	_banner.show_message("A conexão não voltou. Os bots terminam a corrida com você.", Banner.Kind.DANGER)


## Veste quem sentou depois da largada, e quem trocou o visual em cima dela. Quem caiu
## continua com o visual dele, e o que se troca depois da chegada vale na próxima corrida.
func _dress_people() -> void:
	for i in racers:
		if link.bot_seats.has(i) or race.finished(i) or _dressed.get(i) == link.look_of(i):
			continue
		if i == player and _count <= 0.0:
			continue
		_dressed[i] = link.look_of(i)
		karts[i].dress(_dressed[i], COLORS[i])


func _on_live(seat: int, kind: int, stamp: int, body: PackedByteArray) -> void:
	match kind:
		KartNet.LOADED:
			if body == PackedByteArray([0]):
				_heard[seat] = _tick - GONE - 1
				return
			_loaded[seat] = true
			# Todos respondem, e não só quem dirige os bots: pode ser justo ele que voltou.
			if _start_at != WAITING:
				_send_go()
		KartNet.GO:
			_take_go(body)
		KartNet.ITEMS:
			if items != null and stamp >> KartNet.RACE_SHIFT == _number & 0xFF:
				items.heard.append_array(KartNet.unpack_news(body))
		KartNet.POSE:
			if stamp >> KartNet.RACE_SHIFT != _number & 0xFF:
				return
			_heard[seat] = _tick
			for pose in KartNet.unpack(body):
				var i: int = pose["seat"]
				if i >= racers:
					continue
				# Só fala pelo kart quem o calcula, ou quem tem direito a ele e está chegando.
				if seat == _rightful(i):
					_hand(i, seat)
				if seat == _holders[i]:
					_net.push(pose, stamp & 0xFFFFFF, _tick * KartPhysics.DT)


## O que falta para a largada (s), em rede; negativo, a prova já corre.
func _left() -> float:
	return (_start_at - Time.get_ticks_msec()) / 1000.0


## Põe o kart de outro aparelho onde ele está agora. A pose andou um pouco além da que
## chegou, em linha reta: aqui ela volta para dentro da mureta e para a altura da pista.
func _follow(i: int) -> void:
	var pose := _net.sample(i, _tick * KartPhysics.DT)
	if pose.is_empty():
		return
	_score(i, pose)
	if items != null:
		items.mirror(i, pose, karts[i].physics)
	var at: Vector3 = pose["at"]
	var offset := curve.get_closest_offset(at)
	var frame := _frame(offset)
	var side: Vector3 = frame[1]
	var aside := (at - (frame[0] as Vector3)).dot(side)
	var limit := road_width * 0.5 - 0.5
	at += side * (clampf(aside, -limit, limit) - aside)
	var up := side.cross(frame[2]).normalized()
	var was: float = (_frame(offset - pose["ahead"])[0] as Vector3).y
	if hazards == null:
		at.y += (frame[0] as Vector3).y - was
	else:
		at.y = (frame[0] as Vector3).y + hazards.fly(offset - pose["ahead"], at.y - was, pose["ahead"], pose["speed"])
		# O nariz segue a rampa e o arco: o quanto ele subiu desde o tick anterior.
		var run := maxf(absf(pose["speed"]) * KartPhysics.DT, 0.05)
		up = (Vector3.UP - (frame[2] as Vector3) * clampf((at.y - karts[i].global_position.y) / run, -0.4, 0.4)).normalized()
	pose["at"] = at
	karts[i].follow(pose, up)


## As poses dos karts daqui. A da chegada vai pelo relay, que não perde.
func _send_poses(sure: bool) -> void:
	var body := PackedByteArray()
	for i in racers:
		if _mine(i):
			body.append_array(KartNet.pack(i, karts[i], race.racers[i], items))
	link.send_live(KartNet.POSE, KartNet.stamp(_number, _tick), body, sure)


func _physics_process(_delta: float) -> void:
	_tick += 1
	for i in racers:
		# Quem calculava este kart saiu.
		if link != null and _out(_holders[i]):
			_hand(i, _rightful(i))
		karts[i].remote = not _mine(i)
		if items != null:
			items.mine[i] = not karts[i].remote
		# Sem rede os outros ficam parados onde estavam, e não estão mais lá: ninguém bate neles.
		# Nem em quem roda: o golpe já custou o bastante a ele, e quem vem atrás não paga junto.
		karts[i].collision_layer = 0 if (_resync and karts[i].remote) or karts[i].physics.spin_time > 0.0 else 1
	if _resync and link.connected and not _paused:
		# Sem mais ninguém na sala, não há o que perguntar.
		if link.bot_seats.size() == racers - 1:
			_resync = false
		elif _tick % LOADED_EVERY == 0:
			_say_loaded()
	if link != null and _start_at == WAITING:
		_wait_start()
		return
	# A pergunta de sair para a corrida: quem respondeu "continuar" volta de onde estava.
	if link == null and _leave.asking() != _held:
		_held = _leave.asking()
		for each in karts:
			each.hold(_held)
		if _items_view != null:
			_items_view.set_process(not _held)
	if _held:
		return
	var dt := KartPhysics.DT
	_intro.visible = _count > COUNTDOWN
	if _count > 0.0:
		_count = _count - dt if link == null else _left()
		hud.show_count("" if _intro.visible else (str(ceili(_count)) if _count > 0.0 else "Vai!"))
		# Na contagem ninguém manda pose.
		_heard.fill(_tick)
		if _count <= 0.0:
			_go = GO_SHOWN
		return
	if _go > 0.0:
		_go -= dt
		if _go <= 0.0:
			hud.show_count("")
	# Em rede o tempo é o do relógio: um aparelho que engasga não corre com o tempo parado.
	race.time = race.time + dt if link == null else -_left()
	for i in racers:
		if karts[i].remote:
			_follow(i)
	var offsets: Array[float] = []
	var spots: Array[Vector3] = []
	for each in karts:
		offsets.append(curve.get_closest_offset(each.global_position))
		spots.append(each.global_position)
	var arrived := false
	for i in racers:
		if not karts[i].remote:
			var racing := not race.finished(i)
			race.update(i, offsets[i])
			if racing and race.finished(i):
				arrived = true
				if link != null:
					# Só os centésimos da tela: o número viaja com menos casas que o daqui, e o
					# resto mudaria o arredondamento de um aparelho para outro.
					race.racers[i].finish = snappedf(race.racers[i].finish, 0.01)
	if link != null and not _resync and (arrived or _tick % KartNet.EVERY == 0):
		_send_poses(arrived)
	var traps: Array[Vector3] = []
	if hazards != null:
		_step_hazards(offsets, spots)
		traps = hazards.posts(race.time)
	if items != null:
		_step_items(offsets, spots)
		traps.append_array(items.traps())
	for i in racers:
		var each := karts[i]
		if each.remote:
			continue
		# Caiu da pista: volta para a linha central, onde estava.
		var frame := _frame(offsets[i])
		if each.global_position.y < frame[0].y - 2.0:
			each.place(frame[0] + Vector3.UP * 0.5, frame[2])
		var human := i == player and not autopilot
		each.physics.top_scale = 1.0 if human else bots[i].top_speed()
		# Com itens, são eles que ajudam quem está atrás.
		if items == null:
			each.physics.top_scale *= 1.0 + race.assist(i)
		if human and not race.finished(i):
			if items != null and pad.take_item():
				items.use(i)
			if _leave.asking():
				_drive(each, 0.0, false, false, false)
			else:
				_drive(each, pad.steer, pad.gas, pad.brake, pad.drift)
			continue
		# Os bots, e o jogador depois da chegada, que segue no piloto automático.
		var others := spots.duplicate()
		others.remove_at(i)
		others.append_array(traps)
		var bot := bots[i]
		if items != null and bot.wants_item(items, i, curve, offsets[i]):
			items.use(i)
		bot.think(spots[i], each.physics, curve, offsets[i], others)
		_drive(each, bot.steer, bot.gas, bot.brake, bot.drift)
	if not _result.visible:
		if race.finished(player) and (link == null or race.time > race.finish_time(player) + RESULT_WAIT):
			_show_result()
	elif link != null and not _closed:
		if cup != null and link.drives_bots() and not _resync and not _alone and not _people_racing():
			cup.finish(_finish_order())
			_send_go()
			_close()
		elif _ranked != _arrived():
			_fill_rows()


func _process(delta: float) -> void:
	_place_camera(delta)
	if hazards != null:
		_show_balls()
	var time := race.finish_time(player) if race.finished(player) else race.time
	if link != null:
		for i in racers:
			karts[i].tag("" if i == player or link.bot_seats.has(i) else _name_of(i))
		if _result.visible:
			_refresh_again()
	var spots: Array[Vector3] = []
	for each in karts:
		spots.append(each.smooth().origin)
	map.show_racers(spots)
	hud.show_race(race.place_of(player), racers, race.lap_of(player), laps, time, kart.physics.speed)


## Um tick das rampas e dos obstáculos, nos karts daqui.
func _step_hazards(offsets: Array[float], spots: Array[Vector3]) -> void:
	for i in racers:
		var frame := _frame(offsets[i])
		var height: float = spots[i].y - (frame[0] as Vector3).y - hazards.climb(offsets[i])
		if items != null:
			items.aloft[i] = height > KartHazards.ALOFT
		if karts[i].remote:
			continue
		karts[i].slope = hazards.slope(offsets[i])
		if race.finished(i):
			continue
		var body := karts[i].physics
		match hazards.step(i, body, offsets[i], (spots[i] - (frame[0] as Vector3)).dot(frame[1]), height, race.time):
			&"pad":
				bots[i].rush(body.boost_time)
				if i == player:
					Sound.play(Sound.Cue.SMASH, 0.6)
			&"bump":
				if i == player:
					Sound.play(Sound.Cue.RAIL)
			&"ball":
				# Com itens, a Torre e a rainha também seguram a bola.
				if items != null:
					items.strike(i, KartItems.NONE, i)
				else:
					body.knock()
					if i == player:
						Sound.play(Sound.Cue.CAPTURE)
				if i == player:
					hud.show_note("Bola de aço!")


## Um tick dos itens, com o lugar de cada kart na pista.
func _step_items(offsets: Array[float], spots: Array[Vector3]) -> void:
	var bodies: Array[KartPhysics] = []
	var sides: Array[float] = []
	for i in racers:
		var frame := _frame(offsets[i])
		bodies.append(karts[i].physics)
		sides.append((spots[i] - frame[0]).dot(frame[1]))
	items.step(bodies, offsets, sides)
	for event: Array in items.events:
		_items_view.show_event(event)
		_tell(event)
	items.events.clear()
	pad.item = items.held[player]
	_send_news()


## Conta aos outros aparelhos o que aconteceu com os itens daqui. O que acontece sem rede
## fica aqui: na volta vale o que os outros viram.
func _send_news() -> void:
	if link == null or _resync:
		items.news.clear()
	elif not items.news.is_empty() and _tick - _news_at >= KartNet.NEWS_EVERY:
		_news_at = _tick
		link.send_live(KartNet.ITEMS, KartNet.stamp(_number, _tick), KartNet.pack_news(items.news), true)
		items.news.clear()


## O aviso e o som do que aconteceu com o jogador ou por causa dele.
func _tell(event: Array) -> void:
	var seat: int = event[1]
	var kind: int = event[2]
	var by: int = event[3]
	if seat != player and by != player:
		return
	var label: String = "" if kind == KartItems.NONE else KartItems.LABELS[kind]
	match event[0]:
		&"pick":
			Sound.play(Sound.Cue.CARD)
		&"use":
			Sound.play(Sound.Cue.DICE if kind == KartItems.Kind.DICE else Sound.Cue.SMASH, 0.6)
		&"dice":
			hud.show_note("Dado: azar!" if kind == KartItems.NONE else "Dado: %s" % label)
		&"alert":
			if seat == player:
				Sound.play(Sound.Cue.ALERT)
				hud.show_note("Bola 8 em cima de você!", KartItems.EIGHT_FUSE)
		&"block":
			Sound.play(Sound.Cue.RAIL)
			hud.show_note("A Torre segurou: %s" % label if seat == player else "%s se protegeu" % _name_of(seat))
		&"hit":
			Sound.play(Sound.Cue.CAPTURE)
			if by == player and seat != player:
				hud.show_note("%s em %s" % [label, _name_of(seat)])
			elif by != player:
				hud.show_note("%s de %s" % [label, _name_of(by)])


func _drive(each: Kart, steer: float, gas: bool, brake: bool, drift: bool) -> void:
	each.steer = steer
	each.gas = gas
	each.brake = brake
	each.drift = drift


## O lugar `i` da grade (0 é a pole): filas de 2 atrás da linha, desencontradas.
## Devolve o ponto e para onde olhar.
func _grid(i: int) -> Array:
	var row := i / 2
	var column := i % 2
	var frame := _frame(curve.get_baked_length() - 8.0 - row * 6.0 - column * 3.0)
	var side: Vector3 = frame[1]
	var aside := road_width * (-0.24 if column == 0 else 0.24)
	return [frame[0] + side * aside + Vector3.UP * 0.3, frame[2]]


func _name_of(i: int) -> String:
	if link != null and not link.bot_seats.has(i):
		return _person(i)
	# No campeonato os pontos são da cadeira: quem caiu continua com o nome na tabela.
	if link != null and cup != null and not link.name_of(i).is_empty():
		return link.name_of(i)
	if link != null:
		return "Máquina %d" % (i + 1)
	return Prefs.player_name() if i == player else "Máquina %d" % (i + 1)


## Quem se senta (ou se sentava) na cadeira `i`, mesmo que agora seja de um bot.
func _person(i: int) -> String:
	var known: String = link.name_of(i)
	return known if not known.is_empty() else "Jogador %d" % (i + 1)


func _arrived() -> int:
	return range(racers).filter(race.finished).size()


## Os karts do primeiro ao último. Quem ainda corre entra com o tempo estimado
## (`KartRace.finish_time`).
func _finish_order() -> Array:
	var order := range(racers)
	order.sort_custom(func(a: int, b: int) -> bool: return race.finish_time(a) < race.finish_time(b))
	return order


## A tabela dos 6, e a posição do jogador nela. O tempo estimado leva "~"; em rede ela é
## refeita a cada um que chega.
func _fill_rows() -> int:
	_ranked = _arrived()
	var order := _finish_order()
	var rows := []
	for place in order.size():
		var i: int = order[place]
		var time := KartHud.clock(race.finish_time(i))
		rows.append([i, "%dº" % (place + 1), _name_of(i), time if race.finished(i) else "~" + time])
	_write_rows(_result_rows, rows)
	return order.find(player) + 1


## A tabela do campeonato: os pontos da última corrida e o total de cada um.
func _table(title: String) -> Array:
	var rows := [[-1, "", title, "pontos", "total"]]
	for seat: int in cup.standings():
		rows.append([seat, "%dº" % rows.size(), _name_of(seat), "+%d" % cup.gained(seat), str(cup.points_of(seat))])
	return rows


func _show_table() -> void:
	_write_rows(_result_rows, _table("Corrida %d de %d" % [cup.rounds.size(), KartCup.RACES]))


## A tela entre duas corridas do campeonato: a próxima pista e a classificação. Cobre a
## pista enquanto ela abre e sai sozinha quando a contagem começa.
func _show_intro() -> void:
	_intro_face.texture = load(TRACK_PATH % Game.KART_TRACKS[cup.track()]["track"] + ".png")
	_intro_round.text = "Corrida %d de %d" % [cup.rounds.size() + 1, KartCup.RACES]
	_intro_name.text = _track_name()
	_write_rows(_intro_rows, _table("Classificação"))
	_intro.visible = true


## O bônus do pódio, uma vez por campeonato: a semente é a chave dele na conta, e o app que
## reabre no fim não ganha de novo. O 1º leva também a taça do perfil.
func _claim_bonus() -> void:
	var place := cup.standings().find(player) + 1
	if place > 3:
		return
	var ended := cup
	var granted: int = await Account.reward(Game.KART, "cup%d" % place, "kart-cup:%d" % cup.seed_value)
	if is_inside_tree() and cup == ended and granted > 0:
		_bonus.text = "+%d moedas de bônus" % granted
		_bonus.visible = _podium.visible


## Escreve uma tabela. Cada linha é o assento (-1 no cabeçalho) e os textos dela.
func _write_rows(grid: GridContainer, rows: Array) -> void:
	for child in grid.get_children():
		grid.remove_child(child)
		child.queue_free()
	grid.columns = rows[0].size() - 1
	for row: Array in rows:
		for column in range(1, row.size()):
			var cell := Label.new()
			cell.text = row[column]
			if row[0] == player:
				cell.add_theme_color_override("font_color", AppTheme.ACCENT)
			elif row[0] < 0:
				cell.theme_type_variation = &"Caption"
			if cup != null and column > 2:
				cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			grid.add_child(cell)


## O fim do jogador: a posição dele, o prêmio e a tabela. No campeonato contra bots os
## pontos valem já, com o tempo estimado de quem ainda corre.
func _show_result() -> void:
	var mine := _fill_rows()
	if cup != null and link == null:
		cup.finish(_finish_order())
		Prefs.set_kart_cup({} if cup.over() else cup.save())
		_close()
	if _closed:
		mine = cup.rounds.back().find(player) + 1
		_show_table()
	_again_button.text = _next_label()
	_result_title.text = "Você venceu!" if mine == 1 else "%dº lugar" % mine
	_result.visible = true
	# O prêmio é o dos outros jogos: 1º paga como vitória, 2º e 3º como empate e o
	# resto como derrota.
	var mood := ResultHeader.Mood.WIN if mine == 1 else (ResultHeader.Mood.DRAW if mine <= 3 else ResultHeader.Mood.LOSS)
	var time_stat := [KartHud.clock(race.finish_time(player)), "tempo"]
	_result_header.place = mine
	_result_header.celebrate(mood, [time_stat])
	Game.record_result(mood, [["%dº" % mine, "lugar"], time_stat])


## O toque no botão do cartão. Abrir a pista trava a tela por um instante: a tela de entre
## corridas aparece antes disso.
func _press_again() -> void:
	if cup != null and not cup.over():
		_show_intro()
		await get_tree().process_frame
		await get_tree().process_frame
	_again()


## O botão do cartão: outra corrida ou, no campeonato, a próxima, o pódio depois da última
## e, do pódio, um campeonato novo.
func _again() -> void:
	if cup != null and cup.over() and not _podium.visible:
		_show_podium()
		return
	_number += 1
	if cup == null:
		race_seed += 1
	else:
		if cup.over():
			cup = KartCup.new(randi_range(1, 1 << 20), cup.level)
			if link == null:
				Game.kart_cup = cup
				Prefs.set_kart_cup(cup.save())
		_change_track()
	if link == null:
		Game.restart_match()
	start_race()
	if link != null:
		_start(0)


## O que o botão do cartão faz agora.
func _next_label() -> String:
	if cup == null:
		return "Correr de novo"
	if not cup.over():
		return "Próxima corrida: %s" % _track_name()
	return "Novo campeonato" if _podium.visible else "Ver o pódio"


## O fim do campeonato: os três primeiros no lugar do selo. A tabela continua ao lado.
func _show_podium() -> void:
	var table := cup.standings()
	var mine := table.find(player) + 1
	_result_title.text = "A taça é sua!" if mine == 1 else "%dº no campeonato" % mine
	_result_header.visible = false
	_result_header.stats_row().visible = false
	for child in _podium.get_children():
		_podium.remove_child(child)
		child.queue_free()
	for place: int in [2, 1, 3]:
		_podium.add_child(_step(place, table[place - 1]))
	_podium.visible = true
	_bonus.visible = not _bonus.text.is_empty()
	_again_button.text = _next_label()
	if mine == 1:
		_result_header.confetti.burst()


## Um degrau do pódio, com o piloto em cima.
func _step(place: int, seat: int) -> Control:
	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_END
	column.custom_minimum_size.x = 80
	column.add_theme_constant_override("separation", 0)
	var face := TextureRect.new()
	face.texture = AvatarBust.texture(_dressed[seat])
	face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	face.custom_minimum_size = Vector2(72, 72)
	column.add_child(face)
	var block := PanelContainer.new()
	block.custom_minimum_size.y = [96, 72, 56][place - 1]
	var paint := AppTheme.box(AppTheme.ACCENT if place == 1 else AppTheme.SURFACE_TOP, AppTheme.RADIUS)
	paint.content_margin_left = 2
	paint.content_margin_right = 2
	block.add_theme_stylebox_override("panel", paint)
	column.add_child(block)
	var words := VBoxContainer.new()
	words.add_theme_constant_override("separation", -4)
	block.add_child(words)
	for text: String in ["%dº" % place, _name_of(seat)]:
		var label := Label.new()
		label.text = text
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.theme_type_variation = &"Display" if words.get_child_count() == 0 else &"Caption"
		label.add_theme_color_override("font_color", AppTheme.ACCENT_INK if place == 1 else AppTheme.TEXT)
		words.add_child(label)
	return column


## Ainda há pessoas na pista, e elas não passaram da espera depois da minha chegada.
func _people_racing() -> bool:
	var racing := range(racers).any(func(i: int) -> bool: return not link.bot_seats.has(i) and not race.finished(i))
	return racing and race.time < race.finish_time(player) + AGAIN_WAIT


## Em rede, a próxima corrida é de quem abriu a sala; sem ele, da próxima pessoa (é a
## mesma conta de quem dirige os bots). E ela espera as pessoas que ainda correm. O pódio
## cada um abre no seu.
func _refresh_again() -> void:
	_again_button.visible = not _alone
	if _closed and cup.over() and not _podium.visible:
		_again_button.disabled = false
		_again_button.text = _next_label()
		return
	var starter: int = link.bot_driver()
	var early := _people_racing() if cup == null else not _closed
	_again_button.disabled = starter != player or early or _resync
	_again_button.text = "Esperando %s" % _person(starter) if starter != player else ("Esperando a chegada" if early else _next_label())
	GameLock.apply(_again_button, Game.KART)


## A câmera segue o rumo do kart com atraso (as curvas se sentem) e abre o campo
## de visão no turbo.
func _place_camera(delta: float) -> void:
	# Segue o kart interpolado (`Kart.smooth`), não o corpo: o corpo só anda a cada
	# tick de física, e a câmera atrás dele tremia. A suavização é `1 - e^(-k·dt)`,
	# que dá o mesmo atraso a 60, 90 ou 120 quadros por segundo.
	var body := kart.smooth()
	_camera_yaw = lerp_angle(_camera_yaw, body.basis.get_euler().y, 1.0 - exp(-delta * 5.0))
	var back := Vector3(sin(_camera_yaw), 0.0, cos(_camera_yaw))
	var at := body.origin
	var wanted := at + back * CAMERA_BACK + Vector3.UP * CAMERA_UP
	camera.global_position = camera.global_position.lerp(wanted, 1.0 - exp(-delta * 10.0)) if delta < 1.0 else wanted
	camera.look_at(at - back * CAMERA_LOOK_AHEAD + Vector3.UP * CAMERA_LOOK_UP)
	camera.fov = lerpf(camera.fov, FOV_BOOST if kart.physics.boost_time > 0.0 else FOV, 1.0 - exp(-delta * 4.0))


func _build_world(data: Dictionary) -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(String(data["sky"]))
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(String(data["ambient"]))
	environment.ambient_light_energy = 0.4
	var world := WorldEnvironment.new()
	world.environment = environment
	_stage.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-55.0), deg_to_rad(35.0), 0.0)
	# No modo do celular a luz com sombra é somada já em sRGB, e 0,85 estourava os claros.
	sun.light_energy = 0.45 if RenderingServer.get_current_rendering_method() == "gl_compatibility" else 0.85
	# Na pista noturna o sol cai; o escuro do cenário já vem pintado nos vértices.
	sun.light_energy *= data.get("sun", 1.0)
	sun.shadow_enabled = true
	# Só os karts fazem sombra, e uma cascata basta: com quatro e o cenário, a
	# sombra custava o dobro da imagem no celular.
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 30.0
	_stage.add_child(sun)


func _build_track(data: Dictionary) -> void:
	var points: Array = data["points"]
	var count := points.size()
	var at := func(i: int) -> Vector3:
		var p: Array = points[posmod(i, count)]
		return Vector3(p[0], p[1], p[2])
	for i in count + 1:
		var handle: Vector3 = (at.call(i + 1) - at.call(i - 1)) / 6.0
		curve.add_point(at.call(i), -handle, handle)
	curve.bake_interval = 0.5

	var model: Node3D = (load(TRACK_PATH % track + ".glb") as PackedScene).instantiate()
	_stage.add_child(model)
	if _paint == null:
		# A cor vem nos vértices, em sRGB: linear, o modo do celular a escurece.
		_paint = StandardMaterial3D.new()
		_paint.vertex_color_use_as_albedo = true
		_paint.vertex_color_is_srgb = true
		_paint.roughness = 0.9
		_paint.cull_mode = BaseMaterial3D.CULL_DISABLED
		# Lâmpadas e janelas acesas: a cor crua, sem luz de verdade na cena.
		_glow = _paint.duplicate()
		_glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	# A colisão é a malha do asfalto e da mureta; o cenário fica sem física.
	var faces := PackedVector3Array()
	for node: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		node.material_override = _glow if node.name.begins_with("glow") else _paint
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if node.name.begins_with("road") or node.name.begins_with("wall"):
			faces.append_array(node.mesh.get_faces())
		# Onde o tampo do tabuleiro já é o chão, o asfalto só tem colisão; e o vidro dos saltos.
		if node.name.ends_with("_ghost"):
			node.visible = false
		if node.name.begins_with("detail_"):
			var far: MeshInstance3D = model.find_child(node.name.replace("detail_", "simple_"), true, false)
			# A mesma caixa nos dois: a distância é até o meio dela, e a troca é no mesmo quadro.
			far.custom_aabb = node.get_aabb()
			node.visibility_range_end = SIMPLE_FROM
			far.visibility_range_begin = SIMPLE_FROM
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var trimesh := ConcavePolygonShape3D.new()
	trimesh.backface_collision = true
	trimesh.set_faces(faces)
	shape.shape = trimesh
	body.add_child(shape)
	_stage.add_child(body)


func _build_balls() -> void:
	var mesh := SphereMesh.new()
	mesh.radius = KartHazards.BALL_R
	mesh.height = KartHazards.BALL_R * 2.0
	mesh.radial_segments = 20
	mesh.rings = 10
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color("e6ebf5")
	steel.emission_enabled = true
	steel.emission = Color("4a4f63")
	steel.metallic_specular = 0.9
	steel.roughness = 0.25
	mesh.material = steel
	for ball in hazards.balls:
		var node := MeshInstance3D.new()
		node.mesh = mesh
		_stage.add_child(node)
		_balls.append(node)


func _show_balls() -> void:
	# O tick de física e o quadro não casam, como nos itens.
	var time := maxf(0.0, race.time + (Engine.get_physics_interpolation_fraction() - 1.0) * KartPhysics.DT)
	for k in _balls.size():
		var ball := hazards.balls[k]
		_balls[k].position = hazards.point(ball.offset, hazards.ball_side(ball, time)) + Vector3.UP * KartHazards.BALL_R


## O ponto da linha central em `offset`, o lado (para a direita de quem corre, no
## chão) e a frente.
func _frame(offset: float) -> Array:
	var length := curve.get_baked_length()
	var at := curve.sample_baked(fposmod(offset, length), true)
	var ahead := curve.sample_baked(fposmod(offset + 0.5, length), true)
	var forward := (ahead - at).normalized()
	var side := forward.cross(Vector3.UP).normalized()
	return [at, side, forward]


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = AppTheme.shared()
	layer.add_child(root)
	pad = KartPad.new()
	root.add_child(pad)
	hud = KartHud.new()
	root.add_child(hud)
	map = KartMap.new(curve)
	map.colors = COLORS.slice(RACERS - racers)
	map.player = player
	map.position = Vector2(132, 10)
	root.add_child(map)
	_leave = LeaveButton.new()
	_leave.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_leave.offset_left = -60.0
	_leave.offset_right = -16.0
	_leave.offset_top = 12.0
	_leave.offset_bottom = 56.0
	_leave.confirmed.connect(_quit)
	if cup != null and link == null:
		_leave.note_text = "O campeonato fica guardado, e esta corrida recomeça do início."
	root.add_child(_leave)
	var report := ReportButton.new()
	report.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	report.offset_left = -112.0
	report.offset_right = -68.0
	report.offset_top = 12.0
	report.offset_bottom = 56.0
	root.add_child(report)
	_build_result(root)
	_build_intro(root)
	_banner = Banner.new()
	_banner.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_banner.offset_left = 130.0
	_banner.offset_right = -130.0
	_banner.offset_top = 8.0
	root.add_child(_banner)


func _build_intro(root: Control) -> void:
	_intro = ColorRect.new()
	_intro.set_anchors_preset(Control.PRESET_FULL_RECT)
	_intro.color = AppTheme.BACKGROUND
	_intro.visible = false
	root.add_child(_intro)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_intro.add_child(center)
	var halves := HBoxContainer.new()
	halves.add_theme_constant_override("separation", AppTheme.SPACE_XL * 2)
	center.add_child(halves)
	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 0)
	halves.add_child(column)
	_intro_face = TextureRect.new()
	_intro_face.custom_minimum_size = Vector2(270, 180)
	_intro_face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	column.add_child(_intro_face)
	_intro_round = Label.new()
	_intro_round.theme_type_variation = &"Caption"
	column.add_child(_intro_round)
	_intro_name = Label.new()
	_intro_name.theme_type_variation = &"Display"
	column.add_child(_intro_name)
	_intro_rows = GridContainer.new()
	_intro_rows.add_theme_constant_override("h_separation", AppTheme.SPACE_L)
	_intro_rows.add_theme_constant_override("v_separation", AppTheme.SPACE_XS)
	_intro_rows.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	halves.add_child(_intro_rows)


## O gesto de voltar pergunta, como o botão de sair. Com o resultado na tela,
## sai direto: não há corrida a proteger atrás dele.
func go_back() -> void:
	if _result.visible:
		_quit()
		return
	_leave.ask()


func _quit() -> void:
	Game.reset_to_menu()
	get_tree().change_scene_to_file(Nav.GAME_SCENE)


## O cartão do fim: de um lado a posição, o prêmio e os botões; do outro, a tabela
## dos 6. Lado a lado porque a tela deitada não tem altura para os dois.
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
	var halves := HBoxContainer.new()
	halves.add_theme_constant_override("separation", AppTheme.SPACE_L)
	margin.add_child(halves)
	column.custom_minimum_size.x = 250
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	halves.add_child(column)
	_result_title = Label.new()
	_result_title.theme_type_variation = &"Display"
	_result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_result_title)
	_podium = HBoxContainer.new()
	_podium.add_theme_constant_override("separation", AppTheme.SPACE_XS)
	_podium.visible = false
	column.add_child(_podium)
	_bonus = Label.new()
	_bonus.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bonus.add_theme_color_override("font_color", AppTheme.ACCENT)
	_bonus.visible = false
	column.add_child(_bonus)
	_result_rows = GridContainer.new()
	_result_rows.add_theme_constant_override("h_separation", AppTheme.SPACE_M)
	_result_rows.add_theme_constant_override("v_separation", 0)
	var right := VBoxContainer.new()
	right.alignment = BoxContainer.ALIGNMENT_CENTER
	right.add_theme_constant_override("separation", AppTheme.SPACE_M)
	right.add_child(_result_rows)
	halves.add_child(right)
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
	var again := Button.new()
	again.text = "Correr de novo"
	again.theme_type_variation = &"PrimaryButton"
	again.pressed.connect(_press_again)
	GameLock.guard(again, Game.KART)
	_again_button = again
	buttons.add_child(again)
	if link != null:
		# Embaixo da tabela: do outro lado o pódio já ocupa a altura toda.
		right.add_child(ShopPanel.offer(again, root))
