extends SceneTree

## A busca do log da sessão que morreu (`CrashReport.log_of`), sem Android:
##
##   godot --headless --path . --script res://tests/crash_report_probe.gd
##
## Escreve dois logs falsos de sessões antigas no `user://logs/` e os apaga no fim.

const CrashReport := preload("res://autoload/crash_report.gd")

var _failures := 0


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(CrashReport.LOG_DIR)
	var dead := CrashReport.LOG_DIR + "godot_probe_dead.log"
	var other := CrashReport.LOG_DIR + "godot_probe_other.log"
	var lines := PackedStringArray(["Godot Engine v4.7", CrashReport.BOOT_LINE % [424242, "9.99"]])
	for index in 300:
		lines.append("linha %d" % index)
	_write(dead, "\n".join(lines))
	_write(other, "Godot Engine v4.7\n" + CrashReport.BOOT_LINE % [4242, "9.99"] + "\noutra sessão")

	var found := CrashReport.log_of(424242)
	_check(found.ends_with("linha 299"), "acha o log pelo pid e traz o fim")
	_check(found.split("\n").size() == CrashReport.LOG_TAIL, "só as últimas %d linhas" % CrashReport.LOG_TAIL)
	_check(CrashReport.log_of(4242).ends_with("outra sessão"), "pid prefixo de outro não confunde")
	_check(CrashReport.log_of(1).is_empty(), "pid sem log devolve vazio")
	_check(CrashReport.log_of(0).is_empty(), "pid 0 devolve vazio")

	DirAccess.remove_absolute(dead)
	DirAccess.remove_absolute(other)
	print("crash_report_probe: %s" % ("ok" if _failures == 0 else "%d falhas" % _failures))
	quit(1 if _failures > 0 else 0)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures += 1
		printerr("FALHOU: ", what)


static func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()
