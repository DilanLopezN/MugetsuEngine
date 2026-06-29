package main

// Expansão de Domínio (SpellTypeDomain): uma zona persistente, presa ao dono,
// que enquanto ativa: (1) aumenta os atributos do dono, (2) causa dano por tick
// nos oponentes na área, (3) amplifica o dano das outras magias do dono. Pode
// teleportar dono + oponente alvo para um mapa, antes ou depois de aparecer.
// A animação de PERMANÊNCIA é desenhada no cliente (atrás do dono ou em área).

import "strconv"

type ActiveDomain struct {
	spellNum       int32
	endsAtMs       int64
	nextTickMs     int64
	statBoost      int32 // somado a cada atributo (getStat)
	dot            int32 // dano por tick
	tickMs         int32
	spellPct       int32 // % a mais nas outras magias
	dmgReduce      int32 // % de dano reduzido para quem está dentro da área
	radius         int32 // alcance do DoT (tiles)
	tickAnim       int32 // animação tocada a cada tick de dano (0 = nenhuma)
	fixed          bool  // anim fixa no lugar (não segue o dono)
	fixedX, fixedY int32 // âncora da anim quando fixa
	area           bool  // place == área: desenha por cima e BLOQUEIA a passagem
	// retorno à origem ao expirar (só se teleportou)
	teleported                  bool
	originMap, originX, originY int32 // posição do dono antes do domínio
	targetIdx                   int   // oponente teleportado (0 = nenhum)
	tgtMap, tgtX, tgtY          int32 // posição do oponente antes do domínio
}

func clampI32(v, lo int32) int32 {
	if v < lo {
		return lo
	}
	return v
}

// nearestEnemyPlayer: outro player vivo mais próximo no mesmo mapa, até rng tiles.
func (g *Game) nearestEnemyPlayer(p *Player, rng int32) *Player {
	if rng <= 0 {
		rng = 8
	}
	var best *Player
	bestD := int32(1 << 30)
	for op := range g.mapPlayers[p.mapNum] {
		if op == p {
			continue
		}
		d := abs32(op.x-p.x) + abs32(op.y-p.y)
		if d <= rng && d < bestD {
			bestD, best = d, op
		}
	}
	return best
}

// domainBlocked: o movimento de (mover.x,mover.y) p/ (tx,ty) CRUZA a borda da
// área de um domínio de OUTRO jogador? A área é uma jaula: dá p/ andar DENTRO,
// mas não p/ entrar nem sair (cruzar a borda). O dono anda livre.
func (g *Game) domainBlocked(mover *Player, mapNum, tx, ty int32) bool {
	for _, o := range g.players {
		d := o.domain
		if d == nil || !d.area || o == mover || o.mapNum != mapNum {
			continue
		}
		cx, cy := o.x, o.y
		if d.fixed {
			cx, cy = d.fixedX, d.fixedY
		}
		inFrom := abs32(mover.x-cx)+abs32(mover.y-cy) <= d.radius
		inTo := abs32(tx-cx)+abs32(ty-cy) <= d.radius
		if inFrom != inTo { // entrar ou sair da área = bloqueado; andar dentro = livre
			return true
		}
	}
	return false
}

// domainMapDmgReduce: % de dano reduzido para QUEM ESTÁ no mapa `mapNum`, definido
// por alguma magia de domínio cujo Map == mapNum (ex.: "Domínio Simples" = 45%).
// Pega o maior valor entre as magias de domínio que apontam pro mapa. Teto 90%.
func (g *Game) domainMapDmgReduce(mapNum int32) int32 {
	best := int32(0)
	for _, d := range g.spellDefs {
		if d != nil && d.Type == SpellTypeDomain && d.Map == mapNum && d.DomainDmgReduce > best {
			best = d.DomainDmgReduce
		}
	}
	if best > 90 {
		best = 90
	}
	return best
}

