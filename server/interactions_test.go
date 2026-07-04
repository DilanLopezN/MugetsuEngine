package main

import "testing"

// DoT de "Dano EA" (tipo 1) em PvP drena a EA do alvo por tick — antes o tick
// queimava HP mesmo com a spell sendo de chakra.
func TestDoTOnEADrainsMPNotHP(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	g.world.GetMap(1).Moral = 0 // zona de PvP
	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 5, 6, DirUp)
	a.mp, b.mp, b.maxMp = 100, 80, 100
	g.spellDefs[200] = &SpellDef{Num: 200, Name: "Dreno Contínuo", Type: SpellTypeDamageMP,
		Vital: 10, Range: 2, Duration: 3000, Interval: 400}

	g.castSpellNum(a, 200, false)
	hpAfterHit, mpAfterHit := b.hp, b.mp
	if mpAfterHit >= 80 {
		t.Fatalf("acerto direto devia drenar EA: mp=%d", mpAfterHit)
	}
	if hpAfterHit != 100 {
		t.Fatalf("dano EA não devia tocar o HP: hp=%d", hpAfterHit)
	}
	g.effectTick(nowMs() + 500) // 1º tick do DoT
	if b.mp >= mpAfterHit {
		t.Fatalf("tick do DoT devia drenar mais EA: mp=%d (antes %d)", b.mp, mpAfterHit)
	}
	if b.hp != 100 {
		t.Fatalf("tick do DoT de EA não devia queimar HP: hp=%d", b.hp)
	}
}

// DoT de "Dano EAR" (tipo 16) drena a EAR do player, não HP nem EA.
func TestDoTOnEARDamagesEARNotHPEA(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	g.world.GetMap(1).Moral = 0 // zona de PvP
	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 5, 6, DirUp)
	a.mp, b.mp, b.maxMp = 100, 80, 100
	b.ear, b.maxEar = 60, 100
	g.spellDefs[202] = &SpellDef{Num: 202, Name: "Dreno Reverso", Type: SpellTypeDamageEar,
		Vital: 10, Range: 2, Duration: 3000, Interval: 400}

	g.castSpellNum(a, 202, false)
	hpAfterHit, mpAfterHit, earAfterHit := b.hp, b.mp, b.ear
	if earAfterHit >= 60 {
		t.Fatalf("acerto direto devia drenar EAR: ear=%d", earAfterHit)
	}
	if hpAfterHit != 100 {
		t.Fatalf("dano EAR não devia tocar HP: hp=%d", hpAfterHit)
	}
	if mpAfterHit != 80 {
		t.Fatalf("dano EAR não devia tocar EA: mp=%d", mpAfterHit)
	}
	g.effectTick(nowMs() + 500)
	if b.ear >= earAfterHit {
		t.Fatalf("tick do DoT devia drenar mais EAR: ear=%d (antes %d)", b.ear, earAfterHit)
	}
	if b.hp != 100 || b.mp != 80 {
		t.Fatalf("tick de EAR não devia alterar HP/EA: hp=%d mp=%d", b.hp, b.mp)
	}
}

// HoT de "Cura EAR" (tipo 17) recupera EAR por tick, não HP/EA.
func TestHoTOnHealEARRestoresEAR(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.mp, p.maxMp = 100, 100
	p.ear, p.maxEar = 20, 100
	g.spellDefs[203] = &SpellDef{Num: 203, Name: "Cura Reversa", Type: SpellTypeHealEar,
		Vital: 10, Range: 0, Duration: 3000, Interval: 400}

	g.castSpellNum(p, 203, false)
	hpAfterCast, mpAfterCast, earAfterCast := p.hp, p.mp, p.ear
	if earAfterCast <= 20 {
		t.Fatalf("cura direta devia recuperar EAR: ear=%d", earAfterCast)
	}
	g.effectTick(nowMs() + 500)
	if p.ear <= earAfterCast {
		t.Fatalf("tick de cura devia recuperar mais EAR: ear=%d (antes %d)", p.ear, earAfterCast)
	}
	if p.hp != hpAfterCast || p.mp != mpAfterCast {
		t.Fatalf("HoT de EAR não devia alterar HP/EA: hp=%d/%d mp=%d/%d",
			p.hp, hpAfterCast, p.mp, mpAfterCast)
	}
}

