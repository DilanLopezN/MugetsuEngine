package main

import "testing"

func TestHarvestResource(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	g.giveItem(p, 10, 1) // Machado (ferramenta)

	g.resourceDefs[1] = &ResourceDef{Num: 1, Name: "Árvore", HP: 2, ToolItem: 10,
		DropItem: 9, DropAmount: 1, RespawnSecs: 30}
	r := &MapResource{slot: 1, defNum: 1, mapNum: 1, x: 5, y: 6, hp: 2}
	g.mapResources[1] = []*MapResource{r}

	g.harvestResource(p, r) // 1º golpe
	if g.countItem(p, 9) != 1 {
		t.Fatalf("não dropou madeira no 1º golpe: %d", g.countItem(p, 9))
	}
	if r.exhausted {
		t.Fatalf("recurso esgotou cedo demais")
	}
	g.harvestResource(p, r) // 2º golpe -> vida 0
	if !r.exhausted {
		t.Fatalf("recurso não esgotou com a vida zerada")
	}
	if g.countItem(p, 9) != 2 {
		t.Fatalf("madeira total errada: %d", g.countItem(p, 9))
	}
	g.harvestResource(p, r) // golpe num recurso esgotado: não faz nada
	if g.countItem(p, 9) != 2 {
		t.Fatalf("coletou de recurso esgotado: %d", g.countItem(p, 9))
	}

	// respawn
	r.respawnAtMs = nowMs() - 1
	g.resourceTick(nowMs())
	if r.exhausted || r.hp != 2 {
		t.Fatalf("recurso não respawnou: exhausted=%v hp=%d", r.exhausted, r.hp)
	}
}

func TestHarvestNeedsTool(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	p := g.mkPlayer(t, 1, 5, 5, DirDown) // sem machado

	g.resourceDefs[1] = &ResourceDef{Num: 1, Name: "Árvore", HP: 2, ToolItem: 10, DropItem: 9, DropAmount: 1}
	r := &MapResource{slot: 1, defNum: 1, mapNum: 1, x: 5, y: 6, hp: 2}
	g.mapResources[1] = []*MapResource{r}

	g.harvestResource(p, r)
	if g.countItem(p, 9) != 0 || r.hp != 2 {
		t.Fatalf("coletou sem a ferramenta: madeira=%d hp=%d", g.countItem(p, 9), r.hp)
	}
}

func TestResourceStampBlocksAndHarvest(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	p := g.mkPlayer(t, 1, 5, 5, DirRight)
	g.giveItem(p, 10, 1) // machado

	def := &ResourceDef{Num: 5, Name: "Árvore", HP: 1, ToolItem: 10, DropItem: 9,
		DropAmount: 1, RespawnSecs: 30, OriginX: 0, OriginY: 0}
	def.Alive.Cells[0*ResGrid+0] = ResCell{MaskSet: 2, MaskX: 1, MaskY: 2, Block: 1} // tronco (bloqueia)
	def.Alive.Cells[0*ResGrid+1] = ResCell{FringeSet: 2, FringeX: 1, FringeY: 1}     // copa (ocupa, não bloqueia)
	g.resourceDefs[5] = def
	r := &MapResource{slot: 1, defNum: 5, mapNum: 1, x: 6, y: 5, hp: 1}
	g.mapResources[1] = []*MapResource{r}
	g.rebuildResourceBlocks(1)

	if !g.resourceBlocked(1, 6, 5) {
		t.Fatalf("célula com BLOCK não entrou no overlay de colisão")
	}
	if g.resourceBlocked(1, 7, 5) {
		t.Fatalf("célula fringe (sem block) não deveria bloquear")
	}
	if g.resourceAt(1, 7, 5) == nil {
		t.Fatalf("célula fringe deveria contar como ocupada p/ coletar")
	}

	g.attack(p.client) // (5,5) virado p/ direita acerta (6,5) -> coleta
	if !r.exhausted {
		t.Fatalf("recurso não esgotou: hp=%d", r.hp)
	}
	if g.countItem(p, 9) != 1 {
		t.Fatalf("não dropou madeira: %d", g.countItem(p, 9))
	}
	if g.resourceBlocked(1, 6, 5) {
		t.Fatalf("após esgotar (stamp morto vazio) não deveria mais bloquear")
	}
}

func TestMaterialStacks(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	g.giveItem(p, 9, 1) // Madeira (ItemTypeNone)
	g.giveItem(p, 9, 1)
	if g.countItem(p, 9) != 2 {
		t.Fatalf("madeira não somou: %d", g.countItem(p, 9))
	}
	used := 0
	for i := range p.inv {
		if p.inv[i].Num != 0 {
			used++
		}
	}
	if used != 1 {
		t.Fatalf("madeira deveria empilhar num único slot, usou %d", used)
	}
}

func TestTradeNoSpaceAborts(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 6, 5, DirDown)
	g.giveItem(a, 9, 1) // a tem 1 Madeira no slot 0
	for i := range b.inv {
		b.inv[i] = InvSlot{Num: 1, Value: 1} // inventário de b cheio (Kunai)
	}
	a.tradeWith, b.tradeWith = b, a
	g.tradeAdd(a.client, 0, 1) // a oferece a madeira (sai do inventário dela)
	g.tradeConfirm(a.client)
	g.tradeConfirm(b.client) // dispara executeTrade -> deve abortar (b sem espaço)

	if g.countItem(b, 9) != 0 {
		t.Fatalf("madeira entregue a um inventário cheio (perda evitada falhou): %d", g.countItem(b, 9))
	}
	if a.tradeWith == nil || len(a.tradeOffer) != 1 {
		t.Fatalf("troca deveria continuar aberta com a oferta intacta: offer=%d", len(a.tradeOffer))
	}
	g.tradeCancel(a.client) // cancelar devolve a madeira
	if g.countItem(a, 9) != 1 {
		t.Fatalf("madeira não foi devolvida ao cancelar: %d", g.countItem(a, 9))
	}
}

func TestCraft(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	g.giveItem(p, 9, 5) // 5 Madeira

	g.doCraft(p.client, 1) // receita default: 2 Madeira -> 1 Tábua (11)
	if g.countItem(p, 11) != 1 {
		t.Fatalf("não craftou a tábua: %d", g.countItem(p, 11))
	}
	if g.countItem(p, 9) != 3 {
		t.Fatalf("não consumiu 2 madeiras: sobrou %d", g.countItem(p, 9))
	}

	g.removeItemNum(p, 9, 3) // zera a madeira
	g.doCraft(p.client, 1)   // sem material: não craftou
	if g.countItem(p, 11) != 1 {
		t.Fatalf("craftou sem material suficiente: %d", g.countItem(p, 11))
	}
}
