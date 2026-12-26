class_name PoolView
extends Control

## A mesa de sinuca: a mesa 3D, as bolas, a mira e a tacada acontecendo.
##
## ## A animação é a própria simulação
##
## Ela não recalcula nada: [PoolRules] guarda retratos da mesa a cada punhado de
## passos e esta tela os reproduz em ordem. Uma segunda física aqui seria a forma
## clássica de a partida animada divergir da partida jogada — a bola entrando na
## tela e não entrando na regra, ou o contrário. O 3D é só desenho: a mesa 2D
## `(x, y)` vira `(x, raio, y)` na cena, e o giro das bolas sai do caminho que elas
## fizeram entre dois retratos.
##
## ## Duas camadas: a mesa em 3D, a mira em 2D por cima
##
## A mesa, as bolas e o taco são renderizados numa [SubViewport] com mundo próprio,
## e a textura dela é o fundo deste controle. A mira (linha, bola fantasma, saída
## da bola atingida) continua desenhada em 2D por cima, porque é informação e não
## objeto: ela tem de ficar nítida e da cor do tema, e não sombreada pela luz da
## mesa.
##
## A câmera olha **reto para baixo**, e é isso que mantém as duas camadas juntas.
## Vista de cima, a altura do centro das bolas é um plano paralelo à tela, e a
## perspectiva leva esse plano para a tela com uma escala e um deslocamento — a
## mesma conta linear da mesa 2D. A perspectiva ainda aparece onde importa para o
## olho (as tabelas e as bocas têm altura), sem entortar a mira.
##
## ## Mira e força são dois gestos separados
##
## Na vez de quem joga, o taco já está na mesa, atrás da bola, apontado para um
## alvo razoável, e a linha de mira mostra **onde a bola vai bater**.
##
## - **Mira:** arrastar na mesa gira o taco pelo mesmo ângulo que o dedo anda em
##   volta da bola, e um toque aponta para o dedo. A roda "Mira fina", à esquerda,
##   gira devagar;
## - **Efeito:** arrastar o ponto na bola branca da esquerda;
## - **Tacada:** a faixa da direita. Puxa o taco para baixo e empurra para cima; a
##   velocidade do empurrão é a força ([CueStroke]);
## - **Branca na mão:** arrastar a branca. Ela só vira lance junto com a tacada.
##
## Cada dedo tem o próprio papel, e dois ao mesmo tempo valem: um ajusta a mira
## enquanto o outro já puxa o taco.
##
## ## A vez do outro
##
## Com [member watching], a mesa mostra o taco de quem joga: a mira que chega de
## outro aparelho ([method show_aim]) e, no fim, a puxada e a batida
## ([method strike]). As bolas só andam depois do contato.
##
## ## A régua do desenho
##
## Os controles são medidos em 1/720 da altura da tela, a régua do mockup que o
## Borzani aprovou, e [member _k] leva para os pixels da base.

## Uma tacada foi pedida: com qual bola, em que direção, com que força (0 a 1) e
## onde o taco bate na bola (`x` lado, `y` altura, dentro do círculo de raio 1).
## `pocket` é a caçapa cantada na 8 (índice em `PoolRules.POCKETS`), ou -1.
## `spot` é onde a branca que estava na mão foi posta, ou [constant Vector2.INF]:
## pôr e tacar são dois lances, e a cena manda os dois.
signal shot_aimed(ball: int, direction: Vector2, power: float, spin: Vector2, pocket: int, spot: Vector2)
## O taco do outro encostou na bola, ou a vez dele acabou no caminho.
signal _struck

const Rules := preload("res://core/pool_rules.gd")
const TABLE_SCENE := preload("res://assets/pool/table.glb")
const BALL_SCENE := preload("res://assets/pool/ball.glb")
const CUE_SCENE := preload("res://assets/pool/cue.glb")
const CUE_SHADER := preload("res://ui/cue_skin.gdshader")

## A altura da tela na régua dos controles.
const STAGE := 720.0
## A borracha e a madeira em volta do pano, em unidades de mesa: `CUSHION_W` mais
## `RAIL_W` de `art/pool/build_pool.py`.
const FRAME := 0.105
## A folga em cima e embaixo da mesa, somadas, e o mínimo que as duas faixas
## laterais ocupam. É o que decide o tamanho da mesa: a altura toda, até as faixas
## ficarem estreitas demais para os controles.
const TABLE_GAP := 16.0
const LANES_MIN := 244.0
## Quanto dessa mesa máxima a câmera mostra. Menos que 1 afasta a câmera e deixa
## respiro em volta da madeira, em qualquer formato de tela.
const ZOOM := 0.92
## Ângulo de visão vertical. Estreito: perspectiva o bastante para as tabelas
## terem altura, pouco o bastante para as bolas da borda não parecerem maiores.
const FOV := 28.0

## As bocas desenhadas ficam recuadas para dentro da madeira (ver
## `art/pool/build_pool.py`). A física captura a bola no ponto de
## [constant PoolRules.POCKETS]; daqui a bola é levada até o buraco e cai.
const CORNER_RECESS := 0.045
const SIDE_RECESS := 0.03
## Duração da queda na caçapa, em segundos.
const SINK_TIME := 0.22
const SINK_DEPTH := 0.09

## Quanto a roda gira a mira, em radianos por 1/720 da altura.
const FINE_RATE := 0.0009
## Um dedo que andou menos que isto só tocou.
const TAP_SLOP := 6.0
## Até onde o ponto de batida chega na bola, e o miolo que conta como sem efeito.
const SPIN_EDGE := 0.95
const SPIN_DEAD := 0.13

## Quanto o taco recua com a puxada, em unidades de mesa.
const CUE_PULL_MIN := 0.02
const CUE_PULL_MAX := 0.26
## A altura do taco: acima das bolas e da madeira, para nunca entrar nelas. A
## posição compensa a perspectiva, e a ponta continua onde a mira diz.
const CUE_HEIGHT := 0.085

## Comprimento da linha que sai da bola atingida e da que a branca segue, em
## unidades de mesa, na batida cheia de cada uma: a primeira encolhe com o cosseno
## do corte e a segunda com o seno, que é quanto cada bola leva da tacada.
##
## Curtas de propósito. São **direções**, não trajetórias: no instante do contato
## as duas são exatas; depois da primeira tabela já não, e prometer isso seria
## prometer o que a régua não mede.
const OBJECT_HINT := 0.12
const CUE_HINT := 0.10
## A mira do outro é mais apagada que a de quem segura o aparelho.
const GUEST_FADE := 0.55

## A tacada do outro: segundos por radiano que o taco gira (entre um mínimo e um
## máximo), e quanto duram a puxada, a parada lá atrás e o empurrão.
const STRIKE_TURN := 0.4
const STRIKE_TURN_MIN := 0.18
const STRIKE_TURN_MAX := 0.8
const STRIKE_PULL := 0.34
const STRIKE_HOLD := 0.14
const STRIKE_PUSH := 0.07

## O tamanho de [method aim_state].
const AIM_SIZE := 9
## Uma pausa na mira de fora, em segundos, depois da qual ela começa de novo.
const AIM_PAUSE := 0.5

## O som de cada `EVENT_*` da fita, e a batida fraca demais para se ouvir, em
## unidades de mesa por segundo.
const EVENT_CUES := [Sound.Cue.CLACK, Sound.Cue.RAIL, Sound.Cue.POCKET]
const HUSH := 0.06

var state: MatchState = null:
	set(value):
		state = value
		# Fora de uma reprodução a mesa é o estado, e uma fita velha não pode mais
		# responder por ela — numa partida nova ela seria a mesa da anterior.
		if not _playing:
			_frames = []
			_frame_live = []
		_sync_balls(false)
		_sync_cue()
		_render()
		queue_redraw()

## O visual (`Cosmetics`) de quem tem a vez: o taco dele. Vazio é o de sempre.
var cue_look := {}:
	set(value):
		if value == cue_look:
			return
		cue_look = value
		_dress_cue()

