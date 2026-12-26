#!/usr/bin/env bash
# Prova do `deploy_web.sh` sem Pi: um `ssh` de mentira roda os comandos aqui mesmo,
# numa casa temporária, e um servidor local faz o papel do Caddy. Só no Linux.
set -euo pipefail

cd "$(dirname "$0")/.."
T=$(mktemp -d)
trap 'kill "${servidor:-}" 2>/dev/null || true; rm -rf "$T"' EXIT
web="$T/casa/cascapp-contas/web"
mkdir -p "$T/bin" "$web"
printf '#!/usr/bin/env bash\nHOME="%s" exec bash -c "${@: -1}"\n' "$T/casa" > "$T/bin/ssh"
# Sem espera entre as tentativas de quem confere o site.
printf '#!/usr/bin/env bash\n' > "$T/bin/sleep"
chmod +x "$T/bin/ssh" "$T/bin/sleep"

(cd "$web" && exec python3 -c '
import http.server, functools
class H(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a): pass
    def translate_path(self, p): return "current/index.html"
s = http.server.HTTPServer(("127.0.0.1", 0), H)
open("../porta.tmp", "w").write(str(s.server_port))
import os; os.rename("../porta.tmp", "../porta")
s.serve_forever()') &
servidor=$!
until [ -s "$web/../porta" ]; do /bin/sleep 0.1; done
export PATH="$T/bin:$PATH" WEB_URL="http://127.0.0.1:$(cat "$web/../porta")"

pacote() { # versão, tamanho anunciado
	local p="$T/$1"
	mkdir "$p"
	echo "{\"index.pck\":$2}" > "$p/index.html"
	for nome in index.js index.wasm index.pck; do echo "$1" > "$p/$nome"; done
	gzip "$p"/*
	tar -C "$p" -cf "$T/$1.tar" .
}
publicar() { WEB_TAR="$T/$1.tar" tools/deploy_web.sh "$1"; }
no_ar() { [ "$(readlink "$web/current")" = "$1" ] || { echo "FALHOU: esperava $1 no ar, está $(readlink "$web/current")"; exit 1; }; }
recusa() { if "$@" > "$T/log" 2>&1; then echo "FALHOU: devia recusar: $*"; exit 1; fi; }

pacote 1.1 11
pacote 1.2 12
pacote 1.3 13

publicar 1.1; no_ar 1.1
recusa tools/deploy_web.sh --voltar; no_ar 1.1
publicar 1.2; no_ar 1.2
[ -s "$web/current/index.wasm" ] && [ -s "$web/current/index.wasm.gz" ]
publicar 1.2; no_ar 1.2 # de novo a mesma: o `anterior` continua a 1.1
tools/deploy_web.sh --voltar; no_ar 1.1
tools/deploy_web.sh --voltar; no_ar 1.2

# Envio cortado ou incompleto: o site fica como estava.
head -c 700 "$T/1.3.tar" > "$T/cortado.tar"
recusa env WEB_TAR="$T/cortado.tar" tools/deploy_web.sh 1.3; no_ar 1.2
rm "$T/1.3/index.wasm.gz"; tar -C "$T/1.3" -cf "$T/sem.tar" .
recusa env WEB_TAR="$T/sem.tar" tools/deploy_web.sh 1.3; no_ar 1.2
recusa tools/deploy_web.sh '1.3; rm -rf /'
# Site que não entrega a versão nova é erro, com a saída dizendo como desfazer.
recusa env WEB_URL=http://127.0.0.1:9 WEB_TAR="$T/1.3.tar" tools/deploy_web.sh 1.3
grep -q -- '--voltar' "$T/log"
echo "deploy_web: tudo certo"
