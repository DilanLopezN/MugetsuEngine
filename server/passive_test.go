package main

import "testing"

func TestPassiveAllocIncreasesEAAndHP(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.passivePoints = 2
	g.recalcVitals(p)

	baseHP, baseEA := p.maxHp, p.maxMp
	g.allocPassive(p.client, 1, 0) // +10% EA
	if p.maxMp != baseEA+baseEA/10 {
		t.Fatalf("EA maxima errada: base=%d got=%d", baseEA, p.maxMp)
	}
	if p.passivePoints != 1 {
		t.Fatalf("ponto de passiva nao foi gasto: %d", p.passivePoints)
	}

	g.allocPassive(p.client, 2, 0) // +10% HP
	if p.maxHp != baseHP+baseHP/10 {
		t.Fatalf("HP maximo errado: base=%d got=%d", baseHP, p.maxHp)
	}
	if p.passivePoints != 0 {
		t.Fatalf("pontos restantes errados: %d", p.passivePoints)
	}
}

func TestPassiveSpellCooldownRequiresKnownSpell(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.passivePoints = 2
	p.spells = []int32{1}

	g.allocPassive(p.client, 3, 99)
	if got := p.spellCooldownReduction(g, 99); got != 0 {
		t.Fatalf("nao devia alocar cooldown em spell nao aprendida: %d", got)
	}
	if p.passivePoints != 2 {
		t.Fatalf("ponto foi gasto em spell invalida: %d", p.passivePoints)
	}

	g.allocPassive(p.client, 3, 1)
	if got := p.spellCooldownReduction(g, 1); got != 1 {
		t.Fatalf("reducao de cooldown errada: %d", got)
	}
	if p.passivePoints != 1 {
		t.Fatalf("ponto nao foi gasto na spell valida: %d", p.passivePoints)
	}
}

func TestPassiveSpellCostReductionAppliesToPercentCostForGuest(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown) // sem account: mesmo caminho de convidado
	p.maxMp, p.mp = 500, 500
	p.passivePoints = 1
	p.spells = []int32{10}
	g.spellDefs[10] = &SpellDef{Num: 10, Name: "Custo%", Type: SpellTypeDamageHP,
		MPCost: 10, MPCostPct: 10, Vital: 5}

	g.allocPassive(p.client, 4, 10) // -5% custo EA da spell
	if got := p.spellCostReduction(g, 10); got != 5 {
		t.Fatalf("reducao de custo errada: %d", got)
	}
	want := (10 + p.maxMp*10/100) * 95 / 100
	if got := g.spellCost(p, g.spellDefs[10]); got != want {
		t.Fatalf("passiva deveria reduzir custo percentual para %d, veio %d", want, got)
	}

	p.mp = p.maxMp
	startMP := p.mp
	g.castSpellNum(p, 10, true)
	if p.mp != startMP-want {
		t.Fatalf("cast de dev/convidado deveria gastar custo reduzido %d, mp=%d", want, p.mp)
	}
}

func TestPassiveResetRefundsRanks(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.level = 200
	p.passivePoints = 2
	p.spells = []int32{1}

	g.allocPassive(p.client, 1, 0)
	g.allocPassive(p.client, 3, 1)
	if p.passivePoints != 0 || len(p.passives) != 2 {
		t.Fatalf("setup de passivas errado: points=%d passives=%+v", p.passivePoints, p.passives)
	}

	g.resetPassives(p.client)
	if p.passivePoints != 2 {
		t.Fatalf("reset devia reembolsar 2 pontos, veio %d", p.passivePoints)
	}
	if len(p.passives) != 0 {
		t.Fatalf("reset devia limpar alocacoes: %+v", p.passives)
	}
	if got := p.spellCooldownReduction(g, 1); got != 0 {
		t.Fatalf("cooldown deveria voltar ao normal, reducao=%d", got)
	}
}

func TestPassivePointOnlyEvery100Levels(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.level = 99
	p.exp = 0
	p.points = 0
	p.passivePoints = 0

	g.giveExp(p, expForLevel(99))
	if p.level != 100 {
		t.Fatalf("level esperado 100, veio %d", p.level)
	}
	if p.points != 5 {
		t.Fatalf("level up devia dar 5 pontos de status, veio %d", p.points)
	}
	if p.passivePoints != 1 {
		t.Fatalf("level 100 devia dar 1 ponto de arvore, veio %d", p.passivePoints)
	}

	g.giveExp(p, expForLevel(100))
	if p.level != 101 {
		t.Fatalf("level esperado 101, veio %d", p.level)
	}
	if p.points != 10 {
		t.Fatalf("segundo level up devia acumular pontos de status, veio %d", p.points)
	}
	if p.passivePoints != 1 {
		t.Fatalf("level 101 nao devia dar novo ponto de arvore, veio %d", p.passivePoints)
	}
}
