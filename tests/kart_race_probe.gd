extends SceneTree

## A corrida de kart: a conta (`KartRace`) e corridas inteiras só de bots.
##
##   godot --headless --fixed-fps 60 --path . --script res://tests/kart_race_probe.gd
##
## O que se cobra: a volta só conta pelos checkpoints em ordem (atalho e ré não
## contam), a ajuda vai para quem está atrás e nunca para o líder, e 6 bots
## correm a prova inteira em cada pista, todos chegam, nenhum fica parado mais de 3 s
## nem cai da pista, a volta no Médio leva o tempo de [constant TRACKS], e o Difícil é
## mais rápido que o Médio, que é mais rápido que o Fácil. A semente é fixa: a mesma
## corrida toda vez.
##
## Com o nome de uma pista depois de `--`, corre só nela.

## Cada pista: as voltas e quanto a volta no Médio pode levar (s).
const TRACKS := {
	"metropole": [3, 40.0, 60.0], "orla": [3, 40.0, 60.0], "salao": [3, 40.0, 60.0],
	"serra": [2, 80.0, 105.0], "parque": [2, 80.0, 105.0], "vila": [2, 80.0, 105.0],
	"fliperama": [2, 70.0, 105.0],
}

## Uma corrida que passa disto (s de prova) não terminou.
const RACE_LIMIT := 300.0

var _failures := 0


func _initialize() -> void:
	_rules()
	_races()


func _rules() -> void:
	print("a volta pelos checkpoints")
	var race := KartRace.new(120.0, 1, 12)
	_check(race.lap_of(0) == 1 and race.racers[0].lap == 0, "antes da largada, volta 0 (mostrada como 1)")
	var at := 112.0
	while not race.finished(0) and at < 120.0 * 5:
		race.time += 0.1
		race.update(0, at)
		at += 1.0
	_check(race.finished(0), "3 voltas andando para a frente terminam a prova (aos %.0f m)" % (at - 112.0))
	_check(absf(at - 112.0 - 3 * 120.0 - 9.0) < 2.0, "e terminam ao cruzar a linha na 3ª volta")

	race = KartRace.new(120.0, 1, 12, 2)
	at = 112.0
	while not race.finished(0) and at < 120.0 * 5:
		race.time += 0.1
		race.update(0, at)
		at += 1.0
	_check(absf(at - 112.0 - 2 * 120.0 - 9.0) < 2.0 and race.lap_of(0) == 2, "numa pista de 2 voltas, terminam na 2ª")

	print("atalho e ré")
	race = KartRace.new(120.0, 1, 12)
	for offset: float in [112.0, 118.0, 2.0, 12.0]:
		race.update(0, offset)
	_check(race.racers[0].lap == 1 and race.racers[0].next == 2, "cruzou a linha e passou o checkpoint 1")
	race.update(0, 55.0)
	_check(race.racers[0].next == 2, "pular do trecho 1 para o 5 não passa checkpoint")
	_check(race.racers[0].distance <= 120.0 + 20.0 + 0.001, "nem conta a distância além do próximo checkpoint (%.0f)" % race.racers[0].distance)
	for offset: float in [80.0, 110.0, 119.0, 1.0, 5.0]:
		race.update(0, offset)
	_check(race.racers[0].lap == 1, "voltar à linha pelo atalho não conta a volta")
	race = KartRace.new(120.0, 1, 12)
	for offset: float in [112.0, 2.0, 12.0, 22.0, 30.0]:
		race.update(0, offset)
	var ahead := race.racers[0].distance
	for offset: float in [25.0, 15.0, 5.0, 118.0, 112.0]:
		race.update(0, offset)
	_check(race.racers[0].distance < ahead - 30.0 and race.racers[0].lap == 1, "de ré a distância cai e a volta não muda")
	for offset: float in [118.0, 2.0]:
		race.update(0, offset)
	_check(race.racers[0].lap == 1, "cruzar a linha de novo, depois da ré, não conta volta")

	print("posição e ajuda")
	race = KartRace.new(120.0, 3, 12)
	race.time = 10.0
	for offset: float in [112.0, 2.0, 12.0, 22.0, 32.0, 42.0, 52.0]:
		race.update(0, offset)
	for offset: float in [112.0, 2.0, 5.0]:
		race.update(1, offset)
	race.update(2, 112.0)
	_check(race.order() == [0, 1, 2], "a ordem é quem andou mais")
	_check(race.assist(0) == 0.0, "o líder não tem ajuda")
	_check(race.assist(2) > race.assist(1) and race.assist(2) <= KartRace.ASSIST_MAX, "quem está mais atrás tem mais ajuda (%.3f, %.3f)" % [race.assist(1), race.assist(2)])
	_check(race.finish_time(1) > race.time, "a chegada estimada de quem corre fica depois de agora")


