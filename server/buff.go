package main

// Buffs/debuffs configuráveis pelo Spell editor:
//   - Técnica Inata (SpellTypeInata): buff em si mesmo OU debuff no inimigo à
//     frente — percentuais de HP máx, EA máx, custo de EA, dano e atributos.
//   - Transformação por spell (SpellTypeTrans + TransSprite/Buff*): troca o
//     sprite e aplica os mesmos percentuais enquanto durar.
//   - Kokusen (SpellTypeKokusen): dano normal com chance 1/N de "acerto
//     verdadeiro"; cada acerto ACUMULA +% EA máx e -% custo e melhora a chance.
//   - Consumo progressivo (CostRampPct): casts consecutivos da mesma spell
//     custam mais EA dentro da janela.
//   - Combo (ComboOn): acertar todas as spells listadas no mesmo alvo dentro
//     da janela faz o golpe que fecha sair crítico.
// Nada disso persiste (morte/logout limpam), igual transformação/dojutsu.

import "strconv"

const (
	buffCostReduceCap = 90 // custo nunca reduz mais que isto (%), somando tudo
	comboDefTimeMs    = 4000
	comboDefCritPct   = 50
	comboMaxWindowMs  = 15000 // acertos mais velhos que isto são podados do rastreio
	kokDefChance      = 5
	rampDefResetMs    = 10000
)

// ActiveBuff = um buff/debuff vivo num player. sprite != 0 marca transformação
// (o sprite é restaurado quando o buff acaba).
type ActiveBuff struct {
	spellNum int32
	name     string
	until    int64
	hpPct    int32
	mpPct    int32
	costPct  int32
	dmgPct   int32
	statPct  int32
	sprite   int32
	// aura Mugen: players inimigos dentro de slowRadius do PORTADOR do buff
	// andam slowPct% mais devagar enquanto o buff durar
	slowPct    int32
	slowRadius int32
}

type rampState struct {
	count  int32
	lastMs int64
}

type comboHit struct {
	spell int32
	atMs  int64
}

// ---- consultas usadas pelo combate/vitais ----

func (p *Player) pruneBuffs(now int64) bool {
	changed := false
	out := p.buffs[:0]
	for _, b := range p.buffs {
		if now >= b.until {
			changed = true
			continue
		}
		out = append(out, b)
	}
	p.buffs = out
	return changed
}

func (p *Player) buffHPPct() int32 { return p.sumBuff(func(b *ActiveBuff) int32 { return b.hpPct }) }
func (p *Player) buffMPPct() int32 { return p.sumBuff(func(b *ActiveBuff) int32 { return b.mpPct }) }
func (p *Player) buffCostPct() int32 {
	return p.sumBuff(func(b *ActiveBuff) int32 { return b.costPct })
}
func (p *Player) buffDmgPct() int32 { return p.sumBuff(func(b *ActiveBuff) int32 { return b.dmgPct }) }
func (p *Player) buffStatPct() int32 {
	return p.sumBuff(func(b *ActiveBuff) int32 { return b.statPct })
}

func (p *Player) sumBuff(get func(*ActiveBuff) int32) int32 {
	if len(p.buffs) == 0 {
		return 0
	}
	now := nowMs()
	var v int32
	for _, b := range p.buffs {
		if now < b.until {
			v += get(b)
		}
	}
	return v
}

// hasSpriteBuff: alguma transformação por spell está ativa? (sprite trocado)
func (p *Player) hasSpriteBuff() bool {
	now := nowMs()
	for _, b := range p.buffs {
		if b.sprite != 0 && now < b.until {
			return true
		}
	}
	return false
}

// hasBuffFields: a spell define algum percentual de buff? (0 em tudo = usa só
// o caminho legado do tipo, ex. dojutsu/transform por catálogo via PetNum)
func hasBuffFields(def *SpellDef) bool {
	return def.BuffHPPct != 0 || def.BuffMPPct != 0 || def.BuffCostPct != 0 ||
		def.BuffDmgPct != 0 || def.BuffStatPct != 0 || def.AuraSlowPct != 0
}

// ---- aplicar buff / debuff ----

