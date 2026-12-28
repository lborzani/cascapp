extends SceneTree

## Os componentes base do tema Mesa Viva, sem autoload e sem GPU.
##
##   godot --headless --path . --script res://tests/ui_kit_probe.gd
##
## O que se verifica aqui é o que dá para verificar sem enxergar pixel: que as
## fontes são as embarcadas e têm os acentos do português, que as cores de texto
## passam no contraste, que o tema entrega as variações que as telas pedem, e a
## geometria e o comportamento de cada componente. O que só a imagem prova — que
## peças e cartas não mudaram — é conferido por `tests/image_diff.gd`.

var _failures := 0


func _initialize() -> void:
	_run()


## Um quadro antes dos testes: os que montam nós precisam da árvore pronta, e
## dentro de `_initialize` ela ainda não resolve tema — um rótulo devolvia a cor
## padrão da engine, e uma asserção de "diferente de" passava por acaso.
func _run() -> void:
	await process_frame
	_probe_fonts()
	_probe_palette()
	_probe_theme()
	_probe_coaster()
	_probe_paper()
	_probe_segments()
	_probe_scene_palette()
	_probe_tabs()
	await _probe_tabs_wide()
	_probe_seats()
	_probe_code_input()
	_probe_player_tag()
	await _probe_banner()
	_probe_rules_docs()
	_probe_table_rules()
	await _probe_rules_page()
	_probe_panel_items()
	if _failures == 0:
		print("OK — kit de interface consistente.")
	else:
		printerr("%d teste(s) falharam." % _failures)
	quit(1 if _failures > 0 else 0)


func _probe_fonts() -> void:
	print("fontes")
	var body := AppTheme.font(400)
	var bold := AppTheme.font(700)
	var display := AppTheme.display()
	var mono := AppTheme.mono()
	var wght := TextServerManager.get_primary_interface().name_to_tag("wght")
	_check(
		body is FontVariation and (body as FontVariation).base_font.resource_path.ends_with("Nunito-Variable.ttf"),
		"corpo é a Nunito"
	)
	_check(
		int((bold as FontVariation).variation_opentype.get(wght, 0))
			> int((body as FontVariation).variation_opentype.get(wght, 0)),
		"e o negrito pesa mais que o corpo"
	)
	_check(
		display is FontVariation and (display as FontVariation).base_font.resource_path.ends_with("Fredoka-Variable.ttf"),
		"display é uma variação da Fredoka"
	)
	_equals(int((display as FontVariation).variation_opentype.get(wght, 0)), 700, "no peso mais alto que ela tem")
	_check(
		mono is FontFile and mono.resource_path.ends_with("IBMPlexMono-SemiBold.ttf"),
		"mono é a IBM Plex Mono"
	)
	_check(AppTheme.legacy_font(700) is SystemFont, "a fonte antiga continua disponível para o que é protegido")
	_check(AppTheme.font(700) == AppTheme.font(700), "fontes em cache: a mesma instância a cada chamada")
	var spare := AppTheme.symbols()
	var signs := "".join(ChatLog.EMOTES) + "".join(TrucoRules.SUIT_SYMBOLS) + "→↔⇄▲▴▼▾★✓"
	for signal_shown: Array in TrucoRules.SIGNALS:
		signs += str(signal_shown[0])
	for sign_used: String in signs:
		_check(
			spare.any(func(one: Font) -> bool: return one.has_char(sign_used.unicode_at(0))),
			"a fonte reserva do navegador tem '%s'" % sign_used
		)
	for letter: String in ["ç", "ã", "é", "ô", "Ú"]:
		var code := letter.unicode_at(0)
		_check(
			body.has_char(code) and display.has_char(code) and mono.has_char(code),
			"as três famílias têm '%s'" % letter
		)


