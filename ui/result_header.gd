class_name ResultHeader
extends VBoxContainer

## O topo do cartão de fim de partida: o selo do resultado e uma fileira de
## números.
##
## O fim de partida dizia o resultado numa linha de texto. O selo diz antes de
## ler — troféu limão em quem venceu, apagado em quem perdeu, "=" no empate —, e
## os números respondem "como foi" sem abrir a revisão: duração, lances, Elo.
##
## Componente e não cena: os jogos montam o próprio cartão de fim, e cada um
## sabe que números tem. Quem chama passa o humor e os blocos; o selo balança
## devagar enquanto o cartão está aberto.

enum Mood { WIN, DRAW, LOSS }

## O desfecho como a rota do prêmio (`Account.reward`) o chama.
const RESULTS := {Mood.WIN: "win", Mood.DRAW: "draw", Mood.LOSS: "loss"}
const BADGE := 92.0
const EDGE := 6.0

var mood := Mood.WIN:
	set(value):
		mood = value
		if _badge != null:
			_badge.queue_redraw()

## A posição de chegada, nos jogos que têm uma (o kart). Do 2º em diante o selo a
## escreve no lugar do "=" e da taça: 2º lugar não é empate.
var place := 0

## A chuva de confete da camada onde o cartão mora, quando o cabeçalho foi
## montado por `attach()`.
var confetti: Confetti = null

var _badge: Control = null
var _stats: HBoxContainer = null
var _wobble: Tween = null
## Os números que a cena passou por último, para o bloco das moedas entrar
## depois sem apagá-los.
var _given: Array = []
## O bloco das moedas pagas por esta partida; vazio até o servidor responder.
var _reward: Array = []
## O bloco das missões que esta partida completou, depois do das moedas.
var _missions_done: Array = []
## A partida (`_match_key`) cujo prêmio já foi pedido por este cartão.
var _reward_key := ""


func _init() -> void:
	add_theme_constant_override("separation", AppTheme.SPACE_L)
	_badge = Control.new()
	_badge.custom_minimum_size = Vector2(BADGE, BADGE + EDGE)
	_badge.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badge.draw.connect(_draw_badge)
	add_child(_badge)
	_stats = HBoxContainer.new()
	_stats.add_theme_constant_override("separation", AppTheme.SPACE_S)
	_stats.visible = false
	visibility_changed.connect(_sync_wobble)


## Monta o cabeçalho num cartão de fim que a cena já tem: o selo logo antes do
## título, a fileira de números logo depois de `after` (o texto de baixo, ou o
## próprio título) e o confete cobrindo `layer`. Os seis jogos terminam assim.
static func attach(title: Control, after: Control, layer: Control) -> ResultHeader:
	var column := title.get_parent()
	var header := ResultHeader.new()
	column.add_child(header)
	column.move_child(header, title.get_index())
	var row := header.stats_row()
	column.add_child(row)
	column.move_child(row, after.get_index() + 1)
	header.confetti = Confetti.new()
	# Âncoras antes do `add_child`: depois, a camada escondida não recalcula.
	header.confetti.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(header.confetti)
	return header


## Mostra o resultado e, na vitória, solta o confete.
func celebrate(new_mood: Mood, stats: Array) -> void:
	visible = true
	show_result(new_mood, stats)
	if new_mood == Mood.WIN and confetti != null:
		confetti.burst()


## A duração desde `started_at` (tempo Unix), como o relógio da barra escreve.
static func duration_since(started_at: int) -> String:
	return MatchStatus.clock_text(maxi(int(Time.get_unix_time_from_system()) - started_at, 0))


## Mostra o resultado. `stats` é uma lista de `[valor, legenda, destaque]`; o
## destaque pinta a legenda de limão (o Elo que subiu). Vazia, a fileira some.
func show_result(new_mood: Mood, stats: Array) -> void:
	mood = new_mood
	if _reward_key != _match_key():
		_reward = []  # revanche no mesmo cartão: o bloco era da partida de antes
		_missions_done = []
	set_stats(stats)
	_sync_wobble()
	_claim_reward()


func set_stats(stats: Array) -> void:
	_given = stats
	for child in _stats.get_children():
		_stats.remove_child(child)
		child.queue_free()
	var shown := stats + ([_reward] if not _reward.is_empty() else []) + ([_missions_done] if not _missions_done.is_empty() else [])
	for entry: Array in shown:
		_stats.add_child(_tile(str(entry[0]), str(entry[1]), entry.size() > 2 and bool(entry[2])))
	_stats.visible = not shown.is_empty()


