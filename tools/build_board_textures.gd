extends SceneTree

## Gera as texturas dos tabuleiros da loja (`Cosmetics`, encaixe `board`) em
## `assets/boards/`. Rodar de novo depois de mexer aqui:
##
##   godot --headless --path . --script res://tools/build_board_textures.gd
##
## Cada textura cobre o tabuleiro inteiro (8×8 casas) e é em tons de cinza perto
## do branco: o `BoardView` recorta a região de cada casa e multiplica pela cor
## clara ou escura da skin. Assim uma textura só serve às duas cores, e a casa
## vizinha continua o veio em vez de repetir o mesmo pedaço.

const SIZE := 512
## As de desenho miúdo (pedra, costura, azulejo): em 512 a casa tem 64 px, e na
## tela ela passa de 130.
const FINE := 1024
const OUT := "res://assets/boards"


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	_save("wood", _wood)
	_save("marble", _marble)
	_save("candy", _candy)
	_save("neon", _neon)
	_save("pioneer", _pioneer)
	_save("boardwalk", _boardwalk, FINE)
	_save("leather", _leather, FINE)
	_save("tile", _tile, FINE)
	_save("cloth", _cloth, FINE)
	_save("slate", _slate, FINE)
	_save("snow", _snow, FINE)
	quit()


func _save(name: String, shade: Callable, side := SIZE) -> void:
	var image := Image.create_empty(side, side, false, Image.FORMAT_L8)
	for y in side:
		for x in side:
			var value: float = shade.call(float(x) / side, float(y) / side)
			image.set_pixel(x, y, Color(value, value, value))
	var path := "%s/%s.png" % [OUT, name]
	image.save_png(path)
	print("ok ", path)


static func _noise(seed: int, frequency: float) -> FastNoiseLite:
	var noise := FastNoiseLite.new()
	noise.seed = seed
	noise.frequency = frequency
	noise.fractal_octaves = 4
	return noise


## Veio de madeira na horizontal: anéis ondulados pelo ruído, mais a fibra fina.
## O `BoardView` deita a textura nas casas escuras, então o veio alterna.
var _rings := _noise(7, 1.0)
var _fiber := _noise(11, 1.0)
func _wood(u: float, v: float) -> float:
	var ring := v * 30.0 + _rings.get_noise_2d(u * 0.9, v * 2.2) * 2.2
	var grain := pow(0.5 + 0.5 * sin(ring * TAU), 3.0)
	var fiber := 0.5 + 0.5 * _fiber.get_noise_2d(u * 2.0, v * 90.0)
	return 0.80 + 0.09 * (1.0 - grain) + 0.11 * fiber


## Mármore: veios finos e escuros numa diagonal torcida pela turbulência.
var _turbulence := _noise(23, 1.0)
var _cloud := _noise(29, 1.0)
func _marble(u: float, v: float) -> float:
	var twist := _turbulence.get_noise_2d(u * 1.6, v * 1.6)
	var band := absf(sin((u * 1.3 + v * 0.8) * TAU + twist * 3.2))
	var thin := absf(sin((u * 0.6 - v * 1.9) * TAU + twist * 4.5))
	var vein := smoothstep(0.0, 0.10, band) * (0.55 + 0.45 * smoothstep(0.0, 0.05, thin))
	return clampf(0.80 + 0.15 * vein + 0.05 * _cloud.get_noise_2d(u * 5.0, v * 5.0), 0.0, 1.0)


## Listras diagonais de bala, duas por casa.
func _candy(u: float, v: float) -> float:
	var stripe := fposmod((u + v) * 16.0, 1.0)
	var edge := 0.04
	var on := smoothstep(0.5 - edge, 0.5 + edge, stripe) * (1.0 - smoothstep(1.0 - edge, 1.0, stripe))
	on = maxf(on, 1.0 - smoothstep(0.0, edge, stripe))
	return 1.0 - 0.13 * on


## Neon: cada casa escura por dentro e acesa na borda. A cor da skin é a do tubo.
func _neon(u: float, v: float) -> float:
	var cell := Vector2(fposmod(u * 8.0, 1.0), fposmod(v * 8.0, 1.0))
	var edge := minf(minf(cell.x, 1.0 - cell.x), minf(cell.y, 1.0 - cell.y))
	return 0.24 + 0.76 * exp(-edge * 22.0)