func _probe_palette() -> void:
	print("paleta")
	_equals(AppTheme.BACKGROUND, Color("15122b"), "fundo é a noite")
	_equals(AppTheme.ACCENT, Color("c8f53c"), "destaque é o limão")
	_equals(AppTheme.BOARD_LIGHT, Color("e9e4ff"), "casa clara do tabuleiro é violeta")
	_equals(AppTheme.BOARD_DARK, Color("8672e0"), "e a escura também")
	_equals(AppTheme.BOARD_FRAME, AppTheme.SURFACE_HIGH, "moldura do tabuleiro é um degrau de superfície")
	_equals(AppTheme.WATER, Color("1b6393"), "o mar é o azul do protótipo")
	_equals(AppTheme.LAST_MOVE, Color("ddf08a"), "o último lance é limão claro")
	_equals(AppTheme.PREMOVE, Color("39c6ff"), "o lance planejado é ciano")
	var text_pairs := [
		["TEXT", AppTheme.TEXT, "BACKGROUND", AppTheme.BACKGROUND],
		["TEXT_DIM", AppTheme.TEXT_DIM, "BACKGROUND", AppTheme.BACKGROUND],
		["TEXT_DIM", AppTheme.TEXT_DIM, "SURFACE", AppTheme.SURFACE],
		["ACCENT_INK", AppTheme.ACCENT_INK, "ACCENT", AppTheme.ACCENT],
		["ACCENT", AppTheme.ACCENT, "BACKGROUND", AppTheme.BACKGROUND],
		["DANGER", AppTheme.DANGER, "BACKGROUND", AppTheme.BACKGROUND],
		["PAPER_INK", AppTheme.PAPER_INK, "PAPER", AppTheme.PAPER],
	]
	for pair: Array in text_pairs:
		var ratio := AppTheme.contrast(pair[1], pair[3])
		_check(ratio >= 4.5, "%s sobre %s legível como texto (%.1f:1)" % [pair[0], pair[2], ratio])
	# As duas casas têm de se distinguir entre si, e a marca do último lance da casa.
	_check(AppTheme.contrast(AppTheme.BOARD_LIGHT, AppTheme.BOARD_DARK) >= 3.0, "casa clara e escura se distinguem")
	_check(AppTheme.LAST_MOVE != AppTheme.ACCENT, "o último lance não é a cor de ação")
	# As skins da loja (`Cosmetics`, encaixe `board`). O limiar das casas é mais
	# baixo que o do padrão: madeira e doces vivem de cor, não de claro e escuro.
	_equals(Cosmetics.board_skin({}), Cosmetics.DEFAULT_BOARD, "sem skin, o tabuleiro do tema")
	_equals(Cosmetics.board_skin({Cosmetics.BOARD: "board_nada"}), Cosmetics.DEFAULT_BOARD, "skin desconhecida cai no padrão")
	for id in Cosmetics.of_slot(Cosmetics.BOARD):
		var skin := Cosmetics.board_skin({Cosmetics.BOARD: id})
		var squares := AppTheme.contrast(skin["light"], skin["dark"])
		_check(squares >= 1.8, "%s: casas se distinguem (%.1f:1)" % [id, squares])
		var gap := minf(_rgb_gap(skin["last"], skin["light"]), _rgb_gap(skin["last_dark"], skin["dark"]))
		_check(gap >= 0.15, "%s: o último lance aparece nas duas casas (%.2f)" % [id, gap])
		# O rei em xeque pulsa em `DANGER` sobre a casa (`BoardView._draw_check`): num
		# tabuleiro vermelho ele sumiria. No pico são o fundo e o círculo somados.
		var alarm := 1.0 - 0.5 * (1.0 - 0.16)
		for square: Color in [skin["light"], skin["dark"]]:
			var lit := _rgb_gap(square, square.lerp(AppTheme.DANGER, alarm))
			_check(lit >= 0.15, "%s: o xeque aparece na casa (%.2f)" % [id, lit])
		var frame: Color = skin["frame"]
		var coordinates := AppTheme.contrast(frame.blend(Color(AppTheme.TEXT, 0.55)), frame)
		_check(coordinates >= 3.0, "%s: coordenadas leem na moldura (%.1f:1)" % [id, coordinates])
		_check(not Cosmetics.ITEMS[id].has("texture") or skin["texture"] is Texture2D, "%s: a textura carrega" % id)
	# Baralhos do Uno: a moldura separa a carta de qualquer cor de jogo, e a mancha
	# do verso aparece no corpo dele.
	for id in Cosmetics.of_slot(Cosmetics.DECK):
		var deck := Cosmetics.deck_of({Cosmetics.DECK: id})
		var weakest := 99.0
		for body: Color in UnoCardArt.COLORS + [UnoCardArt.WILD_BODY]:
			weakest = minf(weakest, AppTheme.contrast(deck["paper"], body))
		_check(weakest >= 1.25, "%s: a moldura se separa de toda cor (%.2f:1)" % [id, weakest])
		var spot := AppTheme.contrast(deck["spot"], deck["back"])
		_check(spot >= 2.0, "%s: a mancha do verso aparece (%.1f:1)" % [id, spot])
	# Peças do Metrópole: toda forma da loja monta e cabe na casa, como as seis de
	# sempre (largura do pedestal com folga; altura de um brinquedo de mesa).
	for id in Cosmetics.of_slot(Cosmetics.TOKEN):
		var shape := Cosmetics.token_of({Cosmetics.TOKEN: id})
		_check(MonopolyToken.SHAPES.has(shape), "%s: a forma existe" % id)
		var token := MonopolyToken.build(0, Color.RED, shape)
		var bounds := _bounds_of(token, Transform3D.IDENTITY)
		var reach := MonopolyToken.BASE_RADIUS * 1.25
		_check(
			bounds.position.x >= -reach and bounds.end.x <= reach and bounds.position.z >= -reach and bounds.end.z <= reach,
			"%s: cabe na base (%s)" % [id, bounds]
		)
		_check(bounds.end.y <= 0.55, "%s: altura de peça (%.2f)" % [id, bounds.end.y])
		token.free()
	# Perfil: moldura, título e cor do nome.
	_equals(Cosmetics.frame_of({"frame": "frame_laurel"}), "laurel", "a moldura dos louros")
	_equals(Cosmetics.frame_of({"frame": "frame_nada"}), "", "moldura desconhecida, nenhuma")
	_equals(Cosmetics.title_of({"title": "title_strike"}), "Strike!", "o título é o texto do catálogo")
	_check(ProfileStyle.title_label({}) == null, "sem título, nenhum rótulo")
	var painted := Label.new()
	ProfileStyle.paint_name(painted, {"name_color": "name_ruby"})
	_equals(painted.get_theme_color("font_color"), Color("ff5a7a"), "o nome em rubi")
	ProfileStyle.paint_name(painted, {"name_color": "name_rainbow"})
	_check(painted.material == ProfileStyle.rainbow_material(), "e o arco-íris pelo shader")
	ProfileStyle.paint_name(painted, {"name_color": "name_pioneer"})
	_check(painted.material == ProfileStyle.material_of(ProfileStyle.PIONEER_TEXT), "e o dos testadores pelo dele")
	painted.free()
	for id in Cosmetics.of_slot(Cosmetics.BANNER):
		_check((Cosmetics.ITEMS[id]["colors"] as Array).size() >= 2, "%s: a capa tem degradê" % id)
	# Animados: só as molduras e as capas que se mexem gastam quadro.
	_check(Coaster.animated("rainbow") and Coaster.animated("neon") and not Coaster.animated("gold"), "o arco-íris e o neon se mexem, o ouro não")
	_check(ProfileCover.animated(Cosmetics.ITEMS["banner_aurora"]) and not ProfileCover.animated(Cosmetics.ITEMS["banner_sunset"]), "a aurora se mexe, o pôr do sol não")
	# Os de testador: animados, e o título com brilho.
	_check(Coaster.animated("pioneer") and ProfileCover.animated(Cosmetics.ITEMS["banner_pioneer"]), "moldura e capa dos testadores se mexem")
	var shiny := ProfileStyle.title_label({"title": "title_pioneer"})
	var plain := ProfileStyle.title_label({"title": "title_strike"})
	_check(shiny.material != null and plain.material == null, "só o título de testador brilha")
	shiny.free()
	plain.free()
	_equals(ProfileStyle.pioneer_color(1.0), ProfileStyle.pioneer_color(0.0), "o ciclo de cores fecha a volta")
	for constellation: Dictionary in ProfileCover.CONSTELLATIONS:
		var count: int = constellation["stars"].size()
		for line: Vector2i in constellation["lines"]:
			_check(line.x < count and line.y < count, "a linha %s liga estrelas que existem" % line)
	var moving := Coaster.new()
	moving.frame = "rainbow"
	var still := Coaster.new()
	still.frame = "gold"
	root.add_child(moving)
	root.add_child(still)
	_check(moving.is_processing() and not still.is_processing(), "só a bolacha da moldura animada processa")
	moving.free()
	still.free()
	# O nome dos testadores mexe dentro da partida: a etiqueta se redesenha.
	var shining_tag := PlayerTag.new()
	shining_tag.look = {"name_color": "name_pioneer"}
	var plain_tag := PlayerTag.new()
	plain_tag.look = {"name_color": "name_gold"}
	root.add_child(shining_tag)
	root.add_child(plain_tag)
	_check(shining_tag.is_processing() and not plain_tag.is_processing(), "só a etiqueta do nome dos testadores processa")
	shining_tag.look = {}
	_check(not shining_tag.is_processing(), "e para quando o nome deixa de ser o dele")
	shining_tag.free()
	plain_tag.free()
	# Tacos: cada um carrega a textura inteira do taco desenrolado.
	_equals(Cosmetics.cue_skin({"cue": "cue_nada"}), {}, "taco desconhecido é o de sempre")
	for id in Cosmetics.of_slot(Cosmetics.CUE):
		var cue := Cosmetics.cue_skin({"cue": id})
		_check(cue.get("art") is Texture2D and (cue["art"] as Texture2D).get_size() == Vector2(1024, 128), "%s: a textura do taco carrega" % id)
	# Acabamentos das peças: geram todas as peças dos dois jogos a partir dos SVGs
	# crus, uma vez só, e as brancas continuam diferentes das pretas.
	var kinds := [Board.Kind.PAWN, Board.Kind.KNIGHT, Board.Kind.BISHOP, Board.Kind.ROOK,
		Board.Kind.QUEEN, Board.Kind.KING, Board.Kind.MAN, Board.Kind.DAME]
	var knight := Board.piece(Board.Side.WHITE, Board.Kind.KNIGHT)
	_check(PieceRenderer.styled_texture(knight, {"finish": "finish_nada"}) == null, "acabamento desconhecido não gera nada")
	# Conjuntos de peças: as doze do xadrez em cada um, sozinhas e com cada
	# acabamento; as pedras de damas não mudam de formato.
	var chess_kinds := kinds.slice(0, 6)
	var finishes: Array[String] = [""]
	finishes.append_array(Cosmetics.of_slot(Cosmetics.FINISH))
	_check(PieceRenderer.styled_texture(knight, {"pieces": "pieces_nada"}) == null, "conjunto desconhecido fica nas peças de sempre")
	_check(PieceRenderer.styled_texture(Board.piece(Board.Side.WHITE, Board.Kind.MAN), {"pieces": "pieces_minimal"}) == null, "as damas não mudam de formato")
	for set in Cosmetics.of_slot(Cosmetics.PIECES):
		var made := 0
		for finish in finishes:
			for kind in chess_kinds:
				for side in [Board.Side.WHITE, Board.Side.BLACK]:
					var texture := PieceRenderer.styled_texture(Board.piece(side, kind), {"pieces": set, "finish": finish})
					if texture != null and texture.get_size() == Vector2(288, 288):
						made += 1
		_equals(made, chess_kinds.size() * 2 * finishes.size(), "%s: as doze peças, sozinhas e com cada acabamento" % set)
		_check(PieceRenderer.styled_texture(knight, {"pieces": set}) != PieceRenderer._texture(knight), "%s: o cavalo é outro desenho" % set)
	for id in Cosmetics.of_slot(Cosmetics.FINISH):
		var made := 0
		for kind in kinds:
			for side in [Board.Side.WHITE, Board.Side.BLACK]:
				var texture := PieceRenderer.styled_texture(Board.piece(side, kind), {"finish": id})
				if texture != null and texture.get_size() == Vector2(288, 288):
					made += 1
		_equals(made, kinds.size() * 2, "%s: as peças dos dois jogos, nos dois lados" % id)
		_check(PieceRenderer.styled_texture(knight, {"finish": id}) == PieceRenderer.styled_texture(knight, {"finish": id}), "%s: a segunda vez vem do cache" % id)
		# O corpo é o que diz a cor da peça; o contorno de uma é claro e o da outra
		# escuro, e por isso fica fora da comparação.
		var white_paint := Cosmetics.finish_paint(id, Board.Side.WHITE)
		var black_paint := Cosmetics.finish_paint(id, Board.Side.BLACK)
		var gap := _rgb_gap(_mean_paint(white_paint["body"]), _mean_paint(black_paint["body"]))
		_check(gap >= 0.3, "%s: brancas e pretas se distinguem (%.2f)" % [id, gap])
		for paint: Dictionary in [white_paint, black_paint]:
			var edge := _rgb_gap(_mean_paint(paint["body"]), Color(paint["line"]))
			_check(edge >= 0.3, "%s: o contorno se destaca do corpo (%.2f)" % [id, edge])
	var line := AppTheme.contrast(AppTheme.BACKGROUND.blend(AppTheme.LINE), AppTheme.BACKGROUND)
	_check(line >= 3.0, "LINE contorna coisa tocável (%.1f:1)" % line)


