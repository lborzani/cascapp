# cascapp

Coleção de jogos de mesa para celular, feita em **Godot 4.7 / GDScript**.

Xadrez, damas, batalha naval, Ludo, Metrópole, Uno, sinuca e boliche. Dá para
jogar contra o bot, no mesmo aparelho ou online: um abre a sala e os outros
entram pelo código, QR Code ou NFC. Tem conta, amigos, loja de visuais, missões
e análise de partidas de xadrez.

## Estrutura

| Pasta | O que tem |
|---|---|
| `core/` | regras e física, sem interface |
| `scenes/`, `ui/` | telas e componentes |
| `autoload/` | estado global (conta, rede, amigos, navegação) |
| `net/`, `relay/` | cliente de rede e o relay (Node/TypeScript) que liga os jogadores |
| `live/` | canal UDP (Go): repassa a posição do que se move, fora do relay |
| `pocketbase/` | contas, amigos, loja e missões (hooks e migrações) |
| `tests/` | testes e sondas de cena, rodados no CI |
| `tools/` | release, deploy do relay e da web, e geradores de assets |

Acrescentar um jogo é acrescentar uma entrada em `Game.GAMES`.

## Rodar

Abra a pasta no Godot 4.7 e rode a cena principal.

## Testes

```sh
node tools/test.mjs              # tudo
node tools/test.mjs telas        # um grupo: telas, ble, rede, contas, servidores
node tools/test.mjs uno          # só as suítes com "uno" no nome
```

O topo de `tools/test.mjs` diz o que cada grupo precisa. Suíte nova entra na
lista de lá, que é a mesma da CI.

As folhas de print (`tests/*_sheet.tscn`) precisam de janela. Para ela não
roubar o foco: no Windows, rode a cena pelo `tests/sem_janela.gd`; no Linux com
niri, use a regra `window-rule { match app-id="^cascapp$"; open-focused false }`.

```sh
SHOT=34 godot --headless --path . --script res://tests/sem_janela.gd -- res://tests/screen_sheet.tscn
```

## Release

```sh
tools/release.sh 1.73
git push origin HEAD v1.73
```

O push da tag dispara `.github/workflows/release.yml`. As novidades de cada
versão ficam em `CHANGELOG.md`.

A release também traz a versão do navegador. Para pôr no ar em
`app.cascapp.com.br`, e para desfazer:

```sh
tools/deploy_web.sh 1.73
tools/deploy_web.sh --voltar
```

A assinatura do APK usa três segredos do repositório no GitHub. O keystore
nunca entra no repositório.

| Segredo | O que é |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | o `.jks` em base64 (`base64 -w0 release-keystore.jks`) |
| `ANDROID_KEYSTORE_ALIAS` | o alias da chave |
| `ANDROID_KEYSTORE_PASSWORD` | a senha do keystore e da chave |