// Refund com consumo progressivo: devolve EXATAMENTE o que cobrou e desfaz o
// incremento da rampa. Antes, o recálculo pós-rampa devolvia MAIS do que
// cobrou (EA infinita spamando um cast recusado) e o próximo cast encarecia.
func TestRefundExactWithCostRamp(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.mp, p.maxMp = 50, 100
	def := &SpellDef{Num: 201, Name: "Marca", Type: SpellTypeTarget,
		Vital: 10, Range: 4, MPCost: 20, CostRampPct: 50}
	g.spellDefs[201] = def

	for i := 0; i < 2; i++ { // sem alvo marcado: os DOIS casts são devolvidos
		p.spellCD = nil
		g.castSpellNum(p, 201, false)
		if p.mp != 50 {
			t.Fatalf("cast %d devolvido devia deixar a EA intacta: mp=%d", i+1, p.mp)
		}
	}
	if cost := g.spellCost(p, def); cost != 20 {
		t.Fatalf("casts devolvidos não contam pra rampa: custo=%d, quer 20", cost)
	}
}

// Empurrão em ÁREA sai do conjurador PARA FORA por alvo — um alvo à esquerda
// vai mais pra esquerda (antes todo mundo voava na direção encarada).
func TestAreaPushShovesOutward(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown) // encara BAIXO
	p.mp = 100
	p.spells = []int32{202}
	g.spellDefs[202] = &SpellDef{Num: 202, Name: "Onda", Type: SpellTypeArea,
		Shape: 3 /*círculo*/, Vital: 10, Range: 1, AoE: 5, IsPush: 1}
	def := &NpcDef{Num: 90, Name: "Alvo", HP: 100, SpawnSecs: 99}
	g.npcDefs[90] = def
	n := testNpc(1, def, 3, 5) // 2 tiles à ESQUERDA do conjurador
	g.mapNpcs[1] = []*MapNpc{n}

	g.castSpell(p.client, 0)
	if n.hp >= 100 {
		t.Fatalf("área não acertou o alvo, hp=%d", n.hp)
	}
	if n.x != 2 || n.y != 5 {
		t.Fatalf("alvo à esquerda devia ser empurrado p/ (2,5) — PARA FORA — está em (%d,%d)", n.x, n.y)
	}
}

// Reta: o projétil aplica DoT no acerto e, com IsAoE, respinga metade do dano
// ao redor do ponto de impacto (interações novas).
func TestProjectileAppliesDoTAndSplash(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.mp = 100
	p.spells = []int32{203}
	g.spellDefs[203] = &SpellDef{Num: 203, Name: "Flecha Tóxica", Type: SpellTypeReta,
		Vital: 10, Range: 6, ProjSpeed: 30, Duration: 3000, Interval: 400, IsAoE: 1, AoE: 2}
	def := &NpcDef{Num: 91, Name: "Alvo", HP: 100, SpawnSecs: 99}
	g.npcDefs[91] = def
	alvo := testNpc(1, def, 5, 8)    // na linha do projétil
	vizinho := testNpc(2, def, 6, 8) // a 1 tile do impacto (respingo)
	longe := testNpc(3, def, 5, 12)  // fora do raio do respingo
	g.mapNpcs[1] = []*MapNpc{alvo, vizinho, longe}

	g.castSpell(p.client, 0)
	g.projectileTick(nowMs() + 2000) // voa até acertar
	if alvo.hp >= 100 {
		t.Fatalf("projétil não acertou o alvo, hp=%d", alvo.hp)
	}
	if vizinho.hp >= 100 {
		t.Fatalf("respingo AoE devia atingir o vizinho, hp=%d", vizinho.hp)
	}
	if longe.hp < 100 {
		t.Fatalf("alvo fora do raio não devia tomar respingo, hp=%d", longe.hp)
	}
	antes := alvo.hp
	g.effectTick(nowMs() + 500) // 1º tick do veneno
	if alvo.hp >= antes {
		t.Fatalf("DoT do projétil devia ticar: hp=%d (antes %d)", alvo.hp, antes)
	}
}