func _probe_theme() -> void:
	print("tema")
	var theme := AppTheme.build()
	for variation: String in ["PrimaryButton", "ChipButton", "ChipSelected", "AccentButton",
			"SuccessSolidButton", "DangerButton", "NavItem", "IconButton",
			"GhostButton", "Segment", "SegmentSelected"]:
		_equals(String(theme.get_type_variation_base(variation)), "Button", "%s é variação de botão" % variation)
	for variation: String in ["Display", "Title", "Subtitle", "Greeting", "SectionHeader", "Caption", "PairingCode", "Mono"]:
		_equals(String(theme.get_type_variation_base(variation)), "Label", "%s é variação de rótulo" % variation)
	for variation: String in ["Card", "QuietCard"]:
		_equals(String(theme.get_type_variation_base(variation)), "PanelContainer", "%s é variação de painel" % variation)
	_check(theme.get_font("font", "Button") == AppTheme.display(900), "botão fala com a voz do letreiro")
	_equals(theme.get_color("font_color", "PrimaryButton"), AppTheme.ACCENT_INK, "placa limão com tinta escura")
	var plate := theme.get_stylebox("normal", "PrimaryButton") as StyleBoxFlat
	_check(plate != null and plate.border_width_bottom == AppTheme.PLATE_EDGE, "a placa tem a borda de baixo")
	var pressed := theme.get_stylebox("pressed", "PrimaryButton") as StyleBoxFlat
	_check(pressed != null and pressed.border_width_bottom == 0, "e afunda quando pressionada")
	var ghost := theme.get_stylebox("normal", "GhostButton") as StyleBoxFlat
	_check(ghost != null and ghost.bg_color == AppTheme.SURFACE_HIGH, "botão secundário é um degrau de superfície")
	_check(theme.get_font("font", "PairingCode") == AppTheme.mono(600), "código da sala em mono")
	_equals(theme.get_color("font_color", "SegmentSelected"), AppTheme.ACCENT_INK, "segmento marcado com tinta escura")
	_equals(theme.default_font_size, AppTheme.SIZE_BODY, "corpo em 16")


