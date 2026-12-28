extends Node

## O busto do avatar no lugar da foto, e o editor das cores, com autoloads.
##
##   godot --headless --path . res://tests/avatar_bust_probe.tscn
##
## Sem tela o busto não é renderizado (a textura fica vazia): aqui se confere o
## caminho até a bolacha. O busto de verdade aparece nos prints (`screen_sheet`).

var _failures := 0


func _ready() -> void:
	_probe_textures()
	_probe_blank()
	_probe_portrait()
	await _probe_panel()
	if _failures == 0:
		print("OK — busto do avatar consistente.")
	else:
		printerr("%d teste(s) falharam." % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _probe_textures() -> void:
	print("textura")
	var plain := {}
	var curly := {"hair": "hair_curly"}
	_check(AvatarBust.texture(plain) == AvatarBust.texture({}), "o mesmo visual dá a mesma textura")
	_check(AvatarBust.texture(curly) != AvatarBust.texture(plain), "outro cabelo, outra textura")
	_check(AvatarBust.texture({"top_color": "top_color_2"}) != AvatarBust.texture(plain), "outra cor de camiseta, outra textura")
	_check(AvatarBust.texture({"bottom": "bottom_shorts", "shoes": "shoes_boots"}) == AvatarBust.texture(plain),
		"calça e calçado não entram no busto: a mesma textura")
	_check(AvatarBust.texture({"hair": "hair_short", "ball": "ball_wood"}) == AvatarBust.texture(plain),
		"o padrão escrito ou omitido, e item que não é do avatar, dão a mesma textura")


## O navegador às vezes gravava o busto vazio, e ele ficava assim para sempre.
func _probe_blank() -> void:
	print("busto vazio")
	var look := {"hair": "hair_bun", "top_color": "top_color_3"}
	var path := "%s/%s.png" % [AvatarBust.DIR, AvatarBust.key_of(look)]
	var kept := FileAccess.get_file_as_bytes(path)
	DirAccess.make_dir_recursive_absolute(AvatarBust.DIR)
	var image := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	image.save_png(path)
	_check(AvatarBust.texture(look).get_width() == 1, "o PNG vazio do disco não vale")
	AvatarBust._textures.erase(AvatarBust.key_of(look))
	image.set_pixel(1, 1, Color.RED)
	image.save_png(path)
	_check(AvatarBust.texture(look).get_width() == 4, "o desenhado vale")
	AvatarBust._textures.erase(AvatarBust.key_of(look))
	if kept.is_empty():
		DirAccess.remove_absolute(path)
	else:
		FileAccess.open(path, FileAccess.WRITE).store_buffer(kept)


func _probe_portrait() -> void:
	print("retrato")
	var look := {"hair": "hair_bun", "skin": "skin_5"}
	_check(Account.portrait("", "", look) == null, "sem conta, a bolacha fica com a inicial")
	_check(Account.portrait("abc123", "", look) == AvatarBust.texture(look), "conta sem foto: o busto do visual dela")
	# A foto já baixada (sem rede no teste): a do cache de fotos dos outros.
	var downloaded := ImageTexture.create_from_image(Image.create(2, 2, false, Image.FORMAT_RGBA8))
	Account._remote["foto.webp"] = downloaded
	_check(Account.portrait("abc123", "foto.webp", look) == downloaded, "conta com foto: a foto, nunca o busto")
	Account._remote.erase("foto.webp")
	var photo := Account.local_avatar()
	if photo != null:
		_check(Account.local_portrait() == photo, "a minha, com foto: a foto")
	else:
		_check(Account.local_portrait() == AvatarBust.texture(Account.look), "a minha, sem foto: o busto do meu visual")


func _probe_panel() -> void:
	print("editor")
	var panel := AvatarPanel.new()
	add_child(panel)
	await get_tree().process_frame
	for row: Array in AvatarPanel.ROWS:
		var slot: String = row[0]
		_check(panel._swatches[slot].size() == (Cosmetics.COLORS[slot] as Array).size(),
			"%s: uma cor por tom da paleta (%d)" % [row[1], panel._swatches[slot].size()])
	_check(panel._preview.photo == AvatarBust.texture(Account.look), "a prévia começa no visual da conta")
	(panel._swatches[Cosmetics.SKIN][3] as Button).pressed.emit()
	await get_tree().process_frame
	_check(panel.draft.get(Cosmetics.SKIN) == "skin_3", "tocar numa cor troca o visual da prévia")
	_check(panel._preview.photo == AvatarBust.texture(panel.draft), "e o busto da prévia junto")
	var ring: StyleBoxFlat = (panel._swatches[Cosmetics.SKIN][3] as Button).get_theme_stylebox("normal")
	_check(ring.border_color == AppTheme.ACCENT, "com o anel na cor escolhida")
	panel.close()


func _check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   %s" % label)
	else:
		_failures += 1
		printerr("  FAIL %s" % label)
