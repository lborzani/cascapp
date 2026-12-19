extends Node

## O baralho do truco inteiro numa folha, para julgar o desenho das cartas.
##
##   godot --path . res://tests/truco_deck_sheet.tscn -- --out=/caminho/folha.png
##
## Uma linha por naipe, os valores na ordem do truco. A primeira carta da última
## linha sai com a marca de manilha, e a última sai apagada: as duas variações
## que a mesa usa. Desenhada num `SubViewport` do tamanho da folha, e não na
## janela: a janela estica tudo a partir do palco de 432×768 do app.

const CARD := 200.0
const GAP := 16.0


func _ready() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var width := TrucoCardArt.width_for(CARD)
	var stage := SubViewport.new()
	stage.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	stage.size = Vector2i(int((width + GAP) * 10 + GAP), int((CARD + GAP) * 4 + GAP))
	add_child(stage)
	var sheet := Control.new()
	sheet.size = Vector2(stage.size)
	sheet.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	sheet.draw.connect(_draw_sheet.bind(sheet))
	stage.add_child(sheet)
	for _frame in 3:
		await RenderingServer.frame_post_draw
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			stage.get_texture().get_image().save_png(arg.trim_prefix("--out="))
	get_tree().quit()


func _draw_sheet(sheet: Control) -> void:
	sheet.draw_rect(Rect2(Vector2.ZERO, sheet.size), AppTheme.BACKGROUND)
	var width := TrucoCardArt.width_for(CARD)
	for suit in TrucoRules.SUIT_COUNT:
		for rank in TrucoRules.RANK_COUNT:
			var center := Vector2(GAP + width * 0.5 + rank * (width + GAP), GAP + CARD * 0.5 + suit * (CARD + GAP))
			var last := suit == TrucoRules.SUIT_COUNT - 1
			TrucoCardArt.draw_card(
				sheet, TrucoRules.card(suit, rank), center, CARD, 0.0,
				last and rank == TrucoRules.RANK_COUNT - 1, 1.0, Color(0, 0, 0, 0), last and rank == 0
			)
