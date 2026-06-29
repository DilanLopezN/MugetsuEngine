#!/usr/bin/env bash
# Sobe o servidor Go e o cliente LÖVE juntos.
# Uso: ./start.sh
set -e

# diretório deste script (lida com espaços no caminho)
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVER_DIR="$DIR/server"
CLIENT_DIR="$DIR/client"

# localizar o go (pode estar no snap)
GO_BIN="$(command -v go || true)"
[ -z "$GO_BIN" ] && [ -x /snap/bin/go ] && GO_BIN=/snap/bin/go
if [ -z "$GO_BIN" ]; then
    echo "ERRO: Go não encontrado. Instale com: sudo snap install go --classic"
    exit 1
fi

# localizar o love
LOVE_BIN="$(command -v love || command -v love2d || true)"
if [ -z "$LOVE_BIN" ]; then
    echo "ERRO: LÖVE não encontrado. Instale com: sudo apt install love"
    exit 1
fi

# subir o Postgres (Docker) e esperar ficar saudável
echo ">> subindo Postgres (docker compose)..."
( cd "$DIR" && docker compose up -d db )
echo ">> aguardando o banco ficar pronto..."
for i in $(seq 1 30); do
    if [ "$(docker inspect -f '{{.State.Health.Status}}' mugetsu-db 2>/dev/null)" = "healthy" ]; then
        echo ">> banco pronto."
        break
    fi
    sleep 1
done

# garantir tilesets (reaproveita os assets do client original se faltarem)
TS_DIR="$CLIENT_DIR/assets/tilesets"
if [ -z "$(ls -A "$TS_DIR"/*.bmp 2>/dev/null)" ]; then
    echo ">> copiando tilesets do client original..."
    mkdir -p "$TS_DIR"
    cp "$DIR/../Client/data files/graphics/tilesets/"*.bmp "$TS_DIR"/ 2>/dev/null || true
fi

# compilar o servidor
echo ">> compilando servidor..."
( cd "$SERVER_DIR" && "$GO_BIN" build -buildvcs=false -o mugetsu-server . )

# encerra qualquer servidor ANTIGO preso na porta 7777 — senão o servidor novo
# não consegue ocupar a porta, morre, e o cliente acaba falando com um binário
# velho (sem persistência de edições). Isso já causou "edição não salva".
echo ">> encerrando servidores antigos (se houver)..."
pkill -f 'mugetsu-server' 2>/dev/null || true
command -v fuser >/dev/null && fuser -k 7777/tcp 2>/dev/null || true
sleep 1

# subir o servidor
# DEV: convidado entra como Creator (acesso total a editores/admin). Em produção,
# deixe MUGETSU_GUEST_ACCESS=0 e dê acesso por conta via MUGETSU_ADMINS=login1,login2.
echo ">> iniciando servidor (porta 7777)..."
( cd "$SERVER_DIR" && MUGETSU_GUEST_ACCESS=5 ./mugetsu-server ) &
SERVER_PID=$!

# encerrar o servidor quando o cliente sair / Ctrl+C
cleanup() {
    echo ""
    echo ">> encerrando servidor (pid $SERVER_PID)..."
    kill "$SERVER_PID" 2>/dev/null || true
    wait "$SERVER_PID" 2>/dev/null || true
}
trap cleanup EXIT INT TERM

# dar um tempinho pro servidor começar a escutar
sleep 1

# confere que o servidor REALMENTE subiu (se a porta estava ocupada ele teria
# morrido) — evita o cliente conectar silenciosamente num servidor zumbi.
if ! kill -0 "$SERVER_PID" 2>/dev/null; then
    echo "ERRO: o servidor não iniciou (porta 7777 ocupada ou erro no boot)."
    echo "      Veja as mensagens acima. Encerre processos 'mugetsu-server' e tente de novo."
    exit 1
fi

# subir o cliente (foreground)
echo ">> iniciando cliente LÖVE..."
"$LOVE_BIN" "$CLIENT_DIR"