func buffFromDef(def *SpellDef, sprite int32) *ActiveBuff {
	dur := def.BuffDurMs
	if dur <= 0 {
		dur = 10000
	}
	return &ActiveBuff{
		spellNum: def.Num, name: def.Name, until: nowMs() + int64(dur),
		hpPct: def.BuffHPPct, mpPct: def.BuffMPPct, costPct: def.BuffCostPct,
		dmgPct: def.BuffDmgPct, statPct: def.BuffStatPct, sprite: sprite,
		slowPct: def.AuraSlowPct, slowRadius: clampI32(def.AoE, 1),
	}
}

// auraSlowOn: maior % de desaceleração aplicada a p pelas auras (Mugen) de
// OUTROS players no mesmo mapa cujo raio cobre a posição de p. Roda em TODO
// passo (move) — varre só os players do mapa, nunca o servidor inteiro.
func (g *Game) auraSlowOn(p *Player) int32 {
	now := nowMs()
	best := int32(0)
	for o := range g.mapPlayers[p.mapNum] {
		if o == p || len(o.buffs) == 0 {
			continue
		}
		for _, b := range o.buffs {
			if b.slowPct > best && now < b.until &&
				abs32(p.x-o.x)+abs32(p.y-o.y) <= b.slowRadius {
				best = b.slowPct
			}
		}
	}
	if best > 90 {
		best = 90
	}
	return best
}

// updateSlowState recalcula a desaceleração de p e avisa o cliente na mudança.
func (g *Game) updateSlowState(p *Player) int32 {
	pct := g.auraSlowOn(p)
	if pct != p.slowedPct {
		p.slowedPct = pct
		p.send(slowedPacket(pct))
		if pct > 0 {
			p.send(actionMsg("Desacelerado! (-"+strconv.Itoa(int(pct))+"% de velocidade)", p.x, p.y, colCyan))
		}
	}
	return pct
}

func slowedPacket(pct int32) []byte {
	b := NewBuffer()
	b.WriteInt32(S_SLOWED)
	b.WriteInt32(pct)
	return frame(b)
}

// addBuff aplica (ou renova) o buff da spell no alvo e atualiza vitais/HUD.
func (g *Game) addBuff(target *Player, def *SpellDef, sprite int32) {
	nb := buffFromDef(def, sprite)
	replaced := false
	for i, b := range target.buffs {
		if b.spellNum == def.Num { // re-cast renova em vez de empilhar
			if b.sprite != 0 && nb.sprite == 0 {
				nb.sprite = b.sprite
			}
			target.buffs[i] = nb
			replaced = true
			break
		}
	}
	if !replaced {
		target.buffs = append(target.buffs, nb)
	}
	if nb.sprite > 0 {
		// snapshot do sprite original só quando NADA (buff ou catálogo) já o guardou
		if target.baseSprite == 0 {
			target.baseSprite = target.sprite
		}
		target.sprite = nb.sprite
		target.send(playerDataPacket(target))
		g.toMap(target.mapNum, playerDataPacket(target), target)
	}
	g.recalcVitals(target)
	g.sendStats(target)
	target.send(vitalsPacket(target))
	target.send(g.spellsPacket(target))
}

// castBuffSpell: Técnica Inata — buff em si (BuffTarget 0) ou debuff no
// inimigo (BuffTarget 1). O debuff tenta primeiro o alvo MARCADO (C_TARGET,
// qualquer direção dentro do Alcance) e cai no "à frente" sem marca válida.
// Debuff em NPC só reduz o dano dele.
func (g *Game) castBuffSpell(p *Player, def *SpellDef) bool {
	if def.BuffTarget == 0 {
		// Sprite preenchido: o buff também TROCA a sprite enquanto durar
		// (transformação embutida na Técnica Inata; restaura no endBuffSprite)
		g.addBuff(p, def, def.TransSprite)
		g.toMap(p.mapNum, actionMsg(def.Name+"!", p.x, p.y, colYellow), nil)
		return true
	}
	rng := def.Range
	if rng < 1 {
		rng = 1
	}
	n, victim := g.explicitTarget(p, rng)
	if n == nil && victim == nil {
		n, victim, _, _ = g.spellTargetAny(p, rng)
	}
	if victim != nil {
		// debuff com Sprite muda a sprite do OPONENTE pela duração (maldição
		// visual — ex.: virar sapo); volta sozinha quando o debuff expira
		g.addBuff(victim, def, def.TransSprite)
		g.toMap(victim.mapNum, actionMsg(def.Name+"!", victim.x, victim.y, colYellow), nil)
		return true
	}
	if n != nil {
		dur := def.BuffDurMs
		if dur <= 0 {
			dur = 10000
		}
		n.dmgDebuffPct = def.BuffDmgPct
		n.debuffUntil = nowMs() + int64(dur)
		g.toMap(p.mapNum, actionMsg(def.Name+"!", n.x, n.y, colYellow), nil)
		return true
	}
	p.send(actionMsg("Sem alvo à frente.", p.x, p.y, colWhite))
	return false
}

