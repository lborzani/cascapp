extends SceneTree

## Gera os conjuntos de peças de xadrez da loja (`Cosmetics`, encaixe `pieces`)
## em `assets/pieces/sets/<conjunto>/`, e uma folha de conferência em
## `user://piece_sets.png`. Rodar de novo depois de mexer aqui:
##
##   godot --headless --path . --script res://tools/build_piece_sets.gd
##
## As peças usam só as duas tintas dos SVGs de sempre (`PieceRenderer.SVG_LIGHT`
## e `SVG_DARK`): corpo numa, contorno e detalhes na outra, trocadas na peça
## preta. É o que deixa qualquer conjunto combinar com qualquer acabamento.
## Os `.import` saem como `keep`, porque o `PieceRenderer` lê o SVG cru.
##
## Tudo num quadro de 72×72, com o centro em x = 36 e a base em y = 65, quase na
## largura do quadro: no celular a casa tem uns 45 px, e peça magra some ao lado
## das de sempre. Traço solto por fora da silhueta (uma cruz em linha, por
## exemplo) também some, porque o contorno da peça preta é da cor da casa clara:
## ali vai uma forma com corpo.

const OUT := "res://assets/pieces/sets"
const KINDS := ["pawn", "knight", "bishop", "rook", "queen", "king"]
const STROKE := 3.6


func _init() -> void:
	var sets := {
		"staunton": _staunton(), "minimal": _minimal(), "medieval": _medieval(),
		"animals": _animals(), "bar": _bar(), "christmas": _christmas(),
	}
	for name: String in sets:
		var dir := "%s/%s" % [OUT, name]
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
		for kind: String in KINDS:
			for white in [true, false]:
				var path := "%s/%s_%s.svg" % [dir, kind, "white" if white else "black"]
				_write(path, _svg(sets[name][kind], white))
				_write(path + ".import", '[remap]\n\nimporter="keep"\n')
		print("ok ", dir)
	_sheet(sets)
	quit()


static func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)


static func _svg(shape: String, white: bool) -> String:
	var body := PieceRenderer.SVG_LIGHT if white else PieceRenderer.SVG_DARK
	var line := PieceRenderer.SVG_DARK if white else PieceRenderer.SVG_LIGHT
	return '<svg width="72" height="72" viewBox="0 0 72 72" fill="none" xmlns="http://www.w3.org/2000/svg">\n%s</svg>\n' % shape.replace("{B}", body).replace("{L}", line)


## A folha de conferência: cada conjunto em duas fileiras (brancas na casa clara,
## pretas na escura), e depois o cavalo e a dama de cada conjunto em cada
## acabamento.
func _sheet(sets: Dictionary) -> void:
	const CELL := 96
	var finishes: Array[String] = [""]
	finishes.append_array(Cosmetics.of_slot(Cosmetics.FINISH))
	var columns := KINDS.size()
	var rows := sets.size() * 2 + sets.size()
	var sheet := Image.create_empty(CELL * columns * 2, CELL * rows, false, Image.FORMAT_RGBA8)
	sheet.fill(AppTheme.BACKGROUND)
	var row := 0
	for name: String in sets:
		for white in [true, false]:
			for i in columns:
				var square := AppTheme.BOARD_LIGHT if white else AppTheme.BOARD_DARK
				sheet.fill_rect(Rect2i(i * CELL * 2, row * CELL, CELL * 2, CELL), square)
				_stamp(sheet, _svg(sets[name][KINDS[i]], white), Vector2i(i * CELL * 2 + CELL / 2, row * CELL), CELL)
			row += 1
		var spot := 0
		for finish in finishes:
			for kind: String in ["knight", "queen"]:
				for white in [true, false]:
					var svg := _svg(sets[name][kind], white)
					if not finish.is_empty():
						svg = PieceRenderer.recolor(svg, white, Cosmetics.finish_paint(finish, Board.Side.WHITE if white else Board.Side.BLACK))
					_stamp(sheet, svg, Vector2i(spot * CELL / 2, row * CELL + CELL / 4), CELL / 2)
					spot += 1
		row += 1
	sheet.save_png("user://piece_sets.png")
	print("folha ", ProjectSettings.globalize_path("user://piece_sets.png"))


