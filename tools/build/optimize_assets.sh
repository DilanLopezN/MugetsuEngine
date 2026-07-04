#!/usr/bin/env bash
# Gera dist/game-assets/ otimizado a partir de client/assets/:
#   - WAV  -> OGG (ffmpeg; corta ~5-10x o tamanho)
#   - BMP  -> PNG (ffmpeg/ImageMagick; menor e com alpha real)
#   - demais arquivos copiados como estão
# e escreve dist/game-assets/manifest.json (arquivo -> sha256 -> bytes) para o
# launcher/updater incremental (PARTE 2.5 do PLANO_BUILD_E_ONLINE.md).
#
# Uso: tools/build/optimize_assets.sh [--no-convert]
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)" # mugetsu/
SRC="$DIR/client/assets"
OUT="$DIR/dist/game-assets"
CONVERT=1
[ "${1:-}" = "--no-convert" ] && CONVERT=0

FFMPEG="$(command -v ffmpeg || true)"
[ -z "$FFMPEG" ] && { echo "AVISO: ffmpeg não encontrado — copiando sem converter."; CONVERT=0; }

rm -rf "$OUT"
mkdir -p "$OUT"

echo ">> gerando game-assets a partir de $SRC ..."
while IFS= read -r -d '' f; do
    rel="${f#"$SRC"/}"
    dest="$OUT/$rel"
    mkdir -p "$(dirname "$dest")"
    ext="${f##*.}"
    ext="${ext,,}"
    if [ "$CONVERT" = 1 ] && [ "$ext" = "wav" ]; then
        # som: WAV -> OGG (o loader do jogo tenta .ogg primeiro)
        "$FFMPEG" -loglevel error -y -i "$f" -c:a libvorbis -qscale:a 4 "${dest%.*}.ogg" \
            && continue || echo "   (falhou converter $rel — copiando original)"
    elif [ "$CONVERT" = 1 ] && [ "$ext" = "bmp" ]; then
        # imagem: BMP -> PNG... EXCETO tilesets/, que o cliente resolve por nome
        # exato .bmp (converter quebraria); os demais loaders tentam .png antes.
        case "$rel" in
            tilesets/*) : ;; # mantém .bmp
            *)
                "$FFMPEG" -loglevel error -y -i "$f" "${dest%.*}.png" \
                    && continue || echo "   (falhou converter $rel — copiando original)"
                ;;
        esac
    fi
    cp "$f" "$dest"
done < <(find "$SRC" -type f -print0)

echo ">> escrevendo manifest.json ..."
VER="$(cat "$DIR/VERSION" 2>/dev/null || echo 0.0.0)"
{
    echo "{"
    echo "  \"version\": \"$VER\","
    echo "  \"files\": {"
    first=1
    while IFS= read -r -d '' f; do
        rel="${f#"$OUT"/}"
        [ "$rel" = "manifest.json" ] && continue
        sha="$(sha256sum "$f" | cut -d' ' -f1)"
        size="$(stat -c%s "$f")"
        [ "$first" = 1 ] && first=0 || echo ","
        printf '    "%s": { "sha256": "%s", "size": %s }' "$rel" "$sha" "$size"
    done < <(find "$OUT" -type f -print0 | sort -z)
    echo ""
    echo "  }"
    echo "}"
} > "$OUT/manifest.json"

du -sh "$SRC" "$OUT" | awk '{print "   " $2 ": " $1}'
echo ">> pronto: $OUT (com manifest.json)"
