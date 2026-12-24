// As regras puras da loja (`pb_hooks/loja.js`), sem PocketBase:
//
//   node --test pocketbase/loja.test.js
//
// O resto (rotas, regra de atualização, transação) é coberto pelo
// `tests/shop_probe.gd` contra um PocketBase de verdade.
const test = require("node:test")
const assert = require("node:assert")
const loja = require("./pb_hooks/loja.js")

test("o dia vira à meia-noite de Brasília", () => {
  assert.strictEqual(loja.brDay(Date.parse("2026-11-16T02:59:59Z")), "2026-11-15")
  assert.strictEqual(loja.brDay(Date.parse("2026-11-16T03:00:00Z")), "2026-11-16")
})

test("prêmio por desfecho, dentro do teto do dia", () => {
  assert.strictEqual(loja.rewardFor("bowling", "win", 0), 25)
  assert.strictEqual(loja.rewardFor("chess", "draw", 0), 15)
  assert.strictEqual(loja.rewardFor("uno", "loss", 0), 10)
  // O kart paga por posição: 1º é "win", 2º e 3º "draw", do 4º ao 6º "loss".
  assert.strictEqual(loja.rewardFor("kart", "win", 0), 25)
  assert.strictEqual(loja.rewardFor("kart", "draw", 0), 15)
  assert.strictEqual(loja.rewardFor("kart", "loss", 0), 10)
  assert.strictEqual(loja.rewardFor("volley", "win", 0), 25)
  assert.strictEqual(loja.rewardFor("volley", "loss", 0), 10)
  assert.strictEqual(loja.rewardFor("uno", "win", loja.REWARD_CAP - 7), 7)
  assert.strictEqual(loja.rewardFor("uno", "win", loja.REWARD_CAP), 0)
  assert.strictEqual(loja.rewardFor("xadrez", "win", 0), null)
  assert.strictEqual(loja.rewardFor("uno", "victory", 0), null)
  assert.strictEqual(loja.rewardFor("uno", "toString", 0), null)
})

test("campeonato de kart: bônus só no kart e dentro do teto", () => {
  assert.deepStrictEqual(["cup1", "cup2", "cup3"].map((r) => loja.rewardFor("kart", r, 0)), [50, 30, 15])
  assert.strictEqual(loja.rewardFor("kart", "cup1", loja.REWARD_CAP - 20), 20)
  assert.strictEqual(loja.rewardFor("kart", "cup1", loja.REWARD_CAP), 0)
  assert.strictEqual(loja.rewardFor("kart", "cup4", 0), null)
  assert.strictEqual(loja.rewardFor("uno", "cup1", 0), null)
  assert.ok(loja.isCup("cup3") && !loja.isCup("win"))
})

test("catálogo: à venda só o ativo e não exclusivo; pago é todo registro", () => {
  const catalog = loja.catalogOf([
    { item: "ball_wood", price: 150, exclusive: false, active: true },
    { item: "ball_old", price: 90, exclusive: false, active: false },
    { item: "title_mission", price: 0, exclusive: true, active: true },
  ])
  assert.deepStrictEqual(catalog.prices, { ball_wood: 150 })
  assert.deepStrictEqual(catalog.paid, ["ball_wood", "ball_old", "title_mission"])
  assert.deepStrictEqual(catalog.exclusive, ["title_mission"])
})

test("visual: item pago só equipado se comprado", () => {
  const paid = ["ball_galaxy", "title_mission"]
  assert.strictEqual(loja.lookProblem({ ball: "ball_galaxy" }, [], paid), "ball_galaxy")
  assert.strictEqual(loja.lookProblem({ ball: "ball_galaxy" }, ["ball_galaxy"], paid), "")
  assert.strictEqual(loja.lookProblem({ title: "title_mission" }, [], paid), "title_mission")
  assert.strictEqual(loja.lookProblem({ skin: "skin_3", hair_color: "hc_red" }, [], paid), "")
  assert.strictEqual(loja.lookProblem({}, [], paid), "")
  assert.strictEqual(loja.lookProblem([], [], paid), null)
  assert.strictEqual(loja.lookProblem("ball_galaxy", [], paid), null)
  assert.strictEqual(loja.lookProblem({ ball: 3 }, [], paid), null)
  // O avatar inteiro cabe: os onze encaixes da loja de antes, os seis de roupa e
  // as quatro cores. Passou do teto, o visual é recusado.
  const full = {}
  for (let i = 0; i < 21; i++) full["s" + i] = "x"
  assert.strictEqual(loja.lookProblem(full, [], paid), "")
  const many = {}
  for (let i = 0; i < loja.LOOK_SLOTS + 1; i++) many["s" + i] = "x"
  assert.strictEqual(loja.lookProblem(many, [], paid), null)
})