// castTransSpell: transformação definida na PRÓPRIA spell (sprite + buffs por
// BuffDurMs). Re-cast com ela ativa encerra na hora.
func (g *Game) castTransSpell(p *Player, def *SpellDef) {
	for i, b := range p.buffs {
		if b.spellNum == def.Num { // já transformado por esta spell: desativa
			p.buffs = append(p.buffs[:i], p.buffs[i+1:]...)
			g.endBuffSprite(p, b)
			g.recalcVitals(p)
			g.sendStats(p)
			p.send(g.spellsPacket(p))
			p.send(actionMsg("Transformação encerrada.", p.x, p.y, colCyan))
			return
		}
	}
	g.addBuff(p, def, def.TransSprite)
	g.toMap(p.mapNum, actionMsg(p.name+" → "+def.Name+"!", p.x, p.y, colYellow), nil)
}

// endBuffSprite restaura o sprite original quando um buff de transformação
// morre (só se nenhuma outra transformação — buff ou catálogo — segue ativa).
func (g *Game) endBuffSprite(p *Player, ended *ActiveBuff) {
	if ended.sprite == 0 {
		return
	}
	for _, b := range p.buffs {
		if b.sprite != 0 {
			return // outra transformação por buff ainda ativa
		}
	}
	if p.transform != 0 {
		return // transformação por catálogo ativa (ela restaura ao acabar)
	}
	if p.baseSprite > 0 {
		p.sprite = p.baseSprite
	}
	p.baseSprite = 0 // snapshot consumido: sprite atual volta a ser a base
	p.send(playerDataPacket(p))
	g.toMap(p.mapNum, playerDataPacket(p), p)
}

// ---- custo de EA (base + rampa progressiva + buffs + passivas + kokusen) ----

// spellCost calcula quanto a spell custa AGORA para o player.
func (g *Game) spellCost(p *Player, def *SpellDef) int32 {
	cost := def.MPCost
	if def.MPCostPct > 0 { // custo percentual: % da EA MÁXIMA do conjurador
		cost += p.maxMp * def.MPCostPct / 100
	}
	if def.CostRampPct > 0 && p.costRamp != nil {
		if st := p.costRamp[def.Num]; st != nil && nowMs()-st.lastMs <= int64(rampWindow(def)) {
			cost = cost * (100 + st.count*def.CostRampPct) / 100
		}
	}
	red := p.spellCostReduction(g, def.Num)
	red += -p.buffCostPct() + p.kokCostPct // buffs usam sinal (-70 reduz); kokusen acumula redução
	if red > buffCostReduceCap {
		red = buffCostReduceCap
	}
	cost = cost * (100 - red) / 100
	if cost < 0 {
		cost = 0
	}
	return cost
}

