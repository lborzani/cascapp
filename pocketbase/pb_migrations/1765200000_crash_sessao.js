/// <reference path="../pb_data/types.d.ts" />

// A versão e a última tela da sessão que morreu, em campos próprios de
// `crash_reports`. A rota grava os dois ao receber (`pb_hooks/crash.js`,
// `sessionOf`), e o painel `/crashes/` lista sem baixar o log de cada relato.
// Os relatos de antes recebem os dois aqui, lidos do log do mesmo jeito; a
// leitura é copiada porque a migration não alcança o `require` dos hooks.
migrate((app) => {
  const reports = app.findCollectionByNameOrId("crash_reports")
  reports.fields.add(new TextField({ name: "session_version", max: 80 }))
  reports.fields.add(new TextField({ name: "screen", max: 160 }))
  app.save(reports)

  for (const record of app.findAllRecords("crash_reports")) {
    const log = record.getString("log")
    const version = /^cascapp boot pid=\d+ version=(\S+)/m.exec(log)
    const screenLine = /^tela: (?:res:\/\/)?(\S+)$/gm
    let screen = ""
    for (let found = screenLine.exec(log); found; found = screenLine.exec(log)) screen = found[1]
    record.set("session_version", version ? version[1].slice(0, 80) : "")
    record.set("screen", screen.slice(0, 160))
    app.saveNoValidate(record)
  }
}, (app) => {
  const reports = app.findCollectionByNameOrId("crash_reports")
  reports.fields.removeByName("session_version")
  reports.fields.removeByName("screen")
  app.save(reports)
})
