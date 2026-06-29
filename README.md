# Mugetsu — engine nova (Go + LÖVE2D)

Reescrita moderna da engine NIP (Eclipse Origins). Servidor em **Go**, cliente em **Lua/LÖVE2D**.
Esta primeira fatia entrega o **editor de mapa** funcional ligado ao servidor.

## Como rodar

```bash
./start.sh
```

Sobe o **Postgres** (Docker), o servidor Go (porta **7777**) e o cliente LÖVE. Ao fechar a
janela do cliente (ou Ctrl+C), o servidor é encerrado; o banco fica de pé (pare com
`docker compose down`).

Requisitos:
- **Go** (`/snap/bin/go` ou no PATH) — `sudo snap install go --classic`
- **LÖVE 11.x** — `sudo apt install love`
- **Docker + Compose** (para o Postgres)

## Persistência (PostgreSQL)

A persistência é em **PostgreSQL** (contas, personagens e mapas), via `docker-compose.yml`
(serviço `db`, porta **55432** no host p/ não conflitar). O servidor conecta na DSN
`MUGETSU_DB` (padrão `postgres://mugetsu:mugetsu@localhost:55432/mugetsu`).

Otimizações p/ MMORPG (a persistência não trava o loop do jogo):
- **Mapas pré-carregados** em memória no boot; runtime lê da memória, **save assíncrono** no banco.
- **Login/registro em goroutines worker** (I/O de banco fora do loop do ator); o resultado
  volta como comando. Posição do personagem salva no logout.
- Camada `Store` (interface): `PgStore` (Postgres) em produção, `MemStore` (memória) nos testes
  — então `go test` roda **sem precisar do banco**. O teste do Postgres real é gated por `MUGETSU_DB`.

Tabelas: `accounts(login, pass_hash, salt, secret, char_name, char_data JSONB)` e
`maps(num, data JSONB)`. Senha com **SHA-256 + salt**.

Sem o servidor/banco, o cliente abre em **modo offline** (edição local; F2 não persiste).

## Estrutura

```
mugetsu/
  start.sh              # sobe servidor + cliente
  server/               # servidor Go (multiplayer)
    protocol.go         # Buffer + IDs de pacote + framing (porta do clsBuffer.cls)
    world.go            # Map/Tile + colisão + (de)serialização + persistência JSON async
    player.go           # Player (entidade) + Client (escrita não-bloqueante)
    account.go          # modelo conta/personagem (+vitals) + hash de senha
    npc.go              # definições de NPC + spawn por tile + pacotes
    combat.go           # vitals, IA de NPC, ataque/dano/morte/exp, regen
    store.go            # interface Store + MemStore (memória, p/ testes)
    db.go               # PgStore: persistência em PostgreSQL (pgx) + migração
    game.go             # ATOR do mundo: estado, comandos, tick, interest por mapa
    server.go           # TCP accept + leitura -> comandos
    main.go             # bootstrap (conecta Postgres)
    server_test.go      # testes com MemStore (sem banco)
    db_test.go          # testes de integração Postgres (gated por MUGETSU_DB)
  docker-compose.yml    # Postgres (porta 55432)
  client/               # cliente LÖVE
    main.lua            # bootstrap, modos jogo/editor, handlers de rede
    conf.lua
    src/buffer.lua      # espelha protocol.go (love.data.pack)
    src/net.lua         # TCP via LuaSocket, não-bloqueante
    src/packets.lua     # IDs (batem com o servidor)
    src/mapdata.lua     # Map/Tile + (de)serialização + resize (espelha world.go)
    src/gfx.lua         # loader de BMP com color-key no pixel (0,0), compartilhado
    src/tileset.lua     # tilesets (usa gfx)
    src/camera.lua      # câmera em tela cheia (segue player / scroll livre)
    src/player.lua      # personagem jogável (anda, anima, colisão)
    src/render.lua      # render das camadas + animação de autotiles
    src/autotile.lua    # autotiling (port do BltAutotile, 4 quadrantes 16px)
    src/widgets.lua     # mini GUI (botões, campos de texto)
    src/adminmenu.lua   # menu de editores (Insert) — picAdmin
    src/editor.lua      # editor de mapa (painel à esquerda)
    src/mapprops.lua    # janela de propriedades do mapa (frmMapProperties)
    assets/tilesets/    # tilesets reaproveitados do client original
    assets/characters/  # sprites de personagem reaproveitados
```