// refundSpellCost devolve o custo quando a técnica nem chegou a executar
// (ex.: domínio suprimido, domínio simples recusado, alvo inválido). Chamado
// DEPOIS do gasto. Usa o valor REALMENTE cobrado (lastCastCost) — recalcular
// aqui devolvia MAIS do que cobrou quando havia CostRampPct (a rampa já tinha
// subido) — e desfaz o incremento da rampa: cast devolvido não conta.
func (g *Game) refundSpellCost(p *Player, def *SpellDef) {
	cost := p.lastCastCost
	if cost < 0 {
		cost = 0
	}
	earCost := p.lastCastEarCost
	p.lastCastCost, p.lastCastEarCost = 0, 0 // consumidos: refund duplo não paga de novo
	p.unnoteRampCast(def)
	if cost <= 0 && earCost <= 0 {
		return
	}
	p.mp += cost
	if p.mp > p.maxMp {
		p.mp = p.maxMp
	}
	if earCost > 0 {
		p.ear += earCost
		if p.ear > p.maxEar {
			p.ear = p.maxEar
		}
	}
	p.send(vitalsPacket(p))
}

func rampWindow(def *SpellDef) int32 {
	if def.CostRampReset > 0 {
		return def.CostRampReset
	}
	return rampDefResetMs
}

// noteRampCast registra um cast pago da spell (avança a rampa de custo).
func (p *Player) noteRampCast(def *SpellDef) {
	if def.CostRampPct <= 0 {
		return
	}
	if p.costRamp == nil {
		p.costRamp = make(map[int32]*rampState)
	}
	now := nowMs()
	st := p.costRamp[def.Num]
	if st == nil || now-st.lastMs > int64(rampWindow(def)) {
		st = &rampState{}
		p.costRamp[def.Num] = st
	}
	st.count++
	st.lastMs = now
}

// unnoteRampCast desfaz o incremento da rampa quando o cast é devolvido
// (refund): a técnica nem executou, então não conta pro consumo progressivo.
func (p *Player) unnoteRampCast(def *SpellDef) {
	if def.CostRampPct <= 0 || p.costRamp == nil {
		return
	}
	if st := p.costRamp[def.Num]; st != nil && st.count > 0 {
		st.count--
	}
}

// ---- combo ----

func comboKeyNpc(mapNum int32, n *MapNpc) string {
	return "n" + strconv.Itoa(int(mapNum)) + ":" + strconv.Itoa(n.slot)
}
func comboKeyPlayer(t *Player) string { return "p" + strconv.Itoa(t.index) }

// comboSpellList: lista efetiva do combo — a incremental (ComboSpells) quando
// preenchida, senão os 3 campos legados.
func comboSpellList(def *SpellDef) []int32 {
	if len(def.ComboSpells) > 0 {
		return def.ComboSpells
	}
	var out []int32
	for _, s := range [3]int32{def.ComboSpell1, def.ComboSpell2, def.ComboSpell3} {
		if s > 0 {
			out = append(out, s)
		}
	}
	return out
}

// comboAdjust registra o acerto da spell no alvo e, se ele FECHOU um combo
// (todas as spells listadas acertaram dentro da janela), devolve o dano com o
// bônus crítico e anuncia. Consulta o ÍNDICE de combos (rebuildSpellIndexes) —
// roda em todo acerto, não pode varrer o catálogo.
func (g *Game) comboAdjust(p *Player, key string, spellNum, dmg, mapNum, x, y int32) int32 {
	if spellNum <= 0 || len(g.comboIndex[spellNum]) == 0 {
		return dmg
	}
	now := nowMs()
	if p.comboHits == nil {
		p.comboHits = make(map[string][]comboHit)
	}
	// poda acertos velhos (fora de qualquer janela plausível) antes de acumular
	kept := p.comboHits[key][:0]
	for _, h := range p.comboHits[key] {
		if now-h.atMs <= comboMaxWindowMs {
			kept = append(kept, h)
		}
	}
	p.comboHits[key] = append(kept, comboHit{spell: spellNum, atMs: now})
	for _, def := range g.comboIndex[spellNum] {
		window := def.ComboTimeMs
		if window <= 0 {
			window = comboDefTimeMs
		}
		if !comboComplete(def, p.comboHits[key], now, int64(window)) {
			continue
		}
		crit := def.ComboCritPct
		if crit <= 0 {
			crit = comboDefCritPct
		}
		dmg = dmg * (100 + crit) / 100
		delete(p.comboHits, key) // fecha o combo: zera a sequência no alvo
		g.toMap(mapNum, actionMsgKind("COMBO! Acerto crítico!", x, y, colYellow, ActionMsgScreen), nil)
		break
	}
	return dmg
}