## Pioneiro: nebulosa suave e estrelas espalhadas, que acendem acima da cor da
## casa. As estrelas caem por casa (uma grade fina com sorteio fixo), então o
## céu continua de uma casa para a vizinha.
var _nebula := _noise(41, 1.0)
func _pioneer(u: float, v: float) -> float:
	var cloud := 0.5 + 0.5 * _nebula.get_noise_2d(u * 3.0, v * 3.0)
	var grid := Vector2(u, v) * 48.0
	var cell := grid.floor()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(cell)
	var star := 0.0
	if rng.randf() < 0.22:
		var at := cell + Vector2(rng.randf_range(0.2, 0.8), rng.randf_range(0.2, 0.8))
		var radius := rng.randf_range(0.07, 0.16)
		star = exp(-grid.distance_squared_to(at) / (radius * radius))
	return clampf(0.84 + 0.08 * cloud + 0.4 * star, 0.0, 1.0)


## Onde o ponto cai dentro da casa dele, 0..1 em cada eixo.
static func _in_square(u: float, v: float) -> Vector2:
	return Vector2(fposmod(u * 8.0, 1.0), fposmod(v * 8.0, 1.0))


## A distância, em casas, até a borda mais perto.
static func _edge(at: Vector2) -> float:
	return minf(minf(at.x, 1.0 - at.x), minf(at.y, 1.0 - at.y))


## Pedra portuguesa: pedrinhas tortas com rejunte. As de uma casa não passam para
## a vizinha (só disputam entre si), como no calçadão de verdade, em que a cor
## muda na junta.
const STONES := 5
var _stone_at := _scatter(STONES * 8)
static func _scatter(side: int) -> PackedVector3Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 53
	var out := PackedVector3Array()
	for y in side:
		for x in side:
			out.append(Vector3(x + rng.randf_range(0.22, 0.78), y + rng.randf_range(0.22, 0.78), rng.randf()))
	return out
var _grit := _noise(59, 1.0)
func _boardwalk(u: float, v: float) -> float:
	var side := STONES * 8
	var at := Vector2(u, v) * side
	var square := Vector2i(at) / STONES
	var first := 9.0
	var second := 9.0
	var tone := 0.0
	for y in range(maxi(int(at.y) - 1, square.y * STONES), mini(int(at.y) + 2, (square.y + 1) * STONES)):
		for x in range(maxi(int(at.x) - 1, square.x * STONES), mini(int(at.x) + 2, (square.x + 1) * STONES)):
			var stone := _stone_at[y * side + x]
			var distance := at.distance_to(Vector2(stone.x, stone.y))
			if distance < first:
				second = first
				first = distance
				tone = stone.z
			else:
				second = minf(second, distance)
	var joint := smoothstep(0.04, 0.15, minf(second - first, _edge(_in_square(u, v)) * STONES * 2.0))
	var grit := 0.03 * _grit.get_noise_2d(u * 60.0, v * 60.0)
	return clampf(lerpf(0.66, 0.87 + 0.12 * tone + grit, joint), 0.0, 1.0)


## Couro: o grão miúdo, cada casa estofada (mais escura na beira) e o pesponto em
## volta, com a linha clara e o furo escuro entre um ponto e outro.
var _grain := _noise(61, 1.0)
func _leather(u: float, v: float) -> float:
	var at := _in_square(u, v)
	var edge := _edge(at)
	var wrinkle := absf(_grain.get_noise_2d(u * 46.0, v * 46.0))
	var value := 0.74 + 0.14 * smoothstep(0.0, 0.22, edge) + 0.16 * smoothstep(0.0, 0.16, wrinkle) - 0.10
	value *= smoothstep(-0.02, 0.025, edge)
	var along := at.x if minf(at.y, 1.0 - at.y) < minf(at.x, 1.0 - at.x) else at.y
	var stitch := absf(fposmod(along * 9.0, 1.0) - 0.5)
	var off := absf(edge - 0.085)
	if off < 0.017 and edge > 0.06:
		value = lerpf(value, 1.0 if stitch < 0.34 else 0.45, smoothstep(0.017, 0.010, off))
	return clampf(value, 0.0, 1.0)


