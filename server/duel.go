package main

// Desafio / Duelo 1v1 (CDesafio do NIP). Um jogador desafia outro (mesmo mapa);
// ao aceitar, os dois entram em PvP MÚTUO mesmo em zona segura, e ninguém de fora
// interfere. Quem zera primeiro PERDE o duelo (sem ir pra vila, sem PK/herói):
// ambos são curados e o vencedor é anunciado.

// Ações de C_DUEL
const (
	DuelChallenge = 0
	DuelAccept    = 1
	DuelDecline   = 2
)

func (g *Game) duelChallenge(c *Client, targetIdx int32) {
	p := g.byClient[c]
	if p == nil {
		return
	}
	target := g.players[int(targetIdx)]
	if target == nil || target == p {
		return
	}
	if p.duelWith != nil || target.duelWith != nil {
		sysMsg(p, "Um dos dois já está em duelo.")
		return
	}
	if p.mapNum != target.mapNum {
		sysMsg(p, "Você precisa estar no mesmo mapa para desafiar.")
		return
	}
	target.duelReqFrom = p
	sysMsg(target, p.name+" te desafiou para um duelo! Use /aceitar ou /recusar.")
	sysMsg(p, "Desafio enviado para "+target.name+".")
}

func (g *Game) duelAccept(c *Client) {
	p := g.byClient[c]
	if p == nil {
		return
	}
	a := p.duelReqFrom
	p.duelReqFrom = nil
	if a == nil {
		sysMsg(p, "Você não tem nenhum desafio pendente.")
		return
	}
	// o desafiante ainda está online e livre?
	if g.players[a.index] != a || a.duelWith != nil || p.duelWith != nil {
		sysMsg(p, "O desafio expirou.")
		return
	}
	a.duelWith, p.duelWith = p, a
	g.fullHeal(a)
	g.fullHeal(p)
	msg := "Duelo: " + a.name + " VS " + p.name + "!"
	a.send(actionMsgKind(msg, a.x, a.y, colYellow, ActionMsgScreen))
	p.send(actionMsgKind(msg, p.x, p.y, colYellow, ActionMsgScreen))
	sysMsg(a, "Duelo iniciado contra "+p.name+"!")
	sysMsg(p, "Duelo iniciado contra "+a.name+"!")
}

func (g *Game) duelDecline(c *Client) {
	p := g.byClient[c]
	if p == nil || p.duelReqFrom == nil {
		return
	}
	if a := p.duelReqFrom; g.players[a.index] == a {
		sysMsg(a, p.name+" recusou o duelo.")
	}
	p.duelReqFrom = nil
}

// endDuel encerra o duelo: anuncia o vencedor, cura ambos, limpa o estado.
// Ninguém vai pra vila e não conta PK/herói (é amistoso/competitivo).
func (g *Game) endDuel(winner, loser *Player) {
	winner.duelWith = nil
	loser.duelWith = nil
	g.toMap(winner.mapNum, actionMsgKind(winner.name+" venceu o duelo!", winner.x, winner.y, colYellow, ActionMsgScreen), nil)
	for _, d := range []*Player{winner, loser} {
		g.fullHeal(d)
	}
}

// cancelDuel encerra qualquer duelo/convite do player (logout, warp, etc.).
func (g *Game) cancelDuel(p *Player) {
	if o := p.duelWith; o != nil {
		o.duelWith = nil
		p.duelWith = nil
		sysMsg(o, "O duelo foi cancelado.")
	}
	p.duelReqFrom = nil
}

// fullHeal restaura HP/MP e avisa o mapa.
func (g *Game) fullHeal(p *Player) {
	p.hp, p.mp = p.maxHp, p.maxMp
	p.send(vitalsPacket(p))
	g.toMap(p.mapNum, playerVitalsPacket(p), p)
}

// resolvePvPDeath decide o que fazer quando um jogador zera o HP em PvP:
// se for o oponente de um duelo, encerra o duelo; senão é um abate normal.
func (g *Game) resolvePvPDeath(attacker, target *Player) {
	if attacker.duelWith == target {
		g.endDuel(attacker, target)
	} else {
		g.onPvPKill(attacker, target)
	}
}
