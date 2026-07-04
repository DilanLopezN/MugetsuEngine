package main

import "testing"

func TestQuestDefRoundTrip(t *testing.T) {
	d := &QuestDef{Num: 7, Name: "Teste", Desc: "desc", OfferMsg: "ofereço",
		ProgressMsg: "prog", CompleteMsg: "feito", Repeatable: 1, ReqLevel: 3,
		ReqQuest: 2, GiverNpc: 9, RewardExp: 250, RewardItem: 4, RewardItemQty: 2, RewardSpell: 1}
	d.Tasks[0] = QuestTask{Type: QuestTaskKillNpc, Target: 1, Amount: 5}
	d.Tasks[1] = QuestTask{Type: QuestTaskGatherItem, Target: 3, Amount: 10}
	b := NewBuffer()
	writeQuestDef(b, d)
	got := readQuestDef(FromBytes(b.Bytes()))
	if got.Num != 7 || got.Name != "Teste" || got.ReqLevel != 3 || got.GiverNpc != 9 ||
		got.RewardExp != 250 || got.Tasks[0].Type != QuestTaskKillNpc || got.Tasks[0].Amount != 5 ||
		got.Tasks[1].Target != 3 || got.Tasks[1].Amount != 10 {
		t.Fatalf("round-trip divergente: %+v", got)
	}
}

func TestQuestKillFlow(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	p := g.mkPlayer(t, 1, 5, 5, DirDown)

	d := g.questDefs[1] // quest semeada: matar 3 Bandidos (NPC 1), giver 3
	if d == nil {
		t.Fatal("quest 1 não foi semeada")
	}
	if !g.canStartQuest(p, d) {
		t.Fatal("deveria poder começar a quest 1")
	}
	g.startQuest(p.client, 1)
	qp := p.findQuest(1)
	if qp == nil || qp.Done {
		t.Fatal("quest 1 não ficou em andamento")
	}
	// não pode começar de novo enquanto em andamento
	if g.canStartQuest(p, d) {
		t.Fatal("não devia poder reiniciar quest em andamento")
	}
	// mata 3 bandidos
	for i := 0; i < 3; i++ {
		g.questOnKill(p, 1)
	}
	if !g.questComplete(p, d, qp) {
		t.Fatalf("quest não completou: kills=%v", qp.Kills)
	}
	// entrega ao giver (NPC 3): dá recompensa e marca Done
	if !g.npcQuestInteract(p, 3) {
		t.Fatal("entrega ao giver não foi tratada")
	}
	if !qp.Done {
		t.Fatal("quest não marcada como concluída")
	}
	if g.countItem(p, 3) < 50 {
		t.Fatalf("recompensa (50 Ryo) não entregue: %d", g.countItem(p, 3))
	}
	if p.exp < 100 {
		t.Fatalf("recompensa de EXP não aplicada: exp=%d", p.exp)
	}
}

func TestQuestGatherConsumesItems(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	gq := &QuestDef{Num: 2, Name: "Coletor de Kunais", GiverNpc: 5, Repeatable: 1, ReqLevel: 1, RewardExp: 10}
	gq.Tasks[0] = QuestTask{Type: QuestTaskGatherItem, Target: 1, Amount: 2}
	g.questDefs[2] = gq

	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	g.startQuest(p.client, 2)
	qp := p.findQuest(2)
	if g.questComplete(p, gq, qp) {
		t.Fatal("não devia completar sem itens")
	}
	g.giveItem(p, 1, 2)
	if !g.questComplete(p, gq, qp) {
		t.Fatal("devia completar com 2 itens")
	}
	if !g.npcQuestInteract(p, 5) || !qp.Done {
		t.Fatal("entrega da quest de coleta falhou")
	}
	if g.countItem(p, 1) != 0 {
		t.Fatalf("itens de coleta não foram consumidos: %d", g.countItem(p, 1))
	}
}

// novos tipos de tarefa (auditoria E): ir ao mapa, matar jogador, aprender técnica inata.
func TestQuestNewTaskTypes(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)

	// --- ReachMap: chegar ao mapa 2 ---
	dm := &QuestDef{Num: 10, Name: "Viagem", GiverNpc: 1, ReqLevel: 1, Repeatable: 1}
	dm.Tasks[0] = QuestTask{Type: QuestTaskReachMap, Target: 2, Amount: 1}
	g.questDefs[10] = dm
	p := g.mkPlayer(t, 1, 5, 5, DirDown)
	g.startQuest(p.client, 10)
	qm := p.findQuest(10)
	if g.questComplete(p, dm, qm) {
		t.Fatal("ReachMap não devia completar antes de chegar ao mapa")
	}
	g.questOnMap(p, 2)
	if !g.questComplete(p, dm, qm) {
		t.Fatalf("ReachMap não completou ao chegar no mapa 2: %v", qm.Kills)
	}

	// --- LearnSpell: aprender a técnica inata 1 ---
	ds := &QuestDef{Num: 11, Name: "Estudo", GiverNpc: 1, ReqLevel: 1, Repeatable: 1}
	ds.Tasks[0] = QuestTask{Type: QuestTaskLearnSpell, Target: 1, Amount: 1}
	g.questDefs[11] = ds
	g.startQuest(p.client, 11)
	qs := p.findQuest(11)
	if g.questComplete(p, ds, qs) {
		t.Fatal("LearnSpell não devia completar sem a técnica inata")
	}
	p.spells = append(p.spells, 1)
	if !g.questComplete(p, ds, qs) {
		t.Fatal("LearnSpell não completou após aprender a técnica inata 1")
	}

	// --- KillPlayer: matar 2 jogadores ---
	dk := &QuestDef{Num: 12, Name: "Caçador", GiverNpc: 1, ReqLevel: 1, Repeatable: 1}
	dk.Tasks[0] = QuestTask{Type: QuestTaskKillPlayer, Target: 0, Amount: 2}
	g.questDefs[12] = dk
	g.startQuest(p.client, 12)
	qk := p.findQuest(12)
	g.questOnKillPlayer(p)
	if g.questComplete(p, dk, qk) {
		t.Fatal("KillPlayer não devia completar com 1 abate")
	}
	g.questOnKillPlayer(p)
	if !g.questComplete(p, dk, qk) {
		t.Fatalf("KillPlayer não completou com 2 abates: %v", qk.Kills)
	}
}

func TestQuestRequirements(t *testing.T) {
	store := NewMemStore()
	g := NewGame(NewWorld(store), store)
	d := &QuestDef{Num: 3, Name: "Avançada", GiverNpc: 9, ReqLevel: 20}
	d.Tasks[0] = QuestTask{Type: QuestTaskReachLevel, Target: 0, Amount: 25}
	g.questDefs[3] = d

	p := g.mkPlayer(t, 1, 5, 5, DirDown) // level 5
	if g.canStartQuest(p, d) {
		t.Fatal("não devia poder começar (level insuficiente)")
	}
	p.level = 25
	if !g.canStartQuest(p, d) {
		t.Fatal("devia poder começar no level 25")
	}
}
