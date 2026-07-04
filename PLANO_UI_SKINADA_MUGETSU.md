# Plano: Sistema de UI Skinada e Editavel da Engine Mugetsu

## Objetivo

Implementar um sistema de UI proximo ao client VB6 antigo, com GUIs skinadas por imagem, mas adaptado ao cliente LÖVE atual. O sistema deve permitir trocar aparencia e editar posicoes/tamanhos de janelas, botoes, barras e paineis sem precisar reescrever cada tela manualmente.

Importante: o objetivo nao e apenas copiar a engine antiga. A UI da Mugetsu deve ser **melhor e mais otimizada que a VB6**, mantendo o charme visual das GUIs skinadas, mas com arquitetura moderna, responsiva, cache eficiente, edicao visual, fallback seguro e menos retrabalho por tela.

O resultado esperado e:

- usar assets em `assets/gui/...` como fonte visual principal;
- manter fallback procedural atual para telas sem skin pronta;
- permitir editar layouts visualmente dentro da engine;
- permitir usar assets gerados pelo AI Helper em abas como `GUI`;
- migrar HUD, inventario, personagem, hotbar, banco, loja, trade, menus e editores em fases seguras;
- preservar compatibilidade com resolucoes diferentes e com o fluxo multiplayer atual.

## Principios de Melhoria Sobre a Engine Antiga

1. **Skin visual sem travar layout**: na engine antiga, muitas GUIs eram imagens fixas com coordenadas rigidas. Na Mugetsu, imagem e layout devem ser separados.
2. **Responsivo por padrao**: janelas e HUD devem funcionar bem em 1280x720, 1366x768, 1920x1080 e fullscreen, sem depender de uma resolucao unica.
3. **Cache agressivo**: imagens, quads, nove-slices e fontes devem ser carregados uma vez e reutilizados.
4. **Fallback seguro**: se um asset sumir ou quebrar, a UI deve cair para o Skin procedural atual, nunca crashar o jogo.
5. **Edicao visual real**: o usuario deve posicionar, redimensionar e trocar skins dentro da engine, sem editar Lua manualmente.
6. **Menos duplicacao**: telas diferentes devem compartilhar componentes (`Window`, `Button`, `Slot`, `Bar`) em vez de cada uma redesenhar retangulos proprios.
7. **Estados consistentes**: hover, pressed, active, disabled e focused devem funcionar igual em toda a engine.
8. **Texto dinamico acima do asset**: evitar depender de imagens com texto embutido, porque isso quebra traducao, resolucao e dados variaveis.
9. **UI orientada a dados**: layouts e temas em manifests, logica de jogo em Lua, assets em pastas de skin.
10. **Performance previsivel**: nada de varrer diretorios, recriar quads ou recalcular layout pesado dentro de todo `draw` sem cache.

## Metas de Otimizacao

### Render

- Precarregar tema ativo no boot ou na primeira abertura de tela.
- Cachear `Image`, `Quad` e dados de nine-slice por `assetId`.
- Nao criar `newQuad` dentro de loops de draw; criar no carregamento ou no primeiro uso e reusar.
- Usar `love.graphics.setScissor` apenas quando necessario para texto/preview.
- Agrupar desenhos por componente quando possivel, evitando troca excessiva de shader/color-key.
- Manter fallback procedural leve para debug e assets ausentes.

### Layout

- Resolver anchors somente quando a tela abre, quando a janela muda de tamanho, ou quando o layout e editado.
- Guardar bounds resolvidos por elemento.
- Evitar recalcular geometria completa a cada frame quando nada mudou.
- Suportar escala global de UI sem alterar manualmente cada tela.

### Memoria

- Descarregar tema anterior ao trocar tema, mantendo cache LRU opcional para temas recentes.
- Invalidar cache apenas do asset alterado pelo AI Helper/editor visual.
- Evitar duplicar imagens iguais com caminhos diferentes; resolver path canonico no runtime.

### Input

- Centralizar hit-test dos componentes.
- Usar zIndex e lista de elementos interativos resolvida.
- Evitar cada tela ter sua propria logica diferente de hover/click/drag quando o comportamento for comum.

## Estado Atual

### Cliente

