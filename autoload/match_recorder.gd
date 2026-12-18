extends Node

## Autoload `MatchRecorder`: grava em vídeo a partida em curso, para o relato de
## erro: só os últimos 2 minutos e pouco ficam guardados. Começa quando a cena de um jogo abre e para quando ela fecha; a gravação
## de antes é apagada quando a próxima começa.
##
## Quem grava é o plugin Android `GodotRecorder` (`GodotRecorderPlugin.kt`), da
## superfície do jogo e sem pedir permissão. Sem o plugin (editor, web, APK
## antigo com OTA novo) não há vídeo e [method clips] devolve vazio.
##
## Também escreve no log, com a hora, o que acontece na partida: cada lance e o
## que a rede fez. Em todo aparelho, com ou sem o plugin. Os lances saem da lista
## da partida (`_state.history`, igual nas sete cenas com lances), olhada a cada
## [constant WATCH_EVERY]: assim nenhuma cena precisa lembrar de escrever, e o
## lance que veio do outro aparelho ou de uma volta da rede entra igual.
##
## Os tempos, para achar de onde vem um atraso ("o lance demorou a aparecer"):
##
## - Toda linha leva a hora com milissegundos.
## - O lance que veio pela rede tem duas linhas: "rede: lance N chegou" na hora
##   em que o relay o entregou, e a do lance com "chegou há X ms" quando entrou
##   na partida. A diferença é a fila e as animações da cena, e não a rede.
## - A cada [constant PERF_EVERY] de partida, os quadros por segundo e o pior
##   quadro; um quadro acima de [constant SLOW_FRAME_MS] tem linha própria.
## - O app indo para o fundo e voltando: no navegador, a aba escondida quase para
##   o jogo, e o atraso que se vê ao voltar não é da rede.

const PLUGIN := "GodotRecorder"
const DIR := "user://recording"
## Quanto esperar o plugin fechar o arquivo, em segundos.
const CUT_TIMEOUT := 3.0
const WATCH_EVERY := 0.1
## De quanto em quanto tempo de partida sai a linha de desempenho, em segundos.
const PERF_EVERY := 10.0
## Um quadro mais longo que isto (ms) é um travamento, e sai na hora.
const SLOW_FRAME_MS := 500
## Lances da rede guardados à espera de entrar na partida. Acima disto a cena
## pediu o histórico, e os antigos não vão entrar mais.
const ARRIVALS_LIMIT := 64

signal _cut(paths: PackedStringArray)

var recording := false
var _plugin: Object = null
## Quantos lances da partida já estão no log.
var _logged := 0
## `n` do lance -> `Time.get_ticks_msec()` da chegada pela rede.
var _arrivals := {}
var _in_match := false
var _perf_frames := 0
var _perf_time := 0.0
var _perf_worst := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	get_tree().scene_changed.connect(_follow_scene)
	var watch := Timer.new()
	watch.wait_time = WATCH_EVERY
	watch.timeout.connect(func() -> void: log_moves(get_tree().current_scene))
	add_child(watch)
	watch.start()
	_watch_net()
	if Engine.has_singleton(PLUGIN):
		_plugin = Engine.get_singleton(PLUGIN)
		_plugin.connect("recording_cut", _on_cut)


func _follow_scene() -> void:
	var scene := get_tree().current_scene
	_logged = 0
	_arrivals.clear()
	_in_match = scene != null and is_match(scene.scene_file_path)
	_reset_perf()
	set_process(_in_match)
	if _in_match:
		note("partida: %s modo=%d assento=%d sala=%s plataforma=%s" % [
			Game.game_id, Game.mode, Net.local_seat, Net.room_code(), platform()
		])
		if _plugin == null:
			return
		recording = true
		_plugin.start(ProjectSettings.globalize_path(DIR))
	elif recording:
		recording = false
		_plugin.stop()


## Uma linha no log da sessão, com a hora do aparelho em milissegundos.
static func note(text: String) -> void:
	print("%s %s" % [clock(), text])


## "14:03:27.481": a hora do aparelho, com os milissegundos.
static func clock() -> String:
	var ms := int(fmod(Time.get_unix_time_from_system(), 1.0) * 1000.0)
	return "%s.%03d" % [Time.get_time_string_from_system(), ms]


## "Web", "Android"... e, no navegador, se é de celular: o mesmo jogo pesa muito
## diferente num e noutro.
static func platform() -> String:
	if OS.has_feature("web"):
		if OS.has_feature("web_android") or OS.has_feature("web_ios"):
			return "Web (celular)"
		return "Web (computador)"
	return OS.get_name()


