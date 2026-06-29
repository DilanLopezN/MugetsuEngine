package main

import "testing"

func TestTransformActivateAndExpire(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.mp, p.maxMp = 100, 100
	p.level = 30

	dmgBefore := p.playerDamage() // sem transformação (sem arma = sem crítico = determinístico)
	g.doTransform(p.client, 1)    // Modo Sábio: +50% dano, +5 def, custa 30 MP, cura 50
	if p.transform != 1 {
		t.Fatal("transformação não ativou")
	}
	if p.mp != 70 {
		t.Fatalf("MP não descontado: %d (quer 70)", p.mp)
	}
	if p.dmgBonusPercent() != 50 || p.defBonus() != 5 {
		t.Fatalf("bônus errados: dmg%%=%d def=%d", p.dmgBonusPercent(), p.defBonus())
	}
	if got := p.playerDamage(); got != dmgBefore*150/100 {
		t.Fatalf("dano não refletiu o buff: %d (quer %d)", got, dmgBefore*150/100)
	}
	// expira
	p.transformUntil = nowMs() - 1
	g.transformTick(nowMs())
	if p.transform != 0 || p.dmgBonusPercent() != 0 {
		t.Fatal("transformação não expirou")
	}
}

func TestTransformChangesAndRestoresSprite(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.mp, p.maxMp = 100, 100
	p.level = 30
	p.sprite = 1

	g.doTransform(p.client, 1) // Modo Sábio tem Sprite configurado
	def := g.transformDefs[1]
	if def.Sprite <= 0 {
		t.Fatal("transformação padrão sem sprite configurado")
	}
	if p.sprite != def.Sprite {
		t.Fatalf("sprite não trocou na transformação: %d (quer %d)", p.sprite, def.Sprite)
	}
	if p.baseSprite != 1 {
		t.Fatalf("baseSprite não guardou o original: %d", p.baseSprite)
	}
	// expira e restaura o sprite original
	p.transformUntil = nowMs() - 1
	g.transformTick(nowMs())
	if p.sprite != 1 {
		t.Fatalf("sprite não restaurou ao acabar: %d", p.sprite)
	}
}

func TestHostileNpcAttacksPet(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.mp, p.maxMp = 100, 100
	p.level = 20

	// NPC hostil mais longe do player; o pet fica entre os dois (mais perto do NPC)
	hostile := &MapNpc{slot: 1, def: g.npcDefs[1], x: 5, y: 8, hp: 40, alive: true}
	g.mapNpcs[1] = append(g.mapNpcs[1], hostile)

	g.doSummon(p.client, 1) // Sapo Invocado
	if p.pet == nil {
		t.Fatal("pet não invocado")
	}
	p.pet.x, p.pet.y = 5, 7 // pet avançou: adjacente ao hostil (5,8), longe do dono (5,5)
	hp0 := p.pet.hp
	// o NPC hostil deve mirar o pet (mais perto que o player) e bater nele
	tgt, pet := g.nearestEnemyOf(1, hostile.x, hostile.y, hostile.def.Range)
	if pet == nil || tgt != nil {
		t.Fatalf("NPC não escolheu o pet como alvo: tgt=%v pet=%v", tgt, pet)
	}
	g.npcAttackPetTick(1, hostile, p.pet, nowMs(), g.world.GetMap(1))
	if p.pet == nil || p.pet.hp >= hp0 {
		t.Fatal("NPC hostil não causou dano ao pet")
	}
}

func TestTransformGating(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)

	p.level, p.mp = 1, 100 // level insuficiente p/ Modo Bijuu (req 25)
	g.doTransform(p.client, 2)
	if p.transform != 0 {
		t.Fatal("ativou sem level suficiente")
	}
	p.level, p.mp = 30, 5 // level ok, mas sem chakra (custa 60)
	g.doTransform(p.client, 2)
	if p.transform != 0 {
		t.Fatal("ativou sem chakra")
	}
}

func TestSummonSpawnAttackDismiss(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.mp, p.maxMp = 100, 100
	p.level = 20

	// NPC hostil adjacente ao ponto de spawn do pet (5,5)
	hostile := &MapNpc{slot: 1, def: g.npcDefs[1], x: 5, y: 6, hp: 40, alive: true}
	g.mapNpcs[1] = append(g.mapNpcs[1], hostile)

	g.doSummon(p.client, 1) // Sapo Invocado (dano 6)
	if p.pet == nil {
		t.Fatal("pet não foi invocado")
	}
	if p.mp != 75 {
		t.Fatalf("MP não descontado na invocação: %d (quer 75)", p.mp)
	}
	// o pet (em 5,5) ataca o hostil adjacente (5,6)
	g.petTick(1, p.pet, nowMs())
	if hostile.hp >= 40 {
		t.Fatalf("pet não atacou o NPC hostil: hp=%d", hostile.hp)
	}
	// dispensar
	g.doSummon(p.client, 0)
	if p.pet != nil {
		t.Fatal("pet não foi dispensado")
	}
	// o pet saiu da lista de NPCs do mapa (sobra só o hostil)
	for _, n := range g.mapNpcs[1] {
		if n.owner != nil {
			t.Fatal("pet ainda está na lista do mapa após dispensar")
		}
	}
}

func TestSummonDespawnsOnLeave(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.mp, p.maxMp = 100, 100
	p.level = 20
	g.doSummon(p.client, 1)
	if p.pet == nil {
		t.Fatal("pet não invocado")
	}
	g.removePet(p) // simula o cleanup do leave/warp
	if p.pet != nil {
		t.Fatal("pet não removido")
	}
}

func TestTransformSummonRoundTrip(t *testing.T) {
	td := &TransformDef{Num: 3, Name: "X", Sprite: 5, DurationMs: 1000, MPCost: 10,
		ReqLevel: 7, DmgPercent: 30, DefBonus: 2, HpHeal: 20, Animation: 1}
	b := NewBuffer()
	writeTransformDef(b, td)
	if got := readTransformDef(FromBytes(b.Bytes())); *got != *td {
		t.Fatalf("transform round-trip: %+v", got)
	}
	sd := &SummonDef{Num: 4, Name: "Y", Sprite: 9, HP: 50, Damage: 7, Level: 3,
		Range: 5, DurationMs: 2000, MPCost: 15, ReqLevel: 8}
	b2 := NewBuffer()
	writeSummonDef(b2, sd)
	if got := readSummonDef(FromBytes(b2.Bytes())); *got != *sd {
		t.Fatalf("summon round-trip: %+v", got)
	}
}