## A mesa aceita mira. Falso na vez do outro e enquanto a tacada corre.
var enabled := false:
	set(value):
		var before := enabled
		enabled = value
		# Um `enabled` repetido no meio da vez (a cena atualiza nomes, por exemplo)
		# não mexe na mira que o jogador já ajustou, nem na que veio de fora.
		if value and (not before or _aim == Vector2.ZERO):
			_begin_turn()
		elif before and not value:
			_end_turn()
		_sync_cue()
		_render()
		queue_redraw()

## A vez é de outro, a máquina ou outro aparelho, e o taco dele está na mesa.
var watching := false:
	set(value):
		if value == watching:
			return
		watching = value
		if value:
			_begin_turn()
		elif not enabled:
			_end_turn()
		_sync_balls(false)
		_sync_cue()
		_render()
		queue_redraw()

## O que fazer agora, na plaquinha da madeira. Vazio esconde a placa.
var hint := "":
	set(value):
		hint = value
		queue_redraw()

## Só a mesa, sem os controles: a arte do cartão do jogo (`tests/card_art.gd`).
var bare := false

## A caçapa cantada para a 8, ou -1. Volta a -1 a cada vez.
var _called := -1

## Os retratos em reprodução, e onde ela está.
var _frames: Array[PackedFloat64Array] = []
var _frame_live: Array[PackedByteArray] = []
var _frame := 0.0
var _playing := false
## O que acontece nessa fita (`PoolRules.trace_events`), e até onde já soou.
var _events := PackedFloat64Array()
var _event_at := 0
## Quando a fita, ou a batida do outro, começou. A conta da tacada trava um quadro,
## e o tempo dela não pode sair da animação: no celular as bolas pulariam o começo.
var _since := 0.0

## Para onde o taco aponta, unitário, em coordenadas de mesa. Zero fora da vez.
var _aim := Vector2.ZERO
## Onde o taco bate na bola: `x` lado (direita positiva), `y` altura (em cima
## positiva), dentro do círculo de raio 1. Volta a zero depois de cada tacada.
var _spin := Vector2.ZERO
## Onde a branca na mão está. Só vira lance junto com a tacada.
var _hand_spot := Vector2.ZERO
## O que cada dedo na tela está fazendo: índice -> {role, at, far}. Os papéis são
## "aim", "wheel", "spin", "hand" e "cue".
var _fingers := {}
## O gesto do taco em curso, ou nulo.
var _stroke: CueStroke = null
## A puxada do taco do outro, de 0 a 1, e a batida dele em curso.
var _guest_pull := 0.0
var _strike: Tween = null
## A mira que chega de outro aparelho e o tempo (de lá) da última. Nula sem ela.
var _remote: LiveBuffer = null
var _remote_at := 0.0
## A força da última tacada, para a legenda da faixa, ou -1 antes da primeira.
var _last_power := -1.0
## O quanto a roda já girou, para os dentes dela andarem com o dedo.
var _wheel_turn := 0.0
## A placa balançando, de 1 a 0.
var _shake := 0.0:
	set(value):
		_shake = value
		queue_redraw()
## A bola escolhida para tacar, ou -1 para "a primeira que servir". Ver [method
## _shooter_ball].
var _shooter := -1
## Pixels por unidade de mesa, e onde a quina do pano cai na tela.
var _scale := 1.0
var _origin := Vector2.ZERO
## Pixels por unidade da régua dos controles, e a largura de cada faixa lateral.
var _k := 1.0
var _lane := 0.0
var _wheel := Rect2()
var _spin_center := Vector2.ZERO
var _spin_radius := 0.0
var _strip := Rect2()

## A luz da luminária caindo do meio para as pontas, por cima da mesa.
var _dusk := GradientTexture2D.new()

var _shine: Shine = null

var _viewport: SubViewport = null
var _camera: Camera3D = null
var _lamp: DirectionalLight3D = null
var _cue: Node3D = null
var _ball_mesh: Mesh = null
var _balls: Array[MeshInstance3D] = []
## Onde cada bola estava no último quadro desenhado, para o giro.
var _last_spots: Array[Vector2] = []
## Quedas em curso: bola -> {from: Vector3, to: Vector3, t: float}.
var _sinks := {}
var _materials := {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_dusk.gradient = Gradient.new()
	_dusk.gradient.offsets = PackedFloat32Array([0.35, 1.0])
	_dusk.gradient.colors = PackedColorArray([Color(0.03, 0.01, 0.05, 0.0), Color(0.03, 0.01, 0.05, 0.40)])
	_dusk.fill = GradientTexture2D.FILL_RADIAL
	_dusk.fill_from = Vector2(0.5, 0.5)
	_dusk.fill_to = Vector2(1.08, 0.5)
	_dusk.width = 256
	_dusk.height = 256
	_build_world()
	resized.connect(_on_resized)
	_on_resized()
	set_process(false)


## No celular o projeto não suaviza sombra, para o kart e o boliche correrem
## leves. A mesa é leve e tem a sombra do taco no meio da tela: ela suaviza, e
## devolve ao sair.
func _enter_tree() -> void:
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_HIGH)


func _exit_tree() -> void:
	RenderingServer.directional_soft_shadow_filter_set_quality(
		ProjectSettings.get_setting_with_override(
			"rendering/lights_and_shadows/directional_shadow/soft_shadow_filter_quality"
		)
	)


# --- a cena 3D ----------------------------------------------------------------


func _build_world() -> void:
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	_viewport.msaa_3d = Viewport.MSAA_4X
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_viewport)

	# O renderizador do celular soma a luz com sombra por cima da ambiente já
	# clareada: com as medidas do PC, a branca e a haste do taco viram branco puro.
	var phone := RenderingServer.get_current_rendering_method() == "gl_compatibility"
	var environment := Environment.new()
	environment.background_mode = Environment.BG_CLEAR_COLOR
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.62, 0.64, 0.70)
	environment.ambient_light_energy = 0.3 if phone else 0.55
	var world := WorldEnvironment.new()
	world.environment = environment
	_viewport.add_child(world)

	# A luminária de bar: uma luz quase a pino, para as sombras das bolas caírem
	# rentes a elas e não atravessarem a mesa.
	var lamp := DirectionalLight3D.new()
	lamp.rotation_degrees = Vector3(-72.0, 18.0, 0.0)
	lamp.light_energy = 0.5 if phone else 1.15
	lamp.light_color = Color(1.0, 0.96, 0.90)
	lamp.shadow_enabled = true
	lamp.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	lamp.directional_shadow_fade_start = 1.0
	_viewport.add_child(lamp)
	_lamp = lamp

	_camera = Camera3D.new()
	_camera.fov = FOV
	_camera.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	_viewport.add_child(_camera)

	_viewport.add_child(TABLE_SCENE.instantiate())

	var ball_source := BALL_SCENE.instantiate()
	var found := ball_source.find_children("*", "MeshInstance3D", true, false)
	_ball_mesh = (found[0] as MeshInstance3D).mesh
	ball_source.free()

	_cue = CUE_SCENE.instantiate()
	_cue.visible = false
	_viewport.add_child(_cue)
	_dress_cue()

	_shine = Shine.new()
	add_child(_shine)


## A câmera enquadra a mesa inteira no tamanho que o controle tiver, e a
## [SubViewport] renderiza na densidade de pixels da tela: no tamanho lógico, o
## 3D sairia borrado num celular de tela densa.
func _on_resized() -> void:
	if _viewport == null or size.x < 1.0 or size.y < 1.0:
		return
	var density := get_viewport().get_final_transform().get_scale().x if is_inside_tree() else 1.0
	_viewport.size = Vector2i((size * density).round())

	_layout()
	# A altura que põe `_scale` pixels em cada unidade, no plano do centro das bolas.
	var distance := size.y * 0.5 / _scale / tan(deg_to_rad(FOV * 0.5))
	_camera.position = Vector3(
		Rules.TABLE_WIDTH * 0.5, Rules.BALL_RADIUS + distance, Rules.TABLE_HEIGHT * 0.5
	)
	# O mapa de sombra cobre o que a câmera vê entre estas duas distâncias. Justo na
	# mesa, cada ponto dele fica do tamanho de um pixel; folgado, a sombra do taco
	# sai em degraus.
	_camera.near = maxf(0.05, distance - 0.4)
	_lamp.directional_shadow_max_distance = distance + 0.4
	_sync_balls(false)
	_sync_cue()
	_render()
	queue_redraw()