func _probe_coaster() -> void:
	print("bolacha")
	_equals(Coaster.initial_of("Casqueta"), "C", "inicial do nome")
	_equals(Coaster.initial_of("k'rec@"), "K", "maiúscula, mesmo com símbolo no nome")
	_equals(Coaster.initial_of("  bia"), "B", "espaço antes não conta")
	_equals(Coaster.initial_of("érica"), "É", "acento vira maiúsculo")
	_equals(Coaster.initial_of("@@"), "?", "sem letra, interrogação")
	_equals(Coaster.initial_of("7 Belo"), "7", "número vale")
	_equals(Coaster.ink_for(AppTheme.COASTER), AppTheme.TEXT, "tinta clara sobre a bolacha escura")
	_equals(Coaster.ink_for(AppTheme.PAPER), AppTheme.PAPER_INK, "tinta escura sobre papel")
	_equals(Coaster.ink_for(AppTheme.ACCENT), AppTheme.PAPER_INK, "e sobre o limão")
	var coaster := Coaster.new()
	_equals(coaster.fill, AppTheme.COASTER, "bolacha escura por padrão")
	_equals(coaster.ring, AppTheme.GOLD, "com o anel neutro")
	_check(coaster.custom_minimum_size.x >= 40.0, "e no mínimo 40 de largura")
	_equals(coaster.mouse_filter, Control.MOUSE_FILTER_IGNORE, "não rouba o toque de quem a contém")
	coaster.free()


func _probe_paper() -> void:
	print("cartão de diálogo")
	var host := Control.new()
	host.theme = AppTheme.shared()
	root.add_child(host)
	var paper := PaperCard.new()
	host.add_child(paper)
	var plain := Label.new()
	var title := Label.new()
	title.theme_type_variation = &"Title"
	paper.add_child(plain)
	paper.add_child(title)
	var box := paper.get_theme_stylebox("panel") as StyleBoxFlat
	_check(box != null and box.bg_color == AppTheme.SURFACE, "o cartão de diálogo é escuro, da família da tela")
	_equals(plain.get_theme_color("font_color"), AppTheme.TEXT, "com o texto claro do tema")
	_check(title.get_theme_font("font") == AppTheme.display(900), "e o título na voz de letreiro")
	var deed := PaperCard.paper_box()
	_check(deed.bg_color == AppTheme.PAPER, "o papel claro continua existindo para a escritura")
	_equals(
		PaperCard.paper_theme().get_color("font_color", "Label"), AppTheme.PAPER_INK,
		"com a tinta escura dele"
	)
	paper.size = Vector2(200, 100)
	paper.tilt_degrees = -1.2
	_check(paper.pivot_offset.is_equal_approx(Vector2(100, 50)), "gira em torno do próprio centro")
	_check(is_equal_approx(paper.rotation, deg_to_rad(-1.2)), "no ângulo pedido")
	host.free()


