#!/usr/bin/env bash
# Abre um SEGUNDO cliente (como convidado) para testar multiplayer, conectando no
# servidor que já está rodando (suba antes com ./start.sh).
#
# Uso:
#   ./client.sh             -> convidado "Tester2", sprite 1
#   ./client.sh Bob         -> convidado "Bob",     sprite 1
#   ./client.sh Bob 5       -> convidado "Bob",     sprite 5
set -e

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CLIENT_DIR="$DIR/client"

# localizar o love
LOVE_BIN="$(command -v love || command -v love2d || true)"
if [ -z "$LOVE_BIN" ]; then
    echo "ERRO: LÖVE não encontrado. Instale com: sudo apt install love"
    exit 1
fi

# avisa se o servidor não parece estar de pé na 7777
if command -v ss >/dev/null 2>&1 && ! ss -ltn 2>/dev/null | grep -q ':7777'; then
    echo ">> AVISO: ninguém escutando na porta 7777."
    echo "   Suba o servidor + 1º cliente com ./start.sh antes de abrir este."
fi

NAME="${1:-Tester2}"
SPRITE="${2:-1}"
echo ">> abrindo 2º cliente — convidado '$NAME' (sprite $SPRITE)..."
MUGETSU_GUEST=1 MUGETSU_NAME="$NAME" MUGETSU_SPRITE="$SPRITE" "$LOVE_BIN" "$CLIENT_DIR"
