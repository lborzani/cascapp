extends Node

## Folha de print do "Como jogar": os onze jogos, em pé e deitado.
##
##   godot --path . res://tests/rules_sheet.tscn
##
## Saem em `user://shots/regras_<jogo>_<orientação>.png`. Precisa de janela (pode
## ser escondida). Também conta as palavras e quantas telas a rolagem ocupa.
## `SHOT=truco` tira só os prints daquele jogo.

const ShotStage := preload("res://tests/shot_stage.gd")
const GAMES: Array[StringName] = [
	&"chess", &"checkers", &"battleship", &"ludo", &"monopoly", &"uno",
	&"truco", &"pool", &"bowling", &"kart", &"volley",
]
const SIZES := {"pe": Vector2i(432, 768), "deitado": Vector2i(1560, 720)}


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute("user://shots")
	var only := OS.get_environment("SHOT")
	for label: String in SIZES:
		var stage := ShotStage.make(self, SIZES[label])
		for id in GAMES:
			if only.is_empty() or only == String(id):
				for format in maxi(1, GameRulesDoc.load_for(id).formats.size()):
					await _shoot(stage, id, format, label)
		stage.queue_free()
	get_tree().quit()


func _shoot(stage: SubViewport, id: StringName, format: int, label: String) -> void:
	var host := Control.new()
	host.theme = AppTheme.shared()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	stage.add_child(host)
	var page := RulesPage.open(host, id, format)
	await get_tree().create_timer(0.5).timeout
	await RenderingServer.frame_post_draw
	ShotStage.save(stage, "user://shots/regras_%s%s_%s.png" % [id, "_%d" % format if format > 0 else "", label])
	var scroll := page._content.get_parent() as ScrollContainer
	print("%s %d %s: %d palavras, %.1f telas" % [
		id, format, label, _words(page._content), page._content.size.y / scroll.size.y,
	])
	var details := page._content.get_node_or_null(^"Details") as Button
	if details != null:
		details.pressed.emit()
		await get_tree().create_timer(0.2).timeout
		await RenderingServer.frame_post_draw
		ShotStage.save(stage, "user://shots/regras_%s%s_%s_detalhes.png" % [id, "_%d" % format if format > 0 else "", label])
	host.free()


## Só o que está à vista: o que mora fechado não é texto para ler.
func _words(node: Node) -> int:
	var count := 0
	if node is Label and node.is_visible_in_tree():
		count += (node as Label).text.split(" ", false).size()
	for child in node.get_children():
		count += _words(child)
	return count
