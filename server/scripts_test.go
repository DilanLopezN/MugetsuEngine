package main

import "testing"

func TestScriptHeal(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.hp, p.mp = 10, 5

	g.runScript(p, 1, 0) // script 1 = cura total
	if p.hp != p.maxHp || p.mp != p.maxMp {
		t.Fatalf("script de cura não restaurou: hp=%d/%d mp=%d/%d", p.hp, p.maxHp, p.mp, p.maxMp)
	}
	g.runScript(p, 999, 0) // inexistente = no-op (não panica)
}

func TestScriptItem(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	// item de script: ao usar, roda o script 2 (dá 100 Ryo) e consome
	g.itemDefs[50] = &ItemDef{Num: 50, Name: "Pergaminho Mágico", Type: ItemTypeScript, Data1: 2, Data2: 0}
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	g.giveItem(p, 50, 1)

	g.useItem(p.client, invSlotOf(p, 50))
	if g.countItem(p, 50) != 0 {
		t.Fatalf("item de script não foi consumido")
	}
	if g.countItem(p, 3) < 100 {
		t.Fatalf("script do item não deu Ryo: %d", g.countItem(p, 3))
	}
}

func TestScriptTile(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	m := g.world.GetMap(1)
	m.Tiles[5][5].Type = AttrScript
	m.Tiles[5][5].Data1 = 1 // cura total
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.hp = 1

	g.onStepTile(p, 0)
	if p.hp != p.maxHp {
		t.Fatalf("tile SCRIPT não rodou a cura: hp=%d", p.hp)
	}
}

func TestScriptOnQuestComplete(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	// quest simples (sem tarefas) com Script=1 (cura) ao concluir
	d := &QuestDef{Num: 20, Name: "Bênção", GiverNpc: 1, ReqLevel: 1, Repeatable: 1, Script: 1}
	g.questDefs[20] = d
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	g.startQuest(p.client, 20)
	qp := p.findQuest(20)
	p.hp = 1

	g.turnInQuest(p, d, qp) // sem tarefas = completa direto
	if p.hp != p.maxHp {
		t.Fatalf("script de conclusão da quest não curou: hp=%d", p.hp)
	}
}

func TestScriptOnSpellCast(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	g.world.GetMap(1).Moral = 0 // combate roda em zona perigosa (default agora é seguro)
	// técnica inata de script (tipo SCRIPT) com DomainScript=1 (cura total)
	g.spellDefs[40] = &SpellDef{Num: 40, Name: "Técnica Médica", Type: SpellTypeScript, DomainScript: 1, MPCost: 0}
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	p.spells = []int32{40}
	p.mp, p.hp = 100, 1

	g.castSpell(p.client, 0)
	if p.hp != p.maxHp {
		t.Fatalf("técnica inata de script não rodou (sem cura): hp=%d", p.hp)
	}
}

func TestQuestDefScriptRoundTrip(t *testing.T) {
	d := &QuestDef{Num: 5, Name: "X", Script: 7}
	b := NewBuffer()
	writeQuestDef(b, d)
	got := readQuestDef(FromBytes(b.Bytes()))
	if got.Script != 7 {
		t.Fatalf("Script da quest não round-tripou: %d", got.Script)
	}
}

// invSlotOf: índice (0-based) do 1º slot com o item num (-1 se não tem).
func invSlotOf(p *Player, num int32) int32 {
	for i, s := range p.inv {
		if s.Num == num {
			return int32(i)
		}
	}
	return -1
}