## Azulejo: a flor de quatro pétalas no meio, um quarto de rosácea em cada canto
## (que fecha com o das vizinhas) e o rejunte. O motivo é só um tom abaixo, para
## não brigar com a peça.
func _tile(u: float, v: float) -> float:
	var at := _in_square(u, v)
	var centre := at - Vector2(0.5, 0.5)
	var corner := Vector2(minf(at.x, 1.0 - at.x), minf(at.y, 1.0 - at.y))
	var soft := 0.012
	var ink := 0.0
	# Pétalas: o contorno de uma rosa de quatro folhas nas diagonais.
	var petal := 0.36 * absf(sin(2.0 * centre.angle()))
	ink = maxf(ink, 1.0 - smoothstep(0.016, 0.016 + soft, absf(centre.length() - petal)))
	ink = maxf(ink, 0.45 * (1.0 - smoothstep(-soft, 0.0, centre.length() - petal)))
	ink = maxf(ink, 1.0 - smoothstep(0.045, 0.045 + soft, centre.length()))
	# Os cantos.
	var ring := corner.length()
	ink = maxf(ink, 1.0 - smoothstep(0.014, 0.014 + soft, absf(ring - 0.27)))
	ink = maxf(ink, 0.6 * (1.0 - smoothstep(0.15, 0.15 + soft, ring)))
	var glaze := 0.02 * (1.0 - at.x - at.y)
	var value := 0.98 + glaze - 0.17 * ink
	return clampf(lerpf(0.70, value, smoothstep(0.004, 0.022, _edge(at))), 0.0, 1.0)


## Toalha: a trama do tecido, fio por cima e fio por baixo, com um amassado leve.
var _crease := _noise(67, 1.0)
func _cloth(u: float, v: float) -> float:
	var threads := Vector2(u, v) * 8.0 * 14.0
	var over := (int(threads.x) + int(threads.y)) % 2 == 0
	var across := fposmod(threads.y if over else threads.x, 1.0)
	var weave := sin(across * PI)
	var crease := _crease.get_noise_2d(u * 3.0, v * 3.0)
	return clampf(0.80 + 0.13 * weave + (0.03 if over else 0.0) + 0.10 * crease, 0.0, 1.0)


## Ardósia: lascas em camadas, com a quina de cada uma marcada, e o pó por cima.
var _layers := _noise(71, 1.0)
var _dust := _noise(73, 1.0)
func _slate(u: float, v: float) -> float:
	var height := _layers.get_noise_2d(u * 5.0 + v * 2.0, v * 9.0 - u * 2.0) * 5.0
	var step := fposmod(height, 1.0)
	var chip := smoothstep(0.0, 0.10, step) * (1.0 - 0.35 * step)
	var dust := _dust.get_noise_2d(u * 70.0, v * 70.0)
	var value := 0.78 + 0.16 * chip + 0.05 * dust
	return clampf(lerpf(0.62, value, smoothstep(0.0, 0.02, _edge(_in_square(u, v)))), 0.0, 1.0)


## Neve e pinheiro: um floco por casa, perto do canto para a peça não o cobrir.
## Na casa clara ele é sombra; na escura (o pinheiro) é neve, mais claro que o
## resto. Por isso a cor escura da skin é mais viva que a da casa pronta.
func _snow(u: float, v: float) -> float:
	var cell := Vector2i(int(u * 8.0), int(v * 8.0))
	var dark := (cell.x + cell.y) % 2 == 1
	var corner := Vector2(0.27 if (cell.y * 3 + cell.x) % 2 == 0 else 0.73, 0.27 if cell.x % 3 != 0 else 0.73)
	var flake := _flake(_in_square(u, v) - corner, 0.17)
	var powder := 0.02 * _cloud.get_noise_2d(u * 9.0, v * 9.0)
	return clampf((0.76 + 0.24 * flake if dark else 0.98 - 0.17 * flake) + powder, 0.0, 1.0)


## Um floco de neve de seis braços, cada um com um par de farpas: 0 fora, 1 no
## traço. `at` é o ponto a partir do meio dele.
static func _flake(at: Vector2, reach: float) -> float:
	if at.length() > reach * 1.2:
		return 0.0
	# Dobrado num braço só: o ângulo até o braço mais perto, sem sinal.
	var angle := absf(fposmod(at.angle() + PI / 6, PI / 3) - PI / 6)
	var arm := Vector2(cos(angle), sin(angle)) * at.length() / reach
	var line := _to_segment(arm, Vector2.ZERO, Vector2.RIGHT)
	line = minf(line, _to_segment(arm, Vector2(0.55, 0.0), Vector2(0.82, 0.27)))
	return 1.0 - smoothstep(0.05, 0.10, line)


static func _to_segment(at: Vector2, from: Vector2, to: Vector2) -> float:
	return at.distance_to(Geometry2D.get_closest_point_to_segment(at, from, to))