func _probe_segments() -> void:
	print("segmentos")
	var control := SegmentedControl.new()
	root.add_child(control)
	var heard: Array[int] = []
	control.selected.connect(func(index: int) -> void: heard.append(index))
	control.setup(PackedStringArray(["Online", "Neste aparelho", "Contra bot"]), 0)
	_equals(control.segment_count(), 3, "um segmento por opção")
	_equals(control.current, 0, "começa no pedido")
	_equals(control._buttons[0].text, "Online", "rótulo como foi escrito, sem caixa alta")
	_equals(control._buttons[0].theme_type_variation, &"SegmentSelected", "o marcado é o preenchido")
	_equals(control._buttons[1].theme_type_variation, &"Segment", "e os outros não")
	control._buttons[2].pressed.emit()
	_equals(control.current, 2, "tocar troca")
	_equals(heard, [2] as Array[int], "e avisa uma vez")
	control._buttons[2].pressed.emit()
	_equals(heard.size(), 1, "tocar no marcado não avisa de novo")
	control.set_current(1)
	_equals(control.current, 1, "trocar por código funciona")
	_equals(heard.size(), 1, "sem avisar — quem trocou já sabe")
	control.setup(PackedStringArray(["Mata-mata", "Bola 8"]), 1)
	_equals(control.segment_count(), 2, "refazer troca os segmentos")
	_equals(control._row.get_child_count(), 2, "sem deixar os velhos na fileira")
	_equals(control.current, 1, "e marca o pedido")
	control.free()


## Cor de tema escrita à mão numa cena não acompanha a paleta.
##
## Os fundos das telas eram um `ColorRect` com o marrom antigo gravado no `.tscn`,
## e a troca de tokens deixou metade do app no fundo velho sem nada falhar. Este
## teste procura, nas cenas e na configuração do projeto, as cores da paleta que
## saiu.
func _probe_scene_palette() -> void:
	print("cores antigas gravadas em cena")
	var retired := {
		"fundo antigo": "0.0745098, 0.0627451, 0.054902",
		"fundo antigo (projeto)": "0.07450981, 0.0627451, 0.05490196",
		"latão antigo": "0.85098, 0.643137, 0.254902",
	}
	var files: Array[String] = ["res://project.godot"]
	for folder: String in ["res://scenes", "res://ui"]:
		for file in DirAccess.get_files_at(folder):
			if file.ends_with(".tscn"):
				files.append("%s/%s" % [folder, file])
	for path in files:
		var text := FileAccess.get_file_as_string(path)
		for label: String in retired:
			_check(not text.contains(retired[label]), "%s sem %s" % [path.get_file(), label])


func _probe_tabs() -> void:
	print("abas")
	var tabs := AppTabs.new()
	tabs.size = Vector2(432, AppTabs.HEIGHT)
	tabs.current = AppTabs.GAMES
	root.add_child(tabs)
	var heard: Array[StringName] = []
	tabs.picked.connect(func(route: StringName) -> void: heard.append(route))
	_equals(tabs.route_at(Vector2(30, 30)), AppTabs.GAMES, "a esquerda é Jogos")
	_equals(tabs.route_at(Vector2(150, 30)), AppTabs.ONLINE, "a segunda é Online")
	_equals(tabs.route_at(Vector2(250, 30)), AppTabs.SHOP, "a terceira é Loja")
	_equals(tabs.route_at(Vector2(400, 30)), AppTabs.YOU, "a direita é Você")
	tabs.pick(AppTabs.GAMES)
	_equals(heard.size(), 0, "tocar na aba em que se está não navega")
	tabs.disabled = [AppTabs.ONLINE] as Array[StringName]
	tabs.pick(AppTabs.ONLINE)
	_equals(heard.size(), 0, "nem na desabilitada")
	tabs.pick(AppTabs.YOU)
	_equals(heard, [AppTabs.YOU] as Array[StringName], "a outra avisa")
	heard.clear()
	tabs.current = AppTabs.GAMES
	tabs.disabled = [] as Array[StringName]
	var you := Vector2(400, 30)
	tabs._gui_input(_touch(you, true))
	_equals(heard.size(), 0, "encostar não navega")
	tabs._gui_input(_touch(you + Vector2(3, 2), false))
	_equals(heard, [AppTabs.YOU] as Array[StringName], "soltar no lugar navega, mesmo com o dedo tremendo")
	heard.clear()
	tabs._gui_input(_touch(you, true))
	tabs._gui_input(_drag(you + Vector2(-60, 0)))
	tabs._gui_input(_drag(you))
	tabs._gui_input(_touch(you, false))
	_equals(heard.size(), 0, "arrastar e voltar ao ponto não navega")
	tabs._gui_input(_touch(you, false))
	_equals(heard.size(), 0, "soltar sem ter encostado não navega")
	tabs._gui_input(_touch(you, true))
	var canceled := _touch(you, false)
	canceled.canceled = true
	tabs._gui_input(canceled)
	_equals(heard.size(), 0, "o sistema tomando o dedo não navega")
	tabs.free()
	var bar := AppBar.new()
	root.add_child(bar)
	bar.greet("Casqueta")
	_check(bar.find_children("*", "Coaster", true, false).size() == 1, "o cabeçalho de casa tem a bolacha do jogador")
	bar.leading = -1
	_check(not bar._leading_button.visible, "e as abas não têm botão de voltar")
	bar.free()
	var theme := AppTheme.build()
	_equals(String(theme.get_type_variation_base("Hint")), "Label", "Hint é variação de rótulo")
	_equals(theme.get_font_size("font_size", "Hint"), AppTheme.SIZE_BODY_S, "a dica em 14, legível")
	_equals(theme.get_color("font_color", "Hint"), AppTheme.TEXT_DIM, "e na cor de apoio")


