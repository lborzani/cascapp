extends Node

## Os presentes contra um PocketBase de verdade (`pocketbase/pb_hooks/presentes.pb.js`):
##
##   CASCAPP_PB_URL=http://127.0.0.1:18091 godot --headless --path . res://tests/gifts_probe.tscn
##
## Várias contas, trocadas pelo `Account` como em `account_probe.gd`: A manda a B,
## C é estranha, e S1..S5 são amigas de B para o teto do presentinho. As regras
## puras estão em `pocketbase/presentes.test.js`.

const USERS := "/api/collections/users/records/"

var _failures := 0
var _seed := ""
## semente → id da conta, e o token e o código de amigo dela.
var _ids := {}
var _tokens := {}
var _codes := {}


func _ready() -> void:
	if Account.base_url().is_empty():
		printerr("defina CASCAPP_PB_URL apontando para um PocketBase de teste")
		get_tree().quit(1)
		return
	# Prêmio que sobrou de outra execução subiria para a conta nova daqui.
	Prefs.forget_rewards()
	while Account._busy:
		await get_tree().process_frame
	_seed = "presentes-%d" % Time.get_ticks_usec()
	for who in ["a", "b", "c"]:
		await _as(who)
	_check(_ids.size() == 3, "três contas novas entram")
	await _befriend("a", "b")
	var a := str(_ids["a"])
	var b := str(_ids["b"])
	var c := str(_ids["c"])

	print("presente de item")
	await _as("a")
	_equals((await _gift(b, "ball_wood"))["code"], 402, "sem saldo (50 < 150): 402")
	for i in 4:
		await _post("/api/cascapp/reward", {"game": "uno", "result": "win"})
	_equals((await _gift(c, "ball_wood"))["code"], 404, "para quem não é amigo: 404")
	_equals((await _gift(a, "ball_wood"))["code"], 404, "para si mesmo: 404")
	_equals((await _gift(b, "title_veteran"))["code"], 404, "exclusivo não se presenteia: 404")
	_equals((await _gift(b, "ball_nada"))["code"], 404, "item que não existe: 404")
	var sent := await _gift(b, "ball_wood")
	_equals(sent["code"], 200, "manda a bola de madeira")
	_equals(sent["data"].get("coins") if sent["data"] is Dictionary else null, 0.0, "e paga os 150")
	_equals((await _gift(b, "ball_wood"))["code"], 409, "o amigo já tem: 409")

	print("caixa de quem recebe")
	await _as("b")
	_check("ball_wood" in (await _record(b)).get("owned", []), "o item já entrou na conta do amigo")
	var inbox := await _inbox()
	_equals(inbox["gifts"].size(), 1, "um presente fechado na caixa")
	var gift: Dictionary = inbox["gifts"][0] if not inbox["gifts"].is_empty() else {}
	_equals(gift.get("item"), "ball_wood", "com o item")
	_equals(gift.get("from", {}).get("id"), a, "e quem mandou")
	await _as("c")
	_equals((await _open(str(gift.get("id", ""))))["code"], 404, "outra conta não abre")
	await _as("b")
	var opened := await _open(str(gift.get("id", "")))
	_equals(opened["code"], 200, "quem recebeu abre")
	_equals(opened["data"].get("item") if opened["data"] is Dictionary else null, "ball_wood", "e vê o que era")
	_equals((await _open(str(gift.get("id", ""))))["code"], 404, "abrir de novo: 404")
	_equals((await _inbox())["gifts"].size(), 0, "e a caixa esvazia")
	_equals((await Account._call(HTTPClient.METHOD_PATCH, USERS + b, {"look": {"ball": "ball_wood"}}))["code"], 200, "e dá para usar")

	print("presentinho do dia")
	await _as("a")
	_equals((await _daily(c))["code"], 404, "para quem não é amigo: 404")
	_equals((await _daily(b))["code"], 200, "manda o presentinho")
	_equals((await _daily(b))["code"], 409, "o segundo do dia para o mesmo amigo: 409")
	_check(b in (await _inbox())["sent_today"], "a caixa de quem mandou diz que já foi hoje")
	await _as("b")
	var before := int((await _record(b)).get("coins", 0))
	var daily: Dictionary = (await _inbox())["gifts"][0]
	_equals(daily.get("coins"), 10.0, "chega fechado, de 10 moedas")
	_equals(int((await _record(b)).get("coins", 0)), before, "e não paga antes de abrir")
	var got := await _open(str(daily.get("id", "")))
	_equals(int(got["data"].get("coins", 0)) if got["data"] is Dictionary else -1, 10, "abrir mostra as 10")
	_equals(int((await _record(b)).get("coins", 0)), before + 10, "e elas entram")

	print("teto de recebidos")
	for i in 4:
		await _befriend("s%d" % i, "b")
		await _as("s%d" % i)
		_equals((await _daily(b))["code"], 200, "presentinho %d de 5 que B recebe hoje" % (i + 2))
	await _befriend("s4", "b")
	await _as("s4")
	_equals((await _daily(b))["code"], 429, "o sexto do dia: 429")

	print("o app não mexe nos presentes")
	_check((await Account._call(HTTPClient.METHOD_GET, "/api/collections/gifts/records", {}))["code"] != 200, "nem lê a coleção")
	_check((await _post("/api/collections/gifts/records", {"from": b, "to": _ids["s4"], "coins": 999, "day": "2026-01-01"}))["code"] != 200, "nem cria presente")

	await _kit(a, b)
	_kit_card()
	await _app_side(a, b)
	await _avatar_gift(a, b)
	print("%s — %d falha(s)" % ["OK" if _failures == 0 else "FALHOU", _failures])
	get_tree().quit(1 if _failures > 0 else 0)


