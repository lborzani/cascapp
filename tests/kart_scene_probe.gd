extends SceneTree

## A cena do kart rodando de verdade (física da Godot, ruas da Metrópole), sem tela.
##
##   godot --headless --fixed-fps 60 --path . --script res://tests/kart_scene_probe.gd
##
## O que se cobra: a cena abre, o kart anda pela pista acelerando sem cair, e,
## jogado contra a mureta, não passa dela.

var _failures := 0


func _initialize() -> void:
	# Script que não compila deixa o `await` esperando para sempre.
	create_timer(120.0).timeout.connect(func() -> void:
		printerr("FALHOU: passou do prazo")
		quit(1))
	_run()


## As peças nos 8 karts: o que cada uma mostra, o que muda na conta e a volta à Padrão.
func _probe_parts() -> void:
	print("as peças nos 8 karts")
	_check(KartTune.picks("210") == [2, 1, 0] and KartTune.text_of([2, 1, 0]) == "210", "a montagem vai e volta em texto")
	for bad: String in ["", "21", "2101", "39/", "xyz", "9999", "é1ã"]:
		_check(KartTune.picks(bad).all(func(pick: int) -> bool: return pick in [0, 1, 2]) and (bad.length() == 3 or KartTune.picks(bad) == [0, 0, 0]), "o que não serve vira Padrão (%s)" % bad)
	var draws := range(200).map(func(i: int) -> String: return KartTune.draw(i))
	_check(range(200).all(func(i: int) -> bool: return KartTune.draw(i) == draws[i]), "o sorteio das máquinas é o da semente")
	_check(KartTune.SLOTS.size() * 3 == 9 and range(3).all(func(slot: int) -> bool: return range(3).all(func(pick: int) -> bool: return draws.filter(func(d: String) -> bool: return int(d[slot]) == pick).size() > 40)), "e toda peça sai")
	var kart := Kart.new()
	root.add_child(kart)
	kart.hold(true)
	var skins: Array = [""] + Cosmetics.of_slot(Cosmetics.KART)
	_check(skins.size() == 8, "são 8 karts")
	for skin: String in skins:
		var fails := PackedStringArray()
		kart.dress({"kart": skin}, Color.RED)
		var stock := {}
		for key: String in kart._wheels:
			stock[key] = _wheel_box(kart._wheels[key])
		var paint: Material = kart._materials["paint"]
		for text: String in ["000", "011", "122", "200", "000"]:
			kart.dress({"kart": skin, "kart_parts": text}, Color.RED)
			kart.place(Vector3.ZERO, Vector3.FORWARD)
			var picks := KartTune.picks(text)
			var shown: Array = kart._model.find_children("wing*", "MeshInstance3D", true, false).filter(func(wing: Node3D) -> bool: return wing.visible)
			var wanted: String = Kart.WING_NAMES[picks[2]]
			if shown.map(func(wing: Node) -> String: return wing.name) != ([] if picks[2] == 0 and skin != "kart_formula" else [wanted]):
				fails.append("%s: aerofólio %s" % [text, shown])
			for wing: MeshInstance3D in shown:
				if range(wing.mesh.get_surface_count()).all(func(s: int) -> bool: return wing.mesh.surface_get_material(s) != paint):
					fails.append("%s: aerofólio sem a pintura do kart" % text)
			for key: String in kart._wheels:
				var wheel: MeshInstance3D = kart._wheels[key]
				if (wheel.mesh == kart._wheel_mesh[key]) != (picks[1] == 0):
					fails.append("%s: pneu errado em %s" % [text, key])
				# A folga é a do cubo, que na roda de fábrica passa do pneu.
				if not (stock[key] as AABB).grow(0.013).encloses(_wheel_box(wheel)) or _wheel_box(wheel).size.y < (stock[key] as AABB).size.y * 0.95:
					fails.append("%s: %s com %s, e a de fábrica %s" % [text, key, _wheel_box(wheel), stock[key]])
			var tune := KartTune.of(picks)
			if KartTune.NAMES.keys().any(func(k: String) -> bool: return kart.physics.tune.get(k) != tune.get(k)):
				fails.append("%s: a conta não é a das peças" % text)
		_check(fails.is_empty(), "%s: pneu, aerofólio e conta (%s)" % ["padrão" if skin.is_empty() else skin, "tudo certo" if fails.is_empty() else "; ".join(fails)])
	kart.free()
	await process_frame


