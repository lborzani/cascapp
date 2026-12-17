class_name MonopolyToken

## As seis peças de Metrópole: chapéu, carro, avião, bola, barco e bota.
##
## Uma por assento, e a cor **continua** sendo a do jogador. As duas coisas
## juntas, e não uma ou outra: a cor é o que liga a peça à faixa da coluna da
## esquerda, e a forma é o que se reconhece de relance num tabuleiro com seis
## peças espalhadas — a cor sozinha falha em quem não distingue vermelho de
## verde, e a forma sozinha obrigaria a decorar qual é a sua.
##
## ## Primitivas, e não malhas importadas
##
## Cada peça é meia dúzia de caixas, cilindros e prismas. É a mesma decisão do
## peão que estas substituem, e ela se sustenta melhor aqui: o estilo é de
## **brinquedo de plástico**, que é exatamente o que primitivas produzem sem
## esforço, e o que se lê a 42° de inclinação é a silhueta, não o detalhe.
##
## As seis silhuetas foram escolhidas para **não se confundirem vistas de cima**:
## disco com aba (chapéu), retângulo com rodas (carro), cruz (avião), esfera
## (bola), casco com vela triangular (barco) e um "L" deitado (bota).
##
## Uma malha importada custaria o arquivo no repositório, a licença a conferir, a
## escala e a orientação a acertar peça por peça, e o tingimento por jogador —
## que numa malha pronta é sobrescrever o material dela e torcer para o mapa de
## UV não depender da cor. Seis silhuetas é o que este jogo precisa, e é o que
## cabe em código.
##
## ## A peça aponta para onde se anda
##
## `tile_along` é a direção em que os índices crescem, que é a direção da
## caminhada. Todas as peças são modeladas com a frente em **-Z** e giradas por
## quem as posiciona, então o carro anda de frente e o avião voa para onde vai —
## o anel passa a ter sentido em vez de ser uma coleção de objetos parados.
##
## ## O cache é estático de propósito
##
## Malha e material aqui são constantes do jogo: a mesma caixa de roda serve às
## quatro rodas dos seis carros de todas as partidas da sessão. Guardá-los num
## dicionário estático é o que permite ao renderizador agrupar as instâncias, e
## o que sobra vivo entre partidas são algumas dezenas de recursos minúsculos.

enum Kind { HAT, CAR, PLANE, BALL, BOAT, BOOT, CROWN, ROCKET, CAT, DINO, GUITAR, DIE, STAR, TREE }

## As formas da loja (`Cosmetics`, encaixe `token`), pelo `shape` do item. Quem
## escolhe uma joga com ela em vez da forma do assento; a cor continua a dele.
const SHAPES := {
	"crown": Kind.CROWN, "rocket": Kind.ROCKET, "cat": Kind.CAT, "dino": Kind.DINO,
	"guitar": Kind.GUITAR, "die": Kind.DIE, "star": Kind.STAR,
	"tree": Kind.TREE,
}
## A Pioneira tem cores próprias, as do conjunto dos testadores; só a base fica na
## cor do assento, que é o que liga a peça a quem joga.
const PIONEER_GOLD := Color("ffd25a")
const PIONEER_MINT := Color("3dffd0")
const PIONEER_VIOLET := Color("a66bff")

## Ordem de distribuição pelos assentos. Chapéu e carro primeiro porque são as
## duas mais reconhecíveis, e mesa de dois é o caso mais comum depois do de
## quatro.
const ORDER := [Kind.HAT, Kind.CAR, Kind.PLANE, Kind.BALL, Kind.BOAT, Kind.BOOT]

## Raio do pedestal comum. Casa com o espaçamento de peões do tabuleiro: quatro
## peças ainda cabem lado a lado numa casa de borda sem encostar.
const BASE_RADIUS := 0.17
const BASE_HEIGHT := 0.028

## Escala geral, aplicada na raiz da peça.
##
## As medidas de baixo foram desenhadas em proporção umas às outras — a roda cabe
## sob a carroceria, a vela cabe no mastro — e mexer nelas uma a uma para a peça
## crescer é a forma de quebrar todas as proporções de uma vez. Um número na raiz
## cresce o conjunto inteiro.
##
## Um e pouco porque a câmera de jogo fica **perto**: no enquadramento de
## tabuleiro inteiro as peças em tamanho de escritura sumiriam, mas esse
## enquadramento não é o que se joga.
const SCALE := 1.16