## O kit criado no painel admin (`items` e `message`): vários itens de uma vez,
## entregues ao abrir. Precisa de `CASCAPP_PB_SUPERUSER=email:senha`; sem ele,
## pula com aviso. Usa os exclusivos de missão, que estão em `shop_items`.
func _kit(a: String, b: String) -> void:
	print("kit do admin")
	var admin: RefCounted = preload("res://tests/pb_admin.gd").new(self)
	if not await admin.sign_in():
		print("  (pulado: sem CASCAPP_PB_SUPERUSER)")
		return
	var rows := "/api/collections/gifts/records"
	var kit := {"from": a, "to": b, "day": "2026-11-24", "items": ["title_veteran", "title_champion"], "message": "Valeu por testar!"}
	_equals((await admin.call_api(HTTPClient.METHOD_POST, rows, kit.merged({"items": ["title_veteran", "title_nada"]}, true)))["code"], 400, "item fora do catálogo: 400")
	_equals((await admin.call_api(HTTPClient.METHOD_POST, rows, kit.merged({"items": "title_veteran"}, true)))["code"], 400, "items que não é lista: 400")
	_equals((await admin.call_api(HTTPClient.METHOD_POST, rows, kit))["code"], 200, "o admin cria o kit")

	await _as("b")
	_check("title_veteran" not in (await _record(b)).get("owned", []), "o kit não entrega nada antes de abrir")
	var boxes: Array = (await _inbox())["gifts"].filter(func(g: Dictionary) -> bool: return not (g.get("items", []) as Array).is_empty())
	_equals(boxes.size(), 1, "o kit chega fechado na caixa")
	var box: Dictionary = boxes[0] if not boxes.is_empty() else {}
	_equals(box.get("items"), ["title_veteran", "title_champion"], "com os itens")
	_equals(box.get("message"), "Valeu por testar!", "e o bilhete")
	var opened := await _open(str(box.get("id", "")))
	_equals(opened["code"], 200, "abre")
	var data: Dictionary = opened["data"] if opened["data"] is Dictionary else {}
	_equals(data.get("items"), ["title_veteran", "title_champion"], "e vê os itens")
	_equals(data.get("message"), "Valeu por testar!", "e o bilhete")
	var owned: Array = (await _record(b)).get("owned", [])
	_check("title_veteran" in owned and "title_champion" in owned, "os dois entram na conta")
	_equals((await _open(str(box.get("id", ""))))["code"], 404, "abrir de novo: 404")

	await admin.call_api(HTTPClient.METHOD_POST, rows, kit.merged({"items": ["title_veteran", "title_explorer"], "message": ""}, true))
	var again: Array = (await _inbox())["gifts"].filter(func(g: Dictionary) -> bool: return not (g.get("items", []) as Array).is_empty())
	await _open(str(again[0].get("id", "")) if not again.is_empty() else "")
	owned = (await _record(b)).get("owned", [])
	_equals(owned.count("title_veteran"), 1, "item repetido num segundo kit não duplica")
	_check("title_explorer" in owned, "e o novo entra")
	_equals((await Account._call(HTTPClient.METHOD_PATCH, USERS + b, {"look": {"title": "title_champion"}}))["code"], 200, "e o exclusivo do kit se usa")
	Account.look = {}
	_check(await Account.equip_all({"title": "title_explorer", "ball": "ball_wood"}), "usar tudo grava vários encaixes de uma vez")
	_equals((await _record(b)).get("look"), {"title": "title_explorer", "ball": "ball_wood"}, "e a conta guarda os dois")

	print("testador")
	_check((await Account._call(HTTPClient.METHOD_PATCH, USERS + b, {"tester": true}))["code"] != 200, "a conta não se marca testadora sozinha")
	_equals((await _record(b)).get("tester"), false, "e continua sem a marca")
	_equals((await admin.call_api(HTTPClient.METHOD_PATCH, "/api/collections/users/records/" + b, {"tester": true}))["code"], 200, "o admin marca testador")
	var testers: Array = (await _inbox())["gifts"].filter(func(g: Dictionary) -> bool: return (g.get("items", []) as Array).has("frame_pioneer"))
	_equals(testers.size(), 1, "o kit de testador chega sozinho")
	var tester_gift: Dictionary = testers[0] if not testers.is_empty() else {}
	_equals((tester_gift.get("items", []) as Array).size(), 12, "com os doze itens (o Kart Pioneiro é o 12º)")
	_equals(GiftsPanel.sender_text(tester_gift), "Do cascapp", "do cascapp, sem remetente")
	_check(not str(tester_gift.get("message", "")).is_empty(), "e com o bilhete")
	await admin.call_api(HTTPClient.METHOD_PATCH, "/api/collections/users/records/" + b, {"tester": false})
	await admin.call_api(HTTPClient.METHOD_PATCH, "/api/collections/users/records/" + b, {"tester": true})
	testers = (await _inbox())["gifts"].filter(func(g: Dictionary) -> bool: return (g.get("items", []) as Array).has("frame_pioneer"))
	_equals(testers.size(), 1, "desligar e ligar de novo não manda outro")
	_equals((await _open(str(tester_gift.get("id", ""))))["code"], 200, "abre")
	var tester_owned: Array = (await _record(b)).get("owned", [])
	_check("cue_pioneer" in tester_owned, "e os itens de testador entram na conta")
	_check("board_pioneer" in tester_owned, "inclusive o tabuleiro Pioneiro")
	_check("kart_pioneer" in tester_owned, "e o kart Pioneiro")


