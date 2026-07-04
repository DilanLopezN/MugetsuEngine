package main

import "testing"

func TestDojutsuDodge(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // zona de PvP

	a := g.mkPlayer(t, 1, 5, 5, DirDown)
	b := g.mkPlayer(t, 2, 5, 6, DirUp)
	b.level, b.mp = 20, 100
	g.dojutsuDefs[1].DodgePct = 100 // determinístico p/ o teste

	g.doDojutsu(b.client, 1) // ativa Sharingan
	if b.dojutsu != 1 {
		t.Fatalf("técnica ocular não ativou")
	}
	g.attack(a.client) // a bate em b -> deve esquivar (Kawarimi)
	if b.hp != 100 {
		t.Fatalf("técnica ocular 100%% não esquivou: hp=%d", b.hp)
	}

	g.doDojutsu(b.client, 0) // desativa
	a.lastAttack = 0
	g.attack(a.client)
	if b.hp >= 100 {
		t.Fatalf("sem técnica ocular deveria levar dano: hp=%d", b.hp)
	}
}

func TestDojutsuExpires(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.level, p.mp = 20, 100
	g.doDojutsu(p.client, 1)
	if p.dojutsu == 0 {
		t.Fatalf("técnica ocular não ativou")
	}
	p.dojutsuUntil = nowMs() - 1 // força expiração
	g.dojutsuTick(nowMs())
	if p.dojutsu != 0 {
		t.Fatalf("técnica ocular não expirou no tick")
	}
}

func TestDojutsuBoostsAttributeWhileActive(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.level, p.mp = 20, 100
	baseAgi := p.getStat(StatAgi)
	g.dojutsuDefs[3] = &DojutsuDef{
		Num: 3, Name: "Teste Agi", DurationMs: 10000, MPCost: 0, ReqLevel: 1,
		BoostKind: BoostAgi, BoostAmount: 7,
	}

	g.doDojutsu(p.client, 3)
	if got := p.getStat(StatAgi); got != baseAgi+7 {
		t.Fatalf("boost de agi errado: got=%d want=%d", got, baseAgi+7)
	}

	g.doDojutsu(p.client, 0)
	if got := p.getStat(StatAgi); got != baseAgi {
		t.Fatalf("boost de agi não foi removido: got=%d want=%d", got, baseAgi)
	}
}

func TestDojutsuBoostsMaxVitalsWhileActive(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.level = 20
	g.recalcVitals(p)
	baseHP, baseMP := p.maxHp, p.maxMp
	g.dojutsuDefs[4] = &DojutsuDef{
		Num: 4, Name: "Teste HP", DurationMs: 10000, MPCost: 0, ReqLevel: 1,
		BoostKind: BoostMaxHP, BoostAmount: 80,
	}

	g.doDojutsu(p.client, 4)
	if p.maxHp != baseHP+80 {
		t.Fatalf("boost de maxHP errado: got=%d want=%d", p.maxHp, baseHP+80)
	}

	g.doDojutsu(p.client, 0)
	if p.maxHp != baseHP {
		t.Fatalf("boost de maxHP não foi removido: got=%d want=%d", p.maxHp, baseHP)
	}

	g.dojutsuDefs[5] = &DojutsuDef{
		Num: 5, Name: "Teste MP", DurationMs: 10000, MPCost: 0, ReqLevel: 1,
		BoostKind: BoostMaxMP, BoostAmount: 60,
	}
	g.doDojutsu(p.client, 5)
	if p.maxMp != baseMP+60 {
		t.Fatalf("boost de maxMP errado: got=%d want=%d", p.maxMp, baseMP+60)
	}
}

func TestDojutsuDefRoundTripIncludesBoostFields(t *testing.T) {
	want := &DojutsuDef{
		Num: 8, Name: "Mangekyo", DurationMs: 9000, MPCost: 35, ReqLevel: 12,
		DodgePct: 25, ReflectPct: 10, Anim: 4, CDTimeMs: 22000,
		BoostKind: BoostInt, BoostAmount: 9,
	}
	b := NewBuffer()
	writeDojutsuDef(b, want)

	got := readDojutsuDef(FromBytes(b.Bytes()))
	if got.Num != want.Num || got.Name != want.Name || got.DurationMs != want.DurationMs ||
		got.MPCost != want.MPCost || got.ReqLevel != want.ReqLevel ||
		got.DodgePct != want.DodgePct || got.ReflectPct != want.ReflectPct ||
		got.Anim != want.Anim || got.CDTimeMs != want.CDTimeMs ||
		got.BoostKind != want.BoostKind || got.BoostAmount != want.BoostAmount {
		t.Fatalf("round-trip técnica ocular divergente: got=%+v want=%+v", got, want)
	}
}
