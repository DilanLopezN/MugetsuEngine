package main

import "testing"

func TestHotbarAssignAndUseItem(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)

	// dá Pílula Ninja (item 8, +30 EXP, consumível) e põe no slot 3 do hotbar
	g.giveItem(p, 8, 1)
	g.hotbarChange(p.client, 3, HotbarItem, 8)
	if p.hotbar[3].Type != HotbarItem || p.hotbar[3].Num != 8 {
		t.Fatalf("hotbar não atribuiu o item: %+v", p.hotbar[3])
	}

	exp0 := p.exp
	g.hotbarUse(p.client, 3) // aciona -> usa do inventário
	if p.exp != exp0+30 {
		t.Fatalf("usar o item pelo hotbar não deu EXP: exp=%d (era %d)", p.exp, exp0)
	}
	if g.countItem(p, 8) != 0 {
		t.Fatalf("item do hotbar não foi consumido: %d", g.countItem(p, 8))
	}

	// limpar slot
	g.hotbarChange(p.client, 3, HotbarEmpty, 0)
	if p.hotbar[3].Type != HotbarEmpty {
		t.Fatalf("slot não foi limpo: %+v", p.hotbar[3])
	}
}

func TestHotbarAutoAddsLearnedSpell(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	// zera o hotbar para isolar o auto-add
	for i := range p.hotbar {
		p.hotbar[i] = HotbarSlot{}
	}

	if !g.learnSpell(p, 1) {
		t.Fatal("não aprendeu a spell 1")
	}
	if p.hotbar[0].Type != HotbarSpell || p.hotbar[0].Num != 1 {
		t.Fatalf("técnica aprendida não entrou no hotbar: %+v", p.hotbar[0])
	}
	// aprender de novo não duplica
	g.learnSpell(p, 1)
	count := 0
	for _, s := range p.hotbar {
		if s.Type == HotbarSpell && s.Num == 1 {
			count++
		}
	}
	if count != 1 {
		t.Fatalf("técnica duplicada no hotbar: %d", count)
	}
}

func TestHotbarCreatorCanTestUnlearnedSpell(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // zona perigosa: técnicas liberadas
	g.spellDefs[40] = &SpellDef{Num: 40, Name: "Teste Chakra", Type: SpellTypeHealMP, Vital: 7, MPCost: 10}
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.spells = nil
	p.mp = 20
	p.maxMp = 100
	g.hotbarChange(p.client, 0, HotbarSpell, 40)

	g.hotbarUse(p.client, 0)
	if p.mp != 20 {
		t.Fatalf("jogador comum não deveria testar spell não aprendida: mp=%d", p.mp)
	}

	// creator casta a spell NÃO aprendida, mas o custo de EA vale igual:
	// 20 - 10 (custo) + 7 (cura de EA) = 17
	p.access = AccessCreator
	g.hotbarUse(p.client, 0)
	if p.mp != 17 {
		t.Fatalf("creator deveria castar pagando o custo (mp 17), veio mp=%d", p.mp)
	}
}
