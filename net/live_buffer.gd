class_name LiveBuffer
extends RefCounted

## As amostras de quem joga do outro lado (pose, posição), e o ponto entre duas
## delas que a tela mostra agora.
##
## A tela anda um pouco atrás da última amostra, para ter sempre duas em volta.
## Quanto atrás é medido, e não fixo: o intervalo entre amostras mais a oscilação
## das chegadas nos últimos segundos, entre `MIN_DELAY` e `MAX_DELAY`. No Wi-Fi ela cai quase ao mínimo;
## no 4G cresce o bastante para um pacote atrasado não virar engasgo.
##
## O tempo das amostras é o de quem manda (o passo de física, em segundos); o
## `now` é o daqui. A diferença entre os dois relógios não importa: o que conta
## é a menor diferença vista, que é a chegada mais rápida.
##
## Puro, sem nó e sem relógio próprio: quem usa passa o `now`, e o teste também.

const MIN_DELAY := 0.05
const MAX_DELAY := 0.4
## Folga sobre a oscilação medida.
const MARGIN := 0.02
## Quanto tempo de chegadas entra na medida.
const WINDOW := 3.0
## Quanto a tela adianta, por segundo, quando a rede melhora: no mínimo isto, e
## mais quando está muito atrás (o que chegou de uma vez), até o dobro da
## velocidade. Para trás ela nunca vai: se a rede piora, ela espera.
const CATCH_UP := 0.1
const SIZE := 64

## [tempo de quem mandou, valor, chegada menos tempo de quem mandou], em ordem.
var _samples: Array = []
## [quando chegou, chegada menos tempo de quem mandou, distância da anterior].
var _arrivals: Array = []
var _base := INF
## -1 até a primeira amostra.
var _delay := -1.0
var _target := MAX_DELAY
var _shown := -INF
var _last_now := -INF


## Guarda a amostra. Falso se ela já chegou, ou se é velha demais para a tela.
func push(at: float, value: Variant, now: float) -> bool:
	if at <= _shown and not _samples.is_empty():
		return false
	var index := _samples.bsearch_custom(at, func(sample: Array, key: float) -> bool: return sample[0] < key)
	if index < _samples.size() and is_equal_approx(_samples[index][0], at):
		return false
	# Só a que chega por último diz o intervalo: a que preenche um buraco não.
	var gap: float = at - _samples[-1][0] if index == _samples.size() and index > 0 else 0.0
	_samples.insert(index, [at, value, now - at])
	if _samples.size() > SIZE:
		_samples.pop_front()
	_arrivals.append([now, now - at, gap])
	while _arrivals[0][0] < now - WINDOW:
		_arrivals.pop_front()
	_base = INF
	var worst := -INF
	var widest := 0.0
	for arrival in _arrivals:
		_base = minf(_base, arrival[1])
		worst = maxf(worst, arrival[1])
		widest = maxf(widest, arrival[2])
	# Até a próxima chegar a tela anda um intervalo inteiro, e ainda precisa de
	# uma amostra à frente.
	_target = clampf(worst - _base + widest + MARGIN, MIN_DELAY, MAX_DELAY)
	if _delay < _target:
		_delay = _target
	return true


## As duas amostras em volta do que a tela mostra agora, e quanto andar da
## primeira para a segunda: `[de, para, peso]`. Antes da primeira e depois da
## última, as duas são a mesma e o peso é 0. Vazio enquanto nada chegou.
func at(now: float) -> Array:
	if _samples.is_empty():
		return []
	if _last_now == -INF:
		# A primeira vez começa da amostra mais antiga, mesmo que várias tenham
		# chegado juntas: a jogada aparece inteira, e não do meio.
		_delay = maxf(_delay, _samples[0][2] - _base)
	elif _delay > _target:
		var rate := clampf(_delay - _target, CATCH_UP, 1.0)
		_delay = maxf(_target, _delay - rate * (now - _last_now))
	_last_now = now
	_shown = maxf(_shown, now - _base - _delay)
	while _samples.size() > 2 and _samples[1][0] <= _shown:
		_samples.pop_front()
	var first: Array = _samples[0]
	if _shown <= first[0] or _samples.size() == 1:
		return [first[1], first[1], 0.0]
	var second: Array = _samples[1]
	if _shown >= second[0]:
		return [second[1], second[1], 0.0]
	return [first[1], second[1], (_shown - first[0]) / (second[0] - first[0])]


## Quanto a tela está atrás da chegada mais rápida, em segundos.
func delay() -> float:
	return _delay


## O tempo (de quem mandou) que a tela mostrou por último.
func shown() -> float:
	return _shown
