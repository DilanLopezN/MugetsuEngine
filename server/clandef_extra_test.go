package main

import "testing"

// round-trip do wire do clã (deve casar com client/src/claneditor.lua)
func TestClanDefRoundTrip(t *testing.T) {
	in := &ClanDef{Num: 3, Name: "Clã Gojo", Desc: "Seis Olhos",
		Stats: [5]int32{1, 2, 3, 4, 5}, Spells: []int32{7, 9},
		StartMap: 4, StartX: 11, StartY: 12}
	b := NewBuffer()
	writeClanDef(b, in)
	out := readClanDef(FromBytes(b.Bytes()))
	if out.Name != in.Name || out.Desc != in.Desc || out.StartMap != 4 || out.StartX != 11 || out.StartY != 12 {
		t.Fatalf("round-trip base errado: %+v", out)
	}
	for i := 0; i < 5; i++ {
		if out.Stats[i] != in.Stats[i] {
			t.Fatalf("stat %d: %d != %d", i, out.Stats[i], in.Stats[i])
		}
	}
	if len(out.Spells) != 2 || out.Spells[0] != 7 || out.Spells[1] != 9 {
		t.Fatalf("spells errados: %v", out.Spells)
	}
}

// applyClan soma bônus aos stats, concede técnicas de clã e fixa o spawn.
func TestApplyClanBonusSpellsSpawn(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.spellDefs[200] = &SpellDef{Num: 200, Name: "Técnica de Clã", Type: SpellTypeDamageHP}
	g.clanDefs[9] = &ClanDef{Num: 9, Name: "Clã Teste", Stats: [5]int32{2, 0, 5, 0, 1},
		Spells: []int32{200}, StartMap: 6, StartX: 8, StartY: 3}
	ch := &Character{Stats: [5]int32{3, 3, 3, 3, 3}, Spells: []int32{1}}
	g.applyClan(ch, 9)
	if ch.Stats[0] != 5 || ch.Stats[2] != 8 || ch.Stats[4] != 4 {
		t.Fatalf("bônus de stats não somou: %v", ch.Stats)
	}
	if len(ch.Spells) != 2 || ch.Spells[1] != 200 {
		t.Fatalf("técnica de clã não concedida: %v", ch.Spells)
	}
	if ch.Map != 6 || ch.X != 8 || ch.Y != 3 {
		t.Fatalf("spawn do clã não aplicado: %d/%d/%d", ch.Map, ch.X, ch.Y)
	}
	// clanSpawn usa o mesmo ponto
	m, x, y := g.clanSpawn(9)
	if m != 6 || x != 8 || y != 3 {
		t.Fatalf("clanSpawn errado: %d/%d/%d", m, x, y)
	}
}

// em zona segura (Moral != 0) a técnica é bloqueada: não gasta EA nem cura.
func TestSpellBlockedInSafeZone(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.spellDefs[40] = &SpellDef{Num: 40, Name: "Foco", Type: SpellTypeHealMP, Vital: 7, MPCost: 10}
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.spells = []int32{40}
	p.maxMp, p.mp = 100, 30

	// mapa 1 é zona SEGURA por padrão agora → cast bloqueado
	g.world.GetMap(1).Moral = MoralSafe
	g.castSpell(p.client, 0)
	if p.mp != 30 {
		t.Fatalf("zona segura deveria bloquear o cast (mp=%d, queria 30)", p.mp)
	}
	// zona perigosa → cast funciona (gasta EA)
	g.world.GetMap(1).Moral = MoralDanger
	g.castSpell(p.client, 0)
	if p.mp == 30 {
		t.Fatalf("zona perigosa deveria permitir o cast (mp continuou 30)")
	}
}

// mapa novo (BlankMap) nasce como zona segura.
func TestBlankMapIsSafeByDefault(t *testing.T) {
	if BlankMap().Moral != MoralSafe {
		t.Fatalf("mapa novo deveria nascer seguro (Moral=%d)", BlankMap().Moral)
	}
}
