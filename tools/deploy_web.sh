#!/usr/bin/env bash
# Publica a versão do navegador em app.cascapp.com.br, e volta atrás.
#
#   tools/deploy_web.sh 1.73        # baixa o anexo da release v1.73 e publica
#   tools/deploy_web.sh --voltar    # volta à versão que estava no ar antes
#
# Na Pi cada versão tem a sua pasta em `~/cascapp-contas/web/`. O link `current` diz
# qual está no ar, e o `anterior`, para qual voltar. Trocar o link é instantâneo e
# não reinicia nada; `--voltar` duas vezes desfaz a volta.
#
# `WEB_TAR` publica um pacote do disco (`tools/pack_web.sh`) em vez do da release.
# `WEB_HOST` troca o destino do SSH, e `WEB_URL`, o endereço conferido no fim.
#
# ponytail: as versões antigas ficam na Pi (~100 MB cada); apagar à mão se pesar.
set -euo pipefail

HOST="${WEB_HOST:-mammus@100.79.138.96}"
URL="${WEB_URL:-https://app.cascapp.com.br}"
SSH=(ssh -o HostKeyAlias=192.168.0.5 "$HOST")
cd "$(dirname "$0")/.."

falha() {
	echo "deploy_web: $*" >&2
	exit 1
}

# Confere que o site entrega a versão do `current`: o tamanho do pacote que o
# `index.html` anuncia tem de ser o mesmo dos dois lados.
conferir() {
	local esperado visto
	esperado=$("${SSH[@]}" 'grep -o "\"index.pck\":[0-9]*" ~/cascapp-contas/web/current/index.html')
	[ -n "$esperado" ] || falha "o index.html publicado não diz o tamanho do pacote"
	for _ in $(seq 1 10); do
		visto=$(curl -fsS "$URL/" | grep -o '"index.pck":[0-9]*' || true)
		[ "$visto" = "$esperado" ] && return
		sleep 2
	done
	falha "$URL não entrega a versão nova. Para desfazer: tools/deploy_web.sh --voltar"
}

[ $# -eq 1 ] || falha "uso: tools/deploy_web.sh <versão> | --voltar"

if [ "$1" = --voltar ]; then
	"${SSH[@]}" 'set -eu; cd ~/cascapp-contas/web
		alvo=$(readlink anterior) || { echo "deploy_web: não há versão anterior" >&2; exit 1; }
		[ -s "$alvo/index.html" ] || { echo "deploy_web: a pasta $alvo sumiu" >&2; exit 1; }
		saiu=$(readlink current)
		ln -sfn "$alvo" .troca && mv -T .troca current
		ln -sfn "$saiu" anterior
		echo "no ar: $alvo (saiu $saiu)"'
	conferir
	exit 0
fi

versao="$1"
[[ "$versao" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]] || falha "versão inválida: $versao"

tar="${WEB_TAR:-}"
if [ -z "$tar" ]; then
	pasta=$(mktemp -d)
	trap 'rm -rf "$pasta"' EXIT
	gh release download "v$versao" --pattern "cascapp-web-$versao.tar" --dir "$pasta" ||
		falha "a release v$versao não tem a versão web"
	tar="$pasta/cascapp-web-$versao.tar"
fi
[ -s "$tar" ] || falha "não achei $tar"

# A pasta só ganha o nome da versão depois de completa: uma queda no meio do envio
# deixa um `.novo` para trás, e o site como estava.
"${SSH[@]}" "set -eu; versao=$versao"'; cd ~/cascapp-contas/web
	rm -rf .novo && mkdir .novo && tar -C .novo -xf - && gzip -dk .novo/*.gz
	for nome in index.html index.js index.wasm index.pck; do
		[ -s ".novo/$nome" ] || { echo "deploy_web: o pacote veio sem $nome" >&2; exit 1; }
	done
	chmod 755 .novo && chmod 644 .novo/*
	rm -rf "$versao" && mv .novo "$versao"
	saiu=$(readlink current || true)
	ln -sfn "$versao" .troca && mv -T .troca current
	if [ -n "$saiu" ] && [ "$saiu" != "$versao" ]; then ln -sfn "$saiu" anterior; fi
	echo "no ar: $versao (saiu ${saiu:-nada})"' < "$tar"
conferir
