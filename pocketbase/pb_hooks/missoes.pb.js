/// <reference path="../pb_data/types.d.ts" />

// As missões (ver `pb_migrations/1764100000_missoes.js`). O progresso anda no
// `/api/cascapp/reward` (`loja.pb.js`), na mesma transação do prêmio; aqui só se
// lista e se resgata. Regras comuns em `missoes.js`, por `require` no handler.

// O admin salva uma missão: confere o evento e o item do prêmio.
onRecordValidate((e) => {
  const missoes = require(`${__hooks}/missoes.js`)
  const presentes = require(`${__hooks}/presentes.js`)
  const r = e.record
  // Num banco novo, a migration que cria as missões roda com este hook e ainda com
  // o `reward_item` único (`1764100000_missoes.js`).
  const single = r.getString("reward_item")
  const items = single !== "" ? [single] : presentes.parseItems(r.getString("reward_items"))
  const shop = e.app.findAllRecords("shop_items").map((row) => row.getString("item"))
  const problem = presentes.kitProblem(items, shop) || missoes.missionProblem({
    track: r.getString("track"),
    event: r.getString("event"),
    kind: r.getString("kind"),
    game: r.getString("game"),
    target: r.getInt("target"),
    reward_coins: r.getInt("reward_coins"),
    reward_items: presentes.kitItems(items),
  })
  if (problem !== "") {
    throw new BadRequestError(problem)
  }
  e.next()
}, "missions")

// As missões valendo agora para quem pede, com o progresso, e os eventos no ar.
routerAdd("GET", "/api/cascapp/missions", (e) => {
  const loja = require(`${__hooks}/loja.js`)
  const missoes = require(`${__hooks}/missoes.js`)
  const now = Date.now()
  const day = loja.brDay(now)
  const user = e.app.findRecordById("users", e.auth.id)
  const data = missoes.load(e.app)
  const state = loja.jsonOf(user, "missions_state", {})
  const live = missoes.liveMissions(data.missions, data.events, user.id, day, now, state)
  const open = data.events.filter((ev) => live.some((m) => m.eventKey === ev.key))
  return e.json(200, {
    day: day,
    missions: missoes.view(state, live),
    events: open.map((ev) => ({ key: ev.key, name: ev.name, ends: Math.floor(ev.ends / 1000) })),
  })
}, $apis.requireAuth("users"))

// Resgate: `{key}`. 404 para missão que não vale agora, 409 incompleta ou já
// resgatada. Paga as moedas e os itens numa transação e devolve a carteira, mais
// `granted` e `items` (`item`, o primeiro, é para o app até a 1.99.1).
routerAdd("POST", "/api/cascapp/missions/claim", (e) => {
  const loja = require(`${__hooks}/loja.js`)
  const missoes = require(`${__hooks}/missoes.js`)
  const presentes = require(`${__hooks}/presentes.js`)
  const key = String(e.requestInfo().body.key || "")
  const now = Date.now()
  const day = loja.brDay(now)
  let status = 200
  let reply = null
  e.app.runInTransaction((tx) => {
    const user = tx.findRecordById("users", e.auth.id)
    const data = missoes.load(tx)
    const state = loja.jsonOf(user, "missions_state", {})
    const live = missoes.liveMissions(data.missions, data.events, user.id, day, now, state)
    const mission = live.find((m) => m.key === key)
    if (!mission) {
      status = 404
      reply = { message: "Missão fora do ar." }
      return
    }
    if (missoes.claimedOf(state, mission)) {
      status = 409
      reply = { message: "Missão já resgatada." }
      return
    }
    if (missoes.progressOf(state, mission) < mission.target) {
      status = 409
      reply = { message: "Missão incompleta." }
      return
    }
    missoes.slot(state, mission.period).c.push(key)
    user.set("missions_state", missoes.prune(state, data.events, day, now))
    user.set("coins", user.getInt("coins") + mission.reward_coins)
    const owned = loja.jsonOf(user, "owned", [])
    user.set("owned", presentes.withItems(owned, mission.reward_items))
    tx.saveNoValidate(user)
    reply = Object.assign(loja.wallet(user), {
      granted: mission.reward_coins,
      items: mission.reward_items,
      item: mission.reward_items[0] || "",
    })
  })
  return e.json(status, reply)
}, $apis.requireAuth("users"))
