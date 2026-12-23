class_name VolleyNet
extends RefCounted

## O vôlei entre aparelhos, sem cena e sem rede: o que se manda, o que se faz com o que
## chega, e a previsão (plano "Cascapp — kart e vôlei online").
##
## Um aparelho é o **juiz**: roda a partida ([method judge_step]), com os bots, e manda o
## estado inteiro. Os outros são **convidados** ([method guest_step]): mandam as próprias
## entradas e, sem esperar, jogam a mesma conta à frente. Cada estado que chega é
## restaurado e os ticks seguintes são refeitos com as entradas daqui, então o próprio
## jogador responde no tick do comando e a partida é sempre a do juiz.
##
## **O relógio.** Os ticks são os do juiz. O convidado anda adiantado o bastante para a
## entrada do tick `t` chegar antes de o juiz jogar o `t`. Quanto é isso depende da rede:
## o juiz conta a folga com que as entradas chegam, ela volta no estado, e o convidado
## adianta ou espera uns ticks ([method _tune]).
##
## **O que se vê** ([member view]). A conta adiantada não serve de desenho: o passe de outra
## pessoa só chega depois que a bola, aqui, já caiu na areia. Então os outros aparecem no
## último tempo confirmado, e a bola com eles. Quando a jogada passa a ser daqui, ela
## alcança o tick de agora durante o voo, um pouco mais depressa, e chega à mão na hora.
##
## **O que se perde.** Cada pacote de entradas repete as últimas, e cada estado é inteiro:
## nada é pedido de novo. O aperto que chega atrasado vale no tick em que chegou.
##
## **O que se anuncia** ([method take_events]). O próprio golpe sai na hora. O resto, os
## golpes dos outros, a queda e o ponto, só sai confirmado: aqui a bola pode ter tocado a
## areia porque a defesa de alguém ainda não chegou. Os últimos vão numerados em cada
## estado, e nenhum sai duas vezes. Saem quando a vista chega ao tick deles.

## Os tipos no canal (`Net.send_live`). O carimbo é o tick.
const INPUT := 6
const STATE := 7
## "Carreguei a quadra" (1 é quem acabou de abrir a cena, 0 quem só perdeu a rede), e o
## saque inicial: qual partida, quem senta em cada lugar e quem é o juiz.
const LOADED := 8
const GO := 9

## De quantos em quantos ticks se manda: 20 por segundo.
const EVERY := 3
## Quantos ticks de entradas cada pacote repete.
const REPEAT := 15
## Quanto o convidado começa à frente do juiz, e o máximo que anda sem notícia dele.
const LEAD := 12
const AHEAD_MAX := 45
## Um aperto mais atrasado que isto não vale mais, e sem notícia por mais que `SILENT` o
## jogador para.
const LATE_MAX := 15
const SILENT := 30
## Sem notícia por isto (ticks), um bot joga no lugar até ela chegar: o relay leva até 50 s
## para notar um app em segundo plano.
const GONE := 90
## Por quantos ticks a folga é medida, e a parte das entradas que pode chegar atrasada.
const WINDOW := 60
const LATE_SHARE := 0.05
## Os últimos acontecimentos que cada estado leva, em bytes de `EVENT`.
const LOG := 8
const EVENT := 6
const TYPES := ["hit", "land", "point", "over"]
## Quantos ticks da bola a vista ganha por tick ao alcançar o presente (o mínimo e o
## máximo), e quantos perde ao voltar para o tempo dos outros. E quantos antes da queda ela
## tem de ter chegado.
const CATCH_MIN := 0.3
const CATCH_MAX := 2.0
const FALL_BACK := 0.35
const CONTACT := 12.0
## A folga (ticks) entre a maior distância até o juiz e a de agora que é só oscilação.
const JITTER := 8.0

var sim: VolleySim = null
## O que se desenha: a própria partida no juiz, e outra, montada a cada tick, no convidado.
var view: VolleySim = null
## O jogador deste aparelho.
var me := 0
var tick := 0
## O tick do último estado do juiz; -1 até o primeiro.
var confirmed := -1

var _events: Array[Dictionary] = []

# O juiz: por jogador, as entradas que esperam a vez, a mais nova que chegou, o último
# direcional, o aperto atrasado e as folgas.
var _inbox: Array[Dictionary] = []
var _seen: Array[int] = []
## O tick em que a última notícia de cada um chegou.
var _heard: Array[int] = []
var _held: Array[Vector2] = []
var _late: Array[int] = []
var _slack: Array[Array] = []
## Os últimos acontecimentos, já em bytes, e quantos houve até aqui.
var _log := PackedByteArray()
var _count := 0

