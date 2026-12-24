class_name PoolBot
extends RefCounted

## A máquina da sinuca: acha os cortes para a caçapa pela geometria, simula os
## melhores com a física da partida e fica com o que vale mais.
##
## A geometria é a da bola fantasma: para a bola entrar, a tacadeira tem de estar,
## no contato, na reta que sai da caçapa e passa pelo centro da bola. Quem não tem
## corte que preste procura uma batida sem falta, direta ou de tabela.
##
## Três coisas separam os níveis, e nenhuma é trapaça:
##
## - **a mão**: a mira e a força saem com um erro sorteado, e quem erra mais também
##   escolhe cortes mais folgados, porque conta com o próprio erro;
## - **o repertório**: em quantos cortes, forças e efeitos ela pensa;
## - **a jogada seguinte**: só o difícil pensa em onde a branca para e no que sobra
##   para o outro.
##
## Pesada demais para a thread principal: quem chama é o [Bot], na thread dele.

## Um por nível de `Bot.LEVELS`, na mesma ordem.
##
## `aim` é o erro da mira em radianos e `push` o da força, em fração, os dois como
## desvio padrão. `cuts` é quantos cortes entram na conta, e `styles` as formas de
## dar cada um: quanto mais forte que o mínimo, e a altura do efeito. `ms` é o teto
## de tempo: no celular lento ela olha menos, começando pelos cortes mais folgados.
const LEVELS := [
	{"aim": 0.035, "push": 0.15, "cuts": 3, "ms": 500, "ahead": false, "styles": [[1.7, 0.0]]},
	{"aim": 0.017, "push": 0.08, "cuts": 5, "ms": 700, "ahead": false, "styles": [[1.3, 0.0], [2.0, 0.0]]},
	{
		"aim": 0.009, "push": 0.04, "cuts": 5, "ms": 800, "ahead": true,
		"styles": [[1.2, 0.0], [1.9, 0.0], [1.3, -0.6], [1.5, 0.6], [2.2, -0.6], [2.8, 0.0]],
	},
]

## No mata-mata a mão erra mais: são poucas bolas, encostadas nas caçapas, e com
## cinco para tacar há sempre uma perto. Com o erro da Bola 8, a máquina que abre
## limpa a mesa quase sempre.
const KNOCKOUT_SHAKE := 1.8

const TOUCH := PoolRules.BALL_RADIUS * 2.0
## Quanto uma bola anda até parar, por unidade de velocidade.
const RUN := PoolRules.STEP / (1.0 - PoolRules.ROLL_KEEP)
## A folga da boca, para cada lado do meio dela.
const MOUTH := 0.05
## Com que velocidade a bola tem de chegar à caçapa.
const ARRIVE := 0.5
## O corte mais fino que se tenta (cosseno do ângulo), e a entrada mais torta numa
## caçapa do meio.
const THINNEST := 0.2
const SIDE_ENTRY := 0.45

## Quanto vale, em bolas de vantagem: seguir com um corte certo, errar um corte, e
## dar falta.
const NEXT := 1.2
const MISS := -0.5
const FOUL := -20.0
## Uma bola que cairia sem ter sido mirada: sorte, que o erro da mão desmancha.
const LUCK := 0.3
const DIRECT_TRIES := 9
## A volta na mesa: em quantas direções, com quantas retas cada uma (quatro são três
## tabelas), e quantas das que chegam se simulam.
const SWEEP := 720
const LEGS := 4
const BANK_TRIES := 60

var _level: Dictionary
var _aim := 0.0
var _rng: RandomNumberGenerator
var _stop: Callable
var _deadline := 0

var _best: Move = null
var _best_worth := -INF
var _best_foul := true


