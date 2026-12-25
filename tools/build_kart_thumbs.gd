extends SceneTree

## Gera a miniatura de cada pista do kart (`assets/kart/tracks/<pista>.png`), que a
## folha do jogo mostra: um instante da corrida dos bots, sem os controles.
## Rodar de novo depois de mudar uma pista:
##
##   godot --path . --resolution 1200x800 --fixed-fps 60 --script res://tools/build_kart_thumbs.gd
##
## Com nomes de pistas depois de `--`, só elas.
## Precisa de janela (com `--headless` a imagem sai preta).

const SIZE := Vector2i(300, 200)
## O segundo da corrida em que cada pista mostra mais a cara dela.
const MOMENTS := {"metropole": 27.0, "orla": 1.5, "salao": 1.5, "serra": 40.0, "parque": 6.0, "vila": 1.5, "fliperama": 4.0}


func _initialize() -> void:
	_run()


func _run() -> void:
	var only := OS.get_cmdline_user_args()
	for track: String in MOMENTS:
		if not only.is_empty() and track not in only:
			continue
		var scene: Node3D = load("res://scenes/kart_match.tscn").instantiate()
		scene.track = track
		scene.autopilot = true
		scene.level = 1
		scene.race_seed = 1
		root.add_child(scene)
		await process_frame
		while scene.race.time < MOMENTS[track]:
			await process_frame
		for layer: CanvasLayer in scene.find_children("*", "CanvasLayer", true, false):
			layer.visible = false
		await process_frame
		await RenderingServer.frame_post_draw
		var shot := root.get_texture().get_image()
		# O centro da janela na proporção da miniatura, qualquer que seja a janela.
		var ratio := float(SIZE.x) / SIZE.y
		var crop := Vector2i(mini(shot.get_width(), int(shot.get_height() * ratio)), 0)
		crop.y = int(crop.x / ratio)
		shot = shot.get_region(Rect2i((shot.get_size() - crop) / 2, crop))
		shot.resize(SIZE.x, SIZE.y, Image.INTERPOLATE_LANCZOS)
		shot.save_png("res://assets/kart/tracks/%s.png" % track)
		print(track)
		scene.free()
	quit()
