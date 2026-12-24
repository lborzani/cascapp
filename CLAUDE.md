# Cascapp

## Testes

- Rode só as suítes ligadas ao que mudou: `node tools/test.mjs <parte do nome>`. Exemplos:
  mudou o kart, `kart`; mudou a conta ou o visual, `shop_probe`.
- Não rode a suíte completa sem necessidade. Ela cabe antes de uma release ou quando a
  mudança pega código que todos os jogos usam (a rede em `net/` e `autoload/net_link.gd`,
  `autoload/game_state.gd`, o tema). A CI já roda todas a cada push.
- Repetir uma suíte que falhou, para saber a causa, é necessidade; repetir as que passaram, não.