- `client/src/skin.lua` centraliza paleta, fontes, painel, fundo e labels, mas desenha quase tudo por retangulos.
- `client/src/widgets.lua` e um sistema retido simples para botoes, campos e labels usado pelos editores.
- Varias telas desenham UI diretamente com `love.graphics.rectangle`, por exemplo:
  - HUD em `client/main.lua`;
  - `inventory.lua`, `equipment.lua`, `hotbar.lua`;
  - `playerpanel.lua`, `skilltree.lua`, `special.lua`;
  - `shop.lua`, `bank.lua`, `trade.lua`, `craft.lua`, `friends.lua`;
  - editores (`itemeditor`, `spelleditor`, `npceditor`, etc.).
- Assets legados ja existem em:
  - `client/assets/gui/main`;
  - `client/assets/gui/main/buttons`;
  - `client/assets/gui/main/bars`;
  - `client/assets/gui/menu`.
- O AI Helper ja consegue gerar GUI e salvar em `assets/gui/main/N.png`, mas ainda nao existe runtime para aplicar esses assets nas telas.

### Problema

O visual atual e coeso, mas procedural. Ele nao aproveita bem as imagens antigas do VB6 nem permite ao usuario "colocar uma GUI" facilmente. Para aproximar da engine antiga, precisamos separar:

- **tema visual**: imagens, cores, fontes, estados;
- **layout**: posicoes, tamanhos, ancoras e slots;
- **logica da tela**: inventario, banco, loja, status, etc.

## Requisitos

### Funcionais

1. Carregar skins por nome, com fallback para `default`.
2. Suportar imagens inteiras, spritesheets e nove-slices.
3. Suportar estados de componentes: normal, hover, pressed, disabled, active, focused.
4. Permitir que cada tela escolha uma skin e um layout.
5. Permitir editar layout visualmente dentro do cliente.
6. Permitir trocar imagem de uma janela ou componente sem alterar codigo.
7. Permitir salvar layouts em arquivos versionaveis.
8. Permitir preview em tempo real.
9. Manter compatibilidade com os assets antigos em `.jpg`, `.bmp`, `.png`.
10. Manter fallback procedural para casos sem asset ou asset quebrado.

### Nao Funcionais

1. Nao quebrar o jogo se uma imagem estiver faltando.
2. Nao aumentar acoplamento entre UI e regras de jogo.
3. Evitar hardcode de coordenadas novas fora dos arquivos de layout.
4. Funcionar em resolucoes diferentes com ancoras e constraints.
5. Manter performance: cache de imagens, quads e nove-slices.
6. Permitir migracao incremental tela por tela.

## Arquitetura Proposta

### Camadas

```text
Telas do jogo
  usam
UI Components
  usam
Skin Runtime
  usa
Skin Manifest + Layout Manifest + Assets
```

### Novos Modulos

#### `client/src/ui/skinruntime.lua`

Responsavel por carregar e desenhar assets skinados.

Funcoes principais:

- `SkinRuntime.loadTheme(name)`
- `SkinRuntime.setTheme(name)`
- `SkinRuntime.drawPatch(id, x, y, w, h, state)`
- `SkinRuntime.drawImage(id, x, y, w, h, opts)`
- `SkinRuntime.drawBar(id, x, y, w, h, frac, opts)`
- `SkinRuntime.measure(id)`
- `SkinRuntime.invalidate()`

Responsabilidades:

- cachear `Gfx.load`;
- resolver caminhos relativos;
- aplicar color-key quando necessario;
- recortar spritesheets;
- desenhar nove-slice;
- retornar fallback procedural quando asset nao existe.

#### `client/src/ui/layout.lua`

Responsavel por carregar layouts e resolver ancoras.

Funcoes principais:

- `Layout.load(screenId)`
- `Layout.resolve(node, viewportW, viewportH)`
- `Layout.get(screenId, elementId)`
- `Layout.save(screenId, data)`
- `Layout.validate(data)`

Conceitos:

- `screenId`: `hud`, `inventory`, `playerpanel`, `shop`, `bank`, `trade`, `menu`, `editor_spell`, etc.
- `elementId`: `window`, `title`, `close_button`, `slot_1`, `hp_bar`, `ea_bar`, `ear_bar`, etc.
- ancoras: `top_left`, `top_right`, `bottom_left`, `bottom_right`, `center`, `stretch`.
- constraints: `minW`, `minH`, `maxW`, `maxH`, `aspect`.

