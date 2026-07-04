package main

import "testing"

func testNpc(slot int, def *NpcDef, x, y int32) *MapNpc {
	return &MapNpc{slot: slot, def: def, x: x, y: y, hp: def.HP, alive: true}
}

func TestLineProjectileShapeLaunchesSideBySide(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.mp = 100
	p.spells = []int32{80}
	g.spellDefs[80] = &SpellDef{
		Num: 80, Name: "Tridente", Type: SpellTypeReta, Shape: SpellShapeLine,
		Range: 1, AoE: 1, Vital: 10, MPCost: 0, ProjSpeed: 30,
	}

	def := &NpcDef{Num: 80, Name: "Alvo", HP: 100, SpawnSecs: 99}
	g.npcDefs[80] = def
	left := testNpc(1, def, 4, 6)
	center := testNpc(2, def, 5, 6)
	right := testNpc(3, def, 6, 6)
	g.mapNpcs[1] = []*MapNpc{left, center, right}

	g.castSpell(p.client, 0)
	if got := len(g.projectiles[1]); got != 3 {
		t.Fatalf("esperava 3 projéteis lado a lado, veio %d", got)
	}
	g.projectileTick(nowMs() + 1000)
	if left.hp >= 100 || center.hp >= 100 || right.hp >= 100 {
		t.Fatalf("projéteis não acertaram as três lanes: left=%d center=%d right=%d", left.hp, center.hp, right.hp)
	}
}

func TestAzulRecastTeleportsToActiveProjectile(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.mp = 100
	p.spells = []int32{82}
	g.spellDefs[82] = &SpellDef{
		Num: 82, Name: "Azul", Type: SpellTypeReta, RecastTele: 1,
		Range: 5, Vital: 10, MPCost: 10, CDTime: 10000, ProjSpeed: 30,
	}

	g.castSpell(p.client, 0)
	if got := len(g.projectiles[1]); got != 1 {
		t.Fatalf("esperava 1 projétil do Azul, veio %d", got)
	}
	g.projectileTick(nowMs() + 30)
	if pr := g.activeProjectile(p, 82); pr == nil || pr.x != 5 || pr.y != 6 {
		t.Fatalf("projétil não avançou para o tile esperado: %+v", pr)
	}

	g.castSpell(p.client, 0) // recast antes do cooldown acabar
	if p.x != 5 || p.y != 6 {
		t.Fatalf("recast do Azul deveria teleportar para o projétil, pos=%d,%d", p.x, p.y)
	}
	if got := len(g.projectiles[1]); got != 0 {
		t.Fatalf("projétil deveria sumir após o recast, restaram %d", got)
	}
	if p.mp != 90 {
		t.Fatalf("recast não deveria gastar MP de novo, mp=%d", p.mp)
	}
}

// O cast de teste (dev usando spell não aprendida via hotbar) também deve
// respeitar o recast-teleporte — era por onde o bug "só solta a reta" passava.
func TestRecastTeleportWorksInDevTestMode(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.mp = 100 // testMode agora COBRA o custo (só pula level/aprendizado)
	g.spellDefs[83] = &SpellDef{
		Num: 83, Name: "Azul", Type: SpellTypeReta, RecastTele: 1,
		Range: 5, Vital: 10, MPCost: 10, CDTime: 5000, ProjSpeed: 30,
	}

	g.castSpellNum(p, 83, true) // testMode: pula level/aprendizado
	if got := len(g.projectiles[1]); got != 1 {
		t.Fatalf("esperava 1 projétil no cast de teste, veio %d", got)
	}
	g.projectileTick(nowMs() + 30)

	g.castSpellNum(p, 83, true) // recast em testMode deve teleportar, não relançar
	if p.x != 5 || p.y != 6 {
		t.Fatalf("recast em testMode deveria teleportar para o projétil, pos=%d,%d", p.x, p.y)
	}
	if got := len(g.projectiles[1]); got != 0 {
		t.Fatalf("recast em testMode não deveria lançar outro projétil, restaram %d", got)
	}
}

func TestConeAreaShapeHitsGeometricTiles(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.mp = 100
	p.spells = []int32{81}
	g.spellDefs[81] = &SpellDef{
		Num: 81, Name: "Cone", Type: SpellTypeArea, Shape: SpellShapeCone,
		Range: 3, AoE: 2, Vital: 12, MPCost: 0,
	}

	def := &NpcDef{Num: 81, Name: "Alvo", HP: 100, SpawnSecs: 99}
	g.npcDefs[81] = def
	nearSide := testNpc(1, def, 4, 6)
	farSide := testNpc(2, def, 3, 7)
	center := testNpc(3, def, 5, 8)
	outside := testNpc(4, def, 2, 7)
	g.mapNpcs[1] = []*MapNpc{nearSide, farSide, center, outside}

	g.castSpell(p.client, 0)
	if nearSide.hp >= 100 || farSide.hp >= 100 || center.hp >= 100 {
		t.Fatalf("cone não acertou todos os alvos esperados: near=%d far=%d center=%d", nearSide.hp, farSide.hp, center.hp)
	}
	if outside.hp != 100 {
		t.Fatalf("cone acertou alvo fora da geometria: hp=%d", outside.hp)
	}
}
