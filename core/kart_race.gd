class_name KartRace
extends RefCounted

## A corrida de kart, sem nó: voltas, checkpoints, quanto cada um andou, posições,
## chegada e a ajuda a quem ficou para trás.
##
## Só conhece a linha central pelo comprimento: quem chama passa, a cada tick, o
## ponto da linha mais perto de cada piloto (`Curve3D.get_closest_offset`).
##
## A linha é cortada em [member sections] trechos iguais, e o começo de cada
## trecho é um checkpoint; o do trecho 0 é a chegada. O piloto só passa ao
## checkpoint seguinte entrando no trecho dele: cortar caminho pula um trecho e
## não conta, e a ré não volta checkpoint nenhum. A volta conta ao entrar no
## trecho 0 depois do último.
##
## A largada fica atrás da linha (no último trecho), com [member Racer.lap] 0:
## cruzar a linha pela primeira vez é o começo da volta 1, e cruzá-la com a
## volta [member laps] completa é a chegada.

## A ajuda a quem está atrás: até 8% a mais na velocidade máxima, toda ela a
## [constant ASSIST_RANGE] m ou mais do líder. Quem lidera nunca recebe.
const ASSIST_MAX := 0.08
const ASSIST_RANGE := 80.0


class Racer:
	## 0 antes da largada; [member laps] + 1 depois da chegada.
	var lap := 0
	## O próximo trecho a entrar (o checkpoint seguinte).
	var next := 0
	## O quanto andou desde a linha de largada antes de cruzá-la (m), com as
	## voltas. Não passa do próximo checkpoint, então atalho não adianta.
	var distance := 0.0
	## O tempo de prova na chegada (s); -1 correndo.
	var finish := -1.0


var length := 0.0
var sections := 12
## Quantas voltas tem a corrida: menos nas pistas grandes.
var laps := 3
## O tempo de prova (s), contado desde a largada pelos ticks.
var time := 0.0
var racers: Array[Racer] = []


func _init(track_length: float, count: int, track_sections := 12, race_laps := 3) -> void:
	length = track_length
	sections = track_sections
	laps = race_laps
	for i in count:
		racers.append(Racer.new())


## Um tick do piloto `i`, que está em `offset` na linha central.
func update(i: int, offset: float) -> void:
	var racer := racers[i]
	if racer.finish >= 0.0:
		return
	var section := length / sections
	offset = fposmod(offset, length)
	var here := mini(int(offset / section), sections - 1)
	if here == racer.next:
		racer.next = (racer.next + 1) % sections
		if here == 0:
			racer.lap += 1
			if racer.lap > laps:
				racer.finish = time
	# O trecho onde ele deve estar e o quanto andou nele (negativo de ré). No
	# último trecho a volta ainda não subiu, e a conta emenda na linha.
	var base := posmod(racer.next - 1, sections) * section
	var into := wrapf(offset - base, -length * 0.5, length * 0.5)
	racer.distance = racer.lap * length + base + minf(into, section)


## A volta para mostrar: de 1 a [member laps].
func lap_of(i: int) -> int:
	return clampi(racers[i].lap, 1, laps)


func finished(i: int) -> bool:
	return racers[i].finish >= 0.0


## Os pilotos do primeiro ao último: quem chegou, pelo tempo; os outros, por
## quanto andaram.
func order() -> Array[int]:
	var all: Array[int] = []
	for i in racers.size():
		all.append(i)
	all.sort_custom(func(a: int, b: int) -> bool:
		var ra := racers[a]
		var rb := racers[b]
		if ra.finish >= 0.0 or rb.finish >= 0.0:
			if ra.finish >= 0.0 and rb.finish >= 0.0:
				return ra.finish < rb.finish if ra.finish != rb.finish else a < b
			return ra.finish >= 0.0
		return ra.distance > rb.distance if ra.distance != rb.distance else a < b)
	return all


## A posição de `i`: 1 é o primeiro.
func place_of(i: int) -> int:
	return order().find(i) + 1


## O quanto a velocidade máxima de `i` sobe agora (0 a [constant ASSIST_MAX]).
func assist(i: int) -> float:
	var lead := 0.0
	for racer in racers:
		lead = maxf(lead, racer.distance)
	if racers[i].finish >= 0.0 or racers[i].distance >= lead:
		return 0.0
	return ASSIST_MAX * clampf((lead - racers[i].distance) / ASSIST_RANGE, 0.0, 1.0)


## O tempo de chegada de `i`: o de verdade ou, para quem ainda corre, o de agora
## mais o que falta no ritmo médio que ele teve.
func finish_time(i: int) -> float:
	var racer := racers[i]
	if racer.finish >= 0.0:
		return racer.finish
	var total := (laps + 1) * length
	var run := racer.distance - length
	var pace := run / time if time > 0.0 and run > 0.0 else 1.0
	return time + (total - racer.distance) / maxf(pace, 1.0)
