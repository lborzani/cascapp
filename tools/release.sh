#!/usr/bin/env bash
# Prepara uma release: sobe a versão do preset, commita e cria a tag.
#
#   tools/release.sh 1.21      # ou 1.21.1, para uma correção
#
# Não empurra nada. O push da tag é o que dispara `.github/workflows/release.yml`
# — a decisão de publicar —, e continua sendo um comando que alguém digita:
#
#   git push origin HEAD v1.21
#
# Existe porque o bump eram dois campos à mão, e o `version/code` ficou para trás
# (1.20 saiu com code 19). O code é o anterior mais um: ele só precisa subir — o
# Android recusa instalar por cima um APK de code menor. Até a 1.99 ele saía do
# nome (1.21 → 121), o que não deixava número entre a 1.99 (199) e a 2.0 (200).
set -euo pipefail

cd "$(dirname "$0")/.."
preset=export_presets.cfg

falha() {
	echo "release: $*" >&2
	exit 1
}

nova="${1:-}"
[[ "$nova" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]] || falha "uso: tools/release.sh <maior>.<menor>[.<correção>] (ex: 1.21 ou 1.21.1)"

atual=$(grep -oP '(?<=^version/name=")[^"]+' "$preset")
code_atual=$(grep -oP '(?<=^version/code=)\d+' "$preset")
code=$((code_atual + 1))

# `sort -V` compara por número, como o app: 1.9 < 1.10.
if [ "$nova" = "$atual" ] || [ "$(printf '%s\n%s\n' "$atual" "$nova" | sort -V | tail -1)" != "$nova" ]; then
	falha "$nova não é maior que a versão atual ($atual)"
fi
git rev-parse -q --verify "refs/tags/v$nova" >/dev/null && falha "a tag v$nova já existe"
# O changelog vai para o app e para as notas da release (`release.yml`), e sai do
# arquivo **commitado**: a tag aponta para o commit, e a esteira lê de lá.
git show HEAD:CHANGELOG.md 2>/dev/null | grep -qx "## $nova" ||
	falha "falta a seção '## $nova' no CHANGELOG.md commitado — escreva o que muda para quem joga e commite antes"
# Mudança local no preset iria junto no commit da versão sem ninguém ver.
git diff --quiet HEAD -- "$preset" || falha "$preset tem mudanças não commitadas"

sed -i -E \
	-e "s/^version\/name=\".*\"$/version\/name=\"$nova\"/" \
	-e "s/^version\/code=[0-9]+$/version\/code=$code/" \
	"$preset"

# Só o preset: o que mais estiver no índice fica para o commit de quem o pôs lá.
git commit -q -m "chore: versão $nova (code $code)" -- "$preset"
git tag -a "v$nova" -m "v$nova"

echo "versão $nova (code $code) commitada e marcada como v$nova na branch $(git branch --show-current)."
echo "para publicar: git push origin HEAD v$nova"
