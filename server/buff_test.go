package main

import "testing"

// Técnica Inata (tipo 12) com buff em si: EA máx sobe, custo cai, e expira.
func TestInataBuffSelfAndExpire(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	g.recalcVitals(p)
	baseMP := p.maxMp
	p.mp = baseMP
	p.spells = []int32{100, 101}
	g.spellDefs[100] = &SpellDef{Num: 100, Name: "Reforço", Type: SpellTypeInata,
		BuffTarget: 0, BuffDurMs: 5000, BuffMPPct: 50, BuffCostPct: -70}
	g.spellDefs[101] = &SpellDef{Num: 101, Name: "Cara", Type: SpellTypeDamageHP, MPCost: 100, Vital: 5}

	g.castSpell(p.client, 0)
	if p.maxMp != baseMP+baseMP*50/100 {
		t.Fatalf("buff de +50%% EA máx não aplicou: base=%d max=%d", baseMP, p.maxMp)
	}
	if got := g.spellCost(p, g.spellDefs[101]); got != 30 {
		t.Fatalf("custo com -70%% deveria ser 30, veio %d", got)
	}

	g.buffTick(nowMs() + 6000) // expira
	if p.maxMp != baseMP {
		t.Fatalf("buff expirado deveria voltar a EA base %d, veio %d", baseMP, p.maxMp)
	}
	if got := g.spellCost(p, g.spellDefs[101]); got != 100 {
		t.Fatalf("custo sem buff deveria ser 100, veio %d", got)
	}
}

// Técnica Inata com debuff no inimigo (PvP): atributos e dano do alvo caem.
func TestInataDebuffEnemyPlayer(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	g.world.GetMap(1).Moral = 0 // zona PvP
	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 5, 6, DirUp)
	b.stats = [5]int32{10, 10, 10, 10, 10}
	a.mp = 100
	a.spells = []int32{102}
	g.spellDefs[102] = &SpellDef{Num: 102, Name: "Selo", Type: SpellTypeInata,
		BuffTarget: 1, Range: 1, BuffDurMs: 5000, BuffStatPct: -50, BuffDmgPct: -30}

	g.castSpell(a.client, 0)
	if got := b.getStat(StatStr); got != 5 {
		t.Fatalf("debuff de -50%% atributos: Str deveria ser 5, veio %d", got)
	}
	if got := b.buffDmgPct(); got != -30 {
		t.Fatalf("debuff de dano deveria ser -30, veio %d", got)
	}
}

// Técnica Inata com debuff em NPC: só o dano dele é reduzido.
func TestInataDebuffNpc(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.mp = 100
	p.spells = []int32{103}
	g.spellDefs[103] = &SpellDef{Num: 103, Name: "Selo", Type: SpellTypeInata,
		BuffTarget: 1, Range: 1, BuffDurMs: 5000, BuffDmgPct: -50}
	def := &NpcDef{Num: 90, Name: "Alvo", HP: 100, Damage: 40, SpawnSecs: 99}
	g.npcDefs[90] = def
	n := testNpc(1, def, 5, 6)
	g.mapNpcs[1] = []*MapNpc{n}

	g.castSpell(p.client, 0)
	if n.dmgDebuffPct != -50 || n.debuffUntil == 0 {
		t.Fatalf("debuff não aplicou no NPC: pct=%d until=%d", n.dmgDebuffPct, n.debuffUntil)
	}
}

// Transformação definida na spell: troca o sprite, buffa e re-cast desativa.
func TestSpellTransformSpriteAndToggle(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.sprite = 7
	p.mp = 100
	p.spells = []int32{104}
	g.spellDefs[104] = &SpellDef{Num: 104, Name: "Modo Oni", Type: SpellTypeTrans,
		TransSprite: 42, BuffDurMs: 30000, BuffDmgPct: 100}

	g.castSpell(p.client, 0)
	if p.sprite != 42 {
		t.Fatalf("transformação deveria trocar o sprite p/ 42, veio %d", p.sprite)
	}
	if got := p.buffDmgPct(); got != 100 {
		t.Fatalf("buff de dano da transformação deveria ser 100, veio %d", got)
	}
	g.castSpell(p.client, 0) // re-cast desativa
	if p.sprite != 7 {
		t.Fatalf("re-cast deveria restaurar o sprite 7, veio %d", p.sprite)
	}
	if got := p.buffDmgPct(); got != 0 {
		t.Fatalf("re-cast deveria remover o buff, veio %d", got)
	}
}

