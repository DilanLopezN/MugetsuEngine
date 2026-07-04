package main

const MaxPassives = 50

const (
	PassiveNone             byte = 0
	PassiveMaxEAPct         byte = 1 // aumenta max MP, exibido como EA no cliente
	PassiveMaxHPPct         byte = 2
	PassiveSpellCooldownPct byte = 3
	PassiveSpellCostPct     byte = 4
)

type PassiveDef struct {
	Num         int32  `json:"num"`
	Name        string `json:"name"`
	Desc        string `json:"desc"`
	Kind        byte   `json:"kind"`
	ValuePct    int32  `json:"valuePct"`
	MaxRank     int32  `json:"maxRank"`
	SpellScoped byte   `json:"spellScoped"` // 1 = alocação exige spellNum
}

type PassiveAlloc struct {
	Num      int32 `json:"num"`
	Rank     int32 `json:"rank"`
	SpellNum int32 `json:"spellNum,omitempty"`
}

func defaultPassiveDefs() map[int32]*PassiveDef {
	return map[int32]*PassiveDef{
		1: {Num: 1, Name: "Reserva de EA", Desc: "Aumenta a Energia Amaldiçoada máxima em 10% por ponto.",
			Kind: PassiveMaxEAPct, ValuePct: 10, MaxRank: 5},
		2: {Num: 2, Name: "Vigor Reforçado", Desc: "Aumenta o HP máximo em 10% por ponto.",
			Kind: PassiveMaxHPPct, ValuePct: 10, MaxRank: 5},
		3: {Num: 3, Name: "Controle de Técnica", Desc: "Reduz o cooldown de uma spell escolhida em 1% por ponto.",
			Kind: PassiveSpellCooldownPct, ValuePct: 1, MaxRank: 10, SpellScoped: 1},
		4: {Num: 4, Name: "Eficiência de EA", Desc: "Reduz o custo de EA de uma spell escolhida em 5% por ponto.",
			Kind: PassiveSpellCostPct, ValuePct: 5, MaxRank: 10, SpellScoped: 1},
	}
}

func writePassiveDef(b *Buffer, d *PassiveDef) {
	b.WriteInt32(d.Num)
	b.WriteString(d.Name)
	b.WriteString(d.Desc)
	b.WriteByte(d.Kind)
	b.WriteInt32(d.ValuePct)
	b.WriteInt32(d.MaxRank)
	b.WriteByte(d.SpellScoped)
}

func readPassiveDef(b *Buffer) *PassiveDef {
	return &PassiveDef{
		Num:         b.ReadInt32(),
		Name:        b.ReadString(),
		Desc:        b.ReadString(),
		Kind:        b.ReadByte(),
		ValuePct:    b.ReadInt32(),
		MaxRank:     b.ReadInt32(),
		SpellScoped: b.ReadByte(),
	}
}

func (g *Game) passiveDefsPacket() []byte {
	b := NewBuffer()
	b.WriteInt32(S_PASSIVE_DEFS)
	b.WriteInt32(MaxPassives)
	for i := int32(1); i <= MaxPassives; i++ {
		d := g.passiveDefs[i]
		if d == nil {
			d = &PassiveDef{Num: i}
		}
		writePassiveDef(b, d)
	}
	return frame(b)
}

func (g *Game) passivesPacket(p *Player) []byte {
	b := NewBuffer()
	b.WriteInt32(S_PASSIVES)
	b.WriteInt32(p.passivePoints)
	b.WriteInt32(int32(len(p.passives)))
	for _, a := range p.passives {
		b.WriteInt32(a.Num)
		b.WriteInt32(a.Rank)
		b.WriteInt32(a.SpellNum)
	}
	return frame(b)
}

func (g *Game) savePassive(d *PassiveDef) {
	if d == nil || d.Num < 1 || d.Num > MaxPassives {
		return
	}
	if d.MaxRank < 1 {
		d.MaxRank = 1
	}
	if existing := g.passiveDefs[d.Num]; existing != nil {
		*existing = *d
	} else {
		g.passiveDefs[d.Num] = d
	}
	cp := *g.passiveDefs[d.Num]
	store := g.store
	go func() {
		if err := store.SavePassive(cp.Num, &cp); err != nil {
			logf("erro salvando passiva %d: %v", cp.Num, err)
		}
	}()
}