## Na tela larga a barra embrulha o `VBox` da tela e vai para a esquerda dele;
## ao estreitar, volta para o fim do `VBox`. Num `SubViewport` porque é o tamanho
## do viewport que decide, e a janela do teste é a de celular.
func _probe_tabs_wide() -> void:
	print("abas na tela larga")
	var stage := SubViewport.new()
	stage.size = Vector2i(1280, 800)
	root.add_child(stage)
	var screen := Control.new()
	screen.size = Vector2(stage.size)
	stage.add_child(screen)
	var safe := MarginContainer.new()
	safe.name = "Safe"
	safe.size = screen.size
	screen.add_child(safe)
	var column := VBoxContainer.new()
	column.name = "VBox"
	safe.add_child(column)
	var body := Control.new()
	body.name = "Body"
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(body)
	var tabs := AppTabs.new()
	tabs.unique_name_in_owner = true
	tabs.name = "Tabs"
	column.add_child(tabs)
	for node: Node in [safe, column, body, tabs]:
		node.owner = screen
	var docked: Array[bool] = []
	tabs.docked.connect(func(side: bool) -> void: docked.append(side))
	await process_frame
	_equals(docked, [true] as Array[bool], "avisa que foi para a esquerda")

	_check(tabs.side, "1280 de largura: a barra vai para a esquerda")
	var row := tabs.get_parent()
	_equals(row.name, &"Wide", "numa linha nova")
	_equals(row.get_parent(), safe, "no lugar do VBox")
	_equals(row.get_child(0), tabs, "a barra primeiro")
	_equals(row.get_child(1), column, "o VBox depois, com o conteúdo")
	_equals(screen.get_node(^"%Tabs"), tabs, "o %Tabs da tela continua achando a barra")
	_equals(tabs.custom_minimum_size, Vector2(AppTabs.SIDE_WIDTH, 0.0), "a coluna tem largura e não altura")
	tabs.size = Vector2(AppTabs.SIDE_WIDTH, 800)
	var first := tabs._side_row(0).get_center()
	var last := tabs._side_row(3).get_center()
	_equals(tabs.route_at(first), AppTabs.GAMES, "a primeira linha é Jogos")
	_equals(tabs.route_at(last), AppTabs.YOU, "a última é Você")
	_equals(tabs.route_at(Vector2(40, 20)), &"", "o logo não é aba")
	var heard: Array[StringName] = []
	tabs.picked.connect(func(route: StringName) -> void: heard.append(route))
	# O clique chega como toque (`emulate_touch_from_mouse`, ver `Tap`).
	tabs._gui_input(_touch(last, true))
	tabs._gui_input(_touch(last, false))
	_equals(heard, [AppTabs.YOU] as Array[StringName], "clicar na linha navega")
	var motion := InputEventMouseMotion.new()
	motion.position = last
	tabs._gui_input(motion)
	_equals(tabs.mouse_default_cursor_shape, Control.CURSOR_POINTING_HAND, "por cima de uma aba, a mão")
	motion.position = first
	tabs._gui_input(motion)
	_equals(tabs.mouse_default_cursor_shape, Control.CURSOR_ARROW, "por cima da aba em que se está, a seta")

	stage.size = Vector2i(432, 768)
	await process_frame
	_check(not tabs.side, "432 de largura: a barra volta para baixo")
	_equals(docked, [true, false] as Array[bool], "e avisa que voltou")
	_equals(tabs.get_parent(), column, "de volta ao VBox")
	_equals(column.get_child(column.get_child_count() - 1), tabs, "no fim dele")
	_equals(column.get_parent(), safe, "e o VBox de volta ao lugar")
	_equals(tabs.custom_minimum_size, Vector2(0.0, AppTabs.HEIGHT), "com a altura da faixa")
	await process_frame
	_equals(safe.get_child_count(), 1, "a linha some")
	stage.queue_free()


func _probe_seats() -> void:
	print("lugares da sala de espera")
	var seats := SeatList.new()
	root.add_child(seats)
	seats.capacity = 4
	seats.local_seat = 2
	seats.present = PackedInt32Array([0, 2])
	seats.refresh()
	_equals(seats.get_child_count(), 4, "uma linha por lugar")
	_equals(seats.title_of(2), "Você", "o seu lugar diz você")
	_equals(seats.detail_of(0), "Abriu a sala", "o assento 0 é de quem abriu")
	_equals(seats.title_of(0), "Jogador 1", "e quem já sentou tem número")
	_equals(seats.title_of(3), "Esperando alguém", "o vazio continua esperando")
	_equals(seats.detail_of(3), "", "sem segunda linha")
	_check(seats.is_taken(2) and not seats.present.has(1), "o local conta como sentado mesmo antes de o relay confirmar")
	seats.capacity = 6
	seats.refresh()
	_equals(seats.get_child_count(), 6, "trocar a lotação refaz a lista")
	seats.free()


