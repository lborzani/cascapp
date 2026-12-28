class_name VolleyPad
extends Control

## O controle do vôlei na tela deitada: o direcional à esquerda, BATER e PULAR à
## direita.
##
## Cada dedo é seguido pelo índice do toque, como no `KartPad`. O direcional nasce
## onde o polegar encosta, em qualquer lugar da metade esquerda. Os botões valem na
## hora em que são apertados, e o aperto fica guardado até a conta o pegar
## ([method take_hit], [method take_jump]): um toque entre dois ticks não se perde.
##
## No PC (e nos testes), setas ou WASD andam, J bate e K ou espaço pula. No
## computador cada controle mostra a tecla dele.

const STICK_R := 48.0
## O polegar tremendo no meio não anda.
const DEAD := 0.18
const HIT_R := 42.0
const JUMP_R := 36.0
const MARGIN := 14.0

var stick := Vector2.ZERO

var _hit := false
var _jump := false
## índice do toque -> "stick", "hit" ou "jump".
var _touches := {}
var _origin := Vector2.ZERO
var _thumb := Vector2.ZERO


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func take_hit() -> bool:
	var was := _hit
	_hit = false
	return was


func take_jump() -> bool:
	var was := _jump
	_jump = false
	return was


func _stick_home() -> Vector2:
	return Vector2(MARGIN + STICK_R + 10.0, size.y - MARGIN - STICK_R)


func _buttons() -> Dictionary:
	var hit := Vector2(size.x - MARGIN - HIT_R, size.y - MARGIN - HIT_R)
	return {"hit": [hit, HIT_R, "BATER"], "jump": [hit + Vector2(-HIT_R - JUMP_R - 16.0, 12.0), JUMP_R, "PULAR"]}


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch := make_input_local(event) as InputEventScreenTouch
		if touch.pressed:
			var zone := _zone(touch.position)
			if zone.is_empty():
				return
			_touches[touch.index] = zone
			match zone:
				"stick":
					_origin = touch.position
					_thumb = touch.position
					stick = Vector2.ZERO
				"hit":
					_hit = true
				"jump":
					_jump = true
		elif _touches.has(touch.index):
			if _touches[touch.index] == "stick":
				stick = Vector2.ZERO
			_touches.erase(touch.index)
		queue_redraw()
	elif event is InputEventScreenDrag and _touches.get(event.index, "") == "stick":
		_thumb = (make_input_local(event) as InputEventScreenDrag).position
		var push := (_thumb - _origin) / STICK_R
		# O centro acompanha o polegar que passou da borda: voltar responde na hora.
		if push.length() > 1.0:
			_origin = _thumb - push.normalized() * STICK_R
			push = push.normalized()
		stick = push if push.length() > DEAD else Vector2.ZERO
		queue_redraw()
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_J:
				_hit = true
			KEY_K, KEY_SPACE:
				_jump = true


func _zone(at: Vector2) -> String:
	var best := ""
	var nearest := 18.0
	var buttons := _buttons()
	for key: String in buttons:
		# Entre os dois botões, vale o mais perto da borda dele.
		var gap := at.distance_to(buttons[key][0]) - float(buttons[key][1])
		if gap < nearest:
			nearest = gap
			best = key
	if best.is_empty() and at.x < size.x * 0.5 and at.y > size.y * 0.25 and not _touches.values().has("stick"):
		return "stick"
	return best


func _process(_delta: float) -> void:
	if _touches.values().has("stick"):
		return
	stick = Vector2(
		float(_key(KEY_RIGHT, KEY_D)) - float(_key(KEY_LEFT, KEY_A)),
		float(_key(KEY_DOWN, KEY_S)) - float(_key(KEY_UP, KEY_W))
	).limit_length(1.0)


func _key(a: Key, b: Key) -> bool:
	return Input.is_physical_key_pressed(a) or Input.is_physical_key_pressed(b)


func _draw() -> void:
	var ink := Color(1, 1, 1, 0.85)
	var shade := Color(0, 0, 0, 0.22)
	var held := _touches.values()
	var moving := held.has("stick")
	var center := _origin if moving else _stick_home()
	draw_circle(center, STICK_R, shade)
	draw_arc(center, STICK_R, 0.0, TAU, 40, Color(ink, 0.5), 2.5, true)
	draw_circle(center + (stick * STICK_R if moving else Vector2.ZERO), 22.0, Color(ink, 0.75))
	KartPad.draw_key(self, center + Vector2(0.0, STICK_R), "W A S D")
	var font := AppTheme.display(700)
	var buttons := _buttons()
	for key: String in buttons:
		var at: Vector2 = buttons[key][0]
		var r: float = buttons[key][1]
		var text: String = buttons[key][2]
		draw_circle(at, r, Color(1, 1, 1, 0.45) if held.has(key) else shade)
		draw_arc(at, r - 1.5, 0.0, TAU, 36, ink, 3.0, true)
		var font_size := 17 if key == "hit" else 14
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		draw_string(font, at + Vector2(-width * 0.5, font_size * 0.36), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ink)
		KartPad.draw_key(self, at + Vector2(0.0, r - 4.0), "J" if key == "hit" else "ESPAÇO")
