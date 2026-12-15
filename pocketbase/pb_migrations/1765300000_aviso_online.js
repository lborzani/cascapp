/// <reference path="../pb_data/types.d.ts" />

// Quando a conta avisou os amigos pela última vez que abriu o app
// (`POST /api/cascapp/online`, `pb_hooks/conversa.pb.js`). É o throttle do aviso:
// um a cada `conversa.ONLINE_EVERY_MS`, por mais que o app abra e feche.
migrate((app) => {
  const users = app.findCollectionByNameOrId("users")
  users.fields.add(new DateField({ name: "online_pushed" }))
  app.save(users)
}, (app) => {
  const users = app.findCollectionByNameOrId("users")
  users.fields.removeByName("online_pushed")
  app.save(users)
})