func _probe_code_input() -> void:
	print("código em seis casas")
	_equals(CodeInput.clean("ab-12cd9"), "AB12CD", "colar limpa e corta no tamanho do código")
	_equals(CodeInput.clean("Vem! https://app.cascapp.com.br/?sala=ABC234"), "ABC234", "do link de convite fica só o código")
	_equals(CodeInput.clean("  d k 4 "), "DK4", "espaço não conta")
	var field := CodeInput.new()
	root.add_child(field)
	var heard: Array[String] = []
	field.completed.connect(func(code: String) -> void: heard.append(code))
	field.set_code("dk4")
	_equals(field.code, "DK4", "o que se digita vira maiúscula")
	_equals(heard.size(), 0, "e com menos de seis não avisa")
	field.set_code("dk4p2q")
	_equals(field.code, "DK4P2Q", "seis casas cheias")
	_equals(heard, ["DK4P2Q"] as Array[String], "avisa uma vez")
	field.set_code("dk4p2q")
	_equals(heard.size(), 1, "e não avisa de novo pelo mesmo código")
	field.clear()
	_equals(field.code, "", "limpar esvazia")
	field.free()


func _probe_player_tag() -> void:
	print("etiqueta de jogador")
	_equals(PlayerTag.material([Board.piece(Board.Side.WHITE, Board.Kind.QUEEN)]), 9, "a dama vale nove")
	_equals(
		PlayerTag.material([
			Board.piece(Board.Side.BLACK, Board.Kind.PAWN),
			Board.piece(Board.Side.BLACK, Board.Kind.ROOK),
		]), 6, "peão e torre somam seis"
	)

	var tag := PlayerTag.new()
	root.add_child(tag)
	tag.size = Vector2(320, PlayerTag.HEIGHT)
	tag.title = "Lucas"
	var coasters := tag.find_children("*", "Coaster", true, false)
	_equals(coasters.size(), 1, "a etiqueta tem uma bolacha")
	var coaster: Coaster = coasters[0]
	_equals(coaster.player_name, "Lucas", "que leva o nome de quem é")
	_check(not coaster.turn, "e começa sem o anel de vez")
	tag.active = true
	_check(coaster.turn, "a vez acende o anel")
	tag.piece = Board.piece(Board.Side.WHITE, Board.Kind.KING)
	_equals(coaster.piece, Board.piece(Board.Side.WHITE, Board.Kind.KING), "a peça entra na bolacha")

	_equals(tag.custom_minimum_size.y, PlayerTag.HEIGHT, "a faixa é a alta")
	tag.shape = PlayerTag.Shape.TAG
	_equals(tag.custom_minimum_size.y, PlayerTag.HEIGHT_TAG, "a etiqueta ancorada é a baixa")

	# Modo mesa: quem joga do outro lado do aparelho lê a própria faixa de lá.
	tag.upside_down = true
	_check(is_equal_approx(tag.rotation, PI), "o lado de cima vira de ponta-cabeça")
	tag.free()


## O aviso é posicionado pela cena, por âncora e offset — a Metrópole o desce
## para baixo da barra translúcida. A animação de entrada reescrevia `position`, e
## depois do primeiro aviso ele morava em y = 0, embaixo da barra.
func _probe_banner() -> void:
	print("aviso")
	var stage := Control.new()
	stage.size = Vector2(432, 400)
	root.add_child(stage)
	var banner := Banner.new()
	banner.set_anchors_preset(Control.PRESET_TOP_WIDE)
	banner.offset_top = 50.0
	banner.offset_bottom = 110.0
	stage.add_child(banner)
	banner.show_message("Fulano pagou M 20 a Beltrano.")
	await create_timer(0.4).timeout
	_equals(banner.offset_top, 50.0, "o aviso continua onde a cena o pôs")
	stage.free()


## Os jogos do catálogo, na ordem dele. Escritos à mão, e não lidos do
## `Game`: o kit roda sem autoload — e uma lista à mão também é o que pega o jogo
## novo que entrar no catálogo sem regras.
const RULED_GAMES: Array[StringName] = [
	&"chess", &"checkers", &"battleship", &"ludo",
	&"monopoly", &"uno", &"truco", &"pool", &"bowling", &"kart", &"volley",
]


func _probe_rules_docs() -> void:
	print("como jogar")
	for id in RULED_GAMES:
		var doc := GameRulesDoc.load_for(id)
		_check(doc != null, "%s tem regras" % id)
		if doc == null:
			continue
		_check(not doc.title.is_empty() and not doc.objective.is_empty(), "%s tem título e objetivo" % id)
		if doc.formats.is_empty():
			_check(_cards_ok(doc.cards), "%s tem cartões" % id)
			continue
		for block in doc.formats:
			_check(
				not block.objective.is_empty() and _cards_ok(block.cards),
				"%s, %s, tem objetivo e cartões" % [id, block.title]
			)
	var pool := GameRulesDoc.load_for(&"pool")
	_equals(pool.formats.size(), 2, "a sinuca tem os dois formatos")
	_check(GameRulesDoc.load_for(&"nao-existe") == null, "jogo sem regras devolve nada, e não erro")


## Cartão sem frase ou com desenho que ninguém desenha sai em branco na folha, calado.
func _cards_ok(cards: Array[GameRulesCard]) -> bool:
	for card in cards:
		if card.title.is_empty() or card.text.is_empty() or not RuleArt.exists(card.art):
			printerr("  cartão incompleto: %s" % card.art)
			return false
	return cards.size() >= 3


