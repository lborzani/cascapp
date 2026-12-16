// As regras puras do relato de erro (`pb_hooks/report.js`), sem PocketBase:
//
//   node --test pocketbase/report.test.js
const test = require("node:test")
const assert = require("node:assert")
const report = require("./pb_hooks/report.js")

const valid = { key: "0123456789abcdef0123456789abcdef", game: "chess", reported_at: 1797449000000, message: " travou " }

test("relato válido passa, com a mensagem aparada", () => {
  const fields = report.clean(valid)
  assert.strictEqual(fields.message, "travou")
  assert.strictEqual(fields.game, "chess")
  assert.strictEqual(fields.log, "")
})

test("sem chave, jogo ou hora é recusado", () => {
  assert.strictEqual(report.clean(null), null)
  assert.strictEqual(report.clean({ ...valid, key: "curta" }), null)
  assert.strictEqual(report.clean({ ...valid, key: undefined }), null)
  assert.strictEqual(report.clean({ ...valid, game: "../x" }), null)
  assert.strictEqual(report.clean({ ...valid, reported_at: "1797449000000" }), null)
  assert.strictEqual(report.clean({ ...valid, reported_at: 0 }), null)
})

test("texto é cortado, e o log guarda o fim", () => {
  const fields = report.clean({ ...valid, message: "m".repeat(5000), device: 42, log: "a".repeat(report.LOG_MAX) + "FIM" })
  assert.strictEqual(fields.message.length, report.MESSAGE_MAX)
  assert.strictEqual(fields.device, "")
  assert.strictEqual(fields.log.length, report.LOG_MAX)
  assert.ok(fields.log.endsWith("FIM"))
})

test("o teto de disco tira os mais antigos e nunca o mais novo", () => {
  const rows = [{ id: "novo", size: 6 }, { id: "meio", size: 3 }, { id: "velho", size: 5 }]
  assert.deepStrictEqual(report.toPrune(rows, 100), [])
  assert.deepStrictEqual(report.toPrune(rows, 10), ["velho"])
  assert.deepStrictEqual(report.toPrune(rows, 1), ["meio", "velho"])
})
