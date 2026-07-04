package main

// Dash com dano no caminho + rastro. Com Vital > 0 o avanço ATRAVESSA
// entidades (para só em parede/borda/domínio), ferindo cada uma cruzada; a
// SpellAnim da spell vira rastro visual (toca em cada tile percorrido); com
// "dano ao passar" (DashTrail) ligado, os tiles do rastro ficam ARMADOS por
// DashTrailMs e detonam uma vez em quem pisar (inclusive empurrado pra cima).

const dashTrailDefaultMs = 2000

type dashTrailTile struct {
	x, y  int32
	owner *Player
	power int32
	until int64 // validade (0 = já detonou)
}

// dashPath avança o player em linha reta até rng tiles e devolve os tiles
// VACADOS (origem + intermediários; o destino fica de fora). through = true
// atravessa entidades — o pouso nunca fica em cima de alguém (recua até um
// tile livre); through = false mantém o dash clássico (para na 1ª entidade).
func (g *Game) dashPath(p *Player, rng int32, through bool) []spellTile {
	if rng < 1 {
		rng = 1
	}
	if rng > 12 {
		rng = 12
	}
	m := g.world.GetMap(p.mapNum)
	if m == nil {
		return nil
	}
	path := []spellTile{{x: p.x, y: p.y}}
	for i := int32(0); i < rng; i++ {
		nx, ny := stepDir(p.x, p.y, p.dir, 1)
		if !m.InBounds(int(nx), int(ny)) ||
			m.Blocked(int(p.x), int(p.y), p.dir, int(nx), int(ny)) ||
			g.resourceBlocked(p.mapNum, nx, ny) ||
			g.domainBlocked(p, p.mapNum, nx, ny) {
			break
		}
		if !through && g.tileOccupied(p.mapNum, nx, ny, p, nil) {
			break
		}
		p.x, p.y = nx, ny
		path = append(path, spellTile{x: nx, y: ny})
	}
	// atravessou: não pode PARAR em cima de entidade — recua até um tile livre
	for through && len(path) > 1 && g.tileOccupied(p.mapNum, p.x, p.y, p, nil) {
		path = path[:len(path)-1]
		p.x, p.y = path[len(path)-1].x, path[len(path)-1].y
	}
	p.send(playerXY(p))
	g.toMap(p.mapNum, playerMovePacket(p), p)
	g.onStepTile(p, 0)
	return path[:len(path)-1]
}

// dashDamagePath: fere cada entidade nos tiles atravessados (dano cheio + os
// mesmos status do acerto direto: stun, knock na direção do avanço, DoT).
func (g *Game) dashDamagePath(p *Player, mapNum int32, def *SpellDef, path []spellTile, power int32) {
	if len(path) == 0 {
		return
	}
	set := tileSet(path)
	knock := knockOf(def)
	for _, n := range g.mapNpcs[mapNum] {
		if n.alive && set[[2]int32{n.x, n.y}] {
			g.spellHitNpc(p, mapNum, n, def.Num, power, def.StunDuration, knock, p.dir)
			if def.Duration > 0 && n.alive {
				g.applyDoTNpc(p, mapNum, n, def, max32(1, power/2))
			}
		}
	}
	// coleta antes de ferir: matar um player o warpa (muta mapPlayers)
	var victims []*Player
	for op := range g.mapPlayers[mapNum] {
		if op != p && set[[2]int32{op.x, op.y}] && g.canPvP(p, op) {
			victims = append(victims, op)
		}
	}
	for _, op := range victims {
		g.spellHitPlayer(p, op, def.Num, power, def.StunDuration, knock, p.dir)
		if def.Duration > 0 && g.players[op.index] == op && op.hp > 0 {
			g.applyDoTPlayer(p, op, def, max32(1, power/2))
		}
	}
}

// addDashTrail arma os tiles do rastro por DashTrailMs (aproveita p/ podar os
// vencidos do mapa — rastros só nascem aqui).
func (g *Game) addDashTrail(p *Player, mapNum int32, def *SpellDef, path []spellTile, power int32) {
	if len(path) == 0 {
		return
	}
	ms := def.DashTrailMs
	if ms <= 0 {
		ms = dashTrailDefaultMs
	}
	now := nowMs()
	list := pruneDashTrail(g.dashTrails[mapNum], now)
	for _, t := range path {
		list = append(list, &dashTrailTile{x: t.x, y: t.y, owner: p, power: power, until: now + int64(ms)})
	}
	g.dashTrails[mapNum] = list
}

func pruneDashTrail(list []*dashTrailTile, now int64) []*dashTrailTile {
	out := list[:0]
	for _, t := range list {
		if now < t.until {
			out = append(out, t)
		}
	}
	return out
}

// checkDashTrail detona um rastro armado no tile em que `p` acabou de pisar
// (um por passo; cada tile fere UMA vez). Retorna true se o player mudou de
// mundo (morte/warp) — o chamador interrompe o fluxo normal de movimento.
func (g *Game) checkDashTrail(p *Player) bool {
	list := g.dashTrails[p.mapNum]
	if len(list) == 0 {
		return false
	}
	now := nowMs()
	mb, xb, yb := p.mapNum, p.x, p.y
	hit := false
	for _, t := range list {
		if now >= t.until || t.x != p.x || t.y != p.y || t.owner == p {
			continue
		}
		if t.owner == nil || g.players[t.owner.index] != t.owner || !g.canPvP(t.owner, p) {
			continue
		}
		t.until = 0 // detonou: cada tile do rastro fere uma vez
		g.spellHitPlayer(t.owner, p, 0, t.power, 0, KnockNone, t.owner.dir)
		hit = true
		break
	}
	if hit {
		g.dashTrails[mb] = pruneDashTrail(g.dashTrails[mb], now)
	}
	return p.mapNum != mb || p.x != xb || p.y != yb
}
