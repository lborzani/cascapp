extends Node

## O relato de crash: a busca do log da sessão que morreu (`CrashReport.log_of`)
## e a rota `POST /api/cascapp/crash` contra um PocketBase de verdade:
##
##   pocketbase serve --http 127.0.0.1:18091 --dir /tmp/pb --migrationsDir pocketbase/pb_migrations --hooksDir pocketbase/pb_hooks
##   CASCAPP_PB_URL=http://127.0.0.1:18091 godot --headless --path . res://tests/crash_probe.tscn
##
## Escreve logs falsos de sessões antigas no `user://logs/` e os apaga no fim; a
## marca `crash_since` volta ao que era.

var _failures := 0


func _ready() -> void:
	_log_checks()
	if Account.base_url().is_empty():
		printerr("defina CASCAPP_PB_URL apontando para um PocketBase de teste")
		get_tree().quit(1)
		return
	while Account._busy:
		await get_tree().process_frame
	var since_before := CrashReport.since()

	print("rota")
	await _new_account()
	var base := 1796439000000
	_equals(await Account.report_crash(_death(base)), 201, "morte nova grava")
	_equals(await Account.report_crash(_death(base)), 200, "a mesma morte de novo não duplica")
	_equals(await Account.report_crash({"reason": "user_requested", "died_at": base + 1}), 400, "motivo fora da lista é recusado")
	for index in 4:
		await Account.report_crash(_death(base + 10 + index))
	_equals(await Account.report_crash(_death(base + 99)), 429, "a sexta do dia é recusada")
	var listed := await Account._call(HTTPClient.METHOD_GET, "/api/collections/crash_reports/records", {})
	_check(listed["code"] == 403 or (listed["data"] is Dictionary and (listed["data"].get("items", []) as Array).is_empty()),
		"a conta não lista os relatos (obtido %d)" % listed["code"])
	var token := Account.token
	Account.token = ""
	var anonymous := await Account._call(HTTPClient.METHOD_POST, "/api/cascapp/crash", _death(base + 200))
	Account.token = token
	_equals(anonymous["code"], 401, "sem conta é recusado")

	print("envio do app")
	await _new_account()
	CrashReport.mark_handled(0)
	CrashReport.dead = [_exit(base + 2000), _exit(base + 1000)]
	CrashReport.dead.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["at"]) < float(b["at"]))
	await CrashReport.send()
	_check(CrashReport.dead.is_empty(), "as duas mortes saíram da lista")
	_equals(CrashReport.since(), base + 2000, "a marca fica na mais nova")
	_equals(await Account.report_crash(_death(base + 1000)), 200, "a mais antiga chegou ao servidor")

	CrashReport.mark_handled(since_before)
	print("crash_probe: %s" % ("ok" if _failures == 0 else "%d falhas" % _failures))
	get_tree().quit(1 if _failures > 0 else 0)


func _log_checks() -> void:
	print("log da sessão")
	DirAccess.make_dir_recursive_absolute(CrashReport.LOG_DIR)
	var dead := CrashReport.LOG_DIR + "godot_probe_dead.log"
	var other := CrashReport.LOG_DIR + "godot_probe_other.log"
	var lines := PackedStringArray(["Godot Engine v4.7", CrashReport.BOOT_LINE % [424242, "9.99"]])
	for index in 300:
		lines.append("linha %d" % index)
	_write(dead, "\n".join(lines))
	_write(other, "Godot Engine v4.7\n" + CrashReport.BOOT_LINE % [4242, "9.99"] + "\noutra sessão")
	# Uma sessão que imprimiu a linha de boot de 555 no meio do log: 555 não é ela.
	var echo := CrashReport.LOG_DIR + "godot_probe_echo.log"
	_write(echo, "Godot Engine v4.7\n" + CrashReport.BOOT_LINE % [111, "9.99"] + "\nesperado " + CrashReport.BOOT_LINE % [555, "9.99"])

	var found := CrashReport.log_of(424242)
	var found_lines := found.split("\n")
	_check(found.ends_with("linha 299"), "acha o log pelo pid e traz o fim")
	_equals(found_lines.size(), CrashReport.LOG_TAIL + 2, "só o fim, mais a linha de boot")
	_equals(found_lines[0], CrashReport.BOOT_LINE % [424242, "9.99"], "a linha de boot volta no topo")
	_check(CrashReport.log_of(4242).ends_with("outra sessão"), "pid prefixo de outro não confunde")
	_check(CrashReport.log_of(555).is_empty(), "linha de boot impressa no meio do log não conta")
	_check(not CrashReport.log_of(111).is_empty(), "a sessão que a imprimiu segue achável pelo próprio pid")
	_check(CrashReport.log_of(1).is_empty(), "pid sem log devolve vazio")
	_check(CrashReport.log_of(0).is_empty(), "pid 0 devolve vazio")
	DirAccess.remove_absolute(dead)
	DirAccess.remove_absolute(other)
	DirAccess.remove_absolute(echo)


func _new_account() -> void:
	Account.device_seed = "crash-%d" % Time.get_ticks_usec()
	Account.sign_out()
	_check(await Account.sign_in(), "conta nova entra")


## O que o plugin devolve para uma morte (com o `log` que o `CrashReport` junta).
func _exit(at: int) -> Dictionary:
	return {"reason": "crash_native", "description": "crash", "pid": 7286, "at": float(at),
		"pss": 0, "rss": 0, "status": 11, "importance": 100, "trace": "QUJD", "log": "cascapp boot pid=7286 version=9.99"}


func _death(at: int) -> Dictionary:
	return CrashReport.body_of(_exit(at))


static func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _check(condition: bool, label: String) -> void:
	print("  %s %s" % ["ok  " if condition else "FALHOU", label])
	if not condition:
		_failures += 1


func _equals(actual: Variant, expected: Variant, label: String) -> void:
	_check(actual == expected, "%s (esperado %s, obtido %s)" % [label, expected, actual])