// domainAreaDmgReduce: % de dano reduzido por domínio ativo cuja área cobre p.
func (g *Game) domainAreaDmgReduce(p *Player) int32 {
	best := int32(0)
	for _, owner := range g.players {
		d := owner.domain
		if d == nil || d.dmgReduce <= 0 || owner.mapNum != p.mapNum {
			continue
		}
		cx, cy := owner.x, owner.y
		if d.fixed {
			cx, cy = d.fixedX, d.fixedY
		}
		if abs32(p.x-cx)+abs32(p.y-cy) <= d.radius && d.dmgReduce > best {
			best = d.dmgReduce
		}
	}
	if best > 90 {
		best = 90
	}
	return best
}

// reduceIncoming aplica a maior redução disponível: mapa de domínio configurado
// no editor ou área de um domínio ativo, como Domínio Simples sem teleporte.
func (g *Game) reduceIncoming(p *Player, dmg int32) int32 {
	r := g.domainMapDmgReduce(p.mapNum)
	if ar := g.domainAreaDmgReduce(p); ar > r {
		r = ar
	}
	if r > 0 {
		dmg = dmg * (100 - r) / 100
		if dmg < 1 {
			dmg = 1
		}
	}
	return dmg
}

// activateDomain liga o domínio do dono e (conforme o modo) teleporta dono+alvo.
func (g *Game) activateDomain(p *Player, def *SpellDef) {
	now := nowMs()
	target := g.nearestEnemyPlayer(p, def.Range)

	// guarda as posições de ORIGEM antes de qualquer teleporte (p/ voltar no fim)
	willTeleport := def.DomainTeleMode != 0 && def.Map > 0
	dom := &ActiveDomain{
		spellNum:   def.Num,
		endsAtMs:   now + int64(clampI32(def.DomainDur, 1000)),
		nextTickMs: now + int64(clampI32(def.DomainTickMs, 250)),
		statBoost:  def.DomainStat,
		dot:        def.DomainDot,
		tickMs:     clampI32(def.DomainTickMs, 250),
		spellPct:   def.DomainSpellPct,
		dmgReduce:  def.DomainDmgReduce,
		radius:     clampI32(def.AoE, 1),
		tickAnim:   def.DomainTickAnim,
		fixed:      def.DomainFixed != 0,
		area:       def.DomainPlace != 0,
		teleported: willTeleport,
		originMap:  p.mapNum, originX: p.x, originY: p.y,
	}
	if target != nil {
		dom.targetIdx = target.index
		dom.tgtMap, dom.tgtX, dom.tgtY = target.mapNum, target.x, target.y
	}

	teleport := func() {
		if def.Map <= 0 {
			return
		}
		if target != nil {
			g.warp(target, def.Map, int(def.X), int(def.Y))
		}
		g.warp(p, def.Map, int(def.X), int(def.Y))
	}

	if def.DomainTeleMode == 1 { // teleporta ANTES de a anim aparecer
		teleport()
	}

	dom.fixedX, dom.fixedY = p.x, p.y // âncora da anim (pos. onde aparece)
	p.domain = dom
	rem := p.domain.endsAtMs - now
	g.toMap(p.mapNum, domainStartPacket(p, def, rem), nil)
	g.sendStats(p) // reflete o bônus de atributo no HUD

	if def.DomainTeleMode == 2 { // a anim aparece e DEPOIS teleporta (warp reemite)
		teleport()
	}
	logf("domínio '%s' ativado por %s (%dms)", def.Name, p.name, def.DomainDur)
}