// Debuff de Técnica Inata (BuffTarget=1) prioriza o alvo MARCADO — aqui um NPC
// ATRÁS do conjurador, impossível pelo caminho antigo ("à frente").
func TestInataDebuffHitsMarkedTarget(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown) // encara BAIXO
	p.mp = 100
	g.spellDefs[204] = &SpellDef{Num: 204, Name: "Selo", Type: SpellTypeInata,
		BuffTarget: 1, BuffDmgPct: -50, BuffDurMs: 5000, Range: 4}
	def := &NpcDef{Num: 92, Name: "Alvo", HP: 100, SpawnSecs: 99}
	g.npcDefs[92] = def
	n := testNpc(4, def, 5, 3) // ATRÁS (2 tiles acima)
	g.mapNpcs[1] = []*MapNpc{n}

	p.targetIdx = -4
	g.castSpellNum(p, 204, false)
	if n.dmgDebuffPct != -50 {
		t.Fatalf("debuff devia pegar o alvo marcado atrás: dmgDebuffPct=%d", n.dmgDebuffPct)
	}
}

// Cura em ALIADO: com Alcance > 0 e um player marcado, a cura vai nele; sem
// marca (ou Alcance 0) continua curando o próprio conjurador.
func TestHealAllyOnMarkedTarget(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 5, 7, DirUp)
	a.mp, a.hp, b.hp = 100, 50, 40
	g.spellDefs[205] = &SpellDef{Num: 205, Name: "Cura Alheia", Type: SpellTypeHealHP,
		Vital: 30, Range: 4}

	a.targetIdx = 2
	g.castSpellNum(a, 205, false)
	if b.hp <= 40 {
		t.Fatalf("aliado marcado devia ser curado: hp=%d", b.hp)
	}
	if a.hp != 50 {
		t.Fatalf("com aliado marcado o conjurador não se cura: hp=%d", a.hp)
	}

	a.targetIdx = 0 // sem marca: cura a si mesmo
	a.spellCD = nil
	g.castSpellNum(a, 205, false)
	if a.hp <= 50 {
		t.Fatalf("sem marca a cura é em si mesmo: hp=%d", a.hp)
	}
}

// Técnica Inata com Sprite preenchido: o buff em si TROCA a sprite do
// conjurador e restaura ao expirar (antes o campo era ignorado no tipo 12 —
// era o "transformação não muda a sprite").
func TestInataBuffChangesSpriteAndRestores(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.mp, p.sprite = 100, 3
	g.spellDefs[220] = &SpellDef{Num: 220, Name: "Forma Oni", Type: SpellTypeInata,
		BuffTarget: 0, TransSprite: 9, BuffDurMs: 1000}

	g.castSpellNum(p, 220, true) // test-mode (dev/convidado)
	if p.sprite != 9 {
		t.Fatalf("buff com sprite devia transformar: sprite=%d", p.sprite)
	}
	g.buffTick(nowMs() + 2000) // expira
	if p.sprite != 3 {
		t.Fatalf("sprite devia voltar ao expirar: sprite=%d", p.sprite)
	}
}

// Debuff com Sprite = maldição visual: muda a sprite do OPONENTE pela duração.
func TestInataDebuffChangesEnemySprite(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	g.world.GetMap(1).Moral = 0
	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 5, 6, DirUp)
	a.mp, b.sprite = 100, 3
	g.spellDefs[221] = &SpellDef{Num: 221, Name: "Maldição do Sapo", Type: SpellTypeInata,
		BuffTarget: 1, TransSprite: 8, BuffDmgPct: -10, BuffDurMs: 1000, Range: 2}

	g.castSpellNum(a, 221, true)
	if b.sprite != 8 {
		t.Fatalf("debuff com sprite devia transformar o oponente: sprite=%d", b.sprite)
	}
	g.buffTick(nowMs() + 2000)
	if b.sprite != 3 {
		t.Fatalf("sprite do oponente devia voltar ao expirar: sprite=%d", b.sprite)
	}
}

// Transformação de CATÁLOGO ativada por spell ignora o ReqLevel do catálogo
// (o cast já validou level/test-mode); o painel (charge) continua barrando.
func TestCatalogTransFromSpellIgnoresReqLevel(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.mp, p.sprite, p.level = 100, 3, 1
	g.transformDefs[2] = &TransformDef{Num: 2, Name: "Bijuu", Sprite: 15, DurationMs: 5000, ReqLevel: 50}
	g.spellDefs[222] = &SpellDef{Num: 222, Name: "Manto", Type: SpellTypeTrans, PetNum: 2}

	g.castSpellNum(p, 222, true) // convidado level 1, test-mode
	if p.sprite != 15 {
		t.Fatalf("trans de catálogo via spell devia funcionar p/ convidado: sprite=%d", p.sprite)
	}
	p2 := g.mkPlayer(t, 2, 6, 5, DirDown)
	p2.sprite, p2.level = 3, 1
	g.activateTransform(p2, 2, true) // painel: cobra e valida level
	if p2.sprite != 3 {
		t.Fatalf("painel devia barrar por level: sprite=%d", p2.sprite)
	}
}