// Consumo progressivo: casts consecutivos da cura custam +% definido.
func TestHealProgressiveCost(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	g.recalcVitals(p)
	p.mp = p.maxMp
	startMP := p.mp
	p.hp = 1
	p.spells = []int32{105}
	g.spellDefs[105] = &SpellDef{Num: 105, Name: "Cura", Type: SpellTypeHealHP,
		MPCost: 10, Vital: 5, CostRampPct: 50, CostRampReset: 10000}

	g.castSpell(p.client, 0) // custa 10
	g.castSpell(p.client, 0) // custa 15
	g.castSpell(p.client, 0) // custa 20
	spent := startMP - p.mp
	if spent != 45 {
		t.Fatalf("3 casts progressivos deveriam custar 10+15+20=45, gastou %d", spent)
	}
	// depois da janela, a rampa reseta
	p.costRamp[105].lastMs = nowMs() - 11000
	if got := g.spellCost(p, g.spellDefs[105]); got != 10 {
		t.Fatalf("rampa deveria resetar após a janela, custo veio %d", got)
	}
}

// Combo: acertar as spells listadas no mesmo alvo dentro da janela faz o golpe
// que fecha sair com o bônus crítico.
func TestComboCritOnThirdHit(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.mp = 1000
	p.spells = []int32{110, 111}
	g.spellDefs[110] = &SpellDef{Num: 110, Name: "Soco", Type: SpellTypeDamageHP, Vital: 10, Range: 1}
	g.spellDefs[111] = &SpellDef{Num: 111, Name: "Chute", Type: SpellTypeDamageHP, Vital: 10, Range: 1,
		ComboOn: 1, ComboSpell1: 110, ComboSpell2: 111, ComboTimeMs: 4000, ComboCritPct: 100}
	g.rebuildSpellIndexes() // testes injetam defs direto: reconstrói os índices de combate
	def := &NpcDef{Num: 91, Name: "Alvo", HP: 100, SpawnSecs: 99}
	g.npcDefs[91] = def
	n := testNpc(1, def, 5, 6)
	g.mapNpcs[1] = []*MapNpc{n}

	g.castSpell(p.client, 0) // Soco: 10 (registra no combo)
	if n.hp != 90 {
		t.Fatalf("1º acerto deveria tirar 10, hp=%d", n.hp)
	}
	g.castSpell(p.client, 1) // Chute fecha o combo: 10 * (100+100)/100 = 20
	if n.hp != 70 {
		t.Fatalf("golpe que fecha o combo deveria tirar 20 (crítico), hp=%d", n.hp)
	}
	// combo consumido: o próximo Chute volta ao dano normal
	g.castSpell(p.client, 1)
	if n.hp != 60 {
		t.Fatalf("após fechar, o combo deveria zerar (dano 10), hp=%d", n.hp)
	}
}

