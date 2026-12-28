#!/usr/bin/env bash
# Empacota o `build/web` exportado em `build/cascapp-web-<versão>.tar`, o anexo da
# release que o `tools/deploy_web.sh` publica.
#
#   tools/pack_web.sh 1.73
#
# Vai tudo em gzip e em Brotli, menos as imagens: o Caddy da Pi serve pronto o que o
# navegador aceitar, e o deploy só descomprime o `.gz` ao lado.
set -euo pipefail

cd "$(dirname "$0")/.."
versao="${1:?uso: tools/pack_web.sh <versão>}"
origem=build/web

for nome in index.html index.js index.wasm index.pck; do
	[ -s "$origem/$nome" ] || { echo "pack_web: falta $origem/$nome" >&2; exit 1; }
done

pasta=$(mktemp -d)
trap 'rm -rf "$pasta"' EXIT
cp "$origem"/index.* tools/web/manifest.json tools/web/icon-*.png "$pasta"

# O Cloudflare guarda o `.js` por 4 horas, e um `index.js` de uma versão com o
# `.wasm` de outra não abre. A versão no endereço faz de cada release um arquivo.
sed -i "s|src=\"index.js\"|src=\"index.js?v=$versao\"|" "$pasta/index.html"
grep -q "index.js?v=$versao" "$pasta/index.html" || { echo "pack_web: o index.html não chama o index.js" >&2; exit 1; }

brotli -q 11 -w 24 "$pasta/index.pck" &
pck=$!
brotli -q 11 -w 24 "$pasta/index.wasm" "$pasta/index.js"
wait "$pck"
gzip -9 "$pasta"/*.html "$pasta"/*.js "$pasta"/*.wasm "$pasta"/*.pck

# Sem o `tools/web_imports.sh` o pacote sai uns 7 MB maior, e nada mais avisa.
peso=$(($(stat -c %s "$pasta/index.pck.br") + $(stat -c %s "$pasta/index.wasm.br")))
echo "primeira visita: $((peso / 1000000)) MB"
[ "$peso" -lt 22000000 ] || echo "::warning::a versão web cresceu para $((peso / 1000000)) MB de download"
tar -C "$pasta" -cf "build/cascapp-web-$versao.tar" .
ls -l "build/cascapp-web-$versao.tar"