static func _stamp(sheet: Image, svg: String, at: Vector2i, size: int) -> void:
	var image := Image.new()
	image.load_svg_from_string(svg, size / 72.0)
	image.convert(Image.FORMAT_RGBA8)
	sheet.blend_rect(image, Rect2i(Vector2i.ZERO, image.get_size()), at)


# --- formas -------------------------------------------------------------------
#
# Cada uma devolve o elemento SVG já com as tintas marcadas (`{B}` corpo, `{L}`
# contorno), e uma peça é a soma delas, de trás para a frente.


## Uma área com o corpo numa tinta e o contorno na outra.
static func _body(d: String) -> String:
	return '<path d="%s" fill="{B}" stroke="{L}" stroke-width="%s" stroke-linejoin="round"/>\n' % [d, STROKE]


## Uma área cheia na tinta do contorno (bico, portão, crina).
static func _fill(d: String) -> String:
	return '<path d="%s" fill="{L}" stroke="{L}" stroke-width="1.5" stroke-linejoin="round"/>\n' % d


## Um traço na tinta do contorno (fenda, boca, detalhe).
static func _line(d: String, width := 3.0) -> String:
	return '<path d="%s" stroke="{L}" stroke-width="%s" stroke-linecap="round" stroke-linejoin="round"/>\n' % [d, width]


static func _disc(x: float, y: float, r: float) -> String:
	return '<circle cx="%s" cy="%s" r="%s" fill="{B}" stroke="{L}" stroke-width="%s"/>\n' % [x, y, r, STROKE]


## Um ponto cheio na tinta do contorno (olho).
static func _dot(x: float, y: float, r: float) -> String:
	return '<circle cx="%s" cy="%s" r="%s" fill="{L}"/>\n' % [x, y, r]


static func _rect(x: float, y: float, w: float, h: float, r := 3.0) -> String:
	return '<rect x="%s" y="%s" width="%s" height="%s" rx="%s" fill="{B}" stroke="{L}" stroke-width="%s"/>\n' % [x, y, w, h, r, STROKE]


static func _moved(transform: String, shape: String) -> String:
	return '<g transform="%s">%s</g>\n' % [transform, shape]


## A cruz do rei, com corpo. `top` é onde começa o braço de cima.
static func _cross(top: float) -> String:
	return _body("M32.5 %sV%sH27.5V%sH32.5V%sH39.5V%sH44.5V%sH39.5V%sZ" % [
		top + 15, top + 10, top + 3.5, top - 1, top + 3.5, top + 10, top + 15,
	])


const _HORSE := "M25 65C23 54 29 49 34 44C36 42 37 39 37 35C33 39 28 40 24 40C21 45 14 46 10 42C6 38 8 33 12 29C15 25 17 18 23 14C23 10 24 6 27 4C31 6 33 9 35 12C48 14 55 28 55 46C55 54 55 60 54 65Z"


## O cavalo de perfil, de crina cheia: o do Clássico, dos Bichos e do Boteco.
static func _horse() -> String:
	return (
		_fill("M33 10C39 5 46 8 47 13C54 13 58 19 56 25C62 28 63 35 60 40C64 45 63 52 60 55C62 59 61 63 59 65H50L34 14Z")
		+ _body(_HORSE) + _dot(27, 24, 2.8) + _dot(13.5, 36.5, 1.6)
	)


## O colarinho embaixo da cabeça, no Clássico.
static func _collar(y: float) -> String:
	return _rect(23, y, 26, 5.5, 2.5)


# --- Clássico ------------------------------------------------------------------
#
# O torneado de torneio: base larga, haste curva, colarinho e a cabeça de cada peça.


