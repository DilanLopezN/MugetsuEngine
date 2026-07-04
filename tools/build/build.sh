#!/usr/bin/env bash
# Empacotador do Mugetsu (Linux). Gera em dist/:
#   Mugetsu-<ver>.love         código do cliente (SEM assets; build de JOGO por padrão)
#   linux/                     pasta portátil (love + .love + run.sh), se o love existir
#   Mugetsu-<ver>.AppImage     se appimagetool + runtime do LÖVE estiverem disponíveis
#   mugetsu-server             binário Linux do servidor (CGO off)
#   mugetsu-server.exe         binário Windows do servidor (--server-windows)
#   game-assets/               assets otimizados + manifest.json (--assets)
#   server.cfg.example         modelo de configuração de host
#
# Uso:
#   tools/build/build.sh                # build de JOGO (sem editores/admin)
#   tools/build/build.sh --dev          # build de DEV (editores incluídos)
#   tools/build/build.sh --assets       # também gera dist/game-assets otimizado
#   tools/build/build.sh --server-windows
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)" # mugetsu/
VER="$(tr -d '[:space:]' < "$DIR/VERSION" 2>/dev/null || echo 0.0.0)"
DIST="$DIR/dist"
STAGE="$DIST/.stage-client"
GAME=1
DO_ASSETS=0
SRV_WIN=0
for a in "$@"; do
    case "$a" in
        --dev) GAME=0 ;;
        --assets) DO_ASSETS=1 ;;
        --server-windows) SRV_WIN=1 ;;
        *) echo "flag desconhecida: $a"; exit 1 ;;
    esac
done

# NOTA sobre remover editores do pacote (PLANO_BUILD §1.2 "alternativa segura"):
# hoje o main.lua faz require dos editores no topo E usa os readDef deles para
# parsear os catálogos que TODO cliente recebe (S_SPELL_DEFS etc.) — remover os
# arquivos quebraria o boot. A build de jogo usa a FLAG (src/build.lua GAME=true):
# INSERT/editores/comandos de admin ficam inertes, e o servidor continua sendo a
# barreira real (requireAccess). Para strip físico no futuro: extrair os
# readDef/writeDef p/ módulos de codec compartilhados e só então remover a UI.

echo "== Mugetsu build v$VER (GAME=$GAME) =="
mkdir -p "$DIST"

# ---- 1. Mugetsu.love (só código) ----
rm -rf "$STAGE"
mkdir -p "$STAGE"
# copia o código do cliente SEM assets (rsync respeita os padrões do exclude.txt)
rsync -a --exclude-from="$DIR/tools/build/exclude.txt" "$DIR/client/" "$STAGE/"
if [ "$GAME" = 1 ]; then
    printf -- '-- gerado pelo build (tools/build/build.sh)\nreturn { GAME = true }\n' > "$STAGE/src/build.lua"
fi
LOVE_OUT="$DIST/Mugetsu-$VER.love"
rm -f "$LOVE_OUT"
( cd "$STAGE" && zip -9 -q -r "$LOVE_OUT" . )
rm -rf "$STAGE"
echo ">> $(basename "$LOVE_OUT"): $(du -h "$LOVE_OUT" | cut -f1)"

# ---- 2. Pasta portátil Linux (love do sistema + .love) ----
LOVE_BIN="$(command -v love || true)"
if [ -n "$LOVE_BIN" ]; then
    PORT="$DIST/linux"
    rm -rf "$PORT"
    mkdir -p "$PORT"
    cp "$LOVE_OUT" "$PORT/Mugetsu.love"
    cat > "$PORT/run.sh" <<'EOF'
#!/usr/bin/env bash
# Roda o Mugetsu com o LÖVE instalado no sistema (sudo apt install love).
# Coloque a pasta game-assets/ e o server.cfg AO LADO deste script.
cd "$(dirname "$0")"
exec love Mugetsu.love
EOF
    chmod +x "$PORT/run.sh"
    echo ">> dist/linux/ (portátil: precisa do pacote 'love' instalado)"
else
    echo ">> love não encontrado no sistema: pulei a pasta portátil"
fi

# ---- 3. AppImage (opcional: precisa de appimagetool + runtime do LÖVE) ----
APPIMAGETOOL="$(command -v appimagetool || true)"
LOVE_APPIMG="$DIR/tools/build/cache/love.AppImage"
if [ -n "$APPIMAGETOOL" ] && [ -f "$LOVE_APPIMG" ]; then
    echo ">> montando AppImage..."
    APPDIR="$DIST/.appdir"
    rm -rf "$APPDIR"
    "$LOVE_APPIMG" --appimage-extract >/dev/null 2>&1 && mv squashfs-root "$APPDIR"
    cat "$APPDIR/usr/bin/love" "$LOVE_OUT" > "$APPDIR/usr/bin/mugetsu" 2>/dev/null || {
        cp "$LOVE_OUT" "$APPDIR/Mugetsu.love"
    }
    "$APPIMAGETOOL" "$APPDIR" "$DIST/Mugetsu-$VER.AppImage" >/dev/null 2>&1 &&
        echo ">> $DIST/Mugetsu-$VER.AppImage" || echo ">> appimagetool falhou (siga manual no README)"
    rm -rf "$APPDIR"
else
    echo ">> AppImage pulado (baixe love.AppImage p/ tools/build/cache/ e instale appimagetool)"
fi

# ---- 4. Servidor Go ----
echo ">> compilando servidor (linux/amd64)..."
( cd "$DIR/server" && CGO_ENABLED=0 GOOS=linux GOARCH=amd64 \
    go build -buildvcs=false -ldflags "-s -w" -o "$DIST/mugetsu-server" . )
echo ">> dist/mugetsu-server: $(du -h "$DIST/mugetsu-server" | cut -f1)"
if [ "$SRV_WIN" = 1 ]; then
    echo ">> compilando servidor (windows/amd64)..."
    ( cd "$DIR/server" && CGO_ENABLED=0 GOOS=windows GOARCH=amd64 \
        go build -buildvcs=false -ldflags "-s -w" -o "$DIST/mugetsu-server.exe" . )
fi

# ---- 5. Assets otimizados + manifest (opcional; demora com assets grandes) ----
if [ "$DO_ASSETS" = 1 ]; then
    "$DIR/tools/build/optimize_assets.sh"
fi

# ---- 6. server.cfg de exemplo ----
cat > "$DIST/server.cfg.example" <<EOF
# Copie para "server.cfg" ao lado do executável/AppImage do jogo.
host=127.0.0.1
port=7777
EOF

echo "== build v$VER concluído em dist/ =="