## Pede um quadro novo da mesa. Parada, ela não é redesenhada a cada quadro: a
## mesa de quem espera a vez do outro não gasta bateria.
##
## No navegador ela é redesenhada sempre: lá, com `UPDATE_ONCE`, a mesa e as bolas
## não apareciam até alguém tocar na tela.
func _render() -> void:
	if _viewport == null:
		return
	_shine.visible = enabled and _stroke == null and not bare
	var live := _playing or not _sinks.is_empty() or not _fingers.is_empty() or OS.has_feature("web")
	_viewport.render_target_update_mode = (
		SubViewport.UPDATE_ALWAYS if live else SubViewport.UPDATE_ONCE
	)


func _material_for(ball: int) -> StandardMaterial3D:
	var key := "cue"
	if not Rules.has_cue_ball(state):
		key = "g%d" % Rules.kind_of_ball(state, ball)
	elif ball != Rules.cue_ball(state):
		key = "n%d" % Rules.kind_of_ball(state, ball)
	if not _materials.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_texture = load("res://assets/pool/balls/ball_%s.png" % key)
		material.roughness = 0.12
		material.clearcoat_enabled = true
		material.clearcoat = 1.0
		_materials[key] = material
	return _materials[key]


## Põe cada bola onde a fita ou o estado mandam, e gira a bola pelo caminho que
## ela fez desde o quadro anterior.
##
## `roll` falso é um salto (estado novo, resincronização): a bola vai para o
## lugar sem girar, porque um salto não é um caminho rolado.
func _sync_balls(roll: bool) -> void:
	if state == null or _viewport == null:
		return
	var count := Rules.ball_count(state)
	while _balls.size() < count:
		var mesh := MeshInstance3D.new()
		mesh.mesh = _ball_mesh
		# Cada bola começa num giro diferente: alinhadas, as sete mostrariam o
		# número do mesmo jeito, e o triângulo pareceria um carimbo.
		mesh.basis = Basis.from_euler(Vector3(1.3, 0.7 * _balls.size(), 0.4 * _balls.size()))
		_viewport.add_child(mesh)
		_balls.append(mesh)
		_last_spots.append(Vector2.INF)
	while _balls.size() > count:
		_balls.pop_back().queue_free()
		_last_spots.pop_back()

	for ball in count:
		var node := _balls[ball]
		node.material_override = _material_for(ball)
		if _sinks.has(ball):
			continue
		var spot := _ball_spot(ball)
		var live := _ball_live(ball)
		if not live and roll and node.visible and _last_spots[ball] != Vector2.INF:
			_start_sink(ball, _last_spots[ball])
			continue
		node.visible = live
		if not live:
			_last_spots[ball] = Vector2.INF
			continue
		var moved := spot - _last_spots[ball]
		if roll and _last_spots[ball] != Vector2.INF and moved.length() > 0.00001:
			# Rolar sem escorregar: o eixo é o pano cruzado com o caminho, e o ângulo é
			# o caminho dividido pelo raio.
			var axis := Vector3(moved.y, 0.0, -moved.x).normalized()
			node.basis = (Basis(axis, moved.length() / Rules.BALL_RADIUS) * node.basis).orthonormalized()
		node.position = Vector3(spot.x, Rules.BALL_RADIUS, spot.y)
		_last_spots[ball] = spot


func _start_sink(ball: int, from: Vector2) -> void:
	_sinks[ball] = {
		"from": Vector3(from.x, Rules.BALL_RADIUS, from.y),
		"to": _hole_of(from),
		"t": 0.0,
	}
	_last_spots[ball] = Vector2.INF
	set_process(true)
	_render()


## O buraco desenhado mais perto de onde a bola foi capturada.
static func _hole_of(spot: Vector2) -> Vector3:
	var best := Vector2.ZERO
	for pocket: Vector2 in Rules.POCKETS:
		var outward := Vector2(
			-1.0 if pocket.x <= 0.0 else (1.0 if pocket.x >= Rules.TABLE_WIDTH else 0.0),
			-1.0 if pocket.y <= 0.0 else (1.0 if pocket.y >= Rules.TABLE_HEIGHT else 0.0),
		)
		var hole := pocket + outward.normalized() * CORNER_RECESS
		if outward.x == 0.0:
			hole = Vector2(pocket.x, (Rules.TABLE_HEIGHT if outward.y > 0.0 else 0.0) + outward.y * SIDE_RECESS)
		if best == Vector2.ZERO or spot.distance_to(hole) < spot.distance_to(best):
			best = hole
	return Vector3(best.x, Rules.BALL_RADIUS, best.y)


func _advance_sinks(delta: float) -> void:
	for ball: int in _sinks.keys():
		var sink: Dictionary = _sinks[ball]
		sink["t"] = minf(1.0, float(sink["t"]) + delta / SINK_TIME)
		var t: float = sink["t"]
		var node := _balls[ball]
		# Desliza até a boca na primeira metade, cai na segunda.
		var slide := minf(1.0, t * 2.0)
		var at: Vector3 = (sink["from"] as Vector3).lerp(sink["to"], slide)
		at.y -= maxf(0.0, t * 2.0 - 1.0) * SINK_DEPTH
		node.position = at
		if t >= 1.0:
			node.visible = false
			_sinks.erase(ball)


## Veste o taco com o da loja (`cue_look`): a haste, a junta, o antebraço e o
## cabo passam ao `cue_skin.gdshader`; a ponta e a virola ficam as do modelo.
## Sem item, volta aos materiais do `cue.glb`.
func _dress_cue() -> void:
	if _cue != null:
		dress_cue(_cue, cue_look)


## Veste um taco (o `cue.glb` instanciado) com o da loja. Também serve à folha
## dos tacos (`tests/cue_sheet.gd`).
static func dress_cue(cue: Node3D, look: Dictionary) -> void:
	var skin := Cosmetics.cue_skin(look)
	var material: ShaderMaterial = null
	if not skin.is_empty():
		material = ShaderMaterial.new()
		material.shader = CUE_SHADER
		material.set_shader_parameter("skin", skin["art"])
		material.set_shader_parameter("glow", skin["glow"])
	for mesh_instance: MeshInstance3D in cue.find_children("*", "MeshInstance3D", true, false):
		for i in mesh_instance.mesh.get_surface_count():
			var name := mesh_instance.mesh.surface_get_material(i).resource_name
			if name in ["shaft", "joint", "forearm", "grip"]:
				mesh_instance.set_surface_override_material(i, material)


## O taco 3D atrás da bola, durante a vez inteira de quem joga, recuado pela
## puxada.
func _sync_cue() -> void:
	if _cue == null:
		return
	_cue.visible = _cue_showing()
	if not _cue.visible:
		return
	var away := -_aim
	var gap := Rules.BALL_RADIUS + lerpf(CUE_PULL_MIN, CUE_PULL_MAX, _pulled())
	# O efeito leva a ponta para o lado escolhido na bola (à direita de quem taca,
	# com o y da mesa crescendo para baixo).
	var right := Vector2(-_aim.y, _aim.x)
	var tip := _ball_spot(_shooter_ball()) + away * gap + right * _spin.x * Rules.BALL_RADIUS * 0.7
	# Mais perto da câmera, o taco apareceria deslocado para fora: a conta traz a
	# ponta de volta para cima do ponto dela no plano das bolas.
	var eye := _camera.position
	var middle := Vector2(eye.x, eye.z)
	tip = middle + (tip - middle) * (eye.y - CUE_HEIGHT) / (eye.y - Rules.BALL_RADIUS)
	# O modelo deita em +X com a ponta na origem.
	_cue.basis = Basis(Vector3.UP, atan2(-away.y, away.x))
	_cue.position = Vector3(tip.x, CUE_HEIGHT, tip.y)


