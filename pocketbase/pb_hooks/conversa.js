// Comum às rotas da conversa. Sem `.pb.js` no nome: só entra por `require`.

// Quantas mensagens a rota devolve, e quantas o par guarda.
const PAGE = 50
const KEEP = 200
// Por conta, em qualquer conversa. Ninguém digita mais rápido que isso.
const PER_MINUTE = 20
const TEXT_LIMIT = 120
// A mesma lista de `ChatLog.EMOTES` no app. Lá ela só cresce no fim; crescer
// aqui junto.
const EMOTES = ["👍", "😂", "😮", "😢", "😡", "🔥", "👏", "🤔"]
const EMOTE_COUNT = EMOTES.length
// Quantos aparelhos de uma conta recebem a notificação.
const MAX_DEVICES = 10
// De quanto em quanto tempo uma conta pode avisar os amigos que abriu o app.
const ONLINE_EVERY_MS = 3 * 60 * 60 * 1000
// Quantos tokens vão num pedido ao serviço `push` (o `maxTokens` de lá).
const PUSH_BATCH = 20

// A mesma limpeza de `ChatLog.clean` no app: controles e espaços viram um
// espaço só, marcas de direção do texto saem, e corta em 120 caracteres (por
// caractere, e não por unidade UTF-16, para não partir um emoji).
function cleanText(raw) {
  if (typeof raw !== "string") return ""
  const out = raw
    .slice(0, TEXT_LIMIT * 4)
    .replace(/[؜‎‏‪-‮⁦-⁩]/g, "")
    .replace(/[\u0000- \u007F-   ]+/g, " ")
    .trim()
  return Array.from(out).slice(0, TEXT_LIMIT).join("").trim()
}

// Os campos a gravar, ou `null` quando a mensagem não vale.
function validate(body) {
  switch (body.kind) {
    case "text": {
      const text = cleanText(body.text)
      return text ? { kind: "text", text } : null
    }
    case "emote": {
      const emote = body.emote
      return Number.isInteger(emote) && emote >= 0 && emote < EMOTE_COUNT ? { kind: "emote", emote } : null
    }
    case "invite": {
      const game = String(body.game || "")
      const room = String(body.room || "")
      return /^[a-z_]{1,20}$/.test(game) && /^[A-Z0-9]{4,12}$/.test(room) ? { kind: "invite", game, room } : null
    }
  }
  return null
}

function toJson(row) {
  return {
    id: row.id,
    from: row.getString("from"),
    kind: row.getString("kind"),
    text: row.getString("text"),
    emote: row.getInt("emote"),
    game: row.getString("game"),
    room: row.getString("room"),
    at: Math.floor(row.getDateTime("created").unix()),
  }
}

// O texto da notificação: a mensagem, o emoji ou o convite.
function preview(row) {
  switch (row.getString("kind")) {
    case "emote":
      return EMOTES[row.getInt("emote")] || "?"
    case "invite":
      return "Te chamou para jogar"
  }
  return row.getString("text")
}

// Avisa os aparelhos de quem recebeu (menos quem silenciou o remetente), pelo serviço `push` do compose. Sem
// segredo configurado (teste local, servidor antigo), não faz nada. Tokens que
// o Firebase diz que morreram saem da coleção. Qualquer erro aqui fica aqui: a
// mensagem já foi gravada, e a notificação é só um aviso.
// ponytail: síncrono dentro do POST da mensagem (~300 ms do FCM a mais na
// resposta); fila à parte se isso pesar.
function notify(app, row) {
  const amizade = require(`${__hooks}/amizade.js`)
  if (amizade.isMuted(app, row.getString("to"), row.getString("from"))) return
  push(app, row.getString("to"), row.getString("from"), preview(row))
}

