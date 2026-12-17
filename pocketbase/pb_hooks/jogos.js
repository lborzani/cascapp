// Comum a quem pergunta o que está no ar (ver `pb_migrations/1765700000_jogos_no_ar.js`).
// Sem `.pb.js` no nome: só entra por `require`.

// Os jogos desligados e o recado de cada um: `{pool: "Volta hoje à noite."}`.
// Só os desligados, para um jogo sem registro (ou novo no app) contar como no ar.
function off(app) {
  const games = {}
  for (const row of app.findAllRecords("games")) {
    if (!row.getBool("enabled")) {
      games[row.getString("key")] = row.getString("message").trim()
    }
  }
  return games
}

module.exports = { off }
