package main

// Sistema de Quests/Missões (fiel ao QuestRec do modTypes.bas, simplificado para
// um modelo de tarefas limpo). Uma quest tem requisitos, até 5 tarefas
// (matar NPC, coletar item, falar com NPC, atingir level) e recompensas
// (EXP, item, spell). Um NPC "giver" oferece e recebe a entrega.

const (
	MaxQuests     = 255
	MaxQuestTasks = 5
)

// tipos de tarefa (espelham QUEST_TYPE_* do modConstants)
const (
	QuestTaskNone       = 0
	QuestTaskKillNpc    = 1 // matar N do NPC alvo
	QuestTaskGatherItem = 2 // ter N do item alvo (consumido na entrega)
	QuestTaskTalkNpc    = 3 // falar com o NPC alvo
	QuestTaskReachLevel = 4 // atingir o level alvo
	QuestTaskReachMap   = 5 // chegar ao mapa alvo (Target = nº do mapa)
	QuestTaskKillPlayer = 6 // matar N jogadores em PvP (Target ignorado = qualquer)
	QuestTaskLearnSpell = 7 // aprender a técnica inata alvo (Target = nº da spell)
)

type QuestTask struct {
	Type   byte  `json:"type"`
	Target int32 `json:"target"` // npc num / item num / level alvo
	Amount int32 `json:"amount"`
}

type QuestDef struct {
	Num           int32                    `json:"num"`
	Name          string                   `json:"name"`
	Desc          string                   `json:"desc"`
	OfferMsg      string                   `json:"offerMsg"`
	ProgressMsg   string                   `json:"progressMsg"`
	CompleteMsg   string                   `json:"completeMsg"`
	Repeatable    byte                     `json:"repeatable"`
	ReqLevel      int32                    `json:"reqLevel"`
	ReqQuest      int32                    `json:"reqQuest"` // precisa ter completado esta quest antes
	GiverNpc      int32                    `json:"giverNpc"`
	Tasks         [MaxQuestTasks]QuestTask `json:"tasks"`
	RewardExp     int32                    `json:"rewardExp"`
	RewardItem    int32                    `json:"rewardItem"`
	RewardItemQty int32                    `json:"rewardItemQty"`
	RewardSpell   int32                    `json:"rewardSpell"`
	Script        int32                    `json:"script"` // script rodado ao concluir (0 = nenhum)
}

// QuestProgress: estado de uma quest na conta do player.
type QuestProgress struct {
	Num   int32                `json:"num"`
	Done  bool                 `json:"done"`  // já entregue (completada ao menos 1x)
	Kills [MaxQuestTasks]int32 `json:"kills"` // progresso de KillNpc/TalkNpc por tarefa
}

func defaultQuestDefs() map[int32]*QuestDef {
	q := &QuestDef{
		Num: 1, Name: "Caça aos Bandidos",
		Desc:        "Os bandidos andam atacando viajantes. Elimine 3 deles.",
		OfferMsg:    "Você aí, ninja! Os bandidos têm aterrorizado a vila. Pode dar um jeito neles?",
		ProgressMsg: "Ainda há bandidos por aí. Continue!",
		CompleteMsg: "Excelente trabalho! A vila agradece. Tome sua recompensa.",
		Repeatable:  1,
		ReqLevel:    1,
		GiverNpc:    3,                                     // Mercador (também dá esta missão)
		RewardExp:   100, RewardItem: 3, RewardItemQty: 50, // 50 Ryo
	}
	q.Tasks[0] = QuestTask{Type: QuestTaskKillNpc, Target: 1, Amount: 3} // 3 Bandidos
	return map[int32]*QuestDef{1: q}
}