## A caixa da roda no espaço do kart, com o giro e a escala dela.
func _wheel_box(wheel: MeshInstance3D) -> AABB:
	return Transform3D(Basis.from_scale(wheel.scale), Vector3.ZERO) * wheel.mesh.get_aabb()


func _run() -> void:
	var scene: Node3D = load("res://scenes/kart_match.tscn").instantiate()
	# Um kart só, sem bots no caminho; espera a contagem da largada.
	scene.racers = 1
	scene.track = "metropole"
	root.add_child(scene)
	await process_frame
	while scene._count > 0.0:
		await physics_frame
	var kart: Kart = scene.kart
	var pad: KartPad = scene.pad
	pad.set_process(false)
	_check(kart != null and kart.pilot != null, "a cena abre com o kart e o piloto")

	print("acelerando 5 s pela reta")
	var from := kart.global_position
	pad.gas = true
	await _frames(300)
	var moved := kart.global_position - from
	_check(moved.length() > 40.0, "andou %.1f m" % moved.length())
	_check(moved.z < 0.0, "para a frente da largada (-z)")
	_check(kart.global_position.y > -0.5 and kart.global_position.y < 1.0, "e segue no asfalto (y %.2f)" % kart.global_position.y)

	print("o minimapa")
	var map: KartMap = scene.map
	var box := Rect2(Vector2.ZERO, map.size)
	_check(Array(map._line).all(func(p: Vector2) -> bool: return box.has_point(p)), "a pista cabe na caixa (%s)" % map.size)
	var dot: Vector2 = map._spots[0]
	var off: float = Array(map._line).map(func(p: Vector2) -> float: return p.distance_to(dot)).min()
	_check(map._spots.size() == 1 and off < 4.0, "o ponto do jogador está em cima da pista (a %.1f px)" % off)
	_check(dot.distance_to(map._line[0]) > 5.0, "e saiu da largada com o kart")

	print("volante todo para a direita, contra a mureta, 6 s")
	var curve: Curve3D = scene.curve
	var worst := 0.0
	pad.steer = -1.0
	for i in 360:
		await physics_frame
		var p := kart.global_position
		var c := curve.get_closest_point(p)
		worst = maxf(worst, Vector2(p.x - c.x, p.z - c.z).length())
	# Fora da pista, volta à linha central.
	kart.global_position += Vector3(0.0, -8.0, 0.0)
	await _frames(3)
	_check(kart.global_position.y > -0.5, "caído, volta para a pista (y %.2f)" % kart.global_position.y)
	_check(worst < scene.road_width * 0.5, "o centro do kart nunca passou da mureta (máximo %.2f m do meio)" % worst)
	_check(kart.global_position.y > -0.5, "e não caiu da pista")

	print("desenho entre os ticks")
	var a: Vector3 = kart._prev.origin
	var b: Vector3 = kart._curr.origin
	_check(a.distance_to(b) > 0.01, "o kart andou no último tick")
	var mid := a.lerp(b, 0.5)
	_check(a.lerp(b, 0.0).is_equal_approx(a) and kart.smooth().origin.distance_to(mid) <= a.distance_to(b) * 0.51 + 0.001,
			"o desenho fica entre a posição do tick anterior e a do atual")

	await _probe_parts()

	print("o polegar escorrega do acelerador para o DRIFT")
	pad.steer = 0.0
	pad.drift = false
	pad.gas = false
	var buttons: Dictionary = pad._buttons()
	_touch(0, buttons["gas"][0], true)
	_check(pad.gas and not pad.drift, "tocar no ▲ acelera")
	_drag(0, buttons["drift"][0])
	_check(pad.drift and pad.gas, "escorregar até o DRIFT faz drift e continua acelerando")
	_drag(0, buttons["gas"][0])
	_check(pad.gas and not pad.drift, "e voltar ao ▲ solta o drift")
	_touch(0, buttons["gas"][0], false)
	_check(not pad.gas, "levantar o dedo solta tudo")

	await _probe_item_button(scene)

	print("a pergunta de sair para a corrida")
	pad.gas = true
	await _frames(60)
	scene.go_back()
	await _frames(2)
	var held_at := kart.global_position
	var held_time: float = scene.race.time
	await _frames(30)
	_check(kart.global_position.is_equal_approx(held_at), "o kart fica onde estava")
	_check(is_equal_approx(scene.race.time, held_time), "e o tempo também")
	scene._leave._dismiss()
	await _frames(30)
	_check(scene.race.time > held_time and not kart.global_position.is_equal_approx(held_at), "continuar solta os dois")
	scene.queue_free()
	await process_frame
	await _probe_app()
	await _probe_skins()

	if _failures == 0:
		print("OK — cena do kart.")
	else:
		printerr("%d teste(s) falharam." % _failures)
	quit(1 if _failures > 0 else 0)


