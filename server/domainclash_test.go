package main

import "testing"

// helper: spell de domínio com teleporte p/ um mapa próprio.
func teleDomainDef(num, toMap int32) *SpellDef {
	return &SpellDef{Num: num, Name: "Dom" + string(rune('0'+num%10)), Type: SpellTypeDomain,
		Map: toMap, X: 5, Y: 5, DomainTeleMode: 1, DomainDur: 60000,
		DomainDot: 100, DomainTickMs: 500, AoE: 6}
}

// Execução: alvo com ≤ X% de vida morre na hora; acima disso, dano normal.
func TestExecutePctKillsLowHPTarget(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	for mm := int32(1); mm <= 12; mm++ { g.world.GetMap(mm).Moral = 0 } // arenas/combate = zona perigosa
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.mp = 100
	p.spells = []int32{140}
	g.spellDefs[140] = &SpellDef{Num: 140, Name: "Fim", Type: SpellTypeDamageHP,
		Vital: 5, Range: 1, ExecutePct: 10}
	def := &NpcDef{Num: 95, Name: "Alvo", HP: 100, SpawnSecs: 99}
	g.npcDefs[95] = def
	n := testNpc(1, def, 5, 6)
	g.mapNpcs[1] = []*MapNpc{n}

	n.hp = 15 // 15% > 10%: não executa, dano normal (5)
	g.castSpell(p.client, 0)
	if !n.alive || n.hp != 10 {
		t.Fatalf("acima do limiar deveria ser dano normal: alive=%v hp=%d", n.alive, n.hp)
	}
	g.castSpell(p.client, 0) // agora 10% exato: executa
	if n.alive {
		t.Fatalf("alvo com 10%% de vida deveria ser executado")
	}
}

// Domínio simples com MAIS EA rompe o domínio inimigo e todos voltam.
func TestSimpleDomainBreaksWithMoreEA(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	for mm := int32(1); mm <= 12; mm++ { g.world.GetMap(mm).Moral = 0 } // arenas/combate = zona perigosa
	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 5, 6, DirUp)
	a.mp, a.maxMp = 50, 200
	b.mp, b.maxMp = 100, 200
	a.spells = []int32{150}
	b.spells = []int32{151}
	g.spellDefs[150] = teleDomainDef(150, 2)
	g.spellDefs[151] = &SpellDef{Num: 151, Name: "Domínio Simples", Type: SpellTypeSimpleD}

	g.castSpell(a.client, 0) // a abre o domínio: a e b vão pro mapa 2
	if a.domain == nil || a.mapNum != 2 || b.mapNum != 2 {
		t.Fatalf("domínio não abriu/teleportou: dom=%v a=%d b=%d", a.domain != nil, a.mapNum, b.mapNum)
	}
	g.castSpell(b.client, 0) // b tem mais EA: rompe
	if a.domain != nil {
		t.Fatalf("domínio deveria ter sido rompido pelo Domínio Simples")
	}
	if a.mapNum != 1 || b.mapNum != 1 {
		t.Fatalf("todos deveriam voltar ao mapa 1: a=%d b=%d", a.mapNum, b.mapNum)
	}
}

