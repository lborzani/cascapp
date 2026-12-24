extends Node

## A conta anônima contra um PocketBase de verdade, com as migrations do repo:
##
##   pocketbase serve --http 127.0.0.1:18091 --dir /tmp/pb --migrationsDir pocketbase/pb_migrations
##   CASCAPP_PB_URL=http://127.0.0.1:18091 godot --headless --path . res://tests/account_probe.tscn
##
## Reescreve o `prefs.cfg` do usuário de teste (o "reinstalar" apaga o arquivo);
## o nome salvo antes volta no fim, o resto das preferências não.
##
## Cena, e não `--script`: `Account` é autoload, e autoload só existe numa cena.

var _failures := 0


func _ready() -> void:
	if Account.base_url().is_empty():
		printerr("defina CASCAPP_PB_URL apontando para um PocketBase de teste")
		get_tree().quit(1)
		return
	var name_before := Prefs.player_name() if Prefs.has_name() else ""
	# O autoload já tentou entrar sozinho; espera ele terminar antes de mexer.
	while Account._busy:
		await get_tree().process_frame
	# A foto de outra execução entraria na primeira conta nova.
	DirAccess.remove_absolute(Account.AVATAR_CACHE)
	Account._local_texture = null
	Prefs.set_avatar_pending(false)
	# Idem para as partidas que outra suíte deixou no histórico (o `user://` é um
	# só para todas): a primeira entrada subiria uma delas para a conta nova, e a
	# contagem de revisões lá embaixo daria uma a mais.
	Prefs.forget_history()

	print("conta do aparelho")
	# Um aparelho novo por execução: o PocketBase local guarda as anteriores.
	Account.device_seed = "probe-%d" % Time.get_ticks_usec()
	Account.sign_out()
	Prefs.set_player_name("Probe")
	_check(await Account.sign_in(), "primeira abertura cria a conta e entra")
	_check(Account._name == "Probe", "a conta nasce com o nome da tela Você")
	var first := Account.user_id

	Account.sign_out()
	_check(await Account.sign_in(), "a segunda abertura só entra")
	_equals(Account.user_id, first, "na mesma conta, sem criar outra")

	print("reinstalar o app")
	# Desinstalar apaga o `user://`; o id do aparelho fica.
	var reinstall := ConfigFile.new()
	reinstall.save(Prefs.PATH)
	Prefs.forget()
	Account.sign_out()
	_check(await Account.sign_in(), "depois de reinstalar entra")
	_equals(Account.user_id, first, "e é a mesma conta de antes")

	print("outro aparelho")
	var device := Account.device_seed
	Account.device_seed = device + "-outro"
	Account.sign_out()
	_check(await Account.sign_in(), "outro aparelho entra")
	_check(Account.user_id != first, "numa conta própria")
	Account.device_seed = device

	Prefs.set_player_name("Probe")
	Account.sign_out()
	_check(await Account.sign_in(), "de volta ao primeiro aparelho")
	_check(await Account.push_name("Novo nome"), "salvar o nome sobe para a conta")
	var record: Dictionary = (await Account._call(HTTPClient.METHOD_GET, "/api/collections/users/records/" + first, {}))["data"]
	_equals(record.get("name"), "Novo nome", "e o servidor guarda")

	print("nome mudado com o servidor fora")
	Account.sign_out()
	Prefs.set_player_name("Renomeado")
	_check(await Account.sign_in(), "volta a entrar")
	record = (await Account._call(HTTPClient.METHOD_GET, "/api/collections/users/records/" + first, {}))["data"]
	_equals(record.get("name"), "Renomeado", "e a conta alcança o nome do aparelho")

	print("perfil público")
	var own: Dictionary = (await Account._call(HTTPClient.METHOD_GET, "/api/collections/users/records/" + first, {}))["data"]
	var code := str(own.get("friend_code", ""))
	_equals(code.length(), 6, "a conta nasce com código de amigo")
	_equals(own.get("elo_chess"), 1200.0, "e Elo 1200")
	_equals(own.get("games_chess"), 0.0, "e nenhuma partida")
	for field: String in ["elo_chess", "games_chess", "friend_code"]:
		var forged := await Account._call(HTTPClient.METHOD_PATCH, "/api/collections/users/records/" + first, {field: 3000 if field != "friend_code" else "AAAAAA"})
		_check(forged["code"] != 200, "o app não escreve %s (HTTP %d)" % [field, forged["code"]])
	own = (await Account._call(HTTPClient.METHOD_GET, "/api/collections/users/records/" + first, {}))["data"]
	_equals(own.get("elo_chess"), 1200.0, "o Elo segue o do servidor")
	_equals(own.get("friend_code"), code, "e o código também")

	var forged_email := "forjada-%d@%s" % [Time.get_ticks_usec(), Account.EMAIL_DOMAIN]
	await Account._call(HTTPClient.METHOD_POST, "/api/collections/users/records", {
		"email": forged_email, "password": "senha-forjada-123", "passwordConfirm": "senha-forjada-123",
		"elo_chess": 9999, "games_chess": 50, "friend_code": "AAAAAA",
	})
	var forged_auth: Variant = (await Account._call(HTTPClient.METHOD_POST, "/api/collections/users/auth-with-password", {"identity": forged_email, "password": "senha-forjada-123"}))["data"]
	var forged_record: Dictionary = forged_auth["record"] if forged_auth is Dictionary and forged_auth.has("record") else {}
	_equals(forged_record.get("elo_chess"), 1200.0, "criar mandando Elo não muda o Elo inicial")
	_check(str(forged_record.get("friend_code", "")) not in ["", "AAAAAA"], "nem escolhe o código")

	Account.device_seed = device + "-outro"
	Account.sign_out()
	_check(await Account.sign_in(), "outra conta entra")
	var seen := await Account._call(HTTPClient.METHOD_GET, "/api/collections/users/records/" + first, {})
	_equals(seen["code"], 200, "e vê o perfil da primeira")
	var seen_data: Dictionary = seen["data"] if seen["data"] is Dictionary else {}
	_equals(seen_data.get("friend_code"), code, "com o código")
	_check(str(seen_data.get("email", "")).is_empty(), "sem o e-mail")
	var found := await Account._call(HTTPClient.METHOD_GET, "/api/cascapp/by-code/" + code.to_lower(), {})
	_equals(found["code"], 200, "acha a primeira pelo código, em minúsculas")
	var found_data: Dictionary = found["data"] if found["data"] is Dictionary else {}
	_equals(found_data.get("id"), first, "e é ela")
	_check(not found_data.has("email"), "sem e-mail na busca")
	_equals((await Account._call(HTTPClient.METHOD_GET, "/api/cascapp/by-code/ZZZZZ1", {}))["code"], 404, "código que não existe: 404")
	var listing: Variant = (await Account._call(HTTPClient.METHOD_GET, "/api/collections/users/records?perPage=50", {}))["data"]
	var items: Array = listing.get("items", []) if listing is Dictionary else []
	_check(items.size() == 1 and items[0]["id"] == Account.user_id, "listar contas só devolve a própria")
	var second := Account.user_id
	Account.device_seed = device
	Account.sign_out()
	_equals((await Account._call(HTTPClient.METHOD_GET, "/api/cascapp/by-code/" + code, {}))["code"], 401, "sem conta não busca")
	_check(await Account.sign_in(), "volta ao primeiro aparelho")

	print("amigos")
	_equals(Account.friend_code, code, "a entrada traz o próprio código")
	_equals(await Account.friends(), [], "conta nova sem amigos")
	_equals((await Account.add_friend(code))["code"], 400, "o próprio código: recusado")
	_equals((await Account.add_friend("ZZZZZ1"))["code"], 404, "código que não existe: 404")
	var other_device := device + "-outro"
	await _as(other_device)
	var other_code := Account.friend_code
	var added := await Account.add_friend(code.to_lower())
	_equals(added["code"], 200, "a outra conta pede pelo código, em minúsculas")
	var added_data: Dictionary = added["data"] if added["data"] is Dictionary else {}
	_equals(added_data.get("id"), first, "e recebe o perfil da primeira")
	_equals(added_data.get("status"), "requested", "como pedido, e não amizade")
	_equals((await Account.add_friend(code))["data"].get("status"), "requested", "pedir de novo não é erro nem duplica")
	_equals(await Account.friends(), [], "o pedido ainda não é amizade")
	var sent: Variant = await Account.friend_requests()
	_equals(sent["outgoing"].size() if sent is Dictionary else -1, 1, "quem pediu vê o pedido enviado")
	var request_id: String = sent["outgoing"][0]["id"] if sent is Dictionary and not sent["outgoing"].is_empty() else ""

	await _as(device + "-terceiro")
	_check(not await Account.accept_request(request_id), "uma terceira conta não aceita o pedido alheio")
	_check(not await Account.drop_request(request_id), "nem o apaga")

	await _as(device)
	var received: Variant = await Account.friend_requests()
	var incoming: Array = received["incoming"] if received is Dictionary else []
	_check(incoming.size() == 1 and incoming[0]["profile"]["id"] == second, "quem recebeu vê o pedido, com o perfil de quem pediu")
	_check(incoming.size() == 1 and not (incoming[0]["profile"] as Dictionary).has("email"), "sem e-mail no pedido")
	_check(await Account.accept_request(request_id), "aceitar o pedido")
	var theirs: Variant = await Account.friends()
	_check(theirs is Array and theirs.size() == 1 and theirs[0]["id"] == second, "o amigo aparece para quem aceitou")
	_equals((await Account.friend_requests())["incoming"], [], "e o pedido sai da lista")
	await _as(other_device)
	_equals((theirs as Array)[0].get("kart_cups"), 0.0, "e o amigo vê as taças de kart")
	var mine: Variant = await Account.friends()
	_check(mine is Array and mine.size() == 1 and mine[0]["id"] == first, "e para quem pediu, uma vez só")
	_check(mine is Array and not (mine[0] as Dictionary).has("email"), "sem e-mail na lista")
	_equals((await Account.add_friend(code))["data"].get("status"), "friends", "pedir a quem já é amigo responde friends")
	_check(await Account.remove_friend(first), "desfazer a amizade")
	_equals(await Account.friends(), [], "some da lista de quem desfez")
	await _as(device)
	_equals(await Account.friends(), [], "e da lista do outro")

	print("pedidos cruzados, recusar e cancelar")
	_equals((await Account.add_friend(other_code))["data"].get("status"), "requested", "a primeira pede à outra")
	await _as(other_device)
	_equals((await Account.add_friend(code))["data"].get("status"), "friends", "a outra pede de volta: viram amigos na hora")
	_equals((await Account.friend_requests())["outgoing"], [], "sem pedido sobrando de nenhum lado")
	await Account.remove_friend(first)
	await Account.add_friend(code)
	await _as(device)
	var declined: Variant = await Account.friend_requests()
	_check(await Account.drop_request(declined["incoming"][0]["id"]), "recusar o pedido")
	_equals(await Account.friends(), [], "recusado, não vira amizade")
	await _as(other_device)
	_equals((await Account.friend_requests())["outgoing"], [], "e some de quem pediu")
	await Account.add_friend(code)
	var cancelled: Variant = await Account.friend_requests()
	_check(await Account.drop_request(cancelled["outgoing"][0]["id"]), "quem pediu cancela")
	await _as(device)
	_equals((await Account.friend_requests())["incoming"], [], "e o pedido some de quem ia receber")

	print("sessão vencida com o app aberto")
	Account.token = "token.que.venceu"
	_equals(await Account.friends(), [], "a rota que responde 401 entra de novo e repete o pedido")
	_check(Account.token != "token.que.venceu", "com um token novo")
	# Nas coleções o PocketBase trata o token vencido como visitante e responde 400,
	# que a fila lê como "nunca vai entrar": sem renovar antes, a partida se perdia.
	Account.token = "token.que.venceu"
	Account._token_at = 0
	Prefs.forget_history()
	Prefs.record_game(MatchLog.entry(&"uno", false, "solo", 0, "Contra o bot (Fácil)", [["1:00", "duração"]], 1, 1234))
	await Account.push_matches()
	var kept: Variant = (await Account._call(HTTPClient.METHOD_GET, "/api/collections/matches/records", {}))["data"]
	_equals(kept.get("totalItems") if kept is Dictionary else -1, 1.0, "a partida sobe com o token renovado")
	Prefs.forget_history()

	print("partidas e perfil do amigo")
	await _as(other_device)
	Prefs.forget_history()
	var now := int(Time.get_unix_time_from_system())
	for line in [[&"uno", 0, now - 30], [&"uno", 2, now - 20], [&"pool", 1, now - 10]]:
		Prefs.record_game(MatchLog.entry(line[0], false, "solo", line[1], "Contra o bot (Fácil)", [["1:00", "duração"]], 1, line[2]))
	_equals(Prefs.pending_matches().size(), 3, "três partidas esperam subir")
	await Account.push_matches()
	_equals(Prefs.pending_matches(), [], "e sobem")
	Prefs.record_game(MatchLog.entry(&"uno", false, "solo", 0, "", [], 1, now - 30))
	await Account.push_matches()
	_equals(Prefs.pending_matches(), [], "a mesma partida de novo sai da fila")
	var forged_match := MatchLog.server_body({"game": "uno", "mode": "solo", "result": "win", "at": now}, first)
	_equals((await Account._call(HTTPClient.METHOD_POST, "/api/collections/matches/records", forged_match))["code"], 400, "ninguém sobe partida em nome de outro")
	var own_matches: Variant = (await Account._call(HTTPClient.METHOD_GET, "/api/collections/matches/records", {}))["data"]
	_equals(own_matches.get("totalItems") if own_matches is Dictionary else -1, 3.0, "o servidor tem as três, sem repetir")
	await _as(device)
	_equals(await Account.friend_profile(second), null, "quem não é amigo não vê o perfil")
	await Account.add_friend(other_code)
	await _as(other_device)
	await Account.add_friend(code)
	await _as(device)
	var friend_view: Variant = await Account.friend_profile(second)
	_check(friend_view is Dictionary and (friend_view as Dictionary).get("profile", {}).get("look") is Dictionary, "o perfil do amigo traz o visual da loja")
	var stats: Dictionary = friend_view.get("stats", {}) if friend_view is Dictionary else {}
	_equals(stats.get("uno"), {"played": 2.0, "won": 1.0, "lost": 1.0, "draw": 0.0}, "o amigo vê os números do Uno")
	_equals(stats.get("pool"), {"played": 1.0, "won": 0.0, "lost": 0.0, "draw": 1.0}, "e os da sinuca")
	_equals(friend_view.get("recent") if friend_view is Dictionary else null, [], "e só os totais: as partidas uma a uma não saem (lista vazia para os apps antigos)")
	_check(friend_view is Dictionary and not (friend_view["profile"] as Dictionary).has("email"), "sem e-mail no perfil")
	await _as(device + "-terceiro")
	_equals(await Account.friend_profile(second), null, "nem uma terceira conta")

	print("conversa")
	_equals((await Account.send_chat(second, {"kind": "text", "text": "oi"}))["code"], 404, "quem não é amigo não manda mensagem")
	_equals(await Account.chat(second), null, "nem lê a conversa dos outros")

	print("token de notificação")
	# O mesmo token entra na terceira e passa para a segunda: o aparelho é um só.
	var push := "probe-push-%d" % Time.get_ticks_usec()
	_check(await Account.push_token(push), "o aparelho registra o token")
	_check(not await Account.push_token("curto"), "token que não parece token: recusado")
	await _as(other_device)
	_check(await Account.push_token(push), "o mesmo aparelho em outra conta leva o token")
	await _as(device)
	_check(await Account.announce_online(), "avisa os amigos que abriu o app")
	_check(await Account.announce_online(), "de novo logo depois: aceito, o servidor só não manda")
	_equals(await Account.chat(second), [], "conversa nova vazia")
	var sent_text := await Account.send_chat(second, {"kind": "text", "text": "  oi\n\ntudo   bem?  "})
	_equals(sent_text["code"], 200, "manda texto")
	_equals((sent_text["data"] as Dictionary).get("text") if sent_text["data"] is Dictionary else null, "oi tudo bem?", "limpo como no chat da partida")
	_equals((await Account.send_chat(second, {"kind": "emote", "emote": 1}))["code"], 200, "manda emoji")
	_equals((await Account.send_chat(second, {"kind": "invite", "game": "uno", "room": "AB12CD"}))["code"], 200, "e convite")
	var long := await Account.send_chat(second, {"kind": "text", "text": "a".repeat(300)})
	_equals(str(long["data"].get("text", "")).length() if long["data"] is Dictionary else -1, 120, "texto longo é cortado em 120")
	for bad: Dictionary in [{"kind": "text", "text": "   "}, {"kind": "emote", "emote": 99}, {"kind": "emote", "emote": 1.5}, {"kind": "invite", "game": "uno", "room": "x"}, {"kind": "foto"}]:
		_equals((await Account.send_chat(second, bad))["code"], 400, "inválida recusada: %s" % JSON.stringify(bad))
	await _as(other_device)
	var counts: Variant = await Account.unread()
	_equals(counts.get(first) if counts is Dictionary else null, 4.0, "quem recebe vê 4 não lidas")
	var thread: Variant = await Account.chat(first)
	_equals(thread.map(func(m: Dictionary) -> String: return m["kind"]) if thread is Array else [], ["text", "emote", "invite", "text"], "na ordem, da mais antiga à mais nova")
	_check(thread is Array and int(thread[2].get("at", 0)) > 0 and thread[2]["room"] == "AB12CD", "o convite leva a sala e a hora")
	_equals(await Account.unread(), {}, "ler zera as não lidas")
	_equals((await Account.send_chat(first, {"kind": "emote", "emote": 0}))["code"], 200, "e responde")
	await _as(device)
	_equals((await Account.unread()).get(second), 1.0, "a resposta chega")
	await Account.remove_friend(second)
	Prefs.forget_history()
	Account.sign_out()
	_equals((await Account._call(HTTPClient.METHOD_GET, "/api/cascapp/friends/requests", {}))["code"], 401, "sem conta não vê pedidos")
	_equals((await Account._call(HTTPClient.METHOD_GET, "/api/cascapp/friends", {}))["code"], 401, "sem conta não lista")
	_check(await Account.sign_in(), "volta ao primeiro aparelho")

	print("resultado do xadrez (rota do relay)")
	var secret := OS.get_environment("CASCAPP_RELAY_SECRET")
	if secret.is_empty():
		_check(false, "defina CASCAPP_RELAY_SECRET igual ao do PocketBase de teste")
	else:
		var key := "probe-%d" % Time.get_ticks_usec()
		var game := {"key": key, "white": first, "black": second, "result": "white", "plies": 40}
		_equals((await _relay_result(game, "errado"))["code"], 403, "segredo errado: recusado")
		_equals((await _relay_result(game, ""))["code"], 403, "sem segredo: recusado")
		var rated := await _relay_result(game, secret)
		_equals(rated["code"], 200, "o relay registra a vitória das brancas")
		_equals(rated["data"], {"white": {"elo": 1220.0, "delta": 20.0}, "black": {"elo": 1180.0, "delta": -20.0}}, "1200 contra 1200 com K 40: +20 e -20")
		var again := await _relay_result(game, secret)
		_equals(again["data"], rated["data"], "mandado de novo devolve o mesmo")
		own = (await Account._call(HTTPClient.METHOD_GET, "/api/collections/users/records/" + first, {}))["data"]
		_equals([own.get("elo_chess"), own.get("games_chess")], [1220.0, 1.0], "e conta uma vez só")
		var draw := game.merged({"key": key + "-2", "result": "draw"}, true)
		_equals((await _relay_result(draw, secret))["data"]["white"]["delta"], -2.0, "empate com quem está abaixo custa pouco")
		_equals((await _relay_result(game.merged({"key": key + "-3", "black": "naoexiste123456"}, true), secret))["code"], 400, "conta que não existe: 400")
		_equals((await _relay_result(game.merged({"key": key + "-4", "black": first}, true), secret))["code"], 400, "contra si mesmo: 400")
		var history: Variant = (await Account._call(HTTPClient.METHOD_GET, "/api/collections/chess_games/records", {}))["data"]
		_equals(history.get("totalItems") if history is Dictionary else -1, 2.0, "cada um lê as próprias partidas")
		var forged := await Account._call(HTTPClient.METHOD_POST, "/api/collections/chess_games/records", game.merged({"key": key + "-5"}, true))
		_check(forged["code"] != 200, "e o app não cria partida (HTTP %d)" % forged["code"])

	print("revisão no servidor")
	Prefs.forget_history()
	var rules := ChessRules.new()
	var played := rules.initial_state()
	for text in ["e2e4", "e7e5", "g1f3"]:
		rules.apply_move(played, rules.move_from_uci(played, text))
	var finished := {
		"at": int(Time.get_unix_time_from_system()), "moves": played.history, "side": Board.Side.BLACK,
		"hotseat": false, "against": "Contra o bot (Avançado)", "uploaded": false,
	}
	Prefs.record_game(finished)
	var url_now := Account.base_url()
	OS.set_environment("CASCAPP_PB_URL", "http://127.0.0.1:1")
	await Account.push_reviews()
	_equals(Prefs.pending_uploads().size(), 1, "servidor fora: a partida fica na fila")
	OS.set_environment("CASCAPP_PB_URL", url_now)
	await Account.push_reviews()
	_equals(Prefs.pending_uploads(), [], "servidor de volta: sobe e sai da fila")
	# A resposta se perdeu e o app manda de novo: o servidor recusa a repetida
	# e ela sai da fila do mesmo jeito.
	Prefs.forget_history()
	Prefs.record_game(finished)
	await Account.push_reviews()
	_equals(Prefs.pending_uploads(), [], "reenvio da mesma partida também sai da fila")
	var reviews: Variant = (await Account._call(HTTPClient.METHOD_GET, "/api/collections/chess_reviews/records", {}))["data"]
	var uploaded: Array = reviews.get("items", []) if reviews is Dictionary else []
	_equals(uploaded.size(), 1, "e o servidor tem uma só")
	if uploaded.size() == 1:
		_equals(uploaded[0].get("moves"), "e2e4 e7e5 g1f3", "com os lances em UCI")
		_equals([uploaded[0].get("side"), uploaded[0].get("status")], ["black", ""], "do lado do dono, pendente")
	# `done` só o worker grava (superusuário); a escolha com ela está no test_runner.
	_equals(await Account.fetch_review(finished["at"]), {"status": "", "analysis": []}, "fetch_review: pendente")
	_equals((await Account.fetch_review(finished["at"] + 1))["status"], "missing", "fetch_review: partida que não subiu")
	OS.set_environment("CASCAPP_PB_URL", "http://127.0.0.1:1")
	_equals(await Account.fetch_review(finished["at"]), {}, "fetch_review: servidor fora")
	OS.set_environment("CASCAPP_PB_URL", url_now)

	# Partida de antes da revisão no servidor: sem a marca `uploaded`.
	var old := finished.duplicate()
	old["at"] = int(finished["at"]) - 1000
	old.erase("uploaded")
	Prefs.record_game(old)
	_check(await Account.upload_review(old), "upload_review: a partida antiga sobe na hora")
	_equals((await Account.fetch_review(old["at"]))["status"], "", "e fica pendente")
	_check(await Account.upload_review(old), "subir de novo não é erro (400 da repetida)")
	# Pendente e sem worker aqui: a espera é cortada pelo `alive`.
	var asked := [0]
	var lines := await Account.server_review(old, func() -> bool:
		asked[0] += 1
		return asked[0] < 2)
	_equals(lines, [], "server_review: cortada pelo alive, nada")
	# O painel fecha durante a espera: o `alive` dele aponta para um objeto liberado.
	# No APK de release, chamá-lo derrubava o app (crash da 1.92).
	var panel := Node.new()
	add_child(panel)
	var panel_alive := panel.is_inside_tree
	# Liberado no fim do quadro, antes de o pedido da espera voltar.
	panel.queue_free()
	_equals(await Account.server_review(old, panel_alive), [],
		"server_review: dono do alive liberado, nada")
	# O editor só registra erro ao chamar o liberado, e a linha acima passaria sem
	# a guarda: quem prova que a chamada não sai é esta.
	_check(not Account._alive(panel_alive), "alive de objeto liberado não é chamado")
	_equals(await Account.server_review({}, func() -> bool: return true), [], "server_review sem partida: nada")
	Prefs.forget_history()

	print("busca no servidor (ServerSearch)")
	# Aqui o PocketBase não tem `/search` (404). A busca cai no motor do aparelho
	# (se houver um no PATH da máquina), e o que se confere é o servidor: recusa
	# não o deixa de lado; falha de rede deixa, por `RETRY_MS`.
	var search := ServerSearch.new()
	_check(search.start(), "com conta, sobe mesmo sem motor local")
	search.search("8/8/8/8/8/8/8/K6k w - - 0 1", 100)
	_equals(search._down_until, 0, "404 do servidor não o deixa de lado")
	OS.set_environment("CASCAPP_PB_URL", "http://127.0.0.1:1")
	search.search("8/8/8/8/8/8/8/K6k w - - 0 1", 100)
	OS.set_environment("CASCAPP_PB_URL", url_now)
	_check(search._down_until > Time.get_ticks_msec(), "servidor fora: fica de lado por um tempo")
	search.quit()

	print("avatar")
	var photo := Image.create(640, 480, false, Image.FORMAT_RGB8)
	photo.fill(Color.ORANGE)
	Account.set_avatar(Avatar.compress(photo.save_jpg_to_buffer()))
	_check(Account.local_avatar() != null, "a foto vale no aparelho na hora")
	_check(await _settled(), "e sobe para a conta")
	var first_file := Account.avatar_file
	_check(not first_file.is_empty(), "que guarda o arquivo (%s)" % first_file)
	var full := await Account._raw(HTTPClient.METHOD_GET, Account.avatar_url(first, first_file).trim_prefix(Account.base_url()), "", PackedByteArray())
	var full_image := Avatar.decode(full["body"])
	_check(full_image != null and full_image.get_size() == Vector2i(Avatar.SIZE, Avatar.SIZE), "a foto volta pelo endereço público")
	var thumb := await Account._raw(HTTPClient.METHOD_GET, Account.avatar_url(first, first_file, "128x128").trim_prefix(Account.base_url()), "", PackedByteArray())
	var thumb_image := Avatar.decode(thumb["body"])
	_check(thumb_image != null and thumb_image.get_width() == 128, "e a miniatura de 128")

	DirAccess.remove_absolute(Account.AVATAR_CACHE)
	Account._local_texture = null
	Account.sign_out()
	_check(await Account.sign_in(), "reinstalado, entra")
	_check(Account.local_avatar() != null, "e baixa a foto da conta")

	var url_before := Account.base_url()
	OS.set_environment("CASCAPP_PB_URL", "http://127.0.0.1:1")
	photo.fill(Color.TEAL)
	Account.set_avatar(Avatar.compress(photo.save_png_to_buffer()))
	_check(not await _settled(), "foto trocada com o servidor fora fica pendente")
	OS.set_environment("CASCAPP_PB_URL", url_before)
	Account.sign_out()
	_check(await Account.sign_in(), "volta a entrar")
	_check(not Prefs.avatar_pending() and Account.avatar_file != first_file, "e a conta alcança a foto nova")
	DirAccess.remove_absolute(Account.AVATAR_CACHE)
	Account._local_texture = null

	print("servidor fora do ar")
	var url := Account.base_url()
	Account.sign_out()
	OS.set_environment("CASCAPP_PB_URL", "http://127.0.0.1:1")
	Account._retry.wait_time = Account.RETRY_FIRST
	_check(not await Account.sign_in(), "não entra, sem travar")
	_check(Account._retry.time_left > 0.0 and Account._retry.time_left <= Account.RETRY_FIRST, "e tenta de novo em poucos segundos")
	_equals(Account._retry.wait_time, Account.RETRY_FIRST * 2.0, "esperando o dobro se falhar outra vez")
	for i in 6:
		await Account.sign_in()
	_equals(Account._retry.wait_time, Account.RETRY_MAX, "até o teto")
	OS.set_environment("CASCAPP_PB_URL", url)
	Account._retry.stop()

	print("conta apagada no painel")
	_check(await Account.sign_in(), "entra de novo")
	await Account._call(HTTPClient.METHOD_DELETE, "/api/collections/users/records/" + first, {})
	Account.sign_out()
	_check(await Account.sign_in(), "a próxima entrada recria a conta do aparelho")
	_check(Account.user_id != first, "com outro id")
	Account._retry.stop()

	Prefs.set_player_name(name_before)
	print("OK — conta." if _failures == 0 else "%d falha(s)." % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


## Troca de aparelho: entra na conta derivada de `seed` (criada na primeira vez).
func _as(seed: String) -> void:
	Account.device_seed = seed
	Account.sign_out()
	await Account.sign_in()


## A rota que só o relay chama, com o segredo dele no cabeçalho.
func _relay_result(game: Dictionary, secret: String) -> Dictionary:
	var http := HTTPRequest.new()
	add_child(http)
	http.request(
		Account.base_url() + "/api/cascapp/chess-result",
		PackedStringArray(["Content-Type: application/json", "X-Cascapp-Relay: " + secret]),
		HTTPClient.METHOD_POST, JSON.stringify(game)
	)
	var result: Array = await http.request_completed
	http.queue_free()
	return {"code": result[1], "data": JSON.parse_string((result[3] as PackedByteArray).get_string_from_utf8())}


## Espera a foto pendente subir; falso se ela não subiu em `Account.TIMEOUT_SECONDS`.
func _settled() -> bool:
	var deadline := Time.get_ticks_msec() + int(Account.TIMEOUT_SECONDS * 1000) + 500
	while Prefs.avatar_pending() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	return not Prefs.avatar_pending()


func _check(condition: bool, label: String) -> void:
	print("  %s %s" % ["ok  " if condition else "FALHOU", label])
	if not condition:
		_failures += 1


func _equals(actual: Variant, expected: Variant, label: String) -> void:
	_check(actual == expected, "%s (esperado %s, obtido %s)" % [label, expected, actual])
