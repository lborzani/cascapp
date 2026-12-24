class_name Prefs
extends RefCounted

## O que o jogador escolheu sobre si mesmo, guardado no aparelho.
##
## Hoje é só o nome, e ainda assim vale um arquivo: ele atravessa partidas e
## execuções, e é a primeira coisa que um dia viaja no aperto de mão para o
## outro lado saber com quem está jogando — hoje o oponente é "Oponente".
##
## `user://`, e não `res://`: o segundo é o pacote do app, somente leitura no
## Android. `ConfigFile` e não JSON porque o formato é chave-valor, o Godot já
## sabe ler e escrever, e um arquivo de preferências que um humano consegue
## abrir e corrigir vale mais que um byte a menos.
##
## Estático e não autoload. Um autoload é um nó vivo na árvore a partida
## inteira; isto é um arquivo lido uma vez e escrito quando alguém muda de
## ideia. O cache em `static var` dá o mesmo acesso global sem o nó.

const PATH := "user://prefs.cfg"
const SECTION := "player"
const NAME_KEY := "name"
## Cabe num cartão de jogador sem reticências, e é mais que qualquer apelido
## real. O limite existe para o layout, não para a moral.
const NAME_LIMIT := 18

## Nome de quem ainda não escolheu um. Não é um vazio disfarçado: a tela de
## partida precisa escrever alguma coisa no cartão de baixo, e "Guidon" é o que
## descreve corretamente quem está segurando o aparelho.
const DEFAULT_NAME := "Guidon"

const SOUND_KEY := "sound"
const HAPTICS_KEY := "haptics"
const MUSIC_KEY := "music"
const WELCOMED_KEY := "welcomed"
const SEVENS_KEY := "uno_sevens"
const FAVORITES_KEY := "favorites"

static var _config: ConfigFile = null


static func player_name() -> String:
	var stored := str(_file().get_value(SECTION, NAME_KEY, ""))
	return stored if not stored.is_empty() else DEFAULT_NAME


## Verdadeiro quando o jogador escolheu um nome. A tela de ajustes usa isto para
## não mostrar "Você" dentro do campo como se fosse texto digitado — um valor
## que parece escolhido e não foi é a receita para ninguém escolher.
static func has_name() -> bool:
	return not str(_file().get_value(SECTION, NAME_KEY, "")).is_empty()


## Guardar nome vazio é apagar o nome, e não gravar espaço em branco: quem
## limpou o campo quer voltar ao padrão.
static func set_player_name(value: String) -> void:
	var clean := value.strip_edges().substr(0, NAME_LIMIT)
	if clean.is_empty():
		# Só apaga o que existe: apagar chave de seção ausente é erro no
		# `ConfigFile`, e o caso normal — limpar o campo sem nunca ter salvado
		# nada — cairia justamente nele.
		if _file().has_section_key(SECTION, NAME_KEY):
			_file().erase_section_key(SECTION, NAME_KEY)
	else:
		_file().set_value(SECTION, NAME_KEY, clean)
	_save()


## Som e vibração, os dois **ligados** por padrão.
##
## Ligado e não desligado porque um jogo de tabuleiro sem som é o que o app era
## até aqui, e quem nunca abre os ajustes é justamente quem não vai descobrir que
## existe o que ligar. Quem se incomoda desliga uma vez e fica desligado.
##
## Dois interruptores e não um: no ônibus se quer a vibração sem o som, e numa
## mesa de quatro se quer o som sem o aparelho tremendo na mão de ninguém.
static func sound_on() -> bool:
	return bool(_file().get_value(SECTION, SOUND_KEY, true))


static func haptics_on() -> bool:
	return bool(_file().get_value(SECTION, HAPTICS_KEY, true))


static func set_sound(value: bool) -> void:
	_file().set_value(SECTION, SOUND_KEY, value)
	_save()


