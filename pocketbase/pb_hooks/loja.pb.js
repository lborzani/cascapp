/// <reference path="../pb_data/types.d.ts" />

// A loja e as moedas (ver `pb_migrations/1763300000_loja.js`). Cada handler
// roda num contexto isolado: o que é comum mora em `loja.js` e entra por
// `require` dentro do handler, não no topo deste arquivo.
//
// As rotas que mexem no saldo devolvem a carteira inteira, `{coins, owned,
// look}`, mais `granted` (moedas ganhas no pedido) quando é o caso. Leitura e
// escrita do saldo andam numa transação só, para dois pedidos ao mesmo tempo
// não pagarem nem gastarem duas vezes.

// Conta nova nasce sem moedas e sem itens, por cima do que vier no corpo: a
// criação é aberta, e sem isto uma conta nasceria rica.
onRecordCreate((e) => {
  e.record.set("coins", 0)
  e.record.set("owned", [])
  e.record.set("look", {})
  e.record.set("daily_day", "")
  e.record.set("earned_day", "")
  e.record.set("earned_today", 0)
  e.record.set("reward_keys", [])
  e.record.set("kart_cups", 0)
  e.next()
}, "users")

// Toda gravação da conta escreve só os campos que mudou. O padrão do PocketBase
// é regravar a linha inteira: um PATCH do nome, ou o `/online`, que leu a conta
// antes de um prêmio e gravou depois dele, devolvia o saldo, o `earned_today` e o
// `missions_state` antigos, e o teto do dia e o resgate valiam de novo.
onRecordUpdate((e) => {
  e.record.ignoreUnchangedFields(true)
  e.next()
}, "users")

// O app equipa pelo update normal da conta; aqui só se confere que todo item
// pago do visual foi comprado. O painel admin (superusuário) passa direto: ele
// reenvia o registro inteiro, e conta antiga tem `look` nulo, que a conferência
// recusaria ("Visual inválido") ao marcar `tester`, por exemplo.
onRecordUpdateRequest((e) => {
  const loja = require(`${__hooks}/loja.js`)
  if (e.requestInfo().body.look !== undefined && !e.hasSuperuserAuth()) {
    // O corpo traz o campo JSON em bytes crus; o registro já tem ele carregado.
    const look = loja.jsonOf(e.record, "look", null)
    const stored = e.app.findRecordById("users", e.record.id)
    const problem = loja.lookProblem(look, loja.jsonOf(stored, "owned", []), loja.loadCatalog(e.app).paid)
    if (problem === null) {
      throw new BadRequestError("Visual inválido.")
    }
    if (problem !== "") {
      throw new ForbiddenError("Item não comprado: " + problem)
    }
  }
  e.next()
}, "users")

// Os preços do que está à venda (`items`), o bônus diário e o prêmio por
// partida. Aberta: não diz nada de ninguém. Exclusivos e inativos ficam fora de
// `items`; `paid` lista todo item que só se equipa tendo, e `exclusive` os que
// só saem por missão.
routerAdd("GET", "/api/cascapp/shop", (e) => {
  const loja = require(`${__hooks}/loja.js`)
  const missoes = require(`${__hooks}/missoes.js`)
  const catalog = loja.loadCatalog(e.app)
  const data = missoes.load(e.app)
  const onOffer = missoes.onOffer(data.missions, data.events, Date.now())
  return e.json(200, {
    items: catalog.prices,
    paid: catalog.paid,
    exclusive: catalog.exclusive.filter((item) => onOffer.includes(item)),
    daily: loja.DAILY,
    rewards: loja.REWARDS,
    reward_cap: loja.REWARD_CAP,
  })
})

// O bônus do dia, uma vez por dia de Brasília. Pedir de novo no mesmo dia
// devolve a carteira com `granted` 0.
routerAdd("POST", "/api/cascapp/daily", (e) => {
  const loja = require(`${__hooks}/loja.js`)
  const today = loja.brDay(Date.now())
  let reply = null
  e.app.runInTransaction((tx) => {
    const user = tx.findRecordById("users", e.auth.id)
    let granted = 0
    if (user.getString("daily_day") !== today) {
      granted = loja.DAILY
      user.set("coins", user.getInt("coins") + granted)
      user.set("daily_day", today)
      tx.saveNoValidate(user)
    }
    reply = Object.assign(loja.wallet(user), { granted: granted })
  })
  return e.json(200, reply)
}, $apis.requireAuth("users"))