// ---- serialização (mesma ordem no Lua) ----
func writeQuestDef(b *Buffer, d *QuestDef) {
	b.WriteInt32(d.Num)
	b.WriteString(d.Name)
	b.WriteString(d.Desc)
	b.WriteString(d.OfferMsg)
	b.WriteString(d.ProgressMsg)
	b.WriteString(d.CompleteMsg)
	b.WriteByte(d.Repeatable)
	b.WriteInt32(d.ReqLevel)
	b.WriteInt32(d.ReqQuest)
	b.WriteInt32(d.GiverNpc)
	for i := 0; i < MaxQuestTasks; i++ {
		b.WriteByte(d.Tasks[i].Type)
		b.WriteInt32(d.Tasks[i].Target)
		b.WriteInt32(d.Tasks[i].Amount)
	}
	b.WriteInt32(d.RewardExp)
	b.WriteInt32(d.RewardItem)
	b.WriteInt32(d.RewardItemQty)
	b.WriteInt32(d.RewardSpell)
	b.WriteInt32(d.Script)
}

func readQuestDef(b *Buffer) *QuestDef {
	d := &QuestDef{}
	d.Num = b.ReadInt32()
	d.Name = b.ReadString()
	d.Desc = b.ReadString()
	d.OfferMsg = b.ReadString()
	d.ProgressMsg = b.ReadString()
	d.CompleteMsg = b.ReadString()
	d.Repeatable = b.ReadByte()
	d.ReqLevel = b.ReadInt32()
	d.ReqQuest = b.ReadInt32()
	d.GiverNpc = b.ReadInt32()
	for i := 0; i < MaxQuestTasks; i++ {
		d.Tasks[i].Type = b.ReadByte()
		d.Tasks[i].Target = b.ReadInt32()
		d.Tasks[i].Amount = b.ReadInt32()
	}
	d.RewardExp = b.ReadInt32()
	d.RewardItem = b.ReadInt32()
	d.RewardItemQty = b.ReadInt32()
	d.RewardSpell = b.ReadInt32()
	d.Script = b.ReadInt32()
	return d
}

func (g *Game) questDefsPacket() []byte {
	b := NewBuffer()
	b.WriteInt32(S_QUEST_DEFS)
	b.WriteInt32(MaxQuests)
	for i := int32(1); i <= MaxQuests; i++ {
		d := g.questDefs[i]
		if d == nil {
			d = &QuestDef{Num: i}
		}
		writeQuestDef(b, d)
	}
	return frame(b)
}

// questLogPacket envia, por tarefa, o PROGRESSO ATUAL computado (kill/talk =
// contador; gather = itens no inventário; level = level), p/ o log do cliente
// mostrar progresso vivo de qualquer tipo de tarefa.
func (g *Game) questLogPacket(p *Player) []byte {
	b := NewBuffer()
	b.WriteInt32(S_QUEST_LOG)
	b.WriteInt32(int32(len(p.quests)))
	for _, qp := range p.quests {
		b.WriteInt32(qp.Num)
		if qp.Done {
			b.WriteByte(1)
		} else {
			b.WriteByte(0)
		}
		d := g.questDefs[qp.Num]
		for i := 0; i < MaxQuestTasks; i++ {
			if d != nil {
				b.WriteInt32(g.taskCurrent(p, d, qp, i))
			} else {
				b.WriteInt32(0)
			}
		}
	}
	return frame(b)
}

func questOfferPacket(d *QuestDef) []byte {
	b := NewBuffer()
	b.WriteInt32(S_QUEST_OFFER)
	b.WriteInt32(d.Num)
	b.WriteString(d.Name)
	b.WriteString(d.Desc)
	b.WriteString(d.OfferMsg)
	return frame(b)
}

// ---- estado do player ----
func (g *Game) initQuests(p *Player, acc *Account) {
	p.quests = nil
	if acc != nil && acc.Char != nil {
		for i := range acc.Char.Quests {
			qp := acc.Char.Quests[i] // cópia
			p.quests = append(p.quests, &qp)
		}
	}
}

func (p *Player) findQuest(num int32) *QuestProgress {
	for _, qp := range p.quests {
		if qp.Num == num {
			return qp
		}
	}
	return nil
}

func (g *Game) saveQuest(d *QuestDef) {
	if d == nil || d.Num < 1 || d.Num > MaxQuests {
		return
	}
	g.questDefs[d.Num] = d
	_ = g.store.SaveQuest(d.Num, d)
}

