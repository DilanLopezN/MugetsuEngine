package main

// Equipamento e stats do personagem — porta fiel do modPlayer.bas / modGameLogic.bas.
// Stats: Str(0) End(1) Int(2) Agi(3) Will(4)
// Equipment: Weapon(0) Armor(1) Helmet(2) Shield(3)
// Tudo roda na goroutine do jogo (sem locks).

import "strconv"

// ---- stats com bônus de equipamento ----

// getStat retorna o stat base + bônus de todos os equipamentos (fiel ao GetPlayerStat VB6).
func (p *Player) getStat(stat int) int32 {
	v := p.stats[stat]
	if p.domain != nil {
		v += p.domain.statBoost // bônus enquanto o domínio está ativo
	}
	// bônus de atributo do dojutsu ativo (BoostKind 1..5 = Str..Will)
	if p.dojutsu != 0 && int(p.dojutsuBoost) == stat+1 {
		v += p.dojutsuBoostAmt
	}
	for i := 0; i < EqCount; i++ {
		num := p.equip[i]
		if num < 1 {
			continue
		}
		// busca no catálogo (precisa estar carregado no game)
		if g := p.game(); g != nil {
			if def := g.itemDefs[num]; def != nil && int(stat) < len(def.AddStat) {
				v += int32(def.AddStat[stat])
			}
		}
	}
	// % nos atributos vindo de buffs/debuffs de Técnica Inata (pode ser negativo)
	if pct := p.buffStatPct(); pct != 0 {
		v = v * (100 + pct) / 100
		if v < 1 {
			v = 1
		}
	}
	return v
}

// game helper: o Player não tem referência direta ao *Game; usamos uma closure.
// (A goroutine do jogo seta um campo 'game' ao criar o Player.)
func (p *Player) game() *Game { return p._game }

// ---- equipar / desequipar ----

// equipItem tenta equipar o item do slot do inventário.
func (g *Game) equipItem(c *Client, slot int32) {
	p := g.byClient[c]
	if p == nil || slot < 0 || int(slot) >= len(p.inv) {
		return
	}
	s := p.inv[slot]
	if s.Num == 0 {
		return
	}
	def := g.itemDefs[s.Num]
	if def == nil {
		return
	}
	if def.Type < ItemTypeWeapon || def.Type > ItemTypeShield {
		p.send(actionMsg("Este item não é equipável.", p.x, p.y, colWhite))
		return
	}
	// verifica requerimentos
	if def.LevelReq > 0 && p.level < def.LevelReq {
		p.send(actionMsg("Nível insuficiente: precisa "+strconv.Itoa(int(def.LevelReq))+".", p.x, p.y, colRed))
		return
	}
	if def.ClassReq > 0 && p._account != nil && p._account.Char != nil &&
		p._account.Char.Class != def.ClassReq {
		p.send(actionMsg("Classe errada para este item.", p.x, p.y, colRed))
		return
	}
	// verifica stat req
	for i := 0; i < StatCount; i++ {
		if def.StatReq[i] > 0 && p.getStat(i) < int32(def.StatReq[i]) {
			names := []string{"Força", "Endurance", "Inteligência", "Agilidade", "Força de Vontade"}
			p.send(actionMsg("Precisa de "+strconv.Itoa(int(def.StatReq[i]))+" "+names[i]+".", p.x, p.y, colRed))
			return
		}
	}
	// mapeia ItemType -> EqSlot
	eqSlot := byte(def.Type) - 1 // Weapon(1)→0, Armor(2)→1, Helmet(3)→2, Shield(4)→3
	if eqSlot > EqShield {
		return
	}
	// desequipa o que já está no slot primeiro, se houver
	old := p.equip[eqSlot]
	if old > 0 {
		if !g.giveItem(p, old, 1) {
			p.send(actionMsg("Inventário cheio para trocar.", p.x, p.y, colRed))
			return
		}
	}
	// remove do inventário
	g.takeItem(p, slot, 1)
	// equipa
	p.equip[eqSlot] = s.Num
	p.send(actionMsg("Equipou "+def.Name+".", p.x, p.y, colCyan))
	g.recalcVitals(p)
	g.sendWornEq(p)
	g.sendStats(p)
	g.toMap(p.mapNum, mapWornEqPacket(p), p)
}