## Mostrar as casas para onde a peça escolhida pode ir. **Ligado** por padrão:
## é o que ensina o jogo a quem está começando. Quem joga de olho fechado desliga.
const TARGETS_KEY := "show_targets"
## Planejar o lance na vez do outro (premove), no xadrez online. **Ligado** por
## padrão, como sempre foi; o interruptor é para quem toca sem querer.
const PREMOVE_KEY := "premove"
## Online, a metade do tabuleiro do outro com a skin dele. **Ligado** por padrão;
## desligado, quem joga vê o próprio tabuleiro nas duas metades.
const OPPONENT_BOARD_KEY := "opponent_board"


static func opponent_board_on() -> bool:
	return bool(_file().get_value(SECTION, OPPONENT_BOARD_KEY, true))


static func set_opponent_board(value: bool) -> void:
	_file().set_value(SECTION, OPPONENT_BOARD_KEY, value)
	_save()


static func show_targets() -> bool:
	return bool(_file().get_value(SECTION, TARGETS_KEY, true))


static func set_show_targets(value: bool) -> void:
	_file().set_value(SECTION, TARGETS_KEY, value)
	_save()


static func premove_on() -> bool:
	return bool(_file().get_value(SECTION, PREMOVE_KEY, true))


static func set_premove(value: bool) -> void:
	_file().set_value(SECTION, PREMOVE_KEY, value)
	_save()


static func set_haptics(value: bool) -> void:
	_file().set_value(SECTION, HAPTICS_KEY, value)
	_save()


## A música da tela inicial, **ligada** por padrão. Separada do som porque quem
## quer o clique sem a música é o caso comum; o "Som" desligado cala as duas.
static func music_on() -> bool:
	return bool(_file().get_value(SECTION, MUSIC_KEY, true))


static func set_music(value: bool) -> void:
	_file().set_value(SECTION, MUSIC_KEY, value)
	_save()


## A regra da casa do 0 e do 7, no Uno. **Ligada** por padrão.
##
## Guardada no disco, e não só no `Game` como o formato de Metrópole: regra de
## casa é de quem joga, não da sessão. Quem joga Uno com 0 e 7 joga sempre, e
## reperguntar a cada partida é perguntar algo cuja resposta não muda.
##
## Ligada por padrão pelo mesmo motivo do som: quem instala o jogo para jogar com
## ela é quem menos vai procurar onde ligá-la, e quem não a quer desliga uma vez.
## Vale notar que a resposta padrão aqui é diferente da de Metrópole, onde "até a
## falência" é o jogo como ele é — o 0 e o 7 não são o Uno de caixa, e mesmo assim
## são o Uno que se joga.
static func sevens_on() -> bool:
	return bool(_file().get_value(SECTION, SEVENS_KEY, true))


static func set_sevens(value: bool) -> void:
	_file().set_value(SECTION, SEVENS_KEY, value)
	_save()


## Os jogos que o jogador marcou com a estrela, como `String` e não `StringName`.
##
## `String` porque é o que o `ConfigFile` devolve de um `PackedStringArray` lido
## do disco, e converter na volta só serviria para converter de novo na ida. Quem
## compara com um id do catálogo envolve em `String()` — é o que `Game` faz.
##
## No disco e não no `Game`: favorito é do jogador, não da sessão. É a mesma
## razão da regra do 0 e do 7 no Uno, e a diferença com o resto do `Game` — modo,
## ritmo, tamanho de mesa — é que aqueles são decisões de **uma** partida.
static func favorites() -> PackedStringArray:
	var stored = _file().get_value(SECTION, FAVORITES_KEY, PackedStringArray())
	return PackedStringArray(stored)


static func is_favorite(id: StringName) -> bool:
	return favorites().has(String(id))


