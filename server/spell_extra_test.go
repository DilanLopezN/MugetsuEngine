package main

import "testing"

func TestSpellRequiresActiveDomain(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.mp = 100
	p.spells = []int32{90}
	g.spellDefs[90] = &SpellDef{
		Num: 90, Name: "Dentro do Domínio", Type: SpellTypeDamageHP,
		Range: 1, Vital: 10, MPCost: 20, RequireDomain: 6,
	}

	def := &NpcDef{Num: 90, Name: "Alvo", HP: 100, SpawnSecs: 99}
	g.npcDefs[90] = def
	n := testNpc(1, def, 5, 6)
	g.mapNpcs[1] = []*MapNpc{n}

	g.castSpell(p.client, 0)
	if n.hp != 100 || p.mp != 100 {
		t.Fatalf("spell sem domínio deveria falhar sem custo: hp=%d mp=%d", n.hp, p.mp)
	}

	p.domain = &ActiveDomain{spellNum: 7, endsAtMs: nowMs() + 5000, radius: 3}
	g.castSpell(p.client, 0)
	if n.hp != 100 || p.mp != 100 {
		t.Fatalf("spell com domínio errado deveria falhar sem custo: hp=%d mp=%d", n.hp, p.mp)
	}

	p.domain = &ActiveDomain{spellNum: 6, endsAtMs: nowMs() + 5000, radius: 3}
	g.castSpell(p.client, 0)
	if n.hp >= 100 || p.mp != 80 {
		t.Fatalf("spell com domínio ativo não aplicou corretamente: hp=%d mp=%d", n.hp, p.mp)
	}
}

func TestDashSpellMovesByRangeAndStopsAtCollision(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirRight)
	p.mp = 100
	p.spells = []int32{91}
	g.spellDefs[91] = &SpellDef{Num: 91, Name: "Dash", Type: SpellTypeDash, Range: 3, MPCost: 0}

	g.castSpell(p.client, 0)
	if p.x != 8 || p.y != 5 {
		t.Fatalf("dash deveria mover 3 tiles para frente: (%d,%d)", p.x, p.y)
	}

	g.world.GetMap(1).Tiles[10][5].Type = AttrBlocked
	g.castSpell(p.client, 0)
	if p.x != 9 || p.y != 5 {
		t.Fatalf("dash deveria parar antes do bloqueio: (%d,%d)", p.x, p.y)
	}
}

func TestSpellCanActivateSpecials(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.level = 20
	p.mp = 100

	g.spellDefs[92] = &SpellDef{Num: 92, Name: "Virar", Type: SpellTypeTrans, PetNum: 1, MPCost: 0}
	p.spells = []int32{92}
	g.castSpell(p.client, 0)
	if p.transform != 1 {
		t.Fatalf("spell de transformação não ativou: %d", p.transform)
	}

	g.spellDefs[93] = &SpellDef{Num: 93, Name: "Invocar", Type: SpellTypePet, PetNum: 1, MPCost: 0}
	p.spells = []int32{93}
	g.castSpell(p.client, 0)
	if p.pet == nil {
		t.Fatalf("spell de invocação não criou pet")
	}

	g.spellDefs[94] = &SpellDef{Num: 94, Name: "Olhos", Type: SpellTypeInata, PetNum: 1, MPCost: 0}
	p.spells = []int32{94}
	g.castSpell(p.client, 0)
	if p.dojutsu != 1 {
		t.Fatalf("spell de técnica ocular não ativou: %d", p.dojutsu)
	}
}
