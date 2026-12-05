/// <reference path="../pb_data/types.d.ts" />

// Os relatos de crash do app (rota em `pb_hooks/crash.pb.js`). Uma linha por
// morte do app no Android, com o motivo do `ApplicationExitInfo`, a memória, o
// tombstone (base64 de protobuf: `base64 -d | protoc --decode_raw`) e o fim do
// log do Godot daquela sessão. Nenhuma regra aberta: só a rota grava, e só o
// painel admin lê.
migrate((app) => {
  const users = app.findCollectionByNameOrId("users")
  const reports = new Collection({
    type: "base",
    name: "crash_reports",
    listRule: null, viewRule: null, createRule: null, updateRule: null, deleteRule: null,
    fields: [
      { type: "relation", name: "user", required: true, collectionId: users.id, maxSelect: 1, cascadeDelete: true },
      { type: "text", name: "reason", required: true, max: 40 },
      { type: "text", name: "description", max: 500 },
      { type: "text", name: "version", max: 80 },
      { type: "text", name: "device", max: 80 },
      { type: "text", name: "android", max: 80 },
      { type: "number", name: "pid", onlyInt: true },
      { type: "number", name: "pss", onlyInt: true },
      { type: "number", name: "rss", onlyInt: true },
      { type: "number", name: "status", onlyInt: true },
      { type: "number", name: "importance", onlyInt: true },
      { type: "number", name: "died_at", required: true, onlyInt: true },
      { type: "text", name: "log", max: 64 * 1024 },
      { type: "text", name: "trace", max: 256 * 1024 },
      { type: "autodate", name: "created", onCreate: true },
    ],
    indexes: [
      "CREATE UNIQUE INDEX `idx_crash_reports_death` ON `crash_reports` (`user`, `died_at`)",
      "CREATE INDEX `idx_crash_reports_created` ON `crash_reports` (`created`)",
    ],
  })
  app.save(reports)
}, (app) => {
  app.delete(app.findCollectionByNameOrId("crash_reports"))
})