## A tacada (ou o lugar da branca na mão) de quem está na vez. `stop` devolve
## verdadeiro quando a partida foi abandonada no meio da conta.
static func choose(
	state: MatchState, level: int, rng: RandomNumberGenerator = null, stop := Callable()
) -> Move:
	var bot := PoolBot.new()
	bot._level = LEVELS[clampi(level, 0, LEVELS.size() - 1)]
	bot._aim = float(bot._level["aim"]) * (1.0 if PoolRules.has_cue_ball(state) else KNOCKOUT_SHAKE)
	bot._rng = rng
	if rng == null:
		bot._rng = RandomNumberGenerator.new()
		bot._rng.randomize()
	bot._stop = stop
	bot._deadline = Time.get_ticks_msec() + int(bot._level["ms"])
	if PoolRules.winner_of(state) != -1:
		return null
	if PoolRules.ball_in_hand(state):
		return PoolRules.placement(bot._spot(state))
	return bot._shoot(state)


func _shoot(state: MatchState) -> Move:
	if PoolRules.is_breaking(state):
		_try_break(state)
	else:
		_try_cuts(state)
		if _best_worth < 0.0:
			_try_direct(state)
		if _best_foul:
			_try_banks(state)
	if _best == null:
		# Abandonada antes da primeira conta, ou uma mesa sem reta nenhuma.
		var moves := PoolRules.new().generate_moves(state)
		return null if moves.is_empty() else moves[0]
	return _with_hand(state, _best)


# --- as candidatas ------------------------------------------------------------


func _try_break(state: MatchState) -> void:
	var cue := PoolRules.cue_ball(state)
	var aim := PoolRules.FOOT_SPOT - PoolRules.position_of(state, cue)
	for power: float in [1.0, 0.9]:
		for slant: float in [0.0, 0.012]:
			if _best != null and _spent():
				return
			_consider(state, PoolRules.shot(cue, aim.rotated(slant), power), 1.0)


func _try_cuts(state: MatchState) -> void:
	var cuts := _cuts(state, PoolRules.turn_of(state)).slice(0, int(_level["cuts"]))
	var call_it := PoolRules.needs_call(state)
	for style: Array in _level["styles"]:
		for cut: Dictionary in cuts:
			if _best != null and _spent():
				return
			_consider(state, PoolRules.shot(
				cut["from"], cut["aim"], _power(float(cut["need"]) * float(style[0])),
				Vector2(0.0, style[1]), cut["pocket"] if call_it else -1
			), _chance(cut["slack"]))


## Sem corte que preste: bater numa bola legal, no meio ou de raspão, de perto para
## longe. A fraca deixa a mesa parecida; a forte espalha.
func _try_direct(state: MatchState) -> void:
	var lines: Array[Dictionary] = []
	for from in PoolRules.shootable(state):
		var origin := PoolRules.position_of(state, from)
		for ball in PoolRules.legal_targets(state, PoolRules.turn_of(state)):
			var center := PoolRules.position_of(state, ball)
			var across := (center - origin).orthogonal().normalized() * TOUCH
			for off: float in [0.0, -0.75, 0.75]:
				var ghost := center + across * off - (center - origin).normalized() * TOUCH * sqrt(1.0 - off * off)
				if _clear(state, origin, ghost, from, ball):
					lines.append({"from": from, "aim": ghost - origin, "far": origin.distance_to(ghost)})
	lines.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["far"] < b["far"])
	var tries := 0
	for extra: float in [1.0, 3.5]:
		for line: Dictionary in lines:
			if tries >= DIRECT_TRIES or (not _best_foul and _spent()) or _abandoned():
				break
			tries += 1
			_consider(state, PoolRules.shot(line["from"], line["aim"], _power(line["far"] / RUN + extra)), LUCK)
		tries = 0 if _best_foul else tries