## Marca ou desmarca, e devolve como ficou.
##
## Devolve o estado novo porque quem chama acabou de pedir a troca e vai
## redesenhar a estrela com ela: ler o disco de novo logo depois de escrever é
## perguntar uma coisa que já se sabe.
static func toggle_favorite(id: StringName) -> bool:
	var list := favorites()
	var key := String(id)
	var at := list.find(key)
	var now := at < 0
	if now:
		list.append(key)
	else:
		list.remove_at(at)
	_file().set_value(SECTION, FAVORITES_KEY, list)
	_save()
	return now


## Esquece todos os favoritos. Como `forget_welcome()`, não há caminho no app que
## chegue aqui: quem chama é o teste que precisa da lista na ordem do catálogo e a
## folha de prints que fotografa a tela recém-instalada.
## O último modo em que cada jogo foi jogado, para a folha abrir nele.
##
## Por jogo, e não um modo só para o app: quem joga xadrez contra o bot costuma
## jogar Uno em sala. -1 quando o jogo nunca foi jogado neste aparelho.
const MODES_SECTION := "last_mode"


static func last_mode(id: StringName) -> int:
	return int(_file().get_value(MODES_SECTION, String(id), -1))


static func remember_mode(id: StringName, mode: int) -> void:
	_file().set_value(MODES_SECTION, String(id), mode)
	_save()


static func forget_modes() -> void:
	if _file().has_section(MODES_SECTION):
		_file().erase_section(MODES_SECTION)
		_save()


static func forget_favorites() -> void:
	if _file().has_section_key(SECTION, FAVORITES_KEY):
		_file().erase_section_key(SECTION, FAVORITES_KEY)
		_save()


## O jogador já viu a tela de boas-vindas.
##
## Uma chave própria, e não `has_name()`. Os dois quase sempre concordam, e o
## caso em que discordam é o que importa: quem abriu, leu, decidiu ficar com o
## nome padrão e seguiu para o jogo. Guardado por `has_name()`, ele receberia a
## mesma boas-vindas em toda abertura do app — e uma tela de boas-vindas que
## reaparece deixa de ser boas-vindas e vira cobrança.
static func welcomed() -> bool:
	return bool(_file().get_value(SECTION, WELCOMED_KEY, false))


static func set_welcomed() -> void:
	_file().set_value(SECTION, WELCOMED_KEY, true)
	_save()


## Desfaz a marca. Não há caminho no app que chegue aqui — quem chama é o teste
## que precisa da primeira abertura e a folha de prints que precisa fotografá-la.
##
## Existe porque as duas precisavam **apagar** a chave, e não gravar `false`:
## `pending()` pergunta se a marca existe, e um `false` gravado responderia a
## mesma coisa por um caminho diferente. As duas escreviam a mesma dança com
## `ConfigFile` à mão, e a segunda cópia é onde uma delas erra a seção.
static func forget_welcome() -> void:
	if _file().has_section_key(SECTION, WELCOMED_KEY):
		_file().erase_section_key(SECTION, WELCOMED_KEY)
		_save()


## Quando começou a partida que está em curso, e de que sala ela é.
##
## Uma sala só, a última: isto existe para a reconexão, e quem reconecta volta
## para a partida de onde acabou de cair. Um histórico de salas responderia uma
## pergunta que ninguém faz.
const MATCH_SECTION := "match"
const MATCH_CODE_KEY := "code"
const MATCH_START_KEY := "started_at"


## O instante em que a partida da sala `code` começou, gravando `now` se for a
## primeira vez que se pergunta por ela.
##
## É o que faz o relógio da faixa sobreviver a uma queda. Sem isto, quem fecha o
## app e volta pela mesma sala reencontra a partida no lance certo e o relógio em
## zero — e um relógio que discorda dos outros aparelhos é pior que relógio
## nenhum, porque parece que a partida recomeçou.
##
## Em disco, e não em memória: a queda que importa é a do processo. Um jogador
## que só perdeu o Wi-Fi nunca chega aqui.
static func match_start(code: String, now: int) -> int:
	if str(_file().get_value(MATCH_SECTION, MATCH_CODE_KEY, "")) == code:
		var stored := int(_file().get_value(MATCH_SECTION, MATCH_START_KEY, 0))
		if stored > 0:
			return stored
	return restart_match(code, now)


