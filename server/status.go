package main

// Efeitos de status aplicados no acerto de uma magia: atordoamento (stun) e
// empurrão (push/expelir). São propriedades da spell (StunDuration / IsPush),
// então aplicados nos pontos de acerto (magia instantânea e projétil), não nas
// funções genéricas de dano (que o melee também usa, sem status).

import "strconv"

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

// ---- knock: deslocamento no acerto (empurrar/atrair). A distância dos DOIS
// vem do mesmo campo da spell (PullTiles; 0 = 1, teto 12). ----

const (
	KnockNone = 0
	KnockPush = 1 // empurra: N tiles na direção do golpe
	KnockPull = 2 // atrai: puxa o alvo N tiles em direção ao CONJURADOR (eixo a eixo)
)

func knockOf(def *SpellDef) byte {
	if def.IsPush != 0 {
		return KnockPush
	}
	if def.IsPull != 0 {
		return KnockPull
	}
	return KnockNone
}

func reverseDir(dir byte) byte {
	switch dir {
	case DirUp:
		return DirDown
	case DirDown:
		return DirUp
	case DirLeft:
		return DirRight
	}
	return DirLeft
}

// spellKnockTiles: quantos tiles o Empurra/Atrai da spell desloca (padrão 1,
// teto 12) — campo "Tiles" do editor, compartilhado pelos dois.
func (g *Game) spellKnockTiles(spellNum int32) int32 {
	if spellNum > 0 {
		if def := g.spellDefs[spellNum]; def != nil && def.PullTiles > 0 {
			if def.PullTiles > 12 {
				return 12
			}
			return def.PullTiles
		}
	}
	return 1
}

const dirNone = 255

// pullDirs: direções que aproximam (x,y) de (tx,ty) — o eixo de MAIOR distância
// primeiro; a segunda é o outro eixo (fallback quando o primeiro está bloqueado).
// dirNone = já alinhado naquele eixo.
func pullDirs(x, y, tx, ty int32) (byte, byte) {
	dx, dy := tx-x, ty-y
	var h, v byte = dirNone, dirNone
	if dx < 0 {
		h = DirLeft
	} else if dx > 0 {
		h = DirRight
	}
	if dy < 0 {
		v = DirUp
	} else if dy > 0 {
		v = DirDown
	}
	if abs32(dx) >= abs32(dy) {
		return h, v
	}
	return v, h
}

// pullNpc puxa o NPC até `tiles` casas EM DIREÇÃO AO CONJURADOR (posição atual),
// eixo a eixo — funciona para magias de área e alvos na diagonal. Para quando
// fica adjacente ao conjurador ou quando os dois eixos estão bloqueados.
func (g *Game) pullNpc(p *Player, mapNum int32, n *MapNpc, tiles int32) {
	for i := int32(0); i < tiles; i++ {
		if abs32(n.x-p.x)+abs32(n.y-p.y) <= 1 {
			return // já colado no conjurador
		}
		ox, oy := n.x, n.y
		d1, d2 := pullDirs(n.x, n.y, p.x, p.y)
		if d1 != dirNone {
			g.pushNpc(mapNum, n, d1)
		}
		if n.x == ox && n.y == oy && d2 != dirNone {
			g.pushNpc(mapNum, n, d2) // eixo principal bloqueado: tenta o outro
		}
		if n.x == ox && n.y == oy {
			return // bloqueado nos dois eixos: para aqui
		}
	}
}

// pullPlayer: idem, para alvo jogador (PvP).
func (g *Game) pullPlayer(attacker, t *Player, tiles int32) {
	for i := int32(0); i < tiles; i++ {
		if abs32(t.x-attacker.x)+abs32(t.y-attacker.y) <= 1 {
			return
		}
		ox, oy := t.x, t.y
		d1, d2 := pullDirs(t.x, t.y, attacker.x, attacker.y)
		if d1 != dirNone {
			g.pushPlayer(t, d1)
		}
		if t.x == ox && t.y == oy && d2 != dirNone {
			g.pushPlayer(t, d2)
		}
		if t.x == ox && t.y == oy {
			return
		}
	}
}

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
	g.checkDashTrail(p) // empurrado pra cima de um rastro armado também detona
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

// pushPlayerN / pushNpcN: empurram até `tiles` casas na direção do golpe,
// parando no primeiro bloqueio (parede/entidade/recurso).
func (g *Game) pushPlayerN(p *Player, dir byte, tiles int32) {
	for i := int32(0); i < tiles; i++ {
		om, ox, oy := p.mapNum, p.x, p.y
		g.pushPlayer(p, dir)
		// bloqueado OU mudou de mundo (rastro de dash matou/warpou): para aqui
		if p.mapNum != om || (p.x == ox && p.y == oy) {
			return
		}
	}
}

func (g *Game) pushNpcN(mapNum int32, n *MapNpc, dir byte, tiles int32) {
	for i := int32(0); i < tiles; i++ {
		ox, oy := n.x, n.y
		g.pushNpc(mapNum, n, dir)
		if n.x == ox && n.y == oy {
			return
		}
	}
}