// Domínio simples com MENOS EA: domínio fica e o conjurador ganha 45% de
// redução SÓ contra o dano daquele domínio.
func TestSimpleDomainShieldWithLessEA(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	for mm := int32(1); mm <= 12; mm++ { g.world.GetMap(mm).Moral = 0 } // arenas/combate = zona perigosa
	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 5, 6, DirUp)
	a.mp, a.maxMp = 150, 200
	b.mp, b.maxMp = 100, 200
	b.hp, b.maxHp = 200, 200
	a.spells = []int32{150}
	b.spells = []int32{151}
	g.spellDefs[150] = teleDomainDef(150, 2)
	g.spellDefs[151] = &SpellDef{Num: 151, Name: "Domínio Simples", Type: SpellTypeSimpleD}

	g.castSpell(a.client, 0)
	g.castSpell(b.client, 0) // b tem menos EA: só mitiga
	if a.domain == nil {
		t.Fatalf("domínio deveria permanecer (dono tem mais EA)")
	}
	if got := b.domainShields[a.index]; got != 45 {
		t.Fatalf("escudo de 45%% não aplicou: %d", got)
	}
	// dono com domínio ativo NÃO pode usar domínio simples
	a.spells = append(a.spells, 151)
	g.castSpellNum(a, 151, false)
	if got := a.domainShields[b.index]; got != 0 {
		t.Fatalf("dono de domínio não deveria conseguir usar domínio simples")
	}
	// o DoT do domínio de a chega 45%% reduzido em b (100 → 55)
	g.domainPulse(a, a.domain)
	if b.hp != 145 {
		t.Fatalf("DoT deveria ser 55 com escudo (hp 145), veio hp=%d", b.hp)
	}
}

// No empate, o tick dos DOIS domínios de mapa alcança o mapa inteiro — antes,
// só o último a abrir "ticava" (o alcance ficava preso ao raio AoE do dono).
func TestClashBothMapDomainsTickWholeMap(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	for mm := int32(1); mm <= 12; mm++ { g.world.GetMap(mm).Moral = 0 } // arenas/combate = zona perigosa
	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 5, 6, DirUp)
	a.mp, b.mp = 500, 500
	a.hp, a.maxHp = 500, 500
	b.hp, b.maxHp = 500, 500
	// colisão 5–20% (coexistência SEM embate — no empate <5% o tick é suspenso)
	a.refinePoints, b.refinePoints = 10, 11
	a.spells = []int32{150}
	b.spells = []int32{152}
	g.spellDefs[150] = teleDomainDef(150, 2) // AoE 6, mas mapWide
	g.spellDefs[152] = teleDomainDef(152, 3)

	g.castSpell(a.client, 0) // a e b vão pro mapa 2
	g.castSpell(b.client, 0) // empate: b abre SEM teleportar
	// afasta os dois além do raio AoE (6): o tick deve alcançar mesmo assim
	a.x, a.y = 0, 0
	b.x, b.y = 20, 20
	g.domainPulse(a, a.domain)
	g.domainPulse(b, b.domain)
	if b.hp >= 500 {
		t.Fatalf("domínio do PRIMEIRO a abrir (a) deveria ticar map-wide, hp b=%d", b.hp)
	}
	if a.hp >= 500 {
		t.Fatalf("domínio do segundo (b, teleporte negado) deveria ticar map-wide, hp a=%d", a.hp)
	}
}

// Dono de domínio desconectando: domínio encerra e a vítima teleportada volta.
func TestLeaveEndsDomainAndReturnsVictim(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	for mm := int32(1); mm <= 12; mm++ { g.world.GetMap(mm).Moral = 0 } // arenas/combate = zona perigosa
	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 5, 6, DirUp)
	a.mp, b.mp = 100, 100
	a.spells = []int32{150}
	g.spellDefs[150] = teleDomainDef(150, 2)

	g.castSpell(a.client, 0)
	if a.mapNum != 2 || b.mapNum != 2 {
		t.Fatalf("domínio deveria teleportar os dois: a=%d b=%d", a.mapNum, b.mapNum)
	}
	g.leave(a.client) // dono cai
	if b.mapNum != 1 {
		t.Fatalf("vítima deveria voltar ao mapa de origem quando o dono desconecta, mapa=%d", b.mapNum)
	}
}

