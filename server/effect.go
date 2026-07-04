package main

// DoT / HoT: efeitos periódicos (dano ou cura ao longo do tempo). Uma spell de
// dano/cura com Duration>0 e Interval>0 registra um StatusEffect que pulsa a
// cada Interval até Duration acabar. Espelha os DoT/HoT do NIP (vários ao mesmo
// tempo). O efeito é resolvido no tick do ator (sem locks).

import "strconv"

const MaxEffects = 300

type StatusEffect struct {
	targetP  *Player // alvo player (heal no caster, ou DoT em PvP)
	targetN  *MapNpc // alvo NPC (DoT em PvE); só um dos dois é não-nil
	mapNum   int32
	source   *Player // quem aplicou (crédito de exp/PvP no dano)
	perTick  int32   // quantia por tick (sempre positiva)
	isHeal   bool
	isMP     bool  // true = afeta MP (chakra); false = HP
	isEAR    bool  // true = afeta EAR; tem prioridade sobre isMP
	anim     int32 // animação por tick (opcional)
	interval int32
	nextMs   int64
	endMs    int64
	dead     bool
}

func (g *Game) addEffect(e *StatusEffect) {
	if len(g.effects) < MaxEffects {
		g.effects = append(g.effects, e)
	}
}

// applyDoTNpc registra dano-ao-longo-do-tempo num NPC.
func (g *Game) applyDoTNpc(source *Player, mapNum int32, n *MapNpc, def *SpellDef, perTick int32) {
	if def.Duration <= 0 || def.Interval <= 0 || perTick < 1 || source == nil {
		return
	}
	now := nowMs()
	g.addEffect(&StatusEffect{targetN: n, mapNum: mapNum, source: source, perTick: perTick,
		isMP: def.Type == SpellTypeDamageMP, isEAR: def.Type == SpellTypeDamageEar,
		anim: def.SpellAnim, interval: def.Interval,
		nextMs: now + int64(def.Interval), endMs: now + int64(def.Duration)})
}

// applyDoTPlayer registra dano-ao-longo-do-tempo num player (PvP).
func (g *Game) applyDoTPlayer(source, target *Player, def *SpellDef, perTick int32) {
	if def.Duration <= 0 || def.Interval <= 0 || perTick < 1 || source == nil {
		return
	}
	now := nowMs()
	g.addEffect(&StatusEffect{targetP: target, mapNum: target.mapNum, source: source, perTick: perTick,
		isMP: def.Type == SpellTypeDamageMP, isEAR: def.Type == SpellTypeDamageEar,
		anim: def.SpellAnim, interval: def.Interval,
		nextMs: now + int64(def.Interval), endMs: now + int64(def.Duration)})
}

// applyHoT registra cura-ao-longo-do-tempo num player (normalmente o próprio caster).
func (g *Game) applyHoT(target *Player, def *SpellDef, perTick int32) {
	if def.Duration <= 0 || def.Interval <= 0 || perTick < 1 {
		return
	}
	now := nowMs()
	g.addEffect(&StatusEffect{targetP: target, mapNum: target.mapNum, perTick: perTick,
		isHeal: true, isMP: def.Type == SpellTypeHealMP, isEAR: def.Type == SpellTypeHealEar,
		anim: def.SpellAnim, interval: def.Interval,
		nextMs: now + int64(def.Interval), endMs: now + int64(def.Duration)})
}

// effectValid: o efeito ainda pode pulsar? (alvo/fonte presentes e vivos)
func (g *Game) effectValid(e *StatusEffect) bool {
	if !e.isHeal && (e.source == nil || g.players[e.source.index] != e.source) {
		return false // dano sem dono válido
	}
	if e.targetN != nil {
		return e.targetN.alive && !e.targetN.despawned
	}
	if e.targetP != nil {
		return g.players[e.targetP.index] == e.targetP && e.targetP.hp > 0
	}
	return false
}