## Nada à vista em linha reta: dá a volta na mesa olhando onde cada direção vai
## bater, com as tabelas no caminho, e tenta as que chegam numa bola legal, da mais
## curta para a mais comprida.
func _try_banks(state: MatchState) -> void:
	var lines: Array[Dictionary] = []
	var targets := PoolRules.legal_targets(state, PoolRules.turn_of(state))
	for from in PoolRules.shootable(state):
		for turn in SWEEP:
			var aim := Vector2.RIGHT.rotated(TAU * float(turn) / float(SWEEP))
			var far := _reach(state, from, aim, targets)
			if far >= 0.0:
				lines.append({"from": from, "aim": aim, "far": far})
		if _abandoned():
			return
	lines.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["far"] < b["far"])
	for line: Dictionary in lines.slice(0, BANK_TRIES):
		if not _best_foul or _abandoned():
			return
		_consider(state, PoolRules.shot(line["from"], line["aim"], _power(line["far"] / RUN * 1.5 + 1.0)), LUCK)


## Quanto a bola `from` anda nesta direção até a primeira bola, ou -1 se essa não é
## legal, se cai antes, ou se não chega a nenhuma em [constant LEGS] retas.
static func _reach(state: MatchState, from: int, aim: Vector2, targets: PackedInt32Array) -> float:
	var spots: PackedFloat64Array = state.meta[PoolRules.POS]
	var live: PackedByteArray = state.meta[PoolRules.LIVE]
	var low := Vector2.ONE * PoolRules.BALL_RADIUS
	var high := Vector2(PoolRules.TABLE_WIDTH, PoolRules.TABLE_HEIGHT) - low
	var at := PoolRules.position_of(state, from)
	var way := aim.normalized()
	var far := 0.0
	for leg in LEGS:
		var near := INF
		var wall := 0
		for axis in 2:
			if absf(way[axis]) > 0.0001:
				var until := ((high[axis] if way[axis] > 0.0 else low[axis]) - at[axis]) / way[axis]
				if until < near:
					near = until
					wall = axis
		var hit := -1
		for ball in live.size():
			if live[ball] == 0 or ball == from:
				continue
			var gap := Vector2(spots[ball * 2], spots[ball * 2 + 1]) - at
			var along := gap.dot(way)
			var room := TOUCH * TOUCH - gap.length_squared() + along * along
			if along > 0.0 and room > 0.0 and along - sqrt(room) < near:
				near = along - sqrt(room)
				hit = ball
		far += near
		if hit >= 0:
			return far if targets.has(hit) else -1.0
		at += way * near
		if PoolRules._jaw_pocket(at.x, at.y) >= 0:
			return -1.0
		way[wall] *= -PoolRules.CUSHION_KEEP
		way = way.normalized()
	return -1.0


## Os cortes que `seat` tem na mesa, do mais folgado ao mais fino. `slack` é quanto
## a mira pode errar, em radianos, com a bola ainda caindo; `need` é a velocidade
## mínima para ela chegar lá.
static func _cuts(state: MatchState, seat: int) -> Array[Dictionary]:
	var cuts: Array[Dictionary] = []
	var shooters := PackedInt32Array()
	for ball in PoolRules.ball_count(state):
		if PoolRules.can_shoot_with(state, seat, ball):
			shooters.append(ball)
	for lane in _lanes(state, seat):
		var ghost: Vector2 = lane["ghost"]
		var way: Vector2 = lane["way"]
		for from in shooters:
			var origin := PoolRules.position_of(state, from)
			var far := origin.distance_to(ghost)
			var aim := (ghost - origin) / maxf(far, 0.001)
			var full := aim.dot(way)
			if full < THINNEST or not _clear(state, origin, ghost, from, lane["ball"]):
				continue
			cuts.append({
				"from": from, "aim": aim, "pocket": lane["pocket"],
				"need": far / RUN + (float(lane["far"]) / RUN + ARRIVE) / (PoolRules.BALL_KEEP * full),
				"slack": float(lane["slack"]) * TOUCH * full / maxf(far, TOUCH),
			})
	cuts.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["slack"] > b["slack"])
	return cuts