## Combate, NPCs e vitals (Fase 6)

- **NPCs** spawnam dos tiles **NpcSpawn** do mapa (atributo no editor: `Data1` = nº do NPC).
  Catálogo inicial: Bandido, Lobo, Aldeão (sprites reaproveitados). O mapa inicial já vem
  **semeado com inimigos** numa instalação nova.
- **IA no tick do servidor** (30Hz, com throttle): NPCs agressivos perseguem e atacam quem
  chega perto; morrem e **respawnam**; só mapas com jogadores são simulados (otimização).
- **Combate**: ataque com **ESPAÇO** (ou Ctrl) na direção que você está virado. Dano,
  morte do NPC, **EXP e level up**, regeneração de HP/MP. NPC mata o jogador → respawn na vila.
- **Cliente**: NPCs renderizados (sprite/nome/**barra de HP**), **HUD de HP/MP/EXP**, animação
  de ataque e **números de dano flutuantes**. Render de todas as entidades ordenado por Y.
- Vitals/level/exp/posição **persistem no Postgres** (voltam no próximo login).

## Contas, login e personagens (Fase 3)

Ao abrir o cliente (online) aparece a **tela de login** (~frmMenu):

- **Criar Conta** → login, senha e senha secreta. (Senha guardada com **hash SHA-256 + salt**,
  melhoria sobre o texto puro do VB6.)
- **Entrar** → se a conta ainda não tem personagem, abre a **criação de personagem**
  (nome, sexo, classe, vila e sprite com preview); se já tem, entra direto no jogo.
- **Convidado** → entra na hora, sem conta (efêmero, não salva).

A **posição do personagem é persistida**: ao deslogar, o mapa/x/y/direção são salvos na conta
(`server/data/accounts/<login>.json`) e restaurados no próximo login. Login duplicado da mesma
conta é bloqueado.

## Servidor multiplayer (otimizado, não é port 1:1 do VB6)

O servidor Go foi feito para MMORPG, com melhorias sobre o engine original:

- **Modelo ator**: UMA goroutine (`game.go`) é dona de todo o estado dos jogadores e processa
  comandos + um tick fixo (30 Hz). Sem locks, sem race conditions (o VB6 era single-thread global).
- **Escrita não-bloqueante por cliente** (`player.go`): cada conexão tem uma fila bufferizada e
  uma goroutine de escrita. Um cliente lento é dropado, nunca trava o mundo (o VB6 enviava síncrono).
- **Interest management por mapa**: broadcast só para quem está no mesmo mapa — O(jogadores no mapa)
  em vez de varrer todos os 200 slots.
- **Movimento autoritativo no servidor** com **predição no cliente** (anda na hora, o servidor
  corrige se inválido via `S_PLAYER_XY`). Colisão (BLOCKED/RESOURCE/DirBlock), warp de borda e
  tiles de Warp são resolvidos no servidor.
- **Save de mapa assíncrono**: o JSON é serializado no loop e gravado em disco em background.

Multiplayer: vários clientes veem uns aos outros andando (nome acima do personagem, render
ordenado por Y entre as camadas baixas e o fringe). Rode `./start.sh` em terminais diferentes
para abrir vários clientes.

## Protocolo

Igual ao original: TCP com enquadramento `[uint32 LE tamanho][uint32 LE id][payload]`,
little-endian, strings = `[int32 len][bytes UTF-8]`. A serialização do mapa é idêntica ao
`MapCache_Create` do servidor VB6.

## Experiência (igual ao NIP)

- Ao abrir, você está **no jogo**: o mapa preenche a **tela inteira** e você anda com o
  personagem (sprite reaproveitado do client original); a câmera segue você.
- **INSERT** abre o **menu de editores** (Mapa, Item, NPC, Magia, Loja, Recurso, Animação) —
  igual ao painel admin do Eclipse. Por enquanto só o **Mapa** está implementado.
- O editor de mapa tem os **tilesets num painel à esquerda** com os controles de camada,
  atributos, propriedades e salvar — o mapa fica em tela cheia à direita.
- Mapa novo já nasce do tamanho da tela (40×22) e pode ser redimensionado nas Propriedades.
- **Autotiling** (camada Autotile) e **autotiles animados** (água) já funcionam.

### Lógica de mapa fiel ao Eclipse
- **Camadas Fringe/Fringe2 desenham POR CIMA do personagem** → topo de árvore/telhado cobre o
  player (efeito de passar por trás). Ordem: camadas baixas → entidades → fringe.
- O tile **(0,0)** de cada tileset é tratado como **vazio/transparente** (convenção Eclipse).
- **Colisão**: tile `Bloqueio` e `Recurso` barram; **bloqueio direcional (DirBlock)** por aresta.
- **Warp de borda**: andar pra fora do mapa com um link (Cima/Baixo/Esq/Dir nas Propriedades)
  leva ao mapa vizinho, entrando pelo lado oposto.
- No editor, modo **Bloqueio**: clique nas bordas do tile pra bloquear direções (linhas vermelhas).
- **Atributos com dados** (Data1-3): ao escolher Warp/Item/NpcSpawn/Loja/Recurso/Cura/etc. aparecem
  campos no painel (ex.: Warp → Mapa/X/Y). Os valores são gravados no tile ao pintar.
- **Warp funciona**: pisar num tile de Warp leva ao mapa/posição de destino (Data1=mapa, Data2=X, Data3=Y).

### Modo JOGO
| Tecla | Ação |
|---|---|
| **WASD / setas** | anda com o personagem |
| **INSERT** | abre o menu de editores |
| **ESC** | sai |

### Menu de editores (Insert)
- Clique em **Mapa** para abrir o editor de mapa. **INSERT/ESC** fecha.

### Editor de mapa
| Tecla / Mouse | Ação |
|---|---|
| **LMB** (mapa) | pinta o tile/seleção na camada atual |
| **RMB** (mapa) | apaga o tile / limpa o atributo |
| **LMB** (tileset, painel esquerdo) | seleciona tile (arraste = região) |
| **roda do mouse** (tileset) | rola o tileset |
| Botões do painel | camada, Camadas/Atributos, Propriedades, Preencher, Limpar, Salvar |
| **WASD / setas** | move a câmera (scroll livre) |
| **1–6** | camada (Ground, Autotile, Mask, Mask2, Fringe, Fringe2) |
| **TAB** | alterna Camadas / Atributos / Bloqueio |
| **, .** | troca o tileset |
| **G / B** | grade / overlay de atributos |
| **+ / −** | troca de mapa |
| **F2** | **salva** no servidor (persiste em `server/data/maps`) |
| **INSERT / ESC** | volta ao jogo |

> Para autotiling de verdade use um tileset no formato autotile (96px de largura, ou 384px
> se animado). Pinte na camada **Autotile** (tecla 2).

## Próximos passos (ver ROADMAP_ENGINE_NOVA.md)

- Janela de propriedades do mapa (nome, música, clima, moral, links N/S/L/O, bootmap, NPCs).
- Autotiling (camada Autotile) e tiles animados.
- Colocar NPC spawns / resources / warps visualmente.
- Login/conta, render de personagens, movimento — depois os demais sistemas.