## Um item do avatar se presenteia como os outros: A manda os óculos, B ganha e
## usa. O saldo de A vem do admin (pula sem `CASCAPP_PB_SUPERUSER`).
func _avatar_gift(a: String, b: String) -> void:
	print("presente do avatar")
	var admin: RefCounted = preload("res://tests/pb_admin.gd").new(self)
	if not await admin.sign_in():
		print("  (pulado: sem CASCAPP_PB_SUPERUSER)")
		return
	await admin.call_api(HTTPClient.METHOD_PATCH, USERS + a, {"coins": 150})
	await _as("a")
	_equals((await _gift(b, "face_glasses"))["code"], 200, "manda os óculos (150)")
	_check("face_glasses" in (await _record(b)).get("owned", []), "e eles entram na conta do amigo")
	_equals(GiftsPanel.wearable({"item": "face_glasses"}), {Cosmetics.FACE: "face_glasses"}, "o painel sabe o encaixe deles")
	await _as("b")
	_equals((await Account._call(HTTPClient.METHOD_PATCH, USERS + b, {"look": {Cosmetics.FACE: "face_glasses"}}))["code"], 200, "e B usa")


## O kit no painel, sem servidor: o texto, o que dá para usar e o cartão aberto.
func _kit_card() -> void:
	print("kit no painel")
	var saved_look := Account.look
	Account.look = {"title": "title_pioneer"}
	var kit := {"from": {"name": "Borzani"}, "item": "", "coins": 0, "items": ["frame_pioneer", "title_pioneer", "item_nada"], "message": "Valeu!"}
	_equals(GiftsPanel.contents_text(kit), "Kit com 3 itens", "o kit em palavras")
	_equals(GiftsPanel.sender_text({"from": {"id": "x", "name": "Ana"}}), "De Ana", "presente de amigo diz quem mandou")
	_equals(GiftsPanel.contents_text({"items": ["frame_pioneer"]}), "Moldura Pioneiro", "kit de um item diz qual")
	_equals(GiftsPanel.wearable(kit), {"frame": "frame_pioneer"}, "usar tudo leva o que não está em uso e o app conhece")
	_equals(GiftsPanel.wearable({"item": "ball_wood"}), {"ball": "ball_wood"}, "e o presente de um item, como antes")
	_check(GiftsPanel.has_items(kit) and GiftsPanel.has_items({"item": "ball_wood"}) and not GiftsPanel.has_items({"coins": 10}), "kit e item são presente; moedas, presentinho")
	var gifts_panel := GiftsPanel.new()
	var kit_card := gifts_panel._card(kit, true)
	var kit_texts := kit_card.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)
	_check("“Valeu!”" in kit_texts and "· Moldura Pioneiro" in kit_texts and "· Título Testador Fundador" in kit_texts, "o cartão aberto mostra o bilhete e os itens")
	var kit_buttons := kit_card.find_children("*", "Button", true, false).map(func(b: Button) -> String: return b.text)
	_equals(kit_buttons, ["Usar"], "um só por usar: o botão diz Usar")
	Account.look = {}
	kit_card.free()
	kit_card = gifts_panel._card(kit, true)
	_equals(kit_card.find_children("*", "Button", true, false).map(func(b: Button) -> String: return b.text), ["Usar tudo"], "vários por usar: Usar tudo")
	kit_card.free()
	gifts_panel.free()
	Account.look = saved_look