# O convidado: as entradas que o juiz ainda não confirmou, o último estado como chegou, os
# golpes já anunciados, e os ticks a adiantar (ou, negativo, a esperar).
var _mine := {}
var _last_body := PackedByteArray()
var _early: Array[int] = []
var _shift := 0
var _tuned := 0
## A vista: o estado de cada tick, e quantos ticks atrás de agora estão os outros e a bola.
var _trace := {}
var _far := 0.0
var _near := 0.0
var _mine_to_play := false
var _from := VolleySim.new()
var _to := VolleySim.new()
## Os acontecimentos que esperam a vista: [tick, acontecimento].
var _due: Array[Array] = []


func _init(match_sim: VolleySim, index: int) -> void:
	sim = match_sim
	view = match_sim
	me = index
	for a in sim.athletes:
		_from.add(a.team, Vector2.ZERO)
		_to.add(a.team, Vector2.ZERO)
	_clear_inbox()


func _clear_inbox() -> void:
	_inbox.clear()
	_seen.clear()
	_heard.clear()
	_held.clear()
	_late.clear()
	_slack.clear()
	for i in sim.athletes.size():
		_inbox.append({})
		_seen.append(-1)
		_heard.append(tick)
		_held.append(Vector2.ZERO)
		_late.append(0)
		_slack.append([])


## O que aconteceu desde a última chamada, no formato de `VolleySim.events`.
func take_events() -> Array[Dictionary]:
	var all := _events
	_events = []
	return all


# --- as entradas ------------------------------------------------------------------

## O direcional como ele viaja: o mesmo número nos dois aparelhos.
static func _round_stick(stick: Vector2) -> Vector2:
	var s := stick.limit_length(1.0) * 127.0
	return Vector2(roundi(s.x), roundi(s.y)) / 127.0


## As últimas entradas daqui, da mais velha à mais nova, que é a do tick `tick - 1`.
func input_body() -> PackedByteArray:
	var out := StreamPeerBuffer.new()
	for t in range(tick - REPEAT, tick):
		var entry: Array = _mine.get(t, [Vector2.ZERO, 0])
		out.put_8(roundi(entry[0].x * 127.0))
		out.put_8(roundi(entry[0].y * 127.0))
		out.put_8(entry[1])
	return out.data_array


## As entradas do jogador `who`, cuja mais nova é a do tick `newest`.
func take_input(who: int, newest: int, body: PackedByteArray) -> void:
	if who < 0 or who >= _seen.size() or body.size() != REPEAT * 3 or newest <= _seen[who] or newest > tick + 4 * AHEAD_MAX:
		return
	for k in REPEAT:
		var t := newest - REPEAT + 1 + k
		if t <= _seen[who]:
			continue
		var stick := Vector2(body.decode_s8(k * 3), body.decode_s8(k * 3 + 1)) / 127.0
		var buttons := body[k * 3 + 2] & 3
		if t >= tick:
			_inbox[who][t] = [stick, buttons]
		else:
			_held[who] = stick
			if tick - t <= LATE_MAX:
				_late[who] |= buttons
	_seen[who] = newest
	_heard[who] = tick


## A cadeira de `who` trocou de dono: o que chegou do anterior não vale.
func forget(who: int) -> void:
	_inbox[who].clear()
	_seen[who] = -1
	_heard[who] = tick
	_held[who] = Vector2.ZERO
	_late[who] = 0
	_slack[who].clear()


## Já chegou alguma entrada de `who` desde o começo, ou desde [method forget].
func hears(who: int) -> bool:
	return _seen[who] >= 0


## `who` está calado há tempo demais para ser só a rede.
func gone(who: int) -> bool:
	return tick - _heard[who] > GONE


# --- o juiz -----------------------------------------------------------------------

## Um tick da partida. Quem chama já pôs as entradas daqui e as dos bots; as de `remote`
## (índices de quem joga em outro aparelho) saem do que chegou.
func judge_step(remote: Array) -> void:
	for who: int in remote:
		var slack: Array = _slack[who]
		# De quem ainda não mandou nada a este juiz não há folga a medir.
		if hears(who):
			slack.append(_seen[who] - tick)
		if slack.size() > WINDOW:
			slack.pop_front()
		var entry: Array = _inbox[who].get(tick, [_held[who] if _seen[who] > tick - SILENT else Vector2.ZERO, 0])
		_inbox[who].erase(tick)
		_held[who] = entry[0]
		_press(who, entry[0], entry[1] | _late[who])
		_late[who] = 0
		sim.athletes[who].pace = 1.0
	sim.step()
	tick += 1
	for event in sim.events:
		_events.append(event)
		_log.append_array(_pack_event(event, tick))
		_count += 1
	_log = _log.slice(maxi(0, _log.size() - LOG * EVENT))


func _press(who: int, stick: Vector2, buttons: int) -> void:
	var a := sim.athletes[who]
	a.stick = stick
	a.hit = buttons & 1 != 0
	a.jump = buttons & 2 != 0