static func _staunton() -> Dictionary:
	var base := _rect(16, 55, 40, 10)
	var body := _body("M29 36C29 46 27 50 22 55H50C45 50 43 46 43 36Z")
	return {
		"pawn": (
			_body("M31 38C31 47 28 51 24 55H48C44 51 41 47 41 38Z") + _rect(18, 55, 36, 10) + _disc(36, 25, 10)
			+ _collar(34)
		),
		"rook": (
			_body("M27 26C28 40 26 48 22 55H50C46 48 44 40 45 26Z") + base
			+ _body("M20 28V9H28V15H32.5V9H39.5V15H44V9H52V28Z") + _line("M27 35H45", 2.6)
		),
		"bishop": (
			body + base + _body("M36 11C47 17 52 26 46 34H26C20 26 25 17 36 11Z") + _disc(36, 8, 4)
			+ _line("M42 18L35 27", 3.2) + _collar(33)
		),
		"knight": _moved("translate(6 3) scale(.84)", _horse()) + _rect(16, 55, 44, 10),
		"queen": (
			body + base + _body("M25 32L16 14L27 21L30 10L36 20L42 10L45 21L56 14L47 32Z") + _disc(16, 12, 4)
			+ _disc(29.5, 8, 3.2) + _disc(42.5, 8, 3.2) + _disc(56, 12, 4) + _collar(31.5)
		),
		"king": (
			body + base + _cross(3) + _body("M25 33C13 21 25 13 36 20C47 13 59 21 47 33Z") + _line("M36 21V30", 2.6)
			+ _collar(31.5)
		),
	}


# --- Minimalista ---------------------------------------------------------------
#
# Uma forma cheia por peça sobre a mesma base, quase sem traço por dentro.


static func _minimal() -> Dictionary:
	var base := _rect(16, 55, 40, 10)
	return {
		"pawn": _body("M21 56C21 45 27 39 36 39C45 39 51 45 51 56Z") + _disc(36, 29, 10.5) + _rect(18, 55, 36, 10),
		"rook": _body("M18 56V11H27.5V19H31.5V11H40.5V19H44.5V11H54V56Z") + base,
		"bishop": _body("M23 56C13 40 22 20 36 7C50 20 59 40 49 56Z") + _line("M45 25L34 38", 4) + base,
		"knight": _body("M22 56C22 47 27 43 33 38H14V27L31 7C47 9 54 26 54 56Z") + _dot(32, 24, 3) + base,
		"queen": _body("M19 56L14 15L27 29L36 9L45 29L58 15L53 56Z") + base,
		"king": _cross(4) + _body("M16 19H56L50 56H22Z") + base,
	}


# --- Medieval ------------------------------------------------------------------
#
# Bustos de um castelo: rei de barba, dama de cabelo comprido, bispo de mitra,
# soldado de elmo fechado, cavalo com penacho e a torre de portão.


static func _medieval() -> Dictionary:
	var shoulders := _body("M15 65C15 54 24 50 36 50C48 50 57 54 57 65Z")
	var face := _body("M23 32V43C23 51 29 55 36 55C43 55 49 51 49 43V32Z")
	var eyes := _dot(30.5, 40.5, 2.4) + _dot(41.5, 40.5, 2.4)
	return {
		"pawn": (
			_body("M18 65C18 56 26 53 36 53C46 53 54 56 54 65Z") + _body("M22 26C22 16 50 16 50 26L52 47L36 56L20 47Z")
			+ _fill("M25 32H47V35.5H25Z") + _line("M36 20V48", 2.6) + _dot(29.5, 42.5, 1.6) + _dot(42.5, 42.5, 1.6)
		),
		"rook": (
			_body("M21 30H51L54 65H18Z") + _body("M15 31V9H24.5V16H30.5V9H41.5V16H47.5V9H57V31Z")
			+ _fill("M29 64V52C29 42 43 42 43 52V64Z") + _line("M36 22V25", 3.6)
			+ _line("M25 38H30M42 41H47M24 49H26", 2.4)
		),
		"bishop": (
			shoulders + face + eyes + _line("M33 48H39", 2.2) + _body("M21 34C18 22 26 10 36 4C46 10 54 22 51 34Z")
			+ _line("M36 12V28M30.5 19H41.5", 3) + _line("M36 59V63", 2.6)
		),
		"knight": _moved("translate(5 6) scale(.9)",
			_body("M31 9C33 -1 48 -5 55 2C51 3 51 5 53 7C60 7 64 13 62 19C57 15 52 17 48 16Z")
			+ _body(_HORSE) + _line("M20 19L24 36", 2.8) + _line("M39 15C38 24 37 30 37 35", 2.8)
			+ _line("M27 55Q42 51 54 55", 2.8) + _dot(25.5, 25.5, 2.6)
		),
		"queen": (
			_body("M19 30C13 44 15 55 18 59H54C57 55 59 44 53 30Z")
			+ _body("M20 65C21 57 28 55 36 55C44 55 51 57 52 65Z")
			+ _body("M24 30V42C24 50 30 55 36 55C42 55 48 50 48 42V30Z") + eyes + _line("M33 48.5Q36 50.5 39 48.5", 2.2)
			+ _body("M20 32L15 13L26 20L29 9L36 19L43 9L46 20L57 13L52 32Z") + _disc(15, 12, 4) + _disc(29, 8, 4)
			+ _disc(43, 8, 4) + _disc(57, 12, 4)
		),
		"king": (
			shoulders + face + _body("M22 42C26 47 31 46 36 46C41 46 46 47 50 42C53 53 46 63 36 64C26 63 19 53 22 42Z")
			+ _line("M32 51H40", 2.4) + eyes + _cross(3) + _body("M21 35L17 17L28 23L36 13L44 23L55 17L51 35Z")
		),
	}