// Kokusen: dano normal + proc acumulativo de EA máx / custo, chance melhora.
func TestKokusenProcStacksAndBuffs(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	g.recalcVitals(p)
	baseMP := p.maxMp
	p.mp = baseMP
	p.spells = []int32{112, 113}
	// KokChance 1 = sempre acerta (determinístico p/ teste)
	g.spellDefs[112] = &SpellDef{Num: 112, Name: "Kokusen", Type: SpellTypeKokusen,
		Vital: 10, Range: 1, KokChance: 1, KokEAPct: 20, KokCostPct: 5, KokMaxStacks: 10}
	g.spellDefs[113] = &SpellDef{Num: 113, Name: "Cara", Type: SpellTypeDamageHP, MPCost: 100, Vital: 5}
	def := &NpcDef{Num: 92, Name: "Alvo", HP: 200, SpawnSecs: 99}
	g.npcDefs[92] = def
	n := testNpc(1, def, 5, 6)
	g.mapNpcs[1] = []*MapNpc{n}

	g.castSpell(p.client, 0)
	if n.hp != 190 {
		t.Fatalf("kokusen deveria causar dano normal 10, hp=%d", n.hp)
	}
	if p.kokStacks != 1 {
		t.Fatalf("1º proc deveria acumular 1, veio %d", p.kokStacks)
	}
	if p.maxMp != baseMP+baseMP*20/100 {
		t.Fatalf("1 acúmulo deveria dar EA máx 120%% (%d), veio %d", baseMP+baseMP*20/100, p.maxMp)
	}
	if got := g.spellCost(p, g.spellDefs[113]); got != 95 {
		t.Fatalf("1 acúmulo deveria reduzir custo p/ 95, veio %d", got)
	}

	g.castSpell(p.client, 0) // acumula de novo
	if p.kokStacks != 2 || p.maxMp != baseMP+baseMP*40/100 {
		t.Fatalf("2 acúmulos: stacks=%d maxMp=%d (esperava %d)", p.kokStacks, p.maxMp, baseMP+baseMP*40/100)
	}

	g.killPlayer(p) // morte limpa os acúmulos
	if p.kokStacks != 0 || p.maxMp != baseMP {
		t.Fatalf("morte deveria limpar kokusen: stacks=%d maxMp=%d", p.kokStacks, p.maxMp)
	}
}

// Custo percentual: +% da EA máxima do conjurador somado ao custo fixo — e o
// gasto acontece de verdade no cast, INCLUSIVE no cast de dev (testMode).
func TestSpellCostPercentOfMaxEA(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.maxMp, p.mp = 500, 500
	p.spells = []int32{120}
	g.spellDefs[120] = &SpellDef{Num: 120, Name: "Custo%", Type: SpellTypeDamageHP,
		MPCost: 10, MPCostPct: 2, Vital: 5}
	if got := g.spellCost(p, g.spellDefs[120]); got != 20 { // 10 + 2% de 500
		t.Fatalf("custo deveria ser 10 + 2%% de 500 = 20, veio %d", got)
	}
	g.castSpell(p.client, 0) // cast normal desconta
	if p.mp != 480 {
		t.Fatalf("cast deveria descontar 20 de EA, mp=%d", p.mp)
	}
	g.castSpellNum(p, 120, true) // cast de dev (testMode) TAMBÉM desconta
	if p.mp != 460 {
		t.Fatalf("cast de dev deveria descontar o custo, mp=%d", p.mp)
	}
}

func TestInataCostReductionAppliesToPercentCost(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown) // sem account: cobre convidado/dev
	p.maxMp, p.mp = 500, 500
	p.spells = []int32{125, 126}
	g.spellDefs[125] = &SpellDef{Num: 125, Name: "Economia", Type: SpellTypeInata,
		BuffTarget: 0, BuffDurMs: 5000, BuffCostPct: -50}
	g.spellDefs[126] = &SpellDef{Num: 126, Name: "Custo%", Type: SpellTypeDamageHP,
		MPCost: 10, MPCostPct: 10, Vital: 5}

	if got := g.spellCost(p, g.spellDefs[126]); got != 60 {
		t.Fatalf("custo base deveria ser 10 + 10%% de 500 = 60, veio %d", got)
	}
	p.buffs = append(p.buffs, buffFromDef(g.spellDefs[125], 0))
	if got := g.spellCost(p, g.spellDefs[126]); got != 30 {
		t.Fatalf("buff -50%% deveria reduzir o custo percentual somado para 30, veio %d", got)
	}
	g.castSpellNum(p, 126, true)
	if p.mp != 470 {
		t.Fatalf("cast de dev/convidado deveria gastar o custo reduzido 30, mp=%d", p.mp)
	}
}

