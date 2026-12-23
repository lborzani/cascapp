class_name NameTag
extends Label3D

## O nome de uma pessoa em cima do kart ou do jogador dela, sempre de frente para a câmera.


func _init() -> void:
	billboard = BaseMaterial3D.BILLBOARD_ENABLED
	pixel_size = 0.008
	font = AppTheme.font(800)
	font_size = 40
	outline_size = 12
