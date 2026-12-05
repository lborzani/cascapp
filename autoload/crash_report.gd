extends Node

## Como as sessões anteriores do app morreram, para o relato de crash.
##
## A fonte é o Android (`GodotApp.exitReasons`, sobre o `ApplicationExitInfo`):
## crash nativo, crash Java, ANR e morte por memória com o app visível. Uma marca
## de "sessão aberta" em arquivo não serviria: o Android mata app em segundo
## plano o tempo todo, e cada uma dessas mortes viraria um falso crash.
##
## O log de cada sessão é o `godot.log` do Godot (`file_logging`, ligado também
## no celular). A primeira coisa que este autoload escreve nele é o pid, e é pelo
## pid que a morte que o Android conta encontra o log da sessão que morreu. A
## cada abertura o Godot renomeia o log anterior para `godot<data>.log` e guarda
## os últimos `max_log_files`.
##
## Fora do Android não há nada: `dead` fica vazio.

const LOG_DIR := "user://logs/"
## A hora (ms Unix) da última morte já tratada. Mortes até ela não voltam.
const SINCE_PATH := "user://crash_since.txt"
## As linhas do fim do log que vão no relato: o que a sessão fazia ao morrer.
const LOG_TAIL := 200
## A linha que abre o log de cada sessão. `pid=` é o que a busca procura.
const BOOT_LINE := "cascapp boot pid=%d version=%s"

## As mortes novas desde a última tratada: o JSON do plugin (`reason`,
## `description`, `pid`, `at`, `pss`, `rss`, `status`, `importance`, `trace`)
## mais `log`, o fim do log daquela sessão (vazio quando não achou).
var dead: Array = []


func _ready() -> void:
	print(BOOT_LINE % [OS.get_process_id(), AppVersion.text()])
	if not OS.has_feature("template") or not Engine.has_singleton("GodotApp"):
		return
	var raw: String = Engine.get_singleton("GodotApp").exitReasons(since())
	var parsed: Variant = JSON.parse_string(raw)
	if not parsed is Array:
		return
	for exit: Variant in parsed:
		if exit is Dictionary:
			exit["log"] = log_of(int(exit.get("pid", 0)))
			dead.append(exit)
	for exit: Dictionary in dead:
		print("crash anterior: %s pid=%d em %d, log com %d linhas" % [
			exit["reason"], int(exit["pid"]), int(exit["at"]), str(exit["log"]).count("\n")])


## A hora da última morte tratada; 0 antes da primeira.
static func since() -> int:
	if not FileAccess.file_exists(SINCE_PATH):
		return 0
	return FileAccess.get_file_as_string(SINCE_PATH).strip_edges().to_int()


## Marca como tratadas as mortes até `at`.
static func mark_handled(at: int) -> void:
	var file := FileAccess.open(SINCE_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(str(at))


## O fim do log da sessão de `pid`, ou vazio. O log atual é desta sessão e fica
## de fora.
static func log_of(pid: int) -> String:
	if pid <= 0 or not DirAccess.dir_exists_absolute(LOG_DIR):
		return ""
	var needle := "cascapp boot pid=%d " % pid
	for name in DirAccess.get_files_at(LOG_DIR):
		if name == "godot.log" or name.get_extension() != "log":
			continue
		var text := FileAccess.get_file_as_string(LOG_DIR + name)
		# A linha do pid vem logo depois do cabeçalho do motor.
		if needle in text.left(4096):
			return tail(text, LOG_TAIL)
	return ""


static func tail(text: String, lines: int) -> String:
	var all := text.split("\n")
	return "\n".join(all.slice(maxi(0, all.size() - lines)))