## Começa a contar de novo, mesmo que a sala seja a mesma. É a revanche: o código
## não muda, e a partida é outra.
static func restart_match(code: String, now: int) -> int:
	_file().set_value(MATCH_SECTION, MATCH_CODE_KEY, code)
	_file().set_value(MATCH_SECTION, MATCH_START_KEY, now)
	_save()
	return now


## A cadeira da última partida em rede: sala, jogo e a chave do assento.
##
## Seção própria, e não os campos do relógio acima. Os dois respondem perguntas
## diferentes em momentos diferentes — o relógio pergunta "esta sala é a mesma de
## antes?" ao abrir **qualquer** partida, e escrever o código aqui antes daquela
## pergunta faria uma partida nova herdar o começo da anterior.
##
## A chave é o que devolve **o mesmo** assento. Sem ela o relay senta quem volta no
## primeiro livre, e numa mesa com duas pessoas fora isso troca as duas de lugar —
## cada uma jogando com as cartas da outra.
const REJOIN_SECTION := "rejoin"
## O teto de vida de uma sala no relay (`roomMaxMs`). Depois disso ela não existe
## mais, e oferecer a volta seria oferecer um "partida não encontrada".
const REJOIN_WINDOW := 4 * 60 * 60


static func remember_rejoin(code: String, game: StringName, key: String, now: int) -> void:
	_file().set_value(REJOIN_SECTION, "code", code)
	_file().set_value(REJOIN_SECTION, "game", String(game))
	_file().set_value(REJOIN_SECTION, "key", key)
	_file().set_value(REJOIN_SECTION, "at", now)
	_file().set_value(REJOIN_SECTION, "left", 0)
	_save()


## Quando este aparelho saiu da partida da sala `code`; 0 é que ele está nela. À parte do
## `at`, que é o começo e conta o prazo da sala.
static func mark_left(code: String, when: int) -> void:
	if code.is_empty() or str(_file().get_value(REJOIN_SECTION, "code", "")) != code:
		return
	_file().set_value(REJOIN_SECTION, "left", when)
	_save()


## A partida para onde dá para voltar, ou vazio. `{code, game, key, left}`.
static func pending_rejoin(now: int) -> Dictionary:
	var code := str(_file().get_value(REJOIN_SECTION, "code", ""))
	var at := int(_file().get_value(REJOIN_SECTION, "at", 0))
	if code.is_empty() or now - at > REJOIN_WINDOW:
		return {}
	return {
		"code": code,
		"game": StringName(str(_file().get_value(REJOIN_SECTION, "game", ""))),
		"key": str(_file().get_value(REJOIN_SECTION, "key", "")),
		"left": int(_file().get_value(REJOIN_SECTION, "left", 0)),
	}


## A chave do assento que este aparelho ocupava na sala `code`, ou vazio.
##
## Por código, e não "a última chave": quem digita o código de **outra** sala não
## pode mandar a chave desta — o servidor não a acharia e o sentaria no primeiro
## livre de qualquer jeito, mas é um segredo indo para onde não precisa.
static func rejoin_key(code: String) -> String:
	if str(_file().get_value(REJOIN_SECTION, "code", "")) != code.to_upper():
		return ""
	return str(_file().get_value(REJOIN_SECTION, "key", ""))


## A frota confirmada na sala `code`. Ela não é lance e não está no histórico que
## o outro lado devolve: quem tem o processo morto só a recupera daqui.
static func remember_fleet(code: String, cells: PackedInt32Array) -> void:
	_file().set_value(REJOIN_SECTION, "fleet", {"code": code, "cells": cells})
	_save()


