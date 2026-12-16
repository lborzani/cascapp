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

const PLUGIN := "GodotRecorder"
const DIR := "user://recording"
## Quanto esperar o plugin fechar o arquivo, em segundos.
const CUT_TIMEOUT := 3.0
const WATCH_EVERY := 0.25

signal _cut(paths: PackedStringArray)

var recording := false
var _plugin: Object = null
## Quantos lances da partida já estão no log.
var _logged := 0


func _ready() -> void:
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
	if scene != null and is_match(scene.scene_file_path):
		note("partida: %s modo=%d assento=%d sala=%s" % [Game.game_id, Game.mode, Net.local_seat, Net.room_code()])
		if _plugin == null:
			return
		recording = true
		_plugin.start(ProjectSettings.globalize_path(DIR))
	elif recording:
		recording = false
		_plugin.stop()


## Uma linha no log da sessão, com a hora do aparelho.
static func note(text: String) -> void:
	print("%s %s" % [Time.get_time_string_from_system(), text])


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
		note("lance %d: %s" % [_logged + 1, JSON.stringify(state.history[_logged])])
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