#### `client/src/ui/components.lua`

Componentes comuns que substituem retangulos soltos.

Componentes iniciais:

- `Window`
- `Panel`
- `Button`
- `IconButton`
- `Field`
- `Slot`
- `Bar`
- `Tabs`
- `List`
- `Tooltip`
- `Modal`

Cada componente recebe:

```lua
{
  id = "inventory.window",
  skin = "window.inventory",
  layout = "inventory.window",
  state = "normal",
  text = "...",
  onClick = fn,
}
```

#### `client/src/ui/editor.lua`

Editor visual de layouts e skins.

Recursos:

- escolher tela alvo;
- selecionar elemento com clique;
- arrastar e redimensionar;
- alterar anchor;
- alterar skin asset do elemento;
- alterar margem/nove-slice;
- ligar/desligar grid;
- snap em 1/2/4/8/16 px;
- preview em resolucoes comuns;
- salvar layout;
- duplicar layout;
- resetar para default.

Esse editor deve aparecer no menu admin/editores ou como aba no AI Helper.

#### `client/src/ui/registry.lua`

Registro central dos elementos editaveis.

Exemplo:

```lua
Registry.register("hud", {
  "hud.hp_bar",
  "hud.ea_bar",
  "hud.ear_bar",
  "hud.exp_bar",
  "hud.hotbar",
})
```

Cada tela expõe seus elementos ao editor sem o editor conhecer a regra da tela.

## Formatos de Arquivo

Como a engine Lua atual nao tem parser JSON padrao proprio, a opcao mais simples e usar arquivos `.lua` retornando tabelas. Depois pode migrar para JSON se for adicionado parser.

### Tema

Local:

```text
client/assets/gui/themes/default/theme.lua
client/assets/gui/themes/vb6/theme.lua
```

Exemplo:

```lua
return {
  name = "vb6",
  basePath = "assets/gui",
  fonts = {
    base = { file = nil, size = 13 },
    small = { file = nil, size = 11 },
    title = { file = nil, size = 18 },
  },
  colors = {
    text = { 1, 1, 1, 1 },
    disabled = { 0.55, 0.55, 0.6, 1 },
  },
  assets = {
    ["window.inventory"] = {
      path = "main/inventory.jpg",
      mode = "stretch",
      fallback = "panel",
    },
    ["window.character"] = {
      path = "main/character.jpg",
      mode = "stretch",
      fallback = "panel",
    },
    ["button.inventory"] = {
      states = {
        normal = "main/buttons/inv_norm.JPG",
        hover = "main/buttons/inv_hover.JPG",
        pressed = "main/buttons/inv_click.jpg",
      },
      mode = "stretch",
      fallback = "button",
    },
    ["bar.hp"] = {
      path = "main/bars/health.png",
      mode = "stretch_x",
      fallbackColor = { 0.8, 0.15, 0.15, 1 },
    },
    ["bar.ea"] = {
      path = "main/bars/spirit.png",
      mode = "stretch_x",
      fallbackColor = { 0.2, 0.4, 0.9, 1 },
    },
    ["bar.ear"] = {
      path = "main/bars/party_spirit.png",
      mode = "stretch_x",
      fallbackColor = { 0.92, 0.92, 0.98, 1 },
      textColor = { 0, 0, 0, 1 },
    },
  },
}
```

### Layout

Local:

```text
client/assets/gui/layouts/hud.lua
client/assets/gui/layouts/inventory.lua
client/assets/gui/layouts/playerpanel.lua
client/assets/gui/layouts/shop.lua
```

Exemplo:

```lua
return {
  version = 1,
  screen = "hud",
  elements = {
    ["hud.hp_bar"] = {
      anchor = "bottom_left",
      x = 14,
      y = -102,
      w = 200,
      h = 18,
      skin = "bar.hp",
    },
    ["hud.ea_bar"] = {
      anchor = "bottom_left",
      x = 14,
      y = -78,
      w = 200,
      h = 18,
      skin = "bar.ea",
    },
    ["hud.ear_bar"] = {
      anchor = "bottom_left",
      x = 14,
      y = -54,
      w = 200,
      h = 18,
      skin = "bar.ear",
    },
    ["hud.hotbar"] = {
      anchor = "bottom_center",
      x = 0,
      y = -42,
      w = 520,
      h = 44,
      skin = "window.hotbar",
    },
  },
}
```