// Vítima teleportada desconectando: posição restaurada pra origem (não salva
// dentro da arena) e o vínculo de alvo é desfeito (índice pode ser reutilizado).
func TestLeaveRestoresTeleportedVictimPosition(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	for mm := int32(1); mm <= 12; mm++ { g.world.GetMap(mm).Moral = 0 } // arenas/combate = zona perigosa
	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 5, 6, DirUp)
	a.mp, b.mp = 100, 100
	a.spells = []int32{150}
	g.spellDefs[150] = teleDomainDef(150, 2)

	g.castSpell(a.client, 0)
	if b.mapNum != 2 {
		t.Fatalf("vítima deveria estar na arena, mapa=%d", b.mapNum)
	}
	g.leave(b.client) // vítima cai dentro da arena
	if b.mapNum != 1 || b.x != 5 || b.y != 6 {
		t.Fatalf("posição da vítima deveria voltar à origem antes de salvar: mapa=%d %d,%d", b.mapNum, b.x, b.y)
	}
	if a.domain == nil || a.domain.targetIdx != 0 {
		t.Fatalf("vínculo de alvo deveria ser desfeito (targetIdx=0)")
	}
}

// Todo domínio dura 20s fixos, independente do DomainDur do editor.
func TestDomainFixedTwentySecondDuration(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	for mm := int32(1); mm <= 12; mm++ { g.world.GetMap(mm).Moral = 0 } // arenas/combate = zona perigosa
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.mp = 100
	p.spells = []int32{150}
	g.spellDefs[150] = teleDomainDef(150, 2) // DomainDur do def é ignorado

	before := nowMs()
	g.castSpell(p.client, 0)
	if p.domain == nil {
		t.Fatalf("domínio não abriu")
	}
	rem := p.domain.endsAtMs - before
	if rem < 19500 || rem > 20500 {
		t.Fatalf("duração deveria ser fixa em ~20000ms, veio %d", rem)
	}
}

// Empate (<5%% de refinamento) 1x1: sem escudo, duelo de consumo de EA com
// custo crescente; domínios congelados durante o embate; quem zera perde.
func TestDomainTieDuelDrainsEAAndResolves(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	for mm := int32(1); mm <= 12; mm++ { g.world.GetMap(mm).Moral = 0 } // arenas/combate = zona perigosa
	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 5, 6, DirUp)
	a.mp, a.maxMp = 400, 500
	b.mp, b.maxMp = 250, 500
	a.refinePoints, b.refinePoints = 10, 10 // 0% de diferença: EMPATE
	a.spells = []int32{150}
	b.spells = []int32{152}
	g.spellDefs[150] = teleDomainDef(150, 2)
	g.spellDefs[152] = teleDomainDef(152, 3)

	g.castSpell(a.client, 0)
	g.castSpell(b.client, 0)
	if a.domain == nil || b.domain == nil {
		t.Fatalf("empate deveria manter os dois domínios abertos")
	}
	if len(g.clashDuels) != 1 {
		t.Fatalf("empate 1x1 deveria armar o duelo de EA, duels=%d", len(g.clashDuels))
	}
	if a.domainShields[b.index] != 0 || b.domainShields[a.index] != 0 {
		t.Fatalf("empate não dá escudo pra ninguém")
	}

	now := nowMs()
	g.domainDuelTick(now + 1100) // tique 1: -100
	if a.mp != 300 || b.mp != 150 {
		t.Fatalf("tique 1 deveria drenar 100 de cada: a=%d b=%d", a.mp, b.mp)
	}
	if a.domain == nil || b.domain == nil {
		t.Fatalf("domínios não podem se desfazer durante o embate")
	}
	if a.domain.endsAtMs < now+1100 {
		t.Fatalf("expiração deveria estar congelada durante o duelo")
	}
	g.domainDuelTick(now + 2200) // tique 2: -100
	if a.mp != 200 || b.mp != 50 {
		t.Fatalf("tique 2 deveria manter ambos vivos: a=%d b=%d", a.mp, b.mp)
	}
	g.domainDuelTick(now + 3300) // tique 3: -150, b zera → a vence
	if b.domain != nil {
		t.Fatalf("b zerou a EA: o domínio dele deveria cair")
	}
	if a.domain == nil {
		t.Fatalf("a venceu o embate: o domínio dele deveria ficar")
	}
	if len(g.clashDuels) != 0 {
		t.Fatalf("duelo deveria ter sido resolvido")
	}
	if a.domain.endsAtMs < now+3300+domainFixedDurMs-100 {
		t.Fatalf("domínio vencedor deveria reiniciar 20s, ends=%d now=%d", a.domain.endsAtMs, now+3300)
	}
}

