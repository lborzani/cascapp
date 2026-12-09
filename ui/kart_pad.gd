class_name KartPad
extends Control

## O controle do kart na tela deitada: o volante à esquerda e, à direita,
## acelerar, frear e drift.
##
## Cada dedo é seguido pelo índice do toque: o polegar esquerdo vira o volante
## enquanto o direito segura o acelerador, e soltar um não solta o outro. O
## volante lê o arrasto de lado a partir de onde o dedo encostou (meio volante
## de arrasto é o giro todo), e não a posição absoluta: o polegar não precisa
## achar o centro.
##
## O DRIFT também acelera, e o polegar direito escorrega entre os botões sem
## levantar: do ▲ para o DRIFT na entrada da curva, e de volta.
##
## No PC (e nos testes), o teclado dirige quando nenhum dedo está na tela:
## setas ou WASD, espaço é o drift.

const WHEEL_R := 62.0
const MARGIN := 26.0
const GAS_R := 46.0
const SMALL_R := 34.0

var steer := 0.0
var gas := false
var brake := false
var drift := false

## índice do toque -> "wheel", "gas", "brake" ou "drift".
var _touches := {}
## Onde o dedo do volante encostou (x).
var _wheel_from := 0.0


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _wheel_center() -> Vector2:
	return Vector2(MARGIN + WHEEL_R + 8.0, size.y - MARGIN - WHEEL_R - 8.0)


func _buttons() -> Dictionary:
	var gas_at := Vector2(size.x - MARGIN - GAS_R - 6.0, size.y - MARGIN - GAS_R - 6.0)
	return {
		"gas": [gas_at, GAS_R],
		"brake": [gas_at + Vector2(-GAS_R - SMALL_R - 18.0, 14.0), SMALL_R],
		"drift": [gas_at + Vector2(-10.0, -GAS_R - SMALL_R - 18.0), SMALL_R],
	}


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch := make_input_local(event) as InputEventScreenTouch
		if touch.pressed:
			var zone := _zone(touch.position)
			if zone.is_empty():
				return
			_touches[touch.index] = zone
			if zone == "wheel":
				_wheel_from = touch.position.x
		elif _touches.erase(touch.index) and not _touches.values().has("wheel"):
			steer = 0.0
		_sync()
	elif event is InputEventScreenDrag and _touches.has(event.index):
		var drag := make_input_local(event) as InputEventScreenDrag
		if _touches[drag.index] == "wheel":
			steer = clampf((_wheel_from - drag.position.x) / WHEEL_R, -1.0, 1.0)
			queue_redraw()
			return
		# O polegar direito escorrega de um botão para outro sem levantar: do
		# acelerador para o DRIFT e de volta. Fora dos botões, fica o último.
		var zone := _zone(drag.position)
		if not zone.is_empty() and zone != "wheel" and zone != _touches[drag.index]:
			_touches[drag.index] = zone
			_sync()


## Que parte do controle fica sob `at`: o volante ocupa a metade esquerda de
## baixo, folgado (o polegar erra a roda desenhada); os botões, um raio a mais.
func _zone(at: Vector2) -> String:
	for key: String in _buttons():
		var button: Array = _buttons()[key]
		if at.distance_to(button[0]) < float(button[1]) + 14.0:
			return key
	if at.x < size.x * 0.45 and at.y > size.y * 0.35:
		return "wheel"
	return ""


func _sync() -> void:
	var held := _touches.values()
	drift = held.has("drift")
	# O DRIFT também acelera: um polegar só não segura dois botões.
	gas = held.has("gas") or drift
	brake = held.has("brake")
	queue_redraw()


func _process(_delta: float) -> void:
	if not _touches.is_empty():
		return
	var left := Input.is_physical_key_pressed(KEY_LEFT) or Input.is_physical_key_pressed(KEY_A)
	var right := Input.is_physical_key_pressed(KEY_RIGHT) or Input.is_physical_key_pressed(KEY_D)
	var was := [steer, gas, brake, drift]
	steer = float(left) - float(right)
	drift = Input.is_physical_key_pressed(KEY_SPACE)
	gas = Input.is_physical_key_pressed(KEY_UP) or Input.is_physical_key_pressed(KEY_W) or drift
	brake = Input.is_physical_key_pressed(KEY_DOWN) or Input.is_physical_key_pressed(KEY_S)
	if was != [steer, gas, brake, drift]:
		queue_redraw()


func _draw() -> void:
	var ink := Color(1, 1, 1, 0.9)
	var shade := Color(0, 0, 0, 0.28)
	# O volante: aro, três raios e uma marca no topo, girando com o comando.
	var c := _wheel_center()
	var angle := -steer * PI * 0.5
	draw_circle(c, WHEEL_R + 6.0, shade)
	draw_arc(c, WHEEL_R - 6.0, 0.0, TAU, 40, ink, 9.0, true)
	for spoke: float in [PI * 0.5, PI * 0.5 + TAU / 3.0, PI * 0.5 - TAU / 3.0]:
		var d := Vector2.from_angle(spoke + angle)
		draw_line(c + d * 10.0, c + d * (WHEEL_R - 10.0), ink, 6.0, true)
	draw_circle(c + Vector2.from_angle(-PI * 0.5 + angle) * (WHEEL_R - 6.0), 7.0, Color("ffd25a"))
	draw_circle(c, 12.0, ink)

	var held := _touches.values()
	var labels := {"gas": "▲", "brake": "▼", "drift": "DRIFT"}
	var pressed := {"gas": gas, "brake": brake, "drift": drift}
	var font := get_theme_default_font()
	for key: String in _buttons():
		var button: Array = _buttons()[key]
		var at: Vector2 = button[0]
		var r: float = button[1]
		var on: bool = pressed[key] or held.has(key)
		draw_circle(at, r, Color(1, 1, 1, 0.42) if on else shade)
		draw_arc(at, r - 2.0, 0.0, TAU, 32, ink, 3.0, true)
		var text: String = labels[key]
		var font_size := 15 if text.length() > 1 else 26
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size).x
		draw_string(font, at + Vector2(-width * 0.5, font_size * 0.36), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ink)
