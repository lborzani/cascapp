#!/usr/bin/env bash
# Publica o canal UDP (`live/`) no Lightsail e mede o caminho até ele.
#
#   tools/deploy_live.sh
#
# Copia o código para `~/cascapp-live`, constrói lá e recria o container. Quem
# estiver no canal passa uns segundos pelo relay e volta sozinho.
#
# Na primeira vez, cria antes o `~/cascapp-live/.env` com o `CASCAPP_UDP_SECRET`
# (32 caracteres ou mais), igual ao do `.env` do relay. `LIVE_HOST` e `LIVE_KEY`
# trocam o destino e a chave do SSH.
set -euo pipefail

HOST="${LIVE_HOST:-ubuntu@18.231.74.185}"
SSH=(ssh -i "${LIVE_KEY:-$HOME/.ssh/walkie-lightsail.pem}" "$HOST")
cd "$(dirname "$0")/../live"

tar -cf - Dockerfile docker-compose.yml go.mod ./*.go |
  "${SSH[@]}" 'mkdir -p ~/cascapp-live && tar -C ~/cascapp-live -xf -'

"${SSH[@]}" 'cd ~/cascapp-live && docker compose up -d --build && sleep 2 && docker compose logs --tail 3'

# A prova de verdade: o relay entrega o bilhete, e os quadros passam por UDP.
node ../relay/live-probe.mjs 10