# --- Bichos --------------------------------------------------------------------
#
# Rei leão, dama gata, bispo coruja, cavalo, torre elefante e peão pintinho, cada
# um com a insígnia da peça (coroa, mitra, ameias) para o tabuleiro continuar lendo.


static func _animals() -> Dictionary:
	var mane := ""
	for at: Vector2 in [
		Vector2(36, 62), Vector2(25, 60), Vector2(47, 60), Vector2(17, 52), Vector2(55, 52),
		Vector2(15, 42), Vector2(57, 42), Vector2(20, 33), Vector2(52, 33),
	]:
		mane += _disc(at.x, at.y, 6.5)
	return {
		"pawn": (
			_body("M33 27C27 25 25 19 28 15C32 16 34 19 35 22C36 17 40 14 45 15C46 21 42 26 38 27Z")
			+ _body("M21 65C15 54 19 45 26 41C20 24 52 24 46 41C53 45 57 54 51 65Z") + _dot(31, 38, 2.4)
			+ _dot(41, 38, 2.4) + _fill("M33 42H39L36 46Z") + _line("M22 53Q27 59 30 53M50 53Q45 59 42 53", 2.4)
		),
		"rook": (
			_disc(16, 40, 11) + _disc(56, 40, 11) + _rect(20, 52, 32, 13, 4)
			+ _body("M22 28H50C55 44 48 52 43 52V59C43 67 29 67 29 59V52C24 52 17 44 22 28Z") + _dot(28, 39, 2.5)
			+ _dot(44, 39, 2.5) + _line("M33 53H39M33 58H39", 2.2)
			+ _body("M21 28V8H28.5V14H32.5V8H39.5V14H43.5V8H51V28Z")
		),
		"bishop": (
			_body("M18 65C13 48 17 32 24 28H48C55 32 59 48 54 65Z")
			+ _body("M22 31C23 18 29 11 36 4C43 11 49 18 50 31Z") + _line("M36 12V24M31.5 17H40.5", 2.8)
			+ _disc(28, 39, 7.5) + _disc(44, 39, 7.5) + _dot(29, 39, 3) + _dot(43, 39, 3)
			+ _fill("M33.5 43H38.5L36 48.5Z") + _line("M28 55L31 58L34 55M38 55L41 58L44 55", 2.4)
		),
		"knight": _horse() + _line("M15 41Q18 42 20 39", 2),
		"queen": (
			_body("M20 65C20 56 25 50 30 48H42C47 50 52 56 52 65Z")
			+ _body("M17 40L15 17L27 25H45L57 17L55 40C55 50 46 54 36 54C26 54 17 50 17 40Z")
			+ _body("M26 25L23 11L30.5 16L36 6L41.5 16L49 11L46 25Z") + _dot(28, 38, 2.8) + _dot(44, 38, 2.8)
			+ _line("M25 35L22.5 33M47 35L49.5 33", 2) + _fill("M34 43H38L36 45Z")
			+ _line("M32 47Q34 49 36 46Q38 49 40 47", 2) + _dot(36, 60, 2.6)
		),
		"king": (
			mane + '<circle cx="36" cy="46" r="19" fill="{B}"/>\n' + _disc(36, 47, 13.5) + _dot(30.5, 44.5, 2.4)
			+ _dot(41.5, 44.5, 2.4) + _fill("M33.3 49H38.7L36 52Z")
			+ _line("M30.5 54.5Q33.5 57 36 54.5Q38.5 57 41.5 54.5", 2.2) + _cross(3)
			+ _body("M23 33L19 16L29 22L36 13L43 22L53 16L49 33Z")
		),
	}