// spellVitalPct: dano percentual da spell (% da vida MÁXIMA do alvo por acerto).
func (g *Game) spellVitalPct(spellNum int32) int32 {
	if spellNum <= 0 {
		return 0
	}
	if def := g.spellDefs[spellNum]; def != nil && def.VitalPct > 0 {
		return def.VitalPct
	}
	return 0
}

// spellExecutePctOf: % de execução da spell (mata alvos com ≤ X% de vida).
func (g *Game) spellExecutePctOf(spellNum int32) int32 {
	if spellNum <= 0 {
		return 0
	}
	if def := g.spellDefs[spellNum]; def != nil && def.ExecutePct > 0 {
		return def.ExecutePct
	}
	return 0
}

// spellHitNpc: dano de magia num NPC + status (stun/knock) caso ele sobreviva.
// spellNum alimenta o combo e o dano percentual (0 = respingo AoE, sem ambos).
func (g *Game) spellHitNpc(p *Player, mapNum int32, n *MapNpc, spellNum, dmg, stun int32, knock byte, hitDir byte) {
	// execução: alvo com ≤ X% de vida morre na hora (ignora proteção)
	if pct := g.spellExecutePctOf(spellNum); pct > 0 && n.hp*100 <= n.def.HP*pct {
		g.toMap(mapNum, actionMsgKind("EXECUTADO!", n.x, n.y, colRed, ActionMsgScreen), nil)
		g.damageNpcBy(p, n, n.hp, colRed) // dano exato p/ matar (exp/drop normais)
		return
	}
	if pct := g.spellVitalPct(spellNum); pct > 0 {
		dmg += n.def.HP * pct / 100
	}
	dmg = g.comboAdjust(p, comboKeyNpc(mapNum, n), spellNum, dmg, mapNum, n.x, n.y)
	g.damageNpcBy(p, n, dmg, colCyan)
	if !n.alive {
		return // morreu: nada a atordoar/deslocar
	}
	g.stunNpc(mapNum, n, stun)
	switch knock {
	case KnockPush: // empurra N tiles (configurável) na direção do golpe
		g.pushNpcN(mapNum, n, hitDir, g.spellKnockTiles(spellNum))
	case KnockPull: // puxa N tiles (configurável) em direção ao conjurador
		g.pullNpc(p, mapNum, n, g.spellKnockTiles(spellNum))
	}
}

// spellHitPlayer: dano de magia num player (PvP) + status caso ele sobreviva.
func (g *Game) spellHitPlayer(attacker, target *Player, spellNum, dmg, stun int32, knock byte, hitDir byte) {
	// execução: alvo com ≤ X% de vida morre na hora (fura esquiva/bloqueio/proteção)
	if pct := g.spellExecutePctOf(spellNum); pct > 0 && !target.godMode &&
		target.hp*100 <= target.maxHp*pct {
		g.toMap(target.mapNum, actionMsgKind("EXECUTADO!", target.x, target.y, colRed, ActionMsgScreen), nil)
		g.resolvePvPDeath(attacker, target)
		return
	}
	if pct := g.spellVitalPct(spellNum); pct > 0 {
		dmg += target.maxHp * pct / 100
	}
	dmg = g.comboAdjust(attacker, comboKeyPlayer(target), spellNum, dmg, target.mapNum, target.x, target.y)
	// Dano EA/EAR: queima o vital secundário do alvo em vez da vida.
	// NPC não tem EA/EAR: o caminho de NPC cai no HP normalmente.
	if spellNum > 0 {
		if def := g.spellDefs[spellNum]; def != nil &&
			(def.Type == SpellTypeDamageMP || def.Type == SpellTypeDamageEar) {
			if target.godMode || g.playerDodges(target) {
				return
			}
			drain := dmg
			label := "EA"
			color := int32(colCyan)
			if def.Type == SpellTypeDamageEar {
				label, color = "EAR", int32(colWhite)
				if drain > target.ear {
					drain = target.ear
				}
			} else if drain > target.mp {
				drain = target.mp
			}
			if drain > 0 {
				if def.Type == SpellTypeDamageEar {
					target.ear -= drain
				} else {
					target.mp -= drain
				}
				g.toMap(target.mapNum, actionMsg("-"+strconv.Itoa(int(drain))+" "+label,
					target.x, target.y, color), nil)
				target.send(vitalsPacket(target))
			}
			g.stunPlayer(target, stun)
			switch knock {
			case KnockPush:
				g.pushPlayerN(target, hitDir, g.spellKnockTiles(spellNum))
			case KnockPull:
				g.pullPlayer(attacker, target, g.spellKnockTiles(spellNum))
			}
			return
		}
	}
	if !g.damagePlayerBySpell(attacker, target, dmg, colCyan) {
		return // bloqueou ou morreu: sem status
	}
	g.stunPlayer(target, stun)
	switch knock {
	case KnockPush: // empurra N tiles (configurável) na direção do golpe
		g.pushPlayerN(target, hitDir, g.spellKnockTiles(spellNum))
	case KnockPull: // puxa N tiles (configurável) em direção ao conjurador
		g.pullPlayer(attacker, target, g.spellKnockTiles(spellNum))
	}
}
