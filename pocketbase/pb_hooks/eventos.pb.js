/// <reference path="../pb_data/types.d.ts" />

// Os eventos, do lado do painel (`pb_public/admin/`). O que o jogador vê está em
// `missoes.pb.js`. Regras em `eventos.js`.

// Grava o evento e as missões juntos. O painel lê e apaga pela API de registros.
routerAdd("POST", "/api/cascapp/admin/events", (e) => {
  const eventos = require(`${__hooks}/eventos.js`)
  const event = eventos.clean(e.requestInfo().body)
  const problem = eventos.problem(event)
  if (problem !== "") throw new BadRequestError(problem)
  let id = ""
  e.app.runInTransaction((tx) => {
    id = eventos.save(tx, event, Date.now())
  })
  return e.json(200, { id: id })
}, $apis.requireSuperuserAuth())

// Quem edita pelo admin do PocketBase também não inverte a janela.
onRecordValidate((e) => {
  if (e.record.getDateTime("ends").unix() <= e.record.getDateTime("starts").unix()) {
    throw new BadRequestError("O evento precisa terminar depois de começar.")
  }
  e.next()
}, "events")

cronAdd("eventos", "* * * * *", () => {
  require(`${__hooks}/eventos.js`).announce($app, Date.now())
})
