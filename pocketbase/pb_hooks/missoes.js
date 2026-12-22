// Comum às rotas das missões (ver `pb_migrations/1764100000_missoes.js`). Sem
// `.pb.js` no nome: só entra por `require`. As funções puras recebem as missões,
// os eventos e o estado já lidos, e `pocketbase/missoes.test.js` as testa no Node.

const DAILY_COUNT = 3
// Quanto tempo, depois do fim do evento, a missão completa ainda se resgata.
const CLAIM_MS = 7 * 24 * 60 * 60 * 1000
// Os jogos do app: o teto de uma missão de jogos diferentes. O tamanho de
// `loja.GAMES`, conferido em `missoes.test.js`: aqui um `require` não acharia o
// arquivo no Node.
const GAME_COUNT = 11

// FNV-1a de 32 bits: o sorteio diário sai daqui, sem guardar nada.
function hash(text) {
  let h = 0x811c9dc5
  for (let i = 0; i < text.length; i++) {
    h ^= text.charCodeAt(i)
    h = Math.imul(h, 0x01000193) >>> 0
  }
  return h
}

// As diárias da conta no dia: as `DAILY_COUNT` de menor hash. Estável no dia,
// muda no seguinte e é diferente entre contas, sem guardar o sorteio.
// ponytail: ligar ou desligar uma diária no admin pode trocar o sorteio do dia
// de quem já está jogando; o progresso das que ficaram continua.
function dailyPick(pool, userId, day) {
  const score = (m) => hash(userId + "|" + day + "|" + m.key)
  return pool.slice().sort((a, b) => score(a) - score(b) || (a.key < b.key ? -1 : 1)).slice(0, DAILY_COUNT)
}

// As missões valendo agora para a conta, cada uma com o período em que conta
// (`d:<dia>`, `perm` ou `e:<evento>`) e, se for de evento, o evento.
//
// Missão de um jogo desligado (`paused`) sai, e no lugar de uma diária entra a
// próxima do sorteio; as outras não mudam. A que a conta já completou (`state`)
// fica: o prêmio é dela.
//
// Evento em rascunho não vale. O que acabou deixa, por `CLAIM_MS`, só as missões
// completas que faltam resgatar.
function liveMissions(all, events, userId, day, nowMs, state) {
  const eventKey = (m) => (events.find((e) => e.id === m.event) || {}).key
  const periodOf = (m) => (m.track === "daily" ? "d:" + day : m.track === "event" ? "e:" + eventKey(m) : "perm")
  const missions = all.filter((m) => !m.paused || progressOf(state, { key: m.key, period: periodOf(m) }) >= m.target)
  const live = []
  const daily = missions.filter((m) => m.active && m.track === "daily")
  for (const m of dailyPick(daily, userId, day)) {
    live.push(Object.assign({}, m, { period: "d:" + day }))
  }
  for (const m of missions) {
    if (m.active && m.track === "perm") {
      live.push(Object.assign({}, m, { period: "perm" }))
    }
  }
  const open = events.filter((e) => e.published !== false && e.starts <= nowMs && nowMs < e.ends + CLAIM_MS)
  for (const m of missions) {
    const event = open.find((e) => e.id === m.event)
    if (m.active && m.track === "event" && event) {
      const mission = Object.assign({}, m, { period: "e:" + event.key, eventKey: event.key })
      if (nowMs < event.ends || (progressOf(state, mission) >= m.target && !claimedOf(state, mission))) {
        live.push(mission)
      }
    }
  }
  return live
}

function slot(state, period) {
  if (!state[period]) {
    state[period] = { p: {}, c: [], g: [] }
  }
  return state[period]
}

function progressOf(state, m) {
  const s = state[m.period]
  return s && s.p[m.key] ? s.p[m.key] : 0
}

function claimedOf(state, m) {
  const s = state[m.period]
  return Boolean(s && s.c.includes(m.key))
}