// domainTick: aplica DoT e expira os domínios ativos. Chamado a cada combatTick.
func (g *Game) domainTick(now int64) {
	for _, p := range g.players {
		d := p.domain
		if d == nil {
			continue
		}
		if now >= d.endsAtMs {
			p.domain = nil
			g.toMap(p.mapNum, domainEndPacket(int32(p.index)), nil)
			g.sendStats(p)
			// volta o dono (e o oponente teleportado) à posição de origem
			if d.teleported {
				if d.targetIdx > 0 {
					if tp := g.players[d.targetIdx]; tp != nil {
						g.warp(tp, d.tgtMap, int(d.tgtX), int(d.tgtY))
					}
				}
				g.warp(p, d.originMap, int(d.originX), int(d.originY))
			}
			continue
		}
		if (d.dot > 0 || d.tickAnim > 0) && now >= d.nextTickMs {
			d.nextTickMs = now + int64(d.tickMs)
			g.domainPulse(p, d)
		}
	}
}

// domainPulse: a cada tick, aplica o DoT e toca a anim de tick EM CIMA de cada
// alvo (NPCs e players oponentes) dentro da área do domínio.
func (g *Game) domainPulse(p *Player, d *ActiveDomain) {
	cx, cy := p.x, p.y // centro real do domínio (âncora fixa ou o dono)
	if d.fixed {
		cx, cy = d.fixedX, d.fixedY
	}
	for _, n := range g.mapNpcs[p.mapNum] {
		if n.alive && abs32(n.x-cx)+abs32(n.y-cy) <= d.radius {
			if d.tickAnim > 0 { // anim presa ao NPC (segue ele)
				g.toMap(p.mapNum, entityAnimPacket(-int32(n.slot), d.tickAnim), nil)
			}
			if d.dot > 0 {
				g.damageNpcBy(p, n, d.dot, colCyan)
			}
		}
	}
	for op := range g.mapPlayers[p.mapNum] {
		if op == p || abs32(op.x-cx)+abs32(op.y-cy) > d.radius {
			continue
		}
		if d.tickAnim > 0 { // anim de tick PRESA ao oponente (segue ele enquanto anda)
			g.toMap(p.mapNum, entityAnimPacket(int32(op.index), d.tickAnim), nil)
		}
		if d.dot > 0 && !op.godMode {
			dmg := d.dot - op.protection()/2
			if dmg < 1 {
				dmg = 1
			}
			dmg = g.reduceIncoming(op, dmg) // redução do mapa de domínio
			op.hp -= dmg
			g.toMap(op.mapNum, actionMsg("-"+strconv.Itoa(int(dmg)), op.x, op.y, colCyan), nil)
			if op.hp <= 0 {
				g.killPlayer(op)
				continue
			}
			op.send(vitalsPacket(op))
			g.toMap(op.mapNum, playerVitalsPacket(op), op)
		}
	}
}

func domainStartPacket(p *Player, def *SpellDef, remMs int64) []byte {
	scale := def.DomainScale
	if scale <= 0 {
		scale = 100
	}
	b := NewBuffer()
	b.WriteInt32(S_DOMAIN_START)
	b.WriteInt32(int32(p.index))
	b.WriteInt32(def.DomainAnim)
	b.WriteByte(def.DomainPlace)
	b.WriteInt32(def.DomainOffX)
	b.WriteInt32(def.DomainOffY)
	b.WriteInt32(scale)
	b.WriteInt32(int32(remMs))
	b.WriteInt32(def.DomainFinalAnim)
	b.WriteByte(def.DomainFixed) // 1 = não segue o dono
	b.WriteInt32(p.x)            // âncora (tile) caso seja fixa
	b.WriteInt32(p.y)
	return frame(b)
}

func domainEndPacket(idx int32) []byte {
	b := NewBuffer()
	b.WriteInt32(S_DOMAIN_END)
	b.WriteInt32(idx)
	return frame(b)
}

// entityAnimPacket: toca uma animação PRESA a uma entidade (segue ela enquanto
// se move). idx segue a convenção: player = +index, NPC = -slot.
func entityAnimPacket(idx, anim int32) []byte {
	b := NewBuffer()
	b.WriteInt32(S_ANIM_ON_ENTITY)
	b.WriteInt32(idx)
	b.WriteInt32(anim)
	return frame(b)
}