// Uma notificação de `from` para os aparelhos de `to`, com `body`. Tocar nela
// abre a conversa com `from` (`PushService.kt`). Também usada pelos presentes.
// Sem `from` (o kit de testador), o título é "cascapp" e tocar só abre o app,
// que recarrega a caixa de presentes ao voltar.
function push(app, to, from, body) {
  if (!$os.getenv("CASCAPP_PUSH_SECRET")) return
  try {
    const tokens = app.findRecordsByFilter("push_tokens", "owner = {:to}", "-updated", MAX_DEVICES, 0, { to })
    send(app, tokens, from, body, "")
  } catch (error) {
    console.log("push falhou:", String(error))
  }
}

// Já pode avisar de novo: o último aviso (`lastMs`, 0 se nunca) foi há
// `ONLINE_EVERY_MS` ou mais.
function onlineDue(lastMs, nowMs) {
  return !(lastMs > 0) || nowMs - lastMs >= ONLINE_EVERY_MS
}

// "Fulano está online" para os aparelhos de todos os amigos de `from`, menos os
// de quem o silenciou. Tipo `online`: o `PushService` desenha num canal à parte
// e não apaga a notificação de mensagem do mesmo amigo. Com o app aberto, o
// aparelho não mostra nada.
// ponytail: síncrono, um pedido ao `push` a cada `PUSH_BATCH` tokens; fila à
// parte se conta com muitos amigos pesar.
function notifyOnline(app, from) {
  if (!$os.getenv("CASCAPP_PUSH_SECRET")) return
  try {
    const owners = app.findRecordsByFilter("friendships", "friend = {:from} && muted = false", "", 500, 0, { from })
      .map((row) => row.getString("owner"))
    if (owners.length === 0) return
    const tokens = app.findAllRecords("push_tokens", $dbx.in("owner", ...owners))
    for (let i = 0; i < tokens.length; i += PUSH_BATCH) {
      send(app, tokens.slice(i, i + PUSH_BATCH), from, "está online", "online")
    }
  } catch (error) {
    console.log("push online falhou:", String(error))
  }
}

// Um aviso do próprio app para todos os aparelhos (o evento que começou). Um lote
// que falha não segura os outros.
function broadcast(app, title, body) {
  if (!$os.getenv("CASCAPP_PUSH_SECRET")) return
  const tokens = app.findAllRecords("push_tokens")
  for (let i = 0; i < tokens.length; i += PUSH_BATCH) {
    try {
      send(app, tokens.slice(i, i + PUSH_BATCH), "", body, "", title)
    } catch (error) {
      console.log("push do evento falhou:", String(error))
    }
  }
}

// Um pedido ao serviço `push` com estes `push_tokens`. `title` só vale sem `from`. Tokens que o Firebase diz
// que morreram saem da coleção. Erro sobe para quem chamou.
function send(app, tokens, from, body, type, title = "cascapp") {
  if (tokens.length === 0) return
  const sender = from ? app.findRecordById("users", from) : null
  const reply = $http.send({
    url: ($os.getenv("CASCAPP_PUSH_URL") || "http://push:8095") + "/send",
    method: "POST",
    headers: { "Content-Type": "application/json", "x-push-secret": $os.getenv("CASCAPP_PUSH_SECRET") },
    body: JSON.stringify({
      tokens: tokens.map((t) => t.getString("token")),
      title: sender ? sender.getString("name") || "Um amigo" : title,
      body: body,
      friend: sender ? sender.id : "",
      type: type,
    }),
    timeout: 5,
  })
  const dropped = reply.statusCode === 200 && reply.json && Array.isArray(reply.json.dropped) ? reply.json.dropped : []
  for (const t of tokens) {
    if (dropped.includes(t.getString("token"))) app.delete(t)
  }
}

// O par guarda as `KEEP` mais novas; as de antes saem.
function trim(app, a, b) {
  const old = app.findRecordsByFilter(
    "direct_messages",
    "(from = {:a} && to = {:b}) || (from = {:b} && to = {:a})",
    "-created", 100, KEEP, { a, b }
  )
  for (const row of old) app.delete(row)
}

module.exports = { PAGE, KEEP, PER_MINUTE, EMOTES, EMOTE_COUNT, cleanText, validate, toJson, trim, preview, notify, push, ONLINE_EVERY_MS, onlineDue, notifyOnline, broadcast }