# --- Boteco --------------------------------------------------------------------
#
# Garrafa de cerveja, taça, garrafa de cachaça, cavalo no copo, caneca de chope e
# copo americano, com a mesma ideia: a insígnia da peça em cima do copo.


static func _bar() -> Dictionary:
	return {
		"pawn": (
			_body("M23 28H49L45 65H27Z") + _line("M31 41L32 58M36 41V58M41 41L40 58", 2.6)
			+ _body("M21 34C17 27 24 22 28 25C30 19 41 18 43 25C49 22 55 28 50 34Z")
		),
		"rook": (
			_body("M47 30H54C64 30 64 54 54 54H47V47H52C55 47 55 37 52 37H47Z") + _body("M18 26H48V65H18Z")
			+ _line("M26 38V57M33 38V57M40 38V57", 2.8)
			+ _body("M15 29V9H22.5V15H29V9H37V15H43.5V9H51V29C51 34 44 34 43 29C41 33 35 33 34 29C33 38 25 38 24 29C22 33 15 33 15 29Z")
		),
		"bishop": (
			_body("M22 65C12 58 14 42 25 35C30 31 31 25 31 18H41C41 25 42 31 47 35C58 42 60 58 50 65Z")
			+ _rect(30, 5, 12, 12, 4) + _line("M45 38L34 50", 3.6) + _line("M22 57H50", 2.4)
		),
		"knight": (
			_moved("translate(5 -2) scale(.86)", _horse()) + _body("M19 47H57L53 65H23Z")
			+ _line("M30 53L31 60M38 53V60M46 53L45 60", 2.6)
		),
		"queen": (
			_body("M32.5 42H39.5V58H32.5Z") + _rect(21, 57, 30, 8, 3)
			+ _body("M22 41L14 14L26 23L29 10L36 21L43 10L46 23L58 14L50 41C46 48 26 48 22 41Z") + _disc(14, 12, 4)
			+ _disc(29, 8, 4) + _disc(43, 8, 4) + _disc(58, 12, 4) + _line("M24 34H48", 2.4) + _dot(32, 39.5, 1.6)
			+ _dot(40, 38.5, 1.6)
		),
		"king": (
			_cross(3) + _body("M19 65V45C19 36 29 34 30 25V19H42V25C43 34 53 36 53 45V65Z") + _rect(19, 44, 34, 14, 0)
			+ _fill("M28 55L27 47.5L32 50.5L36 46.5L40 50.5L45 47.5L44 55Z") + _body("M27 22L28 14H44L45 22Z")
			+ _line("M33 18V19M39 18V19", 2)
		),
	}


# --- Natal ---------------------------------------------------------------------
#
# Papai Noel, Mamãe Noel, árvore, rena, chaminé com neve e boneco de neve. A
# insígnia fica em cima, como nos outros: a cruz do rei, a coroa da dama, a
# estrela do bispo.


## Uma galhada: o contorno grosso e o miolo por cima, para ter corpo.
static func _antler(d: String) -> String:
	var stroke := '<path d="%s" stroke="%s" stroke-width="%s" stroke-linecap="round" stroke-linejoin="round"/>\n'
	return stroke % [d, "{L}", 8.6] + stroke % [d, "{B}", 3]


static func _star(x: float, y: float, reach: float) -> String:
	var points := PackedStringArray()
	for i in 10:
		var at := Vector2(x, y) + Vector2.from_angle(-PI / 2 + i * PI / 5) * (reach if i % 2 == 0 else reach * 0.48)
		points.append("%.1f %.1f" % [at.x, at.y])
	return _body("M" + "L".join(points) + "Z")