// Stat base 6/7/8: o Vital escala com HP máx (÷10), EA máx (÷10) e refinamento.
func TestBaseStatScalesWithHPEAAndRefine(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.mp, p.maxMp = 500, 500
	p.maxHp = 300
	p.refinePoints = 15
	p.spells = []int32{121, 122, 123}
	g.spellDefs[121] = &SpellDef{Num: 121, Name: "EscalaHP", Type: SpellTypeDamageHP,
		Vital: 10, Range: 1, BaseStat: BaseStatMaxHP} // 10 + 300/10 = 40
	g.spellDefs[122] = &SpellDef{Num: 122, Name: "EscalaEA", Type: SpellTypeDamageHP,
		Vital: 10, Range: 1, BaseStat: BaseStatMaxEA} // 10 + 500/10 = 60
	g.spellDefs[123] = &SpellDef{Num: 123, Name: "EscalaRef", Type: SpellTypeDamageHP,
		Vital: 10, Range: 1, BaseStat: BaseStatRefine} // 10 + 15 = 25
	def := &NpcDef{Num: 98, Name: "Alvo", HP: 500, SpawnSecs: 99}
	g.npcDefs[98] = def
	n := testNpc(1, def, 5, 6)
	g.mapNpcs[1] = []*MapNpc{n}

	g.castSpell(p.client, 0)
	if n.hp != 460 {
		t.Fatalf("escala por HP máx: esperava dano 40 (hp 460), veio hp=%d", n.hp)
	}
	g.castSpell(p.client, 1)
	if n.hp != 400 {
		t.Fatalf("escala por EA máx: esperava dano 60 (hp 400), veio hp=%d", n.hp)
	}
	g.castSpell(p.client, 2)
	if n.hp != 375 {
		t.Fatalf("escala por refinamento: esperava dano 25 (hp 375), veio hp=%d", n.hp)
	}
}

// Dano EA (tipo 1): em PvP queima a EA do alvo, não a vida.
func TestDamageMPDrainsTargetEA(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	g.world.GetMap(1).Moral = 0 // zona PvP
	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 5, 6, DirUp)
	a.mp, a.maxMp = 100, 100
	b.mp, b.maxMp = 200, 200
	b.hp, b.maxHp = 100, 100
	a.spells = []int32{124}
	g.spellDefs[124] = &SpellDef{Num: 124, Name: "Queima EA", Type: SpellTypeDamageMP,
		Vital: 30, Range: 1}

	g.castSpell(a.client, 0)
	if b.hp != 100 {
		t.Fatalf("Dano EA não deveria tirar vida, hp=%d", b.hp)
	}
	if b.mp != 170 {
		t.Fatalf("Dano EA deveria queimar 30 de EA do alvo, mp=%d", b.mp)
	}
}

// Dano percentual: +% da vida MÁXIMA do alvo por acerto (NPC e PvP).
func TestSpellDamagePercentOfTargetHP(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.mp = 100
	p.spells = []int32{121}
	g.spellDefs[121] = &SpellDef{Num: 121, Name: "Dano%", Type: SpellTypeDamageHP,
		Vital: 10, Range: 1, VitalPct: 10}
	def := &NpcDef{Num: 93, Name: "Alvo", HP: 200, SpawnSecs: 99}
	g.npcDefs[93] = def
	n := testNpc(1, def, 5, 6)
	g.mapNpcs[1] = []*MapNpc{n}

	g.castSpell(p.client, 0) // 10 + 10% de 200 = 30
	if n.hp != 170 {
		t.Fatalf("dano deveria ser 10 + 10%% de 200 = 30, hp=%d", n.hp)
	}
}

