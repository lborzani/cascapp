extends Node

## Um print da partida de truco, para julgar a tela sem jogar.
##
##   godot --path . res://tests/truco_shot.tscn -- --seats=4 --size=432x768
##
## Salva em user://truco_screen_<assentos>_<largura>x<altura>.png (ou em
## `--out=caminho`). A mesa é armada à mão: uma vaza já feita, o truco aceito e
## cartas na mesa — o que um baralho sorteado mostra só de vez em quando.

const Stage := preload("res://tests/shot_stage.gd")


func _ready() -> void:
	Game.start_solo(Game.TRUCO)
	Game.table_size = 4
	var physical := Vector2i(432, 768)
	var out := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seats="):
			Game.table_size = int(arg.trim_prefix("--seats="))
		elif arg.begins_with("--size="):
			var parts := arg.trim_prefix("--size=").split("x")
			physical = Vector2i(int(parts[0]), int(parts[1]))
		elif arg.begins_with("--out="):
			out = arg.trim_prefix("--out=")
	var stage := Stage.make(self, physical)
	var scene := preload("res://scenes/truco_match.tscn").instantiate()
	stage.add_child(scene)
	await get_tree().process_frame

	var C := TrucoRules
	var seats := C.seats_of(scene._state)
	var state: MatchState = scene._state
	scene._bot_seats = PackedInt32Array()
	# Vira 6 de copas: manilha é o 7.
	state.meta[C.VIRA] = C.card(C.Suit.COPAS, 2)
	state.meta[C.SCORE] = PackedInt32Array([7, 9])
	state.meta[C.VALUE] = 3
	state.meta[C.LAST_RAISER] = 1
	state.meta[C.ROUNDS] = PackedInt32Array([0])
	state.meta[C.hand_key(0)] = PackedInt32Array([C.card(C.Suit.PAUS, 3), C.card(C.Suit.ESPADAS, 9), C.card(C.Suit.OUROS, 5)])
	var table := PackedInt32Array()
	table.resize(seats)
	table.fill(-1)
	if seats == 4:
		state.meta[C.hand_key(1)] = PackedInt32Array([C.card(0, 0), C.card(0, 1)])
		state.meta[C.hand_key(2)] = PackedInt32Array([C.card(1, 0), C.card(1, 1)])
		state.meta[C.hand_key(3)] = PackedInt32Array([C.card(2, 0), C.card(2, 1)])
		table[1] = C.card(C.Suit.OUROS, 8)
		table[2] = C.card(C.Suit.COPAS, 6)
		table[3] = C.card(C.Suit.ESPADAS, 3)
		state.meta[C.LEADER] = 1
	else:
		state.meta[C.hand_key(1)] = PackedInt32Array([C.card(0, 0), C.card(0, 1)])
		table[1] = C.card(C.Suit.OUROS, 8)
		state.meta[C.LEADER] = 1
	state.meta[C.TABLE] = table
	state.meta[C.TURN] = 0
	state.meta[C.PHASE] = C.Phase.PLAY
	scene._refresh()

	await get_tree().create_timer(0.6).timeout
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	if out.is_empty():
		out = "user://truco_screen_%d_%dx%d.png" % [seats, physical.x, physical.y]
	Stage.save(stage, out)
	print("ok — %s" % out)
	get_tree().quit()