# --- reprodução ---------------------------------------------------------------


## Reproduz a tacada que a regra acabou de simular, com o som do que acontece nela.
func play(
	spots: Array[PackedFloat64Array], live: Array[PackedByteArray], events := PackedFloat64Array()
) -> void:
	watching = false
	_frames = spots
	_frame_live = live
	_events = events
	_event_at = 0
	_frame = 0.0
	_since = _now()
	_playing = not spots.is_empty()
	if _playing:
		_sync_balls(false)
	set_process(_playing)
	_render()
	queue_redraw()


## Toca o que já aconteceu na tela: de cada espécie, só a batida mais forte do
## quadro. O evento do passo `n` aparece no primeiro retrato tirado depois dele.
func _sound_events() -> void:
	var until := float(int(_frame) * Rules.TRACE_EVERY) if _playing else INF
	var loudest := [0.0, 0.0, 0.0]
	while _event_at < _events.size() and _events[_event_at] < until:
		var kind := int(_events[_event_at + 1])
		loudest[kind] = maxf(loudest[kind], _events[_event_at + 3])
		_event_at += Rules.EVENT_SIZE
	for kind in loudest.size():
		if loudest[kind] > HUSH:
			# A raiz aproxima as fracas das fortes: em proporção direta, um toque de
			# leve sumiria no alto-falante do celular.
			Sound.play(EVENT_CUES[kind], sqrt(minf(1.0, loudest[kind] / Rules.MAX_SPEED)))


## Segundos que faltam da tacada em curso. A cena espera por isto antes de
## resolver o que a tacada causou — ver o mesmo padrão no tabuleiro de xadrez.
func remaining_animation() -> float:
	if not _playing:
		return SINK_TIME if not _sinks.is_empty() else 0.0
	# A última bola a cair começa a queda no último retrato.
	return maxf(0.0, (float(_frames.size()) - _frame) / _playback_fps()) + SINK_TIME


func _playback_fps() -> float:
	# A fita foi amostrada a cada N passos de [constant PoolRules.STEP], então
	# reproduzi-la nesse mesmo ritmo devolve o tempo real da tacada. Reproduzir por
	# quadro da tela faria a mesma tacada durar diferente em cada aparelho.
	return 1.0 / (Rules.STEP * float(maxi(1, Rules.TRACE_EVERY)))


func _process(delta: float) -> void:
	delta = minf(delta, (_now() - _since) * Engine.time_scale)
	if _playing:
		_frame += delta * _playback_fps()
		if _frame >= float(_frames.size()) - 1.0:
			_frame = float(_frames.size()) - 1.0
			_playing = false
		_sync_balls(true)
		_sound_events()
	_advance_sinks(delta)
	var following := _follow_aim()
	if _strike != null:
		_strike.custom_step(delta)
	if not _playing and _sinks.is_empty() and not following and _strike == null:
		set_process(false)
	_render()
	queue_redraw()


# --- a vez --------------------------------------------------------------------


## A vez começa com o taco já mirando num alvo que faz sentido: quem joga corrige a
## partir dali em vez de começar do nada. A conta é a mesma em todo aparelho, e quem
## assiste parte da mesma mira.
func _begin_turn() -> void:
	_end_turn()
	_hand_spot = _first_hand_spot()
	_aim = _default_aim()


func _end_turn() -> void:
	_fingers.clear()
	_stroke = null
	_spin = Vector2.ZERO
	_aim = Vector2.ZERO
	_called = -1
	_guest_pull = 0.0
	_remote = null
	if _strike != null:
		_strike.kill()
		_strike = null
		_struck.emit()


## Quanto o taco está recuado, de 0 a 1.
func _pulled() -> float:
	return _stroke.pull / CueStroke.REACH if _stroke != null else _guest_pull


## A mira deste aparelho, para os outros a mostrarem ([method show_aim]): a bola
## que taca, a caçapa cantada, a direção, o efeito, a puxada e onde está a branca
## na mão.
func aim_state() -> PackedFloat32Array:
	return PackedFloat32Array([
		_shooter_ball(), _called, _aim.x, _aim.y, _spin.x, _spin.y, _pulled(), _hand_spot.x, _hand_spot.y,
	])


## A mira de quem joga em outro aparelho, no segundo `at` do relógio dele. A mesa
## a mostra entre duas amostras ([LiveBuffer]).
func show_aim(at: float, aim: PackedFloat32Array) -> void:
	if not watching or aim.size() != AIM_SIZE:
		return
	# Veio da rede: um número que não é número entortaria a câmera e o taco.
	for value in aim:
		if not is_finite(value):
			return
	if _remote == null or at - _remote_at > AIM_PAUSE:
		_remote = LiveBuffer.new()
	_remote_at = at
	_remote.push(at, aim, _now())
	set_process(true)


## Leva o taco ao ponto da mira de fora que a tela mostra agora. Falso quando não há
## mais o que seguir: parada a mira, a mesa também para de ser redesenhada.
func _follow_aim() -> bool:
	if _remote == null:
		return false
	var around := _remote.at(_now())
	var from: PackedFloat32Array = around[0]
	var to: PackedFloat32Array = around[1]
	var weight: float = around[2]
	_shooter = int(to[0])
	_called = clampi(int(to[1]), -1, Rules.POCKETS.size() - 1)
	_aim = Vector2(from[2], from[3]).lerp(Vector2(to[2], to[3]), weight).normalized()
	_spin = Vector2(from[4], from[5]).lerp(Vector2(to[4], to[5]), weight).limit_length(SPIN_EDGE)
	_guest_pull = clampf(lerpf(from[6], to[6], weight), 0.0, 1.0)
	if _placing():
		_hand_spot = Vector2(from[7], from[8]).lerp(Vector2(to[7], to[8]), weight).clamp(
			Vector2.ZERO, Vector2(Rules.TABLE_WIDTH, Rules.TABLE_HEIGHT)
		)
		_sync_balls(false)
	_sync_cue()
	return _remote.shown() < _remote_at


static func _now() -> float:
	return Time.get_ticks_usec() / 1000000.0


## O taco do outro, de onde ele está até o contato: aponta, puxa e empurra. Com a
## mira dele chegando ao vivo, quase tudo já foi visto, e só falta o empurrão. A
## mesa ainda é a de antes da tacada.
func strike(ball: int, direction: Vector2, power: float, spin: Vector2, pocket: int) -> void:
	watching = true
	_remote = null
	if ball != _shooter_ball() or _aim == Vector2.ZERO:
		_shooter = ball
		_aim = _default_aim()
	_called = pocket
	var aim := _aim
	var spun := _spin
	var turn := aim.angle_to(direction)
	# Parada: quem a anda é o `_process`, com o tempo descontado.
	_strike = create_tween()
	_strike.pause()
	if absf(turn) > 0.002:
		_strike.tween_method(
			func(t: float) -> void:
				_aim = aim.rotated(turn * t)
				_spin = spun.lerp(spin, t)
				_show_cue(),
			0.0, 1.0, clampf(absf(turn) * STRIKE_TURN, STRIKE_TURN_MIN, STRIKE_TURN_MAX)
		).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	var top := _guest_pull
	if top < 0.1:
		top = lerpf(0.3, 1.0, power)
		_strike.tween_method(_set_guest_pull, _guest_pull, top, STRIKE_PULL).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		_strike.tween_interval(STRIKE_HOLD)
	_strike.tween_method(_set_guest_pull, top, 0.0, STRIKE_PUSH).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	_strike.finished.connect(_struck.emit)
	_since = _now()
	set_process(true)
	await _struck


