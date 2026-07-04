# Plano de refatoração do cliente — tirar o `main.lua` do teto do LuaJIT (visando performance)

> Objetivo: eliminar os limites rígidos que o `main.lua` já encostou (200 locals
> no chunk principal + 60 upvalues no handler de pacotes) e, no mesmo movimento,
> ganhar performance real no caminho quente (dispatch de rede e loop de frame).
> Não é urgente para o jogo rodar hoje — é para **destravar features futuras** e
> **cortar custo por frame/por pacote**.

## 1. Diagnóstico (medido em jul/2026)

`mugetsu/client/main.lua`:

| Métrica | Valor | Limite do LuaJIT | Situação |
| --- | --- | --- | --- |
| Linhas | 2039 | — | arquivo faz coisa demais |
| Slots de `local` no chunk principal | ~200 | **200** | **no teto** |
| `require("src.…")` inline (contorno) | 99 | — | lookup por chamada, alguns em caminho quente |
| Ramos do handler `onMessage` (`if/elseif id ==`) | 81 | — | dispatch **O(n)** linear por pacote |
| Upvalues capturados por `onMessage` | ~60 | **60** | **no teto** |

Sintoma já visto: ao adicionar o clã, `local ClanEditor = …` estourou
`main function has more than 200 local variables` e capturar `clanEditor` no
handler estourou `function at line 323 has more than 60 upvalues`. Os contornos
(inline `require` + guardar a instância em `ClanDB.editor`) funcionam mas
**empurram o problema pra frente** e cobram um custo por chamada.

### Por que isso também é performance, não só arrumação

1. **Dispatch de pacotes O(n).** `onMessage` compara `id` contra até 81 ramos em
   ordem. Um pacote cujo handler está no fim (ex.: catálogos, que chegam no
   login) percorre dezenas de comparações. Trocar por **tabela `id → função`** é
   O(1) e ainda quebra a função gigante, matando o limite de 60 upvalues.
2. **`require` inline em caminho quente.** Cada `require("src.x")` faz um lookup
   em `package.loaded` por chamada. Em `love.draw`/`love.update` (rodam ~60x/s) e
   em handlers de mouse isso soma. Com o estado em módulos, viram upvalues locais
   (custo zero).
3. **Menos pressão de registrador/upvalue** deixa o JIT do LuaJIT trabalhar
   melhor em funções menores e focadas do que num paredão de 700 linhas.

## 2. Princípio da solução

Tirar do **chunk principal** (a "função implícita" do arquivo) dois grandes
grupos que hoje ocupam locals e são capturados como upvalues:

- **A) o dispatch de rede** (`onMessage` + os `send*`), e
- **B) o estado do mundo** (`map`, `player`, `npcs`, `remotePlayers`, catálogos, editores).

Cada grupo que sai vira um **módulo** (`local` do módulo, não do `main`), e o
`main.lua` fica só como *cola* (callbacks do LÖVE chamando os módulos).

## 3. Fases (incrementais, cada uma compila e roda sozinha)

### Fase 0 — Baseline e rede de segurança (0,5 dia)
- Anotar FPS e tempo de frame atuais (habilitar um contador simples no HUD debug).
- Garantir o teste headless de carga (`stub love` que dá `require` em todos os
  módulos) rodando em CI/local — pega erro de "passou do limite" na hora.
- Congelar o comportamento: nenhuma mudança de lógica nas fases 1–4, só mover código.

### Fase 1 — Extrair o dispatch de rede → `src/net/dispatch.lua` (1–2 dias) ⭐ maior ganho
Move `onMessage` e os builders `send*` para um módulo com **tabela de handlers**:

```lua
-- src/net/dispatch.lua
local P = require("src.packets")
local H = {}                       -- [id] = function(ctx, b) ... end
H[P.S_HELLO_OK]   = function(ctx, b) ... end
H[P.S_CLAN_DEFS]  = function(ctx, b) ... end
-- ...
local Dispatch = {}
function Dispatch.handle(ctx, id, b)   -- O(1)
  local fn = H[id]
  if fn then fn(ctx, b) else logf("pacote %d sem handler", id) end
end
return Dispatch
```

- `ctx` é uma tabela com as referências que os handlers precisam (o "State" da
  Fase 2, ou temporariamente uma tabela montada no `main`).
- Ganho imediato: `onMessage` (81 ramos, ~60 upvalues) **some do `main.lua`**;
  o limite de upvalues deixa de existir; dispatch vira O(1).
- Risco baixo: é mover blocos `elseif` para entradas de tabela, 1:1.

### Fase 2 — Extrair o estado do mundo → `src/state.lua` (1–2 dias)
Um módulo que guarda o que hoje são ~40 locals de topo:

