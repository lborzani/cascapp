class_name KartItemView
extends Node3D

## O desenho dos itens na pista: as caixas, o que foi lançado, as peças que giram em volta
## de quem está protegido, lento ou de rainha, e os estilhaços de cada golpe.
##
## Só lê [KartItems]; nada daqui muda a corrida.

const MODELS := "res://assets/kart/items.glb"
## A que distância da câmera as caixas somem (m).
const SEEN := 130.0
## As peças em volta do kart: quantas, a que distância e a que altura (m).
const RING := 3
const RING_R := 1.15
const RING_UP := 0.5
const RING_SIZE := 0.7
## Quanto a Bola 8 desce até o líder enquanto o pavio queima (m).
const EIGHT_DROP := 3.0

var _items: KartItems = null
var _curve: Curve3D = null
var _karts: Array[Kart] = []
var _paint: Material = null
var _hazards: KartHazards = null
var _shapes := {}
var _boxes: Array[MeshInstance3D] = []
## O que foi lançado -> o nó dele.
var _flying := {}
var _rings: Array[Node3D] = []
var _time := 0.0


func _init(items: KartItems, curve: Curve3D, karts: Array[Kart], paint: Material, hazards: KartHazards = null) -> void:
	_hazards = hazards
	_items = items
	_curve = curve
	_karts = karts
	_paint = paint
	var models: Node = (load(MODELS) as PackedScene).instantiate()
	for node: MeshInstance3D in models.find_children("*", "MeshInstance3D", true, false):
		_shapes[String(node.name)] = node.mesh
	models.free()
	for box in items.boxes:
		var node := _model("box")
		node.position = KartBot._point(curve, box.offset, box.side) + Vector3.UP * 0.75
		node.visibility_range_end = SEEN
		_boxes.append(node)
	for i in karts.size():
		var ring := Node3D.new()
		ring.visible = false
		for k in RING:
			var piece := _model("rook")
			remove_child(piece)
			ring.add_child(piece)
			piece.scale = Vector3.ONE * RING_SIZE
			piece.position = Vector3(RING_R, 0.0, 0.0).rotated(Vector3.UP, TAU * k / RING)
			piece.rotation.y = TAU * k / RING + PI * 0.5
		add_child(ring)
		_rings.append(ring)


func _model(shape: String) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = _shapes[shape]
	node.material_override = _paint
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node


func _process(delta: float) -> void:
	_time += delta
	for i in _boxes.size():
		var node := _boxes[i]
		node.visible = _items.boxes[i].wait == 0.0
		node.rotation.y = _time * 1.6 + i
	_show_things()
	for i in _karts.size():
		_show_ring(i)


func _show_things() -> void:
	for thing: KartItems.Thing in _flying.keys():
		if not thing in _items.things:
			_flying[thing].queue_free()
			_flying.erase(thing)
	# O tick de física e o quadro não casam: a bola anda a fração que falta.
	var lead := (Engine.get_physics_interpolation_fraction() - 1.0) * KartPhysics.DT
	for thing in _items.things:
		if not _flying.has(thing):
			_flying[thing] = _model(KartItems.NAMES[thing.kind])
		var node: MeshInstance3D = _flying[thing]
		var at := _items.spot(thing, lead)
		node.position = KartBot._point(_curve, at.x, at.y)
		if _hazards != null:
			node.position.y += _hazards.climb(at.x)
		if thing.kind == KartItems.Kind.DOMINO:
			node.look_at_from_position(node.position, node.position + KartBot._heading(_curve, at.x))
			continue
		if thing.target != KartItems.NONE:
			# Em cima do líder, descendo com o pavio.
			node.position = _karts[thing.target].smooth().origin + Vector3.UP * (1.2 + EIGHT_DROP * thing.fuse / KartItems.EIGHT_FUSE)
		else:
			node.position += Vector3.UP * 0.5
		var ahead := KartBot._heading(_curve, at.x)
		node.basis = Basis(ahead.cross(Vector3.UP).normalized(), -thing.age * 14.0)


## As peças que giram em volta de `i`: a Torre que o protege, a rainha ou a carta que o freia.
func _show_ring(i: int) -> void:
	var physics := _karts[i].physics
	var shape := ""
	if physics.queen_time > 0.0:
		shape = "queen"
	elif physics.slow_time > 0.0:
		shape = "card"
	elif _items.shield[i] > 0.0:
		shape = "rook"
	var ring := _rings[i]
	ring.visible = not shape.is_empty()
	if not ring.visible:
		return
	for piece: MeshInstance3D in ring.get_children():
		piece.mesh = _shapes[shape]
	ring.position = _karts[i].smooth().origin + Vector3.UP * RING_UP
	ring.rotation.y = _time * 4.0


func show_event(event: Array) -> void:
	var at := _karts[event[1]].global_position + Vector3.UP * 0.6
	match event[0]:
		&"pick":
			_burst(at, Color("a98bff"), 14)
		&"hit":
			_burst(at, Color("ffd25a"), 26)
		&"block":
			_burst(at, Color("f7f3ea"), 20)


## Estilhaços de uma vez só, que se apagam sozinhos. Partícula de CPU, como as do kart.
func _burst(at: Vector3, color: Color, amount: int) -> void:
	var p := Kart.particles(0.45, 0.09)
	p.amount = amount
	p.one_shot = true
	p.explosiveness = 1.0
	p.direction = Vector3.UP
	p.spread = 70.0
	p.initial_velocity_min = 3.0
	p.initial_velocity_max = 6.0
	p.gravity = Vector3(0.0, -12.0, 0.0)
	p.color = color
	p.finished.connect(p.queue_free)
	add_child(p)
	p.global_position = at
	p.emitting = true