func _set_guest_pull(value: float) -> void:
	_guest_pull = value
	_show_cue()


func _show_cue() -> void:
	_sync_cue()
	_render()
	queue_redraw()


# --- gesto --------------------------------------------------------------------


## Só o toque: no PC ele chega emulado do mouse (`emulate_touch_from_mouse`), e o
## mouse emulado do toque é ignorado, senão cada dedo valeria por dois.
func _gui_input(event: InputEvent) -> void:
	var ms := Time.get_ticks_usec() / 1000.0
	if event is InputEventScreenTouch:
		if event.pressed:
			_press(event.index, event.position, ms)
		else:
			_release(event.index, event.position, event.canceled)
		accept_event()
	elif event is InputEventScreenDrag:
		_drag(event.index, event.position, ms)
		accept_event()


## O papel do dedo sai do lugar em que ele encostou, e vale até ele sair.
func _press(finger: int, at: Vector2, ms: float) -> void:
	if not enabled or state == null or _playing or _shooter_ball() < 0:
		return
	var role := ""
	if at.x > size.x - _lane:
		if at.y > _strip.position.y - 30.0 * _k and _stroke == null:
			role = "cue"
			_stroke = CueStroke.new(at.y / _k, ms)
	elif at.x < _lane:
		if at.distance_to(_spin_center) < _spin_radius + 18.0 * _k:
			role = "spin"
			_set_spin(at)
		elif _wheel.grow(24.0 * _k).has_point(at):
			role = "wheel"
	else:
		role = _press_table(at)
	if not role.is_empty():
		_fingers[finger] = {"role": role, "at": at, "far": 0.0}
	_sync_cue()
	_render()
	queue_redraw()


## Na mesa: cantar a caçapa, pegar a branca, escolher a bola ou mirar.
func _press_table(at: Vector2) -> String:
	if Rules.needs_call(state):
		var pocket := _pocket_under(at)
		if pocket >= 0:
			_called = pocket
			return ""
	if _placing():
		if _to_table(at).distance_to(_hand_spot) < Rules.BALL_RADIUS * 2.8:
			return "hand"
	elif not Rules.has_cue_ball(state):
		var picked := _ball_under(at)
		if picked >= 0 and picked != _shooter_ball():
			_shooter = picked
			_aim = _default_aim()
			return ""
	return "aim"


func _drag(finger: int, at: Vector2, ms: float) -> void:
	if not _fingers.has(finger):
		return
	var held: Dictionary = _fingers[finger]
	var before: Vector2 = held["at"]
	held["at"] = at
	held["far"] += before.distance_to(at)
	match held["role"]:
		"aim":
			# O taco gira pelo ângulo que o dedo andou em volta da bola: o dedo pode
			# ficar longe dela, e quanto mais longe, mais fina a mira.
			var cue := _cue_screen()
			if held["far"] > TAP_SLOP * _k and cue.distance_to(at) > Rules.BALL_RADIUS * _scale * 1.2:
				_aim = _aim.rotated((before - cue).angle_to(at - cue)).normalized()
		"wheel":
			var step := (at.y - before.y) / _k
			_wheel_turn += step
			_aim = _aim.rotated(step * FINE_RATE).normalized()
		"spin":
			_set_spin(at)
		"hand":
			_move_hand(_to_table(at))
		"cue":
			var power := _stroke.move(at.y / _k, ms)
			if power != CueStroke.WAITING:
				_end_stroke(finger, power)
				return
	_sync_cue()
	_render()
	queue_redraw()


func _release(finger: int, at: Vector2, canceled := false) -> void:
	if not _fingers.has(finger):
		return
	var held: Dictionary = _fingers[finger]
	if held["role"] == "cue":
		_end_stroke(finger, CueStroke.GAVE_UP if canceled else _stroke.lift())
		return
	_fingers.erase(finger)
	if held["role"] == "aim" and not canceled and held["far"] <= TAP_SLOP * _k:
		var toward := _to_table(at) - _ball_spot(_shooter_ball())
		if toward.length() > Rules.BALL_RADIUS * 1.5:
			_aim = toward.normalized()
	_sync_cue()
	_render()
	queue_redraw()


## O taco encostou na bola, ou o dedo desistiu (`power` negativo).
func _end_stroke(finger: int, power: float) -> void:
	_stroke = null
	_fingers.erase(finger)
	_sync_cue()
	_render()
	queue_redraw()
	if power < 0.0 or _aim == Vector2.ZERO:
		return
	if not Rules.needs_call(state) or _called >= 0:
		_last_power = power
	# Cópias locais: o primeiro a ouvir o sinal (a cena) fecha a mesa e zera a mira,
	# e quem ouvisse depois receberia o membro já zerado.
	var aim := _aim
	var spin := _spin
	var pocket := _called
	var spot := _hand_spot if _placing() else Vector2.INF
	shot_aimed.emit(_shooter_ball(), aim, power, spin, pocket, spot)


func _set_spin(at: Vector2) -> void:
	# O ponto anda só no miolo da bola desenhada; a tela cresce para baixo e a
	# altura para cima.
	var local := (at - _spin_center) / (_spin_radius * 0.8)
	_spin = Vector2(local.x, -local.y).limit_length(SPIN_EDGE)
	if _spin.length() < SPIN_DEAD:
		_spin = Vector2.ZERO


## A branca está na mão e é nesta vez que ela vai ser posta.
func _placing() -> bool:
	return (enabled or watching) and not _playing and state != null and Rules.ball_in_hand(state)


## Leva a branca atrás do dedo, presa ao pedaço da mesa em que ela pode ficar. Em
## cima de outra bola ela não vai: fica no último lugar que valia.
func _move_hand(spot: Vector2) -> void:
	var edge := Rules.BALL_RADIUS
	var right := Rules.TABLE_WIDTH - edge
	if int(state.meta.get(Rules.HAND, 0)) == Rules.HAND_KITCHEN:
		right = Rules.HEAD_STRING
	# Arredondada como o lance que vai sair: a mira é feita de onde a bola vai estar.
	var wanted := Rules.spot_of(Rules.placement(
		spot.clamp(Vector2(edge, edge), Vector2(right, Rules.TABLE_HEIGHT - edge))
	))
	if Rules.can_place(state, wanted):
		_hand_spot = wanted
		_sync_balls(false)


## Onde a branca na mão começa: onde ela parou, se ali puder ficar.
func _first_hand_spot() -> Vector2:
	if state == null or not Rules.ball_in_hand(state):
		return Vector2.ZERO
	var here := Rules.position_of(state, Rules.cue_ball(state))
	return here if Rules.can_place(state, here) else Rules.hand_candidates(state)[0]


## Balança a placa: o que ela pede ainda não foi feito.
func shake() -> void:
	_shake = 1.0
	create_tween().tween_property(self, "_shake", 0.0, 0.5)


## A caçapa desenhada debaixo do dedo, ou -1. O alvo é generoso (o buraco recuado
## e um pouco em volta): é um toque de escolha, não de precisão.
func _pocket_under(at: Vector2) -> int:
	for index in Rules.POCKETS.size():
		if at.distance_to(_hole_screen(index)) <= Rules.POCKET_RADIUS * _scale * 2.0:
			return index
	return -1


func _hole_screen(pocket: int) -> Vector2:
	var hole := _hole_of(Rules.POCKETS[pocket])
	return _to_screen(Vector2(hole.x, hole.z))


## Para onde o taco aponta quando a vez começa: a bola legal mais perto (a do
## adversário no mata-mata, a do grupo na Bola 8). Sem alvo nenhum, para a direita.
func _default_aim() -> Vector2:
	if state == null or _shooter_ball() < 0:
		return Vector2.ZERO
	var from := _ball_spot(_shooter_ball())
	var best := Vector2.RIGHT
	var closest := INF
	var targets := Rules.legal_targets(state, Rules.turn_of(state))
	for ball in targets:
		if ball == _shooter_ball() or not _ball_live(ball):
			continue
		var toward := _ball_spot(ball) - from
		if toward.length() > 0.0001 and toward.length() < closest:
			closest = toward.length()
			best = toward.normalized()
	return best


