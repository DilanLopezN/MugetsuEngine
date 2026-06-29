package main

// Efeitos de status aplicados no acerto de uma magia: atordoamento (stun) e
// empurrão (push/expelir). São propriedades da spell (StunDuration / IsPush),
// então aplicados nos pontos de acerto (magia instantânea e projétil), não nas
// funções genéricas de dano (que o melee também usa, sem status).

func stunnedPacket(durMs int32) []byte {
	b := NewBuffer()
	b.WriteInt32(S_STUNNED)
	b.WriteInt32(durMs)
	return frame(b)
}

// stunPlayer atordoa um player por durMs (não reduz um stun mais longo já ativo).
func (g *Game) stunPlayer(p *Player, durMs int32) {
	if durMs <= 0 {
		return
	}
	until := nowMs() + int64(durMs)
	if until <= p.stunnedUntil {
		return
	}
	p.stunnedUntil = until
	p.send(stunnedPacket(durMs))
	g.toMap(p.mapNum, actionMsg("Atordoado!", p.x, p.y, colYellow), nil)
}

// stunNpc atordoa um NPC por durMs (a IA perde o turno enquanto durar).
func (g *Game) stunNpc(mapNum int32, n *MapNpc, durMs int32) {
	if durMs <= 0 {
		return
	}
	if until := nowMs() + int64(durMs); until > n.stunnedUntil {
		n.stunnedUntil = until
		g.toMap(mapNum, actionMsg("Atordoado!", n.x, n.y, colYellow), nil)
	}
}

func (p *Player) isStunned() bool { return nowMs() < p.stunnedUntil }

// tileOccupied: existe alguma entidade (NPC vivo ou player) no tile? exceptP /
// exceptN são ignorados (a própria entidade sendo empurrada).
func (g *Game) tileOccupied(mapNum, x, y int32, exceptP *Player, exceptN *MapNpc) bool {
	for _, n := range g.mapNpcs[mapNum] {
		if n.alive && n != exceptN && n.x == x && n.y == y {
			return true
		}
	}
	for op := range g.mapPlayers[mapNum] {
		if op != exceptP && op.x == x && op.y == y {
			return true
		}
	}
	return false
}

// pushPlayer empurra o player 1 tile em dir, se o destino estiver livre.
func (g *Game) pushPlayer(p *Player, dir byte) {
	nx, ny := stepDir(p.x, p.y, dir, 1)
	m := g.world.GetMap(p.mapNum)
	if m == nil || m.Blocked(int(p.x), int(p.y), dir, int(nx), int(ny)) || g.resourceBlocked(p.mapNum, nx, ny) {
		return
	}
	if g.tileOccupied(p.mapNum, nx, ny, p, nil) {
		return
	}
	p.x, p.y = nx, ny
	p.send(playerXY(p))
	g.toMap(p.mapNum, playerMovePacket(p), p)
}

// pushNpc empurra o NPC 1 tile em dir, se o destino estiver livre.
func (g *Game) pushNpc(mapNum int32, n *MapNpc, dir byte) {
	nx, ny := stepDir(n.x, n.y, dir, 1)
	m := g.world.GetMap(mapNum)
	if m == nil || m.Blocked(int(n.x), int(n.y), dir, int(nx), int(ny)) || g.resourceBlocked(mapNum, nx, ny) {
		return
	}
	if g.tileOccupied(mapNum, nx, ny, nil, n) {
		return
	}
	n.x, n.y = nx, ny
	g.toMap(mapNum, npcMovePacket(n), nil)
}

// spellHitNpc: dano de magia num NPC + status (stun/push) caso ele sobreviva.
func (g *Game) spellHitNpc(p *Player, mapNum int32, n *MapNpc, dmg, stun int32, push bool, pushDir byte) {
	g.damageNpcBy(p, n, dmg, colCyan)
	if !n.alive {
		return // morreu: nada a atordoar/empurrar
	}
	g.stunNpc(mapNum, n, stun)
	if push {
		g.pushNpc(mapNum, n, pushDir)
	}
}

// spellHitPlayer: dano de magia num player (PvP) + status caso ele sobreviva.
func (g *Game) spellHitPlayer(attacker, target *Player, dmg, stun int32, push bool, pushDir byte) {
	if !g.damagePlayerBySpell(attacker, target, dmg, colCyan) {
		return // bloqueou ou morreu: sem status
	}
	g.stunPlayer(target, stun)
	if push {
		g.pushPlayer(target, pushDir)
	}
}