## Diâmetro que a peça ocupa na casa, já com a escala.
##
## É o que o tabuleiro usa para espaçar duas peças na mesma casa. Público porque
## esse número **é** o tamanho da peça, e deixá-lo do outro lado seria uma
## constante de espaçamento que se esquece de acompanhar quando a peça cresce.
static func footprint() -> float:
	return BASE_RADIUS * SCALE * 2.0

## Malhas e materiais, compartilhados por todas as instâncias e todas as
## partidas. Ver o cabeçalho.
static var _meshes := {}
static var _materials := {}


static func kind_for(player: int) -> int:
	return ORDER[player % ORDER.size()]


## A peça deste assento, montada e tingida, apoiada em y = 0 e apontando para -Z.
## `shape` é a forma da loja (`SHAPES`); vazia ou desconhecida, a do assento.
static func build(player: int, tint: Color, shape := "") -> Node3D:
	var node := Node3D.new()
	node.scale = Vector3.ONE * SCALE
	node.add_child(_disc("base", BASE_RADIUS, BASE_RADIUS * 1.02, BASE_HEIGHT, tint.darkened(0.30)))

	match SHAPES.get(shape, kind_for(player)):
		Kind.CROWN:
			_build_crown(node, tint)
		Kind.ROCKET:
			_build_rocket(node, tint)
		Kind.CAT:
			_build_cat(node, tint)
		Kind.DINO:
			_build_dino(node, tint)
		Kind.GUITAR:
			_build_guitar(node, tint)
		Kind.DIE:
			_build_die(node, tint)
		Kind.STAR:
			_build_star(node)
		Kind.TREE:
			_build_tree(node, tint)
		Kind.HAT:
			_build_hat(node, tint)
		Kind.CAR:
			_build_car(node, tint)
		Kind.PLANE:
			_build_plane(node, tint)
		Kind.BALL:
			_build_ball(node, tint)
		Kind.BOAT:
			_build_boat(node, tint)
		Kind.BOOT:
			_build_boot(node, tint)
	return node


# --- as seis ------------------------------------------------------------------


## Aba larga e copa alta. A aba é o que se vê de cima e a copa é o que se vê de
## lado, então ela sobrevive aos dois ângulos que a câmera usa.
static func _build_hat(node: Node3D, tint: Color) -> void:
	node.add_child(_disc("hat_brim", 0.165, 0.165, 0.022, tint, 0.045))
	node.add_child(_disc("hat_crown", 0.098, 0.104, 0.215, tint, 0.163))
	# A fita é a única coisa que impede a copa de ler como um carretel.
	node.add_child(_disc("hat_band", 0.108, 0.108, 0.035, tint.darkened(0.42), 0.078))


## Carroceria, cabine recuada e quatro rodas. As rodas são o que faz a caixa
## virar carro — sem elas, é uma caixa.
static func _build_car(node: Node3D, tint: Color) -> void:
	node.add_child(_box("car_body", Vector3(0.17, 0.085, 0.33), tint, Vector3(0.0, 0.098, 0.0)))
	# Recuada, e mais estreita: é o degrau da cabine que dá frente e traseira ao
	# carro visto de cima, e sem ele os dois lados são iguais.
	node.add_child(_box("car_cab", Vector3(0.135, 0.072, 0.145), tint.lightened(0.14), Vector3(0.0, 0.176, 0.045)))
	for side in [-1.0, 1.0]:
		for end in [-1.0, 1.0]:
			var wheel := _disc("car_wheel", 0.05, 0.05, 0.032, tint.darkened(0.55))
			# Cilindro nasce com o eixo em Y; a roda gira em torno de X.
			wheel.rotation_degrees = Vector3(0.0, 0.0, 90.0)
			wheel.position = Vector3(side * 0.088, 0.05, end * 0.105)
			node.add_child(wheel)


## Fuselagem, asa e cauda. É a peça que fala com o tabuleiro: as quatro ferrovias
## do jogo original viraram quatro aeroportos aqui.
static func _build_plane(node: Node3D, tint: Color) -> void:
	var body := _capsule("plane_body", 0.046, 0.20, tint, Vector3(0.0, 0.115, 0.0))
	# Cápsula nasce de pé; o avião é comprido em Z.
	body.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	node.add_child(body)
	node.add_child(_box("plane_wing", Vector3(0.33, 0.018, 0.085), tint.lightened(0.12), Vector3(0.0, 0.108, 0.012)))
	node.add_child(_box("plane_tail_h", Vector3(0.135, 0.016, 0.05), tint.lightened(0.12), Vector3(0.0, 0.112, 0.128)))
	node.add_child(_box("plane_fin", Vector3(0.016, 0.085, 0.07), tint.darkened(0.25), Vector3(0.0, 0.158, 0.135)))


