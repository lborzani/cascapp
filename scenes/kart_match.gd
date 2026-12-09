extends Node3D

## A corrida de kart. Por enquanto (Fase 2 do plano "Cascapp kart com os
## avatares") é só dirigir: um kart, a pista de teste e a câmera.
##
## A pista de teste é montada aqui, de uma linha central (`Curve3D`): asfalto,
## zebra e mureta dos dois lados, com uma subida e uma descida. A colisão é a
## mesma malha do asfalto e da mureta. Na Fase 4 as pistas do Blender entram no
## lugar dela, com a linha central no `.json` de cada uma.

const ROAD_WIDTH := 10.0
const WALL_HEIGHT := 0.9
const WALL_THICK := 0.5
## De quanto em quanto (m) a linha central vira uma fatia da malha.
const STEP := 2.0
## A pista de teste: (x, altura, z), em volta fechada, de onde a largada sai para -z.
const TRACK := [
	Vector3(0, 0, 40), Vector3(0, 0, -30), Vector3(10, 0, -58), Vector3(38, 1.5, -66), Vector3(64, 3.5, -52),
	Vector3(72, 3.5, -24), Vector3(58, 1.5, -4), Vector3(44, 0, 8), Vector3(56, 0, 30), Vector3(48, 0, 54),
	Vector3(24, 0, 66), Vector3(4, 0, 60),
]

## A câmera: atrás e acima do kart, e o ponto para onde ela olha, à frente dele.
const CAMERA_BACK := 3.8
const CAMERA_UP := 1.9
const CAMERA_LOOK_AHEAD := 3.0
const CAMERA_LOOK_UP := 0.7
const FOV := 68.0
const FOV_BOOST := 80.0

var curve := Curve3D.new()
var kart: Kart = null
var pad: KartPad = null
var camera: Camera3D = null
var _camera_yaw := 0.0
var _speed_label: Label = null


func _ready() -> void:
	Orientation.to_landscape(get_tree())
	_build_world()
	_build_track()
	kart = Kart.new()
	add_child(kart)
	var start := curve.sample_baked(0.0)
	kart.place(start + Vector3(0, 0.3, 0), curve.sample_baked(1.0) - start)
	kart.dress(Game.seat_look(0), Color("e8443a"))
	camera = Camera3D.new()
	camera.fov = FOV
	camera.far = 400.0
	add_child(camera)
	_camera_yaw = kart.physics.yaw
	_place_camera(1.0)
	_build_ui()


func _exit_tree() -> void:
	Orientation.reset(get_tree())


func _physics_process(_delta: float) -> void:
	kart.steer = pad.steer
	kart.gas = pad.gas
	kart.brake = pad.brake
	kart.drift = pad.drift


func _process(delta: float) -> void:
	_place_camera(delta)
	_speed_label.text = "%d km/h" % roundi(absf(kart.physics.speed) * 3.6)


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


func _build_world() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("9fd3f2")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("c9d6e8")
	environment.ambient_light_energy = 0.4
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-55.0), deg_to_rad(35.0), 0.0)
	sun.light_energy = 0.85
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 40.0
	add_child(sun)
	# A grama embaixo de tudo, longe do asfalto: a linha central sobe e desce um
	# pouco entre os pontos (a curva é cúbica), e a grama não pode cobri-la.
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(400, 400)
	ground.mesh = plane
	ground.position = Vector3(36, -0.6, 0)
	ground.material_override = _flat(Color("6fae4f"))
	add_child(ground)