## O estado do tick `tick`: a partida, a folga de cada um e os últimos acontecimentos.
func state_body() -> PackedByteArray:
	var body := sim.pack()
	var tail := StreamPeerBuffer.new()
	for slack in _slack:
		var sorted := slack.duplicate()
		sorted.sort()
		tail.put_8(clampi(sorted[int(sorted.size() * LATE_SHARE)], -100, 100) if not sorted.is_empty() else 0)
	tail.put_u16(_count & 0xFFFF)
	body.append_array(tail.data_array)
	body.append_array(_log)
	body.resize(sim.pack().size() + _slack.size() + 2 + LOG * EVENT)
	return body


static func _pack_event(event: Dictionary, at_tick: int) -> PackedByteArray:
	var at: Vector2 = event.get("at", Vector2.ZERO) * 10.0
	var out := StreamPeerBuffer.new()
	out.put_8(TYPES.find(event["type"]))
	out.put_8(event.get("who", event.get("team", 0)))
	out.put_8(int(event.get("kind", 0)) | (16 if event.get("dive", false) else 0))
	out.put_8(clampi(roundi(at.x), -127, 127))
	out.put_8(clampi(roundi(at.y), -127, 127))
	out.put_u8(at_tick & 0xFF)
	return out.data_array


static func _unpack_event(body: PackedByteArray, from: int) -> Dictionary:
	match body[from]:
		0:
			return {"type": "hit", "who": body[from + 1] & 3, "kind": body[from + 2] & 15, "dive": body[from + 2] & 16 != 0}
		1:
			return {"type": "land", "at": Vector2(body.decode_s8(from + 3), body.decode_s8(from + 4)) / 10.0}
	return {"type": TYPES[clampi(body[from], 2, 3)], "team": body[from + 1] & 1}


# --- o convidado ------------------------------------------------------------------

## Um tick daqui, com o controle como está. Falso se a partida espera o juiz e o aperto
## não foi usado.
func guest_step(stick: Vector2, hit: bool, jump: bool) -> bool:
	if confirmed < 0 or tick - confirmed >= AHEAD_MAX:
		return false
	var buttons := int(hit) | int(jump) << 1
	if _shift < 0 and buttons == 0:
		_shift += 1
	else:
		_predict(_round_stick(stick), buttons)
		if _shift > 0:
			_shift -= 1
			_predict(_round_stick(stick), 0)
	_look()
	return true


func _predict(stick: Vector2, buttons: int) -> void:
	_mine[tick] = [stick, buttons]
	_press(me, stick, buttons)
	sim.step()
	tick += 1
	_trace[tick] = sim.pack()
	for event in sim.events:
		if event["type"] == "hit" and event["who"] == me:
			_events.append(event)
			_early.append(tick)


## O estado do juiz no tick `at`: volta a ele e refaz até onde este aparelho já estava.
func take_state(at: int, body: PackedByteArray) -> void:
	var size := VolleySim.PACK_MATCH + VolleySim.PACK_ATHLETE * sim.athletes.size()
	if at <= confirmed or body.size() != size + _slack.size() + 2 + LOG * EVENT:
		return
	if not sim.unpack(body.slice(0, size)):
		return
	var first := confirmed < 0
	confirmed = at
	_last_body = body
	_announce(body, size + _slack.size(), first)
	for t: int in _mine.keys():
		if t < at:
			_mine.erase(t)
	for t: int in _trace.keys():
		if t < at - 2 * AHEAD_MAX:
			_trace.erase(t)
	_trace[at] = body.slice(0, size)
	if tick <= at:
		# A primeira vez, ou o juiz passou à frente enquanto a rede engasgava.
		tick = at + LEAD
		_shift = 0
		_tuned = tick
	else:
		_tune(body.decode_s8(size + me))
	for t in range(at, tick):
		# Dos outros só se supõe que seguem para onde iam.
		var entry: Array = _mine.get(t, [Vector2.ZERO, 0])
		_press(me, entry[0], entry[1])
		sim.step()
		_trace[t + 1] = sim.pack()
	if first:
		view = VolleySim.new()
		for a in sim.athletes:
			view.add(a.team, Vector2.ZERO)
		_far = tick - at
		_near = _far
		_look()


# --- a vista ----------------------------------------------------------------------

