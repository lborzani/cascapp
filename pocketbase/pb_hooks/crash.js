// O relato de crash (`pb_hooks/crash.pb.js`). Sem `.pb.js` no nome: só entra
// por `require`, e o `crash.test.js` testa sem PocketBase.

// Os motivos que o app manda (`GodotApp.exitReasons`). Outro valor é recusado.
const REASONS = ["crash", "crash_native", "anr", "low_memory", "init_failure", "excessive_resources"]
// Por conta, em 24 h. Um app que cai em laço manda poucos relatos, e não um por abertura.
const PER_DAY = 5
// Os tetos dos campos. O app já corta, e aqui corta de novo: o corpo vem de fora.
const LOG_MAX = 64 * 1024
// O tombstone em base64 (192 KB de bytes no app).
const TRACE_MAX = 256 * 1024
const SHORT_MAX = 80
const DESCRIPTION_MAX = 500

function text(value, max) {
  return typeof value === "string" ? value.slice(0, max) : ""
}

function count(value) {
  return Number.isFinite(value) && value >= 0 ? Math.floor(value) : 0
}

// A versão e a última tela da sessão que morreu, tiradas do log: a linha de boot
// (`cascapp boot pid=… version=…`, que o app põe no topo mesmo com o log cortado)
// e a última `tela: res://…`. O `version` do corpo é outra coisa: a versão de
// quando o relato saiu. Vazios quando o log não diz (sessão de antes da 1.93).
// A mesma leitura está em `pb_migrations/1765200000_crash_sessao.js`, para os
// relatos que chegaram antes destes campos.
function sessionOf(log) {
  const version = /^cascapp boot pid=\d+ version=(\S+)/m.exec(log)
  // `exec` em laço e não `matchAll`: o JSVM do PocketBase (goja) é mais velho.
  const screenLine = /^tela: (?:res:\/\/)?(\S+)$/gm
  let screen = ""
  for (let found = screenLine.exec(log); found; found = screenLine.exec(log)) screen = found[1]
  return { version: version ? version[1].slice(0, SHORT_MAX) : "", screen: screen.slice(0, SHORT_MAX * 2) }
}

// Os campos a gravar, ou `null` quando o relato não vale. O log guarda o fim,
// que é onde está o crash.
function clean(body) {
  if (!body || !REASONS.includes(body.reason)) return null
  const diedAt = count(body.died_at)
  if (diedAt === 0) return null
  const trace = text(body.trace, TRACE_MAX)
  const log = typeof body.log === "string" ? body.log.slice(-LOG_MAX) : ""
  const session = sessionOf(log)
  return {
    session_version: session.version,
    screen: session.screen,
    reason: body.reason,
    description: text(body.description, DESCRIPTION_MAX),
    version: text(body.version, SHORT_MAX),
    device: text(body.device, SHORT_MAX),
    android: text(body.android, SHORT_MAX),
    pid: count(body.pid),
    pss: count(body.pss),
    rss: count(body.rss),
    status: Number.isFinite(body.status) ? Math.floor(body.status) : 0,
    importance: count(body.importance),
    died_at: diedAt,
    log,
    trace: /^[A-Za-z0-9+/=]*$/.test(trace) ? trace : "",
  }
}

module.exports = { REASONS, PER_DAY, LOG_MAX, TRACE_MAX, clean, sessionOf }
