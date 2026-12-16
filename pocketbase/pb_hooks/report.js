// O relato de erro da partida (`pb_hooks/report.pb.js`). Sem `.pb.js` no nome: só
// entra por `require`, e o `report.test.js` testa sem PocketBase.

// Por conta, em 24 h.
const PER_DAY = 10
// Os tetos dos campos. O app já corta, e aqui corta de novo: o corpo vem de fora.
const LOG_MAX = 256 * 1024
const MESSAGE_MAX = 1000
const SHORT_MAX = 80
// O pedido inteiro. Dois minutos e meio dão uns 6 MB; celular sem taxa constante
// chega perto do dobro.
const BODY_MAX = 24 * 1024 * 1024
// Todos os vídeos guardados. Passando disso os mais antigos saem, e o relato fica.
// O backup diário do PocketBase guarda 7 cópias deles: 1 GB aqui são até 8 no disco.
const VIDEOS_MAX = 1024 * 1024 * 1024

function text(value, max) {
  return typeof value === "string" ? value.slice(0, max) : ""
}

// Os campos a gravar, ou `null` quando o relato não vale. O log guarda o fim, que
// é onde está o erro.
function clean(body) {
  if (!body || !/^[0-9a-f]{32}$/.test(body.key) || !/^[a-z_]{1,20}$/.test(body.game)) return null
  if (!Number.isSafeInteger(body.reported_at) || body.reported_at <= 0) return null
  return {
    key: body.key,
    game: body.game,
    reported_at: body.reported_at,
    message: text(body.message, MESSAGE_MAX).trim(),
    mode: text(body.mode, 20),
    room: text(body.room, 12),
    version: text(body.version, SHORT_MAX),
    device: text(body.device, SHORT_MAX),
    android: text(body.android, SHORT_MAX),
    log: typeof body.log === "string" ? body.log.slice(-LOG_MAX) : "",
  }
}

// Quais relatos perdem os vídeos para o total caber em `max`. `rows` vem do mais
// novo ao mais velho, cada um `{id, size}`; o primeiro nunca entra na lista.
function toPrune(rows, max) {
  const out = []
  let total = 0
  rows.forEach((row, index) => {
    total += row.size
    if (index > 0 && total > max) out.push(row.id)
  })
  return out
}

module.exports = { PER_DAY, LOG_MAX, MESSAGE_MAX, BODY_MAX, VIDEOS_MAX, clean, toPrune }