func comboIncludes(def *SpellDef, spellNum int32) bool {
	for _, s := range comboSpellList(def) {
		if s == spellNum {
			return true
		}
	}
	return false
}

func comboComplete(def *SpellDef, hits []comboHit, now, window int64) bool {
	list := comboSpellList(def)
	if len(list) == 0 {
		return false
	}
	for _, want := range list {
		found := false
		for _, h := range hits {
			if h.spell == want && now-h.atMs <= window {
				found = true
				break
			}
		}
		if !found {
			return false
		}
	}
	return true
}

// ---- kokusen ----

// rollKokusen: rola a chance 1/N do cast. N cai conforme os acúmulos
// (KokChanceStep) até o piso 1. No acerto: +1 acúmulo, buff de EA e anúncio.
func (g *Game) rollKokusen(p *Player, def *SpellDef) {
	n := def.KokChance
	if n <= 0 {
		n = kokDefChance
	}
	step := def.KokChanceStep
	if step <= 0 {
		step = 1
	}
	n -= p.kokStacks * step
	if n < 1 {
		n = 1
	}
	if prng()%n != 0 {
		return
	}
	if def.KokMaxStacks > 0 && p.kokStacks >= def.KokMaxStacks {
		// no teto: só renova a duração
	} else {
		p.kokStacks++
		ea := def.KokEAPct
		if ea == 0 {
			ea = 20
		}
		p.kokEAPct += ea
		p.kokCostPct += def.KokCostPct
	}
	if def.KokDurMs > 0 {
		p.kokUntil = nowMs() + int64(def.KokDurMs)
	} else {
		p.kokUntil = 0 // permanente até morrer/sair
	}
	if def.KokAnim > 0 {
		g.toMap(p.mapNum, entityAnimPacket(int32(p.index), def.KokAnim), nil)
	}
	g.toMap(p.mapNum, actionMsgKind("KOKUSEN! (x"+strconv.Itoa(int(p.kokStacks))+")", p.x, p.y, colYellow, ActionMsgScreen), nil)
	g.recalcVitals(p)
	g.sendStats(p)
	p.send(vitalsPacket(p))
}

func (p *Player) clearKokusen() bool {
	if p.kokStacks == 0 && p.kokEAPct == 0 && p.kokCostPct == 0 {
		return false
	}
	p.kokStacks, p.kokEAPct, p.kokCostPct, p.kokUntil = 0, 0, 0, 0
	return true
}

// ---- expiração / limpeza ----

// buffTick expira buffs e kokusen vencidos (~1s, no combatTick).
func (g *Game) buffTick(now int64) {
	for _, p := range g.players {
		changed := false
		if len(p.buffs) > 0 {
			var endedSprites []*ActiveBuff
			for _, b := range p.buffs {
				if now >= b.until && b.sprite != 0 {
					endedSprites = append(endedSprites, b)
				}
			}
			if p.pruneBuffs(now) {
				changed = true
				for _, b := range endedSprites {
					g.endBuffSprite(p, b)
				}
				p.send(actionMsg("Efeito acabou.", p.x, p.y, colCyan))
			}
		}
		if p.kokUntil != 0 && now >= p.kokUntil && p.clearKokusen() {
			changed = true
			p.send(actionMsg("Kokusen se dissipou.", p.x, p.y, colCyan))
		}
		if changed {
			g.recalcVitals(p)
			g.sendStats(p)
			p.send(vitalsPacket(p))
			p.send(g.spellsPacket(p))
		}
		// aura Mugen: atualiza a desaceleração de quem está PARADO também
		// (entrar/sair do raio pelo movimento do portador, ou a aura expirar)
		g.updateSlowState(p)
	}
}

// clearCombatBuffs: morte limpa buffs, kokusen, combos e rampas de custo.
func (g *Game) clearCombatBuffs(p *Player) {
	for _, b := range p.buffs {
		if b.sprite != 0 {
			p.buffs = nil
			g.endBuffSprite(p, b)
			break
		}
	}
	p.buffs = nil
	p.clearKokusen()
	p.comboHits = nil
	p.costRamp = nil
}