## Vazia quando não há frota desta sala.
static func fleet_of(code: String) -> PackedInt32Array:
	var saved: Variant = _file().get_value(REJOIN_SECTION, "fleet", {})
	if code.is_empty() or not saved is Dictionary or str(saved.get("code", "")) != code:
		return PackedInt32Array()
	return PackedInt32Array(saved.get("cells", []))


static func forget_rejoin() -> void:
	if not _file().has_section(REJOIN_SECTION):
		return
	_file().erase_section(REJOIN_SECTION)
	_save()


# --- conta ---------------------------------------------------------------------
#
# A conta anônima (`autoload/account.gd`) é derivada do id do aparelho e não
# precisa de nada guardado. Só onde a plataforma não informa id fica aqui um
# sorteado, que faz o papel dele.

const ACCOUNT_SECTION := "account"


static func account_seed() -> String:
	return str(_file().get_value(ACCOUNT_SECTION, "seed", ""))


static func set_account_seed(seed: String) -> void:
	_file().set_value(ACCOUNT_SECTION, "seed", seed)
	_save()


## Foto escolhida que a conta ainda não recebeu (servidor fora na hora).
static func avatar_pending() -> bool:
	return bool(_file().get_value(ACCOUNT_SECTION, "avatar_pending", false))


static func set_avatar_pending(pending: bool) -> void:
	_file().set_value(ACCOUNT_SECTION, "avatar_pending", pending)
	_save()


## Peças do kart escolhidas neste aparelho que a conta ainda não recebeu. As peças em si
## estão no visual ([method look]).
static func kart_parts_pending() -> bool:
	return bool(_file().get_value(ACCOUNT_SECTION, "kart_parts_pending", false))


static func set_kart_parts_pending(pending: bool) -> void:
	_file().set_value(ACCOUNT_SECTION, "kart_parts_pending", pending)
	_save()


# --- histórico de partidas ----------------------------------------------------
#
# As partidas que terminaram, de todos os jogos, mais recente primeiro (ver
# `MatchLog`). Cada uma é um dicionário com o que a lista mostra: o jogo, quando,
# contra quem e como acabou. As de xadrez levam também os lances no formato do
# fio (`moves`), para a revisão; uma de 40 lances ocupa ~1 KB, as outras poucos
# bytes.

const HISTORY_SECTION := "history"
const HISTORY_KEY := "games"
const HISTORY_LIMIT := 100


static func history() -> Array:
	return (_file().get_value(HISTORY_SECTION, HISTORY_KEY, []) as Array).duplicate()


## Guarda na frente e corta a cauda: passou de `HISTORY_LIMIT`, a mais antiga sai.
static func record_game(game: Dictionary) -> void:
	var games := history()
	games.push_front(game)
	if games.size() > HISTORY_LIMIT:
		games.resize(HISTORY_LIMIT)
	_file().set_value(HISTORY_SECTION, HISTORY_KEY, games)
	_save()


## A partida `at` já passou pela análise e deu o que tinha para o treino.
static func mark_analysed(at: int) -> void:
	_flag_game(at, "analysed")


## As partidas que ainda não subiram para a revisão no servidor. Só as gravadas
## com `"uploaded": false` — as de antes da revisão no servidor não têm a marca e
## ficam de fora: subir 50 de uma vez estouraria o limite de criações por minuto.
static func pending_uploads() -> Array:
	return history().filter(func(game: Dictionary) -> bool: return game.get("uploaded", true) == false)


## A partida `at` chegou ao servidor (ou ele a recusou de vez).
static func mark_uploaded(at: int) -> void:
	_flag_game(at, "uploaded")


## As partidas que ainda não subiram para o perfil dos amigos (`matches`). Só as
## gravadas com `"synced": false` (ver `MatchLog.entry`).
static func pending_matches() -> Array:
	return history().filter(func(game: Dictionary) -> bool: return game.get("synced", true) == false)


static func mark_synced(at: int) -> void:
	_flag_game(at, "synced")


