// As regras puras das missões (`pb_hooks/missoes.js`), sem PocketBase:
//
//   node --test pocketbase/missoes.test.js
//
// Rotas, transação e o admin ficam no `tests/missions_probe.gd`.
const test = require("node:test")
const assert = require("node:assert")
const missoes = require("./pb_hooks/missoes.js")
const { GAMES } = require("./pb_hooks/loja.js")

const m = (key, track, kind, extra) =>
  Object.assign({ key, track, kind, game: "", target: 2, title: "", reward_coins: 10, reward_items: [], active: true, event: "" }, extra)

const POOL = ["a", "b", "c", "d", "e", "f", "g", "h"].map((k) => m("d_" + k, "daily", "play"))

test("sorteio diário: estável no dia, muda no outro, difere entre contas", () => {
  const keys = (user, day) => missoes.dailyPick(POOL, user, day).map((x) => x.key)
  assert.strictEqual(keys("u1", "2026-11-24").length, missoes.DAILY_COUNT)
  assert.deepStrictEqual(keys("u1", "2026-11-24"), keys("u1", "2026-11-24"))
  const days = new Set(["2026-11-24", "2026-11-25", "2026-11-26", "2026-11-27"].map((d) => keys("u1", d).join()))
  assert.ok(days.size > 1, "dias diferentes sorteiam diferente")
  const users = new Set(["u1", "u2", "u3", "u4"].map((u) => keys(u, "2026-11-24").join()))
  assert.ok(users.size > 1, "contas diferentes sorteiam diferente")
})

test("missões valendo: diárias, conquistas e evento só na janela", () => {
  const event = { id: "ev1", key: "natal", name: "Natal", starts: 1000, ends: 2000 }
  const all = POOL.concat([m("p_x", "perm", "win"), m("e_x", "event", "play", { event: "ev1" }), m("p_off", "perm", "play", { active: false })])
  const during = missoes.liveMissions(all, [event], "u1", "2026-11-24", 1500, {})
  assert.strictEqual(during.filter((x) => x.track === "daily").length, 3)
  assert.ok(during.every((x) => x.track !== "daily" || x.period === "d:2026-11-24"))
  assert.deepStrictEqual(during.filter((x) => x.track === "perm").map((x) => x.key), ["p_x"])
  const ev = during.find((x) => x.key === "e_x")
  assert.strictEqual(ev.period, "e:natal")
  assert.strictEqual(ev.eventKey, "natal")
  assert.ok(!missoes.liveMissions(all, [event], "u1", "2026-11-24", 999, {}).some((x) => x.key === "e_x"), "antes da janela")
  assert.ok(!missoes.liveMissions(all, [event], "u1", "2026-11-24", 2000, {}).some((x) => x.key === "e_x"), "no fim da janela")
})

test("progresso: jogar, vencer, jogo certo e jogos variados", () => {
  const live = [
    Object.assign(m("play", "perm", "play"), { period: "perm" }),
    Object.assign(m("win", "perm", "win"), { period: "perm" }),
    Object.assign(m("uno", "perm", "play", { game: "uno" }), { period: "perm" }),
    Object.assign(m("variety", "perm", "variety", { target: 3 }), { period: "perm" }),
  ]
  const state = {}
  assert.deepStrictEqual(missoes.advance(state, live, "chess", "loss"), [])
  const p = (key) => missoes.progressOf(state, live.find((x) => x.key === key))
  assert.deepStrictEqual([p("play"), p("win"), p("uno"), p("variety")], [1, 0, 0, 1])
  assert.deepStrictEqual(missoes.advance(state, live, "uno", "win"), ["play"])
  assert.deepStrictEqual([p("play"), p("win"), p("uno"), p("variety")], [2, 1, 1, 2])
  assert.deepStrictEqual(missoes.advance(state, live, "uno", "win"), ["win", "uno"])
  assert.strictEqual(p("variety"), 2, "o mesmo jogo não conta duas vezes")
  assert.deepStrictEqual(missoes.advance(state, live, "pool", "draw"), ["variety"])
  assert.deepStrictEqual(missoes.advance(state, live, "uno", "win"), [], "completa uma vez só")
  assert.strictEqual(p("play"), 2, "e não passa do alvo")
})

test("poda: tira dia passado e evento acabado, mantém conquistas", () => {
  const now = missoes.CLAIM_MS + 1500
  const events = [{ key: "natal", starts: 1000, ends: 2000 }, { key: "pascoa", starts: 0, ends: 1000 }]
  const state = { "d:2026-11-24": { p: {}, c: [], g: [] }, "d:2026-11-25": { p: { a: 1 }, c: [], g: [] }, "e:natal": { p: { n: 1 } }, "e:pascoa": { p: {} }, perm: { p: { x: 9 }, c: [], g: [] } }
  assert.deepStrictEqual(Object.keys(missoes.prune(state, events, "2026-11-25", now)).sort(), ["d:2026-11-25", "e:natal", "perm"])
})

