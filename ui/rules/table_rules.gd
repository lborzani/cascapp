class_name TableRules
extends RefCounted

## As regras **desta mesa**: o que vale nesta partida, com o estado de cada uma.
##
## Não mora no `.tres` de regras porque depende das opções da partida — o 0 e o 7
## do Uno ligado ou não, o formato da sinuca, o limite de rodadas de Metrópole. A
## página de regras responde "como se joga"; isto responde "o que vale aqui".
##
## Função pura: recebe as opções prontas em vez de ler `Game` e `Net`. É o que a
## deixa ser testada sem autoload — quem sabe as opções da partida em curso é
## [MatchOptions]. Os números saem das constantes das regras, para o texto não
## desatualizar quando uma regra mudar.
##
## Cada linha é `{label, state}`: o que a regra é, e como ela está nesta mesa.


static func for_game(id: StringName, options: Dictionary) -> Array[Dictionary]:
	match id:
		&"chess":
			return _chess(options)
		&"checkers":
			return _checkers(options)
		&"battleship":
			return _battleship()
		&"ludo":
			return _ludo()
		&"monopoly":
			return _monopoly(options)
		&"uno":
			return _uno(options)
		&"truco":
			return _truco(options)
		&"pool":
			return _pool(options)
		&"bowling":
			return [
				_row("Frames", "10"),
				_row("Bolas por frame", "até 2"),
				_row("Strike ou spare no décimo", "bolas extras"),
				_row("Pinos", "física de verdade"),
			]
		&"kart":
			return [
				_row("Voltas", "3, ou 2 nas pistas grandes"),
				_row("Na pista", "6 karts, com bots nas vagas"),
				_row("No Fliperama", "rampas, turbo e obstáculos"),
				_row("Quem está atrás", "corre até %d%% mais" % roundi(KartRace.ASSIST_MAX * 100.0)),
				_row("Moedas", "mais para o 1º, depois 2º e 3º"),
			]
		&"volley":
			return [
				_row("Vence quem fizer", "%d pontos" % int(options.get("points", 5))),
				_row("Toques por time", "até 3, alternando"),
				_row("Vantagem de dois pontos", "não precisa"),
				_row("Dupla de bot", "do Médio para cima"),
			]
	return []


static func _row(label: String, state: String) -> Dictionary:
	return {"label": label, "state": state}


static func _chess(options: Dictionary) -> Array[Dictionary]:
	return [
		_row("Ritmo", str(options.get("clock", "Sem relógio"))),
		_row("Roque, en passant e promoção", "sempre"),
		_row("Empate sem captura nem peão", "50 lances"),
		_row("Mesma posição três vezes", "empate"),
		_row("Planejar lances na vez do outro", "em rede"),
	]


static func _checkers(options: Dictionary) -> Array[Dictionary]:
	return [
		_row("Ritmo", str(options.get("clock", "Sem relógio"))),
		_row("Capturar", "obrigatório, a que come mais"),
		_row("Dama", "voa"),
		_row("Empate só com damas", "%d lances" % CheckersRules.IDLE_DRAW_LIMIT),
	]


static func _battleship() -> Array[Dictionary]:
	return [
		_row("Frota", "%d navios, %d casas" % [BattleshipRules.SHIPS.size(), BattleshipRules.FLEET_CELLS]),
		_row("Navios encostados", "podem"),
		_row("Acertou", "a vez passa"),
	]


static func _ludo() -> Array[Dictionary]:
	return [
		_row("Sair da base", "só com %d" % LudoRules.EXIT_ROLL),
		_row("Tirou %d" % LudoRules.EXIT_ROLL, "joga de novo"),
		_row("Chegar", "número exato"),
		_row("Casas seguras", "saídas e estrelas"),
	]


static func _monopoly(options: Dictionary) -> Array[Dictionary]:
	var limit := int(options.get("round_limit", 0))
	return [
		_row("Fim", "até a falência" if limit <= 0 else "%d rodadas, maior patrimônio" % limit),
		_row("Salário da Partida", "M %d" % MonopolyBoard.GO_SALARY),
		_row("Fiança", "M %d" % MonopolyBoard.BAIL),
		_row("Leilão", "não há"),
	]


static func _uno(options: Dictionary) -> Array[Dictionary]:
	return [
		_row("0 e 7", "ligada" if bool(options.get("sevens", false)) else "desligada"),
		_row("Empilhar +2 e +4", "sempre"),
		_row("Duvidar do +4 e errar", "+%d cartas" % UnoRules.CHALLENGE_PENALTY),
		_row("Esquecer o UNO", "+%d cartas" % UnoRules.CATCH_PENALTY),
	]


static func _truco(options: Dictionary) -> Array[Dictionary]:
	var seats := int(options.get("players", 2))
	return [
		_row("Mesa", "duplas" if seats >= 4 else "mano a mano"),
		_row("Partida", "%d pontos" % TrucoRules.TARGET),
		_row("Truco, seis, nove, doze", "3, 6, 9, 12"),
		_row("Mão de onze", "vale %d, sem truco" % TrucoRules.ELEVEN_VALUE),
		_row("Baralho", "sem 8, 9 e 10; manilha pela vira"),
	]


static func _pool(options: Dictionary) -> Array[Dictionary]:
	if int(options.get("format", PoolRules.Format.KNOCKOUT)) == PoolRules.Format.EIGHT_BALL:
		return [
			_row("Formato", "bola 8"),
			_row("Primeiro toque", "numa bola do seu grupo"),
			_row("Falta", "branca na mão em qualquer lugar"),
			_row("A 8", "por último, na caçapa cantada"),
		]
	return [
		_row("Formato", "mata-mata"),
		_row("Primeiro toque", "numa bola do adversário"),
		_row("Falta", "passa a vez"),
		_row("Bola sua na caçapa", "sai do jogo"),
	]
