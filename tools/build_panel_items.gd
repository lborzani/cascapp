extends SceneTree

## Escreve os nomes dos itens da loja para o painel de administração
## (`pocketbase/pb_public/admin/items.json`): `{id: "Bola Neon"}`. O servidor só
## conhece os ids. Rodar depois de mexer no `Cosmetics.ITEMS` (o `ui_kit_probe`
## cobra):
##
##   godot --headless --path . --script res://tools/build_panel_items.gd

const OUT := "res://pocketbase/pb_public/admin/items.json"


func _init() -> void:
	FileAccess.open(OUT, FileAccess.WRITE).store_string(text())
	print("ok ", OUT)
	quit()


## Os de testador ficam de fora: não são prêmio de missão.
static func text() -> String:
	var names := {}
	for id: String in Cosmetics.ITEMS:
		if not Cosmetics.ITEMS[id].get("testers", false):
			names[id] = Cosmetics.label_of(id)
	return JSON.stringify(names, "\t") + "\n"
