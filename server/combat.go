package main

// Vitals, progressão e combate. A IA de NPC e o regen rodam no tick do ator
// (throttle interno), sem bloquear a rede.

import (
	"strconv"
	"time"
)

// cores (mesmos índices do client/modConstants)
const (
	colGreen  = 2
	colRed    = 4
	colCyan   = 11
	colYellow = 14
	colWhite  = 15
)

func nowMs() int64 { return time.Now().UnixMilli() }

func abs32(v int32) int32 {
	if v < 0 {
		return -v
	}
	return v
}

// ---- stats ----
func maxHPFor(level int32, endurance int32) int32 {
	if level < 1 {
		level = 1
	}
	return 80 + level*20 + endurance*5
}
func maxMPFor(level int32, intelligence int32) int32 {
	if level < 1 {
		level = 1
	}
	return 40 + level*10 + intelligence*3
}

// maxEARFor: EAR máxima (Energia Amaldiçoada Reversa, 3º vital) — escala com
// a VONTADE (o 5º atributo, até então reservado).
func maxEARFor(level int32, will int32) int32 {
	if level < 1 {
		level = 1
	}
	return 20 + level*5 + will*3
}
func expForLevel(level int32) int32 {
	if level < 1 {
		level = 1
	}
	return level * 100
}

// playerDamage = dano base (Str + weapon.Data1) com chance de crítico.
func (p *Player) playerDamage() int32 {
	dmg := int32(8) + p.getStat(StatStr)*2 + p.level
	// bônus da arma (Data1 = dano da arma)
	if num := p.equip[EqWeapon]; num > 0 && p._game != nil {
		if def := p._game.itemDefs[num]; def != nil {
			dmg += def.Data1
		}
	}
	// crítico? (fiel ao CanPlayerCriticalHit)
	if p.equip[EqWeapon] > 0 {
		if prng()%2 == 0 {
			critChance := p.getStat(StatStr)/2 + p.level/2
			if prng()%100 < critChance {
				dmg = dmg * 3 / 2 // +50%
			}
		}
	}
	// bônus de transformação ativa (Modo Sábio/Bijuu, etc.)
	if bonus := p.dmgBonusPercent(); bonus > 0 {
		dmg = dmg * (100 + bonus) / 100
	}
	// % de dano de buffs/debuffs de Técnica Inata (com sinal)
	if pct := p.buffDmgPct(); pct != 0 {
		dmg = dmg * (100 + pct) / 100
		if dmg < 1 {
			dmg = 1
		}
	}
	return dmg
}

// blockHit: true = escudo bloqueou o golpe (fiel ao CanPlayerBlockHit)
func (p *Player) blockHit() bool {
	if p.equip[EqShield] > 0 {
		if prng()%2 == 0 {
			chance := p.getStat(StatEnd)/2 + p.level/2
			if prng()%100 < chance {
				return true
			}
		}
	}
	return false
}

// prng rápido (dentro da goroutine do jogo, sem concorrência)
var _prng uint32 = 1

func prng() int32 {
	_prng = _prng*1103515245 + 12345
	return int32(_prng>>16) & 0x7FFF
}

func (g *Game) initVitals(p *Player, acc *Account) {
	level, exp := int32(1), int32(0)
	if acc != nil && acc.Char != nil {
		if acc.Char.Level > 1 {
			level = acc.Char.Level
		}
		exp = acc.Char.Exp
	}
	p.level, p.exp = level, exp
	endu := p.getStat(StatEnd)
	intl := p.getStat(StatInt)
	will := p.getStat(StatWill)
	p.maxHp, p.maxMp = maxHPFor(level, endu), maxMPFor(level, intl)
	p.maxEar = maxEARFor(level, will)
	p.hp, p.mp, p.ear = p.maxHp, p.maxMp, p.maxEar
	if acc != nil && acc.Char != nil {
		if acc.Char.HP > 0 && acc.Char.HP <= p.maxHp {
			p.hp = acc.Char.HP
		}
		if acc.Char.MP > 0 && acc.Char.MP <= p.maxMp {
			p.mp = acc.Char.MP
		}
		if acc.Char.Ear > 0 && acc.Char.Ear <= p.maxEar {
			p.ear = acc.Char.Ear
		}
	}
}

