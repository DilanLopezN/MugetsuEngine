package main

import "testing"

func testNpc(slot int, def *NpcDef, x, y int32) *MapNpc {
	return &MapNpc{slot: slot, def: def, x: x, y: y, hp: def.HP, alive: true}
}

func TestLineProjectileShapeLaunchesSideBySide(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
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

func TestConeAreaShapeHitsGeometricTiles(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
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
