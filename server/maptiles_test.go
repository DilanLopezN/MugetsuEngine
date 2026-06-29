package main

import "testing"

func TestItemTileSpawns(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	m := g.world.GetMap(1)
	m.Tiles[3][3].Type = AttrItem
	m.Tiles[3][3].Data1 = 2 // Poção de Vida
	m.Tiles[3][3].Data2 = 5

	g.spawnMapItems(1)
	items := g.mapItems[1]
	found := false
	for _, it := range items {
		if it.num == 2 && it.value == 5 && it.x == 3 && it.y == 3 {
			found = true
		}
	}
	if !found {
		t.Fatalf("item de tile não spawnou no chão: %+v", items)
	}
	// idempotente: chamar de novo não duplica
	g.spawnMapItems(1)
	if len(g.mapItems[1]) != len(items) {
		t.Fatalf("spawnMapItems duplicou itens")
	}
}

func TestKeyTileBlocksWithoutItem(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	m := g.world.GetMap(1)
	m.Tiles[5][6].Type = AttrKey
	m.Tiles[5][6].Data1 = 1 // precisa do item 1 (Kunai)
	m.Tiles[5][6].Data2 = 1 // consome ao passar

	p := g.mkPlayer(t, 1, 5, 5, DirDown) // virado p/ baixo, alvo (5,6)

	g.move(p.client, DirDown)
	if p.y != 5 {
		t.Fatalf("sem a chave o jogador não devia passar a tranca: y=%d", p.y)
	}
	g.giveItem(p, 1, 1)
	g.move(p.client, DirDown)
	if p.y != 6 {
		t.Fatalf("com a chave o jogador devia passar: y=%d", p.y)
	}
	if g.countItem(p, 1) != 0 {
		t.Fatalf("a chave (Data2=1) devia ser consumida: %d", g.countItem(p, 1))
	}
}

func TestShopTileOpens(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	m := g.world.GetMap(1)
	m.Tiles[5][6].Type = AttrShop
	m.Tiles[5][6].Data1 = 1 // loja 1 (semeada)

	p := g.mkPlayer(t, 1, 5, 5, DirDown) // encara (5,6)
	g.interact(p.client)
	if p.inShop != 1 {
		t.Fatalf("tile de loja não abriu a loja: inShop=%d", p.inShop)
	}
}

func TestNpcAvoidTile(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	m := g.world.GetMap(1)
	// NPC em (5,5), alvo (jogador) em (5,7); o caminho (5,6) é NpcAvoid
	m.Tiles[5][6].Type = AttrNpcAvoid
	n := &MapNpc{slot: 1, x: 5, y: 5, alive: true}
	p := g.mkPlayer(t, 1, 5, 7, DirUp)

	moved := g.npcStep(1, n, p, m)
	if moved && n.x == 5 && n.y == 6 {
		t.Fatalf("NPC pisou em tile NpcAvoid")
	}
}