// Combo incremental: lista com mais de 3 spells; fecha só quando TODAS acertam.
func TestComboIncrementalListOfFour(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.mp = 1000
	p.spells = []int32{130, 131, 132, 133}
	for i, num := range []int32{130, 131, 132} {
		g.spellDefs[num] = &SpellDef{Num: num, Name: "Golpe" + string(rune('A'+i)),
			Type: SpellTypeDamageHP, Vital: 10, Range: 1}
	}
	g.spellDefs[133] = &SpellDef{Num: 133, Name: "Final", Type: SpellTypeDamageHP, Vital: 10, Range: 1,
		ComboOn: 1, ComboSpells: []int32{130, 131, 132, 133}, ComboTimeMs: 8000, ComboCritPct: 100}
	g.rebuildSpellIndexes() // testes injetam defs direto: reconstrói os índices de combate
	def := &NpcDef{Num: 94, Name: "Alvo", HP: 200, SpawnSecs: 99}
	g.npcDefs[94] = def
	n := testNpc(1, def, 5, 6)
	g.mapNpcs[1] = []*MapNpc{n}

	g.castSpell(p.client, 0) // 130: 10
	g.castSpell(p.client, 1) // 131: 10
	g.castSpell(p.client, 2) // 132: 10
	if n.hp != 170 {
		t.Fatalf("3 golpes normais deveriam tirar 30, hp=%d", n.hp)
	}
	g.castSpell(p.client, 3) // 133 fecha a lista de 4: 10*2 = 20
	if n.hp != 150 {
		t.Fatalf("golpe que fecha o combo de 4 deveria tirar 20, hp=%d", n.hp)
	}
}

// Round-trip do wire: campos novos (custo %, dano %, lista de combo) sobrevivem.
func TestSpellDefWireRoundTripNewFields(t *testing.T) {
	in := &SpellDef{Num: 7, Name: "X", MPCostPct: 2, VitalPct: 10,
		ComboOn: 1, ComboSpells: []int32{1, 2, 3, 4, 5}, RequireInata: 77}
	b := NewBuffer()
	writeSpellDef(b, in)
	out := readSpellDef(b)
	if out.MPCostPct != 2 || out.VitalPct != 10 || len(out.ComboSpells) != 5 ||
		out.ComboSpells[4] != 5 || out.RequireInata != 77 {
		t.Fatalf("round-trip perdeu campos: %+v", out)
	}
}

func TestSpellRequiresActiveInata(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.mp = 100
	p.hp = 1
	p.spells = []int32{170, 171}
	g.spellDefs[170] = &SpellDef{Num: 170, Name: "Olhos", Type: SpellTypeInata,
		BuffTarget: 0, BuffDurMs: 5000, BuffDmgPct: 10}
	g.spellDefs[171] = &SpellDef{Num: 171, Name: "Golpe Inato", Type: SpellTypeHealHP,
		Vital: 50, MPCost: 0, RequireInata: 170}

	g.castSpellNum(p, 171, true)
	if p.hp != 1 {
		t.Fatalf("não devia conjurar sem técnica inata ativa: hp=%d", p.hp)
	}
	g.castSpellNum(p, 170, true)
	g.castSpellNum(p, 171, true)
	if p.hp <= 1 {
		t.Fatalf("devia conjurar com técnica inata ativa: hp=%d", p.hp)
	}
}

func TestInataPersistentVisualPacketUsesDomainFields(t *testing.T) {
	p := &Player{index: 3, x: 8, y: 9}
	def := &SpellDef{Num: 120, DomainAnim: 7, DomainPlace: 1, DomainOffX: 11, DomainOffY: -4,
		DomainScale: 175, DomainFinalAnim: 8, DomainFixed: 1}
	pkt := spellPersistStartPacket(p, def, 4500)
	b := FromBytes(pkt[4:]) // pula prefixo de tamanho do frame
	if id := b.ReadInt32(); id != S_SPELL_PERSIST_START {
		t.Fatalf("packet id = %d, quer %d", id, S_SPELL_PERSIST_START)
	}
	if owner, spell, anim := b.ReadInt32(), b.ReadInt32(), b.ReadInt32(); owner != 3 || spell != 120 || anim != 7 {
		t.Fatalf("owner/spell/anim errados: %d %d %d", owner, spell, anim)
	}
	if place := b.ReadByte(); place != 1 {
		t.Fatalf("place = %d, quer 1", place)
	}
	if offX, offY, scale, dur, final := b.ReadInt32(), b.ReadInt32(), b.ReadInt32(), b.ReadInt32(), b.ReadInt32(); offX != 11 || offY != -4 || scale != 175 || dur != 4500 || final != 8 {
		t.Fatalf("campos visuais errados: off=%d,%d scale=%d dur=%d final=%d", offX, offY, scale, dur, final)
	}
	if fixed, ax, ay := b.ReadByte(), b.ReadInt32(), b.ReadInt32(); fixed != 1 || ax != 8 || ay != 9 {
		t.Fatalf("ancora fixa errada: fixed=%d ax=%d ay=%d", fixed, ax, ay)
	}
}

