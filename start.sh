#!/usr/bin/env bash
# Sobe o servidor Go e o cliente LÖVE juntos.
# Uso: ./start.sh
set -e

# diretório deste script (lida com espaços no caminho)
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVER_DIR="$DIR/server"
CLIENT_DIR="$DIR/client"
AI_DIR="$DIR/ai_services"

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

NODE_BIN="$(command -v node || true)"
NPM_BIN="$(command -v npm || true)"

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

echo ">> encerrando ai_services antigos (se houver)..."
pkill -f "$AI_DIR/src/server.js" 2>/dev/null || true
pkill -f 'mugetsu-ai-services' 2>/dev/null || true
command -v fuser >/dev/null && fuser -k 8787/tcp 2>/dev/null || true
sleep 1

AI_PID=""
if [ -d "$AI_DIR" ]; then
    if [ -z "$NODE_BIN" ]; then
        echo ">> AVISO: Node.js não encontrado; AI Help ficará indisponível."
    else
        if [ ! -d "$AI_DIR/node_modules" ]; then
            if [ -z "$NPM_BIN" ]; then
                echo ">> AVISO: npm não encontrado; não consegui instalar ai_services."
            else
                echo ">> instalando dependências do ai_services..."
                if ! ( cd "$AI_DIR" && "$NPM_BIN" install ); then
                    echo ">> AVISO: npm install falhou; AI Help ficará indisponível."
                fi
            fi
        fi
        if [ -d "$AI_DIR/node_modules" ]; then
            echo ">> iniciando ai_services (porta 8787)..."
            if [ -n "$NPM_BIN" ]; then
                ( cd "$AI_DIR" && "$NPM_BIN" start ) &
            else
                ( cd "$AI_DIR" && "$NODE_BIN" src/server.js ) &
            fi
            AI_PID=$!
        fi
    fi
fi

# subir o servidor
# DEV: convidado entra como Creator (acesso total a editores/admin). Em produção,
# deixe MUGETSU_GUEST_ACCESS=0 e dê acesso por conta via MUGETSU_ADMINS=login1,login2.
echo ">> iniciando servidor (porta 7777)..."
( cd "$SERVER_DIR" && MUGETSU_GUEST_ACCESS=5 ./mugetsu-server ) &
SERVER_PID=$!
CLIENT_PID=""

# encerrar processos quando os clientes saírem / Ctrl+C
cleanup() {
    echo ""
    if [ -n "$CLIENT_PID" ]; then
        echo ">> encerrando cliente principal (pid $CLIENT_PID)..."
        kill "$CLIENT_PID" 2>/dev/null || true
        wait "$CLIENT_PID" 2>/dev/null || true
    fi
    if [ -n "$AI_PID" ]; then
        echo ">> encerrando ai_services (pid $AI_PID)..."
        kill "$AI_PID" 2>/dev/null || true
        wait "$AI_PID" 2>/dev/null || true
    fi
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

# sobe o cliente principal como o fluxo antigo do start.sh, e abre o segundo
# cliente via client.sh para teste multiplayer.
echo ">> iniciando cliente principal LÖVE..."
"$LOVE_BIN" "$CLIENT_DIR" &
CLIENT_PID=$!
sleep 1

echo ">> iniciando segundo cliente via client.sh..."
"$DIR/client.sh"