## Uma esfera e nada mais. É a única silhueta redonda do conjunto, e qualquer
## detalhe a mais só a faria parecer outra coisa.
static func _build_ball(node: Node3D, tint: Color) -> void:
	node.add_child(_ball("ball", 0.135, tint, 0.163))


## Casco, mastro e vela. A vela triangular é a silhueta — o casco sozinho seria
## um sabonete.
static func _build_boat(node: Node3D, tint: Color) -> void:
	node.add_child(_box("boat_hull", Vector3(0.155, 0.07, 0.26), tint, Vector3(0.0, 0.063, 0.02)))
	# Proa em cunha: dá frente ao casco, que de cima é simétrico sem ela.
	var bow := _prism("boat_bow", Vector3(0.155, 0.07, 0.11), tint, Vector3(0.0, 0.063, -0.15))
	bow.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	node.add_child(bow)
	node.add_child(_disc("boat_mast", 0.012, 0.014, 0.24, tint.darkened(0.45), 0.218))
	node.add_child(_prism("boat_sail", Vector3(0.145, 0.20, 0.014), tint.lightened(0.22), Vector3(0.045, 0.22, 0.0)))


## Cano e pé, em "L". A única peça do conjunto assimétrica de cima, e é por isso
## que ela não se confunde com o carro apesar de as duas serem caixas.
static func _build_boot(node: Node3D, tint: Color) -> void:
	node.add_child(_box("boot_leg", Vector3(0.105, 0.24, 0.105), tint, Vector3(0.0, 0.148, 0.075)))
	node.add_child(_box("boot_foot", Vector3(0.105, 0.075, 0.215), tint, Vector3(0.0, 0.065, -0.02)))
	node.add_child(_box("boot_sole", Vector3(0.115, 0.028, 0.225), tint.darkened(0.45), Vector3(0.0, 0.042, -0.022)))


# --- as da loja ---------------------------------------------------------------


## Aro e cinco pontas com bolinha. De cima é um anel com contas; de lado, a coroa.
static func _build_crown(node: Node3D, tint: Color) -> void:
	node.add_child(_disc("crown_band", 0.118, 0.11, 0.11, tint, 0.09))
	node.add_child(_disc("crown_rim", 0.124, 0.124, 0.022, tint.darkened(0.35), 0.05))
	for i in 5:
		var angle := TAU * i / 5.0
		var at := Vector3(sin(angle) * 0.1, 0.175, cos(angle) * 0.1)
		var spike := _prism("crown_spike", Vector3(0.05, 0.07, 0.03), tint, at)
		spike.rotation.y = angle
		node.add_child(spike)
		node.add_child(_ball("crown_pearl", 0.02, tint.lightened(0.45), 0.0))
		node.get_child(-1).position = at + Vector3(0.0, 0.045, 0.0)


## Corpo de pé, ponta cônica e três aletas. A silhueta alta é o que separa o
## foguete do chapéu de cima.
static func _build_rocket(node: Node3D, tint: Color) -> void:
	node.add_child(_disc("rocket_body", 0.062, 0.07, 0.2, tint, 0.15))
	node.add_child(_disc("rocket_nose", 0.0, 0.062, 0.1, tint.lightened(0.3), 0.3))
	node.add_child(_ball("rocket_window", 0.028, tint.darkened(0.55), 0.0))
	node.get_child(-1).position = Vector3(0.0, 0.19, -0.06)
	for i in 3:
		var angle := TAU * i / 3.0
		var fin := _prism("rocket_fin", Vector3(0.012, 0.1, 0.09), tint.darkened(0.3), Vector3(sin(angle) * 0.075, 0.09, cos(angle) * 0.075))
		fin.rotation.y = angle
		node.add_child(fin)


## Corpo, cabeça e duas orelhas, sentado. As orelhas são o que diz "gato".
static func _build_cat(node: Node3D, tint: Color) -> void:
	node.add_child(_ball("cat_body", 0.1, tint, 0.12))
	node.add_child(_ball("cat_head", 0.072, tint, 0.0))
	node.get_child(-1).position = Vector3(0.0, 0.25, -0.03)
	for side in [-1.0, 1.0]:
		var ear := _prism("cat_ear", Vector3(0.05, 0.06, 0.025), tint.darkened(0.2), Vector3(side * 0.04, 0.33, -0.03))
		node.add_child(ear)
	var tail := _capsule("cat_tail", 0.018, 0.2, tint.darkened(0.2), Vector3(0.0, 0.13, 0.11))
	tail.rotation_degrees = Vector3(-35.0, 0.0, 0.0)
	node.add_child(tail)


