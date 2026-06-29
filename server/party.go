package main

// Grupo (party): até 4 membros, EXP compartilhada entre quem está no mesmo mapa,
// vitals dos membros no HUD. Convite -> aceitar/recusar -> sair.

const MaxParty = 4

type Party struct {
	members []*Player
}

// membros do grupo do player (ou só ele, se sem grupo).
func (g *Game) partyMembers(p *Player) []*Player {
	if p.party == nil || len(p.party.members) == 0 {
		return []*Player{p}
	}
	return p.party.members
}

func (g *Game) partyInvite(c *Client, targetIdx int32) {
	p := g.byClient[c]
	if p == nil {
		return
	}
	target := g.players[int(targetIdx)]
	if target == nil || target == p {
		return
	}
	if target.party != nil {
		sysMsg(p, target.name+" já está em um grupo.")
		return
	}
	if p.party != nil && len(p.party.members) >= MaxParty {
		sysMsg(p, "Seu grupo está cheio.")
		return
	}
	target.partyInviteFrom = p
	target.send(partyInvitePacket(int32(p.index), p.name))
	sysMsg(p, "Convite de grupo enviado a "+target.name+".")
}

func (g *Game) partyAccept(c *Client) {
	p := g.byClient[c]
	if p == nil || p.partyInviteFrom == nil {
		return
	}
	leader := p.partyInviteFrom
	p.partyInviteFrom = nil
	if g.byClient[leader.client] == nil || p.party != nil {
		return // líder saiu ou já estou em grupo
	}
	if leader.party == nil {
		leader.party = &Party{members: []*Player{leader}}
	}
	if len(leader.party.members) >= MaxParty {
		sysMsg(p, "O grupo está cheio.")
		return
	}
	leader.party.members = append(leader.party.members, p)
	p.party = leader.party
	for _, m := range leader.party.members {
		sysMsg(m, p.name+" entrou no grupo.")
	}
	g.sendPartyUpdate(leader.party)
}

func (g *Game) partyDecline(c *Client) {
	p := g.byClient[c]
	if p == nil || p.partyInviteFrom == nil {
		return
	}
	from := p.partyInviteFrom
	p.partyInviteFrom = nil
	if g.byClient[from.client] != nil {
		sysMsg(from, p.name+" recusou o convite.")
	}
}

func (g *Game) partyLeave(c *Client) {
	if p := g.byClient[c]; p != nil {
		g.removeFromParty(p)
	}
}

func (g *Game) removeFromParty(p *Player) {
	party := p.party
	if party == nil {
		return
	}
	for i, m := range party.members {
		if m == p {
			party.members = append(party.members[:i], party.members[i+1:]...)
			break
		}
	}
	p.party = nil
	p.send(partyClearPacket())
	sysMsg(p, "Você saiu do grupo.")
	if len(party.members) <= 1 { // dissolve grupo de 1
		for _, m := range party.members {
			m.party = nil
			m.send(partyClearPacket())
			sysMsg(m, "O grupo foi desfeito.")
		}
		party.members = nil
	} else {
		for _, m := range party.members {
			sysMsg(m, p.name+" saiu do grupo.")
		}
		g.sendPartyUpdate(party)
	}
}

// awardExp distribui o EXP entre membros do grupo no mesmo mapa.
func (g *Game) awardExp(killer *Player, amount int32) {
	if killer.party == nil {
		g.giveExp(killer, amount)
		return
	}
	var elig []*Player
	for _, m := range killer.party.members {
		if m.mapNum == killer.mapNum {
			elig = append(elig, m)
		}
	}
	if len(elig) <= 1 {
		g.giveExp(killer, amount)
		return
	}
	share := amount / int32(len(elig))
	if share < 1 {
		share = 1
	}
	for _, m := range elig {
		g.giveExp(m, share)
	}
}

func (g *Game) sendPartyUpdate(party *Party) {
	if party == nil {
		return
	}
	pkt := partyPacket(party)
	for _, m := range party.members {
		m.send(pkt)
	}
}

// ---- pacotes ----
func partyPacket(party *Party) []byte {
	b := NewBuffer()
	b.WriteInt32(S_PARTY)
	b.WriteInt32(int32(len(party.members)))
	for _, m := range party.members {
		b.WriteInt32(int32(m.index))
		b.WriteString(m.name)
		b.WriteInt32(m.hp)
		b.WriteInt32(m.maxHp)
		b.WriteInt32(m.level)
	}
	return frame(b)
}

func partyInvitePacket(fromIdx int32, fromName string) []byte {
	b := NewBuffer()
	b.WriteInt32(S_PARTY_INVITE)
	b.WriteInt32(fromIdx)
	b.WriteString(fromName)
	return frame(b)
}

func partyClearPacket() []byte {
	b := NewBuffer()
	b.WriteInt32(S_PARTY_CLEAR)
	return frame(b)
}