## O lado do app: `Account` e o `GiftsPanel`. A já mandou o presentinho de hoje
## para B; aqui A manda um item pela conta do app e B abre pelo painel.
func _app_side(a: String, b: String) -> void:
	print("presentes no app")
	await _as("a")
	_check(await Account.fetch_gifts(), "a caixa chega")
	_check(b in Account.gifts_sent_today, "e sabe que o presentinho de hoje já foi")
	_equals(Account.gift_daily_coins, 10, "e quanto ele vale")
	_equals(await Account.send_daily_gift(b), 409, "mandar de novo pelo app: 409")
	for i in 6:
		await _post("/api/cascapp/reward", {"game": "pool", "result": "win"})
	await Account.fetch_prices()
	# 6 vitórias de 25 = 150, a capa Feltro.
	_equals(await Account.send_gift(b, "banner_felt"), 200, "manda a capa pelo app")
	_equals(Account.coins, int((await _record(a)).get("coins", -1)), "e o saldo do app segue o do servidor")

	await _as("b")
	_check(await Account.fetch_gifts(), "B busca a caixa")
	# Os presentinhos do teto, acima, ainda estão fechados.
	_equals(Account.gifts.size(), 5, "com a capa e os quatro presentinhos fechados")
	var items := Account.gifts.filter(func(g: Dictionary) -> bool: return g.get("item") != "")
	var gift: Dictionary = items[0] if not items.is_empty() else {}
	_equals(GiftsPanel.contents_text(gift), "Capa Feltro", "o texto do que veio")
	_equals(GiftsPanel.contents_text({"item": "", "coins": 10}), "10 moedas", "e do presentinho")

	print("painel")
	var panel := GiftsPanel.new()
	add_child(panel)
	await get_tree().process_frame
	_equals(panel._rows.get_child_count(), 5, "um cartão por presente fechado")
	# `_as` só troca o token; no app, a carteira já chegou na entrada.
	Account._wallet_at = ""
	Account._take_wallet(await _record(b))
	_check(Account.coins > 0, "B tem saldo antes de abrir (%d)" % Account.coins)
	await panel._open(gift, GiftsPanel.GiftBox.new())
	_equals(Account.coins, int((await _record(b)).get("coins", -1)), "presente sem moedas não mexe no saldo da tela")
	_equals(Account.gifts.size(), 4, "abrir tira da caixa")
	_check(panel._revealed.has(str(gift.get("id", ""))), "e o cartão fica revelado na tela")
	_equals(panel._rows.get_child_count(), 5, "aberto continua na tela, revelado")
	_check(Account.owns("banner_felt"), "a capa é de B")
	var coins := Account.coins
	await panel._open(Account.gifts[0], GiftsPanel.GiftBox.new())
	_equals(Account.coins, coins + 10, "abrir um presentinho soma as moedas no app")
	_equals(Account.coins, int((await _record(b)).get("coins", -1)), "e bate com o servidor")
	panel.close()


