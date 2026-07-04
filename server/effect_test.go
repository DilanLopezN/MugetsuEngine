package main

import "testing"

func TestDoTDamagesNpcOverTime(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.spells = []int32{8} // Senbon Envenenada (DamageHP + DoT)
	p.mp = 100

	def := &NpcDef{Num: 50, Name: "Alvo", HP: 100, SpawnSecs: 99}
	g.npcDefs[50] = def
	n := &MapNpc{slot: 1, def: def, x: 5, y: 6, hp: 100, alive: true}
	g.mapNpcs[1] = []*MapNpc{n}

	g.castSpell(p.client, 0) // hit inicial + registra o DoT
	afterHit := n.hp
	if afterHit >= 100 {
		t.Fatalf("hit inicial não causou dano: %d", n.hp)
	}
	if len(g.effects) != 1 {
		t.Fatalf("DoT não registrado: %d efeitos", len(g.effects))
	}
	g.effectTick(nowMs() + 10000) // passa o tempo todo do DoT
	if n.hp >= afterHit {
		t.Fatalf("DoT não causou dano ao longo do tempo: %d (após hit %d)", n.hp, afterHit)
	}
	if len(g.effects) != 0 {
		t.Fatalf("DoT não expirou: %d", len(g.effects))
	}
}

func TestHoTHealsOverTime(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.spells = []int32{9} // Regeneração (HealHP + HoT)
	p.mp = 100
	p.maxHp, p.hp = 200, 50

	g.castSpell(p.client, 0) // cura inicial + registra HoT
	afterInstant := p.hp
	if afterInstant <= 50 {
		t.Fatalf("cura inicial não aplicou: %d", p.hp)
	}
	if len(g.effects) != 1 {
		t.Fatalf("HoT não registrado: %d", len(g.effects))
	}
	g.effectTick(nowMs() + 10000)
	if p.hp <= afterInstant {
		t.Fatalf("HoT não curou ao longo do tempo: %d (após cura %d)", p.hp, afterInstant)
	}
	if len(g.effects) != 0 {
		t.Fatalf("HoT não expirou: %d", len(g.effects))
	}
}