## O taco aparece na vez de quem joga, atrás da bola, e não durante a tacada.
func _cue_showing() -> bool:
	return (
		(enabled or watching) and not _playing and state != null and _aim != Vector2.ZERO
		and _shooter_ball() >= 0
	)


## A bola tacável sob o dedo, ou -1.
##
## O alvo é maior que a bola — um dedo tem uns oito milímetros e uma bola
## desenhada tem menos que isso num celular. Sem a folga, escolher com qual bola
## tacar viraria um teste de pontaria antes do teste de pontaria.
func _ball_under(at: Vector2) -> int:
	var spot := _to_table(at)
	var reach := Rules.BALL_RADIUS * 2.6
	var best := -1
	var closest := reach
	var seat := Rules.turn_of(state)
	for ball in Rules.ball_count(state):
		if not Rules.can_shoot_with(state, seat, ball):
			continue
		var apart := spot.distance_to(_ball_spot(ball))
		if apart <= closest:
			closest = apart
			best = ball
	return best


## Com qual bola se taca agora.
##
## A escolhida, quando ela ainda está na mesa e ainda é de quem joga; senão a
## primeira tacável. O segundo caso não é conveniência: a bola escolhida pode ter
## **caído na tacada anterior**, e uma tela que guardasse o índice dela apontaria
## o taco para um buraco.
func _shooter_ball() -> int:
	if state == null:
		return -1
	var seat := Rules.turn_of(state)
	if _shooter >= 0 and Rules.can_shoot_with(state, seat, _shooter):
		return _shooter
	var mine := Rules.shootable(state)
	return mine[0] if not mine.is_empty() else -1


# --- geometria ----------------------------------------------------------------


## Onde fica cada coisa: a mesa no meio, com respiro em volta, e uma faixa de controles
## de cada lado. A câmera olha reto para baixo e é posta na altura que dá esta
## mesma escala, então a conta tela↔mesa é um tamanho e um deslocamento.
func _layout() -> void:
	_k = size.y / STAGE
	var wide := size.x / _k
	var unit := minf(
		(STAGE - TABLE_GAP) / (Rules.TABLE_HEIGHT + FRAME * 2.0),
		(wide - LANES_MIN) / (Rules.TABLE_WIDTH + FRAME * 2.0)
	)
	_scale = maxf(1.0, unit * ZOOM * _k)
	_origin = size * 0.5 - Vector2(Rules.TABLE_WIDTH, Rules.TABLE_HEIGHT) * 0.5 * _scale
	_lane = maxf(0.0, _origin.x - FRAME * _scale)
	# Os controles acompanham a largura da faixa, sem passar da altura que têm.
	var u := clampf(_lane / _k / 137.0, 0.86, 1.04)
	var left := _lane * 0.5 / _k
	var right := wide - left
	_wheel = _box(left - 34.0 * u, 366.0, 68.0 * u, 164.0)
	_spin_center = Vector2(left, 628.0) * _k
	_spin_radius = 52.0 * u * _k
	_strip = _box(right - 46.0 * u, 384.0, 92.0 * u, 324.0)
	_shine.position = Vector2(_strip.get_center().x - 5.5 * _k, _strip.position.y + 85.0 * _k)
	_shine.size = Vector2(11.0 * _k, _strip.end.y - 4.0 * _k - _shine.position.y)


func _box(x: float, y: float, w: float, h: float) -> Rect2:
	return Rect2(Vector2(x, y) * _k, Vector2(w, h) * _k)


## Pixels por unidade de mesa: a cena põe o balcão em volta nesta medida.
func unit() -> float:
	return _scale


## A faixa de um lado (0 esquerda, 1 direita), de `top` até `bottom` na régua dos
## controles: é onde a cena põe os botões e os jogadores.
func lane_rect(side: int, top: float, bottom: float) -> Rect2:
	return Rect2(
		Vector2(size.x - _lane if side == 1 else 0.0, top * _k), Vector2(_lane, (bottom - top) * _k)
	)


func _to_screen(spot: Vector2) -> Vector2:
	return _origin + spot * _scale


func _to_table(at: Vector2) -> Vector2:
	return (at - _origin) / _scale


## Onde a bola que taca está na tela. Não é "a bola 0": no mata-mata ela é a
## escolhida, e muda a cada vez.
func _cue_screen() -> Vector2:
	return _to_screen(_ball_spot(_shooter_ball()))


## Onde a bola está **agora na tela**: o retrato em reprodução quando há um, o
## estado quando não há.
func _ball_spot(ball: int) -> Vector2:
	if _placing() and ball == Rules.cue_ball(state):
		return _hand_spot
	if _frames.is_empty():
		return Rules.position_of(state, ball)
	var frame: PackedFloat64Array = _frames[mini(int(_frame), _frames.size() - 1)]
	return Vector2(frame[ball * 2], frame[ball * 2 + 1])


func _ball_live(ball: int) -> bool:
	if _frame_live.is_empty():
		return Rules.is_live(state, ball)
	var frame: PackedByteArray = _frame_live[mini(int(_frame), _frame_live.size() - 1)]
	return frame[ball] != 0


# --- desenho ------------------------------------------------------------------


func _draw() -> void:
	if _viewport != null:
		draw_texture_rect(_viewport.get_texture(), Rect2(Vector2.ZERO, size), false)
	if state == null or bare:
		return
	draw_texture_rect(_dusk, Rect2(Vector2.ZERO, size), false)
	# A mira corre por cima das bolas: ela é informação, não objeto. O taco é 3D
	# e mora na cena.
	_draw_kitchen()
	_draw_calls()
	_draw_aim()
	_draw_rings()
	_draw_plate()
	# O taco passa por baixo das faixas: escurecido, não disputa com os controles.
	for side in 2:
		var lane := lane_rect(side, 0.0, STAGE)
		# Até a borda do vidro: a câmera do celular afasta a mesa, não o balcão.
		lane = lane.grow_side(SIDE_LEFT if side == 0 else SIDE_RIGHT, 400.0)
		draw_rect(lane, Color(AppTheme.BACKGROUND, 0.26))
	_draw_wheel()
	_draw_spin_ball()
	_draw_strip()


## Um texto centrado em `at`, com o tamanho na régua dos controles.
func _word(text: String, at: Vector2, body: float, tint: Color, weight := 800) -> void:
	var font := AppTheme.font(weight)
	var points := maxi(8, int(roundf(body * _k)))
	var wide := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x
	var baseline := (font.get_ascent(points) - font.get_descent(points)) * 0.5
	draw_string(font, at + Vector2(-wide * 0.5, baseline), text, HORIZONTAL_ALIGNMENT_LEFT, -1, points, tint)


## Os controles esperam a vez apagados, no mesmo lugar.
func _ink(tint: Color) -> Color:
	return tint if enabled else Color(tint, tint.a * 0.38)


## Na quebra, a área de trás da linha de cabeceira, que é onde a branca pode ficar.
func _draw_kitchen() -> void:
	if not _placing() or int(state.meta.get(Rules.HAND, 0)) != Rules.HAND_KITCHEN:
		return
	draw_rect(
		Rect2(_to_screen(Vector2.ZERO), Vector2(Rules.HEAD_STRING, Rules.TABLE_HEIGHT) * _scale),
		Color(AppTheme.ACCENT, 0.1)
	)


## Na 8, as caçapas viram alvos de toque: um anel em cada uma, e a 8 desenhada na
## cantada. Na vez do outro, só a que ele cantou.
func _draw_calls() -> void:
	if not (enabled or watching) or _playing or not Rules.needs_call(state):
		return
	var radius := Rules.POCKET_RADIUS * _scale
	for index in Rules.POCKETS.size():
		var at := _hole_screen(index)
		if index == _called:
			draw_arc(at, radius + 3.0 * _k, 0.0, TAU, 40, AppTheme.ACCENT, 9.0 * _k, true)
			PoolBall.draw_number(self, at, radius * 0.52, Rules.EIGHT)
		elif enabled:
			draw_arc(at, radius + 5.0 * _k, 0.0, TAU, 40, Color(AppTheme.ACCENT, 0.5), 5.0 * _k, true)