// ---- pacotes ----
func vitalsPacket(p *Player) []byte {
	b := NewBuffer()
	b.WriteInt32(S_VITALS)
	b.WriteInt32(p.hp)
	b.WriteInt32(p.maxHp)
	b.WriteInt32(p.mp)
	b.WriteInt32(p.maxMp)
	b.WriteInt32(p.level)
	b.WriteInt32(p.exp)
	b.WriteInt32(expForLevel(p.level))
	// EAR no FIM do wire (compat): 3º vital, barra branca no cliente
	b.WriteInt32(p.ear)
	b.WriteInt32(p.maxEar)
	return frame(b)
}

func playerVitalsPacket(p *Player) []byte {
	b := NewBuffer()
	b.WriteInt32(S_PLAYER_VITALS)
	b.WriteInt32(int32(p.index))
	b.WriteInt32(p.hp)
	b.WriteInt32(p.maxHp)
	return frame(b)
}

func attackPacket(typ byte, idx int32) []byte {
	b := NewBuffer()
	b.WriteInt32(S_ATTACK)
	b.WriteByte(typ)
	b.WriteInt32(idx)
	return frame(b)
}

// Modos de exibição do texto flutuante (fiel ao ACTIONMSG_* do NIP).
const (
	ActionMsgScroll = 0 // sobe e some (padrão)
	ActionMsgStatic = 1 // fica parado no tile e some
	ActionMsgScreen = 2 // anúncio grande no centro da tela
)

func actionMsg(text string, x, y int32, color int32) []byte {
	return actionMsgKind(text, x, y, color, ActionMsgScroll)
}

// actionMsgKind permite escolher o modo (scroll/static/screen).
func actionMsgKind(text string, x, y int32, color int32, kind byte) []byte {
	b := NewBuffer()
	b.WriteInt32(S_ACTION_MSG)
	b.WriteString(text)
	b.WriteInt32(x)
	b.WriteInt32(y)
	b.WriteInt32(color)
	b.WriteByte(kind)
	return frame(b)
}

// ---- ataque do jogador ----
func (g *Game) attack(c *Client) {
	p := g.byClient[c]
	if p == nil {
		return
	}
	if p.isStunned() { // atordoado: não ataca
		return
	}
	now := nowMs()
	if now-p.lastAttack < 550 {
		return
	}
	p.lastAttack = now
	g.toMap(p.mapNum, attackPacket(AttackerPlayer, int32(p.index)), p)

	tx, ty := TargetTile(int(p.x), int(p.y), p.dir)
	for _, n := range g.mapNpcs[p.mapNum] {
		if n.alive && int(n.x) == tx && int(n.y) == ty {
			g.damageNpc(p, n)
			return
		}
	}
	// coleta: golpe num recurso (árvore/pedra) à frente — qualquer célula do stamp
	if r := g.resourceAt(p.mapNum, int32(tx), int32(ty)); r != nil {
		g.harvestResource(p, r)
		return
	}
	// PvP: golpe acerta um jogador no tile à frente (só em zona de moral livre)
	for other := range g.mapPlayers[p.mapNum] {
		if int(other.x) == tx && int(other.y) == ty && g.canPvP(p, other) {
			g.damagePlayerPvP(p, other, p.playerDamage(), colRed)
			return
		}
	}
}

func (g *Game) damageNpc(p *Player, n *MapNpc) {
	g.damageNpcBy(p, n, p.playerDamage(), colYellow)
}

