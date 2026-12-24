class_name KartHud
extends Control

## O que a corrida mostra por cima da pista: a posição, a volta, o tempo e a
## velocidade no canto de cima à esquerda, e a contagem da largada no meio.

var _place: Label = null
var _lap: Label = null
var _time: Label = null
var _speed: Label = null
var _count: Label = null
var _note: Label = null
## Quanto o aviso ainda fica na tela (s).
var _note_left := 0.0


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var column := VBoxContainer.new()
	column.position = Vector2(16, 8)
	column.add_theme_constant_override("separation", -4)
	add_child(column)
	_place = _label(44, true)
	column.add_child(_place)
	_lap = _label(20)
	column.add_child(_lap)
	_time = _label(18)
	column.add_child(_time)
	_speed = _label(18)
	column.add_child(_speed)
	_count = _label(96, true)
	_count.set_anchors_preset(Control.PRESET_CENTER)
	_count.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_count.grow_vertical = Control.GROW_DIRECTION_BOTH
	_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_count)
	_note = _label(26, true)
	_note.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_note.position.y = 84.0
	_note.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_note)


func _process(delta: float) -> void:
	_note_left -= delta
	_note.visible = _note_left > 0.0


func show_race(place: int, count: int, lap: int, laps: int, time: float, speed: float) -> void:
	_place.text = "%dº/%d" % [place, count]
	_lap.text = "Volta %d/%d" % [lap, laps]
	_time.text = clock(time)
	_speed.text = "%d km/h" % roundi(absf(speed) * 3.6)


## A contagem da largada ("3", "2", "1", "Vai!") ou um recado, que vai menor; vazio a esconde.
func show_count(text: String) -> void:
	_count.text = text
	_count.add_theme_font_size_override("font_size", 96 if text.length() < 5 else 34)
	_count.visible = not text.is_empty()


## Um aviso curto dos itens, no alto da tela. O novo toma o lugar do anterior.
func show_note(text: String, seconds := 1.6) -> void:
	_note.text = text
	_note_left = seconds


## "1:23.45".
static func clock(seconds: float) -> String:
	return "%d:%05.2f" % [int(seconds / 60.0), fmod(seconds, 60.0)]


func _label(font_size: int, display := false) -> Label:
	var label := Label.new()
	if display:
		label.add_theme_font_override("font", AppTheme.display())
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color.WHITE)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	label.add_theme_constant_override("outline_size", 8 if display else 6)
	return label
