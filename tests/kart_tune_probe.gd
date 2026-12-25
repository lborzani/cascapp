extends SceneTree

## O equilíbrio das peças do kart (`KartTune`), medido em corridas inteiras.
##
##   godot --headless --fixed-fps 60 --path . --script res://tests/kart_tune_probe.gd
##
## Os mesmos pilotos correm sozinhos com cada montagem em cada pista. A física repete,
## então a diferença de tempo vem só das peças. O `KartBot` não serve de régua: ele alivia
## tanto nas curvas que giro e turbo quase não contam. Os pilotos daqui (`Pilot`) correm
## com o pé no fundo e por dentro da curva. Quem faz drift pesa metade, e quem não faz, a
## outra: a peça boa para um não é a boa para o outro, e o que se cobra é a média deles.
## Todos levam uma batida a cada meia volta, nos mesmos pontos: sem ela, arrancar e aguentar
## batida não valeriam nada.
##
## No Fliperama valem as rampas e os bumpers, e os pilotos desviam deles. As placas e as
## bolas de aço ficam de fora: acertar uma é sorte, não peça.
##
## Sem argumento, corre a Padrão e as seis peças sozinhas. Depois de `--`, `todas` corre as
## 27 montagens, e nomes de pistas mostram só a tabela delas.

const TRACKS := ["metropole", "orla", "salao", "serra", "parque", "vila", "fliperama"]
## O quanto a média das pistas pode fugir da Padrão (%).
const BAND := 0.75
## Uma montagem não pode ser a mais rápida em mais pistas que isto.
const MOST_WINS := 3
const RACE_LIMIT := 300.0

## Os pilotos: o quanto entram na curva (fração da meia pista), a carga com que soltam o
## drift (0 não faz drift) e o peso no tempo da montagem.
const PILOTS := [[0.45, 1, 1.0 / 6.0], [0.6, 1, 1.0 / 6.0], [0.6, 2, 1.0 / 6.0], [0.6, 0, 0.5]]


## Um kart só com o corpo e a conta. Fora de camada, um não vê o outro.
class Ghost extends Kart:
	func _ready() -> void:
		collision_layer = 0
		set_process(false)


class Pilot:
	var cut := 0.0
	var release := 0
	var offset := 0.0
	var bumps := 0
	var _lane := 0.0

	func drive(kart: Kart, curve: Curve3D, hazards: KartHazards) -> void:
		var length := curve.get_baked_length()
		var physics := kart.physics
		var heading := func(ahead: float) -> Vector3: return KartBot._heading(curve, fposmod(offset + ahead, length))
		# O ponto da linha mais perto, andando do último: procurar na pista toda custa caro.
		var here: Vector3 = heading.call(0.0)
		offset = fposmod(offset + (kart.global_position - curve.sample_baked(offset, true)).dot(here), length)
		# Por dentro da próxima curva.
		var bend: float = heading.call(4.0).signed_angle_to(heading.call(12.0 + physics.speed * 0.6), Vector3.UP)
		if absf(bend) > 0.25:
			_lane = move_toward(_lane, -signf(bend) * cut, 5.0 * KartPhysics.DT)
		if hazards != null:
			for post in hazards.bumpers:
				var gap := hazards._gap(post.x, offset)
				if gap > -2.0 and gap < 25.0 and absf(_lane - post.y) < 3.2:
					# Pelo lado de dentro da pista: o bumper da beira não deixa vão do outro.
					var way := -signf(post.y) if absf(post.y) > 1.0 else signf(_lane - post.y + 0.01)
					_lane = move_toward(_lane, post.y + way * 3.2, 12.0 * KartPhysics.DT)
		var to := KartBot._point(curve, offset + 4.0 + physics.speed * 0.35, _lane) - kart.global_position
		to.y = 0.0
		# No drift ele anda para fora de onde aponta.
		var angle := physics.forward().signed_angle_to(to, Vector3.UP) + physics.slip * 0.8
		kart.gas = true
		kart.steer = clampf(angle * 3.0, -1.0, 1.0)
		if release == 0:
			kart.drift = false
		elif physics.drift_dir != 0:
			kart.drift = physics.charge_level() < release and angle * physics.drift_dir > -0.35
		else:
			var turn := here.signed_angle_to(heading.call(18.0), Vector3.UP)
			kart.drift = absf(turn) > 0.5 and kart.steer * signf(turn) > 0.3 and physics.boost_time < 0.3


var _failures := 0


func _initialize() -> void:
	var words := OS.get_cmdline_user_args()
	var tracks := TRACKS.filter(func(track: String) -> bool: return track in words)
	if tracks.is_empty():
		tracks = TRACKS
	var builds := []
	for motor in 3:
		for tire in 3:
			for wing in 3:
				if "todas" in words or [motor, tire, wing].count(0) >= 2:
					builds.append([motor, tire, wing])
	var gaps := []
	for track: String in tracks:
		gaps.append(await _measure(track, builds))
	_judge(tracks, builds, gaps)
	if _failures == 0:
		print("OK — peças do kart equilibradas.")
	else:
		printerr("%d teste(s) falharam." % _failures)
	quit(1 if _failures > 0 else 0)


