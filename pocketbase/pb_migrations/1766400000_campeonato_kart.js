/// <reference path="../pb_data/types.d.ts" />

// `users.kart_cups`: quantos campeonatos de kart a conta ganhou. Aparece no perfil,
// também para os amigos. Só os hooks escrevem (`pb_hooks/loja.pb.js`).
const GUARD = " && @request.body.kart_cups:isset = false"

migrate((app) => {
  const users = app.findCollectionByNameOrId("users")
  users.fields.add(new NumberField({ name: "kart_cups", onlyInt: true, min: 0 }))
  users.updateRule += GUARD
  app.save(users)
}, (app) => {
  const users = app.findCollectionByNameOrId("users")
  users.fields.removeByName("kart_cups")
  users.updateRule = users.updateRule.replace(GUARD, "")
  app.save(users)
})