// Atrai (IsPull): o acerto puxa o alvo PullTiles tiles em direção ao conjurador
// (para no 1º bloqueio — inclusive nunca sobrepõe o tile do conjurador).
func TestPullDragsTargetTowardCaster(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.mp = 100
	p.spells = []int32{160}
	g.spellDefs[160] = &SpellDef{Num: 160, Name: "Gancho", Type: SpellTypeReta,
		Vital: 5, Range: 12, IsPull: 1, PullTiles: 5, ProjSpeed: 30}
	def := &NpcDef{Num: 96, Name: "Alvo", HP: 100, SpawnSecs: 99}
	g.npcDefs[96] = def
	n := testNpc(1, def, 5, 15) // 10 tiles à frente (projétil acerta na reta)
	g.mapNpcs[1] = []*MapNpc{n}

	g.castSpell(p.client, 0)
	g.projectileTick(nowMs() + 2000) // voa até acertar
	if n.hp >= 100 {
		t.Fatalf("dano não aplicou, hp=%d", n.hp)
	}
	if n.x != 5 || n.y != 10 { // puxado 5: de (5,15) p/ (5,10) — a 5 tiles de A
		t.Fatalf("alvo deveria ser PUXADO 5 tiles p/ (5,10), está em (%d,%d)", n.x, n.y)
	}
}

// Atrai em magia de ÁREA com alvo na DIAGONAL: o puxão vai em direção ao
// conjurador (eixo a eixo), não na direção que ele encara — era o bug.
func TestPullAreaSpellDiagonalTowardCaster(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.mp = 100
	p.spells = []int32{163}
	g.spellDefs[163] = &SpellDef{Num: 163, Name: "Vórtice", Type: SpellTypeArea,
		Shape: 3 /*círculo*/, Vital: 10, Range: 1, AoE: 5, IsPull: 1, PullTiles: 3}
	def := &NpcDef{Num: 99, Name: "Alvo", HP: 100, SpawnSecs: 99}
	g.npcDefs[99] = def
	n := testNpc(1, def, 7, 7) // DIAGONAL: 2 direita + 2 baixo (dist 4)
	g.mapNpcs[1] = []*MapNpc{n}

	g.castSpell(p.client, 0)
	if n.hp >= 100 {
		t.Fatalf("área não acertou o alvo diagonal, hp=%d", n.hp)
	}
	if d := abs32(n.x-p.x) + abs32(n.y-p.y); d != 1 {
		t.Fatalf("puxão de 3 deveria trazer o alvo diagonal p/ dist 1 do conjurador, dist=%d (%d,%d)", d, n.x, n.y)
	}
}

// Atrai com bloqueio no caminho: para na primeira casa impedida (o conjurador).
func TestPullStopsAtBlocker(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.mp = 100
	p.spells = []int32{162}
	g.spellDefs[162] = &SpellDef{Num: 162, Name: "Gancho", Type: SpellTypeDamageHP,
		Vital: 5, Range: 4, IsPull: 1, PullTiles: 8}
	def := &NpcDef{Num: 97, Name: "Alvo", HP: 100, SpawnSecs: 99}
	g.npcDefs[97] = def
	n := testNpc(1, def, 5, 8) // 3 tiles à frente; puxar 8 pararia no conjurador
	g.mapNpcs[1] = []*MapNpc{n}

	g.castSpell(p.client, 0)
	if n.x != 5 || n.y != 6 { // adjacente ao conjurador (5,5): nunca sobrepõe
		t.Fatalf("puxão deveria parar adjacente ao conjurador em (5,6), está em (%d,%d)", n.x, n.y)
	}
}

