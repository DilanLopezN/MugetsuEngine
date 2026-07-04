# Guia do sistema de spells (Técnicas Inatas)

O editor de spells (INSERT → Técnicas Inatas) é organizado em **abas**, e todo
campo tem tooltip — deixe o mouse em cima para ver a explicação. Este guia
resume os tipos e traz **receitas prontas** de spells pra copiar.

## As abas

| Aba | O que tem |
| --- | --- |
| **Geral** | Nome, descrição, som, fala (balão no cast), custos (EA fixo + % da EA máx), level/classe, cast time, recarga, consumo progressivo, ícone/animações, warp e requisitos |
| **Combate** | Tipo da spell (com painel explicando o que o tipo faz), stat base, forma, vital, dano % da vida do alvo, alcance, AoE, stun, **execução %**, DoT, empurra/**atrai (tiles)**, recast TP, **combo** |
| **Domínio** | Tudo da Expansão de Domínio: anims (permanência/final/tick), DoT, buffs, teleporte p/ arena, redução de dano, frame view |
| **Buff & Trans** | Buff em si / debuff no inimigo (% HP, EA, custo, dano, atributos), sprite de transformação, **aura Mugen** (lentidão em raio) |
| **Kokusen** | Chance 1/N, acúmulos de EA máx/custo, duração, animação do acerto verdadeiro |

## Os tipos

| # | Tipo | Resumo |
| --- | --- | --- |
| 0 | Dano HP | Dano direto no 1º alvo à frente (até Alcance). Aceita DoT, AoE, stun, empurra/atrai, execução %, % da vida |
| 1 | Dano EA | Igual, mas queima a EA do alvo (o DoT também drena EA por tique) |
| 2 | Cura HP | Cura; Duração+Intervalo = regeneração; com **Alcance > 0 + aliado marcado**, cura o ALIADO; aceita consumo progressivo |
| 3 | Cura EA | Recupera EA (mesmas regras da Cura HP, inclusive aliado marcado) |
| 4 | Teleporte | Warpa o conjurador p/ Mapa/X/Y |
| 5 | Reta | Projétil em linha reta; Forma Linha = leque; Recast TP = teleporta pro projétil; aceita **DoT** e **AoE (explode no impacto)** |
| 6 | Script | Efeito programado em Go (bosses/eventos) |
| 7 | Invocação | Invoca o NPC do campo Especial como pet |
| 8 | Área | Dano em cone/círculo/linha (Forma + Alcance + Raio) |
| 9 | Domínio | Zona de **20s fixos**: DoT, buffs, amplifica magias, arena; colide por **refinamento** |
| 10 | Dash | Avança em linha reta até Alcance tiles |
| 11 | Transformação | Troca sprite + buffs por Duração ms; re-cast desativa |
| 12 | Técnica Inata | Buff em si / debuff no inimigo (prioriza o **alvo marcado**, senão à frente); aura **Mugen** entra aqui |
| 13 | Kokusen | Dano normal + chance 1/N de acerto verdadeiro (acúmulos de EA) |
| 14 | Dom. Simples | Duelo de EA contra domínio inimigo: rompe ou mitiga 45% |
| 15 | Alvo | Dano direto no alvo **selecionado** (clique no jogador/NPC), qualquer direção dentro do Alcance; aceita DoT e respingo AoE; sem alvo válido devolve o custo |

## Escala do Vital (Stat base, aba Combate)

O dano/cura é `Vital + escala`. Opções: os 5 atributos (**÷3**), **HP máx (÷10)**,
**EA máx (÷10)** e **Refinamento (×1 por ponto)**. Ex.: Vital 10 com EA máx 500
escalando por EA = 60 de dano — spells que ficam mais fortes conforme o build.

> Nota: "Dano EA" (tipo 1) em PvP queima a **EA** do alvo (NPC não tem EA e toma
> na vida). Casts de teste (dev, spell não aprendida) pagam custo e cooldown
> normalmente — só pulam level/aprendizado.

## Sistemas transversais (valem p/ vários tipos)

- **Execução %** (Combate): alvo com ≤ X% de vida morre na hora no acerto.
- **Vida alvo %** (Combate): soma % do HP máximo do inimigo ao dano.
- **Custo % EA** (Geral): soma % da SUA EA máxima ao custo fixo.
- **Consumo progressivo** (Geral): cada cast na janela custa +% (anti-spam de cura).
- **Combo** (Combate): acertar a lista toda no mesmo alvo na janela = crítico no último golpe.
- **Empurra / Atrai** (Combate): desloca o alvo no acerto — os DOIS usam o campo **Tiles** (0 = 1, teto 12). Empurra: golpe à frente joga na direção encarada; em **área/respingo/alvo marcado** joga PARA FORA (direção conjurador→alvo / impacto→alvo). Atrai sempre puxa na direção do conjurador. Param em parede/entidade.
- **Alvo explícito** (jogo): clique num jogador/NPC p/ marcar (elipse vermelha sob os pés; clique no chão desmarca). Spells tipo **Alvo** acertam quem está marcado em qualquer direção; o **debuff da Técnica Inata** prioriza a marca; **curas com Alcance > 0** vão no ALIADO marcado; a marca também serve p/ grupo (P) e troca (T).
- **DoT/HoT** (Duração+Intervalo): vale p/ dano instantâneo, **Reta** (veneno na flecha), **Alvo** e área. DoT de "Dano EA" drena EA por tique (não HP).
- **Respingo AoE** (toggle AoE + Raio): dano instantâneo, **Reta** (explosão no impacto) e **Alvo**. Metade do dano + mesmo status; não conta p/ combo/execução/vida %.
- **Refund**: técnica que nem executa (domínio suprimido/recusado, alvo inválido) devolve EXATAMENTE o que cobrou e não conta pro consumo progressivo.
- **Recast TP** (Combate, Reta): apertar de novo com o projétil em voo teleporta até ele.
- **Refinamento** (painel de status, "Ref"): decide colisão de domínios — >20% sobrepõe, 5–20% coexiste com escudo, <5% empate → embate de consumo de EA (barra).

---

# Receitas

Campos não citados ficam 0/vazio. Nomes de anim/ícone/som são por sua conta.

## Azul (projétil + teleporte no recast)
> Gojo: lança o projétil e reaparece onde ele está.
- Combate: Tipo **Reta**, Vital 25, Alcance 20, Proj ms 90, **Recast TP: SIM**
- Geral: EA 10, Recarga 5000
- Uso: casta e aperta de novo com o projétil em voo → teleporta até ele.

## Vermelho (projétil que repele)
- Combate: Tipo **Reta**, Vital 40, Alcance 12, **Empurra: SIM**, Stun 500
- Geral: EA 25, Recarga 8000

## Gancho (puxa o inimigo pra você)
> Acertou a 10 tiles com Tiles 5 → o alvo termina a 5 tiles de você.
- Combate: Tipo **Reta**, Vital 15, Alcance 12, **Atrai: SIM**, **Tiles 5**, Stun 800
- Geral: EA 20, Recarga 10000

## Onda de choque (empurrão longo)
> O mesmo campo **Tiles** do Atrai vale p/ o Empurra (0 = 1 tile, teto 12).
- Combate: Tipo **Dano HP**, Vital 25, Alcance 2, **Empurra: SIM**, **Tiles 4**
- Geral: EA 20, Recarga 6000
- O alvo é arremessado 4 tiles na direção do golpe, parando em parede/entidade.

## Marca amaldiçoada (acerta o alvo marcado)
> Clique no jogador/NPC p/ marcar (elipse vermelha); clique no chão desmarca.
- Combate: Tipo **Alvo**, Vital 35, Alcance 6, Stun 400
- Geral: EA 25, Recarga 5000
- Acerta quem está marcado em QUALQUER direção (até diagonal/atrás), dentro do
  Alcance. Sem alvo válido a técnica não sai e o custo volta.

## Flecha tóxica explosiva (Reta + DoT + respingo)
- Combate: Tipo **Reta**, Vital 20, Alcance 8, **AoE: SIM**, Raio 2,
  Duração 4000, Intervalo 800
- Geral: EA 30, Recarga 6000
- O projétil envenena o alvo (DoT) e EXPLODE no impacto, respingando metade do
  dano em quem estiver a até 2 tiles.

## Cura de suporte (cura o aliado marcado)
- Combate: Tipo **Cura HP**, Vital 40, **Alcance 5**, Duração 4000, Intervalo 1000
- Geral: EA 20, Recarga 5000
- Marque um aliado (clique nele) e caste: a cura + regeneração vão NELE.
  Sem ninguém marcado (ou fora do alcance), cura você mesmo.

## Mugen (aura de lentidão do Gojo)
- Combate: Tipo **Técnica Inata**, Raio 4
- Buff & Trans: Alvo: inimigo **NÃO** (em si), Duração ms 8000, **Mugen: lentidão % 60**
- Geral: EA 30, Recarga 20000
- Inimigos que entrarem a 4 tiles de você andam 60% mais devagar por 8s.

## Kokusen (Black Flash)
- Combate: Tipo **Kokusen**, Vital 30, Alcance 1
- Kokusen: Chance 1/N **5**, Passo 1, EA máx +% 20, Custo -% 5, Máx acúm. 10
- Geral: EA 15, Recarga 3000
- Cada acerto verdadeiro: EA máx +20% e -5% de custo (acumula), e a chance
  melhora (1/5 → 1/4 → ...). Morrer zera tudo.

## Expansão de Domínio com arena
> Crie antes um MAPA pequeno pra ser a arena (ex.: mapa 30) — pode usar um PNG
> de fundo (Propriedades do Mapa → Fundo) pro visual de "vazio".
- Combate: Tipo **Domínio**, Raio 8
- Geral: Mapa 30, X/Y = centro da arena; EA 80, Recarga 60000
- Domínio: Anim de permanência + Final, Dano/tick 25, Tick ms 800, Atrib + 5,
  Magia +% 30, Teleporta → anim
- Ao castar: você + inimigo mais próximo vão pra arena por 20s; ele toma tick
  no MAPA INTEIRO; suas outras magias batem +30%. No fim, todos voltam.
- **Colisão**: se o alvo abrir o domínio dele lá dentro, o refinamento decide
  (tela dividida no empate ≤20%, embate de EA no empate <5%).

## Domínio Simples
- Combate: Tipo **Dom. Simples**
- Domínio: Dano -% 45 (ou deixe 0 = 45)
- Geral: EA 40, Recarga 30000
- Dentro do domínio inimigo: mais EA que o dono → ROMPE (todos voltam);
  menos → você toma 45% a menos do dano daquele domínio.

## Combo de 3 golpes (crítico no fechamento)
> Ex.: spells 20 (Soco), 21 (Chute), 22 (Cotovelada) já criadas.
- Na spell 22 → Combate: **Combo: SIM**, "+ Spell" e escolha Soco, Chute e
  Cotovelada pelo nome, Janela ms 4000, Crítico +% 100
- Acertar as três no mesmo alvo em 4s → a que fechar sai com dano dobrado.

## Golpe executor
- Combate: Tipo **Dano HP**, Vital 20, Alcance 1, **Execução % 15**
- Geral: EA 35, Recarga 15000
- Dano normal, mas se o alvo estiver com 15% de vida ou menos: morte imediata
  (fura esquiva/bloqueio/proteção).

## Devorar (dano % da vida)
> Bom contra bosses tanques: escala com o HP máximo do alvo.
- Combate: Tipo **Dano HP**, Vital 10, **Vida alvo % 5**, Alcance 2
- Geral: EA 20, **Custo % EA 2**, Recarga 6000
- Cada acerto tira 10 + 5% do HP máximo do alvo; custa 20 + 2% da sua EA máx.

## Cura com consumo progressivo
- Combate: Tipo **Cura HP**, Vital 60
- Geral: EA 20, **Consumo prog.: SIM**, +% por cast 50, Reset ms 10000
- Casts seguidos custam 20, 30, 40... e voltam a 20 após 10s sem curar.

## Transformação (Modo Oni)
- Combate: Tipo **Transformação**
- Buff & Trans: Sprite 42, Duração ms 30000, Dano % 50, HP máx % 25, Atributos % 10
- Geral: EA 60, Recarga 90000
- Vira o sprite 42 por 30s com +50% de dano, +25% de HP máx e +10% nos stats.
  Re-castar desativa antes da hora.

## Selo enfraquecedor (debuff)
- Combate: Tipo **Técnica Inata**, Alcance 3
- Buff & Trans: **Alvo: inimigo SIM**, Duração ms 6000, Dano % **-40**,
  Atributos % **-25**
- O inimigo à frente causa 40% menos dano e perde 25% dos atributos por 6s.
  (Debuff usa percentuais NEGATIVOS; em NPC só o Dano % vale.)

## Tridente (leque de projéteis)
- Combate: Tipo **Reta**, Forma **Linha**, Vital 18, Alcance 8, Raio 1
- Raio 1 na forma Linha = 3 projéteis lado a lado (2 = 5, até 5 = 11).

## Nuke em área com queimadura
- Combate: Tipo **Área**, Forma **Círculo**, Vital 35, Alcance 0, Raio 4,
  Duração 3000, Intervalo 1000
- Geral: EA 50, Cast ms 1500 (com Fala: "Técnica secreta..."), Recarga 25000
- Explode em volta de você e deixa DoT de 3s em quem foi atingido.
