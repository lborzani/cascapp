/// <reference path="../pb_data/types.d.ts" />

// `users.reward_keys`: as últimas partidas que já pagaram prêmio, para o pedido
// repetido não pagar duas vezes (`pb_hooks/loja.pb.js`). Só os hooks escrevem.
const GUARD = " && @request.body.reward_keys:isset = false"

migrate((app) => {
  const users = app.findCollectionByNameOrId("users")
  users.fields.add(new JSONField({ name: "reward_keys", maxSize: 4000 }))
  users.updateRule += GUARD
  app.save(users)
}, (app) => {
  const users = app.findCollectionByNameOrId("users")
  users.fields.removeByName("reward_keys")
  users.updateRule = users.updateRule.replace(GUARD, "")
  app.save(users)
})