### Presets de Usuario

Local:

```text
client/config/ui_profile.lua
```

Uso:

- tema ativo;
- escala global;
- layouts override;
- visibilidade de paineis;
- posicoes arrastadas pelo usuario.

## Editor Visual

### Tela Inicial

O editor deve ter:

- seletor de tela: `HUD`, `Inventario`, `Personagem`, `Hotbar`, `Loja`, `Banco`, `Trade`, `Menu`, `Editores`;
- seletor de tema;
- lista de elementos da tela;
- painel de propriedades;
- canvas de preview.

### Propriedades por Elemento

- `id`
- `visible`
- `x`, `y`, `w`, `h`
- `anchor`
- `skin`
- `state preview`
- `zIndex`
- `padding`
- `margin`
- `textColor`
- `font`
- `lockAspect`
- `snap`

### Operacoes

- arrastar elemento;
- resize por borda;
- duplicar elemento;
- resetar elemento;
- trocar asset por picker;
- abrir AI Helper na aba GUI;
- salvar layout;
- exportar layout;
- importar layout.

### Picker de Assets

O picker deve listar:

```text
assets/gui/main
assets/gui/main/buttons
assets/gui/main/bars
assets/gui/menu
assets/gui/themes/<tema>
```

Para cada asset:

- preview;
- dimensoes;
- tipo sugerido: `window`, `button`, `bar`, `icon`, `raw`;
- aplicar ao elemento selecionado.

## Migracao por Fases

### Fase 1: Infraestrutura

Criar:

- `ui/skinruntime.lua`
- `ui/layout.lua`
- `ui/components.lua`
- `ui/registry.lua`
- tema `default` equivalente ao `Skin` atual;
- tema `vb6` usando assets existentes.

Objetivo: nenhuma tela muda visualmente ainda, mas o runtime ja existe.

### Fase 2: Widgets

Migrar `widgets.lua` para chamar componentes skinados:

- botoes;
- fields;
- labels;
- tooltips.

Manter API atual:

```lua
ui:button(...)
ui:field(...)
```

Assim editores existentes ganham skin sem reescrita ampla.

### Fase 3: HUD

Migrar:

- HP;
- EA;
- EAR;
- EXP;
- hotbar;
- cast bar;
- target display;
- status online/mapa.

Essa fase valida ancoras responsivas e barras skinadas.

### Fase 4: Paineis de Jogo

Migrar:

- inventario;
- equipamento;
- painel de personagem;
- skill tree;
- special/transform/summon/dojutsu;
- craft;
- friends;
- quest log.

Cada painel deve expor elementos ao `registry`.

### Fase 5: Janelas de Interacao

Migrar:

- shop;
- bank;
- trade;
- quest offer;
- party;
- modal de confirmacao.

### Fase 6: Menu

Migrar:

- login;
- registro;
- criacao de personagem;
- fundo do menu;
- botoes do menu.

Essa fase deve usar `assets/gui/menu`.

### Fase 7: Editores

Migrar:

- map editor;
- item editor;
- spell editor;
- npc editor;
- sprite editor;
- anim editor;
- resource/craft/weather/passive/class/quest/dojutsu editors.

Prioridade menor, porque editores podem continuar procedurais ate o sistema estar estavel.

### Fase 8: Editor Visual Completo

Adicionar:

- edicao por drag/resize;
- save de layouts;
- picker de assets;
- preview multi-resolucao;
- reset de layout;
- copiar layout entre temas.

## Compatibilidade com VB6

### Assets Legados

O sistema deve aceitar:

- `.jpg`, `.JPG`;
- `.bmp`;
- `.png`;
- color-key automatico para imagens sem alpha;
- nomes antigos sem renomear inicialmente.

### Mapeamento Inicial