## Quem pode ser tocado: as bolas com que se pode tacar no mata-mata, com a
## escolhida mais forte, e a branca que está na mão. Na vez do outro, só a bola com
## que ele vai tacar.
func _draw_rings() -> void:
	if not (enabled or watching) or _playing:
		return
	var radius := Rules.BALL_RADIUS * _scale
	if enabled and _placing():
		var at := _to_screen(_hand_spot)
		for step in 12:
			var from := TAU * step / 12.0
			draw_arc(at, radius * 1.9, from, from + TAU / 24.0, 6, AppTheme.ACCENT, 3.0 * _k, true)
	if Rules.has_cue_ball(state):
		return
	var shooter := _shooter_ball()
	for ball in Rules.shootable(state):
		var chosen := ball == shooter
		if not (chosen or enabled):
			continue
		draw_arc(
			_to_screen(_ball_spot(ball)), radius * 1.45, 0.0, TAU, 32,
			Color(AppTheme.ACCENT, _fade() if chosen else 0.4), (5.0 if chosen else 3.0) * _k, true
		)


## A plaquinha de latão na madeira de cima, com o que fazer agora.
func _draw_plate() -> void:
	var text := hint
	if enabled and _called >= 0:
		text = "Agora derrube a 8 na caçapa cantada"
	if text.is_empty():
		return
	var rail := FRAME - Rules.CUSHION_DEPTH
	var body := clampf(_scale / _k * 0.036, 17.0, 21.0)
	var points := maxi(8, int(roundf(body * _k)))
	var wide := AppTheme.font(800).get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x
	var tall := rail * _scale - 4.0 * _k
	var center := _to_screen(Vector2(0.5, -FRAME + rail * 0.5))
	center.x += sin(_shake * 25.0) * 8.0 * _shake * _k
	var frame := Rect2(center - Vector2(wide * 0.5 + 18.0 * _k, tall * 0.5), Vector2(wide + 36.0 * _k, tall))
	draw_style_box(AppTheme.box(Color("eec173") if enabled else Color("3f221a"), int(8.0 * _k)), frame)
	_word(text, center, body, Color("33160a") if enabled else Color("f3e0c2"))


## A roda da mira fina: os dentes andam com o dedo, como num botão de cofre.
func _draw_wheel() -> void:
	var center := _wheel.get_center()
	_word("Mira fina", Vector2(center.x, _wheel.position.y - 16.0 * _k), 20.0, _ink(AppTheme.TEXT_DIM))
	draw_style_box(AppTheme.box(_ink(Color(0.03, 0.016, 0.07, 0.62)), int(20.0 * _k)), _wheel)
	var half := _wheel.size.y * 0.5 - 6.0 * _k
	for tooth in 14:
		var turn := (fposmod(_wheel_turn / 12.0 + tooth, 14.0) / 14.0 - 0.5) * PI
		var facing := cos(turn)
		var inset := (12.0 + (1.0 - facing) * 8.0) * _k
		var thick := maxf(1.0, 4.0 * facing * _k)
		draw_rect(
			Rect2(_wheel.position.x + inset, center.y + sin(turn) * half - thick * 0.5, _wheel.size.x - inset * 2.0, thick),
			_ink(Color(AppTheme.TEXT, 0.15 + 0.6 * facing))
		)
	var edge := Vector2(_wheel.position.x, center.y)
	draw_colored_polygon(
		PackedVector2Array([edge + Vector2(-8, -9) * _k, edge + Vector2(5, 0) * _k, edge + Vector2(-8, 9) * _k]),
		_ink(AppTheme.ACCENT)
	)


## A bola branca do efeito: arrasta-se o ponto direto nela.
func _draw_spin_ball() -> void:
	_word("Efeito", _spin_center - Vector2(0.0, _spin_radius + 16.0 * _k), 20.0, _ink(AppTheme.TEXT_DIM))
	_draw_cue_face(_spin_center, _spin_radius, 9.0 * _k)
	var ink := _ink(Color(0.08, 0.05, 0.16, 0.2))
	draw_line(_spin_center - Vector2(_spin_radius, 0), _spin_center + Vector2(_spin_radius, 0), ink, 2.0 * _k)
	draw_line(_spin_center - Vector2(0, _spin_radius), _spin_center + Vector2(0, _spin_radius), ink, 2.0 * _k)


## A branca vista de quem taca, com o ponto de onde o taco vai bater.
func _draw_cue_face(center: Vector2, radius: float, dot: float) -> void:
	draw_circle(center, radius, _ink(Color("cfc6cf")), true, -1.0, true)
	draw_circle(center - Vector2(radius, radius) * 0.05, radius * 0.92, _ink(PoolBall.IVORY), true, -1.0, true)
	draw_circle(center + Vector2(_spin.x, -_spin.y) * radius * 0.8, dot, _ink(AppTheme.DANGER), true, -1.0, true)


## A faixa do taco: a branca em cima, o taco embaixo, e as marcas de quanto a
## puxada deixa de força.
func _draw_strip() -> void:
	var center := _strip.get_center().x
	var lines: Array = ["Puxe e", "empurre"]
	if _stroke != null:
		lines = ["Empurre!" if _stroke.armed() else "Puxe"]
	elif _last_power >= 0.0:
		lines = ["Força %d%%" % roundi(_last_power * 100.0)]
	for line in lines.size():
		_word(
			lines[line], Vector2(center, _strip.position.y - (16.0 + (lines.size() - 1 - line) * 22.0) * _k), 20.0,
			_ink(AppTheme.ACCENT if _stroke != null else AppTheme.TEXT_DIM)
		)
	var ready := enabled and _stroke == null
	draw_style_box(
		AppTheme.box(
			_ink(Color(0.03, 0.016, 0.07, 0.7)), int(24.0 * _k), AppTheme.ACCENT, maxi(1, int(3.0 * _k)) if ready else 0
		),
		_strip
	)
	var pulled := _stroke.pull if _stroke != null else 0.0
	var ball := Vector2(center, _strip.position.y + 38.0 * _k)
	if pulled > 0.0:
		draw_rect(
			Rect2(_strip.position.x, ball.y + 34.0 * _k, _strip.size.x, pulled * _k), Color(AppTheme.ACCENT, 0.16)
		)
	for mark in range(1, 5):
		var y := ball.y + (36.0 + CueStroke.REACH * mark / 4.0) * _k
		var lit := pulled >= CueStroke.REACH * (mark / 4.0 - 0.02)
		for x: float in [_strip.position.x + 6.0 * _k, _strip.end.x - 18.0 * _k]:
			draw_rect(Rect2(x, y - 1.5 * _k, 12.0 * _k, 3.0 * _k), _ink(AppTheme.ACCENT if lit else Color(AppTheme.TEXT, 0.28)))
	_draw_cue_face(ball, 26.0 * _k, 5.0 * _k)
	# O taco em pé, cortado no fim da faixa: giz, virola e haste.
	var top := ball.y + (31.0 + pulled) * _k
	var bottom := _strip.end.y - 4.0 * _k
	for part: Array in [[0.0, 5.0, Color("4b7fb5")], [5.0, 16.0, AppTheme.PAPER], [16.0, 400.0, Color("d9a662")]]:
		var from := top + float(part[0]) * _k
		var to := minf(bottom, top + float(part[1]) * _k)
		if to <= from:
			continue
		var near := lerpf(5.5, 10.0, (from - top) / (290.0 * _k)) * _k
		var far := lerpf(5.5, 10.0, (to - top) / (290.0 * _k)) * _k
		draw_colored_polygon(
			PackedVector2Array([
				Vector2(center - near, from), Vector2(center + near, from), Vector2(center + far, to), Vector2(center - far, to),
			]),
			_ink(part[2])
		)
		# No celular a tela não tem MSAA, e a lateral quase em pé sairia em degraus:
		# uma beirada que some em um pixel.
		var solid := _ink(part[2])
		var clear := Color(solid, 0.0)
		for side: float in [-1.0, 1.0]:
			draw_polygon(
				PackedVector2Array([
					Vector2(center + side * near, from), Vector2(center + side * (near + _k), from),
					Vector2(center + side * (far + _k), to), Vector2(center + side * far, to),
				]),
				PackedColorArray([solid, clear, clear, solid])
			)