// damageNpcBy aplica um dano específico (usado pelo ataque físico e por spells).
func (g *Game) damageNpcBy(p *Player, n *MapNpc, dmg int32, color int32) {
	if dmg < 1 {
		dmg = 1
	}
	n.hp -= dmg
	g.toMap(p.mapNum, actionMsg("-"+strconv.Itoa(int(dmg)), n.x, n.y, color), nil)
	if n.hp <= 0 {
		n.alive = false
		n.respawnAtMs = nowMs() + int64(n.def.SpawnSecs)*1000
		g.toMap(p.mapNum, npcDeadPacket(n.slot), nil)
		g.awardExp(p, n.def.Exp)
		g.rollNpcDrop(p.mapNum, n)
		g.questOnKill(p, n.def.Num)                    // avança tarefas KillNpc das quests ativas
		g.runScript(p, int32(n.def.Script), n.def.Num) // script "ao morrer" (boss/evento)
	} else {
		g.toMap(p.mapNum, npcVitalsPacket(n), nil)
	}
}

func (g *Game) giveExp(p *Player, amount int32) {
	p.exp += amount
	p.send(actionMsg("+"+strconv.Itoa(int(amount))+" exp", p.x, p.y, colGreen))
	leveled := false
	passiveAwarded := false
	for p.exp >= expForLevel(p.level) {
		p.exp -= expForLevel(p.level)
		p.level++
		leveled = true
		// 5 pontos distribuíveis de status por nível.
		p.points += 5
		if p.level%100 == 0 {
			p.passivePoints++
			passiveAwarded = true
		}
		p.send(actionMsgKind("Nivel aumentado!", p.x, p.y, colCyan, ActionMsgScreen))
		g.toMap(p.mapNum, actionMsg("Nivel aumentado!", p.x, p.y, colCyan), p)
		g.unlockClassSpells(p, true)
		if p.applyRank() {
			p.send(actionMsgKind("Agora voce e "+rankName(p.rank)+"!", p.x, p.y, colYellow, ActionMsgScreen))
			g.sendCharInfo(p)
		}
	}
	if leveled {
		g.recalcVitals(p)
		p.hp, p.mp = p.maxHp, p.maxMp
		g.toMap(p.mapNum, playerVitalsPacket(p), p)
		g.sendStats(p)
		if passiveAwarded {
			p.send(g.passivesPacket(p))
			p.send(actionMsgKind("+1 ponto de arvore de habilidades!", p.x, p.y, colYellow, ActionMsgScreen))
		}
	}
	p.send(vitalsPacket(p))
}

const autosaveMs = 120000 // autosave periódico do mundo (2 min)

// ---- tick (chamado pelo ator) ----
func (g *Game) combatTick() {
	now := nowMs()
	if now-g.lastNpcMs >= 400 {
		g.lastNpcMs = now
		g.npcTick(now)
	}
	if now-g.lastRegenMs >= 2000 {
		g.lastRegenMs = now
		g.regenTick()
	}
	if now-g.lastPartyMs >= 1000 {
		g.lastPartyMs = now
		g.partyTick()
		g.transformTick(now) // acaba transformações expiradas (~1s)
		g.dojutsuTick(now)   // acaba dojutsus expirados (~1s)
		g.buffTick(now)      // acaba buffs/debuffs de Técnica Inata e kokusen (~1s)
	}
	// AUTOSAVE periódico: um crash não perde mais que ~2min de progresso
	// (persistPlayer é assíncrono — não trava o tick)
	if now-g.lastAutosaveMs >= autosaveMs {
		g.lastAutosaveMs = now
		saved := 0
		for _, p := range g.players {
			if p.account != nil {
				g.persistPlayer(p)
				saved++
			}
		}
		if saved > 0 {
			logf("autosave: %d personagens salvos", saved)
		}
	}
	g.castTick(now)       // magias com cast time que terminaram
	g.projectileTick(now) // projéteis em voo (SpellTypeReta): avança e resolve acertos
	g.resourceTick(now)   // respawn de recursos coletáveis esgotados
	g.effectTick(now)     // DoT/HoT (dano/cura ao longo do tempo)
	g.domainDuelTick(now) // embates de domínio: consumo de EA + congela expiração
	g.domainTick(now)     // domínios ativos: DoT + expiração (auto-throttle interno)
}

// atualiza os vitals dos membros nos HUDs de grupo (1x/s).
func (g *Game) partyTick() {
	seen := make(map[*Party]bool)
	for _, p := range g.players {
		if p.party != nil && !seen[p.party] {
			seen[p.party] = true
			g.sendPartyUpdate(p.party)
		}
	}
}