// canStartQuest: requisitos atendidos e ainda não está fazendo / não bloqueada.
func (g *Game) canStartQuest(p *Player, d *QuestDef) bool {
	if d == nil || d.Name == "" {
		return false
	}
	if qp := p.findQuest(d.Num); qp != nil {
		if !qp.Done {
			return false // já em andamento
		}
		if d.Repeatable == 0 {
			return false // não repetível e já feita
		}
	}
	if p.level < d.ReqLevel {
		return false
	}
	if d.ReqQuest > 0 {
		pre := p.findQuest(d.ReqQuest)
		if pre == nil || !pre.Done {
			return false
		}
	}
	return true
}

func (g *Game) startQuest(c *Client, num int32) {
	p := g.byClient[c]
	if p == nil {
		return
	}
	d := g.questDefs[num]
	if !g.canStartQuest(p, d) {
		return
	}
	if qp := p.findQuest(num); qp != nil { // reinício de quest repetível
		qp.Done = false
		qp.Kills = [MaxQuestTasks]int32{}
	} else {
		p.quests = append(p.quests, &QuestProgress{Num: num})
	}
	p.send(actionMsg("Missão aceita: "+d.Name, p.x, p.y, colYellow))
	p.send(g.questLogPacket(p))
	g.persistPlayer(p)
}

// taskCurrent: progresso atual da tarefa i (kill/talk = contador; gather = itens
// no inventário; level = level do player).
func (g *Game) taskCurrent(p *Player, d *QuestDef, qp *QuestProgress, i int) int32 {
	t := d.Tasks[i]
	switch t.Type {
	case QuestTaskKillNpc, QuestTaskTalkNpc, QuestTaskReachMap, QuestTaskKillPlayer:
		return qp.Kills[i] // contador/flag mantido pelos hooks
	case QuestTaskGatherItem:
		return min32(g.countItem(p, t.Target), t.Amount)
	case QuestTaskReachLevel:
		return min32(p.level, t.Amount)
	case QuestTaskLearnSpell:
		if p.hasSpell(t.Target) {
			return t.Amount
		}
		return 0
	}
	return 0
}

// hasSpell: o player já aprendeu a técnica inata num?
func (p *Player) hasSpell(num int32) bool {
	for _, s := range p.spells {
		if s == num {
			return true
		}
	}
	return false
}

func (g *Game) questComplete(p *Player, d *QuestDef, qp *QuestProgress) bool {
	for i := 0; i < MaxQuestTasks; i++ {
		if d.Tasks[i].Type == QuestTaskNone {
			continue
		}
		if g.taskCurrent(p, d, qp, i) < d.Tasks[i].Amount {
			return false
		}
	}
	return true
}

// questOnKill: ao matar um NPC, avança as tarefas KillNpc das quests ativas.
func (g *Game) questOnKill(p *Player, npcNum int32) {
	changed := false
	for _, qp := range p.quests {
		if qp.Done {
			continue
		}
		d := g.questDefs[qp.Num]
		if d == nil {
			continue
		}
		for i := 0; i < MaxQuestTasks; i++ {
			t := d.Tasks[i]
			if t.Type == QuestTaskKillNpc && t.Target == npcNum && qp.Kills[i] < t.Amount {
				qp.Kills[i]++
				changed = true
			}
		}
	}
	if changed {
		p.send(g.questLogPacket(p))
	}
}

// questOnMap: ao entrar num mapa, marca tarefas ReachMap do mapa alvo.
func (g *Game) questOnMap(p *Player, mapNum int32) {
	changed := false
	for _, qp := range p.quests {
		if qp.Done {
			continue
		}
		d := g.questDefs[qp.Num]
		if d == nil {
			continue
		}
		for i := 0; i < MaxQuestTasks; i++ {
			t := d.Tasks[i]
			if t.Type == QuestTaskReachMap && t.Target == mapNum && qp.Kills[i] < maxInt32(1, t.Amount) {
				qp.Kills[i] = maxInt32(1, t.Amount)
				changed = true
			}
		}
	}
	if changed {
		p.send(g.questLogPacket(p))
	}
}