## Entra como a conta `who`: cria e entra na primeira vez; depois só troca o
## token, porque o servidor limita as entradas por minuto (`1760600000_limites.js`).
func _as(who: String) -> void:
	if _tokens.has(who):
		Account._set_token(_tokens[who], _ids[who])
		Account.friend_code = _codes[who]
		return
	Account.device_seed = "%s-%s" % [_seed, who]
	Account.sign_out()
	# Na CI os probes anteriores já gastaram parte do limite do minuto: espera a
	# janela andar em vez de falhar.
	for attempt in 8:
		if await Account.sign_in():
			break
		await get_tree().create_timer(10.0).timeout
	_ids[who] = Account.user_id
	_tokens[who] = Account.token
	_codes[who] = Account.friend_code


## `x` pede e `y` aceita.
func _befriend(x: String, y: String) -> void:
	await _as(y)
	var code := Account.friend_code
	await _as(x)
	await Account.add_friend(code)
	await _as(y)
	var requests: Variant = await Account.friend_requests()
	for request: Dictionary in (requests["incoming"] if requests is Dictionary else []):
		await Account.accept_request(str(request["id"]))


func _gift(to: String, item: String) -> Dictionary:
	return await _post("/api/cascapp/gifts", {"to": to, "item": item})


func _daily(to: String) -> Dictionary:
	return await _post("/api/cascapp/gifts/daily", {"to": to})


func _open(id: String) -> Dictionary:
	return await _post("/api/cascapp/gifts/%s/open" % id, {})


func _inbox() -> Dictionary:
	var reply := await Account._call(HTTPClient.METHOD_GET, "/api/cascapp/gifts", {})
	return reply["data"] if reply["data"] is Dictionary else {"gifts": [], "sent_today": []}


func _record(id: String) -> Dictionary:
	var reply := await Account._call(HTTPClient.METHOD_GET, USERS + id, {})
	return reply["data"] if reply["data"] is Dictionary else {}


func _post(path: String, body: Dictionary) -> Dictionary:
	return await Account._call(HTTPClient.METHOD_POST, path, body)


func _check(condition: bool, label: String) -> void:
	print("  %s %s" % ["ok  " if condition else "FALHOU", label])
	if not condition:
		_failures += 1


func _equals(actual: Variant, expected: Variant, label: String) -> void:
	_check(actual == expected, "%s (esperado %s, obtido %s)" % [label, expected, actual])