func (g *Game) npcTick(now int64) {
	for mapNum := range g.mapPlayers {
		npcs := g.mapNpcs[mapNum]
		if npcs == nil {
			continue
		}
		m := g.world.GetMap(mapNum)
		respawned := false
		hasDespawn := false
		for _, n := range npcs {
			if n.despawned {
				continue
			}
			if n.owner != nil { // invocação (pet): IA própria, sem respawn
				if now >= n.stunnedUntil { // atordoado: perde o turno
					g.petTick(mapNum, n, now)
				}
				if n.despawned {
					hasDespawn = true
				}
				continue
			}
			if !n.alive {
				if now >= n.respawnAtMs {
					n.alive = true
					n.hp = n.def.HP
					n.x, n.y, n.dir = n.spawnX, n.spawnY, n.spawnDir
					n.stunnedUntil = 0
					n.dmgDebuffPct, n.debuffUntil = 0, 0 // respawn limpa o debuff
					respawned = true
				}
				continue
			}
			if now < n.stunnedUntil { // atordoado: IA pausada
				continue
			}
			if !isAggressive(n.def.Behaviour) {
				continue
			}
			target, pet := g.nearestEnemyOf(mapNum, n.x, n.y, n.def.Range)
			if pet != nil { // a invocação mais próxima é o alvo: persegue e bate nela
				if g.npcAttackPetTick(mapNum, n, pet, now, m) {
					hasDespawn = true
				}
				continue
			}
			if target == nil {
				n.sawTarget = false // perdeu o alvo: rearma o OnSight
				continue
			}
			if !n.sawTarget { // viu um alvo agora: dispara o OnSightScript uma vez
				n.sawTarget = true
				g.runScript(target, int32(n.def.OnSightScript), n.def.Num)
			}
			d := abs32(target.x-n.x) + abs32(target.y-n.y)
			// magia tem prioridade: se houver uma pronta e o alvo no alcance de
			// conjuração, lança (encara o alvo) e não anda/ataca neste tick.
			if g.npcTryCast(mapNum, n, target, now) {
				n.dir = dirToward(n.x, n.y, target.x, target.y)
			} else if d <= 1 {
				n.dir = dirToward(n.x, n.y, target.x, target.y)
				if now-n.lastAttackMs >= 1000 {
					n.lastAttackMs = now
					g.toMap(mapNum, attackPacket(AttackerNpc, int32(n.slot)), nil)
					g.npcAttackPlayer(n, target)
				}
			} else if now-n.lastMoveMs >= 350 {
				// passo regular (~1 por tick de IA) p/ o cliente animar a
				// caminhada fluida em vez de "teleportar" 1 tile e parar.
				n.lastMoveMs = now
				if g.npcStep(mapNum, n, target, m) {
					g.toMap(mapNum, npcMovePacket(n), nil)
				}
			}
		}
		if hasDespawn { // remove pets que sumiram neste tick
			g.mapNpcs[mapNum] = filterDespawned(g.mapNpcs[mapNum])
		}
		if respawned {
			g.toMap(mapNum, npcDataPacket(g.mapNpcs[mapNum]), nil)
		}
	}
}

func (g *Game) npcAttackPlayer(n *MapNpc, p *Player) {
	if n.def.Damage <= 0 || p.godMode {
		return
	}
	if g.playerDodges(p) { // Kawarimi (dojutsu): negou o golpe
		return
	}
	// bloqueio com escudo?
	if p.blockHit() {
		g.toMap(p.mapNum, actionMsg("Bloqueou!", p.x, p.y, colCyan), nil)
		return
	}
	base := n.def.Damage
	// debuff de Técnica Inata no NPC (reduz o dano dele enquanto durar)
	if n.dmgDebuffPct != 0 && nowMs() < n.debuffUntil {
		base = base * (100 + n.dmgDebuffPct) / 100
	}
	dmg := base - p.protection()
	if dmg < 1 {
		dmg = 1
	}
	dmg = g.reduceIncoming(p, dmg) // redução do mapa de domínio
	p.hp -= dmg
	g.toMap(p.mapNum, actionMsg("-"+strconv.Itoa(int(dmg)), p.x, p.y, colRed), nil)
	g.runScript(p, int32(n.def.AttackScript), n.def.Num) // script "ao atacar"
	if p.hp <= 0 {
		g.killPlayer(p)
		return
	}
	p.send(vitalsPacket(p))
	g.toMap(p.mapNum, playerVitalsPacket(p), p)
}

