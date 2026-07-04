# Melhorias da engine — feitas e sugeridas

> Gerado na revisão de performance de jul/2026. A primeira seção é o que JÁ foi
> corrigido nesta passada; o resto é backlog sugerido, por prioridade.

## ✅ Corrigido nesta revisão (performance)

Todos eram custos em **caminhos quentes** (executados a cada dano, acerto ou passo):

| Problema | Antes | Agora |
| --- | --- | --- |
| `domainMapDmgReduce` (roda em TODO dano) | varria os 350 spellDefs por hit | índice `mapDmgReduce` pré-computado (O(1)) |
| `comboAdjust` (roda em TODO acerto de spell) | varria o catálogo 2x por acerto | índice `comboIndex[spellNum]` pré-computado |
| `domainBlocked` (roda em TODO passo) | 2 varreduras de TODOS os players do servidor | varre só os players do MAPA |
| `auraSlowOn`/Mugen (roda em TODO passo) | varria todos os players | só os do mapa |
| `domainAreaDmgReduce` (todo dano) | todos os players | só os do mapa |
| `domainOwnersIn`, `resolveDomainClash`, `castSimpleDomain` | todos os players | só os do mapa |

Os índices são reconstruídos no boot e a cada save de spell (`rebuildSpellIndexes`).
Com isso, o custo de combate/movimento passa a escalar com o TAMANHO DO MAPA,
não com o total de jogadores online — alinhado ao interest management do `toMap`.

---

## 🔴 Alta prioridade (fazer antes de abrir ao público)

1. **TLS no transporte** — login/senha trafegam em texto puro (PLANO_BUILD §3.3).
   `crypto/tls` no listener + luasec no cliente, ou stunnel/WireGuard na v1.
2. **bcrypt/argon2 nas senhas** — hoje SHA-256+salt.
3. **Banlist por IP/conta + limite de conexões por IP** — anti-abuso básico.
4. ~~**Autosave periódico do mundo**~~ — FEITO: o `combatTick` roda `persistPlayer`
   (async) p/ cada logado a cada 2min (`autosaveMs` em combat.go); um crash perde
   no máximo ~2min. Coberto por `TestAutosavePersistsLoggedPlayers`.
5. **Cancelar cast ao tomar dano/andar** — hoje o cast time continua andando e
   atirando mesmo se o conjurador for interrompido (design do VB6, mas explorável).

## 🟠 Performance (próximos ganhos reais)

6. **SpriteBatch nos tiles (cliente)** — o `Render.drawLower/Upper` faz um draw
   call POR TILE por camada. Um `love.graphics.newSpriteBatch` por tileset,
   reconstruído quando a câmera muda de região, corta centenas de draw calls por
   frame — é o maior ganho de FPS disponível.
7. **Atlas de sprites/animações** — juntar os PNGs pequenos em spritesheets
   (menos I/O, menos texturas, melhor GPU cache). Casa com o `optimize_assets.sh`.
8. **Índice espacial de NPCs por mapa** — `tileOccupied`/alvo de spells varrem a
   lista inteira de NPCs do mapa; um grid hash (tile→entidades) deixa O(1).
   Só vale quando houver mapas com centenas de NPCs.
9. **Throttle dos ticks por mapa vazio** — `npcTick`/`resourceTick` pulam mapas
   sem jogadores? Conferir; se não, pular economiza CPU de mundo ocioso.
10. **Delta de vitals** — `vitalsPacket` inteiro a cada mudança; um formato
    delta (só HP ou só MP) corta banda em lutas intensas. Baixa urgência.

## 🟡 Gameplay / sistemas (pendências dos roadmaps)

11. **Targeting explícito** (`STarget` do NIP) — hoje o alvo é implícito
    (primeiro na reta). Clique para travar alvo + highlight.
12. **Party**: EXP por distância/level, buffs de grupo (roadmap Fase 8).
13. **Organizações**: janela de membros, cargos múltiplos, orgs editáveis.
14. **Tiles pendentes do VB6**: ITEM (spawn no chão ✓ conferir), Key/KeyOpen
    parcial, shops por tile.
15. **War/torneio/exame Chunin** — sistemas de evento do NIP original.
16. **Dojutsu no editor in-game** — o catálogo tem editor próprio, mas a lista
    do INSERT não mostra ("dojutsu" está no pickEditor e fora do EDITORS).
17. **Slow em NPCs (Mugen)** — a aura só afeta players; a cadência da IA dos
    NPCs poderia respeitar o slow também.
18. **Filtro de aliados** — aura Mugen e DoT de domínio atingem QUALQUER outro
    player (sem checar party/duelo). Decidir a regra e aplicar.

## 🟢 UX / GUI (roadmap Fase 9 restante)

19. **Minimapa** (`picSSMap`) — canvas pequeno com os tiles + pontos de players.
20. **Tela de login**: créditos, seleção de elemento, campo "Servidor" (o
    server.cfg já existe; um campo na UI fecha o ciclo).
21. **Tooltips nas janelas de loja/banco/troca** — inventário/equip/hotbar já
    têm; faltam essas três (mesmo `tipinfo.lua`, ~10 linhas cada).
22. **Diálogo de NPC** (`picFalaNPC`) — janela de conversa com retrato.
23. **Barra de cast** — cast time hoje é invisível para o alvo; uma barrinha
    sobre o conjurador deixa o PvP legível.
24. **Indicador de desaceleração** — ícone/borda azulada enquanto sob Mugen
    (hoje só a mensagem de texto ao entrar).

## 🔵 Build / distribuição (PLANO_BUILD F2.5+)

25. **CDN dos assets** (R2/B2) + launcher/updater incremental, ou itch+butler.
26. **CI (GitHub Actions)** gerando Release com os artefatos do tools/build.
27. **Strip físico dos editores no pacote de jogo** — exige extrair os
    readDef/writeDef p/ módulos de codec compartilhados (nota no build.sh).
28. **options.ini do servidor** (Game_Name, MOTD, porta) — Fase 2.2 do roadmap.
29. **Métricas** — expor contadores (online, pacotes/s, tempo de tick) num
    endpoint/log estruturado; pprof habilitável por env para caçar gargalo real.

---

### Como priorizar (sugestão)

- **Pré-lançamento fechado:** 1–5 (segurança/robustez).
- **FPS/escala:** 6 (SpriteBatch) primeiro — maior retorno por esforço.
- **Sensação de jogo:** 11, 23, 21, 19.
- **Operação:** 25–26 quando for distribuir de verdade.