// Empurra (IsPush): o acerto empurra o alvo PullTiles tiles na direção do
// golpe — MESMO campo do Atrai (antes o empurrão era fixo em 1 tile).
func TestPushShovesTargetNTiles(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.mp = 100
	p.spells = []int32{164}
	g.spellDefs[164] = &SpellDef{Num: 164, Name: "Palma", Type: SpellTypeDamageHP,
		Vital: 5, Range: 2, IsPush: 1, PullTiles: 4}
	def := &NpcDef{Num: 95, Name: "Alvo", HP: 100, SpawnSecs: 99}
	g.npcDefs[95] = def
	n := testNpc(1, def, 5, 6) // 1 tile à frente
	g.mapNpcs[1] = []*MapNpc{n}

	g.castSpell(p.client, 0)
	if n.hp >= 100 {
		t.Fatalf("dano não aplicou, hp=%d", n.hp)
	}
	if n.x != 5 || n.y != 10 { // empurrado 4: de (5,6) p/ (5,10)
		t.Fatalf("alvo deveria ser EMPURRADO 4 tiles p/ (5,10), está em (%d,%d)", n.x, n.y)
	}
}

// Empurrão de N tiles para no primeiro bloqueio (entidade no caminho).
func TestPushStopsAtEntityBlocker(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.mp = 100
	p.spells = []int32{164}
	g.spellDefs[164] = &SpellDef{Num: 164, Name: "Palma", Type: SpellTypeDamageHP,
		Vital: 5, Range: 2, IsPush: 1, PullTiles: 4}
	def := &NpcDef{Num: 95, Name: "Alvo", HP: 100, SpawnSecs: 99}
	g.npcDefs[95] = def
	n := testNpc(1, def, 5, 6)
	wall := testNpc(2, def, 5, 9) // bloqueia: o empurrado deve parar em (5,8)
	g.mapNpcs[1] = []*MapNpc{n, wall}

	g.castSpell(p.client, 0)
	if n.x != 5 || n.y != 8 {
		t.Fatalf("empurrão deveria parar antes do bloqueio em (5,8), está em (%d,%d)", n.x, n.y)
	}
}

// Tipo Alvo: acerta o alvo SELECIONADO (C_TARGET) em qualquer direção — aqui
// um NPC na diagonal ATRÁS do conjurador, fora da direção encarada.
func TestTargetSpellHitsSelectedNpcAnyDirection(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown) // encara BAIXO
	p.mp = 100
	p.spells = []int32{165}
	g.spellDefs[165] = &SpellDef{Num: 165, Name: "Marca", Type: SpellTypeTarget,
		Vital: 10, Range: 4, MPCost: 5}
	def := &NpcDef{Num: 94, Name: "Alvo", HP: 100, SpawnSecs: 99}
	g.npcDefs[94] = def
	n := testNpc(3, def, 7, 3) // diagonal p/ CIMA (dist Chebyshev 2)
	g.mapNpcs[1] = []*MapNpc{n}

	p.targetIdx = -3 // NPC do slot 3, como o C_TARGET grava
	g.castSpell(p.client, 0)
	if n.hp >= 100 {
		t.Fatalf("alvo selecionado devia tomar dano, hp=%d", n.hp)
	}
	if p.mp != 95 {
		t.Fatalf("custo devia ser gasto no acerto, mp=%d", p.mp)
	}
}

// Tipo Alvo sem alvo válido (nada selecionado ou fora do alcance): a técnica
// nem executa e o custo volta (refundSpellCost).
func TestTargetSpellRefundsWithoutValidTarget(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.mp = 100
	p.maxMp = 100
	p.spells = []int32{165}
	g.spellDefs[165] = &SpellDef{Num: 165, Name: "Marca", Type: SpellTypeTarget,
		Vital: 10, Range: 4, MPCost: 5}
	def := &NpcDef{Num: 94, Name: "Alvo", HP: 100, SpawnSecs: 99}
	g.npcDefs[94] = def
	n := testNpc(3, def, 5, 15) // longe: dist 10 > Alcance 4
	g.mapNpcs[1] = []*MapNpc{n}

	g.castSpell(p.client, 0) // nada selecionado
	if p.mp != 100 {
		t.Fatalf("sem alvo o custo devia voltar, mp=%d", p.mp)
	}
	p.targetIdx = -3 // selecionado, mas fora do alcance
	p.spellCD = nil  // limpa o cooldown p/ recastar já
	g.castSpell(p.client, 0)
	if n.hp < 100 {
		t.Fatalf("alvo fora do alcance não devia tomar dano, hp=%d", n.hp)
	}
	if p.mp != 100 {
		t.Fatalf("fora do alcance o custo devia voltar, mp=%d", p.mp)
	}
}