// npcAttackPetTick: IA do NPC hostil quando o alvo é uma invocação (pet).
// Persegue e bate na invocação igual faz com jogadores. Retorna true se a
// invocação foi derrotada neste tick (o chamador filtra a lista de NPCs).
func (g *Game) npcAttackPetTick(mapNum int32, n, pet *MapNpc, now int64, m *Map) bool {
	if abs32(pet.x-n.x)+abs32(pet.y-n.y) <= 1 {
		n.dir = dirToward(n.x, n.y, pet.x, pet.y)
		if now-n.lastAttackMs >= 1000 {
			n.lastAttackMs = now
			g.toMap(mapNum, attackPacket(AttackerNpc, int32(n.slot)), nil)
			return g.npcAttackPet(n, pet)
		}
		return false
	}
	if now-n.lastMoveMs >= 350 {
		n.lastMoveMs = now
		if g.npcStep(mapNum, n, &Player{x: pet.x, y: pet.y}, m) {
			g.toMap(mapNum, npcMovePacket(n), nil)
		}
	}
	return false
}

// npcAttackPet aplica o dano do NPC na invocação. Retorna true se a derrotou
// (marca p/ remoção e avisa o dono); o chamador remove da lista após o tick.
func (g *Game) npcAttackPet(n, pet *MapNpc) bool {
	if n.def.Damage <= 0 {
		return false
	}
	pet.hp -= n.def.Damage
	g.toMap(pet.mapNum, actionMsg("-"+strconv.Itoa(int(n.def.Damage)), pet.x, pet.y, colRed), nil)
	if pet.hp <= 0 {
		if o := pet.owner; o != nil {
			o.send(actionMsg("Sua invocação foi derrotada!", o.x, o.y, colRed))
		}
		g.markPetDespawn(pet.mapNum, pet)
		return true
	}
	g.toMap(pet.mapNum, npcVitalsPacket(pet), nil)
	return false
}

// npcTryCast: lança UMA das magias configuradas (1º slot pronto e válido) contra
// o alvo. Retorna true se lançou (consome o tick de IA). Magias de cura só são
// usadas quando o NPC está ferido.
func (g *Game) npcTryCast(mapNum int32, n *MapNpc, target *Player, now int64) bool {
	effRange := n.def.CastRange
	if effRange <= 0 {
		effRange = n.def.Range
	}
	d := abs32(target.x-n.x) + abs32(target.y-n.y)
	for i := 0; i < 3; i++ {
		num := n.def.CastSpells[i]
		if num <= 0 || now < n.spellReadyMs[i] {
			continue
		}
		def := g.spellDefs[num]
		if def == nil || def.Name == "" {
			continue
		}
		isHeal := def.Type == SpellTypeHealHP || def.Type == SpellTypeHealMP
		if isHeal {
			if n.hp >= n.def.HP {
				continue // já está cheio, não desperdiça
			}
		} else if d > effRange {
			continue // alvo fora do alcance p/ magia ofensiva
		}
		cd := n.def.CastEvery[i]
		if cd < 250 {
			cd = 1000 // proteção contra spam
		}
		n.spellReadyMs[i] = now + int64(cd)
		g.npcCast(mapNum, n, target, def)
		return true
	}
	return false
}