## A linha de mira, e ela para onde a bola vai parar: na primeira bola do caminho,
## com a bola fantasma no ponto de contato, ou na tabela. Sem essa parada, ela
## prometeria uma trajetória que não existe — o pior tipo de ajuda, a que mente.
func _draw_aim() -> void:
	if not _cue_showing():
		return
	var cue := _ball_spot(_shooter_ball())
	var impact := _impact(_aim)
	var hit: int = impact["ball"]
	var reach := _cushion_reach(_aim)
	if hit >= 0 and float(impact["stop"]) <= reach:
		reach = impact["stop"]
	else:
		hit = -1
	var ghost := cue + _aim * reach
	var edge := _aim * Rules.BALL_RADIUS
	_line(cue + edge, ghost - (edge if hit >= 0 else Vector2.ZERO), Color(1, 1, 1, 0.85), 3.0)
	if hit < 0:
		return
	var at := _to_screen(ghost)
	var radius := Rules.BALL_RADIUS * _scale
	draw_arc(at, radius, 0.0, TAU, 32, Color(1, 1, 1, 0.9 * _fade()), 2.5 * _k, true)

	# A bola parada sai pela **linha dos centros** no instante do contato, e a que
	# bateu, pelo que sobrou: a tangente e um resto da batida. É só o que dá para
	# prometer sem mentir, e por isso as duas linhas são curtas.
	var target := _ball_spot(hit)
	var normal := (target - ghost).normalized()
	var cosine := normal.dot(_aim)
	var legal := hit in Rules.legal_targets(state, Rules.turn_of(state))
	# A cor da bola diz **qual** vai; a escura clareia, senão some no pano.
	var tint := Rules.color_of_ball(state, hit)
	if tint.get_luminance() < 0.2:
		tint = tint.lerp(AppTheme.TEXT, 0.75)
	if not legal:
		tint = AppTheme.DANGER
	var span := minf(OBJECT_HINT * cosine, _cushion_reach_from(target, normal))
	if span > 0.03:
		var from := target + normal * Rules.BALL_RADIUS
		_line(from, from + normal * span, Color(1, 1, 1, 0.92), 8.0)
		_line(from, from + normal * span, tint, 4.5)
	if not legal:
		var arm := radius * 0.44
		for way: Vector2 in [Vector2(arm, arm), Vector2(arm, -arm)]:
			draw_line(at - way, at + way, Color(AppTheme.DANGER, _fade()), 5.0 * _k, true)
	var after := (_aim - normal * cosine * Rules.BALL_KEEP).normalized()
	var trail := minf(CUE_HINT * sqrt(maxf(0.0, 1.0 - cosine * cosine)), _cushion_reach_from(ghost, after))
	if trail > 0.025:
		_line(ghost + after * Rules.BALL_RADIUS, ghost + after * (Rules.BALL_RADIUS + trail), Color(1, 1, 1, 0.9), 4.0)


## Uma linha da mira entre dois pontos da mesa, com a grossura na régua dos controles.
func _line(from: Vector2, to: Vector2, tint: Color, thick: float) -> void:
	draw_line(_to_screen(from), _to_screen(to), Color(tint, tint.a * _fade()), maxf(1.5, thick * _k), true)


func _fade() -> float:
	return 1.0 if enabled else GUEST_FADE


## Distância da branca até a tabela, na direção mirada. Em unidades de mesa.
func _cushion_reach(direction: Vector2) -> float:
	return _cushion_reach_from(_ball_spot(_shooter_ball()), direction)


## O mesmo, a partir de um ponto qualquer. A linha da bola atingida também para na
## tabela: ela é curta, mas com a bola já encostada na borda ela sairia do pano.
func _cushion_reach_from(spot: Vector2, direction: Vector2) -> float:
	var aim := direction.normalized()
	var reach := Rules.TABLE_WIDTH + Rules.TABLE_HEIGHT
	var edge := Rules.BALL_RADIUS
	if aim.x > 0.0001:
		reach = minf(reach, (Rules.TABLE_WIDTH - edge - spot.x) / aim.x)
	elif aim.x < -0.0001:
		reach = minf(reach, (edge - spot.x) / aim.x)
	if aim.y > 0.0001:
		reach = minf(reach, (Rules.TABLE_HEIGHT - edge - spot.y) / aim.y)
	elif aim.y < -0.0001:
		reach = minf(reach, (edge - spot.y) / aim.y)
	return maxf(0.0, reach)


## A primeira bola no caminho da branca e **onde a branca encosta nela**, em
## unidades de mesa. `ball` é -1 com o caminho livre.
##
## O recuo não é "dois raios": é o cateto que falta.
##
## A branca para quando os dois centros ficam a duas bolas de distância, e no
## triângulo formado pela linha de mira, pela perpendicular até o centro da outra
## bola e pela linha dos centros, isso é Pitágoras — `sqrt((2r)² - lateral²)`.
## Subtrair `2r` direto só acerta na batida frontal, e é justamente na batida de
## raspão que o erro fica grande: a bola fantasma aparecia depois do ponto de
## contato, e a linha de saída — que sai da **linha dos centros** — apontava para
## o lado errado.
func _impact(direction: Vector2) -> Dictionary:
	var shooter := _shooter_ball()
	var cue := _ball_spot(shooter)
	var aim := direction.normalized()
	var touch := Rules.BALL_RADIUS * 2.0
	var best := -1.0
	var hit := -1
	for ball in Rules.ball_count(state):
		if ball == shooter or not _ball_live(ball):
			continue
		var to_ball := _ball_spot(ball) - cue
		var along := to_ball.dot(aim)
		if along <= 0.0:
			continue
		var lateral := (to_ball - aim * along).length()
		if lateral > touch:
			continue
		var stop := along - sqrt(maxf(0.0, touch * touch - lateral * lateral))
		if stop < 0.0:
			continue
		if best < 0.0 or stop < best:
			best = stop
			hit = ball
	return {"ball": hit, "stop": best}


## O brilho que desce pelo taco da faixa enquanto ela espera o dedo: é o convite
## para puxar. Um nó à parte, para a mesa não ser redesenhada por causa dele.
class Shine extends Control:
	const EVERY := 2.4
	const TRAVEL := 0.9

	var _time := 0.0

	func _init() -> void:
		mouse_filter = MOUSE_FILTER_IGNORE

	func _process(delta: float) -> void:
		var before := _time
		_time = fmod(_time + delta, EVERY)
		if is_visible_in_tree() and minf(before, _time) < TRAVEL:
			queue_redraw()

	func _draw() -> void:
		if _time >= TRAVEL:
			return
		var tall := size.y * 0.22
		var y := lerpf(-tall, size.y, _time / TRAVEL)
		for half in 2:
			var from := clampf(y + tall * 0.5 * half, 0.0, size.y)
			var to := clampf(y + tall * 0.5 * (half + 1), 0.0, size.y)
			var clear := Color(1, 1, 1, 0.0)
			var lit := Color(1, 1, 1, 0.55)
			var first := clear if half == 0 else lit
			var last := lit if half == 0 else clear
			draw_polygon(
				PackedVector2Array([Vector2(0.0, from), Vector2(size.x, from), Vector2(size.x, to), Vector2(0.0, to)]),
				PackedColorArray([first, first, last, last])
			)
