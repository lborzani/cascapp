// As regras puras dos eventos (`pb_hooks/eventos.js`), sem PocketBase:
//
//   node --test pocketbase/eventos.test.js
//
// A rota, a transação e o aviso ficam no `tests/missions_probe.gd`.
const test = require("node:test")
const assert = require("node:assert")
const eventos = require("./pb_hooks/eventos.js")

const START = Date.UTC(2026, 11, 20, 15)
const event = (extra) => eventos.clean(Object.assign({
  name: "Natal no Rolê", starts: START, ends: START + 1000, published: true, missions: [{ kind: "play", target: 1, reward_coins: 5 }],
}, extra))

test("a chave sai do nome e do mês", () => {
  assert.strictEqual(eventos.keyFor("Natal no Rolê", START), "natal_no_role_202612")
  assert.strictEqual(eventos.keyFor("🎄", START), "evento_202612")
  // Com o sufixo da missão (`_` + 6) ainda cabe nos 40 da coleção.
  assert.ok(eventos.keyFor("a".repeat(200), START).length <= 30)
})

test("pedido do painel: o que falta vira recusa", () => {
  assert.strictEqual(eventos.problem(event()), "")
  assert.strictEqual(eventos.problem(event({ published: false, missions: [] })), "", "rascunho pode estar vazio")
  for (const bad of [{ name: "  " }, { starts: "ontem" }, { ends: START }, { missions: [] }, { missions: "x" }, { missions: Array(31).fill({}) },
    { missions: [{ kind: "voar", target: 1, reward_coins: 5 }] }, { missions: [{ kind: "play", target: 0, reward_coins: 5 }] }, { missions: [{ kind: "play", target: 1 }] }]) {
    assert.notStrictEqual(eventos.problem(event(bad)), "", JSON.stringify(bad).slice(0, 40))
  }
  assert.strictEqual(event({ published: "sim" }).published, false, "publicar é só com true")
})

test("aviso: uma vez, publicado e dentro da janela", () => {
  const e = { published: true, notice: "Começou", notified: 0, starts: 1000, ends: 2000 }
  assert.ok(eventos.noticeDue(e, 1000))
  assert.ok(!eventos.noticeDue(e, 999), "antes")
  assert.ok(!eventos.noticeDue(e, 2000), "depois")
  assert.ok(!eventos.noticeDue({ ...e, notified: 1 }, 1500), "já foi")
  assert.ok(!eventos.noticeDue({ ...e, published: false }, 1500), "rascunho")
  assert.ok(!eventos.noticeDue({ ...e, notice: "" }, 1500), "sem texto")
})