func _build_track() -> void:
	var count := TRACK.size()
	for i in count:
		var p: Vector3 = TRACK[i]
		var handle: Vector3 = (TRACK[(i + 1) % count] - TRACK[(i - 1 + count) % count]) / 6.0
		curve.add_point(p, -handle, handle)
	curve.add_point(TRACK[0], -(TRACK[1] - TRACK[count - 1]) / 6.0, Vector3.ZERO)
	curve.bake_interval = 0.5

	var road := SurfaceTool.new()
	road.begin(Mesh.PRIMITIVE_TRIANGLES)
	var curb := SurfaceTool.new()
	curb.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wall := SurfaceTool.new()
	wall.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces := PackedVector3Array()
	var length := curve.get_baked_length()
	var slices := ceili(length / STEP)
	var half := ROAD_WIDTH * 0.5
	for i in slices:
		var fa := _frame(length * i / slices)
		var fb := _frame(length * (i + 1) / slices)
		var a: Vector3 = fa[0]
		var sa: Vector3 = fa[1]
		var b: Vector3 = fb[0]
		var sb: Vector3 = fb[1]
		faces.append_array(_quad(road, a - sa * half, b - sb * half, b + sb * half, a + sa * half))
		# Zebra só nas bordas, alternando vermelho e branco.
		var stripe := Color("e94b3c") if i % 2 == 0 else Color("f4f1ea")
		var lift := Vector3.UP * 0.02
		for side: float in [-1.0, 1.0]:
			var inner := half - 0.6
			_quad(curb, a + sa * side * inner + lift, b + sb * side * inner + lift,
					b + sb * side * half + lift, a + sa * side * half + lift, stripe)
			# A mureta: a face de dentro, o topo e a de fora.
			var a0 := a + sa * side * half
			var b0 := b + sb * side * half
			var a1 := a0 + sa * side * WALL_THICK
			var b1 := b0 + sb * side * WALL_THICK
			var h := Vector3.UP * WALL_HEIGHT
			faces.append_array(_quad(wall, a0, b0, b0 + h, a0 + h))
			_quad(wall, a0 + h, b0 + h, b1 + h, a1 + h)
			faces.append_array(_quad(wall, a1, b1, b1 + h, a1 + h))
	for tool: SurfaceTool in [road, curb, wall]:
		tool.generate_normals()
	_add_mesh(road.commit(), _flat(Color("4a4d57")))
	_add_mesh(curb.commit(), _flat(Color.WHITE, true))
	_add_mesh(wall.commit(), _flat(Color("e7e3ef")))
	# A linha de largada.
	var start := _frame(0.0)
	var line := SurfaceTool.new()
	line.begin(Mesh.PRIMITIVE_TRIANGLES)
	var s0: Vector3 = start[0] + Vector3.UP * 0.03
	var s1: Vector3 = start[1] * half
	var f: Vector3 = start[2] * 0.6
	_quad(line, s0 - s1, s0 - s1 + f, s0 + s1 + f, s0 + s1)
	line.generate_normals()
	_add_mesh(line.commit(), _flat(Color.WHITE))

	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var trimesh := ConcavePolygonShape3D.new()
	trimesh.backface_collision = true
	trimesh.set_faces(faces)
	shape.shape = trimesh
	body.add_child(shape)
	add_child(body)


## O ponto da linha central em `offset`, o lado (para a direita de quem corre, no
## chão) e a frente.
func _frame(offset: float) -> Array:
	var length := curve.get_baked_length()
	var at := curve.sample_baked(fposmod(offset, length), true)
	var ahead := curve.sample_baked(fposmod(offset + 0.5, length), true)
	var forward := (ahead - at).normalized()
	var side := forward.cross(Vector3.UP).normalized()
	return [at, side, forward]


## Dois triângulos de `a b c d` (em volta) com a face para cima / para dentro;
## devolve os vértices, para a colisão.
func _quad(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, color := Color.WHITE) -> PackedVector3Array:
	var tris := PackedVector3Array([a, c, b, a, d, c])
	for v in tris:
		tool.set_color(color)
		tool.add_vertex(v)
	return tris


func _add_mesh(mesh: Mesh, material: Material) -> void:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	add_child(node)


func _flat(color: Color, vertex_colors := false) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.9
	material.vertex_color_use_as_albedo = vertex_colors
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material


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
	_speed_label = Label.new()
	_speed_label.position = Vector2(16, 12)
	_speed_label.add_theme_font_size_override("font_size", 22)
	_speed_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	_speed_label.add_theme_constant_override("outline_size", 6)
	root.add_child(_speed_label)
	var leave := LeaveButton.new()
	leave.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	leave.offset_left = -60.0
	leave.offset_right = -16.0
	leave.offset_top = 12.0
	leave.offset_bottom = 56.0
	leave.confirmed.connect(Nav.go_back)
	root.add_child(leave)