func _probe_table_rules() -> void:
	print("regras desta mesa")
	var state_of := func(rows: Array[Dictionary], label: String) -> String:
		for row in rows:
			if row["label"] == label:
				return str(row["state"])
		return ""

	var uno_on := TableRules.for_game(&"uno", {"sevens": true})
	var uno_off := TableRules.for_game(&"uno", {"sevens": false})
	_equals(state_of.call(uno_on, "0 e 7"), "ligada", "o 0 e o 7 da mesa ligado")
	_equals(state_of.call(uno_off, "0 e 7"), "desligada", "e desligado")
	# O número sai da constante da regra: mudar a multa em `core/` muda o texto.
	_equals(
		state_of.call(uno_on, "Esquecer o UNO"), "+%d cartas" % UnoRules.CATCH_PENALTY,
		"a multa do grito vem da regra"
	)
	var eight := TableRules.for_game(&"pool", {"format": PoolRules.Format.EIGHT_BALL})
	_equals(state_of.call(eight, "Formato"), "bola 8", "a sinuca reflete o formato")
	_equals(state_of.call(eight, "Falta"), "branca na mão em qualquer lugar", "a falta da Bola 8 dá a branca na mão")
	var knockout := TableRules.for_game(&"pool", {"format": PoolRules.Format.KNOCKOUT})
	_equals(state_of.call(knockout, "Falta"), "passa a vez", "no mata-mata a falta passa a vez")
	_equals(
		state_of.call(TableRules.for_game(&"monopoly", {"round_limit": 20}), "Fim"),
		"20 rodadas, maior patrimônio", "Metrópole mostra o limite de rodadas"
	)
	for id in RULED_GAMES:
		_check(not TableRules.for_game(id, {}).is_empty(), "%s tem regras da mesa" % id)


func _probe_rules_page() -> void:
	print("página de regras")
	var stage := Control.new()
	stage.size = Vector2(432, 768)
	root.add_child(stage)

	var page := RulesPage.open(stage, &"pool", 1)
	await process_frame
	_check(page.is_in_group(&"back_layer"), "a página entra na fila do gesto de voltar")
	_check(page._segments.visible, "a sinuca abre com as abas de formato")
	_equals(page.format, 1, "no formato pedido")
	var brazilian_goal: String = (page._content.get_child(0) as Label).text
	page._on_format(0)
	await process_frame
	var knockout_goal: String = (page._content.get_child(0) as Label).text
	_equals(knockout_goal, page.doc.formats[0].objective, "trocar de formato mostra o objetivo do outro")
	_check(knockout_goal != brazilian_goal, "e os dois formatos não dizem a mesma coisa")
	page.dismiss()
	await create_timer(BottomSheet.SLIDE).timeout
	_check(not is_instance_valid(page), "fechar tira a página da árvore depois da descida")

	var chess := RulesPage.open(stage, &"chess")
	await process_frame
	_check(not chess._segments.visible, "jogo de um formato só não tem abas")
	chess.dismiss()

	var drawer := TableRulesDrawer.open(
		stage, &"uno", TableRules.for_game(&"uno", {"sevens": true})
	)
	await process_frame
	_equals(drawer._list.get_child_count(), 4, "a gaveta tem uma linha por regra da mesa")
	var full := drawer.open_full()
	await process_frame
	_check(not is_instance_valid(drawer), "a página completa substitui a gaveta")
	_equals(full.doc.title, "Uno", "e abre as regras do mesmo jogo")
	full.dismiss()
	await process_frame
	stage.free()





func _touch(at: Vector2, pressed: bool) -> InputEventScreenTouch:
	var touch := InputEventScreenTouch.new()
	touch.position = at
	touch.pressed = pressed
	return touch


func _drag(at: Vector2) -> InputEventScreenDrag:
	var drag := InputEventScreenDrag.new()
	drag.position = at
	return drag


func _equals(actual: Variant, expected: Variant, label: String) -> void:
	_check(actual == expected, "%s (esperado %s, obtido %s)" % [label, expected, actual])


func _check(condition: bool, label: String) -> void:
	if condition:
		print("  ok   %s" % label)
	else:
		_failures += 1
		printerr("  FAIL %s" % label)


## Distância entre duas cores no RGB, de 0 a √3. O contraste de luminância não
## vê a troca de matiz, e o limão sobre o creme é matiz, não claro e escuro.
static func _rgb_gap(a: Color, b: Color) -> float:
	return Vector3(a.r - b.r, a.g - b.g, a.b - b.b).length()


## A cor média de uma tinta de acabamento: uma cor, ou as paradas de um degradê.
static func _mean_paint(body: Variant) -> Color:
	var stops: Array = body if body is Array else [body]
	var sum := Vector3.ZERO
	for hex: String in stops:
		var color := Color(hex)
		sum += Vector3(color.r, color.g, color.b)
	sum /= stops.size()
	return Color(sum.x, sum.y, sum.z)


## A caixa de todas as malhas de uma peça, no espaço da raiz e sem a escala dela:
## `here` é onde o nó está (identidade para a raiz).
func _bounds_of(node: Node3D, here: Transform3D) -> AABB:
	var box := AABB()
	var first := true
	if node is MeshInstance3D:
		box = here * (node as MeshInstance3D).mesh.get_aabb()
		first = false
	for child in node.get_children():
		if child is Node3D:
			var inner := _bounds_of(child, here * (child as Node3D).transform)
			if inner.size != Vector3.ZERO:
				box = inner if first else box.merge(inner)
				first = false
	return box


## O painel de administração mostra os nomes dos itens a partir de um arquivo.
func _probe_panel_items() -> void:
	print("itens no painel")
	var tool := preload("res://tools/build_panel_items.gd")
	_check(FileAccess.get_file_as_string(tool.OUT) == tool.text(), "items.json em dia (tools/build_panel_items.gd)")
	_check(Cosmetics.label_of("board_wood") == "Tabuleiro Madeira" and Cosmetics.label_of("hat_cap") == "Boné", "o tipo vai na frente, menos no avatar")