## A partida contra bot ou online paga moedas, e o que entrou vira o último bloco
## da fileira. Uma vez por partida: a conta guarda a última que pagou, então o
## cartão que reabre não cobra de novo. Mesmo aparelho não paga, senão o jogador
## venceria a si mesmo por moedas; quem assiste também não; treino, com desfazer,
## também não.
func _claim_reward() -> void:
	var key := _match_key()
	if key == _reward_key or not visible or Game.mode == Game.Mode.HOTSEAT or Net.is_spectator or Game.training:
		return
	_reward_key = key
	var granted: int = await Account.reward(Game.game_id, RESULTS[mood], key)
	if not is_inside_tree() or _reward_key != key:
		return
	if granted > 0:
		_reward = ["+%d" % granted, "moedas", true]
	# A missão completa mesmo com as moedas do dia no teto.
	var done := Account.missions_notice.size()
	Account.missions_notice.clear()
	if done > 0:
		_missions_done = [str(done), "missão pronta" if done == 1 else "missões prontas", true]
	# A resposta pode chegar com o cabeçalho já escondido: no kart, o pódio toma o lugar dele.
	if visible and (granted > 0 or done > 0):
		set_stats(_given)


static func _match_key() -> String:
	return "%s:%d" % [Game.game_id, Game.match_started_at]


## A fileira de números, para o cartão pôr onde couber (embaixo do texto).
func stats_row() -> HBoxContainer:
	return _stats


func _tile(value: String, caption: String, lit: bool) -> PanelContainer:
	var tile := PanelContainer.new()
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var box := AppTheme.box(AppTheme.SURFACE_HIGH, AppTheme.RADIUS_LARGE)
	box.content_margin_left = 4
	box.content_margin_right = 4
	box.content_margin_top = 10
	box.content_margin_bottom = 10
	tile.add_theme_stylebox_override("panel", box)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", -2)
	tile.add_child(column)
	var number := Label.new()
	number.text = value
	number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	number.add_theme_font_override("font", AppTheme.display(700))
	number.add_theme_font_size_override("font_size", 22)
	number.add_theme_color_override("font_color", AppTheme.TEXT)
	column.add_child(number)
	var label := Label.new()
	label.text = caption
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", AppTheme.font(800))
	label.add_theme_font_size_override("font_size", AppTheme.SIZE_CAPTION)
	label.add_theme_color_override("font_color", AppTheme.ACCENT if lit else AppTheme.TEXT_DIM)
	column.add_child(label)
	return tile


## O selo balança só enquanto aparece, e só quando há o que comemorar.
func _sync_wobble() -> void:
	if _wobble != null:
		_wobble.kill()
		_wobble = null
	_badge.rotation = 0.0
	if mood != Mood.WIN or not is_visible_in_tree():
		return
	_badge.pivot_offset = _badge.custom_minimum_size * 0.5
	_wobble = _badge.create_tween().set_loops()
	_wobble.tween_property(_badge, "rotation", 0.1, 0.9).set_trans(Tween.TRANS_SINE)
	_wobble.tween_property(_badge, "rotation", -0.1, 0.9).set_trans(Tween.TRANS_SINE)


func _draw_badge() -> void:
	var center := Vector2(BADGE * 0.5, BADGE * 0.5)
	var radius := BADGE * 0.5
	var fill := AppTheme.ACCENT if mood == Mood.WIN else AppTheme.SURFACE_TOP
	var edge := AppTheme.ACCENT_EDGE if mood == Mood.WIN else AppTheme.SURFACE_HIGH
	var ink := AppTheme.ACCENT_INK if mood == Mood.WIN else AppTheme.TEXT_DIM
	_badge.draw_circle(center + Vector2(0.0, EDGE), radius, edge)
	_badge.draw_circle(center, radius, fill)
	if place > 1:
		var face := AppTheme.display(700)
		_badge.draw_string(face, Vector2(0.0, center.y + 14.0), "%dº" % place, HORIZONTAL_ALIGNMENT_CENTER, BADGE, 40, ink)
		return
	if mood == Mood.DRAW:
		for dy: float in [-7.0, 7.0]:
			_badge.draw_line(center + Vector2(-16.0, dy), center + Vector2(16.0, dy), ink, 6.0, true)
		return
	# A taça: copo, duas alças, haste e base. Em traço, como os ícones do app.
	var s := radius / 46.0
	var cup := PackedVector2Array([
		center + Vector2(-15, -18) * s, center + Vector2(15, -18) * s,
		center + Vector2(15, -6) * s, center + Vector2(9, 4) * s,
		center + Vector2(0, 7) * s, center + Vector2(-9, 4) * s,
		center + Vector2(-15, -6) * s, center + Vector2(-15, -18) * s,
	])
	_badge.draw_polyline(cup, ink, 4.0 * s, true)
	_badge.draw_arc(center + Vector2(-15, -10) * s, 7.0 * s, PI * 0.5, PI * 1.5, 12, ink, 3.5 * s, true)
	_badge.draw_arc(center + Vector2(15, -10) * s, 7.0 * s, -PI * 0.5, PI * 0.5, 12, ink, 3.5 * s, true)
	_badge.draw_line(center + Vector2(0, 7) * s, center + Vector2(0, 15) * s, ink, 4.0 * s, true)
	_badge.draw_line(center + Vector2(-10, 18) * s, center + Vector2(10, 18) * s, ink, 4.5 * s, true)