static func _christmas() -> Dictionary:
	return {
		"pawn": _moved("translate(-5.4 -9.75) scale(1.15)",
			_disc(36, 51, 14.5) + _disc(36, 30, 11) + _body("M25 23H47V18H42V8H30V18H25Z") + _fill("M31 15H41V18H31Z")
			+ _dot(32, 28.5, 1.9) + _dot(40, 28.5, 1.9) + _fill("M35 32L45 34.5L35 36.5Z") + _dot(36, 47, 2)
			+ _dot(36, 54, 2) + _dot(36, 60.5, 1.6)
		),
		"rook": (
			_body("M19 65V28H53V65Z")
			+ _line("M19 40H53M19 52.5H53M36 40V52.5M28 29V40M44 29V40M28 53V64M44 53V64", 2.4)
			+ _body("M14 30C10 30 9 21 15 20C15 12 25 10 28 15C32 8 44 9 45 16C51 11 59 15 57 21C63 22 62 30 57 30C55 30 54 36 50 36C46 36 46 30 42 30C38 30 38 33 34 33C30 33 30 30 14 30Z")
		),
		"bishop": (
			_body("M31 56H41V65H31Z") + _body("M36 12L58 57H14Z") + _body("M36 10L50 38C44 41 28 41 22 38Z")
			+ _line("M20 50Q36 56 52 48", 2.6) + _dot(31, 31, 2.2) + _dot(41, 34, 2.2) + _dot(28, 46, 2.2)
			+ _dot(40, 46, 2.2) + _star(36, 10, 8.5)
		),
		"knight": (
			_antler("M43 24C50 20 53 13 52 6M50 16C56 16 60 12 61 8") + _antler("M31 24C25 19 22 13 23 6M25 15C19 15 15 12 14 8")
			+ _body("M24 30C14 25 10 30 12 34C15 39 21 38 24 37Z") + _body("M48 30C58 25 62 30 60 34C57 39 51 38 48 37Z")
			+ _body("M20 65C20 56 24 52 28 50H44C48 52 52 56 52 65Z")
			+ _body("M36 21C47 21 50 29 48 38C47 45 46 56 36 56C26 56 25 45 24 38C22 29 25 21 36 21Z")
			+ _dot(30, 35, 2.5) + _dot(42, 35, 2.5) + _dot(36, 48, 5.6) + '<circle cx="34.2" cy="46.2" r="1.5" fill="{B}"/>\n'
		),
		"queen": (
			_body("M17 65C17 54 24 50 30 49H42C48 50 55 54 55 65Z") + _disc(36, 17, 8.5)
			+ _body("M18 41C14 24 24 18 36 18C48 18 58 24 54 41C53 48 47 51 36 51C25 51 19 48 18 41Z")
			+ _body("M23 42C22 32 30 33 36 27C42 33 50 32 49 42C48 50 42 52 36 52C30 52 24 50 23 42Z")
			+ _line("M34.2 40A4.2 4.2 0 1 0 25.8 40A4.2 4.2 0 1 0 34.2 40M46.2 40A4.2 4.2 0 1 0 37.8 40A4.2 4.2 0 1 0 46.2 40M34.2 40H37.8", 2)
			+ _line("M32.5 47Q36 49.5 39.5 47", 2.2) + _body("M25 19L22 5L30 10.5L36 2.5L42 10.5L50 5L47 19Q36 14 25 19Z")
			+ _line("M29 58H43", 2.4) + _dot(36, 62, 1.8)
		),
		"king": _body("M35.5 18V11H30.5V4.5H35.5V1H42.5V4.5H47.5V11H42.5V18Z") + _moved("translate(3.6 8.5) scale(.9 .87)",
			_body("M13 65C13 54 19 48 28 46H44C53 48 59 54 59 65Z") + _body("M19 33C13 48 22 62 36 63C50 62 59 48 53 33Z")
			+ _body("M25 28H47V36C47 41 41 43 36 43C31 43 25 41 25 36Z") + _dot(31, 34, 2.1) + _dot(41, 34, 2.1)
			+ _body("M36 42C31 38 25 41 23 46C28 48 33 48 36 45C39 48 44 48 49 46C47 41 41 38 36 42Z")
			+ _body("M21 25C22 12 32 6 42 9C50 11 55 17 57 25L51 27Z")
			+ _body("M19 24H52Q55 24 55 27.5Q55 31 52 31H19Q16 31 16 27.5Q16 24 19 24Z") + _disc(58, 28, 5.5)
		),
	}