// Tipo Alvo em PvP: acerta o player selecionado em qualquer direção; o
// empurrão sai na direção conjurador→alvo (dirTowards), não na encarada.
func TestTargetSpellHitsSelectedPlayerAndKnocks(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	g.world.GetMap(1).Moral = 0 // zona de PvP
	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 3, 5, DirUp) // à ESQUERDA de A (fora da direção encarada)
	a.mp = 100
	a.spells = []int32{166}
	g.spellDefs[166] = &SpellDef{Num: 166, Name: "Marca", Type: SpellTypeTarget,
		Vital: 10, Range: 4, IsPush: 1, PullTiles: 2}

	a.targetIdx = 2
	g.castSpell(a.client, 0)
	if b.hp >= 100 {
		t.Fatalf("player alvo devia tomar dano, hp=%d", b.hp)
	}
	if b.x != 1 || b.y != 5 { // empurrado 2 p/ LONGE de A: de (3,5) p/ (1,5)
		t.Fatalf("alvo devia ser empurrado p/ (1,5), está em (%d,%d)", b.x, b.y)
	}
}

// Aura Mugen: players inimigos no raio do portador ficam desacelerados.
func TestMugenAuraSlowsPlayersInRadius(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 5, 7, DirUp) // a 2 tiles
	a.mp = 100
	a.spells = []int32{161}
	g.spellDefs[161] = &SpellDef{Num: 161, Name: "Mugen", Type: SpellTypeInata,
		BuffTarget: 0, BuffDurMs: 8000, AoE: 3, AuraSlowPct: 60}

	g.castSpell(a.client, 0)
	if got := g.updateSlowState(b); got != 60 {
		t.Fatalf("b dentro do raio deveria estar 60%% mais lento, veio %d", got)
	}
	b.x, b.y = 15, 15 // fora do raio
	if got := g.updateSlowState(b); got != 0 {
		t.Fatalf("fora do raio a lentidão deveria zerar, veio %d", got)
	}
	// portador não desacelera a si mesmo
	if got := g.auraSlowOn(a); got != 0 {
		t.Fatalf("o portador do Mugen não deveria se desacelerar, veio %d", got)
	}
	// expirou: sem lentidão mesmo dentro do raio
	b.x, b.y = 5, 6
	g.buffTick(nowMs() + 9000)
	if got := g.auraSlowOn(b); got != 0 {
		t.Fatalf("aura expirada não deveria desacelerar, veio %d", got)
	}
}

// Pontos direto em HP/EA: alocar sobe o vital máximo e persiste no Character.
func TestStatPointsIntoHPAndEA(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	g.recalcVitals(p)
	baseHP, baseMP := p.maxHp, p.maxMp
	p.points = 2

	g.useStatPoint(p.client, StatHP)
	g.useStatPoint(p.client, StatEA)
	if p.points != 0 {
		t.Fatalf("2 pontos deveriam ter sido gastos, restam %d", p.points)
	}
	if p.maxHp != baseHP+pointHPGain {
		t.Fatalf("ponto em HP deveria dar +%d: base=%d veio=%d", pointHPGain, baseHP, p.maxHp)
	}
	if p.maxMp != baseMP+pointEAGain {
		t.Fatalf("ponto em EA deveria dar +%d: base=%d veio=%d", pointEAGain, baseMP, p.maxMp)
	}
	// sem pontos livres: não aloca
	g.useStatPoint(p.client, StatHP)
	if p.hpPoints != 1 {
		t.Fatalf("sem pontos livres não deveria alocar, hpPoints=%d", p.hpPoints)
	}
}
