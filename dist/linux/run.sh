#!/usr/bin/env bash
# Roda o Mugetsu com o LÖVE instalado no sistema (sudo apt install love).
# Coloque a pasta game-assets/ e o server.cfg AO LADO deste script.
cd "$(dirname "$0")"
exec love Mugetsu.love