// npcCast aplica o efeito da magia do NPC e manda o efeito visual p/ o mapa.
func (g *Game) npcCast(mapNum int32, n *MapNpc, target *Player, def *SpellDef) {
	power := def.Vital + n.def.Level
	if power < 1 {
		power = 1
	}
	tx, ty := target.x, target.y
	switch def.Type {
	case SpellTypeHealHP:
		n.hp += power
		if n.hp > n.def.HP {
			n.hp = n.def.HP
		}
		tx, ty = n.x, n.y
		g.toMap(mapNum, actionMsg("+"+strconv.Itoa(int(power)), n.x, n.y, colGreen), nil)
		g.toMap(mapNum, npcVitalsPacket(n), nil)
	case SpellTypeHealMP, SpellTypeWarp, SpellTypeScript, SpellTypePet, SpellTypeDash, SpellTypeTrans, SpellTypeInata:
		tx, ty = n.x, n.y // só efeito visual
	default: // dano no alvo (DamageHP/MP/Area/Reta)
		g.npcSpellDamage(n, target, power)
		if def.IsAoE != 0 && def.AoE > 0 { // respinga nos players próximos
			for op := range g.mapPlayers[mapNum] {
				if op != target && abs32(op.x-tx)+abs32(op.y-ty) <= def.AoE {
					g.npcSpellDamage(n, op, power/2)
				}
			}
		}
	}
	// efeito visual: conjurador = NPC (índice NEGATIVO = slot), impacto em (tx,ty)
	g.toMap(mapNum, spellCastPacket(-int32(n.slot), def.Num, tx, ty, def.Type, def.SpellAnim, def.CastAnim), nil)
}

func (g *Game) npcSpellDamage(n *MapNpc, p *Player, power int32) {
	if p.godMode {
		return
	}
	if g.playerDodges(p) { // Kawarimi (dojutsu)
		return
	}
	if p.blockHit() {
		g.toMap(p.mapNum, actionMsg("Bloqueou!", p.x, p.y, colCyan), nil)
		return
	}
	dmg := power - p.protection()/2 // magia ignora metade da armadura
	if dmg < 1 {
		dmg = 1
	}
	dmg = g.reduceIncoming(p, dmg) // redução do mapa de domínio
	p.hp -= dmg
	g.toMap(p.mapNum, actionMsg("-"+strconv.Itoa(int(dmg)), p.x, p.y, colRed), nil)
	if p.hp <= 0 {
		g.killPlayer(p)
		return
	}
	p.send(vitalsPacket(p))
	g.toMap(p.mapNum, playerVitalsPacket(p), p)
}

func (g *Game) killPlayer(p *Player) {
	g.toMap(p.mapNum, actionMsg("Morreu!", p.x, p.y, colRed), nil)
	p.hp, p.mp = p.maxHp, p.maxMp
	if p.stunnedUntil != 0 { // renasce livre do atordoamento
		p.stunnedUntil = 0
		p.send(stunnedPacket(0))
	}
	g.removePlayerEffects(p) // morte limpa DoT/HoT
	p.dojutsu = 0            // morte desativa o dojutsu
	p.casting = nil          // morte cancela magia em conjuração (não dispara do respawn)
	g.endDomain(p)           // morte encerra o próprio domínio (teleportados voltam)
	p.domainShields = nil    // e derruba os escudos de domínio recebidos
	g.clearCombatBuffs(p)    // morte limpa buffs de Técnica Inata, kokusen e combos
	g.recalcVitals(p)
	p.hp, p.mp = p.maxHp, p.maxMp
	sm, sx, sy := g.clanSpawn(p.vila)
	g.warp(p, sm, int(sx), int(sy)) // renasce no ponto do seu clã
	p.send(vitalsPacket(p))
	g.toMap(p.mapNum, playerVitalsPacket(p), p)
}

func (g *Game) regenTick() {
	for _, p := range g.players {
		changed := false
		if p.hp < p.maxHp {
			p.hp += p.maxHp/20 + 1
			if p.hp > p.maxHp {
				p.hp = p.maxHp
			}
			changed = true
		}
		if p.mp < p.maxMp {
			p.mp += p.maxMp/20 + 1
			if p.mp > p.maxMp {
				p.mp = p.maxMp
			}
			changed = true
		}
		if p.ear < p.maxEar { // EAR regenera no mesmo ritmo da EA
			p.ear += p.maxEar/20 + 1
			if p.ear > p.maxEar {
				p.ear = p.maxEar
			}
			changed = true
		}
		if changed {
			p.send(vitalsPacket(p))
			g.toMap(p.mapNum, playerVitalsPacket(p), p)
		}
	}
}

