extends Node

## Autoload `MatchReport`: o relato de erro que o jogador manda da partida
## (`ui/report_button.gd`), com o log da sessão e o vídeo dos últimos minutos.
##
## O relato vai primeiro para o disco e só depois para o servidor: quem reporta um
## erro de rede está, muitas vezes, sem rede. Cada um é uma pasta em [constant DIR]
## com os MP4 e, por último, o `report.json`. Pasta sem o `.json` é um relato que o
## jogador não chegou a mandar, e some na abertura seguinte.
##
## Sai na hora, e de novo a cada entrada na conta, até o servidor aceitar
## (`pocketbase/pb_hooks/report.pb.js`). Repetir é seguro: a pasta tem o nome da
## chave do relato, e o servidor não grava a mesma duas vezes.

const DIR := "user://reports/"
const FILE := "report.json"
## O fim do log que vai junto, em caracteres. O servidor corta no mesmo tanto.
const LOG_MAX := 256 * 1024
const MESSAGE_MAX := 500
## Relatos esperando envio. Passando disso, o mais antigo sai: cada um pode ter
## alguns MB, e o disco é do jogador.
const QUEUE_MAX := 5

var _sending := false


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	for key in DirAccess.get_directories_at(DIR):
		if not FileAccess.file_exists(DIR + key + "/" + FILE):
			_erase(key)
	Account.signed_in_changed.connect(func(now: bool) -> void:
		if now:
			flush()
	)


## Há servidor para receber? Sem ele (editor, web) o botão não aparece.
static func available() -> bool:
	return not Account.base_url().is_empty()


## Guarda o vídeo e o log deste instante e devolve a chave do rascunho. Ao abrir a
## folha, e não ao enviar: o que interessa é a partida, e não a pessoa digitando.
## Os vídeos são copiados porque o gravador apaga os dele conforme anda.
func begin() -> String:
	var key := Crypto.new().generate_random_bytes(16).hex_encode()
	DirAccess.make_dir_recursive_absolute(DIR + key)
	var log_text := session_log()
	var clips := await MatchRecorder.clips()
	for index in clips.size():
		DirAccess.copy_absolute(clips[index], "%s%s/%02d.mp4" % [DIR, key, index])
	var file := FileAccess.open(DIR + key + "/log.txt", FileAccess.WRITE)
	if file != null:
		file.store_string(log_text)
	return key


## O jogador desistiu: o rascunho some.
func discard(key: String) -> void:
	_erase(key)


## O jogador confirmou: o rascunho entra na fila e o envio começa.
func commit(key: String, message: String) -> void:
	var folder := DIR + key + "/"
	var modes := {Game.Mode.HOTSEAT: "hotseat", Game.Mode.ONLINE: "online", Game.Mode.SOLO: "solo"}
	var fields := {
		"key": key,
		"message": message.strip_edges().left(MESSAGE_MAX),
		"game": String(Game.game_id),
		"mode": "spectator" if Net.is_spectator else str(modes.get(Game.mode, "")),
		"room": Net.room_code(),
		"version": AppVersion.text(),
		"device": OS.get_model_name(),
		"android": OS.get_version(),
		"reported_at": int(Time.get_unix_time_from_system() * 1000.0),
	}
	var file := FileAccess.open(folder + FILE, FileAccess.WRITE)
	if file == null:
		print("relato: não deu para guardar (%s)" % error_string(FileAccess.get_open_error()))
		_erase(key)
		return
	file.store_string(JSON.stringify(fields))
	file.close()
	var waiting := queue()
	while waiting.size() > QUEUE_MAX:
		_erase(waiting.pop_front())
	flush()


## As chaves dos relatos por mandar, do mais antigo ao mais novo.
func queue() -> Array:
	var found := []
	for key in DirAccess.get_directories_at(DIR):
		if FileAccess.file_exists(DIR + key + "/" + FILE):
			found.append([_fields(key).get("reported_at", 0), key])
	found.sort()
	return found.map(func(entry: Array) -> String: return entry[1])


## Manda a fila, um de cada vez. Para no primeiro que não passar por falta de rede
## ou por limite do dia (429): os outros dariam no mesmo, e a próxima entrada na
## conta tenta de novo.
func flush() -> void:
	if _sending or not Account.signed_in():
		return
	_sending = true
	while true:
		var waiting := queue()
		if waiting.is_empty():
			break
		var key: String = waiting[0]
		var code := await _send(key)
		print("relato %s: %d" % [key.left(8), code])
		if code not in [200, 201, 400, 413]:
			break
		# 400 e 413 aqui já são sem vídeo: este relato o servidor não aceita nunca.
		_erase(key)
	_sending = false


## Manda um relato. Recusado com vídeo, vai sem: o texto e o log valem sozinhos.
func _send(key: String) -> int:
	var folder := DIR + key + "/"
	var fields := _fields(key)
	fields["log"] = FileAccess.get_file_as_string(folder + "log.txt")
	var videos: Array[PackedByteArray] = []
	for name in DirAccess.get_files_at(folder):
		if name.get_extension() == "mp4":
			videos.append(FileAccess.get_file_as_bytes(folder + name))
	var code := await Account.send_report(fields, videos)
	if code in [400, 413] and not videos.is_empty():
		code = await Account.send_report(fields, [])
	return code


## O log desta sessão, pelo fim. A linha de boot volta ao topo quando o corte a
## leva: é ela que diz a versão.
static func session_log() -> String:
	var text := FileAccess.get_file_as_string(CrashReport.LOG_DIR + "godot.log")
	if text.length() <= LOG_MAX:
		return text
	var boot := CrashReport.BOOT_LINE % [OS.get_process_id(), AppVersion.text()] + "\n…\n"
	return boot + text.right(LOG_MAX - boot.length())


static func _fields(key: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DIR + key + "/" + FILE))
	if not parsed is Dictionary:
		return {}
	# O JSON do Godot devolve todo número como float, e o servidor quer inteiro.
	parsed["reported_at"] = int(parsed.get("reported_at", 0))
	return parsed


static func _erase(key: String) -> void:
	var folder := DIR + key
	for name in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder + "/" + name)
	DirAccess.remove_absolute(folder)