// Dash com Vital: ATRAVESSA entidades ferindo cada uma cruzada e pousa depois
// delas; sem Vital continua parando na 1ª entidade (dash clássico).
func TestDashDamagesEntitiesAlongPath(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.mp = 100
	g.spellDefs[230] = &SpellDef{Num: 230, Name: "Corte Relâmpago", Type: SpellTypeDash,
		Vital: 10, Range: 4}
	def := &NpcDef{Num: 85, Name: "Alvo", HP: 100, SpawnSecs: 99}
	g.npcDefs[85] = def
	n1 := testNpc(1, def, 5, 6)
	n2 := testNpc(2, def, 5, 8)
	g.mapNpcs[1] = []*MapNpc{n1, n2}

	g.castSpellNum(p, 230, true)
	if n1.hp >= 100 || n2.hp >= 100 {
		t.Fatalf("dash devia ferir os dois no caminho: %d/%d", n1.hp, n2.hp)
	}
	if p.x != 5 || p.y != 9 {
		t.Fatalf("dash devia atravessar e pousar em (5,9), está em (%d,%d)", p.x, p.y)
	}

	// sem Vital: para na 1ª entidade (não atravessa nem fere)
	q := g.mkPlayer(t, 2, 8, 5, DirDown)
	q.mp = 100
	g.spellDefs[231] = &SpellDef{Num: 231, Name: "Passo", Type: SpellTypeDash, Range: 4}
	n3 := testNpc(3, def, 8, 7)
	g.mapNpcs[1] = append(g.mapNpcs[1], n3)
	g.castSpellNum(q, 231, true)
	if q.x != 8 || q.y != 6 {
		t.Fatalf("dash sem Vital devia parar antes da entidade em (8,6), está em (%d,%d)", q.x, q.y)
	}
	if n3.hp < 100 {
		t.Fatalf("dash sem Vital não fere: hp=%d", n3.hp)
	}
}

// "Dano ao passar": os tiles do rastro ficam armados por DashTrailMs e detonam
// UMA vez em quem pisar; o dono não detona o próprio rastro.
func TestDashTrailDetonatesOnStep(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	g.world.GetMap(1).Moral = 0 // PvP
	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 4, 6, DirRight)
	c := g.mkPlayer(t, 3, 4, 7, DirRight)
	a.mp = 100
	g.spellDefs[232] = &SpellDef{Num: 232, Name: "Rastro de Fogo", Type: SpellTypeDash,
		Vital: 10, Range: 3, DashTrail: 1, DashTrailMs: 5000}

	g.castSpellNum(a, 232, true) // a: (5,5) → (5,8); rastro em (5,5),(5,6),(5,7)
	if a.y != 8 {
		t.Fatalf("dash devia terminar em (5,8), está em (%d,%d)", a.x, a.y)
	}
	g.move(b.client, DirRight) // b pisa em (5,6): detona
	if b.hp >= 100 {
		t.Fatalf("pisar no rastro devia ferir: hp=%d", b.hp)
	}
	hpB := b.hp
	g.move(c.client, DirRight) // c pisa em (5,7): outro tile armado, detona
	if c.hp >= 100 {
		t.Fatalf("segundo tile do rastro devia ferir: hp=%d", c.hp)
	}
	// tile já detonado não fere de novo: b volta e pisa em (5,6) outra vez
	g.move(b.client, DirLeft)
	g.move(b.client, DirRight)
	if b.hp != hpB {
		t.Fatalf("tile detonado não fere de novo: hp=%d (antes %d)", b.hp, hpB)
	}
	// o dono anda pelo próprio rastro sem se ferir ((5,5) segue armado)
	g.move(a.client, DirUp) // (5,7) já detonou
	g.move(a.client, DirUp) // (5,6) já detonou
	g.move(a.client, DirUp) // (5,5) armado, mas é o dono
	if a.hp != 100 {
		t.Fatalf("dono não detona o próprio rastro: hp=%d", a.hp)
	}
}