// Uma partida terminada: `{game, result: "win"|"draw"|"loss", key}`. A `key` é a
// partida no aparelho: a mesma de novo é o app repetindo um pedido cuja resposta se
// perdeu, e volta a carteira com `granted` 0. App antigo não a manda. Paga dentro do
// teto do dia; acima dele, `granted` 0. Também avança as missões
// (`missoes.pb.js`), com ou sem teto, e devolve em `missions_done` as que
// acabaram de completar.
//
// O campeonato de kart manda mais um pedido no fim, com `result` "cup1", "cup2" ou
// "cup3": é o bônus do pódio, não é uma partida para as missões e só vale com `key`,
// que a taça do 1º não pode contar duas vezes.
routerAdd("POST", "/api/cascapp/reward", (e) => {
  const loja = require(`${__hooks}/loja.js`)
  const missoes = require(`${__hooks}/missoes.js`)
  const body = e.requestInfo().body
  const now = Date.now()
  const today = loja.brDay(now)
  let reply = null
  e.app.runInTransaction((tx) => {
    const user = tx.findRecordById("users", e.auth.id)
    const key = String(body.key || "").slice(0, 80)
    const keys = loja.jsonOf(user, "reward_keys", [])
    if (key && keys.includes(key)) {
      reply = Object.assign(loja.wallet(user), { granted: 0, missions_done: [] })
      return
    }
    const earned = user.getString("earned_day") === today ? user.getInt("earned_today") : 0
    const result = String(body.result || "")
    const cup = loja.isCup(result)
    const granted = loja.rewardFor(String(body.game || ""), result, earned)
    if (granted === null || (cup && !key)) {
      return
    }
    user.set("coins", user.getInt("coins") + granted)
    user.set("earned_day", today)
    user.set("earned_today", earned + granted)
    if (key) {
      user.set("reward_keys", keys.concat(key).slice(-loja.REWARD_KEYS))
    }
    let done = []
    if (cup) {
      user.set("kart_cups", user.getInt("kart_cups") + (result === "cup1" ? 1 : 0))
    } else {
      const data = missoes.load(tx)
      const state = loja.jsonOf(user, "missions_state", {})
      const live = missoes.liveMissions(data.missions, data.events, user.id, today, now, state)
      done = missoes.advance(state, live, String(body.game), result)
      user.set("missions_state", missoes.prune(state, data.events, today, now))
    }
    tx.saveNoValidate(user)
    reply = Object.assign(loja.wallet(user), { granted: granted, missions_done: done })
  })
  if (reply === null) {
    return e.json(400, { message: "Partida inválida." })
  }
  return e.json(200, reply)
}, $apis.requireAuth("users"))

// Compra: `{item}`. O preço é o do catálogo, nunca o do app. Exclusivo ou
// inativo não está à venda: 404, como item que não existe.
routerAdd("POST", "/api/cascapp/buy", (e) => {
  const loja = require(`${__hooks}/loja.js`)
  const item = String(e.requestInfo().body.item || "")
  const price = loja.loadCatalog(e.app).prices[item]
  if (price === undefined) {
    return e.json(404, { message: "Item inexistente." })
  }
  let status = 200
  let reply = null
  e.app.runInTransaction((tx) => {
    const user = tx.findRecordById("users", e.auth.id)
    const owned = loja.jsonOf(user, "owned", [])
    if (owned.includes(item)) {
      status = 409
      reply = { message: "Item já comprado." }
      return
    }
    if (user.getInt("coins") < price) {
      status = 402
      reply = { message: "Moedas insuficientes." }
      return
    }
    owned.push(item)
    user.set("coins", user.getInt("coins") - price)
    user.set("owned", owned)
    tx.saveNoValidate(user)
    reply = loja.wallet(user)
  })
  return e.json(status, reply)
}, $apis.requireAuth("users"))
