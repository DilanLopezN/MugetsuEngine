package main

// Expansão de Domínio (SpellTypeDomain): uma zona persistente, presa ao dono,
// que enquanto ativa: (1) aumenta os atributos do dono, (2) causa dano por tick
// nos oponentes na área, (3) amplifica o dano das outras magias do dono. Pode
// teleportar dono + oponente alvo para um mapa, antes ou depois de aparecer.
// A animação de PERMANÊNCIA é desenhada no cliente (atrás do dono ou em área).

import (
	"sort"
	"strconv"
)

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
	mapWide        bool  // domínio DE MAPA (teleporta p/ arena): o mapa inteiro é o domínio,
	// mesmo quando o teleporte foi negado por colisão/empate (tick/efeitos no mapa todo)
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
// área de um domínio FIXO de OUTRO jogador? A jaula só vale para domínios de
// área ANCORADOS (fixos): com a borda seguindo o dono, qualquer passo cruzaria
// o losango em movimento e os jogadores ficavam travados enquanto tomavam o
// tick. E com 2+ domínios no mapa (colisão/empate) o espaço é UM só: sem jaula.
func (g *Game) domainBlocked(mover *Player, mapNum, tx, ty int32) bool {
	// roda em TODO passo: varre só os players DO MAPA, nunca o servidor inteiro
	owners := 0
	for o := range g.mapPlayers[mapNum] {
		if o.domain != nil {
			owners++
			if owners >= 2 {
				return false // colisão de domínios: movimento livre no espaço fundido
			}
		}
	}
	for o := range g.mapPlayers[mapNum] {
		d := o.domain
		if d == nil || !d.area || !d.fixed || o == mover {
			continue
		}
		cx, cy := d.fixedX, d.fixedY
		inFrom := abs32(mover.x-cx)+abs32(mover.y-cy) <= d.radius
		inTo := abs32(tx-cx)+abs32(ty-cy) <= d.radius
		if inFrom != inTo { // entrar ou sair da área = bloqueado; andar dentro = livre
			return true
		}
	}
	return false
}

// domainMapDmgReduce: % de dano reduzido para QUEM ESTÁ no mapa `mapNum`, definido
// por alguma magia de domínio cujo Map == mapNum. Consulta o ÍNDICE pré-computado
// (rebuildSpellIndexes) — roda em TODO dano, não pode varrer o catálogo. Teto 90%.
func (g *Game) domainMapDmgReduce(mapNum int32) int32 {
	best := g.mapDmgReduce[mapNum]
	if best > 90 {
		best = 90
	}
	return best
}

