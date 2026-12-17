/// <reference path="../pb_data/types.d.ts" />

// Os jogos fora do ar: `{off: {<jogo>: <recado>}}`. Aberta: o app pergunta antes
// de ter conta, e o relay pergunta sem nenhuma.
routerAdd("GET", "/api/cascapp/games", (e) => {
  return e.json(200, { off: require(`${__hooks}/jogos.js`).off(e.app) })
})

// Quando ligou ou desligou. Editar só o recado não mexe na hora.
onRecordUpdate((e) => {
  if (e.record.getBool("enabled") !== e.record.original().getBool("enabled")) {
    e.record.set("since", new DateTime())
  }
  e.next()
}, "games")