| VB6 asset | Uso Mugetsu proposto |
|---|---|
| `main/inventory.jpg` | janela inventario |
| `main/character.jpg` | janela personagem |
| `main/Hotbar.jpg` | moldura hotbar |
| `main/shop.jpg` | janela loja |
| `main/bank.jpg` | janela banco |
| `main/trade.jpg` | janela troca |
| `main/options.jpg` | janela opcoes |
| `main/skills.jpg` | arvore/lista de habilidades |
| `main/bars/health.png` | barra HP |
| `main/bars/spirit.png` | barra EA |
| `main/bars/experience.png` | barra EXP |
| `main/buttons/*_norm/hover/click` | botoes com estado |
| `menu/BackGround.jpg` | fundo menu |
| `menu/login.jpg` | painel login |
| `menu/register.jpg` | painel registro |

## Regras de Layout Responsivo

1. HUD deve ancorar em bordas, nunca em coordenada absoluta solta.
2. Janelas grandes devem centralizar por padrao.
3. Paineis arrastaveis devem salvar posicao por perfil.
4. Elementos com formato fixo, como slots, devem preservar aspecto.
5. Barras devem esticar horizontalmente sem deformar bordas quando usarem nove-slice.
6. Textos devem ficar acima das imagens e respeitar scissor.
7. Imagens antigas que ja incluem texto devem ser evitadas para componentes dinamicos.

## Nove-Slice

Para janelas e botoes, usar nove-slice quando possivel:

```lua
slice = { left = 8, top = 8, right = 8, bottom = 8 }
```

Modo de desenho:

- cantos nao esticam;
- bordas esticam em um eixo;
- centro estica nos dois eixos.

Se o asset nao tiver slice:

- `mode = "stretch"` para fundos grandes;
- `mode = "tile"` para padroes;
- `mode = "raw"` para imagens em tamanho natural.

## Integracao com AI Helper

O AI Helper deve virar parte do fluxo:

1. Usuario abre aba `GUI`.
2. Gera asset.
3. Salva em `assets/gui/main/N.png`.
4. Abre editor visual.
5. Seleciona elemento.
6. Escolhe `N.png` no picker.
7. Define modo: raw/stretch/nine-slice.
8. Salva layout/tema.

Melhoria futura:

- botao "Usar no elemento selecionado" direto no AI Helper;
- geracao de packs completos: inventario, banco, loja, HUD, botoes;
- geracao de estados de botao em lote: normal/hover/click.

## API de Desenho Proposta

### Exemplo: Barra

```lua
UI.Bar.draw("hud.hp_bar", {
  value = vit.hp,
  max = vit.maxHp,
  text = ("HP %d/%d"):format(vit.hp, vit.maxHp),
})
```

### Exemplo: Janela

```lua
UI.Window.draw("inventory.window", function(bounds)
  Inventory.drawSlots(bounds)
end)
```

### Exemplo: Botao

```lua
UI.Button.draw("menu.login", {
  text = "Entrar",
  onClick = login,
})
```

## Migração de Codigo Existente

### Antes

```lua
love.graphics.setColor(0.16, 0.14, 0.22)
love.graphics.rectangle("fill", x, y, w, h, 4, 4)
love.graphics.setColor(0.45, 0.4, 0.6)
love.graphics.rectangle("line", x, y, w, h, 4, 4)
```

### Depois

```lua
UI.Slot.draw("inventory.slot", x, y, w, h, {
  active = selected,
  item = item,
})
```

## Persistencia

### Arquivos locais

Layouts e temas sao client-side:

```text
assets/gui/themes/
assets/gui/layouts/
config/ui_profile.lua
```

### Servidor

Inicialmente, servidor nao precisa saber sobre skin. Futuramente pode salvar perfil por conta:

- tema escolhido;
- escala UI;
- posicoes de janelas;
- hotbar layout.

Nao colocar isso na primeira fase para evitar alterar protocolo antes do runtime estabilizar.

## Checklist de Implementacao

### Infra

- [x] Criar pasta `client/src/ui`.
- [x] Criar `skinruntime.lua`.
- [x] Criar `layout.lua`.
- [x] Criar `components.lua`.
- [x] Criar `registry.lua`.
- [x] Criar tema procedural `default`.
- [x] Criar tema `vb6`.
- [ ] Criar layouts iniciais para `hud`, `inventory`, `playerpanel`, `shop`, `bank`, `trade`, `menu`.

### Runtime

- [ ] Cache de assets por skin id.
- [ ] Fallback procedural por tipo.
- [ ] Desenho raw.
- [ ] Desenho stretch.
- [ ] Desenho nine-slice.
- [ ] Desenho de barra com fill recortado.
- [ ] Estados de botao.
- [ ] Text color por skin.
- [ ] Scissor para texto.