func (g *Game) applyEffectTick(e *StatusEffect) {
	if e.anim > 0 {
		if e.targetN != nil {
			g.toMap(e.mapNum, spellCastPacket(-int32(e.targetN.slot), 0, e.targetN.x, e.targetN.y, 0, e.anim, 0), nil)
		} else if e.targetP != nil {
			g.toMap(e.mapNum, spellCastPacket(int32(e.targetP.index), 0, e.targetP.x, e.targetP.y, 0, e.anim, 0), nil)
		}
	}
	if e.isHeal {
		p := e.targetP
		if e.isEAR {
			p.ear += e.perTick
			if p.ear > p.maxEar {
				p.ear = p.maxEar
			}
			g.toMap(p.mapNum, actionMsg("+"+strconv.Itoa(int(e.perTick))+" EAR", p.x, p.y, colWhite), nil)
		} else if e.isMP {
			p.mp += e.perTick
			if p.mp > p.maxMp {
				p.mp = p.maxMp
			}
			g.toMap(p.mapNum, actionMsg("+"+strconv.Itoa(int(e.perTick))+" EA", p.x, p.y, colCyan), nil)
		} else {
			p.hp += e.perTick
			if p.hp > p.maxHp {
				p.hp = p.maxHp
			}
			g.toMap(p.mapNum, actionMsg("+"+strconv.Itoa(int(e.perTick)), p.x, p.y, colGreen), nil)
		}
		p.send(vitalsPacket(p))
		g.toMap(p.mapNum, playerVitalsPacket(p), p)
		return
	}
	// dano por tick
	if e.targetN != nil {
		g.damageNpcBy(e.source, e.targetN, e.perTick, colCyan)
		return
	}
	if e.targetP != nil {
		t := e.targetP
		if t.godMode {
			return
		}
		if e.isEAR { // DoT de "Dano EAR": drena a energia reversa do alvo, não a vida
			drain := e.perTick
			if drain > t.ear {
				drain = t.ear
			}
			if drain > 0 {
				t.ear -= drain
				g.toMap(t.mapNum, actionMsg("-"+strconv.Itoa(int(drain))+" EAR", t.x, t.y, colWhite), nil)
				t.send(vitalsPacket(t))
			}
			return
		}
		if e.isMP { // DoT de "Dano EA": drena o chakra do alvo, não a vida
			drain := e.perTick
			if drain > t.mp {
				drain = t.mp
			}
			if drain > 0 {
				t.mp -= drain
				g.toMap(t.mapNum, actionMsg("-"+strconv.Itoa(int(drain))+" EA", t.x, t.y, colCyan), nil)
				t.send(vitalsPacket(t))
			}
			return
		}
		dmg := g.reduceIncoming(t, e.perTick) // redução do mapa de domínio
		t.hp -= dmg
		g.toMap(t.mapNum, actionMsg("-"+strconv.Itoa(int(dmg)), t.x, t.y, colRed), nil)
		if t.hp <= 0 {
			e.dead = true
			g.onPvPKill(e.source, t)
			return
		}
		t.send(vitalsPacket(t))
		g.toMap(t.mapNum, playerVitalsPacket(t), t)
	}
}

// effectTick processa todos os DoT/HoT ativos (chamado no combatTick).
func (g *Game) effectTick(now int64) {
	if len(g.effects) == 0 {
		return
	}
	changed := false
	for _, e := range g.effects {
		if e.dead || !g.effectValid(e) {
			e.dead = true
			changed = true
			continue
		}
		for !e.dead && now >= e.nextMs && e.nextMs <= e.endMs {
			g.applyEffectTick(e)
			e.nextMs += int64(e.interval)
		}
		if now >= e.endMs {
			e.dead = true
			changed = true
		}
	}
	if changed {
		g.effects = compactEffects(g.effects)
	}
}

// removePlayerEffects encerra os efeitos que miram OU pertencem ao player (saída/morte).
func (g *Game) removePlayerEffects(p *Player) {
	if len(g.effects) == 0 {
		return
	}
	changed := false
	for _, e := range g.effects {
		if e.targetP == p || e.source == p {
			e.dead = true
			changed = true
		}
	}
	if changed {
		g.effects = compactEffects(g.effects)
	}
}

func compactEffects(list []*StatusEffect) []*StatusEffect {
	out := list[:0]
	for _, e := range list {
		if !e.dead {
			out = append(out, e)
		}
	}
	return out
}
