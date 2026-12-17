// Comum aos eventos (ver `pb_migrations/1765800000_eventos.js`). Sem `.pb.js` no
// nome: só entra por `require`. As funções puras têm teste no Node
// (`pocketbase/eventos.test.js`).

const NAME_MAX = 60
const NOTICE_MAX = 160
const MISSIONS_MAX = 30
const KINDS = ["play", "win", "variety"]

// "Natal no Rolê" em 20/12/2026 → "natal_no_role_202612". É a chave do progresso
// de cada conta (`e:<chave>`), então nunca muda depois de criada.
function keyFor(name, startsMs) {
  const slug = name.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase()
    .replace(/[^a-z0-9]+/g, "_").replace(/^_+|_+$/g, "").slice(0, 20).replace(/_+$/, "")
  return (slug || "evento") + "_" + new Date(startsMs).toISOString().slice(0, 7).replace("-", "")
}

const text = (value, max) => (typeof value === "string" ? value.trim().slice(0, max) : "")
const whole = (value) => (Number.isFinite(value) ? Math.floor(value) : 0)

// O pedido do painel, limpo. Os horários vêm em milissegundos (UTC).
function clean(body) {
  const missions = Array.isArray(body.missions) ? body.missions : []
  return {
    id: text(body.id, 40),
    name: text(body.name, NAME_MAX),
    starts: whole(body.starts),
    ends: whole(body.ends),
    notice: text(body.notice, NOTICE_MAX),
    published: body.published === true,
    missions: missions.filter((m) => m && typeof m === "object").map((m) => ({
      id: text(m.id, 40),
      kind: text(m.kind, 20),
      game: text(m.game, 20),
      target: whole(m.target),
      title: text(m.title, 80),
      reward_coins: whole(m.reward_coins),
      reward_items: Array.isArray(m.reward_items) ? m.reward_items : [],
    })),
  }
}

// O problema do evento, ou "" se está certo. As missões passam ainda por
// `missoes.missionProblem`, no hook da coleção.
function problem(event) {
  if (event.name === "") return "O evento precisa de um nome."
  if (event.starts <= 0 || event.ends <= 0) return "O evento precisa de início e fim."
  if (event.ends <= event.starts) return "O evento precisa terminar depois de começar."
  if (event.missions.length > MISSIONS_MAX) return "São no máximo " + MISSIONS_MAX + " missões."
  if (event.published && event.missions.length === 0) return "Para publicar, o evento precisa de uma missão."
  for (let i = 0; i < event.missions.length; i++) {
    const m = event.missions[i]
    if (!KINDS.includes(m.kind)) return `Missão ${i + 1}: falta dizer o que fazer.`
    if (m.target < 1) return `Missão ${i + 1}: a quantidade precisa ser 1 ou mais.`
    if (m.reward_coins < 0) return `Missão ${i + 1}: as moedas não podem ser negativas.`
    if (m.reward_coins === 0 && m.reward_items.length === 0) return `Missão ${i + 1}: escolha um item ou moedas para o prêmio.`
  }
  return ""
}

// Está na hora de avisar: publicado, dentro da janela, com aviso, e ainda não saiu.
function noticeDue(event, nowMs) {
  return event.published && event.notice !== "" && !(event.notified > 0) && event.starts <= nowMs && nowMs < event.ends
}

// Grava o evento e as missões dele de uma vez, dentro de uma transação de quem
// chama: ou entra tudo, ou nada. Missão que não veio no pedido sai. Devolve o id.
function save(tx, event, nowMs) {
  let row
  if (event.id) {
    row = tx.findRecordById("events", event.id)
  } else {
    row = new Record(tx.findCollectionByNameOrId("events"))
    const base = keyFor(event.name, event.starts)
    const taken = tx.findAllRecords("events").map((r) => r.getString("key"))
    let key = base
    for (let n = 2; taken.includes(key); n++) key = base + "_" + n
    row.set("key", key)
  }
  row.set("name", event.name)
  row.set("starts", new Date(event.starts).toISOString())
  row.set("ends", new Date(event.ends).toISOString())
  row.set("notice", event.notice)
  row.set("published", event.published)
  // Adiado para o futuro, o evento vai começar de novo, e avisa de novo.
  if (event.starts > nowMs) row.set("notified", "")
  tx.save(row)

  const old = tx.findRecordsByFilter("missions", "event = {:id}", "", 0, 0, { id: row.id })
  const keep = event.missions.map((m) => m.id)
  for (const mission of old) {
    if (!keep.includes(mission.id)) tx.delete(mission)
  }
  for (const m of event.missions) {
    let mission
    if (m.id) {
      mission = old.find((r) => r.id === m.id)
      if (!mission) throw new BadRequestError("Uma das missões não é mais deste evento. Recarregue a página.")
    } else {
      mission = new Record(tx.findCollectionByNameOrId("missions"))
      mission.set("key", row.getString("key") + "_" + $security.randomStringWithAlphabet(6, "abcdefghijklmnopqrstuvwxyz0123456789"))
      mission.set("track", "event")
      mission.set("event", row.id)
      mission.set("active", true)
    }
    for (const field of ["kind", "game", "target", "title", "reward_coins", "reward_items"]) mission.set(field, m[field])
    tx.save(mission)
  }
  return row.id
}

// Manda o aviso dos eventos que começaram, a cada minuto (`eventos.pb.js`). Marca
// antes de mandar: se o servidor cair no meio, é melhor alguém ficar sem aviso do
// que todo mundo receber duas vezes.
function announce(app, nowMs) {
  const conversa = require(`${__hooks}/conversa.js`)
  for (const row of app.findRecordsByFilter("events", "published = true && notice != '' && notified = ''", "", 0, 0)) {
    const event = {
      published: true,
      notice: row.getString("notice"),
      notified: 0,
      starts: row.getDateTime("starts").unix() * 1000,
      ends: row.getDateTime("ends").unix() * 1000,
    }
    if (!noticeDue(event, nowMs)) continue
    row.set("notified", new Date(nowMs).toISOString())
    app.save(row)
    conversa.broadcast(app, row.getString("name"), event.notice)
  }
}

module.exports = { keyFor, clean, problem, noticeDue, save, announce }