## Os quadros da partida: quantos por segundo, e o mais longo.
func _process(delta: float) -> void:
	_perf_frames += 1
	_perf_time += delta
	_perf_worst = maxf(_perf_worst, delta)
	var ms := int(delta * 1000.0)
	if ms >= SLOW_FRAME_MS:
		note("desempenho: um quadro levou %d ms" % ms)
	if _perf_time >= PERF_EVERY:
		note(perf_line())
		_reset_perf()


func perf_line() -> String:
	var fps := _perf_frames / _perf_time if _perf_time > 0.0 else 0.0
	return "desempenho: %.0f quadros/s, o pior levou %d ms" % [fps, int(_perf_worst * 1000.0)]


func _reset_perf() -> void:
	_perf_frames = 0
	_perf_time = 0.0
	_perf_worst = 0.0


func _notification(what: int) -> void:
	if not _in_match:
		return
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT:
			note("app: perdeu o foco")
		NOTIFICATION_APPLICATION_FOCUS_IN:
			note("app: voltou ao foco")
		NOTIFICATION_APPLICATION_PAUSED:
			note("app: foi para o fundo")
		NOTIFICATION_APPLICATION_RESUMED:
			note("app: voltou do fundo")


## O lance chegou pela rede: a hora fica guardada até ele entrar na partida.
func _on_move_arrived(data: Dictionary) -> void:
	var index := int(data.get("n", -1))
	note("rede: lance %d do assento %d chegou" % [index + 1, int(data.get("seat", -1))])
	if index < 0:
		return
	if _arrivals.size() >= ARRIVALS_LIMIT:
		_arrivals.clear()
	if not _arrivals.has(index):
		_arrivals[index] = Time.get_ticks_msec()


## Escreve os lances de `scene` que ainda não estão no log. Devolve quantos.
func log_moves(scene: Node) -> int:
	var state := scene.get(&"_state") as MatchState if scene != null else null
	if state == null:
		return 0
	if state.history.size() < _logged:
		note("partida: a lista voltou de %d para %d lances" % [_logged, state.history.size()])
		_logged = 0 if state.history.is_empty() else state.history.size()
	var first := _logged
	while _logged < state.history.size():
		var line := "lance %d: %s" % [_logged + 1, JSON.stringify(state.history[_logged])]
		if _arrivals.has(_logged):
			line += " · chegou há %d ms" % (Time.get_ticks_msec() - int(_arrivals[_logged]))
			_arrivals.erase(_logged)
		note(line)
		_logged += 1
	return _logged - first


func _watch_net() -> void:
	Net.link_lost.connect(func() -> void: note("rede: caiu"))
	Net.link_restored.connect(func() -> void: note("rede: voltou"))
	Net.opponent_left.connect(func() -> void: note("rede: o oponente saiu"))
	Net.seat_left.connect(func(seat: int) -> void: note("rede: o assento %d saiu" % seat))
	Net.seat_returned.connect(func(seat: int) -> void: note("rede: o assento %d voltou" % seat))
	Net.rematch_accepted.connect(func(white: int) -> void: note("rede: revanche, brancas no assento %d" % white))
	Net.resigned.connect(func(seat: int, ply: int) -> void: note("rede: o assento %d desistiu no lance %d" % [seat, ply]))
	Net.relay_unavailable.connect(func(reason: String) -> void: note("rede: " + reason))
	Net.move_received.connect(_on_move_arrived)


## A cena `path` é a partida de algum jogo do catálogo?
static func is_match(path: String) -> bool:
	if path.is_empty():
		return false
	for entry: Dictionary in Game.GAMES:
		if str(entry.get("scene", "")) == path:
			return true
	return false


## Os vídeos do fim da partida até agora (caminhos absolutos, do mais antigo ao mais
## novo). São vários porque a gravação é fechada em pedaços. A gravação continua.
func clips() -> PackedStringArray:
	if not recording:
		return PackedStringArray()
	var timer := get_tree().create_timer(CUT_TIMEOUT)
	var give_up := func() -> void: _cut.emit(PackedStringArray())
	timer.timeout.connect(give_up)
	_plugin.cut()
	var paths: PackedStringArray = await _cut
	timer.timeout.disconnect(give_up)
	return paths


## O sinal do plugin pode chegar de outra thread.
func _on_cut(raw: String) -> void:
	var parsed: Variant = JSON.parse_string(raw)
	_cut.emit.call_deferred(PackedStringArray(parsed if parsed is Array else []))