## Pescoçudo: corpo deitado, pescoço alto para a frente, cabeça, cauda e quatro
## patas. O pescoço erguido é a silhueta que se lê de longe; de cima, é um traço.
static func _build_dino(node: Node3D, tint: Color) -> void:
	var body := _capsule("dino_body", 0.075, 0.22, tint, Vector3(0.0, 0.13, 0.03))
	body.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	node.add_child(body)
	var neck := _capsule("dino_neck", 0.032, 0.22, tint, Vector3(0.0, 0.26, -0.08))
	neck.rotation_degrees = Vector3(-25.0, 0.0, 0.0)
	node.add_child(neck)
	node.add_child(_ball("dino_head", 0.047, tint.lightened(0.15), 0.0))
	node.get_child(-1).position = Vector3(0.0, 0.37, -0.14)
	var tail := _disc("dino_tail", 0.0, 0.04, 0.1, tint, 0.0)
	tail.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	tail.position = Vector3(0.0, 0.12, 0.15)
	node.add_child(tail)
	for side in [-1.0, 1.0]:
		for end in [-1.0, 1.0]:
			node.add_child(_disc("dino_leg", 0.024, 0.028, 0.09, tint.darkened(0.25), 0.0))
			node.get_child(-1).position = Vector3(side * 0.045, 0.06, 0.03 + end * 0.07)


## De pé: dois bojos, braço e mão. Os bojos de tamanhos diferentes são o violão.
static func _build_guitar(node: Node3D, tint: Color) -> void:
	for part in [["guitar_low", 0.095, 0.11], ["guitar_up", 0.07, 0.24]]:
		var bout := _disc(part[0], part[1], part[1], 0.05, tint, 0.0)
		bout.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		bout.position = Vector3(0.0, part[2], 0.0)
		node.add_child(bout)
	var hole := _disc("guitar_hole", 0.03, 0.03, 0.052, tint.darkened(0.6), 0.0)
	hole.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	hole.position = Vector3(0.0, 0.17, 0.0)
	node.add_child(hole)
	node.add_child(_box("guitar_neck", Vector3(0.03, 0.16, 0.02), tint.darkened(0.35), Vector3(0.0, 0.37, 0.0)))
	node.add_child(_box("guitar_head", Vector3(0.05, 0.05, 0.022), tint.darkened(0.45), Vector3(0.0, 0.47, 0.0)))


## Um dado inclinado sobre um canto, com as faces de cima furadas de pontos claros.
static func _build_die(node: Node3D, tint: Color) -> void:
	var cube := Node3D.new()
	cube.position = Vector3(0.0, 0.13, 0.0)
	cube.rotation_degrees = Vector3(0.0, 45.0, 0.0)
	node.add_child(cube)
	cube.add_child(_box("die_cube", Vector3(0.17, 0.17, 0.17), tint, Vector3.ZERO))
	var pips := [Vector3(0.0, 0.086, 0.0), Vector3(-0.045, 0.086, -0.045), Vector3(0.045, 0.086, 0.045)]
	pips.append_array([Vector3(-0.04, 0.04, -0.086), Vector3(0.04, -0.04, -0.086)])
	for at: Vector3 in pips:
		cube.add_child(_ball("die_pip", 0.017, Color.WHITE, 0.0))
		cube.get_child(-1).position = at


## A Pioneira: uma estrela de quatro pontas em ouro, de pé, com o miolo menta e o
## aro violeta. As cores são as do conjunto dos testadores, não as do assento.
static func _build_star(node: Node3D) -> void:
	node.add_child(_disc("star_ring", 0.13, 0.13, 0.02, PIONEER_VIOLET, 0.045))
	node.add_child(_disc("star_pole", 0.014, 0.014, 0.1, PIONEER_VIOLET.darkened(0.3), 0.08))
	var star := Node3D.new()
	star.position = Vector3(0.0, 0.25, 0.0)
	node.add_child(star)
	for i in 4:
		var point := _prism("star_point", Vector3(0.07, 0.12, 0.035), PIONEER_GOLD, Vector3.ZERO)
		point.rotation.z = TAU * i / 4.0
		point.position = Vector3(0.0, 0.06, 0.0).rotated(Vector3.BACK, TAU * i / 4.0)
		star.add_child(point)
	star.add_child(_ball("star_core", 0.04, PIONEER_MINT, 0.0))


