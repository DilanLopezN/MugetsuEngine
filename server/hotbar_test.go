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
		t.Fatalf("jutsu aprendido não entrou no hotbar: %+v", p.hotbar[0])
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
		t.Fatalf("jutsu duplicado no hotbar: %d", count)
	}
}

func TestHotbarCreatorCanTestUnlearnedSpell(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.spellDefs[40] = &SpellDef{Num: 40, Name: "Teste Chakra", Type: SpellTypeHealMP, Vital: 7, MPCost: 999}
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.spells = nil
	p.mp = 0
	p.maxMp = 100
	g.hotbarChange(p.client, 0, HotbarSpell, 40)

	g.hotbarUse(p.client, 0)
	if p.mp != 0 {
		t.Fatalf("jogador comum não deveria testar spell não aprendida: mp=%d", p.mp)
	}

	p.access = AccessCreator
	g.hotbarUse(p.client, 0)
	if p.mp != 7 {
		t.Fatalf("creator não lançou spell de teste pela hotbar: mp=%d", p.mp)
	}
}