func (g *Game) initPassives(p *Player, acc *Account) {
	p.passives = nil
	if acc != nil && acc.Char != nil {
		p.passives = append([]PassiveAlloc(nil), acc.Char.Passives...)
	}
	p.passivePoints = p.passiveEntitledPoints() - p.passiveSpentRanks()
	if p.passivePoints < 0 {
		p.passivePoints = 0
	}
}

func (p *Player) passiveEntitledPoints() int32 {
	if p.level < 100 {
		return 0
	}
	return p.level / 100
}

func (p *Player) passiveSpentRanks() int32 {
	var spent int32
	for _, a := range p.passives {
		if a.Rank > 0 {
			spent += a.Rank
		}
	}
	return spent
}

func (p *Player) passiveAlloc(num, spellNum int32) *PassiveAlloc {
	for i := range p.passives {
		if p.passives[i].Num == num && p.passives[i].SpellNum == spellNum {
			return &p.passives[i]
		}
	}
	return nil
}

func (p *Player) passivePct(g *Game, kind byte, spellNum int32) int32 {
	var pct int32
	for _, a := range p.passives {
		d := g.passiveDefs[a.Num]
		if d == nil || d.Kind != kind {
			continue
		}
		if d.SpellScoped != 0 && a.SpellNum != spellNum {
			continue
		}
		pct += d.ValuePct * a.Rank
	}
	return pct
}

func (p *Player) spellCooldownReduction(g *Game, spellNum int32) int32 {
	r := p.passivePct(g, PassiveSpellCooldownPct, spellNum)
	if r > 80 {
		return 80
	}
	return r
}

func (p *Player) spellCostReduction(g *Game, spellNum int32) int32 {
	r := p.passivePct(g, PassiveSpellCostPct, spellNum)
	if r > buffCostReduceCap {
		return buffCostReduceCap
	}
	return r
}

func (g *Game) allocPassive(c *Client, num, spellNum int32) {
	p := g.byClient[c]
	if p == nil {
		return
	}
	d := g.passiveDefs[num]
	if d == nil || d.Name == "" {
		return
	}
	if d.SpellScoped != 0 {
		if spellNum <= 0 {
			p.send(actionMsg("Escolha uma spell para esta passiva.", p.x, p.y, colWhite))
			return
		}
		found := false
		for _, s := range p.spells {
			if s == spellNum {
				found = true
				break
			}
		}
		if !found {
			p.send(actionMsg("Você não aprendeu essa spell.", p.x, p.y, colWhite))
			return
		}
	} else {
		spellNum = 0
	}
	if p.passivePoints < 1 {
		p.send(actionMsg("Sem pontos de passiva disponíveis.", p.x, p.y, colWhite))
		return
	}
	a := p.passiveAlloc(num, spellNum)
	if a == nil {
		p.passives = append(p.passives, PassiveAlloc{Num: num, SpellNum: spellNum})
		a = &p.passives[len(p.passives)-1]
	}
	if a.Rank >= d.MaxRank {
		p.send(actionMsg("Passiva no máximo.", p.x, p.y, colWhite))
		return
	}
	a.Rank++
	p.passivePoints--
	g.recalcVitals(p)
	p.send(g.passivesPacket(p))
	p.send(g.spellsPacket(p))
	p.send(actionMsg("Passiva evoluída: "+d.Name, p.x, p.y, colGreen))
}

func (g *Game) resetPassives(c *Client) {
	p := g.byClient[c]
	if p == nil {
		return
	}
	if len(p.passives) == 0 {
		p.send(actionMsg("Nenhuma passiva para redistribuir.", p.x, p.y, colWhite))
		return
	}
	p.passives = nil
	p.passivePoints = p.passiveEntitledPoints()
	g.recalcVitals(p)
	p.send(g.passivesPacket(p))
	p.send(g.spellsPacket(p))
	p.send(actionMsg("Pontos de passiva reembolsados.", p.x, p.y, colGreen))
}
