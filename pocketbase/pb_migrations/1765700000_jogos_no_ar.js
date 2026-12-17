/// <reference path="../pb_data/types.d.ts" />

// O que está no ar, jogo a jogo. Desligar um aqui tira o jogo do app sem
// publicar versão, para uma atualização grande (painel em `pb_public/admin/`).
//
//   key      o id do jogo, o mesmo de `Game.GAMES` no app
//   enabled  no ar
//   message  o recado que o jogador lê com o jogo desligado; vazio, sai o padrão
//   since    quando mudou de estado (o hook em `pb_hooks/jogos.pb.js` grava)
//
// Jogo sem registro está no ar. Nenhuma regra aberta: só o superusuário escreve,
// e o app e o relay leem por `GET /api/cascapp/games`.
const KEYS = ["chess", "checkers", "battleship", "ludo", "monopoly", "uno", "pool", "bowling"]

migrate((app) => {
  const games = new Collection({
    type: "base",
    name: "games",
    listRule: null, viewRule: null, createRule: null, updateRule: null, deleteRule: null,
    fields: [
      { type: "text", name: "key", required: true, max: 20, pattern: "^[a-z0-9_]+$" },
      { type: "bool", name: "enabled" },
      { type: "text", name: "message", max: 140 },
      { type: "date", name: "since" },
    ],
    indexes: ["CREATE UNIQUE INDEX `idx_games_key` ON `games` (`key`)"],
  })
  app.save(games)
  for (const key of KEYS) {
    const record = new Record(games)
    record.set("key", key)
    record.set("enabled", true)
    app.save(record)
  }
}, (app) => {
  app.delete(app.findCollectionByNameOrId("games"))
})