// Durante o EMBATE, o tick de domínio entre os duelistas fica suspenso; volta
// a valer quando o embate resolve (só o domínio vencedor tica).
func TestNoDomainTickBetweenDuelists(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	for mm := int32(1); mm <= 12; mm++ { g.world.GetMap(mm).Moral = 0 } // arenas/combate = zona perigosa
	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 5, 6, DirUp)
	a.mp, a.maxMp = 400, 500
	b.mp, b.maxMp = 250, 500
	a.hp, a.maxHp = 500, 500
	b.hp, b.maxHp = 500, 500
	a.refinePoints, b.refinePoints = 10, 10 // empate → embate
	a.spells = []int32{150}
	b.spells = []int32{152}
	g.spellDefs[150] = teleDomainDef(150, 2)
	g.spellDefs[152] = teleDomainDef(152, 3)

	g.castSpell(a.client, 0)
	g.castSpell(b.client, 0)
	if len(g.clashDuels) != 1 {
		t.Fatalf("embate deveria estar armado")
	}
	// desempatando: NENHUM tick de domínio entre os dois
	g.domainPulse(a, a.domain)
	g.domainPulse(b, b.domain)
	if a.hp != 500 || b.hp != 500 {
		t.Fatalf("tick de domínio não pode rolar durante o embate: a=%d b=%d", a.hp, b.hp)
	}
	// resolve o embate (b tem menos EA e zera primeiro) → só o domínio de a fica
	now := nowMs()
	g.domainDuelTick(now + 1100)
	g.domainDuelTick(now + 2200)
	g.domainDuelTick(now + 3300)
	if a.domain == nil || b.domain != nil {
		t.Fatalf("a deveria vencer o embate: aDom=%v bDom=%v", a.domain != nil, b.domain != nil)
	}
	g.domainPulse(a, a.domain) // agora o tick do vencedor VOLTA a valer
	if b.hp >= 500 {
		t.Fatalf("após vencer o embate, o domínio de a deveria ticar em b, hp=%d", b.hp)
	}
	if a.hp != 500 {
		t.Fatalf("a não deveria tomar dano (domínio de b caiu), hp=%d", a.hp)
	}
}

func TestDomainDuelDrainScalesEveryThreeSeconds(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	for mm := int32(1); mm <= 12; mm++ { g.world.GetMap(mm).Moral = 0 } // arenas/combate = zona perigosa
	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 5, 6, DirUp)
	a.mp, a.maxMp = 1000, 1000
	b.mp, b.maxMp = 1000, 1000
	a.refinePoints, b.refinePoints = 10, 10
	a.spells = []int32{150}
	b.spells = []int32{152}
	g.spellDefs[150] = teleDomainDef(150, 2)
	g.spellDefs[152] = teleDomainDef(152, 3)

	g.castSpell(a.client, 0)
	g.castSpell(b.client, 0)
	now := nowMs()
	g.domainDuelTick(now + 1100) // -100
	g.domainDuelTick(now + 3100) // -150
	g.domainDuelTick(now + 6100) // -200
	if a.mp != 550 || b.mp != 550 {
		t.Fatalf("em 6s o consumo por tique deveria chegar a 200: a=%d b=%d", a.mp, b.mp)
	}
}