// unequipItem remove o equipamento do slot e devolve ao inventário.
func (g *Game) unequipItem(c *Client, eqSlot byte) {
	p := g.byClient[c]
	if p == nil || eqSlot > EqShield {
		return
	}
	num := p.equip[eqSlot]
	if num < 1 {
		return
	}
	if !g.giveItem(p, num, 1) {
		p.send(actionMsg("Inventário cheio.", p.x, p.y, colRed))
		return
	}
	def := g.itemDefs[num]
	name := "item"
	if def != nil {
		name = def.Name
	}
	p.equip[eqSlot] = 0
	p.send(actionMsg("Desequipou "+name+".", p.x, p.y, colYellow))
	g.recalcVitals(p)
	g.sendWornEq(p)
	g.sendStats(p)
	g.toMap(p.mapNum, mapWornEqPacket(p), p)
}

// ---- recalc de vitals baseado em stats ----

func (g *Game) recalcVitals(p *Player) {
	newMaxHP := maxHPFor(p.level, p.getStat(StatEnd))
	newMaxMP := maxMPFor(p.level, p.getStat(StatInt))
	if hpPct := p.passivePct(g, PassiveMaxHPPct, 0); hpPct > 0 {
		newMaxHP += newMaxHP * hpPct / 100
	}
	if eaPct := p.passivePct(g, PassiveMaxEAPct, 0); eaPct > 0 {
		newMaxMP += newMaxMP * eaPct / 100
	}
	// boost direto de maxHP/maxMP do dojutsu ativo
	if p.dojutsu != 0 {
		if p.dojutsuBoost == BoostMaxHP {
			newMaxHP += p.dojutsuBoostAmt
		} else if p.dojutsuBoost == BoostMaxMP {
			newMaxMP += p.dojutsuBoostAmt
		}
	}
	// pontos alocados direto em HP/EA (painel de status)
	newMaxHP += p.hpPoints * pointHPGain
	newMaxMP += p.eaPoints * pointEAGain
	// % de buffs/debuffs de Técnica Inata / transformação (com sinal)
	if pct := p.buffHPPct(); pct != 0 {
		newMaxHP += newMaxHP * pct / 100
	}
	if pct := p.buffMPPct(); pct != 0 {
		newMaxMP += newMaxMP * pct / 100
	}
	// acúmulos de kokusen aumentam a EA máxima
	if p.kokEAPct > 0 {
		newMaxMP += newMaxMP * p.kokEAPct / 100
	}
	if newMaxHP < 1 {
		newMaxHP = 1
	}
	if newMaxMP < 0 {
		newMaxMP = 0
	}
	// EAR: base por level + Vontade, mais os pontos diretos do painel
	newMaxEAR := maxEARFor(p.level, p.getStat(StatWill)) + p.earPoints*pointEARGain
	if newMaxEAR < 0 {
		newMaxEAR = 0
	}
	if p.hp > newMaxHP {
		p.hp = newMaxHP
	}
	if p.mp > newMaxMP {
		p.mp = newMaxMP
	}
	if p.ear > newMaxEAR {
		p.ear = newMaxEAR
	}
	p.maxHp, p.maxMp, p.maxEar = newMaxHP, newMaxMP, newMaxEAR
	p.send(vitalsPacket(p))
	g.toMap(p.mapNum, playerVitalsPacket(p), p)
}

// ---- use stat point ----

// pseudo-stats alocáveis além dos 5 atributos: ponto direto em HP/EA máximos
// e em refinamento de domínio (decide colisões de domínio, ver domain.go)
const (
	StatHP       = StatCount     // 5: +pointHPGain de HP máx por ponto
	StatEA       = StatCount + 1 // 6: +pointEAGain de EA máx por ponto
	StatRefine   = StatCount + 2 // 7: +1 refinamento de domínio por ponto
	StatEAR      = StatCount + 3 // 8: +pointEARGain de EAR máx por ponto
	pointHPGain  = 15
	pointEAGain  = 10
	pointEARGain = 10
)

func (g *Game) useStatPoint(c *Client, stat byte) {
	p := g.byClient[c]
	if p == nil || int(stat) > StatEAR {
		return
	}
	if p.points < 1 {
		p.send(actionMsg("Sem pontos de atributo disponíveis.", p.x, p.y, colWhite))
		return
	}
	// HP/EA/EAR/refinamento: o ponto vai direto no valor (fora dos 5 atributos)
	if int(stat) >= StatHP {
		p.points--
		switch int(stat) {
		case StatHP:
			p.hpPoints++
			p.send(actionMsg("+"+strconv.Itoa(pointHPGain)+" HP máximo!", p.x, p.y, colGreen))
		case StatEA:
			p.eaPoints++
			p.send(actionMsg("+"+strconv.Itoa(pointEAGain)+" EA máxima!", p.x, p.y, colGreen))
		case StatEAR:
			p.earPoints++
			p.send(actionMsg("+"+strconv.Itoa(pointEARGain)+" EAR máxima!", p.x, p.y, colGreen))
		default:
			p.refinePoints++
			p.send(actionMsg("+Refinamento de domínio! ("+strconv.Itoa(int(p.refinePoints))+")", p.x, p.y, colGreen))
		}
		g.recalcVitals(p)
		g.sendStats(p)
		return
	}
	if p.stats[stat] >= 32767 { // cap razoável
		p.send(actionMsg("Este atributo já está no máximo.", p.x, p.y, colWhite))
		return
	}
	p.points--
	p.stats[stat]++
	g.recalcVitals(p)
	g.sendStats(p)
	names := []string{"Força", "Endurance", "Inteligência", "Agilidade", "Força de Vontade"}
	p.send(actionMsg("+"+names[stat]+"! ("+strconv.Itoa(int(p.stats[stat]))+")", p.x, p.y, colGreen))
}

