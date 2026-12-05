// As regras puras do relato de crash (`pb_hooks/crash.js`), sem PocketBase:
//
//   node --test pocketbase/crash.test.js
//
// A rota é coberta pelo `tests/crash_probe.tscn` contra um PocketBase de verdade.
const test = require("node:test")
const assert = require("node:assert")
const crash = require("./pb_hooks/crash.js")

const valid = { reason: "crash_native", died_at: 1796439123146, pid: 7286, status: 11, version: "1.93" }

test("relato válido passa com os campos", () => {
  const fields = crash.clean(valid)
  assert.strictEqual(fields.reason, "crash_native")
  assert.strictEqual(fields.died_at, 1796439123146)
  assert.strictEqual(fields.status, 11)
  assert.strictEqual(fields.version, "1.93")
  assert.strictEqual(fields.log, "")
})

test("motivo fora da lista ou sem hora é recusado", () => {
  assert.strictEqual(crash.clean({ ...valid, reason: "user_requested" }), null)
  assert.strictEqual(crash.clean({ ...valid, died_at: 0 }), null)
  assert.strictEqual(crash.clean({ ...valid, died_at: "123" }), null)
  assert.strictEqual(crash.clean(null), null)
})

test("o log guarda o fim e o trace só aceita base64", () => {
  const log = "a".repeat(crash.LOG_MAX) + "FIM"
  const fields = crash.clean({ ...valid, log, trace: "not base64!" })
  assert.strictEqual(fields.log.length, crash.LOG_MAX)
  assert.ok(fields.log.endsWith("FIM"))
  assert.strictEqual(fields.trace, "")
  assert.strictEqual(crash.clean({ ...valid, trace: "QUJD" }).trace, "QUJD")
  assert.strictEqual(crash.clean({ ...valid, trace: "Q".repeat(crash.TRACE_MAX + 10) }).trace.length, crash.TRACE_MAX)
})

test("número estranho vira 0, texto que não é texto vira vazio", () => {
  const fields = crash.clean({ ...valid, pss: -5, rss: "9", device: 42 })
  assert.strictEqual(fields.pss, 0)
  assert.strictEqual(fields.rss, 0)
  assert.strictEqual(fields.device, "")
})