func TestDomainDuelWinnerKeepsBothInsideAndLocksRecast(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	for mm := int32(1); mm <= 12; mm++ { g.world.GetMap(mm).Moral = 0 } // arenas/combate = zona perigosa
	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 5, 6, DirUp)
	a.mp, a.maxMp = 250, 500
	b.mp, b.maxMp = 500, 500
	a.hp, a.maxHp = 500, 500
	b.hp, b.maxHp = 500, 500
	a.refinePoints, b.refinePoints = 10, 10
	a.spells = []int32{150}
	b.spells = []int32{152}
	g.spellDefs[150] = teleDomainDef(150, 2)
	g.spellDefs[152] = teleDomainDef(152, 3)

	g.castSpell(a.client, 0) // a teleporta ambos para a arena 2
	g.castSpell(b.client, 0) // b abre em empate; teleporte fica suspenso
	now := nowMs()
	g.domainDuelTick(now + 1100)
	g.domainDuelTick(now + 2200)
	g.domainDuelTick(now + 3300)
	if a.domain != nil || b.domain == nil {
		t.Fatalf("b deveria vencer: aDom=%v bDom=%v", a.domain != nil, b.domain != nil)
	}
	if a.mapNum != 3 || b.mapNum != 3 {
		t.Fatalf("ambos deveriam ficar no mapa do domínio vencedor: a=%d b=%d", a.mapNum, b.mapNum)
	}
	if b.domain.endsAtMs < now+3300+domainFixedDurMs-100 {
		t.Fatalf("tempo do domínio vencedor deveria reiniciar em 20s")
	}
	if b.domain.nextTickMs <= now+3300 {
		t.Fatalf("tick do domínio vencedor não deveria disparar imediatamente após a vitória")
	}
	g.domainTick(now + 3300)
	if a.hp != 500 {
		t.Fatalf("perdedor não deveria tomar tick no mesmo instante da vitória, hp=%d", a.hp)
	}
	a.mp, b.mp = 1000, 1000
	a.spellCD, b.spellCD = nil, nil
	g.castSpellNum(a, 150, true)
	g.castSpellNum(b, 152, true)
	if a.domain != nil || b.domain.spellNum != 152 {
		t.Fatalf("ambos deveriam estar bloqueados de reconjurar até sair do domínio")
	}
}

// Empate com 3+ domínios no mapa: sem barra — desempata direto por quem tem
// mais EA no momento.
func TestDomainTieInstantWithThreeOwners(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	for mm := int32(1); mm <= 12; mm++ { g.world.GetMap(mm).Moral = 0 } // arenas/combate = zona perigosa
	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 5, 6, DirUp)
	c := g.mkPlayer(t, 3, 6, 5, DirDown)
	a.mp, b.mp, c.mp = 200, 150, 300 // c tem mais EA que os dois
	a.refinePoints, b.refinePoints, c.refinePoints = 10, 10, 10
	a.spells, b.spells, c.spells = []int32{150}, []int32{152}, []int32{153}
	// domínios SEM teleporte (área): os três ficam no mesmo mapa e colidem
	for _, num := range []int32{150, 152, 153} {
		g.spellDefs[num] = &SpellDef{Num: num, Name: "DomArea", Type: SpellTypeDomain,
			DomainDot: 10, DomainTickMs: 500, AoE: 8}
	}

	g.castSpell(a.client, 0) // a abre (leva o mais próximo junto)
	g.castSpell(b.client, 0) // empate 1x1 com a → duelo armado
	g.castSpell(c.client, 0) // 3º domínio: empates resolvidos por EA na hora
	if c.domain == nil {
		t.Fatalf("c tem mais EA: o domínio dele deveria abrir e vencer os empates")
	}
	if a.domain != nil || b.domain != nil {
		t.Fatalf("a e b deveriam perder o empate por EA: a=%v b=%v", a.domain != nil, b.domain != nil)
	}
	if len(g.clashDuels) != 0 {
		t.Fatalf("duelo de a×b deveria dissolver quando os domínios caíram")
	}
}

