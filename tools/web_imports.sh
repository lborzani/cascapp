#!/usr/bin/env bash
# Prepara a importação para o pacote da web sair menor. Roda antes do `--import`, e só
# num checkout descartável (a esteira `release-web.yml`): muda arquivos `.import` do
# repositório, e o APK continua com os originais.
set -euo pipefail

cd "$(dirname "$0")/.."
# Pasta que ainda não existe na tag exportada não é erro.
shopt -s nullglob

# O Brotli comprime a cena crua bem melhor do que a já comprimida pelo Godot.
config="${XDG_CONFIG_HOME:-$HOME/.config}/godot"
mkdir -p "$config"
cat > "$config/editor_settings-4.7.tres" <<'FIM'
[gd_resource type="EditorSettings" format=3]

[resource]
filesystem/on_save/compress_binary_resources = false
FIM

# As pistas não fazem sombra (`kart_match.gd`), então a malha só de sombra sobra.
sed -i 's|^meshes/create_shadow_meshes=true|meshes/create_shadow_meshes=false|' assets/kart/tracks/*.glb.import

# WebP com perda nas texturas grandes. Ficam de fora os tacos, as mesas e o entalhe dos
# Pioneiros: neles o alfa é dado do shader, e a perda estraga a cor embaixo dele.
sed -i -e 's|^compress/mode=0|compress/mode=1|' -e 's|^compress/lossy_quality=.*|compress/lossy_quality=0.9|' \
	$(ls assets/boards/*.png.import | grep -v pioneer_inlay) \
	assets/bowling/*.png.import assets/bowling/skins/*.png.import \
	assets/pool/*.png.import assets/volley/balls/*.png.import