### Editor

- [ ] Tela de editor visual.
- [ ] Lista de telas.
- [ ] Lista de elementos.
- [ ] Drag.
- [ ] Resize.
- [ ] Snap.
- [ ] Propriedades.
- [ ] Picker de assets.
- [ ] Save layout.
- [ ] Reset layout.
- [ ] Preview por resolucao.

### Migracao

- [ ] `widgets.lua`.
- [ ] HUD.
- [ ] Hotbar.
- [ ] Inventory.
- [ ] Equipment.
- [ ] PlayerPanel.
- [ ] Shop.
- [ ] Bank.
- [ ] Trade.
- [ ] Menu.
- [ ] Editores.

## Testes e Validacao

### Testes manuais

- Abrir jogo em 1280x720.
- Abrir jogo em 1366x768.
- Abrir jogo em 1920x1080.
- Alternar fullscreen.
- Abrir todos os paineis.
- Arrastar janelas.
- Salvar layout.
- Reiniciar cliente.
- Confirmar que layout persiste.
- Remover um asset e confirmar fallback.
- Gerar GUI no AI Helper e aplicar em elemento.

### Testes automaticos possiveis

- `luac -p` para modulos UI.
- Teste de carregamento de manifest.
- Teste de resolve de anchor.
- Teste de nove-slice com tamanhos menores/maiores.
- Teste de fallback quando asset nao existe.

## Riscos

### Assets antigos com texto embutido

Muitos JPGs antigos ja incluem moldura e areas fixas. Se a UI atual tiver conteudo dinamico diferente, o texto pode nao encaixar.

Mitigacao:

- usar assets antigos primeiro como fundo;
- desenhar texto moderno por cima;
- criar layouts especificos por janela.

### Resolucoes diferentes

Assets VB6 foram feitos para resolucao fixa.

Mitigacao:

- usar anchor;
- nove-slice;
- escala global;
- limites min/max;
- fallback procedural quando o asset deformar.

### Reescrita ampla demais

Migrar tudo de uma vez pode quebrar telas.

Mitigacao:

- runtime primeiro;
- `widgets.lua` depois;
- HUD como prova;
- migracao tela por tela.

### Falta de padronizacao dos nomes

Assets legados usam nomes mistos (`JPG`, `jpg`, `Click`, `click`).

Mitigacao:

- manifest mapeia nomes reais;
- nao depender de convencao inicialmente;
- ferramenta futura pode normalizar/copiar assets para tema.

## Ordem Recomendada de Execucao

1. Implementar `SkinRuntime` com raw/stretch/fallback.
2. Implementar `Layout.resolve`.
3. Criar tema `vb6` minimo para HUD.
4. Migrar HUD usando layout.
5. Criar editor visual basico para HUD.
6. Migrar `widgets.lua`.
7. Migrar inventario/equipamento/playerpanel.
8. Migrar shop/bank/trade.
9. Migrar menu.
10. Expandir editor visual para todas as telas.

## Entregavel Final

O sistema sera considerado completo quando:

- usuario consegue gerar ou importar uma GUI;
- escolher essa GUI em um elemento visual;
- arrastar/redimensionar o elemento;
- salvar layout;
- reiniciar o cliente e ver a UI preservada;
- trocar de tema sem quebrar as telas principais;
- todos os paineis de jogo estiverem no runtime novo;
- editores continuarem funcionais com fallback.

## Criterios de Aceitacao: Melhor que VB6

Para uma tela migrada ser considerada pronta, ela precisa cumprir estes criterios:

- abre sem depender de resolucao fixa;
- usa layout manifest ou componente UI, nao coordenadas espalhadas sem registro;
- usa assets skinados quando disponiveis e fallback procedural quando ausentes;
- nao recria imagens/quads em todo frame;
- suporta hover/pressed/disabled quando houver botao;
- textos nao ficam presos dentro da imagem e nao estouram fora do componente;
- elemento principal pode ser editado pelo editor visual;
- mudanca de tema nao exige alterar codigo da tela;
- o visual fica proximo ou superior ao VB6 em leitura, alinhamento e consistencia;
- performance permanece estavel com todos os paineis abertos.
