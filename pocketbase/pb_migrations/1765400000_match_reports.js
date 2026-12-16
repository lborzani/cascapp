/// <reference path="../pb_data/types.d.ts" />

// Os relatos de erro que o jogador manda de dentro da partida (rota em
// `pb_hooks/report.pb.js`): o que ele escreveu, o log da sessão e o vídeo dos
// últimos minutos. Nenhuma regra aberta: só a rota grava, e só o painel admin lê.
// Os vídeos são `protected`: sem isso, quem tivesse o endereço do arquivo abria.
migrate((app) => {
  const users = app.findCollectionByNameOrId("users")
  const reports = new Collection({
    type: "base",
    name: "match_reports",
    listRule: null, viewRule: null, createRule: null, updateRule: null, deleteRule: null,
    fields: [
      { type: "relation", name: "user", required: true, collectionId: users.id, maxSelect: 1, cascadeDelete: true },
      // Sorteado pelo app a cada relato: reenviar o mesmo não duplica.
      { type: "text", name: "key", required: true, max: 32 },
      { type: "text", name: "message", max: 1000 },
      { type: "text", name: "game", required: true, max: 20 },
      { type: "text", name: "mode", max: 20 },
      { type: "text", name: "room", max: 12 },
      { type: "text", name: "version", max: 80 },
      { type: "text", name: "device", max: 80 },
      { type: "text", name: "android", max: 80 },
      { type: "number", name: "reported_at", required: true, onlyInt: true },
      { type: "text", name: "log", max: 256 * 1024 },
      { type: "file", name: "videos", maxSelect: 40, maxSize: 12 * 1024 * 1024, mimeTypes: ["video/mp4"], protected: true },
      // Bytes dos vídeos, para o teto de disco (`VIDEOS_MAX`). 0 depois de apagados.
      { type: "number", name: "videos_size", onlyInt: true },
      { type: "autodate", name: "created", onCreate: true },
    ],
    indexes: [
      "CREATE UNIQUE INDEX `idx_match_reports_key` ON `match_reports` (`user`, `key`)",
      "CREATE INDEX `idx_match_reports_created` ON `match_reports` (`created`)",
    ],
  })
  app.save(reports)
}, (app) => {
  app.delete(app.findCollectionByNameOrId("match_reports"))
})
