/// <reference path="../pb_data/types.d.ts" />

// O relato de erro que o jogador manda da partida, na coleção `match_reports`
// (`pb_migrations/1765400000_match_reports.js`). Só a conta manda, e só em nome
// dela: o `user` sai do token. Ninguém lê pelo app.
//
// O corpo é multipart: os campos em JSON no `@jsonPayload` (o PocketBase o abre
// sozinho, e sem adivinhar tipo: "123" continua texto) e os MP4 em `videos`.
//
// 201 gravou; 200 já estava gravado; 400 relato ou vídeo inválido; 413 grande
// demais; 429 passou de `PER_DAY` em 24 h.
routerAdd("POST", "/api/cascapp/report", (e) => {
  const report = require(`${__hooks}/report.js`)
  const fields = report.clean(e.requestInfo().body || {})
  if (!fields) {
    return e.json(400, { message: "Relato inválido." })
  }
  const me = e.auth.id
  try {
    e.app.findFirstRecordByFilter("match_reports", "user = {:me} && key = {:key}", { me, key: fields.key })
    return e.json(200, { duplicate: true })
  } catch (_) {
    // Relato novo.
  }
  const since = new DateTime().add(-24 * 60 * 60 * 1000 * 1000 * 1000)
  const recent = e.app.countRecords(
    "match_reports",
    $dbx.and($dbx.hashExp({ user: me }), $dbx.exp("created > {:since}", { since: since.string() }))
  )
  if (recent >= report.PER_DAY) {
    return e.json(429, { message: "Relatos demais hoje." })
  }
  let videos = []
  try {
    videos = e.findUploadedFiles("videos")
  } catch (_) {
    // Sem vídeo: celular sem o gravador.
  }
  const record = new Record(e.app.findCollectionByNameOrId("match_reports"))
  record.set("user", me)
  for (const key of Object.keys(fields)) {
    record.set(key, fields[key])
  }
  let size = 0
  for (const video of videos) size += video.size
  if (videos.length > 0) record.set("videos", videos)
  record.set("videos_size", size)
  e.app.save(record)

  // O teto de disco. Uma falha aqui não pode virar erro: o relato já entrou.
  try {
    const rows = e.app.findRecordsByFilter("match_reports", "videos_size > 0", "-created", 0, 0)
    const sizes = rows.map((row) => ({ id: row.id, size: row.getInt("videos_size") }))
    for (const id of report.toPrune(sizes, report.VIDEOS_MAX)) {
      const old = e.app.findRecordById("match_reports", id)
      old.set("videos", [])
      old.set("videos_size", 0)
      e.app.save(old)
    }
  } catch (error) {
    e.app.logger().error("relatos: limpeza dos vídeos falhou", "error", String(error))
  }
  return e.json(201, { id: record.id })
}, $apis.requireAuth("users"), $apis.bodyLimit(24 * 1024 * 1024))