test("evento: rascunho não vale, e o que acabou deixa só resgatar", () => {
  const event = { id: "ev1", key: "natal", published: true, starts: 1000, ends: 2000 }
  const all = [m("e_x", "event", "play", { event: "ev1", reward_items: ["hat_santa"] })]
  const keys = (ev, now, state) => missoes.liveMissions(all, [ev], "u1", "2026-12-24", now, state).map((x) => x.key)
  const done = { "e:natal": { p: { e_x: 2 }, c: [], g: [] } }
  assert.deepStrictEqual(keys(event, 1500, {}), ["e_x"])
  assert.deepStrictEqual(keys({ ...event, published: false }, 1500, done), [], "rascunho")
  assert.deepStrictEqual(keys(event, 2000, done), ["e_x"], "completa, ainda se resgata")
  assert.deepStrictEqual(keys(event, 2000, { "e:natal": { p: { e_x: 1 }, c: [], g: [] } }), [], "pela metade, não")
  assert.deepStrictEqual(keys(event, 2000, { "e:natal": { p: { e_x: 2 }, c: ["e_x"], g: [] } }), [], "já resgatada, sai")
  assert.deepStrictEqual(keys(event, 2000 + missoes.CLAIM_MS, done), [], "passado o prazo, acabou")
  all.push(m("e_y", "event", "play", { event: "ev1", reward_items: ["a", "b"] }))
  const offer = (ev, now) => missoes.onOffer(all.concat([m("p", "perm", "play", { reward_items: ["title_x"] })]), [ev], now)
  assert.deepStrictEqual(offer(event, 1500), ["hat_santa", "a", "b", "title_x"], "a loja mostra no ar")
  assert.deepStrictEqual(offer(event, 2000), ["title_x"], "e tira quando acaba")
  assert.deepStrictEqual(offer({ ...event, published: false }, 1500), ["title_x"])
})

test("jogo desligado: a missão sai, as outras ficam, e a completa não se perde", () => {
  const day = "2026-11-24"
  const live = (pool, state) => missoes.liveMissions(pool, [], "u1", day, 1500, state).map((x) => x.key)
  const drawn = live(POOL, {})
  const paused = POOL.map((x) => (x.key === drawn[0] ? { ...x, paused: true } : x))
  const after = live(paused, {})
  assert.strictEqual(after.length, missoes.DAILY_COUNT, "entra outra no lugar")
  assert.deepStrictEqual(after.slice(0, 2), drawn.slice(1), "as outras continuam")
  const half = { ["d:" + day]: { p: { [drawn[0]]: 1 }, c: [], g: [] } }
  assert.ok(!live(paused, half).includes(drawn[0]), "pela metade, sai")
  const done = { ["d:" + day]: { p: { [drawn[0]]: 2 }, c: [], g: [] } }
  assert.deepStrictEqual(live(paused, done), drawn, "completa, fica para resgatar")
  assert.deepStrictEqual(live([m("p", "perm", "play", { paused: true })], {}), [])
  assert.deepStrictEqual(live([m("p", "perm", "play", { paused: true })], { perm: { p: { p: 2 }, c: [], g: [] } }), ["p"])
})

test("o app vê o conjunto, e o antigo, o primeiro item", () => {
  const seen = (items) => missoes.view({}, [Object.assign(m("a", "perm", "play", { reward_items: items }), { period: "perm" })])[0]
  assert.deepStrictEqual([seen(["x", "y"]).reward_items, seen(["x", "y"]).reward_item], [["x", "y"], "x"])
  assert.strictEqual(seen([]).reward_item, "")
})

test("missão salva pelo admin", () => {
  assert.strictEqual(missoes.missionProblem(m("a", "daily", "play")), "")
  assert.strictEqual(missoes.missionProblem(m("a", "perm", "play", { reward_coins: 0, reward_items: ["title_veteran"] })), "")
  assert.notStrictEqual(missoes.missionProblem(m("a", "event", "play")), "", "evento sem evento")
  assert.notStrictEqual(missoes.missionProblem(m("a", "daily", "play", { event: "ev1" })), "", "diária com evento")
  assert.notStrictEqual(missoes.missionProblem(m("a", "daily", "play", { reward_coins: 0 })), "", "não paga nada")
  assert.strictEqual(missoes.missionProblem(m("a", "perm", "variety", { target: GAMES.length })), "")
  assert.notStrictEqual(missoes.missionProblem(m("a", "perm", "variety", { target: GAMES.length + 1 })), "", "mais jogos do que existem")
  assert.notStrictEqual(missoes.missionProblem(m("a", "perm", "variety", { game: "uno" })), "", "variados num jogo só")
})