static func _flag_game(at: int, flag: String) -> void:
	var games := history()
	for game in games:
		if int(game.get("at", -1)) == at:
			game[flag] = true
	_file().set_value(HISTORY_SECTION, HISTORY_KEY, games)
	_save()


## Só para os testes, como `forget_favorites()`.
static func forget_history() -> void:
	if _file().has_section(HISTORY_SECTION):
		_file().erase_section(HISTORY_SECTION)
		_save()


# --- moedas -------------------------------------------------------------------
#
# O saldo é da conta (`Account.coins`). Aqui fica só o prêmio de partida que
# ainda não subiu: terminou sem rede, ou a conta ainda não tinha entrado.

const WALLET_SECTION := "wallet"
const REWARDS_KEY := "pending"
const LAST_REWARD_KEY := "last_key"


## `[{"game", "result", "key"}]`, da mais antiga para a mais nova.
static func pending_rewards() -> Array:
	return (_file().get_value(WALLET_SECTION, REWARDS_KEY, []) as Array).duplicate()


## Põe o prêmio de uma partida na fila. Falso quando a partida (`key`) já entrou:
## o cartão de fim reabre (revanche recusada, oponente que sai) e não paga de novo.
static func queue_reward(reward: Dictionary) -> bool:
	if _file().get_value(WALLET_SECTION, LAST_REWARD_KEY, "") == reward["key"]:
		return false
	var queue := pending_rewards()
	queue.append(reward)
	_file().set_value(WALLET_SECTION, REWARDS_KEY, queue)
	_file().set_value(WALLET_SECTION, LAST_REWARD_KEY, reward["key"])
	_save()
	return true


## O prêmio `key` subiu (ou o servidor o recusou de vez).
static func drop_reward(key: String) -> void:
	var queue := pending_rewards().filter(func(entry: Dictionary) -> bool: return entry["key"] != key)
	_file().set_value(WALLET_SECTION, REWARDS_KEY, queue)
	_save()


## O visual equipado (`Cosmetics`), cópia do que a conta disse por último. Vale
## antes de a conta entrar e sem rede: a bola da partida não espera o servidor.
static func look() -> Dictionary:
	return (_file().get_value(WALLET_SECTION, "look", {}) as Dictionary).duplicate()


static func set_look(value: Dictionary) -> void:
	_file().set_value(WALLET_SECTION, "look", value)
	_save()


## Os jogos fora do ar e o recado de cada um, como o servidor disse por último
## (`Account.fetch_games`). Sem rede, vale esta cópia.
static func games_off() -> Dictionary:
	var stored = _file().get_value("games", "off", {})
	return stored if stored is Dictionary else {}


static func set_games_off(off: Dictionary) -> void:
	_file().set_value("games", "off", off)
	_save()


## Só para os testes.
static func forget_rewards() -> void:
	if _file().has_section(WALLET_SECTION):
		_file().erase_section(WALLET_SECTION)
		_save()


# --- treino -------------------------------------------------------------------
#
# O baralho de `Training`, inteiro numa chave: ele é lido e regravado de uma vez
# a cada desafio, e 200 cartões são poucas dezenas de KB.

const TRAINING_SECTION := "training"
const TRAINING_KEY := "deck"


static func training() -> Array:
	return (_file().get_value(TRAINING_SECTION, TRAINING_KEY, []) as Array).duplicate(true)


static func set_training(deck: Array) -> void:
	_file().set_value(TRAINING_SECTION, TRAINING_KEY, deck)
	_save()


## Só para os testes, como `forget_history()`.
static func forget_training() -> void:
	if _file().has_section(TRAINING_SECTION):
		_file().erase_section(TRAINING_SECTION)
		_save()


# --- campeonato de kart ---------------------------------------------------------

const KART_SECTION := "kart"
const KART_CUP_KEY := "cup"
const KART_ITEMS_KEY := "items"
const KART_ITEM_LEFT_KEY := "item_left"


