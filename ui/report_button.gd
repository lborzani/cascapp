class_name ReportButton
extends Button

## O botão de reportar um erro, na barra de toda partida (`MatchBar`) e na tela do
## kart, que não tem barra. Abre a folha do relato (`ReportSheet`).

const GLYPH := 20.0


func _init() -> void:
	tooltip_text = "Reportar um problema"
	focus_mode = FOCUS_NONE
	custom_minimum_size = Vector2(44, 44)
	size_flags_vertical = SIZE_SHRINK_CENTER
	MatchBar.frame_button(self)
	pressed.connect(open)


func _ready() -> void:
	visible = MatchReport.available()


func open() -> ReportSheet:
	var sheet := ReportSheet.new()
	RulesPage.host_of(self).add_child(sheet)
	return sheet


func _draw() -> void:
	LineIcon.draw(self, LineIcon.BUG, size * 0.5, GLYPH, AppTheme.TEXT_DIM)