// questOnKillPlayer: ao matar um jogador em PvP, avança tarefas KillPlayer.
func (g *Game) questOnKillPlayer(p *Player) {
	changed := false
	for _, qp := range p.quests {
		if qp.Done {
			continue
		}
		d := g.questDefs[qp.Num]
		if d == nil {
			continue
		}
		for i := 0; i < MaxQuestTasks; i++ {
			if d.Tasks[i].Type == QuestTaskKillPlayer && qp.Kills[i] < d.Tasks[i].Amount {
				qp.Kills[i]++
				changed = true
			}
		}
	}
	if changed {
		p.send(g.questLogPacket(p))
	}
}

// questOnTalk: marca tarefas TalkNpc do NPC alvo como cumpridas.
func (g *Game) questOnTalk(p *Player, npcNum int32) (changed bool) {
	for _, qp := range p.quests {
		if qp.Done {
			continue
		}
		d := g.questDefs[qp.Num]
		if d == nil {
			continue
		}
		for i := 0; i < MaxQuestTasks; i++ {
			t := d.Tasks[i]
			if t.Type == QuestTaskTalkNpc && t.Target == npcNum && qp.Kills[i] < t.Amount {
				qp.Kills[i] = t.Amount
				changed = true
			}
		}
	}
	return changed
}

func (g *Game) turnInQuest(p *Player, d *QuestDef, qp *QuestProgress) {
	// consome itens das tarefas de coleta
	for i := 0; i < MaxQuestTasks; i++ {
		if d.Tasks[i].Type == QuestTaskGatherItem {
			g.removeItemNum(p, d.Tasks[i].Target, d.Tasks[i].Amount)
		}
	}
	if d.RewardExp > 0 {
		g.giveExp(p, d.RewardExp)
	}
	if d.RewardItem > 0 {
		g.giveItem(p, d.RewardItem, maxInt32(1, d.RewardItemQty))
	}
	if d.RewardSpell > 0 {
		g.learnSpell(p, d.RewardSpell)
	}
	g.runScript(p, d.Script, d.Num) // script de conclusão (ScriptEndQuest)
	qp.Done = true
	qp.Kills = [MaxQuestTasks]int32{}
	if d.CompleteMsg != "" {
		p.send(sayBubblePacket(int32(p.index), d.CompleteMsg, 4000))
	}
	p.send(actionMsgKind("Missão concluída: "+d.Name+"!", p.x, p.y, colYellow, ActionMsgScreen))
	p.send(g.questLogPacket(p))
	g.persistPlayer(p)
}

// npcQuestInteract: tenta oferecer/entregar uma quest do NPC giver. Retorna true
// se houve interação de quest (oferta ou entrega). Em andamento-incompleta
// retorna false (deixa abrir loja etc.).
func (g *Game) npcQuestInteract(p *Player, npcNum int32) bool {
	g.questOnTalk(p, npcNum) // falar pode cumprir tarefas TalkNpc

	// 1) entrega: quest deste giver, em andamento e completa
	for _, qp := range p.quests {
		if qp.Done {
			continue
		}
		d := g.questDefs[qp.Num]
		if d != nil && d.GiverNpc == npcNum && g.questComplete(p, d, qp) {
			g.turnInQuest(p, d, qp)
			return true
		}
	}
	// 2) oferta: primeira quest deste giver que o player pode começar
	for num := int32(1); num <= MaxQuests; num++ {
		d := g.questDefs[num]
		if d != nil && d.GiverNpc == npcNum && g.canStartQuest(p, d) {
			p.send(questOfferPacket(d))
			return true
		}
	}
	return false
}

func min32(a, b int32) int32 {
	if a < b {
		return a
	}
	return b
}

func max32(a, b int32) int32 {
	if a > b {
		return a
	}
	return b
}
func maxInt32(a, b int32) int32 {
	if a > b {
		return a
	}
	return b
}
