package main

import "testing"

// Uma skill que exige um domínio (RequireDomain) pode ser conjurada enquanto o
// jogador estiver no MAPA configurado nessa magia de domínio (def.Map), mesmo
// sem o domínio estar ativo no momento.
func TestRequireDomainByMap(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	for mm := int32(1); mm <= 12; mm++ { g.world.GetMap(mm).Moral = 0 } // arenas/combate = zona perigosa

	// magia de domínio 90: o "mapa do domínio" é o 7 (def.Map)
	g.spellDefs[90] = &SpellDef{Num: 90, Name: "Domínio X", Type: SpellTypeDomain, Map: 7}
	// skill 91 que exige o domínio 90 (cura, p/ medir o efeito)
	g.spellDefs[91] = &SpellDef{Num: 91, Name: "Golpe do Domínio", Type: SpellTypeHealHP,
		Vital: 50, MPCost: 0, RequireDomain: 90}

	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.mp = 100
	p.hp = 1

	// fora do mapa do domínio e sem domínio ativo → bloqueado
	g.castSpellNum(p, 91, true)
	if p.hp != 1 {
		t.Fatalf("não devia conjurar fora do mapa do domínio: hp=%d", p.hp)
	}

	// dentro do mapa do domínio (7) → pode conjurar
	p.mapNum = 7
	g.castSpellNum(p, 91, true)
	if p.hp <= 1 {
		t.Fatalf("devia conjurar dentro do mapa do domínio: hp=%d", p.hp)
	}
}

// "Domínio Simples": quem está no mapa do domínio recebe menos dano.
func TestDomainMapDamageReduction(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	for mm := int32(1); mm <= 12; mm++ { g.world.GetMap(mm).Moral = 0 } // arenas/combate = zona perigosa
	g.spellDefs[90] = &SpellDef{Num: 90, Name: "Domínio Simples", Type: SpellTypeDomain, Map: 7, DomainDmgReduce: 45}
	g.rebuildSpellIndexes() // testes injetam defs direto: reconstrói os índices de combate

	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 6, 6, DirUp)
	b.maxHp, b.hp = 100, 100

	// fora do mapa do domínio: dano cheio (40)
	g.damagePlayerPvP(a, b, 40, colRed)
	hpFora := b.hp

	// dentro do mapa do domínio (7): 45% menos dano
	b.hp = 100
	b.mapNum = 7
	g.damagePlayerPvP(a, b, 40, colRed)
	hpDentro := b.hp

	if !(hpDentro > hpFora) {
		t.Fatalf("no mapa do domínio devia receber MENOS dano: fora=%d dentro=%d", hpFora, hpDentro)
	}
	// 40 - 45% = 22 → hp ~78 (vs 60 fora)
	if b.hp != 78 {
		t.Fatalf("redução de 45%% errada: esperava hp=78, veio %d", b.hp)
	}
}

func TestActiveSimpleDomainDamageReduction(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	for mm := int32(1); mm <= 12; mm++ { g.world.GetMap(mm).Moral = 0 } // arenas/combate = zona perigosa
	g.spellDefs[90] = &SpellDef{
		Num: 90, Name: "Domínio Simples", Type: SpellTypeDomain,
		DomainDur: 8000, AoE: 3, DomainPlace: 1, DomainDmgReduce: 45,
	}

	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 6, 5, DirUp)
	b.maxHp, b.hp = 100, 100

	g.activateDomain(b, g.spellDefs[90])
	g.damagePlayerPvP(a, b, 40, colRed)

	if b.hp != 78 {
		t.Fatalf("domínio simples ativo deveria reduzir 40 em 45%%: hp=%d", b.hp)
	}
}

func TestRecastDomainMapKeepsOriginalReturnPoint(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	for mm := int32(1); mm <= 12; mm++ { g.world.GetMap(mm).Moral = 0 } // arenas/combate = zona perigosa
	def := &SpellDef{
		Num: 90, Name: "Domínio X", Type: SpellTypeDomain,
		Map: 7, X: 2, Y: 3, DomainTeleMode: 1, DomainDur: 5000, DomainTickMs: 1000,
	}
	g.spellDefs[90] = def

	p := g.mkPlayer(t, 1, 5, 6, DirDown)
	g.activateDomain(p, def)
	if p.mapNum != 7 {
		t.Fatalf("primeiro domínio deveria teleportar para o mapa 7, veio %d", p.mapNum)
	}

	g.activateDomain(p, def)
	if p.domain == nil || p.domain.originMap != 1 || p.domain.originX != 5 || p.domain.originY != 6 {
		t.Fatalf("recast sobrescreveu origem: %+v", p.domain)
	}

	g.domainTick(p.domain.endsAtMs)
	if p.mapNum != 1 || p.x != 5 || p.y != 6 {
		t.Fatalf("domínio deveria retornar à origem 1,5,6; veio mapa=%d x=%d y=%d", p.mapNum, p.x, p.y)
	}
}

func TestDomainSimplesSeed(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	for mm := int32(1); mm <= 12; mm++ { g.world.GetMap(mm).Moral = 0 } // arenas/combate = zona perigosa
	d := g.spellDefs[10]
	if d == nil || d.Name != "Domínio Simples" || d.Type != SpellTypeDomain || d.DomainDmgReduce != 45 || d.AoE != 3 {
		t.Fatalf("spell Domínio Simples não foi semeada corretamente: %+v", d)
	}
}

// canCastInDomain: true no mapa do domínio; false fora (sem domínio ativo).
func TestCanCastInDomain(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	for mm := int32(1); mm <= 12; mm++ { g.world.GetMap(mm).Moral = 0 } // arenas/combate = zona perigosa
	g.spellDefs[90] = &SpellDef{Num: 90, Name: "Dom", Type: SpellTypeDomain, Map: 7}
	p := g.mkPlayer(t, 1, 5, 5, DirDown)

	if g.canCastInDomain(p, nowMs(), 90) {
		t.Fatal("não devia poder fora do mapa do domínio")
	}
	p.mapNum = 7
	if !g.canCastInDomain(p, nowMs(), 90) {
		t.Fatal("devia poder no mapa do domínio")
	}
}
