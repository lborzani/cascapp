/// <reference path="../pb_data/types.d.ts" />

// O relato de crash do app (`autoload/crash_report.gd`), na coleção
// `crash_reports` (`pb_migrations/1765100000_crash_reports.js`). Só a conta
// manda, e só sobre si: o `user` sai do token. Ninguém lê pelo app; os relatos
// se veem no painel admin (`/_/`).
//
// 201 gravou; 200 a mesma morte já estava gravada (o app pode marcar como
// tratada); 400 relato inválido; 429 passou de `PER_DAY` em 24 h.
routerAdd("POST", "/api/cascapp/crash", (e) => {
  const crash = require(`${__hooks}/crash.js`)
  const fields = crash.clean(e.requestInfo().body || {})
  if (!fields) {
    return e.json(400, { message: "Relato inválido." })
  }
  const me = e.auth.id
  try {
    e.app.findFirstRecordByFilter("crash_reports", "user = {:me} && died_at = {:at}", { me, at: fields.died_at })
    return e.json(200, { duplicate: true })
  } catch (_) {
    // Morte nova.
  }
  const since = new DateTime().add(-24 * 60 * 60 * 1000 * 1000 * 1000)
  const recent = e.app.countRecords(
    "crash_reports",
    $dbx.and($dbx.hashExp({ user: me }), $dbx.exp("created > {:since}", { since: since.string() }))
  )
  if (recent >= crash.PER_DAY) {
    return e.json(429, { message: "Relatos demais hoje." })
  }
  const record = new Record(e.app.findCollectionByNameOrId("crash_reports"))
  record.set("user", me)
  for (const key of Object.keys(fields)) {
    record.set(key, fields[key])
  }
  e.app.save(record)
  return e.json(201, { id: record.id })
}, $apis.requireAuth("users"))