```lua
-- src/state.lua
return {
  map = nil, mapNum = 1, player = nil,
  npcs = {}, remotePlayers = {},
  targetIdx = 0, targetName = "",
  -- catálogos e editores entram aqui ou num sub-registro
}
```

- `main.lua` e os handlers passam a ler/escrever `State.map`, `State.player`…
- Libera dezenas de slots no chunk principal de uma vez.
- Faça em lotes pequenos (ex.: primeiro `map/mapNum/player`, depois entidades,
  depois alvo) para cada commit continuar rodando.

### Fase 3 — Registro de editores (0,5–1 dia)
Hoje são ~15 locals (`npcEditor, itemEditor, spellEditor, …`) **+ ~15 ramos**
repetidos em `love.draw`, `mousepressed`, `keypressed`, etc. Trocar por tabela:

```lua
-- src/editors.lua : registry { id = { new=…, mode="npc" } }
local Editors = require("src.editors")   -- Editors.active(mode) -> instância
```

E os callbacks do LÖVE viram um loop:
```lua
local ed = Editors.byMode[mode]
if ed then ed:draw(); return end
```

- Remove ~15 locals **e** ~60 linhas de `if mode == "x" then xEditor:… end`
  espalhadas por 6 callbacks. Adicionar um editor novo (como o clã) passa a ser
  **1 entrada na tabela**, sem tocar em `main.lua`.

### Fase 4 — Matar os `require` inline do caminho quente (0,5 dia)
Com o estado já em módulos, os 99 `require("src.x")` inline em `love.draw`/
`love.update`/handlers de mouse viram upvalues locais do módulo (`local Options =
require(...)` no topo do *módulo*, não do `main`). Custo de lookup por frame → 0.

### Fase 5 — Ganhos de performance de render (do `MELHORIAS.md`, 2–4 dias)
Com o `main` enxuto, atacar o backlog de FPS que já está mapeado:
- **#6 SpriteBatch nos tiles** — hoje `Render.drawLower/Upper` faz 1 draw call
  por tile por camada; um `SpriteBatch` por tileset reconstruído quando a câmera
  muda de região corta centenas de draw calls/frame. **Maior retorno por esforço.**
- **#7 Atlas de sprites/animações** — menos texturas/IO, melhor cache de GPU.
- **#8 Índice espacial de NPCs por mapa** (grid tile→entidades) — O(1) em vez de
  varrer a lista.
- **#9 Throttle de ticks de mapa vazio** e **#10 delta de vitals** — CPU/banda.

## 4. Ordem recomendada e esforço

| Fase | O que resolve | Esforço | Prioridade |
| --- | --- | --- | --- |
| 0 | baseline + teste de carga | 0,5d | fazer primeiro |
| 1 | limite de 60 upvalues + dispatch O(1) | 1–2d | **alta** |
| 2 | limite de 200 locals | 1–2d | **alta** |
| 3 | editores viram tabela (menos locals/branches) | 0,5–1d | média |
| 4 | tira require inline do caminho quente | 0,5d | média |
| 5 | FPS de render (SpriteBatch etc.) | 2–4d | alta (separada) |

Fases 1 e 2 sozinhas já **removem os dois tetos** e dão folga para features novas.

## 5. Riscos e como mitigar
- **Regressão silenciosa ao mover código.** Mitigar: mover 1:1 (sem "melhorar"
  lógica na mesma passada), commits pequenos, e o teste headless de carga a cada
  commit. Rodar o cliente de fato (`start.sh`) ao fim de cada fase e exercitar:
  login, criar personagem (classe+clã), abrir cada editor, andar/atacar, minimapa.
- **`ctx`/`State` virar um "god object".** Mitigar: agrupar por assunto
  (world, net, ui) em vez de uma tabela única gigante.
- **Ordem de `require` / dependência circular.** Mitigar: módulos de dados
  (`state`, `packets`) não devem dar `require` em módulos de UI; a cola fica no
  `main`.

## 6. Métricas de sucesso
- `luajit -bl main.lua /dev/null` sem erro **e** com folga: chunk principal
  bem abaixo de 200 locals; nenhuma função acima de ~40 upvalues.
- Adicionar um editor novo = 1 entrada de tabela, **0 edição em `main.lua`**.
- Tempo de processamento de pacote de catálogo (login) medível e menor (dispatch
  O(1)).
- FPS estável em mapa cheio após a Fase 5 (meta: sem quedas de draw-call por tile).

## 7. Escopo explícito
- **Não** muda o protocolo de rede nem o servidor.
- **Não** muda gameplay — é refatoração de estrutura + performance.
- Cada fase é independente e reversível; dá para parar depois da 1+2 (que já
  resolvem o problema relatado) e deixar 3–5 para depois.