## Os caminhos livres de cada bola legal até cada caçapa, e onde a tacadeira tem de
## estar no contato. `slack` é quanto a **bola** pode sair torta, em radianos.
static func _lanes(state: MatchState, seat: int) -> Array[Dictionary]:
	var lanes: Array[Dictionary] = []
	var low := Vector2.ONE * PoolRules.BALL_RADIUS
	var high := Vector2(PoolRules.TABLE_WIDTH, PoolRules.TABLE_HEIGHT) - low
	for ball in PoolRules.legal_targets(state, seat):
		var center := PoolRules.position_of(state, ball)
		for pocket in PoolRules.POCKETS.size():
			# O meio da boca, que é por onde ela entra, e não o fundo do buraco.
			var mouth: Vector2 = (PoolRules.POCKETS[pocket] as Vector2).clamp(low, high)
			var far := center.distance_to(mouth)
			var way := (mouth - center) / maxf(far, 0.001) if far > 0.001 else Vector2.RIGHT
			var wide := MOUTH
			if mouth.x > low.x and mouth.x < high.x:
				if absf(way.y) < SIDE_ENTRY:
					continue
				wide *= absf(way.y)
			var ghost := center - way * TOUCH
			if ghost != ghost.clamp(low, high) or not _clear(state, center, mouth, ball, -1):
				continue
			lanes.append({
				"ball": ball, "pocket": pocket, "ghost": ghost, "way": way, "far": far,
				"slack": wide / maxf(far, TOUCH),
			})
	return lanes


## Uma bola vai de `from` a `to` sem encostar em nenhuma outra, fora as duas dadas.
static func _clear(state: MatchState, from: Vector2, to: Vector2, mine: int, other: int) -> bool:
	var spots: PackedFloat64Array = state.meta[PoolRules.POS]
	var live: PackedByteArray = state.meta[PoolRules.LIVE]
	var way := to - from
	var long := maxf(way.length_squared(), 0.000001)
	for ball in live.size():
		if live[ball] == 0 or ball == mine or ball == other:
			continue
		var gap := Vector2(spots[ball * 2], spots[ball * 2 + 1]) - from
		if (gap - way * clampf(gap.dot(way) / long, 0.0, 1.0)).length_squared() < TOUCH * TOUCH:
			return false
	return true


# --- a branca na mão ----------------------------------------------------------


## Onde pôr a branca. O fácil usa a marca de sempre; os outros, atrás do corte mais
## reto e folgado que houver.
func _spot(state: MatchState) -> Vector2:
	var usual := PoolRules.hand_candidates(state)[0]
	if PoolRules.is_breaking(state) or _level == LEVELS[0]:
		return usual
	var best := usual
	var widest := 0.0
	var cue := PoolRules.cue_ball(state)
	for lane in _lanes(state, PoolRules.turn_of(state)):
		for back: float in [0.3, 0.18, 0.08]:
			var spot: Vector2 = lane["ghost"] - lane["way"] * back
			if (
				lane["slack"] > widest and PoolRules.can_place(state, spot)
				and _clear(state, spot, lane["ghost"], cue, lane["ball"])
			):
				widest = lane["slack"]
				best = spot
	return best


# --- a conta ------------------------------------------------------------------


## Simula a tacada e guarda, se for a melhor até aqui. `chance` é a de sair como na
## simulação quando ela derruba alguma coisa.
func _consider(state: MatchState, move: Move, chance: float) -> void:
	var result := _outcome(state, move)
	var worth := _worth(state, result, chance)
	if _best == null or worth > _best_worth:
		_best = result["move"]
		_best_worth = worth
		_best_foul = result["foul"]