func _races() -> void:
	var only := OS.get_cmdline_user_args()
	for track: String in TRACKS:
		if only.is_empty() or track in only:
			await _track_races(track)
	if _failures == 0:
		print("OK — corrida do kart.")
	else:
		printerr("%d teste(s) falharam." % _failures)
	quit(1 if _failures > 0 else 0)


func _track_races(track: String) -> void:
	print(track)
	var means: Array[float] = []
	for level in 3:
		var scene: Node3D = load("res://scenes/kart_match.tscn").instantiate()
		scene.track = track
		scene.autopilot = true
		scene.level = level
		scene.race_seed = 1
		scene.with_items = false
		root.add_child(scene)
		await process_frame
		var started := Time.get_ticks_msec()
		var race: KartRace = scene.race
		var curve: Curve3D = scene.curve
		var worst_stop := 0.0
		var fell := false
		var stopped: Array[float] = []
		stopped.resize(scene.racers)
		stopped.fill(0.0)
		while race.time < RACE_LIMIT:
			await physics_frame
			if race.time <= 0.0:
				continue
			var done := true
			for i in scene.racers:
				if race.finished(i):
					continue
				done = false
				var each: Kart = scene.karts[i]
				stopped[i] = stopped[i] + KartPhysics.DT if absf(each.physics.speed) < 0.5 else 0.0
				worst_stop = maxf(worst_stop, stopped[i])
				fell = fell or each.global_position.y < curve.get_closest_point(each.global_position).y - 1.0
			if done:
				break
		var times: Array[float] = []
		var mean := 0.0
		for i in scene.racers:
			if race.finished(i):
				times.append(race.racers[i].finish)
				mean += race.racers[i].finish / scene.racers
		means.append(mean)
		var label: String = Bot.LEVELS[level]["label"]
		print("%s: %d de %d chegaram, média %.1f s (%.1f s por volta), parado no máximo %.1f s, %d ms" % [
			label, times.size(), scene.racers, mean, mean / race.laps, worst_stop, Time.get_ticks_msec() - started])
		_check(times.size() == scene.racers, "%s: todos chegam" % label)
		_check(worst_stop <= 3.0, "%s: ninguém fica parado mais de 3 s" % label)
		_check(not fell, "%s: ninguém cai da pista" % label)
		_check(race.laps == TRACKS[track][0], "%s: %d voltas" % [label, race.laps])
		scene.queue_free()
		await process_frame
	var lap: float = means[1] / TRACKS[track][0]
	_check(lap >= TRACKS[track][1] and lap <= TRACKS[track][2], "a volta no Médio leva de %d a %d s (%.1f)" % [TRACKS[track][1], TRACKS[track][2], lap])
	_check(means[2] < means[1] and means[1] < means[0], "Difícil mais rápido que Médio, Médio mais rápido que Fácil")


func _check(condition: bool, label: String) -> void:
	if condition:
		print("  ok  ", label)
	else:
		_failures += 1
		printerr("  FALHOU  ", label)