// ---- proteção, crítico, bloqueio (fiéis ao modPlayer) ----

func (p *Player) protection() int32 {
	v := p.getStat(StatEnd) / 5
	if p._game == nil {
		return v
	}
	g := p._game
	// Armor Data2 = defesa
	if num := p.equip[EqArmor]; num > 0 {
		if def := g.itemDefs[num]; def != nil {
			v += def.Data2
		}
	}
	// Helmet Data2 = defesa
	if num := p.equip[EqHelmet]; num > 0 {
		if def := g.itemDefs[num]; def != nil {
			v += def.Data2
		}
	}
	return v + p.defBonus() // bônus de transformação ativa
}

// ---- inits ----

func (g *Game) initStats(p *Player, acc *Account) {
	// defaults
	p.stats = [5]int32{1, 1, 1, 1, 1}
	p.points = 0
	p.equip = [4]int32{}
	if acc != nil && acc.Char != nil {
		p.stats = acc.Char.Stats
		p.points = acc.Char.Points
		p.hpPoints = acc.Char.HpPoints
		p.eaPoints = acc.Char.EaPoints
		p.earPoints = acc.Char.EarPoints
		p.refinePoints = acc.Char.RefinePts
		p.equip = acc.Char.Equipment
		// valida: se algum stat for 0, inicializa com 1
		for i := 0; i < StatCount; i++ {
			if p.stats[i] < 1 {
				p.stats[i] = 1
			}
		}
	}
	// level 1 ganha alguns pontos iniciais (fiel ao JoinGame: level 1=0 pts, ganha ao upar)
}

// ---- pacotes de equipamento/stats ----

func (g *Game) sendWornEq(p *Player) {
	p.send(wornEqPacket(p, g))
}

func (g *Game) sendStats(p *Player) {
	p.send(statsPacket(p, g))
}

// S_WORN_EQ = [int32 armor][int32 weapon][int32 helmet][int32 shield]
// ordem fiel ao VB6: Armor, Weapon, Helmet, Shield
func wornEqPacket(p *Player, g *Game) []byte {
	b := NewBuffer()
	b.WriteInt32(S_WORN_EQ)
	b.WriteInt32(p.equip[EqArmor])
	b.WriteInt32(p.equip[EqWeapon])
	b.WriteInt32(p.equip[EqHelmet])
	b.WriteInt32(p.equip[EqShield])
	return frame(b)
}

// S_MAP_WORN_EQ = [int32 idx][int32 armor][int32 weapon][int32 helmet][int32 shield]
func mapWornEqPacket(p *Player) []byte {
	b := NewBuffer()
	b.WriteInt32(S_MAP_WORN_EQ)
	b.WriteInt32(int32(p.index))
	b.WriteInt32(p.equip[EqArmor])
	b.WriteInt32(p.equip[EqWeapon])
	b.WriteInt32(p.equip[EqHelmet])
	b.WriteInt32(p.equip[EqShield])
	return frame(b)
}

// S_STATS = [int32 str][int32 end][int32 int][int32 agi][int32 will][int32 points]
//           [int32 hpPts][int32 eaPts][int32 refinePts]
// envia os stats COM bônus de equipamento (getStat) + pontos livres + pontos
// alocados direto em HP/EA/refinamento
func statsPacket(p *Player, g *Game) []byte {
	b := NewBuffer()
	b.WriteInt32(S_STATS)
	for i := 0; i < StatCount; i++ {
		b.WriteInt32(p.getStat(i))
	}
	b.WriteInt32(p.points)
	b.WriteInt32(p.hpPoints)
	b.WriteInt32(p.eaPoints)
	b.WriteInt32(p.refinePoints)
	b.WriteInt32(p.earPoints) // EAR no FIM do wire (compat)
	return frame(b)
}