## A mesa depois da tacada, pela mesma regra da partida. Na 8 sem caçapa cantada,
## canta a caçapa em que ela cai.
static func _outcome(state: MatchState, move: Move) -> Dictionary:
	var seat := PoolRules.turn_of(state)
	var targets := PoolRules.legal_targets(state, seat)
	var eight := PoolRules.on_the_eight(state, seat)
	var table := state.clone()
	var report := PoolRules.simulate(
		table, PoolRules.ball_of(move), PoolRules.velocity_of(move), PoolRules.spin_of(move)
	)
	if PoolRules.needs_call(state) and PoolRules.called_pocket_of(move) < 0:
		var potted: PackedInt32Array = report["potted"]
		var called := 0
		for index in potted.size():
			if PoolRules.kind_of_ball(state, potted[index]) == PoolRules.EIGHT:
				called = report["pockets"][index]
		move.path[PoolRules.POCKET_AT] = called
	var foul: bool = report["cue"] or not targets.has(report["first"])
	PoolRules._judge(
		table, seat, PoolRules.ball_of(move), report, foul, eight,
		PoolRules.is_breaking(state), PoolRules.called_pocket_of(move)
	)
	# No mata-mata, a última bola do outro ganha a partida mesmo se a que tacou cair.
	return {"move": move, "table": table, "foul": foul and PoolRules.winner_of(table) != seat}


## Quanto vale a mesa que ficou, em bolas de vantagem para quem tacou.
func _worth(before: MatchState, result: Dictionary, chance: float) -> float:
	var seat := PoolRules.turn_of(before)
	var table: MatchState = result["table"]
	var champion := PoolRules.winner_of(table)
	if champion == 1 - seat:
		return FOUL * 5.0
	if champion == seat:
		return 10.0 * chance + MISS * (1.0 - chance)
	if result["foul"]:
		return FOUL
	var worth := _lead(table, seat) - _lead(before, seat)
	var kept := PoolRules.turn_of(table) == seat
	if _level["ahead"]:
		var next := PoolRules.turn_of(table)
		var cuts := _cuts(table, next)
		var opening := 0.0 if cuts.is_empty() else _chance(cuts[0]["slack"]) * NEXT
		worth += opening if kept else -opening
	elif kept:
		worth += NEXT * 0.5
	return worth * chance + MISS * (1.0 - chance) if kept else worth


## Quantas bolas `seat` está na frente. No mata-mata ganha quem tem mais na mesa; na
## Bola 8, quem tem menos, e com a mesa aberta ninguém.
static func _lead(state: MatchState, seat: int) -> float:
	var group := PoolRules.seat_group(state, seat)
	if group < 0:
		return 0.0
	var ahead := PoolRules.balls_left(state, group) - PoolRules.balls_left(state, 1 - group)
	return float(-ahead if PoolRules.has_cue_ball(state) else ahead)


## A chance de o erro da mão caber na folga (a curva normal, numa aproximação que
## erra menos de 1%).
func _chance(slack: float) -> float:
	var room := slack / _aim
	return sqrt(1.0 - exp(-room * room * 2.0 / PI))


## A tacada com o erro da mão. Se o erro fizer falta ou entregar a partida quando a
## tacada pensada não faz, ele encolhe até não fazer: a máquina erra a caçapa, não a
## regra.
func _with_hand(state: MatchState, move: Move) -> Move:
	var slant := _rng.randfn() * _aim
	var push := _rng.randfn() * float(_level["push"])
	var seat := PoolRules.turn_of(state)
	for attempt in 4:
		var real := PoolRules.shot(
			PoolRules.ball_of(move), PoolRules.velocity_of(move).rotated(slant),
			clampf(PoolRules.power_of(move) * (1.0 + push), 0.0, 1.0),
			PoolRules.spin_of(move), PoolRules.called_pocket_of(move)
		)
		if _best_foul or _abandoned():
			return real
		var result := _outcome(state, real)
		if not result["foul"] and PoolRules.winner_of(result["table"]) != 1 - seat:
			return real
		slant *= 0.5
		push *= 0.5
	return move


func _spent() -> bool:
	return Time.get_ticks_msec() >= _deadline or _abandoned()


func _abandoned() -> bool:
	return _stop.is_valid() and _stop.call()


## A fração de força que sai com esta velocidade.
static func _power(speed: float) -> float:
	return clampf(inverse_lerp(PoolRules.MIN_SPEED, PoolRules.MAX_SPEED, speed), 0.0, 1.0)