## A corrida de kart que este aparelho abre tem itens. Ligados até alguém desligar.
static func kart_items() -> bool:
	return bool(_file().get_value(KART_SECTION, KART_ITEMS_KEY, true))


static func set_kart_items(on: bool) -> void:
	_file().set_value(KART_SECTION, KART_ITEMS_KEY, on)
	_save()


## O botão do item do lado do volante, e não perto do acelerador. Só o app de teste oferece
## a escolha: fica um dos dois, e isto sai (Fase 8 do plano).
static func kart_item_left() -> bool:
	return bool(_file().get_value(KART_SECTION, KART_ITEM_LEFT_KEY, false))


static func set_kart_item_left(left: bool) -> void:
	_file().set_value(KART_SECTION, KART_ITEM_LEFT_KEY, left)
	_save()


## O campeonato contra bots que ficou no meio (`KartCup.save`), ou vazio.
static func kart_cup() -> Dictionary:
	return _file().get_value(KART_SECTION, KART_CUP_KEY, {})


static func set_kart_cup(cup: Dictionary) -> void:
	_file().set_value(KART_SECTION, KART_CUP_KEY, cup)
	_save()


## Arquivo carregado uma vez por execução. Ausente é o caso normal na primeira
## abertura — um `ConfigFile` vazio responde a tudo com o padrão, então não há
## nada a tratar.
static func _file() -> ConfigFile:
	if _config == null:
		_config = ConfigFile.new()
		if _config.load(PATH) == ERR_FILE_NOT_FOUND:
			_config.load(PATH + ".new")
	return _config


## Grava ao lado e troca. Por cima, o app morto no meio da gravação deixava o
## arquivo pela metade, e iam junto o histórico, o nome e os prêmios na fila. No
## Android a troca é atômica; onde não é, [method _file] acha a cópia pronta.
static func _save() -> void:
	if _file().save(PATH + ".new") == OK:
		DirAccess.rename_absolute(PATH + ".new", PATH)


## Só para os testes: obriga a próxima leitura a voltar ao disco.
static func forget() -> void:
	_config = null


## A versão nova obrigatória: quando a última consulta respondeu, e a versão que
## ela achou (`UpdateCheck.offer`).
##
## Guardada, e não só mostrada: a tela de atualizar continua na próxima abertura
## mesmo sem rede. Sai quando a instalada alcança a guardada, ou quando uma
## consulta diz que não há versão nova (release apagada).
const UPDATE_SECTION := "update"


static func update_checked_at() -> int:
	return int(_file().get_value(UPDATE_SECTION, "checked_at", 0))


static func set_update_checked(now: int) -> void:
	_file().set_value(UPDATE_SECTION, "checked_at", now)
	_save()


static func pending_update() -> Dictionary:
	var stored = _file().get_value(UPDATE_SECTION, "pending", {})
	return stored if stored is Dictionary else {}


## `{}` esquece.
static func set_pending_update(offer: Dictionary) -> void:
	_file().set_value(UPDATE_SECTION, "pending", offer)
	_save()


## A última versão aberta neste aparelho, para "Novidades" aparecer uma vez por
## versão. Vazio antes da primeira (instalação nova, ou app de antes disto).
static func seen_version() -> String:
	return str(_file().get_value(UPDATE_SECTION, "seen", ""))


static func set_seen_version(version: String) -> void:
	_file().set_value(UPDATE_SECTION, "seen", version)
	_save()


## O dia (`AAAA-MM-DD`) em que o menu pediu, pela última vez, para proteger a
## conta com e-mail. Vazio: nunca pediu.
static func protect_nudged() -> String:
	return str(_file().get_value(SECTION, "protect_nudged", ""))


static func set_protect_nudged(day: String) -> void:
	_file().set_value(SECTION, "protect_nudged", day)
	_save()
