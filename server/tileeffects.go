package main

// Efeitos de tile ao PISAR (porta do modGameLogic do VB6). O servidor já tratava
// só Warp; aqui completam-se Door, Heal, Trap e Slide com a mesma semântica de
// Data1/2/3 do editor original (modGameEditors.bas):
//   Warp/Door: Data1=mapa, Data2=x, Data3=y
//   Heal:      Data1=tipo (1=HP, 2=MP), Data2=quantidade
//   Trap:      Data1=dano
//   Slide:     Data1=direção (0-3)

import "strconv"

// onStepTile processa o tile em que o jogador está. Retorna true se a POSIÇÃO/
// MAPA mudou (warp/door/slide/morte) — nesse caso o chamador não emite o passo
// normal, pois já foi tratado aqui.
func (g *Game) onStepTile(p *Player, depth int) bool {
	if depth > 16 { // trava de segurança contra cadeias de slide infinitas
		return false
	}
	m := g.world.GetMap(p.mapNum)
	tile := m.Tiles[p.x][p.y]
	switch tile.Type {
	case AttrScript: // roda um script ao pisar [Data1=nº][Data2=arg]
		g.runScript(p, tile.Data1, tile.Data2)
	case AttrWarp, AttrDoor:
		if tile.Data1 > 0 {
			g.warp(p, tile.Data1, int(tile.Data2), int(tile.Data3))
			return true
		}
	case AttrHeal:
		amt := tile.Data2
		if amt < 1 {
			amt = 1
		}
		if tile.Data1 == 2 { // 2 = chakra (MP)
			p.mp += amt
			if p.mp > p.maxMp {
				p.mp = p.maxMp
			}
			g.toMap(p.mapNum, actionMsg("+"+strconv.Itoa(int(amt))+" chakra", p.x, p.y, colCyan), nil)
		} else { // 1 = HP (padrão)
			p.hp += amt
			if p.hp > p.maxHp {
				p.hp = p.maxHp
			}
			g.toMap(p.mapNum, actionMsg("+"+strconv.Itoa(int(amt)), p.x, p.y, colGreen), nil)
		}
		p.send(vitalsPacket(p))
		g.toMap(p.mapNum, playerVitalsPacket(p), p)
	case AttrTrap:
		if p.godMode {
			break
		}
		dmg := tile.Data1
		if dmg < 1 {
			dmg = 1
		}
		dmg = g.reduceIncoming(p, dmg) // redução do mapa de domínio
		p.hp -= dmg
		g.toMap(p.mapNum, actionMsg("-"+strconv.Itoa(int(dmg)), p.x, p.y, colRed), nil)
		if p.hp <= 0 {
			g.killPlayer(p)
			return true
		}
		p.send(vitalsPacket(p))
		g.toMap(p.mapNum, playerVitalsPacket(p), p)
	case AttrSlide:
		d := tile.Data1
		if d < 0 || d > 3 {
			d = 0
		}
		dir := byte(d)
		nx, ny := TargetTile(int(p.x), int(p.y), dir)
		if m.InBounds(nx, ny) && !m.Blocked(int(p.x), int(p.y), dir, nx, ny) && !g.resourceBlocked(p.mapNum, int32(nx), int32(ny)) {
			p.x, p.y, p.dir = int32(nx), int32(ny), dir
			g.toMap(p.mapNum, playerMovePacket(p), p) // os outros veem deslizar
			p.send(playerXY(p))                       // o dono é puxado p/ a posição
			g.onStepTile(p, depth+1)                  // continua deslizando / trata o tile final
			return true                               // a posição mudou: chamador não emite passo normal
		}
	}
	return false
}