// domainAreaDmgReduce: % de dano reduzido por domínio ativo cuja área cobre p
// (domínio de mapa cobre o mapa inteiro). Roda em todo dano: varre só o mapa.
func (g *Game) domainAreaDmgReduce(p *Player) int32 {
	best := int32(0)
	for owner := range g.mapPlayers[p.mapNum] {
		d := owner.domain
		if d == nil || d.dmgReduce <= 0 || d.dmgReduce <= best {
			continue
		}
		if d.mapWide {
			best = d.dmgReduce
			continue
		}
		cx, cy := owner.x, owner.y
		if d.fixed {
			cx, cy = d.fixedX, d.fixedY
		}
		if abs32(p.x-cx)+abs32(p.y-cy) <= d.radius {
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

// ---- colisão de domínios (refinamento) ----
//
// Quando um domínio abre com outros domínios ativos no MESMO mapa, o refinamento
// de domínio (pontos alocados no painel de status) decide, PAR a PAR:
//   - novo dono tem >20% mais refinamento que um dono ativo → o domínio ativo é
//     SOBREPOSTO (cancelado, com retorno de quem foi teleportado);
//   - um dono ativo tem >20% mais que o novo → o domínio novo é SUPRIMIDO (não abre);
//   - diferença ≤20% → COLISÃO: ambos ficam abertos NO MESMO mapa (o novo não
//     teleporta ninguém), os efeitos se cruzam, e quem tem MAIS refinamento ganha
//     a diferença percentual como redução de dano contra o domínio do outro.
// Funciona com N players: o novo domínio é avaliado contra cada domínio ativo.

// refineDiffPct: quanto % `a` tem a mais de refinamento que `b` (0 se não tem).
func refineDiffPct(a, b int32) int32 {
	if a <= b {
		return 0
	}
	base := b
	if base < 1 {
		base = 1
	}
	return (a - b) * 100 / base
}

const (
	domainOverridePct = 20    // acima disto, o domínio mais refinado cancela o outro
	domainTiePct      = 5     // abaixo disto é EMPATE: sem escudo, desempate por EA
	domainFixedDurMs  = 20000 // TODO domínio dura 20s fixos (base p/ features futuras)
	duelTickMs        = 1000  // cadência do desempate por consumo de EA
	duelDrainBase     = 100   // EA consumida de CADA lado no começo do desempate
	duelDrainStepMs   = 3000  // a cada 3s aumenta o consumo
	duelDrainStep     = 50    // +50 EA por degrau de tempo
)

// ClashDuel: desempate de colisão empatada (2 players): consome EA crescente
// de cada lado por tique até um zerar; a barra única no cliente pende pro lado
// de quem tem mais EA. Enquanto o duelo roda, os dois domínios NÃO expiram.
type ClashDuel struct {
	a, b    *Player // ordem estável: a = índice menor (lado esquerdo da barra)
	mapNum  int32
	nextMs  int64
	lastMs  int64 // último tick processado (congela a contagem dos domínios)
	startMs int64
}

// resolveDomainClash: resolve o domínio NOVO de p contra os ativos no mapa.
// Retorna (podeAbrir, podeTeleportar, oponenteDoDuelo). Dois passes: primeiro
// decide se o domínio novo ABRE (sem efeitos colaterais — nada de cancelar um
// domínio e depois descobrir que o novo é suprimido por outro), depois aplica
// sobreposições, empates e escudos.
func (g *Game) resolveDomainClash(p *Player) (bool, bool, *Player) {
	var others []*Player // donos de domínio ativos no mapa, EXCLUINDO p (re-cast)
	for o := range g.mapPlayers[p.mapNum] {
		if o != p && o.domain != nil {
			others = append(others, o)
		}
	}
	if len(others) == 0 {
		return true, true, nil
	}
	// ---- 1º passe: alguém impede o domínio novo de abrir? ----
	for _, o := range others {
		pOver := refineDiffPct(p.refinePoints, o.refinePoints)
		oOver := refineDiffPct(o.refinePoints, p.refinePoints)
		diff := pOver
		if oOver > diff {
			diff = oOver
		}
		if oOver > domainOverridePct {
			p.send(actionMsgKind("Seu domínio foi suprimido pelo de "+o.name+"!",
				p.x, p.y, colRed, ActionMsgScreen))
			return false, false, nil
		}
		// empate com 3+ domínios no mapa: quem tem menos EA nem abre
		if diff < domainTiePct && len(others) > 1 && p.mp <= o.mp {
			p.send(actionMsgKind("Empate de refinamento: "+o.name+" tem mais EA!",
				p.x, p.y, colRed, ActionMsgScreen))
			return false, false, nil
		}
	}
	// ---- 2º passe: o domínio novo abre; aplica os efeitos par a par ----
	canTeleport := true
	var duelWith *Player
	for _, o := range others {
		if o.domain == nil {
			continue // já cancelado neste passe
		}
		pOver := refineDiffPct(p.refinePoints, o.refinePoints)
		oOver := refineDiffPct(o.refinePoints, p.refinePoints)
		diff := pOver
		if oOver > diff {
			diff = oOver
		}
		if diff < domainTiePct {
			// EMPATE: ninguém ganha escudo; todos ficam no mesmo mapa
			canTeleport = false
			if len(others) == 1 {
				duelWith = o // só nós dois: duelo de consumo de EA (barra)
				continue
			}
			// 3+ no mapa: p tem mais EA (garantido no 1º passe) → cancela o
			g.toMap(p.mapNum, actionMsgKind(p.name+" venceu o empate de domínios por EA!",
				p.x, p.y, colYellow, ActionMsgScreen), nil)
			g.endDomain(o)
			continue
		}
		if pOver > domainOverridePct {
			// sobrepõe: o domínio ativo do outro é cancelado
			g.toMap(p.mapNum, actionMsgKind("O domínio de "+p.name+" sobrepôs o de "+o.name+"!",
				p.x, p.y, colYellow, ActionMsgScreen), nil)
			g.endDomain(o)
			continue
		}
		// colisão (5..20%): ambos abertos; o mais refinado ganha escudo
		canTeleport = false
		if p.refinePoints > o.refinePoints {
			g.setDomainShield(p, o.index, pOver)
		} else if o.refinePoints > p.refinePoints {
			g.setDomainShield(o, p.index, oOver)
		}
		g.toMap(p.mapNum, actionMsgKind("COLISÃO DE DOMÍNIOS!", p.x, p.y, colYellow, ActionMsgScreen), nil)
	}
	return true, canTeleport, duelWith
}

// setDomainShield: redução de dano SÓ contra o domínio do dono `ownerIdx`.
func (g *Game) setDomainShield(p *Player, ownerIdx int, pct int32) {
	if pct <= 0 {
		return
	}
	if pct > 80 {
		pct = 80
	}
	if p.domainShields == nil {
		p.domainShields = make(map[int]int32)
	}
	p.domainShields[ownerIdx] = pct
	p.send(actionMsg("Resistência de domínio: "+strconv.Itoa(int(pct))+"%", p.x, p.y, colCyan))
}

// activateDomain liga o domínio do dono e (conforme o modo) teleporta dono+alvo.
func (g *Game) activateDomain(p *Player, def *SpellDef) {
	now := nowMs()
	if p.domainRecastLockMap != 0 && p.mapNum == p.domainRecastLockMap {
		p.send(actionMsg("Você não pode reconjurar domínio antes de sair daqui.", p.x, p.y, colRed))
		g.refundSpellCost(p, def)
		return
	}
	if g.playerInDuel(p) { // no meio de um embate não se re-abre/troca domínio
		p.send(actionMsg("Você está num embate de domínios!", p.x, p.y, colRed))
		g.refundSpellCost(p, def)
		return
	}
	// colisão de domínios: pode cancelar domínios ativos, suprimir o novo,
	// travar o teleporte (colisão/empate = mesmo mapa) ou armar o duelo de EA
	canOpen, canTeleport, duelWith := g.resolveDomainClash(p)
	if !canOpen {
		g.refundSpellCost(p, def) // suprimido/perdeu empate por EA: não gasta
		return
	}
	target := g.nearestEnemyPlayer(p, def.Range)
	prev := p.domain

	// domínio DE MAPA: o mapa inteiro é o domínio (tick/efeitos map-wide),
	// TENHA ou não teleportado (colisão/empate negam só o teleporte)
	mapWide := def.DomainTeleMode != 0 && def.Map > 0
	// guarda as posições de ORIGEM antes de qualquer teleporte (p/ voltar no fim)
	willTeleport := mapWide && canTeleport
	originMap, originX, originY := p.mapNum, p.x, p.y
	if prev != nil && prev.teleported && prev.spellNum == def.Num {
		originMap, originX, originY = prev.originMap, prev.originX, prev.originY
	}
	dom := &ActiveDomain{
		spellNum: def.Num,
		// duração FIXA de 20s para todo domínio (o DomainDur do editor é
		// ignorado — a duração padrão é base p/ features futuras)
		endsAtMs:   now + domainFixedDurMs,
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
		mapWide:    mapWide,
		teleported: willTeleport,
		originMap:  originMap, originX: originX, originY: originY,
	}
	if target != nil {
		dom.targetIdx = target.index
		dom.tgtMap, dom.tgtX, dom.tgtY = target.mapNum, target.x, target.y
		if prev != nil && prev.teleported && prev.spellNum == def.Num && prev.targetIdx == target.index {
			dom.tgtMap, dom.tgtX, dom.tgtY = prev.tgtMap, prev.tgtX, prev.tgtY
		}
	}

	teleport := func() {
		if !willTeleport { // colisão de domínios trava o teleporte (mesmo mapa)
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
	g.refreshDomainClash(p.mapNum) // overlay de colisão (2+ domínios no mapa)
	if duelWith != nil {           // empate 1x1: começa o duelo de consumo de EA
		g.startDomainDuel(p, duelWith)
	}
	logf("domínio '%s' ativado por %s (%dms)", def.Name, p.name, domainFixedDurMs)
}

// ---- duelo de desempate (consumo de EA, 2 players) ----

func domainDuelPacket(active bool, a, b *Player) []byte {
	buf := NewBuffer()
	buf.WriteInt32(S_DOMAIN_DUEL)
	if !active {
		buf.WriteByte(0)
		return frame(buf)
	}
	buf.WriteByte(1)
	buf.WriteInt32(int32(a.index))
	buf.WriteString(a.name)
	buf.WriteInt32(a.mp)
	buf.WriteInt32(int32(b.index))
	buf.WriteString(b.name)
	buf.WriteInt32(b.mp)
	return frame(buf)
}

func (g *Game) playerInDuel(p *Player) bool {
	for _, du := range g.clashDuels {
		if du.a == p || du.b == p {
			return true
		}
	}
	return false
}

// inDuelTogether: a e b estão desempatando um contra o outro AGORA?
func (g *Game) inDuelTogether(a, b *Player) bool {
	for _, du := range g.clashDuels {
		if (du.a == a && du.b == b) || (du.a == b && du.b == a) {
			return true
		}
	}
	return false
}

// startDomainDuel arma o desempate por consumo de EA entre a e b. Se algum já
// está em outro duelo (caso raro), resolve na hora por quem tem mais EA.
func (g *Game) startDomainDuel(a, b *Player) {
	for _, du := range g.clashDuels {
		if (du.a == a && du.b == b) || (du.a == b && du.b == a) {
			return // este par já está em embate: mantém o duelo em andamento
		}
	}
	if g.playerInDuel(a) || g.playerInDuel(b) {
		loser := a
		if a.mp > b.mp {
			loser = b
		}
		g.endDomain(loser)
		return
	}
	if b.index < a.index { // ordem estável: índice menor = lado esquerdo da barra
		a, b = b, a
	}
	now := nowMs()
	du := &ClashDuel{a: a, b: b, mapNum: a.mapNum, nextMs: now + duelTickMs, lastMs: now, startMs: now}
	g.clashDuels = append(g.clashDuels, du)
	g.toMap(du.mapNum, actionMsgKind("EMBATE DE DOMÍNIOS! A EA de ambos está em jogo!",
		a.x, a.y, colYellow, ActionMsgScreen), nil)
	g.toMap(du.mapNum, domainDuelPacket(true, a, b), nil)
}

func (g *Game) dropDuel(du *ClashDuel) {
	for i, d := range g.clashDuels {
		if d == du {
			g.clashDuels = append(g.clashDuels[:i], g.clashDuels[i+1:]...)
			break
		}
	}
	g.toMap(du.mapNum, domainDuelPacket(false, nil, nil), nil)
}

func (du *ClashDuel) drainAt(now int64) int32 {
	if du.startMs == 0 {
		return duelDrainBase
	}
	elapsed := now - du.startMs
	if elapsed < 0 {
		elapsed = 0
	}
	return duelDrainBase + int32(elapsed/int64(duelDrainStepMs))*duelDrainStep
}

func (g *Game) resolveDomainDuelWin(du *ClashDuel, winner, loser *Player, now int64) {
	g.dropDuel(du)
	g.toMap(du.mapNum, actionMsgKind(winner.name+" venceu o embate de domínios!",
		winner.x, winner.y, colYellow, ActionMsgScreen), nil)
	g.keepWinnerDomain(winner, loser, now)
}

func (g *Game) keepWinnerDomain(winner, loser *Player, now int64) {
	wd, ld := winner.domain, loser.domain
	if wd == nil || ld == nil {
		return
	}
	if !wd.teleported && ld.teleported {
		wd.teleported = true
		if ld.targetIdx == winner.index {
			wd.originMap, wd.originX, wd.originY = ld.tgtMap, ld.tgtX, ld.tgtY
		} else {
			wd.originMap, wd.originX, wd.originY = winner.mapNum, winner.x, winner.y
		}
		wd.targetIdx = loser.index
		wd.tgtMap, wd.tgtX, wd.tgtY = ld.originMap, ld.originX, ld.originY
	}
	g.endDomainNoReturn(loser)
	wd.endsAtMs = now + domainFixedDurMs
	wd.nextTickMs = now + int64(wd.tickMs)
	if def := g.spellDefs[wd.spellNum]; def != nil && def.DomainTeleMode != 0 && def.Map > 0 {
		if loser.mapNum != def.Map {
			g.warp(loser, def.Map, int(def.X), int(def.Y))
		}
		if winner.mapNum != def.Map {
			g.warp(winner, def.Map, int(def.X), int(def.Y))
		}
	}
	winner.domainRecastLockMap = winner.mapNum
	loser.domainRecastLockMap = winner.mapNum
	if def := g.spellDefs[wd.spellNum]; def != nil {
		g.toMap(winner.mapNum, domainStartPacket(winner, def, domainFixedDurMs), nil)
	}
	g.refreshDomainClash(winner.mapNum)
}

// domainDuelTick: consome EA crescente de cada lado por tique e CONGELA a
// expiração dos dois domínios enquanto o duelo rola. Quem zerar primeiro perde
// o domínio; zerando juntos, os dois caem. Roda ANTES do domainTick.
func (g *Game) domainDuelTick(now int64) {
	if len(g.clashDuels) == 0 {
		return
	}
	// itera sobre uma cópia: resolver um duelo muta g.clashDuels
	duels := append([]*ClashDuel(nil), g.clashDuels...)
	for _, du := range duels {
		a, b := du.a, du.b
		// validade: os dois online, com domínio ativo e no MESMO mapa
		// (senão o duelo dissolve e os domínios seguem normais)
		if g.players[a.index] != a || g.players[b.index] != b ||
			a.domain == nil || b.domain == nil || a.mapNum != b.mapNum {
			g.dropDuel(du)
			continue
		}
		// PAUSA REAL da contagem: a expiração dos dois domínios é empurrada
		// pelo tempo decorrido do embate (o relógio deles congela)
		if dt := now - du.lastMs; dt > 0 {
			du.lastMs = now
			a.domain.endsAtMs += dt
			b.domain.endsAtMs += dt
		}
		if now < du.nextMs {
			continue
		}
		du.nextMs = now + duelTickMs
		// a anim de permanência no CLIENTE tem validade própria: renova enquanto
		// o embate congela a contagem (senão ela some no meio do desempate)
		g.toMap(du.mapNum, domainExtendPacket(int32(a.index), int32(a.domain.endsAtMs-now)), nil)
		g.toMap(du.mapNum, domainExtendPacket(int32(b.index), int32(b.domain.endsAtMs-now)), nil)
		drain := du.drainAt(now)
		a.mp -= drain
		if a.mp < 0 {
			a.mp = 0
		}
		b.mp -= drain
		if b.mp < 0 {
			b.mp = 0
		}
		a.send(vitalsPacket(a))
		b.send(vitalsPacket(b))
		aOut, bOut := a.mp <= 0, b.mp <= 0
		switch {
		case aOut && bOut:
			g.dropDuel(du)
			g.toMap(du.mapNum, actionMsgKind("O embate consumiu os dois domínios!",
				a.x, a.y, colRed, ActionMsgScreen), nil)
			g.endDomain(a)
			g.endDomain(b)
		case aOut:
			g.resolveDomainDuelWin(du, b, a, now)
		case bOut:
			g.resolveDomainDuelWin(du, a, b, now)
		default:
			g.toMap(du.mapNum, domainDuelPacket(true, a, b), nil)
		}
	}
}

// endDomain encerra o domínio de p AGORA: remove os escudos pareados contra ele,
// devolve os teleportados às origens e atualiza o overlay de colisão.
func (g *Game) endDomain(p *Player) {
	d := p.domain
	if d == nil {
		return
	}
	mapBefore := p.mapNum
	p.domain = nil
	// duelo envolvendo p (rompido por fora: morte, domínio simples...) dissolve
	for _, du := range append([]*ClashDuel(nil), g.clashDuels...) {
		if du.a == p || du.b == p {
			g.dropDuel(du)
		}
	}
	g.toMap(mapBefore, domainEndPacket(int32(p.index)), nil)
	g.sendStats(p)
	for _, op := range g.players { // escudos contra ESTE domínio caducam
		if op.domainShields != nil {
			delete(op.domainShields, p.index)
		}
	}
	if d.teleported {
		if d.targetIdx > 0 {
			if tp := g.players[d.targetIdx]; tp != nil {
				g.warp(tp, d.tgtMap, int(d.tgtX), int(d.tgtY))
			}
		}
		g.warp(p, d.originMap, int(d.originX), int(d.originY))
	}
	g.refreshDomainClash(mapBefore)
}

// endDomainNoReturn derruba só o domínio do dono, sem devolver ninguém à origem.
// Usado quando um embate tem vencedor: ambos continuam dentro do domínio vencedor.
func (g *Game) endDomainNoReturn(p *Player) {
	d := p.domain
	if d == nil {
		return
	}
	mapBefore := p.mapNum
	p.domain = nil
	g.toMap(mapBefore, domainEndPacket(int32(p.index)), nil)
	g.sendStats(p)
	for _, op := range g.players {
		if op.domainShields != nil {
			delete(op.domainShields, p.index)
		}
	}
	g.refreshDomainClash(mapBefore)
}

// domainAffects: o domínio de `owner` alcança `t`? Domínio DE MAPA = o mapa
// inteiro é o domínio; senão vale o raio a partir do centro (dono ou âncora).
func (g *Game) domainAffects(owner *Player, t *Player) bool {
	d := owner.domain
	if d == nil || owner.mapNum != t.mapNum {
		return false
	}
	if d.mapWide {
		return true
	}
	cx, cy := owner.x, owner.y
	if d.fixed {
		cx, cy = d.fixedX, d.fixedY
	}
	return abs32(t.x-cx)+abs32(t.y-cy) <= d.radius
}

// castSimpleDomain: Domínio Simples (SpellTypeSimpleD) — contramedida a domínio.
// Quem está com o PRÓPRIO domínio ativo não pode usar. Para cada domínio inimigo
// que afeta o conjurador:
//   - conjurador com MAIS EA que o dono → o domínio inimigo é ROMPIDO (cancelado;
//     quem foi teleportado volta para onde estava);
//   - dono com EA igual ou maior → o domínio fica, mas o conjurador ganha redução
//     de dano (DomainDmgReduce da spell; 45% se 0) SÓ contra o dano DAQUELE domínio.
func (g *Game) castSimpleDomain(p *Player, def *SpellDef) {
	if p.domain != nil {
		p.send(actionMsg("Com o próprio domínio ativo você não pode usar Domínio Simples.", p.x, p.y, colRed))
		g.refundSpellCost(p, def)
		return
	}
	reduce := def.DomainDmgReduce
	if reduce <= 0 {
		reduce = 45
	}
	found := false
	for o := range g.mapPlayers[p.mapNum] {
		if o == p || o.domain == nil || !g.domainAffects(o, p) {
			continue
		}
		found = true
		if p.mp > o.mp { // duelo de EA: rompe o domínio do oponente
			g.toMap(p.mapNum, actionMsgKind(p.name+" rompeu o domínio de "+o.name+"!",
				p.x, p.y, colYellow, ActionMsgScreen), nil)
			g.endDomain(o)
			continue
		}
		g.setDomainShield(p, o.index, reduce) // perdeu o duelo de EA: só mitiga
	}
	if !found {
		p.send(actionMsg("Nenhum domínio inimigo te afetando.", p.x, p.y, colWhite))
		g.refundSpellCost(p, def) // não tinha alvo: devolve o custo
	}
}

// ---- overlay de colisão (cliente divide a tela entre os domínios ativos) ----
// Cada fatia da tela mostra a ARENA do domínio (def.Map) como cenário; o wire
// desses mapas vai como S_MAP_PREVIEW (uma vez por player) antes do clash.

// domainArenaMap: mapa-arena configurado no domínio ativo do dono (0 = nenhum).
func (g *Game) domainArenaMap(o *Player) int32 {
	if o.domain == nil {
		return 0
	}
	if def := g.spellDefs[o.domain.spellNum]; def != nil && def.Map > 0 {
		return def.Map
	}
	return 0
}

func (g *Game) domainOwnersIn(mapNum int32) []*Player {
	var owners []*Player
	for o := range g.mapPlayers[mapNum] {
		if o.domain != nil {
			owners = append(owners, o)
		}
	}
	// ordem estável por índice: as fatias da tela dividida não trocam de lado
	sort.Slice(owners, func(i, j int) bool { return owners[i].index < owners[j].index })
	return owners
}

func (g *Game) domainClashPacket(owners []*Player) []byte {
	b := NewBuffer()
	b.WriteInt32(S_DOMAIN_CLASH)
	b.WriteInt32(int32(len(owners)))
	for _, o := range owners {
		b.WriteInt32(int32(o.index))
		b.WriteString(o.name)
		b.WriteInt32(g.domainArenaMap(o))
	}
	return frame(b)
}

// sendArenaPreview manda o wire do mapa-arena UMA vez por player (cache).
func (g *Game) sendArenaPreview(p *Player, arenaMap int32) {
	if arenaMap <= 0 || p.sentPreviews[arenaMap] {
		return
	}
	m := g.world.GetMap(arenaMap)
	if m == nil {
		return
	}
	if p.sentPreviews == nil {
		p.sentPreviews = make(map[int32]bool)
	}
	p.sentPreviews[arenaMap] = true
	b := NewBuffer()
	b.WriteInt32(S_MAP_PREVIEW)
	WriteMap(b, arenaMap, m)
	p.send(frame(b))
}

// sendDomainClashState: previews das arenas + estado do clash p/ UM player.
func (g *Game) sendDomainClashState(p *Player, mapNum int32) {
	owners := g.domainOwnersIn(mapNum)
	for _, o := range owners {
		g.sendArenaPreview(p, g.domainArenaMap(o))
	}
	p.send(g.domainClashPacket(owners))
}

func (g *Game) refreshDomainClash(mapNum int32) {
	owners := g.domainOwnersIn(mapNum)
	pkt := g.domainClashPacket(owners)
	for pl := range g.mapPlayers[mapNum] {
		for _, o := range owners {
			g.sendArenaPreview(pl, g.domainArenaMap(o))
		}
		pl.send(pkt)
	}
}

// domainTick: aplica DoT e expira os domínios ativos. Chamado a cada combatTick.
func (g *Game) domainTick(now int64) {
	for _, p := range g.players {
		d := p.domain
		if d == nil {
			continue
		}
		if now >= d.endsAtMs {
			g.endDomain(p) // devolve teleportados, limpa escudos e o overlay
			continue
		}
		if (d.dot > 0 || d.tickAnim > 0) && now >= d.nextTickMs {
			d.nextTickMs = now + int64(d.tickMs)
			g.domainPulse(p, d)
		}
	}
}

// domainPulse: a cada tick, aplica o DoT e toca a anim de tick EM CIMA de cada
// alvo (NPCs e players oponentes) dentro do domínio. Domínio DE MAPA (mapWide)
// alcança o MAPA INTEIRO — inclusive na colisão/empate, em que o teleporte foi
// negado (senão só o último a abrir "ticava", preso ao raio em volta do dono).
func (g *Game) domainPulse(p *Player, d *ActiveDomain) {
	cx, cy := p.x, p.y // centro real do domínio (âncora fixa ou o dono)
	if d.fixed {
		cx, cy = d.fixedX, d.fixedY
	}
	inDomain := func(x, y int32) bool {
		return d.mapWide || abs32(x-cx)+abs32(y-cy) <= d.radius
	}
	for _, n := range g.mapNpcs[p.mapNum] {
		if n.alive && inDomain(n.x, n.y) {
			if d.tickAnim > 0 { // anim presa ao NPC (segue ele)
				g.toMap(p.mapNum, entityAnimPacket(-int32(n.slot), d.tickAnim), nil)
			}
			if d.dot > 0 {
				g.damageNpcBy(p, n, d.dot, colCyan)
			}
		}
	}
	// coleta os alvos ANTES de aplicar dano: matar um player o teletransporta
	// (warp muta mapPlayers), o que não pode acontecer durante o range.
	var targets []*Player
	for op := range g.mapPlayers[p.mapNum] {
		if op != p && inDomain(op.x, op.y) {
			targets = append(targets, op)
		}
	}
	for _, op := range targets {
		// EMBATE de domínios: enquanto p e op desempatam por consumo de EA, o
		// tick de domínio entre eles fica SUSPENSO — o dano de domínio só volta
		// quando o embate resolve (o domínio perdedor cai; o vencedor tica).
		// As demais técnicas continuam funcionando normalmente durante o embate.
		if g.inDuelTogether(p, op) {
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
			// escudo de domínio (Domínio Simples / colisão): reduz SÓ o dano
			// vindo do domínio deste dono
			if shield := op.domainShields[p.index]; shield > 0 {
				dmg = dmg * (100 - shield) / 100
				if dmg < 1 {
					dmg = 1
				}
			}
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

func spellPersistStartPacket(p *Player, def *SpellDef, remMs int32) []byte {
	scale := def.DomainScale
	if scale <= 0 {
		scale = 100
	}
	b := NewBuffer()
	b.WriteInt32(S_SPELL_PERSIST_START)
	b.WriteInt32(int32(p.index))
	b.WriteInt32(def.Num)
	b.WriteInt32(def.DomainAnim)
	b.WriteByte(def.DomainPlace)
	b.WriteInt32(def.DomainOffX)
	b.WriteInt32(def.DomainOffY)
	b.WriteInt32(scale)
	b.WriteInt32(remMs)
	b.WriteInt32(def.DomainFinalAnim)
	b.WriteByte(def.DomainFixed)
	b.WriteInt32(p.x)
	b.WriteInt32(p.y)
	return frame(b)
}

func spellPersistEndPacket(ownerIdx, spellNum int32) []byte {
	b := NewBuffer()
	b.WriteInt32(S_SPELL_PERSIST_END)
	b.WriteInt32(ownerIdx)
	b.WriteInt32(spellNum)
	return frame(b)
}

// domainExtendPacket: renova a validade da anim de permanência no cliente
// (usado quando o embate congela a contagem do domínio).
func domainExtendPacket(idx, remMs int32) []byte {
	b := NewBuffer()
	b.WriteInt32(S_DOMAIN_EXTEND)
	b.WriteInt32(idx)
	b.WriteInt32(remMs)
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
