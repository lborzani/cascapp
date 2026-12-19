/// <reference path="../pb_data/types.d.ts" />

// O truco entra no ar: um registro em `games` (para o painel poder desligá-lo) e
// a opção no campo `game` das missões. O prêmio por partida é o
// `GAMES` de `pb_hooks/loja.js`.
//
// Tem de rodar antes de sair a versão do app que traz o jogo: sem a opção nas
// missões, o painel não deixa criar missão de truco.
migrate((app) => {
  const games = app.findCollectionByNameOrId("games")
  const record = new Record(games)
  record.set("key", "truco")
  record.set("enabled", true)
  app.save(record)

  const missions = app.findCollectionByNameOrId("missions")
  const field = missions.fields.getByName("game")
  if (!field.values.includes("truco")) {
    field.values = [...field.values, "truco"]
  }
  app.save(missions)
}, (app) => {
  try {
    app.delete(app.findFirstRecordByData("games", "key", "truco"))
  } catch (_) {
    // Já não existia.
  }
  const missions = app.findCollectionByNameOrId("missions")
  const field = missions.fields.getByName("game")
  field.values = field.values.filter((value) => value !== "truco")
  app.save(missions)
})