## O botão do item, nos dois lugares, e a corrida sem itens.
func _probe_item_button(scene: Node3D) -> void:
	print("o botão do item")
	var pad: KartPad = scene.pad
	var kart: Kart = scene.kart
	_check(pad.item != KartItems.NONE, "de tanto andar, ele já pegou um na pista")
	for box: KartItems.Box in scene.items.boxes:
		box.wait = 999.0
	scene.items.held[0] = KartItems.NONE
	await _frames(2)
	_check(pad.item == KartItems.NONE and pad._buttons().has("item"), "com itens na corrida ele aparece, de mão vazia")
	for left: bool in [false, true]:
		pad.item_left = left
		var where := "ao lado do volante" if left else "perto do ▲"
		var buttons: Dictionary = pad._buttons()
		var keys: Array = buttons.keys()
		var apart: bool = keys.all(func(a: String) -> bool: return keys.all(func(b: String) -> bool:
			return a == b or buttons[a][0].distance_to(buttons[b][0]) > buttons[a][1] + buttons[b][1] + 6.0))
		var wheel: float = buttons["item"][0].distance_to(pad._wheel_center()) - pad.WHEEL_R - buttons["item"][1]
		_check(apart and wheel > 6.0 and Rect2(Vector2.ZERO, pad.size).grow(-buttons["item"][1]).has_point(buttons["item"][0]), "%s, cabe na tela e não encosta em nada" % where)
		scene.items.held[0] = KartItems.Kind.COFFEE
		kart.physics.boost_time = 0.0
		await _frames(2)
		_check(pad.item == KartItems.Kind.COFFEE and pad._icon != null, "mostra o que está na mão")
		if left:
			_touch(0, buttons["item"][0], true)
		else:
			_touch(0, buttons["gas"][0], true)
			_drag(0, buttons["item"][0])
		_check(pad.gas != left, "tocar nele também acelera" if not left else "tocar nele não acelera")
		await _frames(2)
		_check(kart.physics.boost_time > 0.0 and scene.items.held[0] == KartItems.NONE, "e usa o item")
		scene.items.held[0] = KartItems.Kind.COFFEE
		await _frames(5)
		_check(scene.items.held[0] == KartItems.Kind.COFFEE, "segurar o dedo não gasta o próximo")
		_touch(0, buttons["item"][0], false)
		scene.items.held[0] = KartItems.NONE
	pad.item_left = false
	kart.physics.boost_time = 0.0
	var plain: Node3D = load("res://scenes/kart_match.tscn").instantiate()
	plain.racers = 1
	plain.track = "metropole"
	plain.with_items = false
	root.add_child(plain)
	await process_frame
	_check(plain.items == null and plain._items_view == null and not plain.pad._buttons().has("item"), "desligados: sem caixa, sem botão")
	plain.queue_free()
	await process_frame