## O Pinheirinho do Natal: três andares na cor do assento, com a beirada de neve,
## e a estrela de ouro no alto. De cima são anéis brancos com a estrela no meio.
static func _build_tree(node: Node3D, tint: Color) -> void:
	node.add_child(_disc("tree_trunk", 0.03, 0.034, 0.07, Color("8a5630"), 0.055))
	for tier in [[0, 0.145, 0.125, 0.075], [1, 0.115, 0.115, 0.148], [2, 0.083, 0.11, 0.218]]:
		var bottom: float = tier[3]
		node.add_child(_disc("tree_snow_%d" % tier[0], tier[1] * 0.97, tier[1], 0.014, Color("f7faff"), bottom))
		node.add_child(_disc("tree_tier_%d" % tier[0], 0.012, tier[1] * 0.93, tier[2], tint, bottom + 0.007 + tier[2] * 0.5))
	var star := Node3D.new()
	star.position = Vector3(0.0, 0.36, 0.0)
	node.add_child(star)
	for i in 5:
		var point := _prism("tree_star", Vector3(0.036, 0.042, 0.022), Color("ffc83d"), Vector3.ZERO)
		point.rotation.z = TAU * i / 5.0
		point.position = Vector3(0.0, 0.03, 0.0).rotated(Vector3.BACK, TAU * i / 5.0)
		star.add_child(point)
	star.add_child(_ball("tree_core", 0.021, Color("ffc83d"), 0.0))


# --- primitivas ---------------------------------------------------------------


static func _box(key: String, dimensions: Vector3, tint: Color, at: Vector3) -> MeshInstance3D:
	return _piece(key, tint, at, func() -> Mesh:
		var box := BoxMesh.new()
		box.size = dimensions
		return box
	)


static func _prism(key: String, dimensions: Vector3, tint: Color, at: Vector3) -> MeshInstance3D:
	return _piece(key, tint, at, func() -> Mesh:
		var prism := PrismMesh.new()
		prism.size = dimensions
		return prism
	)


static func _disc(
	key: String, top: float, bottom: float, height: float, tint: Color, at := 0.0
) -> MeshInstance3D:
	return _piece(key, tint, Vector3(0.0, at if at > 0.0 else height * 0.5, 0.0), func() -> Mesh:
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = top
		cylinder.bottom_radius = bottom
		cylinder.height = height
		# Dezesseis lados: a peça mede um sexto de casa na tela, e a diferença para
		# 32 não aparece nem no print em 1280.
		cylinder.radial_segments = 16
		return cylinder
	)


static func _capsule(key: String, radius: float, height: float, tint: Color, at: Vector3) -> MeshInstance3D:
	return _piece(key, tint, at, func() -> Mesh:
		var capsule := CapsuleMesh.new()
		capsule.radius = radius
		capsule.height = height
		capsule.radial_segments = 12
		capsule.rings = 4
		return capsule
	)


static func _ball(key: String, radius: float, tint: Color, at: float) -> MeshInstance3D:
	return _piece(key, tint, Vector3(0.0, at, 0.0), func() -> Mesh:
		var sphere := SphereMesh.new()
		sphere.radius = radius
		sphere.height = radius * 2.0
		sphere.radial_segments = 18
		sphere.rings = 9
		return sphere
	)


static func _piece(key: String, tint: Color, at: Vector3, make: Callable) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh(key, make)
	node.set_surface_override_material(0, plastic(tint, 0.42))
	node.position = at
	return node


## Plástico fosco: sem metal, sem reflexo de ambiente, um brilho de leve. É o que
## faz seis cores fortes conviverem sem nenhuma parecer molhada.
##
## Público e estático porque o tabuleiro usa o mesmo material para as construções
## e para o corpo da caixa — duas fábricas de plástico dariam dois acabamentos
## para o mesmo brinquedo.
static func plastic(color: Color, roughness: float) -> StandardMaterial3D:
	var key := "%s_%.2f" % [color.to_html(true), roughness]
	if not _materials.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = roughness
		material.metallic = 0.0
		material.metallic_specular = 0.35
		_materials[key] = material
	return _materials[key]


## Malha compartilhada por chave. Sessenta casinhas verdes com sessenta
## `BoxMesh` idênticos são sessenta recursos que o renderizador não agrupa.
static func mesh(key: String, make: Callable) -> Mesh:
	if not _meshes.has(key):
		_meshes[key] = make.call()
	return _meshes[key]