func _look() -> void:
	# O tempo dos outros segue a maior distância até o juiz, e nunca anda para trás. O que
	# passa da oscilação de sempre foi um engasgo da rede, e some logo depois dele.
	var behind := float(tick - confirmed)
	_far = minf(maxf(behind, _far - clampf((_far - behind - JITTER) * 0.05, 0.02, 0.5)), _far + 1.0)
	if sim.phase == VolleySim.Phase.SERVE or sim.live:
		_mine_to_play = _plays()
	if _mine_to_play:
		var left := maxf(1.0, sim.time_to_land() / VolleySim.DT - CONTACT)
		_near = maxf(0.0, _near - clampf(_near / left, CATCH_MIN, CATCH_MAX))
	else:
		_near = minf(_far, _near + FALL_BACK)
	# A partida inteira no tempo dos outros...
	var f := _read(tick - _far)
	view.unpack(_from.pack())
	for i in view.athletes.size():
		view.athletes[i].pos = _from.athletes[i].pos.lerp(_to.athletes[i].pos, f)
	# ... a bola no tempo dela...
	f = _read(tick - _near)
	view.ball = _from.ball.lerp(_to.ball, f)
	view.ball_vel = _from.ball_vel
	view.live = _from.live
	view.hard = _from.hard
	view.last = _from.last
	view.touches = _from.touches
	view.since_touch = _from.since_touch
	view.flight = _from.flight
	# ... e quem joga daqui, agora.
	_copy(sim.athletes[me], view.athletes[me])
	while not _due.is_empty() and _due[0][0] <= tick - _far:
		_events.append(_due.pop_front()[1])


## Põe em `_from` e `_to` os ticks em volta de `at`, e devolve quanto andar entre os dois.
func _read(at: float) -> float:
	var t := floori(at)
	_from.unpack(_state_at(t))
	_to.unpack(_state_at(t + 1))
	return at - t


func _state_at(t: int) -> PackedByteArray:
	while not _trace.has(t) and t < tick:
		t += 1
	return _trace.get(t, _trace[tick] if _trace.has(tick) else _trace[confirmed])


static func _copy(from: VolleySim.Athlete, to: VolleySim.Athlete) -> void:
	for key: StringName in [&"pos", &"vel", &"stick", &"buffer", &"dive", &"down", &"swing", &"swing_time"]:
		to.set(key, from.get(key))


## A próxima bola é de quem joga aqui: o saque é dele, a dupla acabou de tocar, ou ela vem
## do outro lado e ele é quem está mais perto da queda.
func _plays() -> bool:
	if sim.phase == VolleySim.Phase.SERVE:
		return sim.server == me
	var a := sim.athletes[me]
	var spot := sim.landing()
	if sim.last == me or spot.x * a.side() < 0.0 or sim.touches >= 3:
		return false
	if sim.last >= 0 and sim.athletes[sim.last].team == a.team:
		return true
	var mine := spot.distance_to(Vector2(a.pos.x, a.pos.z))
	return sim.athletes.all(func(other: VolleySim.Athlete) -> bool: return other.team != a.team or mine <= spot.distance_to(Vector2(other.pos.x, other.pos.z)))


## Acerta o relógio pela folga que o juiz mediu. Só depois que o último acerto já apareceu
## na medida inteira: antes disso ela ainda conta o que era.
func _tune(slack: int) -> void:
	if confirmed < _tuned + WINDOW or slack in [0, 1, 2]:
		return
	# Um engasgo parece um atraso enorme: adianta aos poucos, e a próxima medida decide.
	_shift = mini(-slack, LEAD) if slack < 0 else 1 - slack
	_tuned = tick


## Os acontecimentos do estado que ainda não saíram daqui.
func _announce(body: PackedByteArray, from: int, first: bool) -> void:
	var total := body.decode_u16(from)
	var fresh := ((total - _count + 0x8000) & 0xFFFF) - 0x8000
	_count = total
	# O golpe previsto que o juiz não viu.
	while not _early.is_empty() and _early[0] < confirmed - LATE_MAX:
		_early.pop_front()
	if first:
		return
	# A lista enche aos poucos: até ter `LOG`, as vagas estão no fim.
	var held := mini(total, LOG)
	for k in range(maxi(0, held - fresh), held):
		var event := _unpack_event(body, from + 2 + k * EVENT)
		if event["type"] == "hit" and event["who"] == me and not _early.is_empty():
			_early.pop_front()
			continue
		_due.append([confirmed - ((confirmed - body[from + 2 + k * EVENT + 5]) & 0xFF), event])


## O juiz caiu, e este aparelho segue no lugar dele, do último estado que recebeu.
func take_over() -> void:
	if confirmed >= 0:
		sim.unpack(_last_body.slice(0, VolleySim.PACK_MATCH + VolleySim.PACK_ATHLETE * sim.athletes.size()))
		tick = confirmed
		# A lista continua a do anterior, para ninguém ouvir de novo nem perder nada.
		var all := _last_body.slice(_last_body.size() - LOG * EVENT)
		_log = all.slice(0, mini(_count, LOG) * EVENT)
	_heard.fill(tick)
	_mine.clear()
	_early.clear()
	_shift = 0
	_trace.clear()
	for entry in _due:
		_events.append(entry[1])
	_due.clear()
	view = sim
	_clear_inbox()