## Corre a pista com todas as montagens ao mesmo tempo, e devolve quanto cada uma demora a
## mais que a primeira (%).
func _measure(track: String, builds: Array) -> Array:
	var scene: Node3D = load("res://scenes/kart_match.tscn").instantiate()
	scene.track = track
	scene.autopilot = true
	scene.racers = 1
	root.add_child(scene)
	await process_frame
	# Da cena só interessa a pista.
	scene.set_physics_process(false)
	scene.set_process(false)
	scene.kart.collision_layer = 0
	scene.kart.hold(true)
	var curve: Curve3D = scene.curve
	var hazards: KartHazards = scene.hazards
	if hazards != null:
		hazards.pads.clear()
		hazards.balls.clear()
		hazards.guard.resize(builds.size() * PILOTS.size())
	var length := curve.get_baked_length()
	var spot: Array = scene._grid(0)
	var karts: Array[Kart] = []
	var pilots: Array[Pilot] = []
	for build: Array in builds:
		for style: Array in PILOTS:
			var kart := Ghost.new()
			scene.add_child(kart)
			kart.physics.tune = KartTune.of(build)
			kart.place(spot[0], spot[1])
			kart.leaps = hazards != null
			karts.append(kart)
			var pilot := Pilot.new()
			pilot.cut = style[0] * scene.road_width * 0.5
			pilot.release = style[1]
			pilot.offset = curve.get_closest_offset(spot[0])
			pilots.append(pilot)
	var race := KartRace.new(length, karts.size(), scene.race.sections, scene.laps)
	var running := range(karts.size())
	while not running.is_empty() and race.time < RACE_LIMIT:
		await physics_frame
		race.time += KartPhysics.DT
		for i: int in running:
			race.update(i, pilots[i].offset)
			# Uma batida de lado em cada meia volta, espalhada pela pista (razão áurea).
			var at := (pilots[i].bumps + fmod(pilots[i].bumps * 0.618 + 0.3, 1.0)) * length * 0.5
			if race.racers[i].distance - length > at:
				pilots[i].bumps += 1
				karts[i].physics.bump(-karts[i].physics.forward().rotated(Vector3.UP, PI / 4.0))
			pilots[i].drive(karts[i], curve, hazards)
			if hazards != null:
				var frame: Array = scene._frame(pilots[i].offset)
				var rel := karts[i].global_position - (frame[0] as Vector3)
				karts[i].slope = hazards.slope(pilots[i].offset)
				hazards.step(i, karts[i].physics, pilots[i].offset, rel.dot(frame[1]), rel.y - hazards.climb(pilots[i].offset), 0.0)
			if race.finished(i):
				karts[i].hold(true)
		running = running.filter(func(i: int) -> bool: return not race.finished(i))
	_check(running.is_empty(), "%s: todos chegam" % track)
	var times := []
	for b in builds.size():
		var time := 0.0
		for i in PILOTS.size():
			time += race.finish_time(b * PILOTS.size() + i) * PILOTS[i][2]
		times.append(time)
	print("%s: %.1f s com a Padrão" % [track, times[0]])
	scene.queue_free()
	await process_frame
	return times.map(func(time: float) -> float: return (time / times[0] - 1.0) * 100.0)


func _judge(tracks: Array, builds: Array, gaps: Array) -> void:
	var name_of := func(build: Array) -> String:
		return " + ".join(range(3).map(func(i: int) -> String: return KartTune.SLOTS[i]["parts"][build[i]]["label"]))
	print("tempo a mais que a Padrão, em %: ", ", ".join(tracks), " e a média")
	var means := []
	for b in builds.size():
		var mean := 0.0
		var cells := []
		for gap: Array in gaps:
			mean += gap[b] / gaps.size()
			cells.append("%+.2f" % gap[b])
		print("  | %s | %s | %+.2f |" % [name_of.call(builds[b]), " | ".join(cells), mean])
		means.append(mean)
	var wins := {}
	for gap: Array in gaps:
		var best: Array = builds[gap.find(gap.min())]
		wins[best] = wins.get(best, 0) + 1
	print("a mais rápida por pista: ", ", ".join(gaps.map(func(gap: Array) -> String: return name_of.call(builds[gap.find(gap.min())]))))
	if tracks.size() < TRACKS.size():
		return
	_check(means.min() >= -BAND and means.max() <= BAND, "na média, todas ficam a até %.2f%% da Padrão (%+.2f a %+.2f)" % [BAND, means.min(), means.max()])
	_check(wins.values().max() <= MOST_WINS, "nenhuma montagem é a mais rápida em mais de %d pistas" % MOST_WINS)
	_check(wins.get([0, 0, 0], 0) <= 2, "em pelo menos 4 pistas a mais rápida não é a Padrão")


func _check(condition: bool, label: String) -> void:
	if condition:
		print("  ok  ", label)
	else:
		_failures += 1
		printerr("  FALHOU  ", label)