// Colisão >20%%: quem tem mais refinamento sobrepõe (cancela) o domínio ativo.
func TestDomainOverrideWithHigherRefinement(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	for mm := int32(1); mm <= 12; mm++ { g.world.GetMap(mm).Moral = 0 } // arenas/combate = zona perigosa
	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 5, 6, DirUp)
	a.mp, b.mp = 100, 100
	a.refinePoints, b.refinePoints = 10, 15 // b tem 50% a mais
	a.spells = []int32{150}
	b.spells = []int32{152}
	g.spellDefs[150] = teleDomainDef(150, 2)
	g.spellDefs[152] = teleDomainDef(152, 3)

	g.castSpell(a.client, 0) // a abre (leva b junto pro mapa 2)
	g.castSpell(b.client, 0) // b abre com +50% refinamento: sobrepõe o de a
	if a.domain != nil {
		t.Fatalf("domínio de a deveria ter sido sobreposto")
	}
	if b.domain == nil {
		t.Fatalf("domínio de b deveria estar ativo")
	}
}

// Supressão: abrir domínio contra dono com >20%% mais refinamento falha.
func TestDomainSuppressedByHigherRefinement(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	for mm := int32(1); mm <= 12; mm++ { g.world.GetMap(mm).Moral = 0 } // arenas/combate = zona perigosa
	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 5, 6, DirUp)
	a.mp, b.mp = 100, 100
	a.refinePoints, b.refinePoints = 15, 10 // a tem 50% a mais
	a.spells = []int32{150}
	b.spells = []int32{152}
	g.spellDefs[150] = teleDomainDef(150, 2)
	g.spellDefs[152] = teleDomainDef(152, 3)

	g.castSpell(a.client, 0)
	g.castSpell(b.client, 0) // b tenta abrir: suprimido
	if b.domain != nil {
		t.Fatalf("domínio de b deveria ter sido suprimido")
	}
	if a.domain == nil {
		t.Fatalf("domínio de a deveria continuar ativo")
	}
}

// Colisão ≤20%%: ambos abertos no MESMO mapa (sem teleporte do novo) e o mais
// refinado ganha a diferença como redução contra o domínio do outro.
func TestDomainClashCoexistsAndShields(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	for mm := int32(1); mm <= 12; mm++ { g.world.GetMap(mm).Moral = 0 } // arenas/combate = zona perigosa
	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 5, 6, DirUp)
	a.mp, b.mp = 100, 100
	a.refinePoints, b.refinePoints = 10, 11 // b tem ~10% a mais (≤20)
	a.spells = []int32{150}
	b.spells = []int32{152}
	g.spellDefs[150] = teleDomainDef(150, 2)
	g.spellDefs[152] = teleDomainDef(152, 3)

	g.castSpell(a.client, 0) // a abre: a e b no mapa 2
	g.castSpell(b.client, 0) // b abre em colisão: NINGUÉM teleporta pro mapa 3
	if a.domain == nil || b.domain == nil {
		t.Fatalf("os dois domínios deveriam estar ativos (colisão)")
	}
	if a.mapNum != 2 || b.mapNum != 2 {
		t.Fatalf("colisão deveria manter todos no mesmo mapa: a=%d b=%d", a.mapNum, b.mapNum)
	}
	if got := b.domainShields[a.index]; got != 10 {
		t.Fatalf("b (mais refinado) deveria ter escudo de 10%% contra o domínio de a, veio %d", got)
	}
	if got := a.domainShields[b.index]; got != 0 {
		t.Fatalf("a (menos refinado) não deveria ter escudo, veio %d", got)
	}
	// quando o domínio de a acaba, o escudo pareado de b contra a some
	g.endDomain(a)
	if got := b.domainShields[a.index]; got != 0 {
		t.Fatalf("escudo deveria sumir com o fim do domínio de a, veio %d", got)
	}
}