## Do catálogo ao prêmio. `Game` pelo nó: um `--script` não conhece os autoloads.
func _probe_app() -> void:
	print("no app")
	var game := root.get_node("Game")
	_check(game.games_in(&"esporte").has(&"kart"), "o kart está no catálogo, em Esporte")
	game.start_solo(&"kart")
	game.set_format(2, &"kart")
	var scene: Node3D = load("res://scenes/kart_match.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	_equals(scene.track, "salao", "a corrida abre na pista escolhida")
	var trips: Array = game.KART_TRACKS.map(func(entry: Dictionary) -> bool:
		return [false, true].all(func(on: bool) -> bool:
			var packed: int = game.kart_option(entry["value"], 2, 0xFFFFF, on)
			return [game.kart_track_of(packed), game.kart_level_of(packed), game.kart_seed_of(packed), game.kart_items_of(packed)] == [entry["value"], 2, 0x100000, on]))
	_check(trips.size() == 6 and trips.all(func(same: bool) -> bool: return same), "as seis pistas, o nível, a semente e os itens cabem no número da sala")
	_check(game.match_started_at > 0, "e conta como partida")
	game.match_started_at = 0  # daqui em diante nada entra no histórico do aparelho
	scene._count = 0.0
	# Na ordem de `ResultHeader.Mood`: 0 vitória, 1 empate, 2 derrota.
	var paid := []
	for place in range(1, 7):
		scene.race = KartRace.new(scene.curve.get_baked_length(), scene.racers)
		for i in place:
			scene.race.racers[i if i < place - 1 else scene.player].finish = 100.0 + i
		scene.race.time = 110.0
		scene._show_result()
		paid.append([scene._result_header.place, scene._result_header.mood])
	_equals(paid, [[1, 0], [2, 1], [3, 1], [4, 2], [5, 2], [6, 2]], "1º paga vitória, 2º e 3º empate, o resto derrota")
	scene._again()
	_check(not scene._result.visible and scene._count > 0.0, "correr de novo volta para a contagem")
	scene.queue_free()
	await process_frame


## Os karts da loja: modelo, pose e ícone de cada um, e a troca na hora de vestir.
func _probe_skins() -> void:
	print("karts da loja")
	var seat := Color("123456")
	var kart := Kart.new()
	kart.hold(true)
	root.add_child(kart)
	kart.dress({}, seat)
	_check(kart._paint != null and kart._paint.albedo_color == seat, "o padrão pega a cor do assento")
	for id: String in Cosmetics.of_slot(Cosmetics.KART):
		kart.dress({"kart": id}, seat)
		await process_frame
		var nodes := kart._model.find_children("*", "MeshInstance3D", true, false).map(func(n: Node) -> String: return n.name)
		nodes.sort()
		_equals(nodes, ["body", "column", "steer", "wheel_fl", "wheel_fr", "wheel_rl", "wheel_rr"] + (["wing"] if id == "kart_formula" else []) + ["wing_high", "wing_low"], "%s: todas as peças" % id)
		_check(kart._paint == null and kart._poses.size() == 3 and ResourceLoader.exists(Kart.SKINS + id + ".png"), "%s: cor fixa, três poses e ícone" % id)
	kart.dress({"kart": "kart_do_futuro"}, seat)
	_check(kart._source == Kart.DEFAULT and kart._paint != null, "kart que o app não conhece vira o padrão")
	kart.queue_free()
	await process_frame


func _equals(got: Variant, wanted: Variant, label: String) -> void:
	_check(got == wanted, label if got == wanted else "%s (obtido %s)" % [label, got])


func _touch(index: int, at: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = at
	event.pressed = pressed
	root.push_input(event, true)  # já nas coordenadas da base, sem a escala da janela


func _drag(index: int, at: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = at
	root.push_input(event, true)  # já nas coordenadas da base, sem a escala da janela


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _check(condition: bool, label: String) -> void:
	if condition:
		print("  ok  ", label)
	else:
		_failures += 1
		printerr("  FALHOU  ", label)