// Uma partida terminada avança as missões que casam. Devolve as chaves que
// acabaram de completar. Mexe em `state`.
function advance(state, live, game, result) {
  const done = []
  for (const m of live) {
    const s = slot(state, m.period)
    let n = 0
    if (m.kind === "variety") {
      if (!s.g.includes(game)) {
        s.g.push(game)
      }
      n = s.g.length
    } else {
      if ((m.game && m.game !== game) || (m.kind === "win" && result !== "win")) {
        continue
      }
      n = progressOf(state, m) + 1
    }
    const before = progressOf(state, m)
    s.p[m.key] = Math.min(m.target, n)
    if (before < m.target && s.p[m.key] >= m.target) {
      done.push(m.key)
    }
  }
  return done
}

// Os itens que alguma missão paga agora: são os exclusivos que a loja mostra
// trancados. O de um evento só aparece enquanto ele está no ar.
function onOffer(missions, events, nowMs) {
  const onAir = events.filter((e) => e.published !== false && e.starts <= nowMs && nowMs < e.ends).map((e) => e.id)
  return missions.filter((m) => m.active && (m.track !== "event" || onAir.includes(m.event))).flatMap((m) => m.reward_items)
}

// Tira do estado os períodos que não valem mais (dia passado, evento acabado e
// sem mais resgate).
// Pelo calendário e não pelas missões no ar: com o jogo de um evento desligado o
// evento fica sem missão nenhuma, e o progresso tem de estar lá quando ele voltar.
function prune(state, events, day, nowMs) {
  const open = events.filter((e) => e.starts <= nowMs && nowMs < e.ends + CLAIM_MS).map((e) => "e:" + e.key)
  const keep = {}
  for (const period of ["perm", "d:" + day].concat(open)) {
    if (state[period]) {
      keep[period] = state[period]
    }
  }
  return keep
}

// O que o app vê de cada missão.
function view(state, live) {
  return live.map((m) => ({
    key: m.key,
    track: m.track,
    event: m.eventKey || "",
    kind: m.kind,
    game: m.game,
    target: m.target,
    title: m.title,
    reward_coins: m.reward_coins,
    reward_items: m.reward_items,
    // O app até a 1.99.1 só conhece um item.
    reward_item: m.reward_items[0] || "",
    progress: progressOf(state, m),
    claimed: claimedOf(state, m),
  }))
}

// Missões e eventos lidos do banco, no formato das funções de cima.
function load(app) {
  const off = require(`${__hooks}/jogos.js`).off(app)
  const presentes = require(`${__hooks}/presentes.js`)
  const missions = app.findAllRecords("missions").map((r) => ({
    key: r.getString("key"),
    track: r.getString("track"),
    event: r.getString("event"),
    kind: r.getString("kind"),
    game: r.getString("game"),
    target: r.getInt("target"),
    title: r.getString("title"),
    reward_coins: r.getInt("reward_coins"),
    reward_items: presentes.kitItems(presentes.parseItems(r.getString("reward_items"))),
    active: r.getBool("active"),
    paused: r.getString("game") in off,
  }))
  const events = app.findAllRecords("events").map((r) => ({
    id: r.id,
    key: r.getString("key"),
    name: r.getString("name"),
    published: r.getBool("published"),
    starts: r.getDateTime("starts").unix() * 1000,
    ends: r.getDateTime("ends").unix() * 1000,
  }))
  return { missions, events }
}

// O problema de uma missão salva pelo admin, ou "" se ela está certa. Os ids do
// prêmio são conferidos à parte, com `presentes.kitProblem`.
function missionProblem(m) {
  if ((m.track === "event") !== (m.event !== "")) {
    return "Missão de evento precisa de evento, e só ela."
  }
  if (m.kind === "variety" && (m.game !== "" || m.target > GAME_COUNT)) {
    return "Missão de jogos diferentes não tem jogo, e vai até " + GAME_COUNT + "."
  }
  if (m.reward_coins === 0 && m.reward_items.length === 0) {
    return "A missão precisa pagar moedas ou um item."
  }
  return ""
}

module.exports = { DAILY_COUNT, CLAIM_MS, hash, dailyPick, liveMissions, onOffer, advance, prune, view, progressOf, claimedOf, slot, load, missionProblem }