// ---- helpers de IA ----
func (g *Game) nearestPlayer(mapNum, x, y, rng int32) *Player {
	var best *Player
	var bestD int32 = 1 << 30
	for p := range g.mapPlayers[mapNum] {
		if p.invisible { // staff invisível some da aggro de NPC
			continue
		}
		d := abs32(p.x-x) + abs32(p.y-y)
		if d <= rng && d < bestD {
			bestD = d
			best = p
		}
	}
	return best
}

// nearestEnemyOf: alvo hostil mais próximo de um NPC = o jogador OU a invocação
// (pet) mais perto dentro do alcance. As invocações de jogadores são inimigas
// dos NPCs hostis, então também viram alvo. Retorna no máximo um dos dois
// (o mais próximo); ambos nil = sem alvo.
func (g *Game) nearestEnemyOf(mapNum, x, y, rng int32) (*Player, *MapNpc) {
	p := g.nearestPlayer(mapNum, x, y, rng)
	bestD := int32(1) << 30
	if p != nil {
		bestD = abs32(p.x-x) + abs32(p.y-y)
	}
	var pet *MapNpc
	for _, n := range g.mapNpcs[mapNum] {
		if n.owner == nil || !n.alive || n.despawned {
			continue // só invocações vivas
		}
		d := abs32(n.x-x) + abs32(n.y-y)
		if d <= rng && d < bestD {
			bestD = d
			pet, p = n, nil // o pet está mais perto que qualquer jogador
		}
	}
	return p, pet
}

func dirToward(x, y, tx, ty int32) byte {
	if abs32(tx-x) > abs32(ty-y) {
		if tx < x {
			return DirLeft
		}
		return DirRight
	}
	if ty < y {
		return DirUp
	}
	return DirDown
}

// tenta dar um passo aproximando do alvo; retorna se moveu
func (g *Game) npcStep(mapNum int32, n *MapNpc, p *Player, m *Map) bool {
	dx, dy := p.x-n.x, p.y-n.y
	var dirs []byte
	if abs32(dx) >= abs32(dy) {
		dirs = append(dirs, horizDir(dx), vertDir(dy))
	} else {
		dirs = append(dirs, vertDir(dy), horizDir(dx))
	}
	for _, d := range dirs {
		if d == 255 {
			continue
		}
		nx, ny := TargetTile(int(n.x), int(n.y), d)
		if m.Blocked(int(n.x), int(n.y), d, nx, ny) || g.resourceBlocked(mapNum, int32(nx), int32(ny)) {
			continue
		}
		// NPCs não pisam em tiles NpcAvoid nem em trancas (Key)
		if m.InBounds(nx, ny) {
			tt := m.Tiles[nx][ny].Type
			if tt == AttrNpcAvoid || tt == AttrKey {
				continue
			}
		}
		if g.tileBusy(mapNum, int32(nx), int32(ny), n) {
			continue
		}
		n.x, n.y, n.dir = int32(nx), int32(ny), d
		return true
	}
	return false
}

func horizDir(dx int32) byte {
	if dx < 0 {
		return DirLeft
	}
	if dx > 0 {
		return DirRight
	}
	return 255
}
func vertDir(dy int32) byte {
	if dy < 0 {
		return DirUp
	}
	if dy > 0 {
		return DirDown
	}
	return 255
}

// tile ocupado por player ou outro npc vivo?
func (g *Game) tileBusy(mapNum, x, y int32, except *MapNpc) bool {
	for p := range g.mapPlayers[mapNum] {
		if p.x == x && p.y == y {
			return true
		}
	}
	for _, n := range g.mapNpcs[mapNum] {
		if n != except && n.alive && n.x == x && n.y == y {
			return true
		}
	}
	return false
}
