extends Control

## O baralho do truco inteiro numa folha, para julgar o desenho das cartas.
##
##   godot --path . res://tests/truco_deck_sheet.tscn -- --out=/caminho/folha.png
##
## Uma linha por naipe, os valores na ordem do truco. A primeira coluna da
## última linha sai com a marca de manilha, e a última carta sai apagada: as
## duas variações que a mesa usa.

const CARD := 132.0
const GAP := 12.0


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var width := TrucoCardArt.width_for(CARD)
	get_window().size = Vector2i(int((width + GAP) * 10 + GAP), int((CARD + GAP) * 4 + GAP))
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			get_viewport().get_texture().get_image().save_png(arg.trim_prefix("--out="))
	get_tree().quit()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), AppTheme.BACKGROUND)
	var width := TrucoCardArt.width_for(CARD)
	for suit in TrucoRules.SUIT_COUNT:
		for rank in TrucoRules.RANK_COUNT:
			var center := Vector2(GAP + width * 0.5 + rank * (width + GAP), GAP + CARD * 0.5 + suit * (CARD + GAP))
			var last := suit == TrucoRules.SUIT_COUNT - 1
			TrucoCardArt.draw_card(
				self, TrucoRules.card(suit, rank), center, CARD, 0.0,
				last and rank == TrucoRules.RANK_COUNT - 1, 1.0, Color(0, 0, 0, 0), last and rank == 0
			)
